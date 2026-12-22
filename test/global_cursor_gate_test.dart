import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jappeos_desktop/src/components/global_cursor_gate.dart';
import 'package:jdwm/jdwm.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as shadcn;

void main() {
  testWidgets('busy cursor changes keep the desktop and wallpaper mounted',
      (tester) async {
    final startup = Completer<void>();
    final initialized = Future<void>.value();
    final manager = GlobalKey<WindowManagerState>();
    const wallpaper = ValueKey('wallpaper');
    displayBusy(startup.future);
    await tester.pumpWidget(GlobalCursorGate(
      child: shadcn.ShadcnApp(
        home: WindowManager(
          key: manager,
          enableZenithBackend: false,
          monitorBuilder: (_, __) => FutureBuilder<void>(
            future: initialized,
            builder: (_, snapshot) =>
                snapshot.connectionState == ConnectionState.done
                    ? const ColoredBox(key: wallpaper, color: Color(0xff336699))
                    : const SizedBox.shrink(),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final background = tester.element(find.byKey(wallpaper));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));

    void checkFrame(MouseCursor cursor) {
      expect(tester.element(find.byKey(wallpaper)), same(background));
      expect(tester.state<NavigatorState>(find.byType(Navigator)),
          same(navigator));
      expect(
          tester
              .widget<MouseRegion>(find.ancestor(
                of: find.byType(shadcn.ShadcnApp),
                matching: find.byType(MouseRegion),
              ))
              .cursor,
          cursor);
    }

    checkFrame(SystemMouseCursors.progress);
    startup.complete();
    await tester.idle();
    await tester.pump();
    checkFrame(MouseCursor.defer);

    final launch = Completer<void>();
    final refresh = Completer<void>();
    displayBusy(launch.future);
    await tester.idle();
    await tester.pump();
    checkFrame(SystemMouseCursors.progress);
    displayBusy(refresh.future);
    launch.complete();
    await tester.idle();
    await tester.pump();
    checkFrame(SystemMouseCursors.progress);
    refresh.completeError(StateError('refresh failed'));
    await tester.idle();
    await tester.pump();
    checkFrame(MouseCursor.defer);
  });
}
