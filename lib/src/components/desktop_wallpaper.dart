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

import 'package:flutter/widgets.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' show kDefaultDuration;

/// Fades each decoded wallpaper over the last one shown on this monitor.
class DesktopWallpaper extends StatefulWidget {
  const DesktopWallpaper({super.key, required this.image});

  final ImageProvider image;

  @override
  State<DesktopWallpaper> createState() => _DesktopWallpaperState();
}

class _DesktopWallpaperState extends State<DesktopWallpaper> {
  ImageProvider? _displayed;
  ImageProvider? _fading;

  @override
  Widget build(BuildContext context) {
    // Replace pending loads immediately, but finish a visible transition
    // before fading to the latest selection. Keep at most two images mounted.
    final target = _fading ?? widget.image;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_displayed != null && _displayed != target) _layer(_displayed!),
        _layer(target),
      ],
    );
  }

  Widget _layer(ImageProvider image) => Image(
    key: ValueKey(image),
    image: image,
    fit: BoxFit.cover,
    excludeFromSemantics: true,
    frameBuilder: (context, child, frame, _) {
      if (frame == null) return const SizedBox.shrink();
      // A cached image can supply its first frame synchronously.
      if (image != _displayed) _fading = image;
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: kDefaultDuration,
        onEnd: () {
          setState(() {
            _displayed = image;
            _fading = null;
          });
        },
        builder: (_, opacity, child) =>
            Opacity(opacity: opacity, child: child),
        child: child,
      );
    },
  );
}
