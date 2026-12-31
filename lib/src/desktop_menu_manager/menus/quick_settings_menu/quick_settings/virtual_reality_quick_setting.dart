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

// ignore_for_file: avoid_function_literals_in_foreach_calls

import 'package:collection/collection.dart';
import 'package:jappeos_services/jappeos_services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

import '../../../../components/animated_dropdown_arrow_icon.dart';
import '../quick_setting_details_page.dart';
import '../quick_setting_item.dart';
import '../quick_setting_tile.dart';
import 'quick_setting_contributor.dart';
import 'quick_settings_details_controller.dart';

class VirtualRealityQuickSetting extends StatelessWidget
    implements QuickSettingContributor {
  const VirtualRealityQuickSetting({super.key});

  @override
  String get id => 'virtual_reality';

  @override
  QuickSettingContributorType get type => QuickSettingContributorType.chip;

  @override
  Icon? createIcon(BuildContext context) {
    final vr = context.watch<VirtualRealityService>();
    if (!_isEnabled(vr)) return null;

    Color? color;
    if (vr.sessionRunning) {
      color = Colors.amber;
    } else if (vr.headsetConnected) {
      color = null;
    } else if (vr.pairingEnabled) {
      color = Colors.indigo;
    } else if (vr.backendAvailable || vr.backendRunning) {
      color = Theme.of(context).colorScheme.mutedForeground;
    }

    return Icon(_icon(), color: color);
  }

  @override
  bool get hasDetails => true;

  @override
  Widget buildDetails(BuildContext context) {
    final vr = context.watch<VirtualRealityService>();
    final enabled = _isEnabled(vr);
    return QuickSettingDetailsPage(
      icon: _icon(),
      title: _title(),
      value: enabled,
      onToggle: (_) => _toggle(vr),
      child: enabled
          ? const _VirtualRealitySettings()
          : const Text('Virtual reality is off'),
    );
  }

  @override
  bool canBuild(BuildContext context) {
    final vr = context.watch<VirtualRealityService>();
    return vr.status == ServiceStatus.ready;
  }

  @override
  Widget build(BuildContext context) {
    final vr = context.watch<VirtualRealityService>();
    final enabled = _isEnabled(vr);

    var headsetName = vr.headsetName.trim();
    if (headsetName.isEmpty) {
      headsetName = "Unknown";
    }

    String subtitle = '';
    if (vr.sessionRunning) {
      subtitle = "In Session: $headsetName";
    } else if (vr.headsetConnected) {
      subtitle = "Connected: $headsetName";
    } else if (vr.pairingEnabled) {
      subtitle = "Pairing";
    } else if (vr.backendAvailable) {
      subtitle = "Available";
    } else if (vr.backendRunning) {
      subtitle = "...";
    } else {
      subtitle = "Off";
    }

    final item = QuickSettingChipItem(
      id: id,
      title: _title(),
      icon: _icon(),
      isEnabled: enabled,
      subtitle: subtitle,
      hasDetails: hasDetails,
      onToggle: () => _toggle(vr),
      onOpenDetails: () => QuickSettingsDetailsController.of(context).open(this),
    );

    return QuickSettingChipTile(item: item);
  }

  String _title() => "Virtual Reality";

  IconData _icon() => Symbols.head_mounted_device;

  bool _isEnabled(VirtualRealityService p) => p.backendRunning;

  void _toggle(VirtualRealityService p) async {
    if (p.backendAvailable) {
      try {
        await p.setState(false);
      } catch (e) {
        debugPrint("Failed to set VR state to false: $e");
      }
    } else if (!p.backendRunning) {
      try {
        await p.setState(true);
      } catch (e) {
        debugPrint("Failed to set VR state to true: $e");
      }
    }
  }
}

class _VirtualRealitySettings extends StatefulWidget {
  const _VirtualRealitySettings();

  @override
  State<_VirtualRealitySettings> createState() => _VirtualRealitySettingsState();
}

class _VirtualRealitySettingsState extends State<_VirtualRealitySettings> {
  bool _pairingToggleInProgress = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vr = context.watch<VirtualRealityService>();
    final widgets = vr.headsetConnected
        ? _buildConnected(vr)
        : _buildNotConnected(vr, theme);
    return ListView.builder(
      shrinkWrap: true,
      itemCount: widgets.length,
      itemBuilder: (context, index) {
        return widgets[index];
      },
    );
  }

  List<Widget> _buildConnected(VirtualRealityService vr) {
    final headsetName = vr.headsetName.trim();
    final lowestRefeshRate = vr.supportedRefreshRates.minOrNull?.round();
    final highestRefeshRate = vr.supportedRefreshRates.maxOrNull?.round();
    final refreshRateRange = lowestRefeshRate == null || highestRefeshRate == null
        ? "Unknown"
        : (lowestRefeshRate == highestRefeshRate
            ? "$lowestRefeshRate Hz"
            : "$lowestRefeshRate–$highestRefeshRate Hz");

    String supportedFromBool(bool? value) {
      if (value == null) {
        return "Unknown";
      }
      return value ? "Supported" : "Not Supported";
    }

    return [
      _ConnectedVirtualRealityItem(
        name: headsetName.isEmpty ? "Unknown" : headsetName,
        onDisconnect: () async {
          try {
            await vr.disconnectDevice();
          } catch (e) {
            debugPrint("Failed to disconnect VR device: $e");
          }
        },
      ),
      GhostButton(
        leading: const Icon(Icons.animation),
        trailing: Text(refreshRateRange),
        onPressed: null,
        child: const Text(
          "Refresh Rate",
          textAlign: TextAlign.start,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      GhostButton(
        leading: const Icon(Icons.waving_hand),
        trailing: Text(supportedFromBool(vr.handTrackingSupported)),
        onPressed: null,
        child: const Text(
          "Hand Tracking",
          textAlign: TextAlign.start,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      GhostButton(
        leading: const Icon(Icons.remove_red_eye),
        trailing: Text(supportedFromBool(vr.eyeTrackingSupported)),
        onPressed: null,
        child: const Text(
          "Eye Tracking",
          textAlign: TextAlign.start,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      GhostButton(
        leading: const Icon(Icons.face),
        trailing: Text(supportedFromBool(vr.faceTrackingSupported)),
        onPressed: null,
        child: const Text(
          "Face Tracking",
          textAlign: TextAlign.start,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ];
  }

  List<Widget> _buildNotConnected(VirtualRealityService vr, ThemeData theme) {
    final pairing = vr.pairingEnabled;
    final pairingPin = vr.pairingPin;
    return [
      OutlineButton(
        leading: const Icon(Icons.connect_without_contact),
        trailing: _pairingToggleInProgress
            ? const AspectRatio(aspectRatio: 1, child: CircularProgressIndicator())
            : Switch(
                value: pairing,
                onChanged: (v) => _handlePairing(vr, v),
              ),
        onPressed: () => _handlePairing(vr, !pairing),
        child: Text(
          pairingPin.isNotEmpty ? "Pairing (PIN: $pairingPin)" : "Pairing",
          textAlign: TextAlign.start,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      Gap(8 * theme.scaling),
      const Divider(),
      Gap(8 * theme.scaling),
      if (vr.pairedDevices.isEmpty)
        SizedBox(
          height: 50,
          child: Center(
            child: Text('You have no paired VR devices.').small().muted(),
          ),
        ),
      for (final device in vr.pairedDevices)
        _VirtualRealityItem(
          key: ValueKey(device.name),
          name: device.name,
          onRename: (p0) async {
            if (p0.trim().isEmpty || p0.length > 100) {
              debugPrint("Cannot rename VR device: invalid name.");
              return;
            }
            try {
              await vr.renameDevice(device, p0);
            } catch (e) {
              debugPrint("Failed to rename VR device: $e");
            }
          },
          onForget: () async {
            try {
              await vr.forgetDevice(device);
            } catch (e) {
              debugPrint("Failed to forget VR device: $e");
            }
          },
        ),
    ];
  }

  void _handlePairing(VirtualRealityService vr, bool value) async {
    if (_pairingToggleInProgress) return;

    setState(() => _pairingToggleInProgress = true);

    try {
      if (vr.pairingEnabled) {
        await vr.disablePairing();
      } else {
        await vr.enablePairing(60 * 5);
      }
    } catch (e) {
      debugPrint("Failed to toggle pairing: $e");
    } finally {
      if (mounted) {
        setState(() => _pairingToggleInProgress = false);
      }
    }
  }
}

class _VirtualRealityItem extends StatefulWidget {
  final String name;
  final Future<void> Function(String)? onRename;
  final Future<void> Function()? onForget;

  const _VirtualRealityItem({
    super.key,
    required this.name,
    this.onRename,
    this.onForget,
  });

  @override
  State<_VirtualRealityItem> createState() => _VirtualRealityItemState();
}

class _VirtualRealityItemState extends State<_VirtualRealityItem> {
  bool _selected = false;
  bool _renaming = false;
  bool _renameSubmitInProgress = false;
  bool _forgetInProgress = false;
  late final TextEditingController _controller;
  late final FocusNode _buttonFocus;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.name);
    _buttonFocus = FocusNode();
  }

  @override
  void dispose() {
    _buttonFocus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Button(
      leading: const Icon(Symbols.head_mounted_device),
      trailing: _renameSubmitInProgress || _forgetInProgress
          ? const AspectRatio(aspectRatio: 1, child: CircularProgressIndicator())
          : AnimatedDropdownArrowIcon(expanded: _selected),
      style: _selected
          ? const ButtonStyle.secondary()
          : const ButtonStyle.ghost(),
      focusNode: _buttonFocus,
      enabled: !_renaming,
      onPressed: () {
        if (_renaming) return;
        setState(() => _selected = true);
        showDropdown(
          context: context,
          consumeOutsideTaps: true,
          alignment: Alignment.topRight,
          anchorAlignment: Alignment.bottomRight,
          builder: (context) {
            return DropdownMenu(
              children: [
                MenuButton(
                  leading: const Icon(Icons.edit),
                  onPressed: widget.onRename != null ? (_) => setState(() {
                    if (_renameSubmitInProgress || _forgetInProgress) return;
                    _renaming = true;
                    _controller.text = widget.name;
                  }) : null,
                  child: const Text('Rename'),
                ),
                MenuButton(
                  leading: const Icon(Icons.delete, color: Colors.red),
                  onPressed: widget.onForget != null
                      ? (_) => _forget()
                      : null,
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: Colors.red),
                    child: const Text('Forget'),
                  ),
                ),
              ],
            );
          },
        ).future.whenComplete(() {
          if (!mounted) return;
          setState(() => _selected = false);
        });
      },
      child: _renaming
          ? TextField(
            controller: _controller,
            autofocus: true,
            features: _renameSubmitInProgress ? const [] : [
              InputFeature.trailing(
                IconButton.text(
                  icon: const Icon(Icons.close),
                  enabled: true,
                  onPressed: () => _cancelRenaming(),
                  density: ButtonDensity.compact,
                ),
              ),
              InputFeature.trailing(
                IconButton.text(
                  icon: const Icon(Icons.arrow_forward),
                  enabled: true,
                  onPressed: () => _finishRenaming(_controller.text),
                  density: ButtonDensity.compact,
                ),
              ),
            ],
            onTapOutside: (event) => _cancelRenaming(),
            onSubmitted: (value) => _finishRenaming(value),
          )
          : Text(
            widget.name,
            textAlign: TextAlign.start,
            overflow: TextOverflow.ellipsis,
          ),
    );
  }

  void _forget() async {
    if (_forgetInProgress ||
        _renameSubmitInProgress ||
        widget.onForget == null) {
      return;
    }

    _cancelRenaming();
    setState(() => _forgetInProgress = true);

    try {
      await widget.onForget?.call();
    } finally {
      if (mounted) {
        setState(() => _forgetInProgress = false);
      }
    }
  }

  void _finishRenaming(final String name) async {
    if (_renameSubmitInProgress ||
        _forgetInProgress ||
        widget.onRename == null) {
      return;
    }

    _cancelRenaming();
    setState(() => _renameSubmitInProgress = true);

    try {
      await widget.onRename?.call(name);
    } finally {
      if (mounted) {
        setState(() => _renameSubmitInProgress = false);
      }
    }
  }

  void _cancelRenaming() {
    if (_renameSubmitInProgress) return;
    _buttonFocus.unfocus();
    setState(() => _renaming = false);
  }
}

class _ConnectedVirtualRealityItem extends StatefulWidget {
  final String name;
  final Future<void> Function() onDisconnect;

  const _ConnectedVirtualRealityItem({
    required this.name,
    required this.onDisconnect,
  });

  @override
  State<_ConnectedVirtualRealityItem> createState() => _ConnectedVirtualRealityItemState();
}

class _ConnectedVirtualRealityItemState extends State<_ConnectedVirtualRealityItem> {
  bool _hovered = false;
  bool _isDisconnecting = false;

  @override
  Widget build(BuildContext context) {
    final name = widget.name.trim();
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      opaque: false,
      hitTestBehavior: HitTestBehavior.translucent,
        child: OutlineButton(
        leading: const Icon(Symbols.head_mounted_device),
        trailing: _hovered
            ? const Text("Disconnect")
            : const Icon(Icons.check),
        onPressed: () => _disconnect(),
        child: Text(
          name.isEmpty ? "Unknown" : name,
          textAlign: TextAlign.start,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  void _disconnect() async {
    if (_isDisconnecting) return;
    setState(() => _isDisconnecting = true);
    try {
      await widget.onDisconnect();
    } finally {
      if (mounted) {
        setState(() => _isDisconnecting = false);
      }
    }
  }
}