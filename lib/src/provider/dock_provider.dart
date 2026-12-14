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

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;

import '../util/filesystem_utils.dart';

/// Provides pinned ordered dock items.
class DockProvider extends ChangeNotifier {
  static const List<String> _kDefaultPinnedIds = [
    "org.jappeos.jappeos_terminal",
    "org.jappeos.jappeos_software_center",
    "org.jappeos.jappeos_settings",
    "chromium"
  ];

  final File _file;
  List<String> _ids = const [];
  List<String> get ids => _ids;

  factory DockProvider.forUser() {
    return DockProvider(File(path.join(getConfigDir(), 'dock-pins.json')));
  }

  DockProvider(this._file) {
    try {
      if (_file.existsSync()) {
        final data = jsonDecode(_file.readAsStringSync());
        if (data is List) {
          _ids = List.unmodifiable(data.whereType<String>().toSet());
        }
      } else {
        _ids = _kDefaultPinnedIds;
      }
    } on FormatException catch (error) {
      debugPrint('Invalid dock pins: $error');
    } on FileSystemException catch (error) {
      debugPrint('Could not read dock pins: $error');
    }
  }

  void pin(String id, {String? before}) {
    if (_ids.contains(id)) return;

    final next = _ids.toList();
    final index = before == null ? -1 : next.indexOf(before);
    next.insert(index < 0 ? next.length : index, id);
    _save(next);
  }

  void unpin(String id) => _save(_ids.where((item) => item != id).toList());

  void reorderVisible(List<String> visible) {
    final ordered = visible.where(_ids.contains).toList();
    final present = ordered.toSet();
    var index = 0;
    _save(
      [for (final id in _ids) present.contains(id) ? ordered[index++] : id]
    );
  }

  void _save(List<String> next) {
    if (listEquals(next, _ids)) return;

    try {
      _file.parent.createSync(recursive: true);

      final temporary = File('${_file.path}.$pid.tmp');
      temporary.writeAsStringSync(jsonEncode(next), flush: true);
      temporary.renameSync(_file.path);
    } on FileSystemException catch (error) {
      debugPrint('Could not save dock pins: $error');
      return;
    }

    _ids = List.unmodifiable(next);
    notifyListeners();
  }
}
