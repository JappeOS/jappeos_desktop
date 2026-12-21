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

import 'package:shadcn_flutter/shadcn_flutter.dart';

final GlobalKey<_GlobalCursorGateState> _globalCursorGateKey = GlobalKey();
final Set<Future<void>> _busyTasks = {};
bool get _isBusy => _busyTasks.isNotEmpty;

void displayBusy(Future<void> task) {
  _busyTasks.add(task);
  update();

  task.then(
    (_) {
      _busyTasks.remove(task);
      update();
    },
    onError: (Object error, StackTrace stackTrace) {
      _busyTasks.remove(task);
      update();
    },
  );
}

void update() {
  if (_globalCursorGateKey.currentState != null) {
    _globalCursorGateKey.currentState!.update();
  }
}

class GlobalCursorGate extends StatefulWidget {
  final Widget child;

  GlobalCursorGate({required this.child}) : super(key: _globalCursorGateKey);

  @override
  State<GlobalCursorGate> createState() => _GlobalCursorGateState();
}

class _GlobalCursorGateState extends State<GlobalCursorGate> {
  void update() { if (mounted) setState(() {}); }

  @override
  Widget build(BuildContext context) {
    if (!_isBusy) return widget.child;
    return MouseRegion(
      opaque: false,
      cursor: SystemMouseCursors.progress,
      child: widget.child,
    );
  }
}