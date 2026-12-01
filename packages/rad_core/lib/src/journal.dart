/// An append-only file of lines, optionally encrypted. Reports and the
/// personal word list are both stored this way.
///
/// Each line is written and flushed on its own, so the only damage a crash
/// can cause is a half-written last line; that line is ignored on reading.
/// Damage anywhere else means the file was altered and is reported.
///
/// With a [LineCipher], each line is sealed with AES-256-GCM and tied to the
/// journal's name and the line's position, so lines cannot be read without
/// the key, changed, reordered or moved to another file without detection.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Seals and opens journal lines.
abstract interface class LineCipher {
  /// Returns one line of text (no newline) holding [line] encrypted.
  String seal(String line, {required String context});

  /// Reverses [seal]. Throws a [FormatException] if the line is not one this
  /// key sealed for this [context].
  String open(String sealed, {required String context});
}

/// AES-256-GCM with a fresh random nonce per line.
class AesGcmLineCipher implements LineCipher {
  /// [key] must be 32 random bytes. The app keeps it in the operating
  /// system's protected storage, never beside the data.
  AesGcmLineCipher(Uint8List key, {Random? random})
      : _key = Uint8List.fromList(key),
        _random = random ?? Random.secure() {
    if (key.length != 32) throw ArgumentError.value(key.length, 'key', 'The key must be 32 bytes.');
  }

  /// A new random key.
  static Uint8List newKey([Random? random]) {
    final r = random ?? Random.secure();
    return Uint8List.fromList([for (var i = 0; i < 32; i++) r.nextInt(256)]);
  }

  final Uint8List _key;
  final Random _random;
  static const _prefix = 'v1:';

  GCMBlockCipher _cipher(bool encrypt, Uint8List nonce, String context) => GCMBlockCipher(AESEngine())
    ..init(encrypt, AEADParameters(KeyParameter(_key), 128, nonce, Uint8List.fromList(utf8.encode(context))));

  @override
  String seal(String line, {required String context}) {
    final nonce = Uint8List.fromList([for (var i = 0; i < 12; i++) _random.nextInt(256)]);
    final sealed = _cipher(true, nonce, context).process(Uint8List.fromList(utf8.encode(line)));
    return _prefix + base64.encode([...nonce, ...sealed]);
  }

  @override
  String open(String sealed, {required String context}) {
    if (!sealed.startsWith(_prefix)) throw const FormatException('Not an encrypted line.');
    try {
      final bytes = base64.decode(sealed.substring(_prefix.length));
      if (bytes.length < 28) throw const FormatException('Encrypted line is too short.');
      final plain = _cipher(false, Uint8List.sublistView(bytes, 0, 12), context).process(Uint8List.sublistView(bytes, 12));
      return utf8.decode(plain);
    } on FormatException {
      rethrow;
    } on Object {
      throw const FormatException('Encrypted line could not be opened: wrong key, or the file was changed.');
    }
  }
}

/// What [Journal.read] found.
class JournalContents<T> {
  const JournalContents(this.records, {required this.droppedTail});
  final List<T> records;

  /// True when a half-written last line was ignored and removed.
  final bool droppedTail;
}

class Journal {
  /// [name] identifies this journal inside encrypted lines; use a different
  /// name for every file.
  Journal(this.file, {required this.name, this.cipher});

  final File file;
  final String name;
  final LineCipher? cipher;
  var _count = 0;

  bool get exists => file.existsSync();

  /// Creates the file, empty.
  void create() {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync('', flush: true);
    _count = 0;
  }

  String _stored(String line, int index) => cipher == null ? line : cipher!.seal(line, context: '$name:$index');

  /// Reads every line through [parse]. [parse] must throw a [FormatException]
  /// for a line it cannot read.
  JournalContents<T> read<T>(T Function(String line) parse) {
    final raw = file.readAsStringSync();
    final lines = raw.split('\n');
    final complete = raw.isEmpty || raw.endsWith('\n');
    final plain = <String>[];
    final records = <T>[];
    var dropped = false;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].isEmpty) continue;
      final isLast = i == lines.length - 1;
      try {
        final text = cipher == null ? lines[i] : cipher!.open(lines[i], context: '$name:${plain.length}');
        records.add(parse(text));
        plain.add(text);
      } on FormatException catch (e) {
        if (isLast && !complete) {
          dropped = true;
        } else {
          throw FormatException('${file.path} is damaged at line ${i + 1}: ${e.message}');
        }
      }
    }
    if (dropped) {
      // Remove the broken tail so the next line starts cleanly.
      file.writeAsStringSync([for (var i = 0; i < plain.length; i++) '${_stored(plain[i], i)}\n'].join(), flush: true);
    }
    _count = plain.length;
    return JournalContents(records, droppedTail: dropped);
  }

  /// Appends one line and flushes it to disk.
  void append(String line) {
    file.writeAsStringSync('${_stored(line, _count)}\n', mode: FileMode.append, flush: true);
    _count++;
  }
}
