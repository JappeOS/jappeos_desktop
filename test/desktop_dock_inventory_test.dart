import 'dart:async';
import 'dart:io';
import 'package:freedesktop_desktop_entry/freedesktop_desktop_entry.dart';
import 'package:jappeos_desktop/src/provider/dock_provider.dart';
import 'package:jappeos_desktop/src/provider/gpu_info_provider.dart';
import 'package:flutter/gestures.dart';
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
  final resolver = ApplicationResolver({
    'firefox.desktop': DesktopEntry.parse(
        '[Desktop Entry]\nType=Application\nName=Firefox\nExec=firefox\n'),
  });

  DesktopEntry? launched;

  @override
  Future<bool> launchDesktopEntry(
      DesktopEntry desktopEntry, GpuInfoProvider gpuInfoProvider,
      {String action = '', Map<String, String> environment = const {}}) async {
    launched = desktopEntry;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Gpu extends Fake with ChangeNotifier implements GpuInfoProvider {
  @override
  bool get hasDiscreteGpu => false;
}

void main() {
  late File file;
  setUp(() {
    final temp = Directory.systemTemp.createTempSync('dock_pins_test');
    addTearDown(() => temp.deleteSync(recursive: true));
    file = File('${temp.path}/pins.json');
  });

  test('first run loads default pins and unpinning all persists across reload',
      () {
    final pins = DockProvider(file);
    expect(pins.ids, [
      'org.jappeos.jappeos_terminal',
      'org.jappeos.jappeos_software_center',
      'org.jappeos.jappeos_settings',
      'chromium',
    ]);
    for (final id in pins.ids) {
      pins.unpin(id);
    }
    expect(DockProvider(file).ids, isEmpty);
  });

  test('saved pin order survives reload and retains unavailable pins', () {
    file.writeAsStringSync('[]');
    final pins = DockProvider(file)
      ..pin('editor.desktop')
      ..pin('missing.desktop')
      ..pin('browser.desktop')
      ..reorderVisible(['browser.desktop', 'editor.desktop']);
    expect(DockProvider(file).ids,
        ['browser.desktop', 'missing.desktop', 'editor.desktop']);
    pins.unpin('browser.desktop');
    expect(DockProvider(file).ids, ['missing.desktop', 'editor.desktop']);
  });

  testWidgets(
      'dock groups update independently and keep their order across focus changes',
      (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('platform'), (_) async => null);
    final menu = DesktopMenuController();
    final catalog = _Catalog();
    final dock = DesktopDock(
        registry: DesktopMenuRegistry(), menuController: menu, autoHide: false);
    file.writeAsStringSync('[]');
    final pins = DockProvider(file);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<DesktopEntryProvider>.value(value: catalog),
        ChangeNotifierProvider<DockProvider>.value(value: pins),
        ChangeNotifierProvider<GpuInfoProvider>.value(value: _Gpu()),
      ],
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
    Finder icon(int id) => find.byWidgetPredicate((widget) =>
        widget is DesktopApplicationItem &&
        widget.application?.window?.viewId == id);
    double x(int id) => tester.getCenter(icon(id)).dx;
    Future<void> checkContextMenu(int id) async {
      await tester.tap(icon(id),
          pointer: 42,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Quit'), findsOneWidget);
      expect(find.text('Launch'), findsNothing);
      await tester.tapAt(const Offset(10, 10),
          pointer: 42, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.text('Quit'), findsNothing);
    }

    await checkContextMenu(1);
    await tester.tap(icon(1));
    await tester.pumpAndSettle();
    expect(item(1).itemState, DesktopApplicationItemState.focused);
    expect(x(1), lessThan(x(2)));

    final start = tester.getCenter(icon(2));
    final end = tester.getCenter(icon(1)) - const Offset(10, 0);
    final drag = await tester.startGesture(start);
    await drag.moveBy(const Offset(0, -20));
    await tester.pump();
    await drag.moveTo(end);
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    expect(x(2), lessThan(x(1)));

    await checkContextMenu(2);
    await tester.tap(icon(2));
    await tester.pumpAndSettle();
    await event('map_toplevel_surface', 3);
    expect(x(2), lessThan(x(1)));
    expect(x(1), lessThan(x(3)));
    await event('set_toplevel_app_id', 2, {'app_id': 'firefox'});
    expect(x(2), lessThan(x(1)));
    Future<void> choose(Finder app, String label) async {
      await tester.tap(app,
          pointer: 42,
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await choose(icon(2), 'Pin to Dock');
    expect(DockProvider(file).ids, ['firefox.desktop']);
    await event('unmap_toplevel_surface', 2);
    expect(icon(2), findsNothing);
    final firefox = find.byWidgetPredicate((widget) =>
        widget is DesktopApplicationItem &&
        widget.application?.desktopId == 'firefox.desktop');
    expect(tester.widget<DesktopApplicationItem>(firefox).itemState,
        DesktopApplicationItemState.none);
    expect(tester.getCenter(firefox).dx, lessThan(x(1)));
    await tester.tap(firefox);
    expect(catalog.launched, same(catalog.resolver.forEntry('firefox').entry));
    await event('map_toplevel_surface', 4);
    await event('set_toplevel_app_id', 4, {'app_id': 'firefox'});
    expect(firefox, findsOneWidget);
    expect(x(4), lessThan(x(1)));
    await choose(icon(4), 'Unpin from Dock');
    expect(DockProvider(file).ids, isEmpty);
    expect(icon(4), findsOneWidget);
    await event('unmap_toplevel_surface', 4);
    expect(firefox, findsNothing);
    pins.pin('firefox.desktop');
    await tester.pump();
    await choose(firefox, 'Unpin from Dock');
    expect(firefox, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    JdwmBackendSession.shared.dispose();
    menu.dispose();
    catalog.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
