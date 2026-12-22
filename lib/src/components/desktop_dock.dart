//  JappeOS-Desktop, The desktop environment for JappeOS.
//  Copyright (C) 2026  The JappeOS team.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU Affero General Public License as
//  published by the Free Software Foundation, either version 3 of the
//  License, or (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU Affero General Public License for more details.
//
//  You should have received a copy of the GNU Affero General Public License
//  along with this program.  If not, see <https://www.gnu.org/licenses/>.

// ignore_for_file: library_private_types_in_public_api

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:jdwm/jdwm.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

import '../desktop_menu_manager/desktop_menu_controller.dart';
import '../desktop_menu_manager/desktop_menu_registry.dart';
import '../desktop_menu_manager/menus/launcher_menu.dart';
import '../provider/desktop_entry_provider.dart';
import '../provider/dock_provider.dart';
import '../provider/application_resolver.dart';
import 'desktop_application_item.dart';
import 'desktop_container.dart';

/// The dock that shows pinned and open apps.
class DesktopDock extends StatefulWidget {
  final DesktopMenuRegistry registry;
  final DesktopMenuController menuController;
  final bool autoHide;

  const DesktopDock({
    super.key,
    required this.registry,
    required this.menuController,
    this.autoHide = true,
  });

  @override
  _DesktopDockState createState() => _DesktopDockState();
}

class _DesktopDockState extends State<DesktopDock> {
  static const _kAnimDuration = kDefaultDuration;

  final GlobalKey _dockShownKey = GlobalKey();
  final GlobalKey _dockContentKey = GlobalKey();
  final _viewportKey = GlobalKey();
  final _iconKeys = <String, GlobalKey>{};
  VoidCallback? _unregisterTargets;
  bool _showDock = false;
  bool _hoveringDock = false;
  int _openContextMenus = 0;
  bool _focusedWindowIntersectsDock = false;
  bool _intersectionRecomputeScheduled = false;
  WindowManagerState? _observedWm;
  DesktopEntryProvider? _desktopEntries;
  late DockProvider _pins;
  List<String>? _pinIds;
  final _pinnedApps = <String, ResolvedApplication>{};
  WindowEntry? _focusedWindow;
  Rect? _dockRect;
  final _unsubscribe = <int, VoidCallback>{};
  final _applications = <int, ResolvedApplication>{};
  final _groups = <String, ValueNotifier<DockEntry>>{};
  var _members = <String, List<int>>{};
  List<SortableData<String>> _order = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bindWindowManager());
    _scheduleIntersectionRecompute();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final entries = context.read<DesktopEntryProvider>();
    final changedCatalog = !identical(entries, _desktopEntries);

    if (changedCatalog) {
      _desktopEntries?.removeListener(_refreshCatalog);
      _desktopEntries = entries;
      entries.addListener(_refreshCatalog);
    }

    _pins = context.watch<DockProvider>();
    final pinsChanged = !identical(_pins.ids, _pinIds);
    _pinIds = _pins.ids;

    if (changedCatalog) {
      _refreshCatalog();
    } else if (pinsChanged) {
      _resolvePins();
      if (_observedWm != null) {
        _syncGroups(refreshAll: true);
      }
    }

    _bindWindowManager();
  }

  @override
  void didUpdateWidget(covariant DesktopDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.autoHide != widget.autoHide) {
      _refreshDockVisibility();
    }
  }

  @override
  void dispose() {
    _desktopEntries?.removeListener(_refreshCatalog);
    _unbind();
    for (final group in _groups.values) {
      group.dispose();
    }
    _focusedWindow?.removeGeometryListener(_scheduleIntersectionRecompute);
    super.dispose();
  }

  void _bindWindowManager() {
    if (!mounted) {
      return;
    }
    final wm = WindowManager.of(context);
    if (wm == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _bindWindowManager());
      return;
    }
    if (identical(_observedWm, wm)) {
      return;
    }
    _unbind();
    _observedWm = wm;
    _unregisterTargets = wm.registerMinimizeTargetResolver(_minimizeTarget);
    wm.managedWindowIds.addListener(_syncMembership);
    wm.activeWindowId.addListener(_syncFocus);
    _syncMembership();
  }

  void _unbind() {
    _unregisterTargets?.call();
    _unregisterTargets = null;
    _observedWm?.managedWindowIds.removeListener(_syncMembership);
    _observedWm?.activeWindowId.removeListener(_syncFocus);
    for (final detach in _unsubscribe.values) {
      detach();
    }
    _unsubscribe.clear();
    _applications.clear();
    _members.clear();
  }

  void _syncMembership() {
    final wm = _observedWm!;
    final ids = wm.managedWindowIds.value.toSet();
    _desktopEntries!.icons.retainWindows(ids);
    for (final id in _unsubscribe.keys.toSet().difference(ids)) {
      _unsubscribe.remove(id)!();
      _applications.remove(id);
    }
    for (final id in ids.difference(_unsubscribe.keys.toSet())) {
      final summary = wm.managedWindowInfo(id)!;
      void changed() {
        final previous = _applications[id]?.groupId;
        final next = _desktopEntries!.resolver.forWindow(summary.value);
        _applications[id] = next;
        if (previous == next.groupId) {
          _updateGroup(next.groupId);
        } else {
          _syncGroups(changedId: id);
        }
      }

      summary.addListener(changed);
      _unsubscribe[id] = () => summary.removeListener(changed);
      _applications[id] = _desktopEntries!.resolver.forWindow(summary.value);
    }
    _syncGroups();
    _syncFocus();
  }

  void _resolvePins() {
    _pinnedApps.clear();
    for (final id in _pins.ids) {
      final app = _desktopEntries!.resolver.forEntry(id);
      if (app.desktopId == id) _pinnedApps[app.groupId] = app;
    }
  }

  void _refreshCatalog() {
    _resolvePins();

    final wm = _observedWm;
    if (wm == null) return;

    for (final id in wm.managedWindowIds.value) {
      _applications[id] =
          _desktopEntries!.resolver.forWindow(wm.managedWindowInfo(id)!.value);
    }

    _syncGroups(refreshAll: true);
  }

  void _syncFocus() {
    final wm = _observedWm!;
    final ids = wm.managedWindowIds.value;
    final active = wm.activeWindowId.value;
    final candidate = ids.isEmpty ? null : wm.clientWindow(ids.last);
    final focused = active == null ? null : wm.windowById(active);
    _setFocusedWindow(focused?.backendViewId == null ? candidate : focused);
  }

  void _syncGroups({int? changedId, bool refreshAll = false}) {
    final before = _members;

    _members = {for (final key in _pinnedApps.keys) key: []};
    for (final id in _observedWm!.managedWindowIds.value) {
      _members.putIfAbsent(_applications[id]!.groupId, () => []).add(id);
    }

    // A window can gain an application ID after mapping. Keep its slot when
    // its old group disappears, giving existing groups priority on a merge.
    final remaining = _members.keys.toSet();
    final order = <SortableData<String>>[];
    for (final item in _order) {
      if (_members.containsKey(item.data)) {
        order.add(item);
        remaining.remove(item.data);
      } else {
        for (final id in before[item.data] ?? const <int>[]) {
          final next = _applications[id]?.groupId;
          if (next != null &&
              !before.containsKey(next) &&
              remaining.remove(next)) {
            order.add(SortableData(next));
          }
        }
      }
    }

    for (final key in remaining) {
      order.add(SortableData(key));
    }

    // Keep the saved pin order across monitors while leaving running apps in
    // their existing slots.
    final pinnedItems = {
      for (final item in order)
        if (_pinnedApps.containsKey(item.data)) item.data: item
    };

    final savedOrder = _pinnedApps.keys.iterator;
    for (var i = 0; i < order.length; i++) {
      if (pinnedItems.containsKey(order[i].data)) {
        savedOrder.moveNext();
        order[i] = pinnedItems[savedOrder.current]!;
      }
    }

    for (final key in _members.keys) {
      if (refreshAll ||
          !listEquals(before[key], _members[key]) ||
          (changedId != null && _applications[changedId]?.groupId == key)) {
        _updateGroup(key);
      }
    }

    for (final key in _groups.keys.toSet().difference(_members.keys.toSet())) {
      _iconKeys.remove(key);
      _groups.remove(key)!.dispose();
    }

    if (!listEquals(order, _order)) {
      setState(() => _order = order);
      _scheduleIntersectionRecompute();
    }
  }

  void _moveGroup(
    SortableData<String> item, {
    SortableData<String>? target,
    bool after = false,
  }) {
    if (item == target ||
        !_order.contains(item) ||
        (target != null && !_order.contains(target))) {
      return;
    }

    setState(() {
      _order.remove(item);
      final index = target == null
          ? _order.length
          : _order.indexOf(target) + (after ? 1 : 0);
      _order.insert(index, item);
    });

    _pins.reorderVisible([
      for (final group in _order)
        if (_pinnedApps[group.data] case final app?) app.desktopId!,
    ]);
  }

  void _updateGroup(String groupId) {
    final group = [for (final id in _members[groupId]!) _applications[id]!];
    final focused = group.where((app) => app.window!.focused).firstOrNull;
    final application = focused ?? group.lastOrNull ?? _pinnedApps[groupId]!;

    final item = DockEntry.application(
      item: groupId,
      application: application,
      state: group.isEmpty
          ? DesktopApplicationItemState.none
          : focused == null
              ? DesktopApplicationItemState.open
              : DesktopApplicationItemState.focused,
      onPressed: group.isEmpty
          ? null
          : () {
              final target = group.firstWhere((app) => !app.window!.focused,
                  orElse: () => group.first);
              _focusBackendWindow(target.window!.viewId);
            },
      onQuit: group.isEmpty
          ? null
          : () {
              for (final item in group) {
                _requestCloseBackendWindow(item.window!.viewId);
              }
            },
    );

    final notifier = _groups[groupId];
    if (notifier == null) {
      _groups[groupId] = ValueNotifier(item);
    } else {
      notifier.value = item;
    }
  }

  void _setFocusedWindow(WindowEntry? window) {
    if (identical(_focusedWindow, window)) {
      return;
    }
    _focusedWindow?.removeGeometryListener(_scheduleIntersectionRecompute);
    _focusedWindow = window;
    _focusedWindow?.addGeometryListener(_scheduleIntersectionRecompute);
    _scheduleIntersectionRecompute();
  }

  void _scheduleIntersectionRecompute() {
    if (_intersectionRecomputeScheduled || !mounted) {
      return;
    }
    _intersectionRecomputeScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _intersectionRecomputeScheduled = false;
      if (!mounted) {
        return;
      }
      // Window moves notify before layout. Measure once the new bounds are visible.
      _recomputeFocusedWindowIntersection();
    });
  }

  Rect? _minimizeTarget(WindowEntryId id) {
    final wm = _observedWm;
    if (wm == null) return null;

    final view = _applications.keys
        .where((view) => wm.clientWindow(view)?.id == id)
        .firstOrNull;
    final key = _iconKeys[_applications[view]?.groupId];
    if (key == null) return null;

    // The slot stays at its shown position while the contents slide away.
    final slot = _readRenderBounds(_dockShownKey);
    final content = _readRenderBounds(_dockContentKey);
    final icon = _readRenderBounds(key);
    if (slot == null || content == null || icon == null) return null;

    // Offscreen groups minimize toward the nearest visible edge.
    final viewport = _readRenderBounds(_viewportKey);
    if (viewport == null) return null;

    final width = icon.width.clamp(0.0, viewport.width);
    final left = icon.left.clamp(viewport.left, viewport.right - width);
    return Rect.fromLTWH(left, icon.top, width, icon.height)
        .shift(slot.topLeft - content.topLeft);
  }

  Rect? _readRenderBounds(GlobalKey key) {
    final context = key.currentContext;
    if (context == null) {
      return null;
    }
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return null;
    }
    final origin = renderObject.localToGlobal(Offset.zero);
    return origin & renderObject.size;
  }

  Rect? _resolveDockRect() {
    _dockRect = _readRenderBounds(_dockShownKey) ?? _dockRect;
    return _dockRect;
  }

  Rect _resolveFocusedWindowRect(
      WindowManagerState wm, WindowEntry focusedWindow) {
    final backendDecorated = focusedWindow.backendViewId != null &&
        focusedWindow.chromeMode == WindowChromeMode.decorated &&
        focusedWindow.usesToolbar;

    final liveFocusedRect = _readRenderBounds(focusedWindow.repaintBoundaryKey);
    if (liveFocusedRect != null) {
      if (backendDecorated && focusedWindow.backendContentInsetTop > 0) {
        return Rect.fromLTWH(
          liveFocusedRect.left,
          liveFocusedRect.top - focusedWindow.backendContentInsetTop,
          liveFocusedRect.width,
          liveFocusedRect.height + focusedWindow.backendContentInsetTop,
        );
      }
      return liveFocusedRect;
    }

    var fallbackRect = wm.targetRectForWindow(focusedWindow);
    if (backendDecorated && focusedWindow.backendContentInsetTop > 0) {
      fallbackRect = Rect.fromLTWH(
        fallbackRect.left,
        fallbackRect.top,
        fallbackRect.width,
        fallbackRect.height + focusedWindow.backendContentInsetTop,
      );
    }
    return fallbackRect;
  }

  void _recomputeFocusedWindowIntersection() {
    final wm = _observedWm;
    final focusedWindow = _focusedWindow;
    final dockRect = _resolveDockRect();
    bool intersects = false;
    if (wm != null && focusedWindow != null && dockRect != null) {
      final focusedRect = _resolveFocusedWindowRect(wm, focusedWindow);
      intersects = focusedRect.overlaps(dockRect);
    }
    _focusedWindowIntersectsDock = intersects;
    _refreshDockVisibility();
  }

  void _refreshDockVisibility() {
    if (!mounted) {
      return;
    }
    final shouldShow = !widget.autoHide ||
        !_focusedWindowIntersectsDock ||
        _hoveringDock ||
        _openContextMenus > 0;
    if (shouldShow == _showDock) {
      return;
    }
    setState(() {
      _showDock = shouldShow;
    });
    if (shouldShow) {
      _scheduleIntersectionRecompute();
    }
  }

  void _focusBackendWindow(int viewId) {
    final wm = _observedWm;
    if (wm == null) {
      return;
    }
    final target = wm.clientWindow(viewId);
    if (target != null) {
      wm.activateWindow(target);
    }
  }

  void _requestCloseBackendWindow(int viewId) {
    final wm = _observedWm;
    if (wm == null) {
      return;
    }
    final target = wm.clientWindow(viewId);
    if (target != null) {
      wm.requestClose(target.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pad = 8 * theme.scaling;
    final itemRad = BorderRadius.circular((theme.radiusLg * 2) - pad);

    final List<Widget> dockWidgets = [
      DesktopApplicationItem.custom(
        key: const ValueKey('dock-launcher'),
        title: "Show Apps",
        sizeFactor: 0.75,
        borderRadius: itemRad,
        child: FittedBox(
          fit: BoxFit.contain,
          child: Icon(Icons.apps),
        ),
        onPressed: () => widget.menuController.openMenu(
          widget.registry.entries
              .firstWhere((e) => e is LauncherMenuEntry)
              .createMenu(),
        ),
      ),
      if (_order.isNotEmpty)
        Flexible(
          child: _DockScroller(
            key: _viewportKey,
            child: SortableDropFallback<String>(
              onAccept: (item) => _moveGroup(item),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: pad,
                children: [
                  for (final group in _order)
                    Sortable<String>(
                      key: _iconKeys.putIfAbsent(group.data, GlobalKey.new),
                      data: group,
                      onAcceptLeft: (item) => _moveGroup(item, target: group),
                      onAcceptRight: (item) =>
                          _moveGroup(item, target: group, after: true),
                      child: ValueListenableBuilder<DockEntry>(
                        valueListenable: _groups[group.data]!,
                        builder: (_, entry, __) {
                          final id = entry.application?.desktopId;
                          final pinned = _pinnedApps.containsKey(group.data);
                          return DesktopApplicationContextMenu(
                            key: ValueKey<String>("dock-app-${entry.item!}"),
                            entryId:
                                entry.application?.desktopId ?? entry.item!,
                            onOpenDetailsAction: () {
                              // TODO
                            },
                            onQuitAction: entry.onQuit,
                            onPinToDockAction: id == null || pinned
                                ? null
                                : () {
                                    final following =
                                        _order.skip(_order.indexOf(group) + 1);
                                    final nextPin = following
                                        .map((item) =>
                                            _pinnedApps[item.data]?.desktopId)
                                        .whereType<String>()
                                        .firstOrNull;
                                    _pins.pin(id, before: nextPin);
                                  },
                            onUnpinFromDockAction: pinned && id != null
                                ? () => _pins.unpin(id)
                                : null,
                            onOpened: () => _contextMenu(true),
                            onClosed: () => _contextMenu(false),
                            child: DesktopApplicationItem.icon(
                              sizeFactor: 0.75,
                              borderRadius: itemRad,
                              entry: entry.item!,
                              application: entry.application,
                              itemState: entry.state,
                              onPressed: entry.onPressed,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
    ];

    return Align(
      alignment: Alignment.bottomCenter,
      widthFactor: 1.0,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          IgnorePointer(
            ignoring: !_showDock,
            child: ExcludeFocus(
              excluding: !_showDock,
              child: MouseRegion(
                hitTestBehavior: HitTestBehavior.translucent,
                onEnter: (_) => _hover(true),
                onExit: (_) => _hover(false),
                child: Padding(
                  padding: EdgeInsets.only(
                      left: pad, right: pad, bottom: 4 * theme.scaling),
                  child: Center(
                    heightFactor: 1,
                    child: SizedBox(
                      key: _dockShownKey,
                      child: AnimatedSlide(
                        duration: _kAnimDuration,
                        curve: Curves.easeOutCubic,
                        offset: _showDock ? Offset.zero : const Offset(0, 1),
                        child: AnimatedOpacity(
                          duration: _kAnimDuration,
                          opacity: _showDock ? 1 : 0,
                          child: DesktopOverlayContainer(
                            key: _dockContentKey,
                            increasedBorderRadius: true,
                            padding: EdgeInsets.all(pad),
                            child: AnimatedSize(
                              duration: _kAnimDuration,
                              child: MouseRegion(
                                opaque: true,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: pad,
                                  children: dockWidgets,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!_showDock)
            MouseRegion(
              onEnter: (_) => _hover(true),
              child: SizedBox(
                key: const ValueKey('dockHidden'),
                width: double.infinity,
                height: 2 * theme.scaling,
              ),
            ),
        ],
      ),
    );
  }

  void _hover(bool value) {
    _hoveringDock = value;
    _refreshDockVisibility();
  }

  void _contextMenu(bool opened) {
    if (opened) {
      _openContextMenus++;
    } else {
      _openContextMenus--;
    }
    _refreshDockVisibility();
  }
}

class _DockScroller extends StatefulWidget {
  final Widget child;

  const _DockScroller({super.key, required this.child});

  @override
  State<_DockScroller> createState() => _DockScrollerState();
}

class _DockScrollerState extends State<_DockScroller> {
  final _controller = ScrollController(keepScrollOffset: false);
  bool _before = false;
  bool _after = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateEdges);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _updateEdges() {
    final position = _controller.position;
    final before = position.extentBefore > 0;
    final after = position.extentAfter > 0;
    if (before == _before && after == _after) return;
    setState(() {
      _before = before;
      _after = after;
    });
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    if (event.scrollDelta.dy > 0 ? !_after : !_before) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _controller.position.pointerScroll(event.scrollDelta.dy);
    });
  }

  void _page(bool forward) {
    final position = _controller.position;

    // Leave an overlap so icons underneath the arrows become fully visible.
    final step = position.viewportDimension * 0.75;
    final target = position.pixels + (forward ? step : -step);
    _controller.animateTo(
      target
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble(),
      duration: kDefaultDuration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = Theme.of(context).scaling;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final left = rtl ? _after : _before;
    final right = rtl ? _before : _after;

    Widget arrow(bool isLeft) => Positioned(
      left: isLeft ? 0 : null,
      right: isLeft ? null : 0,
      child: IconButton.secondary(
        key: ValueKey(isLeft ? 'dock-scroll-left' : 'dock-scroll-right'),
        shape: ButtonShape.circle,
        density: ButtonDensity.iconDense,
        icon: Icon(
          isLeft ? Icons.chevron_left : Icons.chevron_right,
          size: 16 * scale,
          textDirection: TextDirection.ltr,
          semanticLabel: isLeft ? 'Scroll dock left' : 'Scroll dock right',
        ),
        onPressed: () => _page(isLeft == rtl),
      ),
    );

    return Listener(
      onPointerSignal: _onSignal,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) {
              final fade = (44 * scale / bounds.width).clamp(0.0, 0.5);
              return LinearGradient(
                colors: [
                  left ? Colors.transparent : Colors.black,
                  Colors.black,
                  Colors.black,
                  right ? Colors.transparent : Colors.black,
                ],
                stops: [0, fade, 1 - fade, 1],
              ).createShader(bounds);
            },
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (notification) {
                if (notification.depth == 0) _updateEdges();
                return false;
              },
              child: ScrollConfiguration(
                behavior:
                    ScrollConfiguration.of(context).copyWith(scrollbars: false),
                child: ScrollableSortableLayer(
                  controller: _controller,
                  child: SingleChildScrollView(
                    controller: _controller,
                    scrollDirection: Axis.horizontal,
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ),
          if (left)
            arrow(true),
          if (right)
            arrow(false),
        ],
      ),
    );
  }
}

class DockEntry {
  final String? item;
  final ResolvedApplication? application;
  final DesktopApplicationItemState state;
  final void Function()? onPressed;
  final void Function()? onQuit;

  DockEntry._({
    this.item,
    this.application,
    this.state = DesktopApplicationItemState.none,
    this.onPressed,
    this.onQuit,
  });

  factory DockEntry.application({
    required String item,
    required ResolvedApplication application,
    DesktopApplicationItemState state = DesktopApplicationItemState.none,
    void Function()? onPressed,
    void Function()? onQuit,
  }) {
    return DockEntry._(
      item: item,
      application: application,
      state: state,
      onPressed: onPressed,
      onQuit: onQuit,
    );
  }
}
