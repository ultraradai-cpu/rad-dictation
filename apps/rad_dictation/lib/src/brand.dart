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

/// The name: Vaani, with the nib as its V, then "by CONTRAST" beneath,
/// ending under the end of Vaani. The letters are real text, so they are set
/// in Arial on Windows.
class VaaniWordmark extends StatelessWidget {
  const VaaniWordmark({super.key, this.size = 30});

  /// Font size of "aani".
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : const Color(0xFF14213D);
    final family = dark ? const Color(0xFFBCD2F3) : contrastBlue;
    final nib = size * 0.92; // as tall as a capital V
    return Semantics(
      label: 'Vaani by Contrast',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              // The nib's tip sits on the line the letters stand on.
              Baseline(baseline: nib, baselineType: TextBaseline.alphabetic, child: VaaniMark(size: nib, onBlue: dark)),
              SizedBox(width: size * 0.01),
              Text('aani', style: TextStyle(fontSize: size, height: 1, fontWeight: FontWeight.w700, letterSpacing: -size * 0.01, color: ink)),
            ],
          ),
          SizedBox(height: size * 0.06),
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'by '),
              TextSpan(text: 'CONTRAST', style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: size * 0.075)),
            ]),
            style: TextStyle(fontSize: size * 0.30, height: 1, color: family),
          ),
        ],
      ),
    );
  }
}

const contrastBlue = Color(0xFF154DA4);
