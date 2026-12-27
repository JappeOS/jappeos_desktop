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

import 'package:flutter/foundation.dart';
import 'package:jdwm/jdwm.dart';

import 'application_resolver.dart';

/// Adapts JDWM's native client inventory and shell windows to one set of
/// stable window IDs. Only native clients have backend metadata and view IDs.
class DockWindowInventory {
  final WindowManagerState manager;
  final VoidCallback onMembershipChanged;
  final ValueChanged<String> onGroupChanged;
  ApplicationResolver _resolver;

  List<WindowEntry> _windows = const [];
  List<int>? _clientOrder;
  final _unsubscribe = <WindowEntryId, VoidCallback>{};
  final _applications = <WindowEntryId, ResolvedApplication>{};
  List<WindowEntryId> _order = const [];

  DockWindowInventory({
    required this.manager,
    required ApplicationResolver resolver,
    required this.onMembershipChanged,
    required this.onGroupChanged,
  }) : _resolver = resolver;

  List<WindowEntryId> get order => _order;

  ResolvedApplication? operator [](WindowEntryId? id) => _applications[id];

  void attach() {
    manager.addWindowStateListener(_syncMembership);
    manager.managedWindowIds.addListener(_syncMembership);
    _syncMembership();
  }

  void dispose() {
    manager.removeWindowStateListener(_syncMembership);
    manager.managedWindowIds.removeListener(_syncMembership);
    for (final detach in _unsubscribe.values) {
      detach();
    }
    _unsubscribe.clear();
  }

  void refreshCatalog(ApplicationResolver resolver) {
    _resolver = resolver;
    for (final window in _windows) {
      final viewId = window.backendViewId;
      if (viewId == null) continue;
      _applications[window.id] =
          resolver.forWindow(manager.managedWindowInfo(viewId)!.value);
    }
  }

  void _syncMembership() {
    // JDWM exposes focus order and metadata for native clients only. The
    // general window list also includes windows pushed by the shell.
    final clients = manager.managedWindowIds.value;
    final windows = manager.getAllWindows();
    if (identical(clients, _clientOrder) && listEquals(windows, _windows)) {
      return;
    }
    _windows = windows;
    _clientOrder = clients;
    // Keep native groups in focus order for cycling. Each local window
    // has its own group and retains its original position in the dock.
    _order = List.unmodifiable([
      for (final view in clients) manager.clientWindow(view)!.id,
      for (final window in windows)
        if (window.backendViewId == null) window.id,
    ]);
    final ids = _order.toSet();
    for (final id in _unsubscribe.keys.toSet().difference(ids)) {
      _unsubscribe.remove(id)!();
      _applications.remove(id);
    }
    for (final window in windows) {
      if (!_unsubscribe.containsKey(window.id)) _watchWindow(window);
    }
    onMembershipChanged();
  }

  void _watchWindow(WindowEntry window) {
    final id = window.id;
    final viewId = window.backendViewId;
    if (viewId == null) {
      // WindowEntry also notifies on every move and resize. Only changes
      // to the displayed title or icon should rebuild a shell window's item.
      var presentation = (window.title, window.icon);
      void changed() {
        final next = (window.title, window.icon);
        if (next == presentation) return;
        presentation = next;
        final app = ResolvedApplication.forLocalWindow(window);
        _applications[id] = app;
        onGroupChanged(app.groupId);
      }

      _applications[id] = ResolvedApplication.forLocalWindow(window);
      window.addListener(changed);
      _unsubscribe[id] = () => window.removeListener(changed);
      return;
    }

    final summary = manager.managedWindowInfo(viewId)!;
    void changed() {
      final previous = _applications[id]?.groupId;
      final next = _resolver.forWindow(summary.value);
      _applications[id] = next;
      if (previous == next.groupId) {
        onGroupChanged(next.groupId);
      } else {
        onMembershipChanged();
      }
    }

    _applications[id] = _resolver.forWindow(summary.value);
    summary.addListener(changed);
    _unsubscribe[id] = () => summary.removeListener(changed);
  }
}
