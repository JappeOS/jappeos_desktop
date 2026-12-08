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

import 'package:jappeos_services/jappeos_services.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';
import 'package:jappeos_greeter/jappeos_greeter.dart';

import '../util/environment_flag.dart';

class GreeterLockscreenProvider extends GreeterProvider {
  final SessionManagerService _sessionManagerService;
  final Map<String, String> _usersMap = {};
  @override Map<String, String> get usersList => Map.unmodifiable(_usersMap);
  String get _username => _usersMap.keys.first;
  String _sessionId = "";
  bool _isRefreshingUsersList = false;
  bool _isInitializing = false;
  bool _isInitialized = false;
  bool _isDisposed = false;
  final bool _disableLockScreen = environmentFlagEnabled(Platform.environment["JOSDE_DISABLE_LOCK_SCREEN"]);
  StreamSubscription<(String, int)>? _sessionLockedSubscription;
  StreamSubscription<String>? _sessionUnlockedSubscription;
  bool _isLocking = false;
  bool get isLoggingOut => _isLocking;
  bool _isUnlocking = false;
  @override bool get isLoggingIn => _isUnlocking;
  bool _isUnlocked = false;
  bool get isLoggedIn => _isUnlocked;

  GreeterLockscreenProvider(this._sessionManagerService);

  @override
  Future<void> initialize(AccountManagerService service) async {
    if (_isInitializing || _isInitialized) return;
    _isInitializing = true;
    if (_disableLockScreen) {
      _isUnlocked = true;
      _isInitialized = true;
      notifyListeners();
      debugPrint("Lockscreen disabled via environment variable.");
      return;
    }
    try {
      await _refreshUsersList(service);
      if (_isDisposed) return;

      _sessionLockedSubscription = _sessionManagerService.sessionLocked().listen((data) {
        final (session, request) = data;
        if (session != _sessionId || _isDisposed) return;

        _isUnlocked = false;
        notifyListeners();

        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (_isDisposed || _isUnlocked) return;
          try {
            await Future.delayed(Duration.zero);
            await _sessionManagerService.confirmSessionLocked(_sessionId, request);
          } catch (e) {
            debugPrint("Failed to confirm session lock: $e");
          }
        });
      });
      _sessionUnlockedSubscription = _sessionManagerService.sessionUnlocked().listen((session) {
        if (session != _sessionId || _isDisposed) return;
        _isUnlocked = true;
        notifyListeners();
      });
      _isUnlocked = !await _sessionManagerService.isSessionLocked(_sessionId);
      if (_isDisposed) return;
      notifyListeners();

      _isInitialized = true;
    } catch (e) {
      debugPrint("GreeterLockscreenProvider initialization failed");
    } finally {
      _isInitializing = false;
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _sessionLockedSubscription?.cancel();
    _sessionUnlockedSubscription?.cancel();
    super.dispose();
  }

  /// Locks the current session. Throws on failure.
  Future<void> lock() async {
    if (!_isInitialized || _isDisposed || _disableLockScreen) {
      throw StateError("GreeterProvider must be initialized before trying to lock session.");
    }

    if (_isUnlocking || _isLocking) {
      throw StateError("A lock or unlock attempt is already in progress.");
    }

    _isLocking = true;
    notifyListeners();

    try {
      await _sessionManagerService.lockSession(_sessionId);
    } catch (e) {
      debugPrint("Failed to lock session: $e");
      rethrow;
    } finally {
      _isLocking = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  /// Unlocks the current session. Throws on failure.
  Future<void> unlock(String password) => login(
    _sessionManagerService,
    _username,
    password,
  );

  /// Unlocks the current session. Same as [unlock]. Throws on failure.
  @override
  Future<void> login(
    SessionManagerService service,
    String username,
    String password,
  ) async {
    if (_sessionManagerService != service) {
      throw ArgumentError("Provided session manager instance is not the same as the one the provider was constructed with.");
    }

    if (!_isInitialized || _isDisposed || _disableLockScreen) {
      throw StateError("GreeterProvider must be initialized before trying to unlock session.");
    }

    if (_isUnlocking || _isLocking) {
      throw StateError("A lock or unlock attempt is already in progress.");
    }

    if (_username != username) {
      throw ArgumentError("User '$username' does not exist.");
    }

    _isUnlocking = true;
    notifyListeners();

    try {
      await service.unlockSession(_sessionId, password);
    } catch (e) {
      debugPrint("Failed to unlock session: $e");
      rethrow;
    } finally {
      _isUnlocking = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  Future<void> _refreshUsersList(AccountManagerService service) async {
    if (_isRefreshingUsersList || _disableLockScreen) return;
    _isRefreshingUsersList = true;
    try {
      _usersMap.clear();

      String username;
      try {
        _sessionId = await _sessionManagerService.getSessionId();
        username = (await _sessionManagerService.listSessions())
            .firstWhere((s) => s.sessionId == _sessionId)
            .username;
      } catch (e) {
        debugPrint("Failed to find username of current session: $e");
        return;
      }

      List<String> users;
      try {
        users = await service.listUsers();
      } catch (e) {
        debugPrint("Failed to list users: $e");
        return;
      }

      for (final user in users) {
        try {
          final name = await service.getUserProperty(user, "UserName");     // actual username
          if (name.asString() != username) continue;

          final realname = await service.getUserProperty(user, "RealName"); // display name
          _usersMap[name.asString()] = realname.asString();
          break;
        } catch (e) {
          debugPrint("Failed to get names of user `$user`: $e");
        }
      }

      if (_usersMap.isEmpty) {
        debugPrint("Failed to find user of current session.");
      }

    } finally {
      _isRefreshingUsersList = false;
    }
  }
}