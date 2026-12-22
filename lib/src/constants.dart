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

// ignore_for_file: constant_identifier_names

/// Set to true to try the .desktop icon before the window's icon name and pixels.
const DSKTP_PREFER_DESKTOP_ENTRY_ICONS = true;

const DSKTP_UI_LAYER_TOPBAR_HEIGHT = 30.0;
const DSKTP_UI_LAYER_TOPBAR_TRANSPARENCY_ENABLE = false;
@Deprecated("The height of the dock is not constant anymore.")
const DSKTP_UI_LAYER_DOCK_HEIGHT = 80.0;
@Deprecated("This constant is temporary and will be removed later on. This is meant to be a modifiable OS setting that changes the wallpaper/desktop background image.")
const DSKTP_UI_LAYER_BACKGROUND_WALLPAPER_FALLBACK = "resources/images/null.png";
