import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jdwm/jdwm.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as shadcn;
import 'package:jappeos_desktop/src/components/desktop_application_item.dart';
import 'package:jappeos_desktop/src/components/desktop_dock.dart';
import 'package:jappeos_desktop/src/desktop_menu_manager/desktop_menu_controller.dart';
import 'package:jappeos_desktop/src/desktop_menu_manager/desktop_menu_registry.dart';
import 'package:jappeos_desktop/src/provider/application_icon_service.dart';
import 'package:jappeos_desktop/src/provider/application_resolver.dart';
import 'package:jappeos_desktop/src/provider/desktop_entry_provider.dart';

class _Catalog extends ChangeNotifier implements DesktopEntryProvider {
  @override
  final icons = ApplicationIconService((_) async => null);

  @override
  final resolver = ApplicationResolver({});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a title update rebuilds only its dock group', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('platform'), (_) async => null);
    final menu = DesktopMenuController();
    final catalog = _Catalog();
    final dock = DesktopDock(
        registry: DesktopMenuRegistry(), menuController: menu, autoHide: false);
    await tester.pumpWidget(ChangeNotifierProvider<DesktopEntryProvider>.value(
      value: catalog,
      child: shadcn.ShadcnApp(
          home: WindowManager(monitorOverlayBuilder: (_, __) => dock)),
    ));

    Future<void> event(String method, int id,
        [Map<String, Object> data = const {}]) async {
      final done = Completer<void>();
      tester.binding.channelBuffers.push(
          'platform',
          const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, {'view_id': id, 'protocol': 'xdg', ...data})),
          (_) => done.complete());
      await done.future;
      await tester.pump();
      await tester.pump();
    }

    for (final id in [1, 2]) {
      await event('map_toplevel_surface', id);
    }
    DesktopApplicationItem item(int id) => tester
        .widgetList<DesktopApplicationItem>(find.byType(DesktopApplicationItem))
        .firstWhere((item) => item.application?.window?.viewId == id);
    final previous = item(2);
    await event('set_toplevel_title', 1, {'title': 'New title'});
    expect(item(1).application!.title, 'New title');
    expect(item(2), same(previous));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    JdwmBackendSession.shared.dispose();
    menu.dispose();
    catalog.dispose();
  });
}
