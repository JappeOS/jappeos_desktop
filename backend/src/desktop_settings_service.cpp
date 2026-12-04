/*
 * jappeos_desktop_settingsd, Desktop settings backend for JappeOS.
 * Copyright (C) 2026  The JappeOS team.
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Affero General Public License as
 * published by the Free Software Foundation, either version 3 of the
 * License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Affero General Public License for more details.
 *
 * You should have received a copy of the GNU Affero General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

#include "desktop_settings_service.h"

namespace JappeStudios::JappeOS::DesktopSettingsd
{

    DesktopSettingsService::DesktopSettingsService() :
        _conn(DaemonCore::Daemon::GetConnection()),
        _object(_conn, DaemonCore::Daemon::GetBaseObject()),
        _iface(_object.CreateInterface(DaemonCore::Daemon::GetBaseInterface())),
        _config(ConfigFile::Open("desktop_settings.toml")),
        _cfgWallpaper(_config.AddEntry("appearance", "wallpaper", std::string()))
    {
        _iface.RegisterProperty<std::string>(
            "AppearanceWallpaper",
            [&] { return _cfgWallpaper.GetAs<std::string>(); },
            [&](const auto& value) { SetWallpaper(value); }
        );
    }

    void DesktopSettingsService::SetWallpaper(const std::string& wallpaper) const
    {
        if (std::error_code ec; !wallpaper.empty() && !std::filesystem::is_regular_file(wallpaper, ec))
            throw DBusException(
                DBUS_ERROR_FILE_NOT_FOUND,
                "Cannot set wallpaper: file is not valid: " + ec.message()
            );

        _cfgWallpaper.Set(wallpaper);
    }

}