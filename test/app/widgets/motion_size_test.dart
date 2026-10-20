import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/widgets/motion.dart';

void main() {
  Widget box(double height, {required bool reduced}) => MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: MotionSize(
          duration: const Duration(milliseconds: 200),
          child: SizedBox(width: 10, height: height),
        ),
      ),
    ),
  );

  testWidgets('follows a size change at once with reduced motion, and over '
      'its duration otherwise', (tester) async {
    double height() => tester.getSize(find.byType(MotionSize)).height;

    await tester.pumpWidget(box(10, reduced: true));
    await tester.pumpWidget(box(50, reduced: true));
    expect(height(), 50);

    await tester.pumpWidget(box(10, reduced: false));
    await tester.pumpWidget(box(50, reduced: false));
    await tester.pump(const Duration(milliseconds: 100));
    expect(height(), allOf(greaterThan(10), lessThan(50)));
    await tester.pumpAndSettle();
    expect(height(), 50);
  });
}
