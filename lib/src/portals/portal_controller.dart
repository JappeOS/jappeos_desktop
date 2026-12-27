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

import 'package:jdwm/jdwm.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

import 'portal_registry.dart';

class PortalWidget extends StatefulWidget {
  final GlobalKey<WindowManagerState>? windowManager;
  final PortalRegistry registry;
  final Widget child;

  const PortalWidget({
    super.key,
    this.windowManager,
    required this.registry,
    required this.child,
  });

  @override
  State<PortalWidget> createState() => _PortalWidgetState();
}

class _PortalWidgetState extends State<PortalWidget> {
  WindowManagerState? _observedWm;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bind());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(covariant PortalWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
  }

  @override
  void dispose() {
    _unbind();
    super.dispose();
  }

  void _bind() {
    if (!mounted) {
      return;
    }
    final wm = widget.windowManager?.currentState ?? WindowManager.of(context);
    if (wm == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _bind());
      return;
    }
    if (identical(_observedWm, wm)) {
      return;
    }
    _unbind();
    _observedWm = wm;
    for (final it in widget.registry.entries) {
      try {
        it.setData(
          (e) => _observedWm!.pushWindow(e),
          (e) => _observedWm!.requestClose(e.id),
          context,
        );
        it.doAttach();
      } catch (e, st) {
        debugPrint("Failed to attach PortalEntry: $e\n$st");
      }
    }
  }

  void _unbind() {
    for (final it in widget.registry.entries) {
      try {
        it.doDetach();
      } catch (e, st) {
        debugPrint("Failed to detach PortalEntry: $e\n$st");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}