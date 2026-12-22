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

import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:jappeos_services/jappeos_services.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' hide ColorScheme;
import 'package:freedesktop_desktop_entry/freedesktop_desktop_entry.dart';
import 'package:path/path.dart' as p;

import '../components/global_cursor_gate.dart';
import '../lifecycle_handler.dart';
import 'gpu_info_provider.dart';
import 'application_resolver.dart';
import 'application_icon_service.dart';

class DesktopEntryProvider extends ChangeNotifier {
  final DesktopSettingsService _settingsService;
  ServiceStatus? _currentSettingsServiceStatus;
  String? _currentLightIconTheme;
  String? _currentDarkIconTheme;
  ColorScheme? _currentColorScheme;

  late Future<FreedesktopIconTheme> _themeLoadingFuture;
  bool _themeLoadScheduled = false;
  bool _themeLoading = false;
  late InstalledDesktopFilesWatcher _watcher;
  Map<String, DesktopEntry> _entries = {};

  Map<String, DesktopEntry> get entries => _entries;
  ApplicationResolver resolver = ApplicationResolver(const {});
  late final ApplicationIconService icons = ApplicationIconService(
      (query) async => (await _themeLoadingFuture).findIcon(query));

  bool _disposed = false;
  bool _ready = false;
  bool get ready => _ready;
  final _readyCompleter = Completer();
  StreamSubscription<int>? _themeChanges;

  DesktopEntryProvider(this._settingsService, {Iterable<String> priorityIds = const []}) {
    _settingsService.addListener(_onSettingsChanged);
    _onSettingsChanged();
    displayBusy(_readyCompleter.future.timeout(const Duration(seconds: 60)));
    _watcher = InstalledDesktopFilesWatcher(
      priorityIds: priorityIds,
      onPriority: (entries) {
        _entries = entries;
        resolver = ApplicationResolver(entries);
        notifyListeners();
      },
      onChanged: (entries) {
        final changed =
            _entries.keys.where((id) => entries[id] != _entries[id]).toSet();
        icons.invalidateApplications(changed);
        if (!_ready) _readyCompleter.complete();
        _ready = true;
        _entries = entries;
        resolver = ApplicationResolver(entries);
        notifyListeners();
      },
      onError: (error, stackTrace) {
        stderr.writeln('Error watching desktop files: $error\n$stackTrace');
      },
    )..start().onError((error, stackTrace) {
        stderr.writeln(
            'Error starting desktop files watcher: $error\n$stackTrace');
      });
  }

  @override
  void dispose() {
    _disposed = true;
    _settingsService.removeListener(_onSettingsChanged);
    unawaited(_themeChanges?.cancel());
    icons.invalidate();
    safeAsyncDispose(_watcher.stopListening);
    super.dispose();
  }

  Future<bool> launchDesktopEntry(
    DesktopEntry desktopEntry,
    GpuInfoProvider gpuInfoProvider, {
    String action = "",
    Map<String, String> environment = const {},
  }) async {
    final baseEntries = desktopEntry.entries;
    final actionEntries = desktopEntry.actions[action];

    String? exec;
    bool? terminal;

    if (action.isNotEmpty) {
      if (actionEntries == null) {
        return false;
      }

      final String? aexec = actionEntries[DesktopEntryKey.exec.string]?.value;
      if (aexec != null) {
        exec = aexec;
      }

      final bool? aterminal =
          actionEntries[DesktopEntryKey.terminal.string]?.value.getBoolean();
      if (aterminal != null) {
        terminal = aterminal;
      }
    }

    exec ??= baseEntries[DesktopEntryKey.exec.string]?.value;
    if (exec == null) {
      return false;
    }
    terminal ??=
        baseEntries[DesktopEntryKey.terminal.string]?.value.getBoolean() ??
            false;

    final launchFuture = _launchApplication(
      command: exec,
      terminal: terminal,
      environment: {
        ...environment,
        ...gpuInfoProvider.getGraphicsEnvironmentVariables(
          gpuInfoProvider.getUsesDiscreteGpu(desktopEntry),
        ),
      },
    );

    displayBusy(
      Future.wait([
        launchFuture,
        Future.delayed(const Duration(milliseconds: 250)),
      ], eagerError: true),
    );

    return launchFuture;
  }

  Future<bool> _launchApplication({
    required String command,
    bool terminal = false,
    Map<String, String> environment = const {},
  }) async {
    // FIXME
    command = command.replaceAll(RegExp(r'( %.?)'), '');
    debugPrint("Launching $command");

    try {
      if (terminal) {
        await Process.start(
          'kgx',
          ['-e', command],
          environment: environment,
        );
      } else {
        await Process.start(
          '/bin/sh',
          ['-c', command],
          environment: environment,
        );
      }
      return true;
    } on ProcessException catch (e) {
      stderr.writeln(e.toString());
      return false;
    }
  }

  Future<void> _loadThemes() async {
    if (_themeLoading) {
      _themeLoadScheduled = true;
      return;
    }

    _themeLoading = true;
    try {
      _themeLoadingFuture = _loadThemesImpl();
      displayBusy(_themeLoadingFuture);
      await _themeLoadingFuture;

      if (!_disposed && !_themeLoadScheduled) {
        icons.invalidateTheme();
        notifyListeners();
      }
    } finally {
      _themeLoading = false;
      if (_themeLoadScheduled && !_disposed) {
        _themeLoadScheduled = false;
        unawaited(_loadThemes());
      }
    }
  }

  Future<FreedesktopIconTheme> _loadThemesImpl() async {
    // TODO: Select preferred icon theme via settings in JappeOS
    // Prefer a general-purpose theme before hicolor, which may contain only
    // application icons. Filesystem discovery order is not a theme preference.
    final preferredTheme = _currentColorScheme == ColorScheme.dark
        ? _currentDarkIconTheme
        : _currentLightIconTheme;

    final preferredThemes = <String>[
      if (preferredTheme != null) preferredTheme,
      'Adwaita',
      'Yaru',
      'hicolor',
    ];

    final theme = await FreedesktopIconTheme.loadPreferredTheme(preferredThemes);
    if (!_disposed) await _themeChanges?.cancel();
    if (!_disposed) {
      _themeChanges = theme.changes.listen((_) {
        if (_disposed) return;
        icons.invalidateTheme();
        notifyListeners();
      }, onError: (Object error, StackTrace stack) {
        if (!_disposed) stderr.writeln('Icon theme watch failed: $error\n$stack');
      });
    }
    return theme;
  }

  void _onSettingsChanged() {
    bool needsReload = false;

    if (_currentSettingsServiceStatus != _settingsService.status) {
      _currentSettingsServiceStatus = _settingsService.status;
      if (_currentSettingsServiceStatus != ServiceStatus.loading) {
        needsReload = true;
      }
    }
    if (_currentLightIconTheme != _settingsService.appearanceLightIconTheme) {
      _currentLightIconTheme = _settingsService.appearanceLightIconTheme;
      needsReload = true;
    }
    if (_currentDarkIconTheme != _settingsService.appearanceDarkIconTheme) {
      _currentDarkIconTheme = _settingsService.appearanceDarkIconTheme;
      needsReload = true;
    }
    if (_currentColorScheme != _settingsService.appearanceColorScheme) {
      _currentColorScheme = _settingsService.appearanceColorScheme;
      needsReload = true;
    }

    if (needsReload) {
      unawaited(_loadThemes());
    }
  }
}

typedef DesktopEntriesChanged = void Function(
  Map<String, DesktopEntry> entries,
);

typedef DesktopFilesWatcherErrorCallback = void Function(
  Object error,
  StackTrace stackTrace,
);

/// Watches installed desktop entries, including application directories created
/// after startup. Paths and loading can be supplied for isolated filesystem tests.
class InstalledDesktopFilesWatcher {
  InstalledDesktopFilesWatcher({
    this.onChanged,
    this.onError,
    this.applicationDirectories,
    this.loadEntries,
    this.priorityIds = const [],
    this.onPriority,
    this.debounceDuration = const Duration(milliseconds: 100),
  });

  final DesktopEntriesChanged? onChanged;
  final DesktopFilesWatcherErrorCallback? onError;
  final Duration debounceDuration;
  final Iterable<String>? applicationDirectories;
  final Future<Map<String, DesktopEntry>> Function()? loadEntries;
  final Iterable<String> priorityIds;
  final DesktopEntriesChanged? onPriority;
  late final _catalog = DesktopEntryCatalog(
    applicationDirectories: _applicationPaths,
    onDiagnostic: stderr.writeln,
  );
  final _dirty = <String>{};
  bool _reconcile = true;
  bool _published = false;

  late final Set<String> _applicationPaths =
      (applicationDirectories ?? getApplicationDirectories())
          .map((path) => p.normalize(p.absolute(path)))
          .toSet();

  XdgDirectoryWatcher? _directories;

  Timer? _refreshTimer;

  Future<void>? _startFuture;
  Future<void>? _stopFuture;
  Future<void>? _refreshFuture;

  bool _stopRequested = false;
  bool _refreshRequested = false;

  Map<String, DesktopEntry> desktopEntries = {};

  // MARK: - Public lifecycle

  Future<void> start() {
    if (_stopRequested) {
      return Future<void>.error(
        StateError('Cannot start a watcher after stopping it.'),
      );
    }

    // Repeated start() calls share the same startup operation.
    return _startFuture ??= _startImpl();
  }

  Future<void> stopListening() {
    // Repeated stopListening() calls share the same shutdown operation.
    return _stopFuture ??= _stopImpl();
  }

  // MARK: - Startup

  Future<void> _startImpl() async {
    try {
      // Load initial state and notify listeners.
      await _refreshEntries();
    } catch (_) {
      // A failed startup must not leave subscriptions running.
      _stopRequested = true;

      _refreshTimer?.cancel();
      _refreshTimer = null;

      await _cancelSubscriptions();

      rethrow;
    }
  }

  // Ordinary file edits reuse the existing watches. Rebuild them only
  // when a directory is created, removed, moved or replaced.
  Future<void> _syncSubscriptions() async {
    if (_directories != null && !_reconcile) return;
    final previous = _directories;
    final next = XdgDirectoryWatcher(
      onChange: _handleFileSystemEvent,
      onError: _reportError,
    );
    _directories = next;
    await Future.wait(_applicationPaths.map(next.add));
    await previous?.close();
  }

  void _handleFileSystemEvent(String? file) {
    if (_stopRequested) return;
    if (file == null) {
      _reconcile = true;
    } else if (file.endsWith('.desktop')) {
      _dirty.add(file);
    } else {
      return;
    }
    _scheduleRefresh();
  }

  void _scheduleRefresh() {
    if (_stopRequested) return;

    _refreshTimer?.cancel();
    _refreshTimer = Timer(debounceDuration, () {
      _refreshTimer = null;
      if (!_stopRequested) {
        // The operation is not abandoned: _refreshEntries tracks it,
        // and stopListening() waits for it to finish.
        unawaited(_refreshEntries());
      }
    });
  }

  // MARK: - Refreshing

  Future<void> _refreshEntries() {
    if (_stopRequested) {
      return Future<void>.value();
    }

    _refreshRequested = true;

    final currentRefresh = _refreshFuture;

    if (currentRefresh != null) {
      // A refresh is already running. Request another pass after it
      // finishes instead of running overlapping parses.
      return currentRefresh;
    }

    final completer = Completer<void>();

    _refreshFuture = completer.future;
    displayBusy(_refreshFuture!);

    unawaited(_drainRefreshes(completer));

    return completer.future;
  }

  Future<void> _drainRefreshes(Completer<void> completer) async {
    try {
      while (_refreshRequested && !_stopRequested) {
        _refreshRequested = false;

        try {
          await _syncSubscriptions();
          if (_stopRequested) break;

          final paths = _reconcile ? null : _dirty.toList();
          _dirty.clear();
          _reconcile = false;
          final loader = loadEntries;
          final parsedEntries = loader != null
              ? await loader()
              : (await _catalog.refresh(
                  changedPaths: paths,
                  priorityIds: priorityIds,
                  onPriority: (snapshot) {
                    if (!_stopRequested && !_reconcile && _dirty.isEmpty) {
                      onPriority?.call(snapshot.entries);
                    }
                  },
                )).entries;

          // Parsing cannot necessarily be cancelled, but its result
          // must not be published after shutdown has begun.
          if (_stopRequested) break;

          if (_reconcile || _dirty.isNotEmpty) continue;
          if (_published &&
              const MapEquality<String, DesktopEntry>()
                  .equals(desktopEntries, parsedEntries)) {
            continue;
          }

          _published = true;
          desktopEntries = parsedEntries;

          onChanged?.call(
            Map<String, DesktopEntry>.unmodifiable(desktopEntries),
          );
        } catch (error, stackTrace) {
          _reconcile = true;
          if (!_stopRequested) {
            _reportError(error, stackTrace);
          }
        }
      }
    } finally {
      if (identical(_refreshFuture, completer.future)) {
        _refreshFuture = null;
      }

      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  // MARK: - Shutdown

  Future<void> _stopImpl() async {
    // From this point onward, event handlers and refreshes cannot initiate
    // further useful work.
    _stopRequested = true;

    _refreshTimer?.cancel();
    _refreshTimer = null;

    // Startup might still be awaiting the initial parse. Wait for it.
    final startFuture = _startFuture;
    if (startFuture != null) {
      try {
        await startFuture;
      } catch (_) {
        // Startup errors are reported by start() to its caller.
        // Shutdown must still complete its cleanup.
      }
    }

    await _cancelSubscriptions();

    // No new refresh can start after _stopRequested was set. Wait for
    // any refresh already running to finish.
    await _refreshFuture;
  }

  Future<void> _cancelSubscriptions() async {
    final directories = _directories;
    _directories = null;
    await directories?.close();
  }

  void _reportError(Object error, StackTrace stackTrace) {
    final handler = onError;

    if (handler == null) {
      Zone.current.handleUncaughtError(error, stackTrace);
      return;
    }

    try {
      handler(error, stackTrace);
    } catch (handlerError, handlerStackTrace) {
      Zone.current.handleUncaughtError(
        handlerError,
        handlerStackTrace,
      );
    }
  }
}
