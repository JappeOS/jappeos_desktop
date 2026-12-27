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

/// A base widget for a desktop dialog window.
class PortalDialogWindowBase extends StatefulWidget {
  /// Optional leading widget, typically an icon or graphic.
  ///
  /// Type: `Widget?`. Displayed at the start of the dialog header with
  /// automatic icon styling (XL size, muted foreground color).
  final Widget? leading;

  /// Optional trailing widget for additional dialog controls.
  ///
  /// Type: `Widget?`. Positioned at the end of the dialog header with
  /// similar styling to the leading widget.
  final Widget? trailing;

  /// Optional title widget for the dialog header.
  ///
  /// Type: `Widget?`. Displayed prominently with large, semi-bold text styling.
  /// Should contain the primary message or question for the user.
  final Widget? title;

  /// Optional content widget for detailed dialog information.
  ///
  /// Type: `Widget?`. Provides additional context or description with
  /// small, muted text styling. Positioned below the title.
  final Widget? content;

  /// Optional list of action buttons for user interaction.
  ///
  /// Type: `List<Widget>?`. Buttons are arranged horizontally at the bottom
  /// of the dialog with consistent spacing. Typically includes cancel and
  /// confirmation options.
  final List<Widget>? actions;

  /// Internal padding for the dialog content.
  ///
  /// Type: `EdgeInsetsGeometry?`. If null, uses responsive padding
  /// based on theme scaling (24 * scaling). Controls spacing around
  /// all dialog content.
  final EdgeInsetsGeometry? padding;

  /// Creates an [PortalDialogWindowBase].
  ///
  /// All parameters are optional, allowing for flexible dialog configurations
  /// from simple text alerts to complex confirmation interfaces.
  ///
  /// Parameters:
  /// - [leading] (Widget?, optional): Icon or graphic at dialog start
  /// - [title] (Widget?, optional): Primary dialog heading
  /// - [content] (Widget?, optional): Detailed description or message
  /// - [actions] (`List<Widget>?`, optional): Action buttons for user response
  /// - [trailing] (Widget?, optional): Additional controls at dialog end
  /// - [padding] (EdgeInsetsGeometry?, optional): Internal content padding
  ///
  /// Example:
  /// ```dart
  /// PortalDialogWindowBase(
  ///   title: Text('Confirm Action'),
  ///   content: Text('This action cannot be undone.'),
  ///   actions: [
  ///     TextButton(onPressed: () => Navigator.pop(context), child: Text('Cancel')),
  ///     ElevatedButton(onPressed: _confirm, child: Text('Confirm')),
  ///   ],
  /// );
  /// ```
  const PortalDialogWindowBase({
    super.key,
    this.leading,
    this.title,
    this.content,
    this.actions,
    this.trailing,
    this.padding,
  });

  @override
  State<PortalDialogWindowBase> createState() => _PortalDialogWindowBaseState();
}

class _PortalDialogWindowBaseState extends State<PortalDialogWindowBase> {
  @override
  Widget build(BuildContext context) {
    final themeData = Theme.of(context);
    final scaling = themeData.scaling;
    return WindowDragRegion(
      child: DecoratedBox(
        decoration: BoxDecoration(color: themeData.colorScheme.background
            .withAlpha(((themeData.surfaceOpacity ?? 1) * 255).toInt())),
        child: Padding(
          padding: widget.padding ?? EdgeInsets.all(24 * scaling),
          child: IntrinsicWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.leading != null)
                        widget.leading!.iconXLarge().iconMutedForeground(),
                      if (widget.title != null || widget.content != null)
                        Flexible(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (widget.title != null)
                                widget.title!.large().semiBold(),
                              if (widget.content != null)
                                widget.content!.small().muted(),
                            ],
                          ).gap(8 * scaling),
                        ),
                      if (widget.trailing != null)
                        widget.trailing!.iconXLarge().iconMutedForeground(),
                    ],
                  ).gap(16 * scaling),
                ),
                if (widget.actions != null && widget.actions!.isNotEmpty)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    // children: widget.actions!,
                    children: join(widget.actions!, SizedBox(width: 8 * scaling))
                        .toList(),
                  ),
              ],
            ).gap(16 * scaling),
          ),
        ),
      ),
    );
  }
}