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

#include "string_utils.h"
#include "utils/dbus_utils.h"

namespace JappeStudios::JappeOS::DesktopSettingsd
{

    DesktopSettingsService::DesktopSettingsService() :
        _conn(DaemonCore::Daemon::GetConnection()),
        _object(_conn, DaemonCore::Daemon::GetBaseObject()),
        _iface(_object.CreateInterface(DaemonCore::Daemon::GetBaseInterface())),
        _config(ConfigFile::Open("desktop_settings.toml")),
        _cfgWallpaper(_config.AddEntry("appearance", "wallpaper", std::string())),
        _cfgColorScheme(_config.AddEntry("appearance", "color_scheme", ColorScheme::LIGHT)),
        _cfgTheme(_config.AddEntry("appearance", "theme", std::string("/usr/share/jappeos/themes/default.json"))),
        _cfgLightIconTheme(_config.AddEntry("appearance", "icon_theme_light", std::string("Papirus-Light"))),
        _cfgDarkIconTheme(_config.AddEntry("appearance", "icon_theme_dark", std::string("Papirus-Dark")))
    {
        RegisterProperty<std::string>(
            "AppearanceWallpaper",
            _cfgWallpaper,
            [&](const auto& value) { SetWallpaper(value); }
        );
        RegisterProperty<std::string>(
            "AppearanceColorScheme",
            _cfgColorScheme,
            [&](const auto& value) { SetColorScheme(value); }
        );
        RegisterProperty<std::string>(
            "AppearanceTheme",
            _cfgTheme,
            [&](const auto& value) { SetTheme(value); }
        );
        RegisterProperty<std::string>(
            "AppearanceLightIconTheme",
            _cfgLightIconTheme,
            [&](const auto& value) { SetIconTheme(value, false); }
        );
        RegisterProperty<std::string>(
            "AppearanceDarkIconTheme",
            _cfgDarkIconTheme,
            [&](const auto& value) { SetIconTheme(value, true); }
        );
    }

    DesktopSettingsService::~DesktopSettingsService()
    {
        for (const auto&[key, val] : _subs)
        {
            const auto entry = _config.GetEntry(key);
            if (!entry.has_value())
                continue;
            entry.value().get().OnChange.Unsubscribe(val);
        }
    }

    void DesktopSettingsService::SetWallpaper(const std::string& val) const
    {
        const auto wallpaper = trim(val);
        if (std::error_code ec; !wallpaper.empty() && !std::filesystem::is_regular_file(wallpaper, ec))
            throw DBusException(
                DBUS_ERROR_FILE_NOT_FOUND,
                "Cannot set wallpaper: file is not valid: " + ec.message()
            );

        _cfgWallpaper.Set(wallpaper);
    }

    void DesktopSettingsService::SetColorScheme(const std::string& colorScheme) const
    {
        if (colorScheme != ColorScheme::LIGHT && colorScheme != ColorScheme::DARK)
            throw DBusException(
                DBUS_ERROR_FILE_NOT_FOUND,
                "Cannot set color scheme: scheme is invalid."
            );

        _cfgColorScheme.Set(colorScheme);
    }

    void DesktopSettingsService::SetTheme(const std::string& val) const
    {
        const auto theme = trim(val);

        if (theme.empty())
            throw DBusException(
                DBUS_ERROR_INVALID_ARGS,
                "Cannot set theme: empty file name provided."
            );

        if (std::error_code ec; !std::filesystem::is_regular_file(theme, ec))
            throw DBusException(
                DBUS_ERROR_FILE_NOT_FOUND,
                "Cannot set theme: file is not valid: " + ec.message()
            );

        _cfgTheme.Set(theme);
    }

    void DesktopSettingsService::SetIconTheme(const std::string& val, const bool dark) const
    {
        const auto iconTheme = trim(val);

        if (iconTheme.empty())
            throw DBusException(
                DBUS_ERROR_INVALID_ARGS,
                "Cannot set icon theme: empty name provided."
            );

        if (dark)
            _cfgDarkIconTheme.Set(iconTheme);
        else
            _cfgLightIconTheme.Set(iconTheme);
    }

}
