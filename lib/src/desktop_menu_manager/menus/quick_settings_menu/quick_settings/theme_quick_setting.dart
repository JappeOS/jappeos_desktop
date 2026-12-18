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

import 'package:jappeos_services/jappeos_services.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' hide ColorScheme;

import '../quick_setting_details_page.dart';
import '../quick_setting_item.dart';
import '../quick_setting_tile.dart';
import 'quick_setting_contributor.dart';
import 'quick_settings_details_controller.dart';

class ThemeQuickSetting extends StatelessWidget
    implements QuickSettingContributor {
  const ThemeQuickSetting({super.key});

  @override
  String get id => 'theme';

  @override
  QuickSettingContributorType get type => QuickSettingContributorType.chip;

  @override
  Icon? createIcon(BuildContext context) => null;

  @override
  bool get hasDetails => true;

  @override
  Widget buildDetails(BuildContext context) {
    final scheme = context.select<DesktopSettingsService, ColorScheme?>(
      (v) => v.appearanceColorScheme,
    );
    return QuickSettingDetailsPage(
      icon: _icon,
      title: _title,
      value: _isEnabled(scheme),
      onToggle: (_) async => await _toggleTheme(
        context.read<DesktopSettingsService>(),
      ),
      child: scheme == null
          ? Text("No color schemes available.")
          : Text("Coming soon!"),
    );
  }

  @override
  bool canBuild(BuildContext context) {
    final scheme = context.select<DesktopSettingsService, ColorScheme?>(
      (v) => v.appearanceColorScheme,
    );
    return scheme != null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.select<DesktopSettingsService, ColorScheme?>(
      (v) => v.appearanceColorScheme,
    );
    final item = QuickSettingChipItem(
      id: id,
      title: _title,
      icon: _icon,
      isEnabled: _isEnabled(scheme),
      subtitle: scheme != null ? (_isEnabled(scheme) ? 'Dark' : 'Light') : 'None',
      hasDetails: hasDetails,
      onToggle: scheme != null ? () async => await _toggleTheme(
        context.read<DesktopSettingsService>(),
      ) : null,
      onOpenDetails: () =>
          QuickSettingsDetailsController.of(context).open(this),
    );

    return QuickSettingChipTile(item: item);
  }

  String get _title => "Theme";
  IconData get _icon => Icons.brightness_6;

  bool _isEnabled(ColorScheme? p) => p == ColorScheme.dark;

  Future<void> _toggleTheme(DesktopSettingsService s) async {
    final scheme = s.appearanceColorScheme == ColorScheme.light
        ? ColorScheme.dark
        : ColorScheme.light;
    try {
      await s.setAppearanceColorScheme(scheme);
    } catch (e) {
      debugPrint("Failed to set color scheme: $e");
    }
  }
}
