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

import '../quick_setting_details_page.dart';
import '../quick_setting_item.dart';
import '../quick_setting_tile.dart';
import 'quick_setting_contributor.dart';
import 'quick_settings_details_controller.dart';

class WifiQuickSetting extends StatelessWidget
    implements QuickSettingContributor {
  const WifiQuickSetting({super.key});

  @override
  String get id => 'wifi';

  @override
  QuickSettingContributorType get type => QuickSettingContributorType.chip;

  @override
  Icon? createIcon(BuildContext context) {
    final network = context.watch<NetworkManagerService>();
    final ic = _getIcon(network.wifiDevices);
    return ic.$2 ? Icon(ic.$1) : null;
  }

  @override
  bool get hasDetails => true;

  @override
  Widget buildDetails(BuildContext context) {
    final network = context.watch<NetworkManagerService>();
    final enabled = _isEnabled(network);
    return QuickSettingDetailsPage(
      icon: _icon(network),
      title: _title(network),
      value: enabled,
      onToggle: (_) => _toggle(network),
      child: enabled
          ? const _WifiNetworkList()
          : const Text('Wi-Fi is off'),
    );
  }

  @override
  bool canBuild(BuildContext context) {
    final network = context.watch<NetworkManagerService>();
    return network.wifiDevices.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final network = context.watch<NetworkManagerService>();

    final wifiDevices = network.wifiDevices;
    if (wifiDevices.isEmpty) {
      throw Exception('No Wi-Fi devices available');
    }

    final enabled = _isEnabled(network);
    String subtitle = '';
    if (enabled) {
      int i = 0;
      for (final d in wifiDevices) {
        subtitle += (i > 0 ? ', ' : '');

        if (d.state == NetworkDeviceState.connecting) {
          subtitle += '...';
        } else if (d.state == NetworkDeviceState.disconnected) {
          subtitle += 'Disconnected';
        } else if (d.state == NetworkDeviceState.unavailable) {
          subtitle += 'Off';
        } else if (d.state == NetworkDeviceState.connected) {
          subtitle += d.accessPoints
                    .firstWhereOrNull((ap) => ap.connected)
                    ?.ssid ??
                'Unknown';
        } else {
          subtitle += 'Unknown';
        }

        i++;
      }
    } else {
      subtitle = 'Off';
    }

    final item = QuickSettingChipItem(
      id: id,
      title: _title(network),
      icon: _icon(network),
      isEnabled: enabled,
      subtitle: subtitle,
      hasDetails: hasDetails,
      onToggle: () => _toggle(network),
      onOpenDetails: () => QuickSettingsDetailsController.of(context).open(this),
    );

    return QuickSettingChipTile(item: item);
  }

  String _title(NetworkManagerService p) => p.wifiDevices.length == 1
          ? 'Wi-Fi'
          : 'Wi-Fi (${p.wifiDevices.length})';

  IconData _icon(NetworkManagerService p) => _getIcon(p.wifiDevices).$1;

  bool _isEnabled(NetworkManagerService p)
      => p.wifiDevices.any((d) => !d.isUnavailable);

  void _toggle(NetworkManagerService p)
      => _isEnabled(p)
          ? p.wifiDevices.forEach((d) => p.setEnabled(d, false))
          : p.setEnabled(p.wifiDevices.first, true);

  (IconData i, bool show) _getIcon(Iterable<NetworkWifiDevice> devices) {
    if (devices.isEmpty) {
      return (Icons.signal_wifi_off, false);
    }

    int sumSignal = 0;
    int connectedCount = 0;

    bool hasConnecting = false;
    bool hasUnknown = false;

    for (final device in devices) {
      switch (device.state) {
        case NetworkDeviceState.connected:
          final conn = device.activeConnection;
          if (conn == null) {
            hasUnknown = true;
          } else {
            sumSignal += conn.signalStrength;
            connectedCount++;
          }
          break;

        case NetworkDeviceState.connecting:
          hasConnecting = true;
          break;

        case NetworkDeviceState.unavailable:
        case NetworkDeviceState.disconnected:
          // Nothing to track
          break;

        default:
          hasUnknown = true;
          break;
      }
    }

    // 1 One or more connected, average signal strength
    if (connectedCount > 0) {
      final avgSignal = sumSignal ~/ connectedCount;

      return (_iconFromSignalStrenth(avgSignal), true);
    }

    // 2 None connected, but one or more connecting
    if (hasConnecting) {
      return (Icons.signal_wifi_statusbar_null, true);
    }

    // 3 All disconnected except unknown(s)
    if (hasUnknown) {
      return (Icons.signal_wifi_bad, true);
    }

    // 4 All disconnected
    return (Icons.signal_wifi_off, false);
  }

  static IconData _iconFromSignalStrenth(int strength, [bool lock = false]) {
    if (strength >= 75) {
      return lock ? Icons.signal_wifi_4_bar_lock : Icons.signal_wifi_4_bar;
    } else if (strength >= 50) {
      return lock ? Symbols.network_wifi_3_bar_locked : Symbols.network_wifi_3_bar;
    } else if (strength >= 25) {
      return lock ? Symbols.network_wifi_2_bar_locked : Symbols.network_wifi_2_bar;
    } else {
      return lock ? Symbols.network_wifi_1_bar_locked : Symbols.network_wifi_1_bar;
    }
  }
}

typedef _NetworkKey = (String, String);

_NetworkKey _keyOf(WifiAccessPoint ap) => (ap.ssid, ap.security.toLowerCase());

class _WifiNetworkList extends StatefulWidget {
  const _WifiNetworkList();

  @override
  State<_WifiNetworkList> createState() => _WifiNetworkListState();
}

class _WifiNetworkListState extends State<_WifiNetworkList> {
  final Set<Object> _scannedDevices = {};
  WifiAccessPoint? _selected;
  int _selectedIndex = 0;
  bool _busy = false;
  String? _scanError;

  Future<void> _scan(
    NetworkManagerService network,
    NetworkWifiDevice device,
  ) async {
    if (!mounted) return;
    try {
      await network.scanWifi(device);
    } catch (_) {
      if (mounted) {
        setState(() => _scanError = 'Could not refresh Wi-Fi networks.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final network = context.watch<NetworkManagerService>();
    final devices = network.wifiDevices.where((d) => !d.isUnavailable);
    for (final device in devices) {
      if (_scannedDevices.add(device.path)) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scan(network, device));
      }
    }

    final aps = _cleanAndOrderAccessPoints(devices.expand((d) => d.accessPoints));

    // Keep the editor at the same position, even across a gap in scan results.
    final selected = _selected;
    _NetworkKey? missing;
    if (selected != null) {
      final key = _keyOf(selected);
      final index = aps.indexWhere((ap) => _keyOf(ap) == key);
      if (index < 0) missing = key;
      final ap = index < 0 ? selected : aps.removeAt(index);
      aps.insert(_selectedIndex.clamp(0, aps.length), ap);
    }

    if (aps.isEmpty) {
      return Text(_scanError ?? 'No Wi-Fi networks available');
    }

    return ListView(
      shrinkWrap: true,
      children: [
        if (_scanError != null)
          Text(_scanError!),
        for (final (index, ap) in aps.indexed)
          _WifiNetworkItem(
            key: ValueKey(_keyOf(ap)),
            ap: ap,
            available: _keyOf(ap) != missing,
            selected: selected != null && _keyOf(ap) == _keyOf(selected),
            busy: _busy,
            onStart: () {
              if (_busy) return false;
              setState(() {
                _selected = ap;
                _selectedIndex = index;
                _busy = true;
              });
              return true;
            },
            onFailure: () => setState(() => _busy = false),
            onDismiss: () => setState(() {
              _selected = null;
              _busy = false;
            }),
          ),
      ],
    );
  }

  List<WifiAccessPoint> _cleanAndOrderAccessPoints(
    Iterable<WifiAccessPoint> accessPoints,
  ) {
    int compare(WifiAccessPoint a, WifiAccessPoint b) {
      if (a.connected != b.connected) return a.connected ? -1 : 1;

      final strength = b.strength.compareTo(a.strength);
      if (strength != 0)              return strength;

      final frequency = b.frequency.compareTo(a.frequency);
      if (frequency != 0)             return frequency;

      final name = a.ssid.toLowerCase().compareTo(b.ssid.toLowerCase());
      if (name != 0)                  return name;

      return a.path.value.compareTo(b.path.value);
    }

    final byNetwork = <_NetworkKey, WifiAccessPoint>{};
    for (final ap in accessPoints) {
      if (ap.ssid.isEmpty) continue;

      final networkKey = _keyOf(ap);
      final existing = byNetwork[networkKey];
      if (existing == null || compare(ap, existing) < 0) {
        byNetwork[networkKey] = ap;
      }
    }

    return byNetwork.values.toList()..sort(compare);
  }
}

class _WifiNetworkItem extends StatefulWidget {
  final WifiAccessPoint ap;
  final bool available;
  final bool selected;
  final bool busy;
  final bool Function() onStart;
  final VoidCallback onFailure;
  final VoidCallback onDismiss;

  const _WifiNetworkItem({
    super.key,
    required this.ap,
    required this.available,
    required this.selected,
    required this.busy,
    required this.onStart,
    required this.onFailure,
    required this.onDismiss,
  });

  @override
  State<_WifiNetworkItem> createState() => _WifiNetworkItemState();
}

class _WifiNetworkItemState extends State<_WifiNetworkItem>
    with AutomaticKeepAliveClientMixin {
  bool _hovered = false;
  bool _editing = false;
  String _password = '';
  String _error = '';

  bool get _hasSecurity =>
      !const {'', 'open', 'owe'}.contains(_keyOf(widget.ap).$2);
  bool get _isConnected => widget.ap.connected;
  bool get _connecting => widget.selected && widget.busy;

  @override
  bool get wantKeepAlive => widget.selected;

  @override
  void didUpdateWidget(_WifiNetworkItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      updateKeepAlive();
      if (!widget.selected) {
        _editing = false;
        _password = '';
        _error = '';
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    return _buildBase(
      onPressed: widget.busy || !widget.available ? null : () => _run(),
      onTapOutside: widget.selected && !widget.busy ? widget.onDismiss : null,
      onHover: (v) => setState(() => _hovered = v),
      hasHover: _hovered,
      theme: theme,
      child: _buildContent(theme),
    );
  }

  Widget _buildBase({
    required Widget child,
    required ThemeData theme,
    VoidCallback? onTapOutside,
    VoidCallback? onPressed,
    void Function(bool)? onHover,
    bool hasHover = false,
  }) => TapRegion(
    onTapOutside: (_) => onTapOutside?.call(),
    behavior: HitTestBehavior.translucent,
    child: MouseRegion(
      onEnter: (_) => onHover?.call(true),
      onExit: (_) => onHover?.call(false),
      opaque: false,
      hitTestBehavior: HitTestBehavior.translucent,
      child: _editing || _error.isNotEmpty
          ? Padding(
              padding: EdgeInsets.symmetric(vertical: 4 * theme.scaling),
              child: Card(
                filled: true,
                fillColor: hasHover
                    ? theme.colorScheme.secondary
                    : theme.colorScheme.card,
                child: child,
              ),
            )
          : GhostButton(
              onPressed: onPressed,
              child: child,
            ),
    ),
  );

  Widget _buildContent(ThemeData theme) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8 * theme.scaling,
    children: [
      Row(
        spacing: 8 * theme.scaling,
        children: [
          Icon(
            WifiQuickSetting._iconFromSignalStrenth(
              widget.ap.strength,
              _hasSecurity,
            ),
          ),
          Expanded(
            child: Text(
              widget.ap.ssid,
              textAlign: TextAlign.start,
              overflow: TextOverflow.ellipsis,
              style: ButtonStyle.ghost()
                  .textStyle
                  .call(context, {WidgetState.selected}),
            ),
          ),
          if (_connecting && !_editing)
            const CircularProgressIndicator()
          else if (_isConnected)
            (_hovered ? const Text("Disconnect") : const Icon(Icons.check))
          else if (_hovered && !_editing && _error.isEmpty)
            const Text("Connect"),
        ],
      ),
      if (_editing)
        _buildDetails(theme),
      if (!widget.available)
        const Text('Network out of range. Waiting for it to reappear.'),
      if (_error.isNotEmpty)
        Text(
          _error,
          style: theme.typography.small.copyWith(color: Colors.red),
        ),
      if (_error.isNotEmpty && !_editing && widget.available)
        Wrap(
          children: [
            GhostButton(
                onPressed: () => _run(), child: const Text('Retry')),
            if (_hasSecurity && !_isConnected)
              GhostButton(
                onPressed: () => setState(() {
                  _editing = true;
                  _error = '';
                }),
                child: const Text('Enter password'),
              ),
          ],
        ),
    ],
  );

  Widget _buildDetails(ThemeData theme) {
    return Row(
      spacing: 8 * theme.scaling,
      children: [
        const Icon(Icons.lock),
        Expanded(
          child: TextField(
            autofocus: true,
            features: [
              const InputFeature.passwordToggle(
                visibility: InputFeatureVisibility.textNotEmpty,
                mode: PasswordPeekMode.hold,
              ),
            ],
            hintText: "Password",
            placeholder: const Text("Password"),
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            filled: true,
            enabled: !_connecting,
            onChanged: (v) => setState(() {
              _password = v;
              _error = '';
            }),
            onSubmitted: (v) => _run(v),
          ),
        ),
        PrimaryButton(
          onPressed: widget.busy || !widget.available || _password.isEmpty
              ? null
              : () => _run(_password),
          child: _connecting
              ? const CircularProgressIndicator()
              : const Text("Connect"),
        ),
      ],
    );
  }

  Future<void> _run([String password = '']) async {
    if (widget.busy || !widget.available || (_editing && password.isEmpty)) {
      return;
    }

    final network = context.read<NetworkManagerService>();
    final ap = widget.ap;
    final disconnect = ap.connected;
    if (_editing && disconnect) {
      widget.onDismiss();
      return;
    }

    if (!widget.onStart()) return;
    setState(() => _error = '');

    try {
      final device = network.wifiDevices.firstWhereOrNull(
        (d) => d.accessPoints.any((current) => current.path == ap.path),
      );
      if (device == null) {
        throw WifiConnectException('Network no longer available.');
      }
      if (disconnect) {
        await network.disconnectWifi(device);
      } else {
        await network.connectWifi(device, ap, password);
      }
      if (mounted) widget.onDismiss();
      return;
    } on WifiAuthException {
      if (!mounted) return;
      _editing = _hasSecurity;
      _error = !_editing || password.isNotEmpty
          ? 'Authentication failed. Check your credentials.'
          : '';
    } on WifiConnectException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = disconnect
          ? 'Could not disconnect from Wi-Fi.'
          : 'Could not connect to Wi-Fi.';
    }

    if (mounted) widget.onFailure();
  }
}
