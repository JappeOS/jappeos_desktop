import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jappeos_desktop/src/components/desktop_application_item.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

void main() {
  testWidgets('dock icon recovers when the menu opens during a secondary press',
      (tester) async {
    final open = ValueNotifier(false);
    addTearDown(open.dispose);
    const icon = SizedBox.square(dimension: 32);
    await tester.pumpWidget(ShadcnApp(
      home: Center(
        child: DesktopApplicationContextMenuScope(
          isOpen: open,
          child: DesktopApplicationItem.custom(child: icon),
        ),
      ),
    ));
    final target = find.byWidget(icon);
    double width() =>
        (tester.getTopRight(target) - tester.getTopLeft(target)).dx;
    final original = width();
    final press = await tester.startGesture(tester.getCenter(target),
        kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    open.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(width(), closeTo(original * 0.7, 0.01));
    await press.up();
    await tester.pumpAndSettle();
    expect(width(), closeTo(original, 0.01));
    open.value = false;
    await tester.pumpAndSettle();
    expect(width(), closeTo(original, 0.01));
  });
}
