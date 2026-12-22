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

final _busyTasks = <Future<void>>{};
final _busy = ValueNotifier(false);

/// Tasks can start before the shell mounts and finish in any order.
void displayBusy(Future<void> task) {
  if (!_busyTasks.add(task)) return;
  _busy.value = true;

  void finish() {
    _busyTasks.remove(task);
    _busy.value = _busyTasks.isNotEmpty;
  }

  task.then<void>((_) => finish(), onError: (Object error) => finish());
}

class GlobalCursorGate extends StatelessWidget {
  final Widget child;

  const GlobalCursorGate({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    // Keep the entire shell mounted when only the cursor changes.
    return ValueListenableBuilder<bool>(
      valueListenable: _busy,
      child: child,
      builder: (_, busy, shell) => MouseRegion(
        opaque: false,
        cursor: busy ? SystemMouseCursors.progress : MouseCursor.defer,
        child: shell,
      ),
    );
  }
}
