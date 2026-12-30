import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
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
  /// The stored key, or null when there is none.
  Future<Uint8List?> read();
  Future<void> write(Uint8List key);
}

class SecureKeyStore implements KeyStore {
  static const _name = 'rad_dictation.journal_key.v1';
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  Future<Uint8List?> read() async {
    final stored = await _storage.read(key: _name);
    return stored == null ? null : Uint8List.fromList(base64.decode(stored));
  }

  @override
  Future<void> write(Uint8List key) => _storage.write(key: _name, value: base64.encode(key));
}

/// A fixed key, for tests only.
class FixedKeyStore implements KeyStore {
  FixedKeyStore(this.key);
  final Uint8List key;
  @override
  Future<Uint8List?> read() async => key;
  @override
  Future<void> write(Uint8List key) async {}
}

/// A key kept in memory, for tests.
class MemoryKeyStore implements KeyStore {
  Uint8List? saved;
  @override
  Future<Uint8List?> read() async => saved;
  @override
  Future<void> write(Uint8List key) async => saved = key;

  /// Puts back a key from its recovery code.
  Future<void> restore(String code) => write(keyFromRecoveryCode(code));
}

/// The key as a code the radiologist can write down or print: 64 letters and
/// digits in groups of four, then a four-character check so a typing mistake
/// is caught.
String recoveryCode(Uint8List key) {
  final hex = [for (final b in key) b.toRadixString(16).padLeft(2, '0')].join().toUpperCase();
  final check = (key.fold<int>(0, (a, b) => (a * 31 + b) & 0xFFFF)).toRadixString(16).padLeft(4, '0').toUpperCase();
  final all = '$hex$check';
  return [for (var i = 0; i < all.length; i += 4) all.substring(i, i + 4)].join('-');
}

/// Reverses [recoveryCode]. Spaces, dashes and letter case do not matter.
Uint8List keyFromRecoveryCode(String code) {
  final clean = code.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
  if (clean.length != 68) throw const FormatException('A recovery key has 68 letters and digits.');
  final key = Uint8List.fromList([for (var i = 0; i < 64; i += 2) int.parse(clean.substring(i, i + 2), radix: 16)]);
  if (recoveryCode(key).replaceAll('-', '') != clean) throw const FormatException('This recovery key has a typing mistake.');
  return key;
}

/// The app is already open on this computer. A second copy writing the same
/// files would make reports unreadable.
class AlreadyRunning implements Exception {
  @override
  String toString() => 'Contrast Vaani is already open on this computer.';
}

/// Saved reports exist, but the key that opens them is missing or different
/// (a Windows reset, another Windows account, or a new computer).
class KeyMissing implements Exception {
  KeyMissing({required this.wrongKey});
  final bool wrongKey;
  @override
  String toString() => wrongKey ? 'The stored key does not open these reports.' : 'The key that opens these reports is missing.';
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
      _recoverySeen = j['recoverySeen'] == true;
      if (j['signerName'] is String) _signerName = j['signerName']! as String;
      if (j['pin'] is Map) _pin = (j['pin']! as Map).cast<String, Object?>();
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

  /// The name reports are signed with on this computer.
  String? get signerName => _signerName;
  String? _signerName;
  set signerName(String? value) {
    _signerName = value == null || value.trim().isEmpty ? null : value.trim();
    _save();
  }

  /// A PIN that must be entered to sign or reopen a report. It keeps others at
  /// a shared workstation from signing in this name; it does not stop someone
  /// who can change the app's files. Stored only as a salted, slow hash.
  bool get hasPin => _pin != null;
  Map<String, Object?>? _pin;

  void setPin(String? pin) {
    if (pin == null || pin.isEmpty) {
      _pin = null;
    } else {
      if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) throw const FormatException('A PIN is 4 to 8 digits.');
      final salt = AesGcmLineCipher.newKey().sublist(0, 16);
      _pin = {'salt': base64.encode(salt), 'hash': base64.encode(pinHash(pin, salt)), 'rounds': pinRounds};
    }
    _save();
  }

  bool checkPin(String pin) {
    final p = _pin;
    if (p == null) return true;
    final salt = base64.decode(p['salt']! as String);
    final rounds = (p['rounds'] as int?) ?? pinRounds;
    final want = base64.decode(p['hash']! as String), got = pinHash(pin, salt, rounds);
    var diff = want.length ^ got.length;
    for (var i = 0; i < want.length && i < got.length; i++) {
      diff |= want[i] ^ got[i];
    }
    return diff == 0;
  }

  /// True once the radiologist has looked at the recovery key.
  bool get recoverySeen => _recoverySeen;
  var _recoverySeen = false;
  set recoverySeen(bool value) {
    _recoverySeen = value;
    _save();
  }

  void _save() {
    final device = _microphone;
    _file.writeAsStringSync(
      jsonEncode({'dark': dark.value, 'recoverySeen': _recoverySeen, 'signerName': ?_signerName, 'pin': ?_pin, 'floatLayout': _floatLayout.name, 'floatPlacement': _floatPlacement.toJson(), if (device != null) 'microphoneId': device.id, if (device != null) 'microphoneLabel': device.label}),
      flush: true,
    );
  }
}

const pinRounds = 60000;

/// PBKDF2-HMAC-SHA256 of [pin] with [salt], 32 bytes.
Uint8List pinHash(String pin, List<int> salt, [int rounds = pinRounds]) {
  final mac = crypto.Hmac(crypto.sha256, utf8.encode(pin));
  var u = mac.convert([...salt, 0, 0, 0, 1]).bytes;
  final out = Uint8List.fromList(u);
  for (var i = 1; i < rounds; i++) {
    u = mac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return out;
}

/// Everything the screens share: storage, word lists, templates, models.
class AppServices {
  AppServices._({
    required this.dataDirectory,
    required this.store,
    required this.words,
    required this.corrections,
    required this.macros,
    required this.lexicon,
    required this.templates,
    required this.models,
    required this.checkVocabulary,
    required this.settings,
    required this.keyStore,
    required this.dataLock,
    this.startupWarnings = const [],
    this.engineLoader,
  });

  final Directory dataDirectory;
  final ReportStore store;
  final PersonalWords words;
  final Corrections corrections;

  /// The radiologist's macros ("macro normal liver").
  final Macros macros;
  final Lexicon lexicon;
  final List<ReportTemplate> templates;
  final ModelManager models;
  final CheckVocabulary checkVocabulary;
  final AppSettings settings;
  final KeyStore keyStore;

  /// Things the radiologist should know about that happened while starting,
  /// such as a damaged word list that was set aside.
  final List<String> startupWarnings;

  /// Held while the app runs, so a second copy cannot open the same data.
  final RandomAccessFile dataLock;
  static final Set<String> _openHere = {};

  /// Replaces the real model loading. For tests.
  final Future<Engines> Function()? engineLoader;
  Future<Engines>? _engines;

  static Future<AppServices> start({KeyStore? keyStore, Directory? dataDirectory, Future<Engines> Function()? engineLoader}) async {
    final dir = dataDirectory ?? Directory(p.join((await getApplicationSupportDirectory()).path, 'data'));
    dir.createSync(recursive: true);
    final keys = keyStore ?? SecureKeyStore();

    // One copy of the app per data folder: two writers make a report unreadable.
    final where = dir.absolute.path;
    if (_openHere.contains(where)) throw AlreadyRunning();
    final lock = File(p.join(dir.path, 'app.lock')).openSync(mode: FileMode.write);
    try {
      lock.lockSync(FileLock.exclusive);
    } on FileSystemException {
      lock.closeSync();
      throw AlreadyRunning();
    }
    _openHere.add(where);
    try {
      return await _open(dir, keys, lock, engineLoader);
    } on Object {
      _openHere.remove(where);
      lock.unlockSync();
      lock.closeSync();
      rethrow;
    }
  }

  static Future<AppServices> _open(Directory dir, KeyStore keys, RandomAccessFile lock, Future<Engines> Function()? engineLoader) async {
    // The key: never replace a missing key while there is data that needs it.
    final check = File(p.join(dir.path, 'key.check'));
    final hasData = check.existsSync() ||
        File(p.join(dir.path, 'my_words.journal')).existsSync() ||
        File(p.join(dir.path, 'my_corrections.journal')).existsSync() ||
        File(p.join(dir.path, 'my_macros.journal')).existsSync() ||
        (Directory(p.join(dir.path, 'reports')).existsSync() && Directory(p.join(dir.path, 'reports')).listSync().isNotEmpty);
    var key = await keys.read();
    if (key == null) {
      if (hasData) throw KeyMissing(wrongKey: false);
      key = AesGcmLineCipher.newKey();
      await keys.write(key);
    }
    final cipher = AesGcmLineCipher(key);
    const marker = 'contrast-vaani-key-check';
    if (check.existsSync()) {
      try {
        if (cipher.open(check.readAsStringSync().trim(), context: 'key-check') != marker) throw const FormatException('');
      } on FormatException {
        throw KeyMissing(wrongKey: true);
      }
    } else {
      // Older data without a check file: the first line of an existing journal decides.
      for (final name in ['my_words.journal', 'my_corrections.journal', 'my_macros.journal']) {
        final f = File(p.join(dir.path, name));
        final first = f.existsSync() ? f.readAsLinesSync().where((l) => l.trim().isNotEmpty).firstOrNull : null;
        if (first == null) continue;
        try {
          cipher.open(first, context: switch (name) { 'my_words.journal' => 'personal-words:0', 'my_corrections.journal' => 'corrections:0', _ => 'macros:0' });
        } on FormatException {
          throw KeyMissing(wrongKey: true);
        }
      }
      check.writeAsStringSync(cipher.seal(marker, context: 'key-check'), flush: true);
    }

    // A damaged side file is set aside, so it cannot lock the radiologist out of every report.
    final warnings = <String>[];
    T openOrSetAside<T>(String name, String what, T Function(File) open) {
      final f = File(p.join(dir.path, name));
      try {
        return open(f);
      } on FormatException {
        final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '').substring(0, 14);
        f.renameSync('${f.path}.damaged-$stamp');
        warnings.add('Your $what was damaged and has been set aside (kept as $name.damaged-$stamp). It starts again empty.');
        return open(f);
      }
    }

    final words = openOrSetAside('my_words.journal', 'word list', (f) => PersonalWords.open(f, cipher: cipher));
    final corrections = openOrSetAside('my_corrections.journal', 'list of corrections', (f) => Corrections.open(f, cipher: cipher));
    final macros = openOrSetAside('my_macros.journal', 'list of macros', (f) => Macros.open(f, cipher: cipher));

    Future<Set<String>> list(String name) async =>
        const LineSplitter().convert(await rootBundle.loadString('assets/lexicon/$name')).map((l) => l.trim().toLowerCase()).where((l) => l.isNotEmpty).toSet();
    final base = SetLexicon(medical: [...await list('medical.txt'), ...await list('medical_extra.txt')], ordinary: await list('english.txt'), phrases: await list('phrases.txt'));

    final starter = jsonDecode(await rootBundle.loadString('assets/templates/starter.json')) as Map<String, Object?>;
    final templates = [
      for (final t in starter['templates']! as List) ReportTemplate.fromJson((t as Map).cast<String, Object?>()),
    ];

    return AppServices._(
      dataDirectory: dir,
      store: ReportStore(Directory(p.join(dir.path, 'reports')), cipher: cipher),
      words: words,
      corrections: corrections,
      macros: macros,
      lexicon: PersonalLexicon(base, words),
      templates: templates,
      models: ModelManager(Directory(p.join(dir.path, 'models'))),
      checkVocabulary: CheckVocabulary.fromJson((jsonDecode(await rootBundle.loadString('assets/lexicon/check_vocabulary.json')) as Map).cast<String, Object?>()),
      settings: AppSettings(File(p.join(dir.path, 'settings.json'))),
      keyStore: keys,
      dataLock: lock,
      startupWarnings: warnings,
      engineLoader: engineLoader,
    );
  }

  /// Lets go of the data folder. The app does this when it closes.
  void close() {
    _openHere.remove(dataDirectory.absolute.path);
    try {
      dataLock.unlockSync();
      dataLock.closeSync();
    } on FileSystemException {
      // already released
    }
  }

  /// The recovery key for this computer's reports.
  Future<String> recoveryKey() async => recoveryCode((await keyStore.read())!);

  final Map<String, ((DateTime, int), Object)> _summaries = {};

  /// A summary made by [make], reused until the report changes on disk.
  T summary<T extends Object>(String id, T Function() make) {
    final stamp = store.stamp(id);
    final known = _summaries[id];
    if (known != null && known.$1 == stamp && known.$2 is T) return known.$2 as T;
    final made = make();
    _summaries[id] = (stamp, made);
    return made;
  }

  /// Deletes a report that was never signed. A signed report is a medical
  /// record and is refused.
  void deleteDraft(String id) {
    if (store.load(id).report.isSigned) throw StateError('A signed report cannot be deleted.');
    store.delete(id);
    _summaries.remove(id);
  }

  /// Removes the report if nothing was ever written in it. Returns true if it was removed.
  bool discardIfEmpty(String id) {
    if (!store.exists(id) || store.stamp(id).$2 > 0) return false;
    store.deleteEmpty(id);
    _summaries.remove(id);
    return true;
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

  /// A new report id from the time, e.g. `r-20261201-101502`. Reports
  /// dictated into another program start with `f-` instead.
  String newReportId([DateTime? now, String prefix = 'r']) {
    final t = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final base = '$prefix-${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}';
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
