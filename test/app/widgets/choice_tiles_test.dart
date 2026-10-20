import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_theme.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';

void main() {
  testWidgets('a word too long for its tile shrinks rather than breaks, and '
      'the rest keep their size', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PeercatTheme.light(),
        home: Center(
          child: SizedBox(
            width: 600,
            child: ChoiceTiles<int>(
              selected: 5,
              onSelected: (_) {},
              choices: const [
                Choice(value: 2, title: '2 s', subtitle: 'freshest'),
                Choice(value: 5, title: '5 s', subtitle: 'recommended'),
                Choice(value: 10, title: '10 s', subtitle: 'thrifty'),
                Choice(value: 30, title: '30 s'),
              ],
            ),
          ),
        ),
      ),
    );

    final recommended = tester.getRect(find.text('recommended'));
    final thrifty = tester.getRect(find.text('thrifty'));
    final tile = tester.getRect(
      find.ancestor(
        of: find.text('recommended'),
        matching: find.byType(AnimatedContainer),
      ),
    );

    expect(recommended.width, lessThanOrEqualTo(tile.width - 16));
    expect(
      recommended.height,
      lessThan(thrifty.height),
      reason: 'one line, a little smaller',
    );
    expect(tester.takeException(), isNull);
  });
}
