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

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../provider/application_icon_service.dart';

/// Displays a cached icon request, including raster, SVG, and client pixels.
///
/// Keep [identity] stable across size/DPI or source revisions to retain the
/// previous icon while loading. Change it when the represented icon changes.
/// The caller obtains a fresh request when its inputs or theme change.
class IconRequestView extends StatefulWidget {
  final ApplicationIconRequest request;
  final Object identity;
  final double size;
  final Widget fallback;
  final Color? color;

  const IconRequestView({
    super.key,
    required this.request,
    required this.identity,
    required this.size,
    required this.fallback,
    this.color,
  });

  @override
  State<IconRequestView> createState() => _IconRequestViewState();
}

class _IconRequestViewState extends State<IconRequestView> {
  ApplicationIconRequest? _request;
  List<ApplicationIconSource>? _sources;
  Object? _identity;
  late GlobalKey _current;
  GlobalKey? _previous;

  void _replaceSources(List<ApplicationIconSource>? sources) {
    final old = _sources?.firstOrNull;
    final next = sources?.firstOrNull;
    if (widget.identity != _identity || next == null) {
      _previous = null;
      _current = GlobalKey();
    } else if (old != null &&
        (old.svg, old.pixels != null) != (next.svg, next.pixels != null)) {
      // Different renderers cannot reuse each other's decoded image. Move
      // the mounted icon into the placeholder until the first frame arrives.
      _previous = _current;
      _current = GlobalKey();
    }
    _sources = sources;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant IconRequestView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
  }

  void _load() {
    final request = widget.request;
    final identity = widget.identity;
    if (identical(request, _request) && identity == _identity) {
      return;
    }

    _replaceSources(request.value ?? (identity == _identity ? _sources : null));
    _identity = identity;
    _request = request;

    if (request.value != null) return;

    request.future.then((sources) {
      if (!mounted || !identical(request, _request)) return;
      setState(() => _replaceSources(sources));
    }, onError: (Object error, StackTrace stack) {
      if (!mounted || !identical(request, _request)) return;
      setState(() => _replaceSources(const []));
    });
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: _sources == null
        ? widget.fallback
        : KeyedSubtree(
            key: _current, child: _candidate(_sources!, 0, _previous)),
  );

  Widget _candidate(List<ApplicationIconSource> sources, int index,
      GlobalKey? previous) {
    if (index >= sources.length) {
      return widget.fallback;
    }

    final source = sources[index];

    Widget fallback() => _candidate(sources, index + 1, previous);
    Widget placeholder() => previous?.currentWidget ?? widget.fallback;

    if (source.pixels != null) {
      return _PixelIcon(
        source: source,
        errorBuilder: (_) => fallback(),
        placeholderBuilder: (_) => placeholder(),
        color: widget.color,
      );
    }

    if (source.svg) {
      return SvgPicture.memory(
        source.bytes!,
        fit: BoxFit.contain,
        colorFilter: widget.color != null
            ? ColorFilter.mode(widget.color!, BlendMode.srcIn)
            : null,
        errorBuilder: (_, __, ___) => fallback(),
        placeholderBuilder: (_) => placeholder(),
      );
    }

    return Image.memory(
      source.bytes!,
      fit: BoxFit.contain,
      color: widget.color,
      gaplessPlayback: true,
      frameBuilder: (_, child, frame, __) {
        if (frame != null) return child;
        // Gapless playback can still show the previous image during a refresh.
        final image = child is Semantics ? child.child : child;
        return image is RawImage && image.image != null ? child : placeholder();
      },
      errorBuilder: (_, __, ___) => fallback(),
    );
  }
}

class _PixelIcon extends StatefulWidget {
  final ApplicationIconSource source;
  final Widget Function(BuildContext) errorBuilder;
  final Widget Function(BuildContext) placeholderBuilder;
  final Color? color;

  const _PixelIcon({
    required this.source,
    required this.errorBuilder,
    required this.placeholderBuilder,
    this.color,
  });

  @override
  State<_PixelIcon> createState() => _PixelIconState();
}

class _PixelIconState extends State<_PixelIcon> {
  ui.Image? _image;
  // ignore: unused_field
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(covariant _PixelIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.source.pixels, widget.source.pixels)) {
      _failed = false;
      _decode();
    }
  }

  Future<void> _decode() async {
    final generation = ++_generation;
    final pixels = widget.source.pixels!;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;

    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(pixels.rgba);
      descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: pixels.width,
        height: pixels.height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      codec = await descriptor.instantiateCodec();

      final frame = await codec.getNextFrame();
      if (!mounted || generation != _generation) {
        frame.image.dispose();
        return;
      }

      final previous = _image;
      setState(() => _image = frame.image);
      previous?.dispose();
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _failed = true);
      }
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return widget.errorBuilder(context);
    }
    if (_image == null) {
      return widget.placeholderBuilder(context);
    }
    return RawImage(image: _image, fit: BoxFit.contain, color: widget.color);
  }
}
