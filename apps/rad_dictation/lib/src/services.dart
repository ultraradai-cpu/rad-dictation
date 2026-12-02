import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:rad_checks/rad_checks.dart';
import 'package:rad_core/rad_core.dart';
import 'package:rad_engine_sherpa/rad_engine_sherpa.dart';
import 'package:record/record.dart' show InputDevice;

import 'float_host.dart';
import 'models.dart';

/// Keeps the key that encrypts reports. The real one uses the operating
/// system's protected storage (Windows Credential Manager).
abstract interface class KeyStore {
  Future<Uint8List> journalKey();
}

class SecureKeyStore implements KeyStore {
  static const _name = 'rad_dictation.journal_key.v1';
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  Future<Uint8List> journalKey() async {
    final stored = await _storage.read(key: _name);
    if (stored != null) return base64.decode(stored);
    final key = AesGcmLineCipher.newKey();
    await _storage.write(key: _name, value: base64.encode(key));
    return key;
  }
}

/// A fixed key, for tests only.
class FixedKeyStore implements KeyStore {
  FixedKeyStore(this.key);
  final Uint8List key;
  @override
  Future<Uint8List> journalKey() async => key;
}

/// The two loaded speech engines.
class Engines {
  Engines(this.fast, this.recheck);
  final SpeechEngine fast;
  final SpeechEngine recheck;
}

/// Choices that are remembered between runs. Holds nothing about patients, so
/// it is an ordinary readable file.
class AppSettings {
  AppSettings(this._file) {
    if (!_file.existsSync()) return;
    try {
      final j = jsonDecode(_file.readAsStringSync()) as Map<String, Object?>;
      final id = j['microphoneId'], label = j['microphoneLabel'];
      if (id is String && id.isNotEmpty) _microphone = InputDevice(id: id, label: label is String ? label : id);
      if (j['dark'] is bool) dark.value = j['dark']! as bool;
      _floatLayout = FloatLayout.values.where((l) => l.name == j['floatLayout']).firstOrNull ?? FloatLayout.pill;
      _floatPlacement = FloatPlacement.fromJson(j['floatPlacement']);
    } on Object {
      // A damaged settings file only loses the choices; the defaults apply.
    }
  }

  final File _file;
  InputDevice? _microphone;

  /// The chosen microphone. Null means the system default.
  InputDevice? get microphone => _microphone;
  set microphone(InputDevice? device) {
    _microphone = device;
    _save();
  }

  /// Dark screen (for a dim reporting room) or light. Dark to begin with.
  final ValueNotifier<bool> dark = ValueNotifier(true);
  void setDark(bool value) {
    dark.value = value;
    _save();
  }

  /// How the floating window is arranged.
  FloatLayout get floatLayout => _floatLayout;
  FloatLayout _floatLayout = FloatLayout.pill;
  set floatLayout(FloatLayout layout) {
    _floatLayout = layout;
    _save();
  }

  /// Where the user put the floating window.
  FloatPlacement get floatPlacement => _floatPlacement;
  FloatPlacement _floatPlacement = const FloatPlacement();
  set floatPlacement(FloatPlacement placement) {
    _floatPlacement = placement;
    _save();
  }

  void _save() {
    final device = _microphone;
    _file.writeAsStringSync(
      jsonEncode({'dark': dark.value, 'floatLayout': _floatLayout.name, 'floatPlacement': _floatPlacement.toJson(), if (device != null) 'microphoneId': device.id, if (device != null) 'microphoneLabel': device.label}),
      flush: true,
    );
  }
}

/// Everything the screens share: storage, word lists, templates, models.
class AppServices {
  AppServices._({
    required this.dataDirectory,
    required this.store,
    required this.words,
    required this.corrections,
    required this.lexicon,
    required this.templates,
    required this.models,
    required this.checkVocabulary,
    required this.settings,
    this.engineLoader,
  });

  final Directory dataDirectory;
  final ReportStore store;
  final PersonalWords words;
  final Corrections corrections;
  final Lexicon lexicon;
  final List<ReportTemplate> templates;
  final ModelManager models;
  final CheckVocabulary checkVocabulary;
  final AppSettings settings;
  /// Replaces the real model loading. For tests.
  final Future<Engines> Function()? engineLoader;
  Future<Engines>? _engines;

  static Future<AppServices> start({KeyStore? keyStore, Directory? dataDirectory, Future<Engines> Function()? engineLoader}) async {
    final dir = dataDirectory ?? Directory(p.join((await getApplicationSupportDirectory()).path, 'data'));
    dir.createSync(recursive: true);
    final cipher = AesGcmLineCipher(await (keyStore ?? SecureKeyStore()).journalKey());

    Future<Set<String>> list(String name) async =>
        const LineSplitter().convert(await rootBundle.loadString('assets/lexicon/$name')).map((l) => l.trim().toLowerCase()).where((l) => l.isNotEmpty).toSet();
    final base = SetLexicon(medical: await list('medical.txt'), ordinary: await list('english.txt'), phrases: await list('phrases.txt'));
    final words = PersonalWords.open(File(p.join(dir.path, 'my_words.journal')), cipher: cipher);

    final starter = jsonDecode(await rootBundle.loadString('assets/templates/starter.json')) as Map<String, Object?>;
    final templates = [
      for (final t in starter['templates']! as List) ReportTemplate.fromJson((t as Map).cast<String, Object?>()),
    ];

    return AppServices._(
      dataDirectory: dir,
      store: ReportStore(Directory(p.join(dir.path, 'reports')), cipher: cipher),
      words: words,
      corrections: Corrections.open(File(p.join(dir.path, 'my_corrections.journal')), cipher: cipher),
      lexicon: PersonalLexicon(base, words),
      templates: templates,
      models: ModelManager(Directory(p.join(dir.path, 'models'))),
      checkVocabulary: CheckVocabulary.fromJson((jsonDecode(await rootBundle.loadString('assets/lexicon/check_vocabulary.json')) as Map).cast<String, Object?>()),
      settings: AppSettings(File(p.join(dir.path, 'settings.json'))),
      engineLoader: engineLoader,
    );
  }

  /// Loads the speech models the first time, then returns the same engines.
  /// A failed load is not remembered, so it can be tried again.
  Future<Engines> engines() {
    final loading = _engines ??= (engineLoader ?? _loadEngines)();
    return loading.catchError((Object e) {
      _engines = null;
      throw e;
    });
  }

  Future<Engines> _loadEngines() async {
    // Half the processor for each engine, at least one thread each.
    final threads = (Platform.numberOfProcessors ~/ 2).clamp(1, 4);
    final fast = await SherpaSpeechEngine.start(models.model(fastModel), threads: threads, name: 'fast');
    try {
      final recheck = await SherpaSpeechEngine.start(models.model(recheckModel), threads: threads, name: 're-check');
      return Engines(fast, recheck);
    } on Object {
      fast.close();
      rethrow;
    }
  }

  /// A new report id from the time, e.g. `r-20261201-101502`.
  String newReportId([DateTime? now]) {
    final t = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final base = 'r-${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
    var id = base;
    for (var i = 2; store.exists(id); i++) {
      id = '$base-$i';
    }
    return id;
  }

  /// Where exported files are written.
  Future<Directory> exportDirectory() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'Contrast Vaani'))..createSync(recursive: true);
  }
}
