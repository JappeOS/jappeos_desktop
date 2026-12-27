import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:freedesktop_desktop_entry/freedesktop_desktop_entry.dart';
import 'package:jappeos_desktop/src/provider/dock_provider.dart';
import 'package:jappeos_desktop/src/provider/gpu_info_provider.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jdwm/jdwm.dart';
import 'package:jdwm/src/ui/common/window_motion.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as shadcn;
import 'package:jappeos_desktop/src/components/application_icon.dart';
import 'package:jappeos_desktop/src/components/desktop_application_item.dart';
import 'package:jappeos_desktop/src/components/desktop_dock.dart';
import 'package:jappeos_desktop/src/desktop_menu_manager/desktop_menu_controller.dart';
import 'package:jappeos_desktop/src/desktop_menu_manager/desktop_menu_registry.dart';
import 'package:jappeos_desktop/src/provider/application_icon_service.dart';
import 'package:jappeos_desktop/src/provider/application_resolver.dart';
import 'package:jappeos_desktop/src/provider/desktop_entry_provider.dart';

class _Catalog extends ChangeNotifier implements DesktopEntryProvider {
  static final appIds = List.generate(28, (i) => 'app$i.desktop');
  @override
  final icons = ApplicationIconService((_) async => null);

  @override
  final resolver = ApplicationResolver({
    for (final id in appIds)
      id: DesktopEntry.parse(
          '[Desktop Entry]\nType=Application\nName=$id\nExec=app\n'),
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

MemoryImage _shellIcon() => MemoryImage(base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='));

WindowEntry _shellWindow() => WindowEntry(
      title: 'Firefox',
      icon: _shellIcon(),
      content: const SizedBox.expand(),
    );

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

  testWidgets('shell windows have independent dock items without a backend',
      (tester) async {
    final menu = DesktopMenuController();
    final catalog = _Catalog();
    final pins = DockProvider(file..writeAsStringSync('[]'));
    final manager = GlobalKey<WindowManagerState>();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<DesktopEntryProvider>.value(value: catalog),
        ChangeNotifierProvider<DockProvider>.value(value: pins),
      ],
      child: shadcn.ShadcnApp(
        home: shadcn.SortableLayer(
          child: WindowManager(
            key: manager,
            enableZenithBackend: false,
            monitorOverlayBuilder: (_, __) => DesktopDock(
              registry: DesktopMenuRegistry(),
              menuController: menu,
              autoHide: false,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final wm = manager.currentState!;
    final first = _shellWindow();
    final second = _shellWindow();
    wm.pushWindow(first);
    await tester.pumpAndSettle();
    wm.pushWindow(second);
    await tester.pumpAndSettle();
    expect(wm.managedWindowIds.value, isEmpty);
    final items = find.byWidgetPredicate((widget) =>
        widget is DesktopApplicationItem &&
        widget.application?.localIcon != null);
    expect(items, findsNWidgets(2));
    final left = items.first;
    final right = items.last;
    DesktopApplicationItem item(Finder finder) =>
        tester.widget<DesktopApplicationItem>(finder);
    expect(item(left).itemState, DesktopApplicationItemState.open);
    expect(item(right).itemState, DesktopApplicationItemState.focused);
    expect(item(left).application!.desktopId, isNull);
    final original = tester.element(left);
    final other = item(right);
    first.title = 'Updated';
    first.icon = _shellIcon();
    await tester.pump();
    expect(item(left).application!.title, 'Updated');
    expect(tester.element(left), same(original));
    expect(item(right), same(other));
    final image = find.descendant(of: left, matching: find.byType(Image));
    expect(tester.widget<Image>(image).image, same(first.icon));

    await tester.tap(left);
    await tester.pumpAndSettle();
    expect(wm.activeWindowId.value, first.id);
    expect(item(left).itemState, DesktopApplicationItemState.focused);
    expect(item(right).itemState, DesktopApplicationItemState.open);
    final motion =
        find.byWidgetPredicate((w) => w is WindowMotion && w.id == first.id);
    expect(
        tester
            .widget<WindowMotion>(motion)
            .motions
            .resolve(first.id, tester.renderObject<RenderBox>(motion)),
        tester.getRect(left));

    await wm.requestMinimize(first.id);
    await tester.pumpAndSettle();
    expect(item(left).itemState, DesktopApplicationItemState.open);
    await tester.tap(left);
    await tester.pumpAndSettle();
    expect(first.minimized, isFalse);
    expect(wm.activeWindowId.value, first.id);

    Future<void> quit() async {
      final mouse = await tester.startGesture(tester.getCenter(left),
          kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
      await mouse.up();
      await mouse.removePointer();
      // The popover tracks its anchor with a continuous ticker while open.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Launch'), findsNothing);
      expect(find.text('Pin to Dock'), findsNothing);
      await tester.tap(find.text('Quit'));
      await tester.pumpAndSettle();
      expect(find.text('Quit'), findsNothing);
    }

    var closeAttempts = 0;
    first.onCloseRequested = () {
      closeAttempts++;
      return false;
    };
    await quit();
    expect(closeAttempts, 1);
    expect(items, findsNWidgets(2));
    first.onCloseRequested = null;
    await quit();
    expect(items, findsOneWidget);
    expect(wm.windowById(first.id), isNull);
    first.title = 'Closed';
    await wm.requestClose(second.id);
    await tester.pumpAndSettle();
    expect(items, findsNothing);
    expect(pins.ids, isEmpty);
    await tester.pumpWidget(const SizedBox());
    first.dispose();
    second.dispose();
    menu.dispose();
    catalog.dispose();
    pins.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('a crowded dock scrolls only its apps and updates both edges',
      (tester) async {
    final ids = _Catalog.appIds;
    file.writeAsStringSync(jsonEncode(ids));
    final pins = DockProvider(file);
    final catalog = _Catalog();
    final menu = DesktopMenuController();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<DesktopEntryProvider>.value(value: catalog),
        ChangeNotifierProvider<DockProvider>.value(value: pins),
        ChangeNotifierProvider<GpuInfoProvider>.value(value: _Gpu()),
      ],
      child: shadcn.ShadcnApp(
        home: shadcn.SortableLayer(
          child: WindowManager(
            monitorOverlayBuilder: (_, __) => DesktopDock(
              registry: DesktopMenuRegistry(),
              menuController: menu,
              autoHide: false,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final launcher = find.byKey(const ValueKey('dock-launcher'));
    final left = find.byKey(const ValueKey('dock-scroll-left'));
    final right = find.byKey(const ValueKey('dock-scroll-right'));
    final apps = find.byType(ApplicationIcon);
    final origin = tester.getCenter(launcher);
    final start = tester.getCenter(apps.first);
    expect(apps, findsNWidgets(ids.length));
    expect(origin.dx, greaterThan(0));
    expect(left, findsNothing);
    expect(right, findsOneWidget);
    expect(tester.getRect(right).right, lessThanOrEqualTo(800));

    await tester.tap(right);
    await tester.pumpAndSettle();
    expect(tester.getCenter(launcher), origin);
    expect(tester.getCenter(apps.first).dx, lessThan(start.dx));
    expect(left, findsOneWidget);
    expect(right, findsOneWidget);

    await tester.sendEventToBinding(const PointerScrollEvent(
      position: Offset(400, 560),
      scrollDelta: Offset(0, 3000),
    ));
    await tester.pumpAndSettle();
    expect(left, findsOneWidget);
    expect(right, findsNothing);
    expect(tester.getRect(apps.last).right, lessThanOrEqualTo(800));
    await tester.tap(left);
    await tester.pumpAndSettle();
    expect(right, findsOneWidget);

    final originalSize = tester.view.physicalSize;
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize =
        Size(2400 * tester.view.devicePixelRatio, originalSize.height);
    await tester.pumpAndSettle();
    expect(left, findsNothing);
    expect(right, findsNothing);
    tester.view.physicalSize = originalSize;
    await tester.pumpAndSettle();
    expect(left, findsNothing);
    expect(right, findsOneWidget);
    expect(tester.getCenter(apps.first), start);

    for (final id in ids.skip(2)) {
      pins.unpin(id);
    }
    await tester.pumpAndSettle();
    expect(left, findsNothing);
    expect(right, findsNothing);
    expect(tester.getCenter(launcher).dx, greaterThan(origin.dx));
    expect(tester.getCenter(apps.first).dx, closeTo(400, 1));
    await tester.pumpWidget(const SizedBox());
    JdwmBackendSession.shared.dispose();
    menu.dispose();
    catalog.dispose();
    pins.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('dock reacts during a window drag and keeps its minimize targets',
      (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('platform'), (_) async => null);
    final menu = DesktopMenuController();
    final catalog = _Catalog();
    final manager = GlobalKey<WindowManagerState>();
    file.writeAsStringSync('[]');
    final pins = DockProvider(file);
    final autoHide = ValueNotifier(false);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<DesktopEntryProvider>.value(value: catalog),
        ChangeNotifierProvider<DockProvider>.value(value: pins),
        ChangeNotifierProvider<GpuInfoProvider>.value(value: _Gpu()),
      ],
      child: shadcn.ShadcnApp(
        home: shadcn.SortableLayer(
            child: WindowManager(
          key: manager,
          monitorOverlayBuilder: (_, __) => ValueListenableBuilder<bool>(
            valueListenable: autoHide,
            builder: (_, hide, __) => DesktopDock(
              registry: DesktopMenuRegistry(),
              menuController: menu,
              autoHide: hide,
            ),
          ),
        )),
      ),
    ));

    final launcher = find.byKey(const ValueKey('dock-launcher'));
    final fade = find
        .ancestor(of: launcher, matching: find.byType(FadeTransition))
        .first;
    double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
    final startY = tester.getCenter(launcher).dy;
    expect(opacity(), 0);
    await tester.pump();
    await tester.pump(shadcn.kDefaultDuration ~/ 2);
    final halfwayY = tester.getCenter(launcher).dy;
    expect(halfwayY, lessThan(startY));
    expect(opacity(), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(tester.getCenter(launcher).dy, lessThan(halfwayY));
    expect(opacity(), 1);

    Future<void> event(String method, int id,
        [Map<String, Object> args = const {}]) async {
      final done = Completer<void>();
      tester.binding.channelBuffers.push(
          'platform',
          const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, {'view_id': id, 'protocol': 'xdg', ...args})),
          (_) => done.complete());
      await done.future;
      await tester.pumpAndSettle();
    }

    Rect? target(int view) {
      final id = manager.currentState!.clientWindow(view)!.id;
      final finder =
          find.byWidgetPredicate((w) => w is WindowMotion && w.id == id);
      return tester
          .widget<WindowMotion>(finder)
          .motions
          .resolve(id, tester.renderObject<RenderBox>(finder));
    }

    await event('map_toplevel_surface', 1);
    await event('set_toplevel_app_id', 1, {'app_id': 'firefox'});
    final firefox = find.byWidgetPredicate((widget) =>
        widget is DesktopApplicationItem &&
        widget.application?.desktopId == 'firefox.desktop');
    final shown = tester.getRect(firefox);
    final entry = manager.currentState!.clientWindow(1)!;
    entry.windowRect =
        Rect.fromLTWH(shown.center.dx - 120, shown.top - 240, 240, 160);
    autoHide.value = true;
    await tester.pumpAndSettle();
    final hidden = find.byKey(const ValueKey('dockHidden'));
    expect(hidden, findsNothing);

    final drag = await tester
        .startGesture(entry.windowRect.centerRight + const Offset(3, 0));
    await event('interactive_move', 1);
    Future<void> moveBy(double dy) async {
      await drag.moveBy(Offset(0, dy));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump();
    }

    await moveBy(100);
    expect(hidden, findsOneWidget);
    await moveBy(-100);
    expect(hidden, findsNothing);
    await moveBy(100);
    expect(hidden, findsOneWidget);
    await drag.up();
    await event('set_toplevel_state', 1, {'maximized': true, 'visible': true});
    expect(target(1), shown);
    await event('map_toplevel_surface', 2);
    await event('set_toplevel_state', 2, {'maximized': true, 'visible': true});
    final second = target(2);
    expect(second, isNotNull);
    expect(second!.left, greaterThan(target(1)!.left));
    expect(second.top, shown.top);
    await event('set_toplevel_app_id', 2, {'app_id': 'firefox'});
    expect(target(2), shown);
    expect(target(1), shown);

    // A shell window with the same title stays separate. Its own bounds
    // determine auto-hide even when maximized native clients are behind it.
    final wm = manager.currentState!;
    final local = _shellWindow();
    wm.pushWindow(local);
    await tester.pumpAndSettle();
    local.windowRect = const Rect.fromLTWH(100, 100, 250, 200);
    await tester.pumpAndSettle();
    final shell = find.byWidgetPredicate((widget) =>
        widget is DesktopApplicationItem &&
        widget.application?.localIcon != null);
    expect(wm.activeWindowId.value, local.id);
    expect(hidden, findsNothing);
    expect(tester.widget<DesktopApplicationItem>(shell).itemState,
        DesktopApplicationItemState.focused);
    expect(tester.widget<DesktopApplicationItem>(firefox).itemState,
        DesktopApplicationItemState.open);
    await tester.tap(firefox);
    await tester.pumpAndSettle();
    expect(wm.activeWindowId.value,
        anyOf(wm.clientWindow(1)!.id, wm.clientWindow(2)!.id));
    expect(tester.widget<DesktopApplicationItem>(shell).itemState,
        DesktopApplicationItemState.open);
    await wm.requestClose(local.id);
    await tester.pumpAndSettle();
    expect(shell, findsNothing);
    expect(target(1), shown);
    local.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    JdwmBackendSession.shared.dispose();
    menu.dispose();
    catalog.dispose();
    autoHide.dispose();
    pins.dispose();
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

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
          home: shadcn.SortableLayer(
              child: WindowManager(monitorOverlayBuilder: (_, __) => dock))),
    ));
    await tester.pumpAndSettle();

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

    final wm = tester.state<WindowManagerState>(find.byType(WindowManager));
    final first = wm.clientWindow(1)!;
    await wm.requestMinimize(first.id);
    await event(
        'set_toplevel_state', 1, {'visible': false, 'maximized': false});
    await tester.pumpAndSettle();
    expect(wm.activeWindowId.value, wm.clientWindow(2)!.id);

    await tester.tap(icon(1));
    await tester.pump();
    await event('set_toplevel_state', 1, {'visible': true, 'maximized': false});
    await tester.pumpAndSettle();
    expect(wm.activeWindowId.value, first.id);
    expect(item(1).itemState, DesktopApplicationItemState.focused);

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
    final pinnedIcon =
        find.descendant(of: firefox, matching: find.byType(ApplicationIcon));
    final beforeLaunch = tester.element(pinnedIcon);
    await tester.tap(firefox);
    expect(catalog.launched, same(catalog.resolver.forEntry('firefox').entry));
    await event('map_toplevel_surface', 4);
    await event('set_toplevel_app_id', 4, {'app_id': 'firefox'});
    expect(firefox, findsOneWidget);
    expect(tester.element(pinnedIcon), same(beforeLaunch));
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
