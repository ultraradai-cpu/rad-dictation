import 'package:material_ui/material_ui.dart';

/// The Contrast Vaani mark: the Contrast mark turned into a V and a pen nib.
class VaaniMark extends StatelessWidget {
  const VaaniMark({super.key, this.size = 28, this.onBlue = false});

  final double size;

  /// White mark for blue or dark backgrounds.
  final bool onBlue;

  @override
  Widget build(BuildContext context) => Image.asset(
        onBlue ? 'assets/brand/nib_white.png' : 'assets/brand/nib_blue.png',
        width: size,
        height: size,
        semanticLabel: 'Contrast Vaani',
      );
}

/// The app icon: the white mark on a Contrast-blue rounded square.
class VaaniIcon extends StatelessWidget {
  const VaaniIcon({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: contrastBlue, borderRadius: BorderRadius.circular(size * 0.22)),
        alignment: Alignment.center,
        child: VaaniMark(size: size * 0.66, onBlue: true),
      );
}

/// The name, set as the Contrast brand sets it: CONTRAST small and spaced, Vaani large.
class VaaniWordmark extends StatelessWidget {
  const VaaniWordmark({super.key, this.height = 34});
  final double height;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).colorScheme.onSurface;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        VaaniIcon(size: height),
        SizedBox(width: height * 0.3),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('CONTRAST',
                style: TextStyle(fontSize: height * 0.3, height: 1, fontWeight: FontWeight.w700, letterSpacing: height * 0.09, color: dark ? const Color(0xFF7DB8FF) : contrastBlue)),
            SizedBox(height: height * 0.06),
            Text('Vaani', style: TextStyle(fontSize: height * 0.58, height: 1, fontWeight: FontWeight.w700, color: text)),
          ],
        ),
      ],
    );
  }
}

const contrastBlue = Color(0xFF154DA4);
