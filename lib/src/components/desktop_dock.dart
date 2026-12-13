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

import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;

import 'package:jdwm/jdwm.dart';
import 'package:provider/provider.dart';
import 'package:jappeos_desktop/src/desktop_menu_manager/menus/launcher_menu.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

import '../desktop_menu_manager/desktop_menu_controller.dart';
import '../desktop_menu_manager/desktop_menu_registry.dart';
import '../provider/desktop_entry_provider.dart';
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
  static const _kAnimDuration = Duration(milliseconds: 150);
  static const _kUnhideDebounce = Duration(milliseconds: 120);
  final GlobalKey _dockShownKey = GlobalKey();
  bool _showDock = true;
  bool _hoveringDock = false;
  bool _focusedWindowIntersectsDock = false;
  bool _dockRectRefreshScheduled = false;
  bool _intersectionRecomputeScheduled = false;
  WindowManagerState? _observedWm;
  DesktopEntryProvider? _desktopEntries;
  WindowEntry? _focusedWindow;
  Rect? _dockRect;
  final _unsubscribe = <int, VoidCallback>{};
  final _applications = <int, ResolvedApplication>{};
  final _groups = <String, ValueNotifier<DockEntry>>{};
  var _members = <String, List<int>>{};
  List<String> _order = const [];
  Timer? _unhideDebounceTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bindWindowManager());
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
    _bindWindowManager();
    if (changedCatalog) {
      _refreshCatalog();
    }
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
    _unhideDebounceTimer?.cancel();
    _unbind();
    for (final group in _groups.values) {
      group.dispose();
    }
    _focusedWindow?.removeGeometryListener(_onFocusedWindowUpdated);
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
    wm.managedWindowIds.addListener(_syncMembership);
    wm.activeWindowId.addListener(_syncFocus);
    _syncMembership();
  }

  void _unbind() {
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

  void _refreshCatalog() {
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
    _members = {};
    for (final id in _observedWm!.managedWindowIds.value) {
      _members.putIfAbsent(_applications[id]!.groupId, () => []).add(id);
    }
    final order = _members.keys.toList();
    for (final key in order) {
      if (refreshAll ||
          !listEquals(before[key], _members[key]) ||
          (changedId != null && _applications[changedId]?.groupId == key)) {
        _updateGroup(key);
      }
    }
    for (final key in _groups.keys.toSet().difference(order.toSet())) {
      _groups.remove(key)!.dispose();
    }
    if (!listEquals(order, _order)) {
      setState(() => _order = order);
      _scheduleDockRectRefresh();
    }
  }

  void _updateGroup(String groupId) {
    final group = [for (final id in _members[groupId]!) _applications[id]!];
    final focused = group.where((app) => app.window!.focused).firstOrNull;
    final application = focused ?? group.last;
    final item = DockEntry.application(
      item: groupId,
      application: application,
      state: focused == null
          ? DesktopApplicationItemState.open
          : DesktopApplicationItemState.focused,
      onPressed: () {
        final target = group.firstWhere((app) => !app.window!.focused,
            orElse: () => group.first);
        _focusBackendWindow(target.window!.viewId);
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
    _focusedWindow?.removeGeometryListener(_onFocusedWindowUpdated);
    _focusedWindow = window;
    _focusedWindow?.addGeometryListener(_onFocusedWindowUpdated);
    _recomputeFocusedWindowIntersection();
  }

  void _onFocusedWindowUpdated() {
    _recomputeFocusedWindowIntersection();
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
      if (_showDock) {
        _dockRect = _readRenderBounds(_dockShownKey) ?? _dockRect;
      }
      _recomputeFocusedWindowIntersection();
    });
  }

  void _scheduleDockRectRefresh() {
    if (_dockRectRefreshScheduled || !mounted) {
      return;
    }
    _dockRectRefreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _dockRectRefreshScheduled = false;
      if (!mounted) {
        return;
      }
      _dockRect = _readRenderBounds(_dockShownKey) ?? _dockRect;
      _recomputeFocusedWindowIntersection();
    });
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
    if (_showDock) {
      final liveDockRect = _readRenderBounds(_dockShownKey);
      if (liveDockRect != null) {
        _dockRect = liveDockRect;
        return liveDockRect;
      }
    }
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
    if (intersects) {
      _unhideDebounceTimer?.cancel();
      if (!_focusedWindowIntersectsDock) {
        _focusedWindowIntersectsDock = true;
      }
      _refreshDockVisibility();
      return;
    }
    if (!_focusedWindowIntersectsDock) {
      _refreshDockVisibility();
      return;
    }
    _unhideDebounceTimer?.cancel();
    _unhideDebounceTimer = Timer(_kUnhideDebounce, () {
      if (!mounted) {
        return;
      }
      _focusedWindowIntersectsDock = false;
      _refreshDockVisibility();
    });
  }

  void _refreshDockVisibility() {
    if (!mounted) {
      return;
    }
    final shouldShow =
        !widget.autoHide || !_focusedWindowIntersectsDock || _hoveringDock;
    if (shouldShow == _showDock) {
      return;
    }
    setState(() {
      _showDock = shouldShow;
    });
    if (shouldShow) {
      _scheduleDockRectRefresh();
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pad = 8 * theme.scaling;
    final itemRad = BorderRadius.circular((theme.radiusLg * 2) - pad);
    final List<Widget> dockWidgets = [
      DesktopApplicationItem.custom(
        key: const ValueKey('dock-launcher'),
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
      for (final groupId in _order)
        ValueListenableBuilder<DockEntry>(
          key: ValueKey(groupId),
          valueListenable: _groups[groupId]!,
          builder: (_, entry, __) {
            return DesktopApplicationContextMenu(
              key: ValueKey<String>("dock-app-${entry.item!}"),
              entryId: entry.application?.desktopId ?? entry.item!,
              onOpenDetails: () {
                // TODO
              },
              onQuit: () {
                // TODO
              },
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
    ];
    return Align(
      alignment: Alignment.bottomCenter,
      widthFactor: 1.0,
      child: MouseRegion(
        hitTestBehavior: HitTestBehavior.translucent,
        onEnter: (event) {
          _hoveringDock = true;
          _refreshDockVisibility();
        },
        onExit: (event) {
          _hoveringDock = false;
          _refreshDockVisibility();
        },
        child: Padding(
          padding: _showDock
              ? EdgeInsets.only(bottom: 4 * Theme.of(context).scaling)
              : EdgeInsets.zero,
          child: Row(
            children: [
              const Spacer(),
              AnimatedSwitcher(
                duration: _kAnimDuration,
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  final slide = Tween<Offset>(
                    begin: const Offset(0, 1),
                    end: Offset.zero,
                  ).animate(animation);
                  return ClipRect(
                    clipBehavior: Clip.none,
                    child: FadeTransition(
                      opacity: animation,
                      child: SlideTransition(position: slide, child: child),
                    ),
                  );
                },
                child: _showDock
                    ? DesktopOverlayContainer(
                        key: _dockShownKey,
                        increasedBorderRadius: true,
                        padding: EdgeInsets.all(pad),
                        child: MouseRegion(
                          opaque: true,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: pad,
                            children: dockWidgets,
                          ),
                        ),
                      )
                    : SizedBox(
                        key: const ValueKey('dockHidden'),
                        height: 2 * Theme.of(context).scaling,
                      ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

class DockEntry {
  final String? item;
  final ResolvedApplication? application;
  //final Widget? custom;
  final DesktopApplicationItemState state;
  //final bool launcher;
  final void Function()? onPressed;
  final void Function()? onQuit;

  DockEntry._({
    this.item,
    this.application,
    //this.custom,
    this.state = DesktopApplicationItemState.none,
    //this.launcher = false,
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

  /*factory DockEntry.custom({
    required Widget custom,
    DesktopApplicationItemState state = DesktopApplicationItemState.none,
    bool launcher = false,
    void Function()? onPressed,
  }) {
    return DockEntry._(
      custom: custom,
      state: state,
      launcher: launcher,
      onPressed: onPressed,
    );
  }*/
}
