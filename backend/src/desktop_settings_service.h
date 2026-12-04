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

using namespace JappeStudios::JappeOS::DaemonCore::DBus;
using namespace JappeStudios::JappeOS::DaemonCore::Config;

namespace JappeStudios::JappeOS::DesktopSettingsd
{
    class DesktopSettingsService : public DaemonCore::DaemonClass
    {
    public:
        explicit DesktopSettingsService();
        //~DesktopSettingsService();

    private:
        Connection& _conn;
        Object      _object;
        Interface&  _iface;
        ConfigFile  _config;

        ConfigEntry& _cfgWallpaper;

        void SetWallpaper(const std::string& wallpaper) const;
    };
}
