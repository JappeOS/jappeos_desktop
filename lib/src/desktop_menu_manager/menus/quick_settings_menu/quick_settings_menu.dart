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

// ignore_for_file: library_private_types_in_public_api

import 'package:jappeos_greeter/jappeos_greeter.dart';
import 'package:jappeos_services/jappeos_services.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

import '../../../components/desktop_container.dart';
import '../../../provider/greeter_lockscreen_provider.dart';
import '../../desktop_menu_controller.dart';
import 'quick_setting_tile.dart';
import 'quick_settings/quick_setting_contributor.dart';
import 'quick_settings/quick_settings_details_controller.dart';
import 'quick_settings_menu_entry.dart';

class QuickSettingsMenu extends DesktopMenu {
  final QuickSettingsMenuEntry entry;

  QuickSettingsMenu({super.key, required this.entry});

  @override
  _QuickSettingsMenuState createState() => _QuickSettingsMenuState();
}

class _QuickSettingsMenuState extends State<QuickSettingsMenu> {
  @override
  Widget build(BuildContext context) {
    return DesktopOverlayContainer(
      width: 450,
      child: AnimatedSize(
        duration: kDefaultDuration,
        curve: Curves.easeInOut,
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 100, maxHeight: 550),
          child: ChangeNotifierProvider(
            create: (_) => QuickSettingsDetailsController(),
            builder: (context, _) {
              final controller =
                  context.watch<QuickSettingsDetailsController>();

              final child = controller.isOpen
                  ? KeyedSubtree(
                      key: const ValueKey('details'),
                      child: controller.active!.buildDetails(context),
                    )
                  : KeyedSubtree(
                      key: const ValueKey('main'),
                      child: _QuickSettingsMainPage(entry: widget.entry),
                    );

              return _QuickSettingsPageSwitcher(
                direction: controller.direction,
                child: child,
              );
            },
          ),
        ),
      ),
    );
  }
}

class _QuickSettingsPageSwitcher extends StatelessWidget {
  final Widget child;
  final QuickSettingsPageDirection direction;

  const _QuickSettingsPageSwitcher({
    super.key,
    required this.child,
    required this.direction,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: kDefaultDuration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          children: [
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      transitionBuilder: (child, animation) {
        final isDetails = (child.key as ValueKey).value == 'details';

        if (direction == QuickSettingsPageDirection.forward) {
          if (isDetails) {
            // Details entering -> slide from right
            return SlideTransition(
              position: Tween(
                begin: const Offset(1, 0),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            );
          } else {
            // Main leaving -> fade out
            return FadeTransition(
              opacity: animation,
              child: child,
            );
          }
        } else {
          if (isDetails) {
            // Details leaving -> slide to right
            return SlideTransition(
              position: Tween(
                begin: const Offset(1, 0),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            );
          } else {
            // Main entering -> fade in
            return FadeTransition(
              opacity: animation,
              child: child,
            );
          }
        }
      },
      child: child,
    );
  }
}

class _QuickSettingsMainPage extends StatefulWidget {
  final QuickSettingsMenuEntry entry;

  const _QuickSettingsMainPage({super.key, required this.entry});

  @override
  _QuickSettingsMainPageState createState() => _QuickSettingsMainPageState();
}

class _QuickSettingsMainPageState extends State<_QuickSettingsMainPage> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.all(16 * theme.scaling),
      child: ButtonStyleOverride.inherit(
        decoration: (context, states, value) =>
            (value as BoxDecoration).copyWith(
          borderRadius: BorderRadius.circular(theme.radiusXl),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8 * theme.scaling,
          children: [
            _QuickSettingsPowerPanel(
                contributors: widget.entry.qsPowerContributors),
            _QuickSettingsChipPanel(
                contributors: widget.entry.qsChipContributors),
            _QuickSettingsSliderPanel(
                contributors: widget.entry.qsSliderContributors),
          ],
        ),
      ),
    );
  }
}

class _QuickSettingsPowerPanel extends StatelessWidget {
  final List<QuickSettingContributor> contributors;

  const _QuickSettingsPowerPanel({required this.contributors});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = contributors
        .where((c) => c.canBuild(context))
        .map((c) => c.build(context))
        .toList();
    final hasNoItems = items.isEmpty;

    assert(
      !items.any((e) => e is! QuickSettingPowerTile),
      'All items must be QuickSettingPowerTile',
    );

    items.addAll([
      if (!hasNoItems) const Spacer(),
      IconButton.secondary(
          icon: const Icon(Icons.lock),
          onPressed: () async {
            try {
              final greeter =
                  context.read<GreeterProvider>() as GreeterLockscreenProvider;
              await greeter.lock();
            } catch (e) {
              debugPrint("Failed to lock session: $e");
            }
          }),
      IconButton.secondary(icon: const Icon(Icons.settings), onPressed: () {}),
      if (hasNoItems) const Spacer(),
      _QuickSettingsPowerButton(),
    ]);

    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8 * theme.scaling,
      children: items,
    );
  }
}

class _QuickSettingsChipPanel extends StatelessWidget {
  final List<QuickSettingContributor> contributors;

  const _QuickSettingsChipPanel({required this.contributors});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    List<Row> rows = [];
    final items = contributors
        .where((c) => c.canBuild(context))
        .map((c) => c.build(context))
        .toList();

    if (items.isEmpty) {
      return SizedBox(
        height: 50,
        child: Center(
          child: Text('No quick settings available').small().muted(),
        ),
      );
    }

    for (int i = 0; i < items.length; i += 2) {
      final firstItem = items[i];
      final secondItem = (i + 1 < items.length) ? items[i + 1] : null;

      assert(firstItem is QuickSettingChipTile, 'Expected QuickSettingTile');
      assert(
        secondItem == null || secondItem is QuickSettingChipTile,
        'Expected QuickSettingTile',
      );

      rows.add(Row(
        children: [
          Expanded(child: firstItem),
          SizedBox(width: 8 * theme.scaling),
          if (secondItem != null)
            Expanded(child: secondItem)
          else
            const Spacer(),
        ],
      ));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8 * theme.scaling,
      children: rows,
    );
  }
}

class _QuickSettingsSliderPanel extends StatelessWidget {
  final List<QuickSettingContributor> contributors;

  const _QuickSettingsSliderPanel({required this.contributors});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = contributors
        .where((c) => c.canBuild(context))
        .map((c) => c.build(context))
        .toList();

    assert(
      !items.any((e) => e is! QuickSettingSliderTile),
      'All items must be QuickSettingSliderTile',
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8 * theme.scaling,
      children: items,
    );
  }
}

class _QuickSettingsPowerButton extends StatefulWidget {
  const _QuickSettingsPowerButton({super.key});

  @override
  State<_QuickSettingsPowerButton> createState() =>
      _QuickSettingsPowerButtonState();
}

class _QuickSettingsPowerButtonState extends State<_QuickSettingsPowerButton> {
  Future<PowerActionCapability?> _checkCapability(
    Future<PowerActionCapability> Function() check,
  ) async {
    try {
      return await check();
    } catch (error, stack) {
      debugPrint('Power capability check failed: $error\n$stack');
      return null;
    }
  }

  bool _canOffer(PowerActionCapability? capability) =>
      capability?.shouldShowOptionAsAvailableOrDisabled ?? false;

  MenuButton _powerAction(
    String label,
    PowerActionCapability? capability,
    Future<void> Function(bool interactive) invoke,
  ) {
    final interactive =
        capability == PowerActionCapability.authenticationRequired;
    return MenuButton(
      trailing: interactive ? const Icon(Icons.lock_outline) : null,
      onPressed: !(capability?.shouldShowOptionAsDisabled ?? true)
          ? (_) async {
              try {
                await invoke(interactive);
              } catch (error, stack) {
                debugPrint('$label failed: $error\n$stack');
                if (!mounted) return;
                showToast(
                  context: context,
                  builder: (context, overlay) => SurfaceCard(
                    child: Basic(
                      title: Text('$label could not be completed'),
                      subtitle: const Text(
                          'Authorization may be required, or the system may be busy.'),
                    ),
                  ),
                );
              }
            }
          : null,
      child: Text(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IconButton.secondary(
      icon: const Icon(Icons.power_settings_new),
      onPressed: () {
        final powerService = context.read<PowerManagerService>();
        final sessionService = context.read<SessionManagerService>();

        // Recheck each time the menu opens: session policy and inhibitors change.
        final capabilities = Future.wait([
          _checkCapability(powerService.canSuspend),
          _checkCapability(powerService.canHibernate),
          _checkCapability(powerService.canReboot),
          _checkCapability(powerService.canShutdown),
        ]);

        showDropdown(
          context: context,
          builder: (context) {
            return FutureBuilder<List<PowerActionCapability?>>(
              future: capabilities,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final results = snapshot.data ??
                    List<PowerActionCapability?>.filled(4, null);
                return DropdownMenu(
                  children: [
                    if (_canOffer(results[0]))
                      _powerAction(
                          'Suspend',
                          results[0],
                          (interactive) =>
                              powerService.suspend(interactive: interactive)),
                    if (_canOffer(results[1]))
                      _powerAction(
                          'Hibernate',
                          results[1],
                          (interactive) =>
                              powerService.hibernate(interactive: interactive)),
                    if (_canOffer(results[2]))
                      _powerAction(
                          'Restart',
                          results[2],
                          (interactive) =>
                              powerService.reboot(interactive: interactive)),
                    if (_canOffer(results[3]))
                      _powerAction(
                          'Power Off',
                          results[3],
                          (interactive) =>
                              powerService.shutdown(interactive: interactive)),
                    if (results.contains(null))
                      const MenuLabel(
                          child:
                              Text('Some power options could not be checked.'))
                    else if (!results.any(_canOffer))
                      const MenuLabel(
                          child: Text('No power actions available.')),
                    const MenuDivider(),
                    MenuButton(
                      onPressed: (_) => sessionService.stopSession(),
                      child: const Text('Log Out'),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}
