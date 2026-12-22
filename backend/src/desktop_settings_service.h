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

#pragma once

#include "daemon.h"
#include "config/config_file.h"
#include "utils/dbus_utils.h"

using namespace JappeStudios::JappeOS::DaemonCore::DBus;
using namespace JappeStudios::JappeOS::DaemonCore::Config;

namespace JappeStudios::JappeOS::DesktopSettingsd
{
    class ColorScheme
    {
    public:
        static constexpr std::string LIGHT = "light";
        static constexpr std::string DARK = "dark";
    };

    class DesktopSettingsService : public DaemonCore::DaemonClass
    {
    public:
        explicit DesktopSettingsService();
        ~DesktopSettingsService();

    private:
        Connection& _conn;
        Object      _object;
        Interface&  _iface;
        ConfigFile  _config;
        std::map<std::string, std::size_t> _subs;

        ConfigEntry& _cfgWallpaper;
        ConfigEntry& _cfgColorScheme;
        ConfigEntry& _cfgTheme;
        ConfigEntry& _cfgLightIconTheme;
        ConfigEntry& _cfgDarkIconTheme;

        void SetWallpaper(const std::string& val) const;
        void SetColorScheme(const std::string& colorScheme) const;
        void SetTheme(const std::string& val) const;
        void SetIconTheme(const std::string& val, bool dark) const;

        template<typename T, typename Setter = std::nullptr_t>
        void RegisterProperty(std::string name, ConfigEntry& entry, Setter setter = nullptr)
        {
            _iface.RegisterProperty<T>(name, [&] { return entry.GetAs<T>(); }, setter);
            _subs.emplace(
                entry.GetKey(),
                entry.OnChange.Subscribe([this, name, &entry](const auto& _)
                {
                    // Don't use TomlValue returned from the event. Instead, use the same central source as
                    // the getter.
                    DBusUtils::EmitPropertyChanged(_conn, _iface, name, entry.GetAs<T>());
                })
            );
        }
    };
}
