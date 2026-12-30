import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:rad_engine_sherpa/rad_engine_sherpa.dart';

/// A speech model the app can use, and where to get it.
class ModelSpec {
  const ModelSpec({
    required this.kind,
    required this.title,
    required this.use,
    required this.folder,
    required this.url,
    required this.megabytes,
    required this.licence,
    required this.sha256,
    required this.bytes,
    this.termsUrl,
  });

  /// The archive's SHA-256 fingerprint and exact size. A download that does not
  /// match is refused: it is damaged or not the file that was tested.
  final String sha256;
  final int bytes;

  final SherpaModelKind kind;
  final String title;
  final String use;
  final String folder;
  final String url;
  final int megabytes;
  final String licence;

  /// Terms the user must accept before downloading, if any.
  final String? termsUrl;
}

const _base = 'https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models';

const fastModel = ModelSpec(
  kind: SherpaModelKind.parakeetTdt,
  title: 'Parakeet TDT 0.6B v2 (NVIDIA)',
  use: 'Reads each finished sentence a second time, to find doubtful words.',
  folder: 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8',
  url: '$_base/sherpa-onnx-nemo-parakeet-tdt-0.6b-v2-int8.tar.bz2',
  megabytes: 460,
  licence: 'CC BY 4.0',
  sha256: '6fc4426b54aa549a0019b8a75b8dea59164e71790a37ac56a045ad57f915f714',
  bytes: 482440461,
);

const recheckModel = ModelSpec(
  kind: SherpaModelKind.medAsrCtc,
  title: 'MedASR (Google)',
  use: 'Writes the text while you speak, and the final text. Trained on medical dictation.',
  folder: 'sherpa-onnx-medasr-ctc-en-int8-2025-12-25',
  url: '$_base/sherpa-onnx-medasr-ctc-en-int8-2025-12-25.tar.bz2',
  megabytes: 126,
  licence: 'Health AI Developer Foundations terms of use (Google)',
  sha256: '71eea1debeedce91d7d2c56bafd26c7c765aa26fdfeeb8786a2ec321eaac0241',
  bytes: 131831040,
  termsUrl: 'https://developers.google.com/health-ai-developer-foundations/terms',
);

const allModels = [fastModel, recheckModel];

class ModelManager {
  ModelManager(this.directory);

  /// The folder that holds one sub-folder per model.
  final Directory directory;

  SherpaModel model(ModelSpec spec) => SherpaModel(spec.kind, p.join(directory.path, spec.folder));

  bool isInstalled(ModelSpec spec) => model(spec).isInstalled;
  bool get allInstalled => allModels.every(isInstalled);

  /// Downloads and unpacks [spec]. [onProgress] gets a value from 0 to 1
  /// while downloading, then null while unpacking.
  Future<void> download(ModelSpec spec, {required void Function(double? fraction) onProgress, http.Client? client}) async {
    directory.createSync(recursive: true);
    final archive = File(p.join(directory.path, '${spec.folder}.tar.bz2.part'));
    final c = client ?? http.Client();
    try {
      final response = await c.send(http.Request('GET', Uri.parse(spec.url)));
      if (response.statusCode != 200) {
        throw HttpException('The download server answered ${response.statusCode}.', uri: Uri.parse(spec.url));
      }
      final total = response.contentLength ?? spec.megabytes * 1000 * 1000;
      final sink = archive.openWrite();
      var got = 0;
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          got += chunk.length;
          onProgress(total > 0 ? (got / total).clamp(0, 1).toDouble() : 0);
        }
      } finally {
        await sink.close();
      }
      onProgress(null);
      await verifyArchive(archive, spec);
      // Windows 10 and later, and Linux, ship a tar that reads .tar.bz2.
      final result = await Process.run('tar', ['-xf', archive.path, '-C', directory.path]);
      if (result.exitCode != 0) {
        throw ProcessException('tar', ['-xf', archive.path], 'Unpacking failed: ${result.stderr}', result.exitCode);
      }
      if (!isInstalled(spec)) {
        throw StateError('The download finished but these files are missing: ${model(spec).missingFiles.join(', ')}');
      }
    } finally {
      if (client == null) c.close();
      if (archive.existsSync()) archive.deleteSync();
    }
  }
}

/// Thrown when a downloaded model is not the file that was tested.
class ModelCheckFailed implements Exception {
  ModelCheckFailed(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Checks a downloaded archive's size and fingerprint against [spec].
Future<void> verifyArchive(File archive, ModelSpec spec) async {
  final size = await archive.length();
  if (size != spec.bytes) {
    throw ModelCheckFailed('The download is incomplete or damaged ($size of ${spec.bytes} bytes). Please try again.');
  }
  final digest = await crypto.sha256.bind(archive.openRead()).first;
  if (digest.toString() != spec.sha256) {
    throw ModelCheckFailed('The downloaded file is not the model that was tested, so it was not installed.');
  }
}
