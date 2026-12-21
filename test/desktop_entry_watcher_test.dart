import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:freedesktop_desktop_entry/freedesktop_desktop_entry.dart';
import 'package:jappeos_desktop/src/provider/desktop_entry_provider.dart';

void main() {
  test('unrelated events do not trigger catalog reloads', () async {
    final root = await Directory.systemTemp.createTemp('desktop-noise-');
    final apps = Directory('${root.path}/applications')..createSync();
    var loads = 0;
    final watcher = InstalledDesktopFilesWatcher(
      applicationDirectories: [apps.path],
      debounceDuration: const Duration(milliseconds: 10),
      loadEntries: () async {
        loads++;
        return {};
      },
    );
    addTearDown(() async {
      await watcher.stopListening();
      await root.delete(recursive: true);
    });
    await watcher.start();
    await File('${apps.path}/mimeinfo.cache').writeAsString('changed');
    await File('${root.path}/unrelated.desktop').writeAsString('changed');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(loads, 1);
  });

  test('stopping during a pending load suppresses publication', () async {
    final started = Completer<void>();
    final loading = Completer<Map<String, DesktopEntry>>();
    final watcher = InstalledDesktopFilesWatcher(
      applicationDirectories: const [],
      loadEntries: () {
        started.complete();
        return loading.future;
      },
      onChanged: (_) => fail('published after stop'),
    );
    final startup = watcher.start();
    await started.future;
    final stop = watcher.stopListening();
    loading.complete({});
    await Future.wait([startup, stop]);
    await watcher.stopListening();
  });

  test('default catalog publishes pins first and reconciles removals',
      () async {
    final root = await Directory.systemTemp.createTemp('desktop-priority-');
    final app = File('${root.path}/app.desktop')
      ..writeAsStringSync('[Desktop Entry]\nName=App');
    File('${root.path}/other.desktop')
        .writeAsStringSync('[Desktop Entry]\nName=Other');
    final snapshots = <Set<String>>[];
    final watcher = InstalledDesktopFilesWatcher(
      applicationDirectories: [root.path],
      priorityIds: ['app'],
      debounceDuration: const Duration(milliseconds: 10),
      onPriority: (entries) => snapshots.add(entries.keys.toSet()),
      onChanged: (entries) => snapshots.add(entries.keys.toSet()),
    );
    addTearDown(() async {
      await watcher.stopListening();
      await root.delete(recursive: true);
    });
    await watcher.start();
    expect(snapshots, [
      {'app'},
      {'app', 'other'}
    ]);
    await app.delete();
    for (var i = 0; i < 100 && snapshots.length == 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(snapshots.last, {'other'});
  });

  test('watches new directories, file changes, and directory replacement',
      () async {
    final root = await Directory.systemTemp.createTemp('desktop-watcher-');
    final applications = Directory('${root.path}/local/share/applications');
    Map<String, DesktopEntry> entries = {};
    final errors = <Object>[];
    var notifications = 0;
    final watcher = InstalledDesktopFilesWatcher(
      applicationDirectories: [applications.path],
      debounceDuration: const Duration(milliseconds: 10),
      loadEntries: () async {
        final result = <String, DesktopEntry>{};
        if (await applications.exists()) {
          await for (final file in applications.list()) {
            if (file is File && file.path.endsWith('.desktop')) {
              result[file.uri.pathSegments.last] =
                  DesktopEntry.parse(await file.readAsString());
            }
          }
        }
        return result;
      },
      onChanged: (value) {
        entries = value;
        notifications++;
      },
      onError: (error, _) => errors.add(error),
    );
    addTearDown(() async {
      await watcher.stopListening();
      await root.delete(recursive: true);
    });
    Future<void> waitFor(bool Function() condition) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!condition()) {
        if (DateTime.now().isAfter(deadline)) {
          fail(
              'Watcher did not update; entries: ${entries.keys}, errors: $errors');
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    await watcher.start();
    expect(entries, isEmpty);
    await applications.create(recursive: true);
    final app = File('${applications.path}/app.desktop');
    await app.writeAsString(
        '[Desktop Entry]\nType=Application\nName=First\nExec=true\n');
    await waitFor(() => entries.containsKey('app.desktop'));

    await app.writeAsString(
        '[Desktop Entry]\nType=Application\nName=Updated\nExec=true\n');
    await waitFor(
        () => entries['app.desktop']?.entries['Name']?.value == 'Updated');

    final temporary = File('${applications.path}/install.tmp');
    await temporary.writeAsString('[Desktop Entry]\nName=Second\nExec=true\n');
    await temporary.rename('${applications.path}/second.desktop');
    await waitFor(() => entries.length == 2);

    await app.delete();
    await waitFor(() => !entries.containsKey('app.desktop'));
    await applications.delete(recursive: true);
    await waitFor(() => entries.isEmpty);
    await applications.create();
    await app.writeAsString('[Desktop Entry]\nName=Reinstalled\nExec=true\n');
    await waitFor(() => entries.containsKey('app.desktop'));

    await watcher.stopListening();
    final countAtStop = notifications;
    await app.delete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(notifications, countAtStop);
    expect(errors, isEmpty);
  });
}
