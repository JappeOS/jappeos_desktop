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

import 'dart:io';
import 'dart:typed_data';

import 'package:freedesktop_desktop_entry/freedesktop_desktop_entry.dart';
import 'package:jdwm/jdwm.dart';

import '../constants.dart';
import 'application_resolver.dart';

class ApplicationIconSource {
  final Uint8List? bytes;
  final bool svg;
  final ClientIconImage? pixels;

  const ApplicationIconSource.encoded(this.bytes, {required this.svg})
      : pixels = null;
  const ApplicationIconSource.pixels(this.pixels)
      : bytes = null,
        svg = false;
}

typedef IconLookup = Future<File?> Function(IconQuery query);

/// A cached request whose completed value is available during the first build.
class ApplicationIconRequest {
  late final Future<List<ApplicationIconSource>> future;
  List<ApplicationIconSource>? _value;

  ApplicationIconRequest._(Future<List<ApplicationIconSource>> load) {
    future = load.then((value) {
      _value = value;
      return value;
    });
  }

  List<ApplicationIconSource>? get value => _value;
}

/// Service that manages application, themed, and local-file icon sources.
/// Caches source data, not widgets or GPU images. Theme policy is supplied by the DE.
class ApplicationIconService {
  final IconLookup lookup;
  final bool preferDesktopEntryIcons;
  final _cache = <Object, ApplicationIconRequest>{};
  final _viewKeys = <int, Set<Object>>{};
  final _viewRevisions = <int, int>{};
  final _applications = <Object, String>{};
  final _local = <Object>{};
  final _files = <String, ApplicationIconSource>{};
  final _pending = <String, Future<ApplicationIconSource?>>{};
  final _references = <ApplicationIconSource, int>{};
  final _paths = Expando<String>();
  int _bytes = 0;
  int _generation = 0;
  int get generation => _generation;

  ApplicationIconService(
    this.lookup, {
    this.preferDesktopEntryIcons = DSKTP_PREFER_DESKTOP_ENTRY_ICONS,
  });

  void invalidate() {
    _generation++;
    _cache.clear();
    _viewKeys.clear();
    _viewRevisions.clear();
    _applications.clear();
    _local.clear();
    _files.clear();
    _references.clear();
    _pending.clear();
    _bytes = 0;
  }

  void _remove(Object key) {
    final request = _cache.remove(key);
    _applications.remove(key);
    _local.remove(key);

    for (final source in request?.value ?? const <ApplicationIconSource>[]) {
      final count = _references[source];
      if (count == null) continue;
      if (count > 1) {
        _references[source] = count - 1;
      } else {
        _references.remove(source);
        _bytes -= _cost(source);
        final path = _paths[source];
        if (path != null && identical(_files[path], source)) {
          _files.remove(path);
        }
      }
    }

    for (final id in _viewKeys.keys.toList()) {
      final keys = _viewKeys[id]!;
      keys.remove(key);
      if (keys.isEmpty) {
        _viewKeys.remove(id);
        _viewRevisions.remove(id);
      }
    }
  }

  static int _cost(ApplicationIconSource source) =>
      source.bytes?.length ?? source.pixels?.rgba.length ?? 0;

  void invalidateApplications(Set<String> ids) {
    for (final key in _applications.keys.toList()) {
      if (ids.contains(_applications[key])) _remove(key);
    }
  }

  void invalidateTheme() {
    _generation++;
    for (final key in _cache.keys.toList()) {
      if (!_local.contains(key)) _remove(key);
    }
    _files.clear();
    _pending.clear();
  }

  void retainWindows(Set<int> ids) {
    for (final id in _viewKeys.keys.toList()) {
      if (!ids.contains(id)) {
        for (final key in _viewKeys[id]!.toList()) {
          _remove(key);
        }
      }
    }
  }

  static List<ClientIconImage> orderedImages(
    List<ClientIconImage> images,
    double logicalSize,
    double dpr,
  ) {
    final target = (logicalSize * dpr).ceil();
    final result = List<ClientIconImage>.of(images);

    int edge(ClientIconImage image) =>
        image.width < image.height ? image.width : image.height;

    result.sort((a, b) {
      final ae = edge(a), be = edge(b);

      if ((ae >= target) != (be >= target)) {
        return ae >= target ? -1 : 1;
      }

      final size = ae >= target ? ae.compareTo(be) : be.compareTo(ae);
      return size != 0
          ? size
          : (a.scale - dpr).abs().compareTo((b.scale - dpr).abs());
    });
    return result;
  }

  Future<List<ApplicationIconSource>> sources(
    ResolvedApplication app, {
    required double size,
    required double dpr,
  }) =>
      request(app, size: size, dpr: dpr).future;

  ApplicationIconRequest request(
    ResolvedApplication app, {
    required double size,
    required double dpr,
  }) {
    final metadata = app.window?.metadata;
    final key = (
      app.desktopId,
      app.entry?.entries[DesktopEntryKey.icon.string]?.value,
      app.window?.viewId,
      metadata?.revision,
      size,
      dpr,
      _generation,
    );

    return _requestCached(
      key,
      () => _load(app, size, dpr),
      desktopId: app.desktopId,
      viewId: app.window?.viewId,
      revision: metadata?.revision ?? 0,
    );
  }

  /// Loads a freedesktop theme name without requiring an application.
  /// File paths are not names; use [requestFile] for local files.
  ApplicationIconRequest requestNamed(
    String name, {
    required double size,
    required double dpr,
  }) =>
      _requestCached(
          (name: name, size: size, dpr: dpr, generation: _generation),
          () async {
        final source =
            await _named(name, size, dpr, _generation, nameOnly: true);
        return List.unmodifiable([if (source != null) source]);
      });

  /// Loads a local raster or SVG file using the same limits as theme icons.
  /// File contents are cached until eviction or [invalidate].
  ApplicationIconRequest requestFile(File file) => _requestCached(
        (path: file.absolute.path,),
        () async {
          final source = await _sharedFile(file, _generation);
          return List.unmodifiable([if (source != null) source]);
        },
        local: true,
      );

  ApplicationIconRequest _requestCached(
    Object key,
    Future<List<ApplicationIconSource>> Function() load, {
    String? desktopId,
    bool local = false,
    int? viewId,
    int revision = 0,
  }) {
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return cached;
    }

    if (viewId != null) {
      if (_viewRevisions[viewId] != revision) {
        for (final previousKey in _viewKeys[viewId]?.toList() ?? <Object>[]) {
          _remove(previousKey);
        }
      }
      _viewRevisions[viewId] = revision;
      _viewKeys.putIfAbsent(viewId, () => <Object>{}).add(key);
    }

    if (local) _local.add(key);
    if (desktopId != null) _applications[key] = desktopId;
    final generation = _generation;
    final request = ApplicationIconRequest._(load());
    _cache[key] = request;

    while (_cache.length > 128) {
      _remove(_cache.keys.first);
    }

    request.future.then((sources) {
      if (!identical(_cache[key], request)) return;

      for (final source in sources) {
        final path = _paths[source];
        if (generation == _generation && path != null) {
          _files[path] = source;
        }
        final count = _references[source] ?? 0;
        if (count == 0) _bytes += _cost(source);
        _references[source] = count + 1;
      }

      while (_bytes > 32 * 1024 * 1024 && _cache.isNotEmpty) {
        _remove(_cache.keys.first);
      }
    });

    return request;
  }

  // An entirely transparent client icon is not a usable application identity.
  // Inspect alpha only: opaque black and even faint pixels are valid icons.
  static bool _hasVisiblePixels(ClientIconImage image) {
    for (var offset = 3; offset < image.rgba.length; offset += 4) {
      if (image.rgba[offset] != 0) return true;
    }
    return false;
  }

  Future<ApplicationIconSource?> _readFile(File file) async {
    try {
      if (await file.length() > 8 * 1024 * 1024) return null;
      final bytes = await file.readAsBytes();
      if (bytes.length > 8 * 1024 * 1024) return null;
      return ApplicationIconSource.encoded(bytes,
          svg: file.path.toLowerCase().endsWith('.svg'));
    } on FileSystemException {
      // A removed or inaccessible file falls through to the next source.
      return null;
    }
  }

  // Share in-flight reads. Completed files live only as long as a cached
  // request retains them, so the byte budget covers both caches.
  Future<ApplicationIconSource?> _sharedFile(File file, int generation) {
    if (generation != _generation) return Future.value(null);

    final path = file.absolute.path;
    final cached = _files[path];
    if (cached != null) return Future.value(cached);

    return _pending.putIfAbsent(path, () {
      return _readFile(file).then((source) {
        if (source != null) _paths[source] = path;
        return source;
      }).whenComplete(() {
        if (generation == _generation) _pending.remove(path);
      });
    });
  }

  Future<ApplicationIconSource?> _named(
    String? name,
    double size,
    double dpr,
    int generation, {
    bool nameOnly = false
  }) async {
    if (name == null || name.isEmpty) return null;
    if (nameOnly &&
        (name.contains('/') ||
            name.contains(r'\') ||
            name == '.' ||
            name == '..')) {
      return null;
    }

    try {
      final file = File(name).isAbsolute
          ? File(name)
          : await lookup(IconQuery(
              name: name,
              size: size.ceil(),
              scale: dpr.ceil().clamp(1, 8),
              extensions: const ['png', 'svg'],
            ));
      if (file != null) return await _sharedFile(file, generation);
    } catch (_) {
      // Broken theme data must not prevent client or generic fallback.
    }

    return null;
  }

  Future<List<ApplicationIconSource>> _load(
    ResolvedApplication app,
    double size,
    double dpr,
  ) async {
    final metadata = app.window?.metadata;
    final client = metadata?.iconName;
    final desktop = app.entry?.entries[DesktopEntryKey.icon.string]?.value;
    final windowRequest =
        _named(client, size, dpr, _generation, nameOnly: true);
    final desktopRequest = desktop == client &&
            desktop != null &&
            !desktop.contains('/') &&
            !desktop.contains(r'\')
        ? windowRequest
        : _named(desktop, size, dpr, _generation);
    final images = orderedImages(metadata?.images ?? const [], size, dpr);
    final windowIcon = await windowRequest;
    final desktopIcon = await desktopRequest;

    // Both names can resolve to the same file. Try it only once in either mode.
    final distinctDesktop =
        identical(desktopIcon, windowIcon) ? null : desktopIcon;

    return List.unmodifiable([
      if (preferDesktopEntryIcons && distinctDesktop != null)
        distinctDesktop,
      if (windowIcon != null)
        windowIcon,
      for (final image in images)
        if (_hasVisiblePixels(image))
          ApplicationIconSource.pixels(image),
      if (!preferDesktopEntryIcons && distinctDesktop != null)
        distinctDesktop,
    ]);
  }
}
