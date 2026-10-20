import 'package:material_ui/material_ui.dart';

/// One line of text that, when too long, drops characters from its middle,
/// so both the start of a name and its ending, such as the extension, stay.
class MiddleEllipsisText extends StatelessWidget {
  /// Creates the text.
  ///
  /// [text] the full text.
  /// [style] the text's style.
  const new(this.text, {this.style, super.key});

  /// The full text.
  final String text;

  /// The text's style.
  final TextStyle? style;

  static const _ellipsis = '…';

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => Text(
        _fit(text, style, scaler, direction, constraints.maxWidth),
        style: style,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
        semanticsLabel: text,
      ),
    );
  }

  static String _fit(
    String text,
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
    double width,
  ) {
    if (!width.isFinite) return text;
    final painter = TextPainter(
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    );
    bool fits(String candidate) {
      painter
        ..text = TextSpan(text: candidate, style: style)
        ..layout();
      return painter.width <= width;
    }

    try {
      if (fits(text)) return text;
      final characters = text.characters.toList();
      // The ending keeps a third of what fits, enough for an extension.
      String shortened(int kept) {
        final tail = (kept / 3).ceil();
        final head = kept - tail;
        return '${characters.take(head).join()}$_ellipsis'
            '${characters.skip(characters.length - tail).join()}';
      }

      var low = 0;
      var high = characters.length - 1;
      while (low < high) {
        final middle = (low + high + 1) ~/ 2;
        if (fits(shortened(middle))) {
          low = middle;
        } else {
          high = middle - 1;
        }
      }
      return shortened(low);
    } finally {
      painter.dispose();
    }
  }
}
