import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/app/theme/peercat_colors.dart';

import 'color_math.dart';

void main() {
  for (final (name, c) in [
    ('light', PeercatColors.light),
    ('dark', PeercatColors.dark),
  ]) {
    group('the $name palette', () {
      final servers = [
        c.srvTeal,
        c.srvViolet,
        c.srvRaspberry,
        c.srvSlate,
        c.srvCocoa,
      ];

      test('keeps text at 4.5:1 or more on the surfaces it is used on', () {
        final pairs = [
          for (final text in [c.ink, c.ink2, c.muted])
            for (final background in [c.bg, c.surface, c.raise, c.sunk])
              (text, background),
          (c.accentText, c.surface),
          (c.accentText, c.accentSoft),
          (c.upText, c.surface),
          (c.upText, c.upSoft),
          (c.goodText, c.surface),
          (c.goodText, c.goodSoft),
          (c.attnText, c.surface),
          (c.attnText, c.attnSoft),
          (c.badText, c.surface),
          (c.badText, c.badSoft),
          (c.onAccent, c.accent),
          (c.onAttn, c.attnFill),
          (c.onBad, c.bad),
          (c.surface, c.ink),
        ];

        for (final (text, background) in pairs) {
          expect(
            contrast(text, background),
            greaterThanOrEqualTo(4.5),
            reason: '$text on $background',
          );
        }
      });

      test('keeps monogram letters at 3:1 or more on every server colour', () {
        for (final server in servers) {
          expect(
            contrast(c.onServer, server),
            greaterThanOrEqualTo(3),
            reason: '$server',
          );
        }
      });

      test('keeps server colours clearly apart from the state colours', () {
        for (final server in servers) {
          for (final state in [c.good, c.attn, c.attnFill, c.bad]) {
            expect(
              distance(server, state),
              greaterThan(25),
              reason: '$server next to $state',
            );
          }
        }
      });
    });
  }
}
