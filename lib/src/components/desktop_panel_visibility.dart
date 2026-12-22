import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:jdwm/jdwm.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' show kDefaultDuration;

import '../constants.dart';
import '../desktop_menu_manager/desktop_menu_controller.dart';

/// Resolves fullscreen policy once per monitor. The dock has its own auto-hide
/// behavior, but even its reveal strip must be disabled over fullscreen clients.
class DesktopPanelVisibility extends StatefulWidget {
  const DesktopPanelVisibility({
    super.key,
    required this.menuController,
    required this.monitorId,
    required this.dock,
    required this.topBar,
  });

  final String monitorId;
  final DesktopMenuController menuController;
  final Widget dock;
  final Widget topBar;

  @override
  State<DesktopPanelVisibility> createState() => _DesktopPanelVisibilityState();
}

class _DesktopPanelVisibilityState extends State<DesktopPanelVisibility> {
  WindowManagerState? _manager;
  bool _hidden = false;
  bool _laidOut = false;
  bool _refreshScheduled = false;

  @override
  void initState() {
    super.initState();
    widget.menuController.addListener(_refresh);

    // Start all panels offscreen. The dock measures its bounds in this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _laidOut = true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final manager = WindowManager.of(context);
    if (!identical(manager, _manager)) {
      _manager?.focusedFullscreenMonitor.removeListener(_refresh);
      _manager = manager;
      _manager?.focusedFullscreenMonitor.addListener(_refresh);
    }
    _hidden = _shouldHide;
  }

  @override
  void didUpdateWidget(covariant DesktopPanelVisibility oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.menuController != widget.menuController) {
      oldWidget.menuController.removeListener(_refresh);
      widget.menuController.addListener(_refresh);
    }
    _hidden = _shouldHide;
  }

  bool get _shouldHide =>
      widget.menuController.currentMenu == null &&
      _manager?.focusedFullscreenMonitor.value == widget.monitorId;

  void _refresh() {
    if (!mounted || _hidden == _shouldHide) return;

    // Inventory notifications can arrive during the manager's layout/build.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_refreshScheduled) return;
      _refreshScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _refreshScheduled = false;
        _refresh();
      });
      return;
    }

    setState(() => _hidden = _shouldHide);
  }

  @override
  void dispose() {
    _manager?.focusedFullscreenMonitor.removeListener(_refresh);
    widget.menuController.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showBar = _laidOut && !_hidden;
    return Stack(
      children: [
        ExcludeFocus(
          excluding: _hidden,
          child: TickerMode(
            enabled: !_hidden,
            child: Offstage(offstage: _hidden, child: widget.dock),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: DSKTP_UI_LAYER_TOPBAR_HEIGHT,
          child: IgnorePointer(
            ignoring: !showBar,
            child: ExcludeFocus(
              excluding: !showBar,
              child: ExcludeSemantics(
                excluding: !showBar,
                child: DesktopPanelTransition(
                  visible: showBar,
                  hiddenOffset: const Offset(0, -1),
                  // Keep shortcuts registered and the transition ticking even
                  // when the contents of the bar are suspended.
                  child: TickerMode(enabled: showBar, child: widget.topBar),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shared motion for the top bar and dock, relative to each panel's own size.
class DesktopPanelTransition extends StatelessWidget {
  const DesktopPanelTransition({
    super.key,
    required this.visible,
    required this.hiddenOffset,
    required this.child,
  });

  final bool visible;
  final Offset hiddenOffset;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSlide(
    duration: kDefaultDuration,
    curve: Curves.easeOutCubic,
    offset: visible ? Offset.zero : hiddenOffset,
    child: AnimatedOpacity(
      duration: kDefaultDuration,
      opacity: visible ? 1 : 0,
      child: child,
    ),
  );
}
