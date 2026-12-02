// Loads Liberation Sans (Arial's letter widths) and the icon font, so widget
// tests measure text as Windows will. Without it, Flutter's test font is about
// twice as wide and screens seem to overflow that fit in reality.
import 'dart:io';

import 'package:flutter/services.dart';

const fontDir = '/usr/share/fonts/truetype/liberation';
final haveRealFonts = File('$fontDir/LiberationSans-Regular.ttf').existsSync();

Future<void> loadRealFonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
      );
    }
    await loader.load();
  }

  final sans = [
    '$fontDir/LiberationSans-Regular.ttf',
    '$fontDir/LiberationSans-Bold.ttf',
  ];
  await family('Arial', sans);
  await family('Liberation Sans', sans);
  final icons =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (File(icons).existsSync()) await family('MaterialIcons', [icons]);
}
