import 'package:material_ui/material_ui.dart';

import 'colors.dart';
import 'motion.dart';

TextStyle deckText({required double size, required Color color, int weight = 500}) => TextStyle(
      fontFamily: DeckColors.fontFamily,
      fontSize: size,
      height: 1.2,
      letterSpacing: size * -.01,
      color: color,
      fontWeight: FontWeight(weight),
      fontVariations: [FontVariation.weight(weight.toDouble())],
    );

/// [deckText] for words that change all the time: every digit is as wide as
/// the others, so nothing jitters.
TextStyle readingText({required double size, required Color color}) =>
    deckText(size: size, color: color).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

/// Figtree, as parts of the size of the text. With [deckText] a line is 1.2
/// high: [ascent] above the baseline and [descent] below it.
abstract final class DeckFont {
  static const cap = .7, ascent = .95, descent = .25;
}

double textWidth(String text, TextStyle style, [TextScaler scaler = TextScaler.noScaling]) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// A name in the first of [sizes] that fits, broken only between words. If none
/// does, it is cut off at the end. Cross-fades when the words change, so it is
/// not for readings.
class KeyName extends StatelessWidget {
  const KeyName({super.key, required this.text, required this.sizes, this.quiet = false, this.center = false, this.lines = 1});

  final String text;
  final List<double> sizes;
  final bool quiet, center;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final c = DeckColors.of(context), scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, box) {
      final size = sizes.where((s) => _fits(s, scaler, box.maxWidth)).firstOrNull;
      return AnimatedSwitcher(
        duration: DeckMotion.fade,
        layoutBuilder: (current, previous) => Stack(
          alignment: center ? Alignment.center : Alignment.centerLeft,
          children: [...previous, ?current],
        ),
        child: AnimatedDefaultTextStyle(
          key: ValueKey(text),
          duration: DeckMotion.fade,
          style: deckText(size: size ?? sizes[sizes.length ~/ 2], color: quiet ? c.muted : c.ink),
          child: Text(
            text,
            maxLines: size == null ? 1 : lines,
            overflow: TextOverflow.ellipsis,
            textAlign: center ? TextAlign.center : null,
          ),
        ),
      );
    });
  }

  // With two lines, only the longest word has to fit.
  bool _fits(double size, TextScaler scaler, double width) => (lines == 1 ? [text] : text.split(RegExp(r'\s+')))
      .every((part) => textWidth(part, deckText(size: size, color: const Color(0xFF000000)), scaler) <= width);
}
