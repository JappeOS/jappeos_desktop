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
import 'package:shadcn_flutter/shadcn_flutter.dart';

/// Represents a manager object for a specific portal. The caller of
/// [showWindow] should ensure that the window closes upon disposal.
abstract class PortalEntry {
  bool _disposed = false;
  bool _attached = false;
  bool get disposed => _disposed;
  bool get attached => _attached;

  void Function(WindowEntry)? _onCreateWindow;
  void Function(WindowEntry)? _onRequestWindowClose;
  BuildContext? _context;

  BuildContext? get context => _context;

  PortalEntry();

  @nonVirtual
  void setData(
    void Function(WindowEntry)? onCreateWindow,
    void Function(WindowEntry)? onRequestWindowClose,
    BuildContext context,
  ) {
    _onCreateWindow = onCreateWindow;
    _onRequestWindowClose = onRequestWindowClose;
    _context = context;
  }

  @nonVirtual
  void doAttach() {
    if (_attached) return;
    if (_onCreateWindow == null || _onRequestWindowClose == null) {
      throw StateError("setData must be set with non-null values before attaching.");
    }
    _attached = true;
    attach();
  }

  @nonVirtual
  void doDetach() {
    if (!_attached) return;
    try {
      detach();
    } finally {
      _onCreateWindow = null;
      _onRequestWindowClose = null;
      _context = null;
      _attached = false;
    }
  }

  /// Called when the window manager has been attached. Subscribe to events here.
  void attach();

  /// Called when the window manager has been detached. Unsubscribe from events here.
  void detach();

  /// Called when the portal entry is removed entirely.
  /// `super.dispose` should be called after everything else in the method.
  @mustCallSuper
  void dispose() {
    try {
      doDetach();
    } finally {
      _disposed = true;
    }
  }

  /// Shows a window. Only call when attached.
  @nonVirtual
  void showWindow(WindowEntry entry) => _onCreateWindow!(entry);

  /// Requests a window to close. Only call when attached.
  @nonVirtual
  void requestWindowClose(WindowEntry entry) => _onRequestWindowClose!(entry);
}