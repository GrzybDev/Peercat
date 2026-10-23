import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/state_style.dart';
import 'package:peercat/domain/item.dart';

import 'color_math.dart';

void main() {
  test(
    'every state has an icon of its own, so colour never carries it alone',
    () {
      final icons = {
        for (final state in ItemState.values)
          StateStyle.of(state, PeercatColors.light).icon,
      };

      expect(icons, hasLength(ItemState.values.length));
    },
  );

  for (final (name, colors) in [
    ('light', PeercatColors.light),
    ('dark', PeercatColors.dark),
  ]) {
    test('state icons keep 3:1 against their glyph in the $name theme', () {
      for (final state in ItemState.values) {
        final style = StateStyle.of(state, colors);
        final background = style.background == Colors.transparent
            ? colors.surface
            : style.background;

        expect(
          contrast(style.foreground, background),
          greaterThanOrEqualTo(3),
          reason: state.name,
        );
      }
    });

    test('the dashed outline of a package not started keeps 3:1 against its '
        'fill in the $name theme', () {
      final style = StateStyle.of(.collected, colors);

      expect(
        contrast(
          Color.alphaBlend(style.outline!, style.background),
          style.background,
        ),
        greaterThanOrEqualTo(3),
      );
    });
  }

  test('exactly the dashed and dotted shapes have an outline colour', () {
    for (final state in ItemState.values) {
      final style = StateStyle.of(state, PeercatColors.light);
      final outlined = switch (style.shape) {
        .dashedSquare || .dottedCircle => true,
        .circle || .square => false,
      };

      expect(style.outline != null, outlined, reason: state.name);
    }
  });
}
