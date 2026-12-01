import 'dart:io';

/// The kinds of model this package can load.
enum SherpaModelKind {
  /// NVIDIA Parakeet TDT (transducer). Used for the draft text.
  parakeetTdt,

  /// Google MedASR (CTC). Used for the re-check. May only be shipped under
  /// Google's Health AI Developer Foundations terms.
  medAsrCtc,
}

/// A model folder on disk.
class SherpaModel {
  const SherpaModel(this.kind, this.directory);

  final SherpaModelKind kind;
  final String directory;

  String _path(String name) => '$directory${Platform.pathSeparator}$name';

  /// The files the model needs, by role.
  Map<String, String> get files => switch (kind) {
        SherpaModelKind.parakeetTdt => {
            'encoder': _path('encoder.int8.onnx'),
            'decoder': _path('decoder.int8.onnx'),
            'joiner': _path('joiner.int8.onnx'),
            'tokens': _path('tokens.txt'),
          },
        SherpaModelKind.medAsrCtc => {
            'model': _path('model.int8.onnx'),
            'tokens': _path('tokens.txt'),
          },
      };

  /// The needed files that are not there. Empty means the model can be loaded.
  List<String> get missingFiles => [
        for (final f in files.values)
          if (!File(f).existsSync()) f
      ];

  bool get isInstalled => missingFiles.isEmpty;
}
