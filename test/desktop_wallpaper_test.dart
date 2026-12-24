import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jappeos_desktop/src/components/desktop_wallpaper.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' show kDefaultDuration;

class _Wallpaper extends ImageProvider<_Wallpaper> {
  final frame = Completer<ImageInfo>();

  @override
  Future<_Wallpaper> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Wallpaper key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(frame.future);
}

void main() {
  Widget host(_Wallpaper image) => Directionality(
        textDirection: TextDirection.ltr,
        child: DesktopWallpaper(image: image),
      );

  double opacity(WidgetTester tester, _Wallpaper image) => tester
      .widget<Opacity>(find.descendant(
          of: find.byKey(ValueKey<ImageProvider>(image)),
          matching: find.byType(Opacity)))
      .opacity;

  Future<void> deliver(WidgetTester tester, _Wallpaper image) async {
    final pixels =
        await tester.runAsync(() => createTestImage(width: 4, height: 3));
    image.frame.complete(ImageInfo(image: pixels!));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('startup fades in even from cache and rebuilds do not restart it',
      (tester) async {
    final image = _Wallpaper();
    await tester.pumpWidget(host(image));
    await tester.pump(kDefaultDuration);
    expect(find.byType(RawImage), findsNothing);
    await deliver(tester, image);
    expect(opacity(tester, image), 0);
    await tester.pump(kDefaultDuration ~/ 2);
    expect(opacity(tester, image), closeTo(0.5, 0.01));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(image));
    expect(opacity(tester, image), 1);
    expect(tester.widget<RawImage>(find.byType(RawImage)).fit, BoxFit.cover);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host(image));
    expect(opacity(tester, image), 0);
    await tester.pumpAndSettle();
    expect(opacity(tester, image), 1);
  });

  testWidgets('keeps the previous wallpaper until the latest image fades in',
      (tester) async {
    final first = _Wallpaper(), skipped = _Wallpaper(), last = _Wallpaper();
    await tester.pumpWidget(host(first));
    await deliver(tester, first);
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(skipped));
    await tester.pumpWidget(host(last));
    await deliver(tester, skipped);
    await tester.pump(kDefaultDuration);
    expect(find.byType(RawImage), findsOneWidget);
    expect(opacity(tester, first), 1);
    await deliver(tester, last);
    expect(opacity(tester, last), 0);
    await tester.pump(kDefaultDuration ~/ 2);
    expect(opacity(tester, first), 1);
    expect(opacity(tester, last), closeTo(0.5, 0.01));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(opacity(tester, last), 1);
  });

  testWidgets(
      'a new selection during a fade does not interrupt the visible image',
      (tester) async {
    final first = _Wallpaper(), next = _Wallpaper();
    await tester.pumpWidget(host(first));
    await deliver(tester, first);
    await tester.pump(kDefaultDuration ~/ 2);
    await tester.pumpWidget(host(next));
    expect(opacity(tester, first), closeTo(0.5, 0.01));
    await tester.pumpAndSettle();
    expect(opacity(tester, first), 1);
    await deliver(tester, next);
    expect(opacity(tester, next), 0);
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(opacity(tester, next), 1);
  });
}
