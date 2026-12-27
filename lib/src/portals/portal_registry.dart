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

import 'portal_entry.dart';

class PortalRegistry {
  final List<PortalEntry> _orderedEntries = [];
  bool _disposed = false;

  Iterable<PortalEntry> get entries => _orderedEntries;

  void register(PortalEntry entry) {
    if (_disposed) {
      throw StateError("PortalRegistry is disposed.");
    }
    _orderedEntries.add(entry);
  }

  void dispose() {
    _disposed = true;
    for (var i = entries.length - 1; i >= 0; i--) {
      try {
        _orderedEntries[i].dispose();
      } catch (e, st) {
        debugPrint("Failed to dispose PortalEntry: $e\n$st");
      }
    }
  }
}
