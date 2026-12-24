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

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:freedesktop_desktop_entry/freedesktop_desktop_entry.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

import '../provider/desktop_entry_provider.dart';
import '../provider/gpu_info_provider.dart';
import '../provider/application_resolver.dart';
import 'application_icon.dart';

enum DesktopApplicationItemState {
  none,
  open,
  focused,
}

/// A basic widget that has the logo of an app and also the name below.
class DesktopApplicationItem extends StatefulWidget {
  final bool custom;
  final String? customTitle;
  final Widget? customChild;
  final String? entry;
  final ResolvedApplication? application;
  final bool showTitle;
  final DesktopApplicationItemState itemState;
  final double sizeFactor;
  final BorderRadiusGeometry? borderRadius;
  final void Function()? onPressed;
  final void Function()? onPressedSecondary;

  const DesktopApplicationItem._({
    super.key,
    this.custom = false,
    this.customTitle,
    this.customChild,
    this.entry,
    this.application,
    this.showTitle = true,
    this.itemState = DesktopApplicationItemState.none,
    this.sizeFactor = 1.0,
    this.borderRadius,
    this.onPressed,
    this.onPressedSecondary,
  });

  factory DesktopApplicationItem.icon({
    Key? key,
    required String entry,
    ResolvedApplication? application,
    DesktopApplicationItemState itemState = DesktopApplicationItemState.none,
    double sizeFactor = 1,
    BorderRadiusGeometry? borderRadius,
    void Function()? onPressed,
    void Function()? onPressedSecondary,
  }) {
    return DesktopApplicationItem._(
      key: key,
      entry: entry,
      application: application,
      showTitle: false,
      itemState: itemState,
      sizeFactor: sizeFactor,
      borderRadius: borderRadius,
      onPressed: onPressed,
      onPressedSecondary: onPressedSecondary,
    );
  }

  factory DesktopApplicationItem.iconWithTitle({
    Key? key,
    required String entry,
    ResolvedApplication? application,
    DesktopApplicationItemState itemState = DesktopApplicationItemState.none,
    BorderRadiusGeometry? borderRadius,
    void Function()? onPressed,
    void Function()? onPressedSecondary,
  }) {
    return DesktopApplicationItem._(
      key: key,
      entry: entry,
      application: application,
      showTitle: true,
      itemState: itemState,
      borderRadius: borderRadius,
      onPressed: onPressed,
      onPressedSecondary: onPressedSecondary,
    );
  }

  factory DesktopApplicationItem.custom({
    Key? key,
    String? title,
    required Widget child,
    DesktopApplicationItemState itemState = DesktopApplicationItemState.none,
    double sizeFactor = 1,
    BorderRadiusGeometry? borderRadius,
    void Function()? onPressed,
    void Function()? onPressedSecondary,
  }) {
    return DesktopApplicationItem._(
      key: key,
      custom: true,
      customTitle: title,
      customChild: child,
      showTitle: false,
      itemState: itemState,
      sizeFactor: sizeFactor,
      borderRadius: borderRadius,
      onPressed: onPressed,
      onPressedSecondary: onPressedSecondary,
    );
  }

  @override
  _DesktopApplicationItemState createState() => _DesktopApplicationItemState();
}

class _DesktopApplicationItemState extends State<DesktopApplicationItem> {
  // Keep the active gesture and scale animation when the tooltip wrapper changes.
  final _interactionKey = GlobalKey();
  Widget? _icon;
  late String _title;
  bool _isHovered = false, _isPressed = false;
  double _scale = 1.0;
  bool _animationDone = true;

  double get _width =>
      widget.showTitle ? 100 * widget.sizeFactor : 80 * widget.sizeFactor;

  double? get _height => widget.showTitle ? null : 80 * widget.sizeFactor;

  void setPressed(bool pressed) => setState(() {
    _isPressed = pressed;
    if (pressed) {
      _scale = 0.7;
      _animationDone = false;
    } else if (_animationDone) {
      _scale = 1.0;
    }
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    var iconSize = _width - (4 * theme.scaling) * 1.25;
    if (iconSize > 60) iconSize = 60;
    iconSize *= widget.sizeFactor;

    if (widget.custom) {
      return _buildBase(
        iconSize: iconSize,
        title: widget.customTitle ?? "Unknown",
        onTap: widget.onPressed,
        onSecondaryTap: widget.onPressedSecondary,
        child: widget.customChild,
      );
    }

    final desktopEntryProvider = context.watch<DesktopEntryProvider>();
    final application = widget.application ??
        desktopEntryProvider.resolver.forEntry(widget.entry ?? '');
    final entry = application.entry;

    _title = application.title;
    _icon = ApplicationIcon(
      application: application,
      service: desktopEntryProvider.icons,
      size: iconSize,
    );

    return _buildBase(
      iconSize: iconSize,
      title: _title,
      onTap: widget.onPressed ??
          (entry != null
              ? () => desktopEntryProvider.launchDesktopEntry(
                  entry,
                  context.read<GpuInfoProvider>(),
                )
              : null),
      onSecondaryTap: widget.onPressedSecondary,
    );
  }

  Widget _buildBase({
    required double iconSize,
    String title = "Unknown",
    void Function()? onTap,
    void Function()? onSecondaryTap,
    Widget? child,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hoveredColor = colorScheme.primary.withValues(alpha: 0.08);
    final pressedColor = colorScheme.primary.withValues(alpha: 0.12);
    final contextMenuOpen = DesktopApplicationContextMenuScope.isOpen(context);
    return SizedBox(
      width: _width,
      height: _height,
      child: RepaintBoundary(
        child: _buildMaybeTooltip(
          title: title,
          showTooltip: !widget.showTitle && !contextMenuOpen,
          child: MouseRegion(
            key: _interactionKey,
            onEnter: (_) => setState(() => _isHovered = true),
            onExit: (_) => setState(() => _isHovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              onTapDown: (_) => setPressed(true),
              onTapUp: (_) => setPressed(false),
              onTapCancel: () => setPressed(false),
              onSecondaryTap: onSecondaryTap,
              onSecondaryTapDown: (_) => setPressed(true),
              onSecondaryTapUp: (_) => setPressed(false),
              onSecondaryTapCancel: () => setPressed(false),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _isPressed
                      ? pressedColor
                      : (_isHovered ||
                              widget.itemState ==
                                  DesktopApplicationItemState.focused ||
                              contextMenuOpen
                          ? hoveredColor
                          : null),
                  borderRadius: widget.borderRadius ??
                      BorderRadius.circular(8 * theme.scaling),
                ),
                child: Padding(
                  padding: widget.showTitle
                      ? EdgeInsets.symmetric(vertical: 4 * theme.scaling)
                      : EdgeInsets.zero,
                  child: _buildMaybeIndicator(
                    theme: theme,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 4 * theme.scaling,
                      children: [
                        AnimatedScale(
                          scale: _scale,
                          curve: Curves.easeOut,
                          duration: const Duration(milliseconds: 75),
                          onEnd: () => setState(() {
                            if (!_isPressed) _scale = 1.0;
                            _animationDone = true;
                          }),
                          child: SizedBox(
                            width: iconSize,
                            height: iconSize,
                            child: FittedBox(
                              fit: BoxFit.contain,
                              child: child ??
                                  _buildIcon(
                                    width: iconSize,
                                    height: iconSize,
                                  ),
                            ),
                          ),
                        ),
                        if (widget.showTitle)
                          Text(
                            title,
                            overflow: _isHovered
                                ? TextOverflow.visible
                                : TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            maxLines: _isHovered ? 3 : 1,
                          ).small(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIcon({double? width, double? height}) =>
      SizedBox(width: width, height: height, child: _icon);

  Widget _buildMaybeIndicator({
    required ThemeData theme,
    required Widget child,
  }) {
    // Keep the scale animation and the last loaded icon mounted while the
    // running indicator appears or disappears.
    final isExpanded = widget.itemState == DesktopApplicationItemState.focused;
    return Stack(
      alignment: Alignment.center,
      children: [
        child,
        if (widget.itemState != DesktopApplicationItemState.none)
          Align(
            alignment: const Alignment(0.0, 0.9),
            child: SizedBox(
              width: isExpanded ? 27 * theme.scaling : 4 * theme.scaling,
              height: 4 * theme.scaling,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(theme.radiusLg),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMaybeTooltip({
    required String title,
    required Widget child,
    required bool showTooltip,
  }) {
    if (!showTooltip) return child;
    return Tooltip(
      tooltip: (_) => TooltipContainer(child: Text(title)),
      alignment: const Alignment(0.0, -1.15),
      child: child,
    );
  }
}

class DesktopApplicationContextMenu extends StatefulWidget {
  final String? entryId;
  final DesktopEntry? desktopEntry;
  final Widget child;
  final void Function()? onQuitAction;
  final void Function()? onOpenDetailsAction;
  final void Function()? onPinToDockAction;
  final void Function()? onUnpinFromDockAction;
  /// Gets called after an action is performed, such as launching the
  /// application, opening details, or quitting. This can be used to close
  /// the application launcher, for example.
  final void Function()? onActionPerformed;
  final void Function()? onOpened;
  final void Function()? onClosed;

  const DesktopApplicationContextMenu({
    super.key,
    this.entryId,
    this.desktopEntry,
    required this.child,
    this.onQuitAction,
    this.onOpenDetailsAction,
    this.onPinToDockAction,
    this.onUnpinFromDockAction,
    this.onActionPerformed,
    this.onOpened,
    this.onClosed,
  }) : assert((entryId != null) ^ (desktopEntry != null),
          "Either entryId or desktopEntry must be provided.");

  factory DesktopApplicationContextMenu.fromEntry({
    Key? key,
    required DesktopEntry entry,
    required Widget child,
    void Function()? onQuit,
    void Function()? onOpenDetails,
    void Function()? onPinToDock,
    void Function()? onUnpinFromDock,
    void Function()? onActionPerformed,
    void Function()? onOpened,
    void Function()? onClosed,
  }) {
    return DesktopApplicationContextMenu(
      key: key,
      desktopEntry: entry,
      onQuitAction: onQuit,
      onOpenDetailsAction: onOpenDetails,
      onPinToDockAction: onPinToDock,
      onUnpinFromDockAction: onUnpinFromDock,
      onActionPerformed: onActionPerformed,
      onOpened: onOpened,
      onClosed: onClosed,
      child: child,
    );
  }

  @override
  State<DesktopApplicationContextMenu> createState()
      => _DesktopApplicationContextMenuState();
}

class _DesktopApplicationContextMenuState extends State<DesktopApplicationContextMenu> {
  DesktopEntry? _entry;
  List<MenuButton> _actionItems = [];
  final ValueNotifier<bool> _isOpen = ValueNotifier(false);

  bool get hasWindowActions => widget.onOpenDetailsAction != null || widget.onQuitAction != null;
  bool get hasDockActions => widget.onPinToDockAction != null || widget.onUnpinFromDockAction != null;

  @override
  void initState() {
    super.initState();

    if (widget.entryId == null && widget.desktopEntry != null) {
      _entry = widget.desktopEntry;
      _handleEntry(_entry);
    }
  }

  @override
  void dispose() {
    _isOpen.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant DesktopApplicationContextMenu oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.desktopEntry != widget.desktopEntry &&
        widget.entryId == null &&
        widget.desktopEntry != null) {
      _entry = widget.desktopEntry;
      _handleEntry(_entry);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.desktopEntry == null && widget.entryId != null) {
      final provider = context.watch<DesktopEntryProvider>();
      _entry = provider.resolver.forEntry(widget.entryId!).entry;
      _handleEntry(_entry);
    }

    if (_entry == null && !hasWindowActions && !hasDockActions) {
      return widget.child;
    }

    return Listener(
      onPointerDown: (event) {
        if (event.buttons != kSecondaryMouseButton) return;
        _isOpen.value = true;
        showDropdown(
          context: context,
          offset: const Offset(0, 10),
          builder: (context) {
            return DropdownMenu(
              children: _buildContextMenuItems(context),
            );
          },
        ).future.then((_) {
          _isOpen.value = false;
          widget.onClosed?.call();
        });
        widget.onOpened?.call();
      },
      behavior: HitTestBehavior.translucent,
      child: DesktopApplicationContextMenuScope(
        isOpen: _isOpen,
        child: widget.child,
      ),
    );
  }

  List<MenuItem> _buildContextMenuItems(BuildContext context) {
    final entry = _entry;
    final gpuInfo = _entry == null ? null : context.watch<GpuInfoProvider>();
    return <MenuItem>[
      if (entry != null)
        MenuButton(
          onPressed: (_) => _wrapActionCallback(() => _launch(entry)),
          child: Text("Launch"),
        ),
      ..._actionItems,
      if (entry != null && gpuInfo != null && gpuInfo.hasDiscreteGpu) ...[
        const MenuDivider(),
        MenuCheckbox(
          value: gpuInfo.getUsesDiscreteGpu(entry),
          onChanged: (_, value) => gpuInfo.setUsesDiscreteGpu(entry, value),
          autoClose: false,
          child: const Text('Use Discrete GPU'),
        ),
      ],
      if (entry != null && hasDockActions)
        const MenuDivider(),
      if (widget.onPinToDockAction != null)
        MenuButton(
          onPressed: (_) => _wrapActionCallback(() => widget.onPinToDockAction!()),
          child: Text('Pin to Dock'),
        ),
      if (widget.onUnpinFromDockAction != null)
        MenuButton(
          onPressed: (_) => _wrapActionCallback(() => widget.onUnpinFromDockAction!()),
          child: Text('Unpin from Dock'),
        ),
      if (entry != null && hasWindowActions)
        const MenuDivider(),
      if (widget.onOpenDetailsAction != null)
        MenuButton(
          onPressed: (_) => _wrapActionCallback(() => widget.onOpenDetailsAction!()),
          child: Text('Open Details'),
        ),
      if (widget.onQuitAction != null)
        MenuButton(
          onPressed: (_) => _wrapActionCallback(() => widget.onQuitAction!()),
          child: Text('Quit'),
        ),
    ];
  }

  void _handleEntry(DesktopEntry? entry) {
    /*_useDiscreteGpu = entry?.entries
        [DesktopEntryKey.prefersNonDefaultGpu.string]?.value.getBoolean() ?? false;*/
        // TODO: Implement a proper way to store if the entry prefers a non-default GPU in the provider.
    _actionItems = entry?.actions.entries.map((action) {
      final name = action.value[DesktopEntryKey.name.string]?.value ?? action.key;
      return MenuButton(
        onPressed: (_) => _wrapActionCallback(() => _launch(entry, action.key)),
        child: Text(name),
      );
    }).toList() ?? [];
  }

  void _launch(DesktopEntry entry, [String action = ""]) {
    context.read<DesktopEntryProvider>().launchDesktopEntry(
      entry,
      context.read<GpuInfoProvider>(),
      action: action,
    );
  }

  void _wrapActionCallback(void Function() callback) {
    try {
      callback();
    } finally {
      widget.onActionPerformed?.call();
    }
  }
}

class DesktopApplicationContextMenuScope extends InheritedNotifier<ValueListenable<bool>> {
  const DesktopApplicationContextMenuScope({
    super.key,
    required ValueListenable<bool> isOpen,
    required super.child,
  }) : super(notifier: isOpen);

  static bool isOpen(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<DesktopApplicationContextMenuScope>()
            ?.notifier
            ?.value ??
        false;
  }
}
