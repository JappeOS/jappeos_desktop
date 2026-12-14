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

import 'dart:io';

import 'package:path/path.dart' as path;

String? _configDir;

String getConfigDir() {
  if (_configDir != null) return _configDir!;

  final config = Platform.environment['XDG_CONFIG_HOME'];
  final directory = config != null && path.isAbsolute(config)
      ? config
      : path.join(Platform.environment['HOME']!, '.config');

  _configDir = path.join(directory, 'jappeos_desktop');
  return _configDir!;
}