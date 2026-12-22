import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jdwm/jdwm.dart';
import 'package:jappeos_desktop_base/jappeos_desktop_base.dart';
import 'package:jappeos_desktop/src/constants.dart';
import 'package:jappeos_desktop/src/components/desktop_top_bar.dart';
import 'package:jappeos_desktop/src/desktop_menu_manager/desktop_menu_entry.dart';
import 'package:jappeos_desktop/src/desktop_menu_manager/desktop_menu_registry.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as shadcn;
import 'package:jappeos_desktop/src/components/desktop_panel_visibility.dart';
import 'package:jappeos_desktop/src/desktop_menu_manager/desktop_menu_controller.dart';

class _Menu extends DesktopMenu {
  @override
  State<_Menu> createState() => _MenuState();
}

class _MenuState extends State<_Menu> {
  @override
  Widget build(BuildContext context) => const SizedBox();
}

class _Shortcuts extends Fake implements GlobalKeybindService {
  final bindings = <LogicalKeySet, bool Function()>{};

  @override
  void register(LogicalKeySet keySet, bool Function() action) {
    bindings[keySet] = action;
  }

  @override
  void unregister(LogicalKeySet keySet, bool Function() action) {
    if (bindings[keySet] == action) bindings.remove(keySet);
  }
}

class _Entry extends DesktopMenuEntry {
  @override
  String get id => 'test';
  @override
  String get label => 'Test menu';
  @override
  DesktopMenuEntryType get type => DesktopMenuEntryType.tray;
  @override
  LogicalKeySet get shortcut => LogicalKeySet(LogicalKeyboardKey.f9);
  @override
  List<Widget> buildIcon(BuildContext context) =>
      const [SizedBox.square(dimension: 16)];
  @override
  DesktopMenu createMenu() => _Menu();
}

Future<void> event(WidgetTester tester, String method, int id,
    [Map<String, Object> data = const {}]) async {
  final done = Completer<void>();
  tester.binding.channelBuffers.push(
      'platform',
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, {
        'view_id': id,
        'protocol': 'xdg',
        ...data,
      })),
      (_) => done.complete());
  await done.future;
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('platform'), (_) async => null);
  });
  testWidgets('top bar animates on startup, fullscreen, and menu shortcuts',
      (tester) async {
    final menu = DesktopMenuController();
    final entry = _Entry();
    final registry = DesktopMenuRegistry()..register(entry);
    final keybinds = _Shortcuts();

    await tester.pumpWidget(shadcn.Theme(
      data: const shadcn.ThemeData(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: GlobalKeybindScope(
          keybinds: keybinds,
          child: WindowManager(
            monitorOverlayBuilder: (_, monitor) => DesktopPanelVisibility(
              menuController: menu,
              monitorId: monitor.id,
              dock: const SizedBox.shrink(),
              topBar:
                  DesktopTopBarNew(registry: registry, menuController: menu),
            ),
          ),
        ),
      ),
    ));
    final bar = find.byType(DesktopTopBarNew);
    final button = find.byType(DTopbarButtonNew);
    final originalButton = tester.element(button);
    double top() => tester.getTopLeft(bar).dy;
    double opacity() => tester
        .widget<FadeTransition>(
            find.ancestor(of: bar, matching: find.byType(FadeTransition)).first)
        .opacity
        .value;
    const hiddenY = -DSKTP_UI_LAYER_TOPBAR_HEIGHT;
    final half = shadcn.kDefaultDuration ~/ 2;
    expect(top(), hiddenY);
    expect(opacity(), 0);
    await tester.pump();
    await tester.pump(half);
    expect(top(), inExclusiveRange(hiddenY, 0));
    expect(opacity(), closeTo(0.5, 0.01));
    await tester.pumpAndSettle();
    expect(top(), 0);
    expect(opacity(), 1);
    final anchor =
        tester.getTopLeft(button) + Offset(tester.getSize(button).width / 2, 0);

    await event(tester, 'map_toplevel_surface', 1);
    await event(tester, 'set_toplevel_state', 1,
        {'visible': true, 'maximized': true, 'fullscreen': false});
    await tester.pumpAndSettle();
    expect(top(), 0);
    await event(tester, 'set_toplevel_state', 1,
        {'visible': true, 'maximized': false, 'fullscreen': true});
    await tester.pump(half);
    expect(top(), inExclusiveRange(hiddenY, 0));
    expect(opacity(), closeTo(0.5, 0.01));
    // The part still visible during exit must already pass input through.
    await tester.tapAt(Offset(anchor.dx, 1));
    expect(menu.currentMenu, isNull);
    await tester.pumpAndSettle();
    expect(top(), hiddenY);
    expect(opacity(), 0);
    expect(keybinds.bindings[entry.shortcut]!(), isTrue);
    await tester.pump();
    expect(menu.currentMenu, isA<_Menu>());
    expect(menu.anchorPosition, anchor);
    await tester.pump(half);
    expect(opacity(), closeTo(0.5, 0.01));
    await tester.pumpAndSettle();
    expect(top(), 0);
    expect(opacity(), 1);
    await tester.tap(button);
    await tester.pump();
    expect(menu.currentMenu, isNull);
    await tester.pump(half);
    final interrupted = top();
    expect(interrupted, inExclusiveRange(hiddenY, 0));
    expect(keybinds.bindings[entry.shortcut]!(), isTrue);
    await tester.pump();
    expect(top(), interrupted);
    await tester.pumpAndSettle();
    expect(top(), 0);
    expect(tester.element(button), same(originalButton));
    menu.closeMenu();
    await tester.pumpAndSettle();
    expect(top(), hiddenY);
    await event(tester, 'unmap_toplevel_surface', 1);
    await tester.pumpAndSettle();
    expect(top(), 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    JdwmBackendSession.shared.dispose();
    expect(keybinds.bindings, isEmpty);
    menu.dispose();
    entry.dispose();
  });

  testWidgets(
      'fullscreen panels stay hidden at screen edge; menus and focus restore them',
      (tester) async {
    final menu = DesktopMenuController();
    final managerKey = GlobalKey<WindowManagerState>();
    final panelKey = GlobalKey();
    var enters = 0;
    var clicks = 0;
    await tester.pumpWidget(shadcn.Theme(
      data: const shadcn.ThemeData(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: WindowManager(
          key: managerKey,
          monitors: const [
            MonitorConfig(id: 'main', bounds: Rect.fromLTWH(0, 0, 800, 600)),
            MonitorConfig(id: 'other', bounds: Rect.fromLTWH(800, 0, 800, 600)),
          ],
          monitorOverlayBuilder: (_, monitor) => DesktopPanelVisibility(
            monitorId: monitor.id,
            menuController: menu,
            key: ValueKey(monitor.id),
            topBar: const SizedBox.shrink(),
            dock: monitor.id == 'other'
                ? const SizedBox.expand()
                : Stack(children: [
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      height: 20,
                      child: MouseRegion(
                          key: panelKey,
                          onEnter: (_) => enters++,
                          child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => clicks++,
                              child: const SizedBox.expand())),
                    )
                  ]),
          ),
        ),
      ),
    ));
    final panelElement = panelKey.currentContext;
    bool hidden([String id = 'main']) {
      final panels = find.byKey(ValueKey(id));
      final dock = tester.widget<Offstage>(find.descendant(
          of: panels, matching: find.byType(Offstage), skipOffstage: false));
      final bar = tester.widget<DesktopPanelTransition>(find.descendant(
          of: panels, matching: find.byType(DesktopPanelTransition)));
      expect(bar.visible, !dock.offstage, reason: 'Panel visibility on $id');
      return dock.offstage;
    }

    await event(tester, 'commit_toplevel_surface', 1,
        {'has_decoration': true, 'decoration': 2});
    await event(tester, 'map_toplevel_surface', 1);
    expect(hidden(), isFalse);
    await event(tester, 'set_toplevel_state', 1,
        {'visible': true, 'maximized': false, 'fullscreen': true});
    expect(hidden(), isTrue);
    expect(hidden('other'), isFalse);
    final client = managerKey.currentState!.clientWindow(1)!;
    client.monitorId = 'other';
    await tester.pump();
    expect(hidden(), isFalse);
    expect(hidden('other'), isTrue);
    client.monitorId = 'main';
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(400, 300));
    await mouse.moveTo(const Offset(400, 599));
    await tester.pump();
    expect(enters, 0);
    expect(hidden(), isTrue);
    await tester.tapAt(const Offset(400, 599));
    expect(clicks, 0);
    menu.openMenu(_Menu());
    await tester.pump();
    expect(hidden(), isFalse);
    expect(panelKey.currentContext, same(panelElement));
    menu.closeMenu();
    await tester.pump();
    expect(hidden(), isTrue);
    await event(tester, 'commit_toplevel_surface', 2,
        {'has_decoration': true, 'decoration': 2});
    await event(tester, 'map_toplevel_surface', 2);
    expect(hidden(), isFalse);
    final manager = managerKey.currentState!;
    manager.requestFocus(
        manager.getAllWindows().firstWhere((w) => w.backendViewId == 1));
    await tester.pump();
    expect(hidden(), isTrue);
    await event(tester, 'set_toplevel_state', 1,
        {'visible': true, 'maximized': false, 'fullscreen': false});
    expect(hidden(), isFalse);
    await event(tester, 'set_toplevel_state', 1,
        {'visible': true, 'maximized': false, 'fullscreen': true});
    expect(hidden(), isTrue);
    await event(tester, 'unmap_toplevel_surface', 1);
    expect(hidden(), isFalse);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    JdwmBackendSession.shared.dispose();
    menu.dispose();
  });
}
