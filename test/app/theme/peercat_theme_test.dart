import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_theme.dart';

void main() {
  /// The visible sizes of common controls, without the padding that makes
  /// touch targets larger than what they draw.
  Future<Map<String, Size>> pumpControls(WidgetTester tester) async {
    final controls = <String, Widget>{
      'filled': FilledButton(onPressed: () {}, child: const Text('Add')),
      'outlined': OutlinedButton(onPressed: () {}, child: const Text('Skip')),
      'text': TextButton(onPressed: () {}, child: const Text('All')),
      'chip': FilterChip(label: const Text('Finished'), onSelected: (_) {}),
      'icon': IconButton(onPressed: () {}, icon: const Icon(Icons.search)),
    };
    await tester.pumpWidget(
      MaterialApp(
        theme: PeercatTheme.light(),
        home: Scaffold(
          body: Column(
            crossAxisAlignment: .start,
            children: [
              for (final MapEntry(:key, :value) in controls.entries)
                KeyedSubtree(key: ValueKey(key), child: value),
              const ListTile(
                title: Text('Notifications'),
                subtitle: Text('Finished, errors, captchas'),
              ),
            ],
          ),
        ),
      ),
    );
    return {
      for (final name in controls.keys)
        name: tester.getSize(
          find
              .descendant(
                of: find.byKey(ValueKey(name)),
                matching: find.byType(Material),
              )
              .first,
        ),
      'tile': tester.getSize(find.byType(ListTile)),
    };
  }

  testWidgets('controls are touch-sized on phones', (tester) async {
    final sizes = await pumpControls(tester);

    expect(sizes['filled']!.height, 48);
    expect(sizes['outlined']!.height, 48);
    expect(sizes['text']!.height, 48);
    expect(sizes['chip']!.height, 40);
    expect(sizes['icon'], const Size.square(44));
    expect(sizes['tile']!.height, 56);
  }, variant: const TargetPlatformVariant({.android, .iOS}));

  testWidgets(
    'buttons are pointer-sized on desktops while chips and lists keep '
    'their size',
    (tester) async {
      final sizes = await pumpControls(tester);

      expect(sizes['filled']!.height, 34);
      expect(sizes['outlined']!.height, 34);
      expect(sizes['text']!.height, 34);
      expect(sizes['chip']!.height, 40);
      expect(sizes['icon'], const Size.square(34));
      expect(sizes['tile']!.height, 56);
    },
    variant: TargetPlatformVariant.desktop(),
  );
}
