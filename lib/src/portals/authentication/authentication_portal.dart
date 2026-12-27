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

import 'package:collection/collection.dart';
import 'package:jappeos_services/jappeos_services.dart';
import 'package:jdwm/jdwm.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

import '../portal_dialog_window_base.dart';
import '../portal_entry.dart';

class AuthenticationPortal extends PortalEntry {
  AuthenticationAgentService? _auth;
  WindowEntry? _entry;

  @override
  void attach() {
    _auth = context!.read<AuthenticationAgentService>();
    _auth!.addListener(_onUpdate);
    _onUpdate();
  }

  @override
  void detach() {
    _auth!.removeListener(_onUpdate);
  }

  void _onUpdate() {
    if (_auth!.sessions.isNotEmpty && _entry == null) {
      _entry = WindowEntry(
        icon: AssetImage(
          "resources/images/null.png",
        ),
        title: "Authentication Required",
        sizeToContent: true,
        usesToolbar: false,
        allowMinimize: false,
        allowMaximize: false,
        onCloseRequested: () {
          if (_auth!.sessions.isNotEmpty) return false;
          _entry = null;
          return true;
        },
        content: const _AuthenticationSessionWindow(),
      );
      showWindow(_entry!);
    } else if (_auth!.sessions.isEmpty && _entry != null) {
      requestWindowClose(_entry!);
    }
  }
}

class _AuthenticationSessionWindow extends StatefulWidget {
  const _AuthenticationSessionWindow();

  @override
  State<_AuthenticationSessionWindow> createState() => _AuthenticationSessionWindowState();
}

class _AuthenticationSessionWindowState extends State<_AuthenticationSessionWindow> {
  AuthenticationSession? _current;
  var _pageKey = GlobalKey<_AuthenticationSessionPageState>();

  bool _showSession(AuthenticationSession s) =>
      s.state == AuthenticationState.waitingForResponse ||
      s.state == AuthenticationState.authenticating ||
      s.state == AuthenticationState.selectingIdentity ||
      s.state == AuthenticationState.failed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final auth = context.watch<AuthenticationAgentService>();
    final visible = auth.sessions.where(_showSession).toList();

    // Stick with the current session while it's alive, else take the next one.
    // If there's none, keep the last snapshot until the window closes.
    final next = visible.where((s) => s.path == _current?.path).firstOrNull ??
        visible.firstOrNull;
    if (next != null) {
      if (next.path != _current?.path) _pageKey = GlobalKey();
      _current = next;
    }

    final session = _current;
    if (session == null) return const SizedBox.shrink();
    final live = visible.any((s) => s.path == session.path);

    return SizedBox(
      width: theme.scaling * 420,
      child: PortalDialogWindowBase(
        title: const Text("Authentication Required"),
        leading: const Icon(Icons.lock),
        content: ClipRect(
          child: AnimatedSize(
            duration: kDefaultDuration,
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: kDefaultDuration,
              switchInCurve: Curves.easeInOutCubic,
              switchOutCurve: Curves.easeInOutCubic,
              // Size to the incoming page only.
              layoutBuilder: (current, previous) => Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final child in previous)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: ExcludeFocus(child: IgnorePointer(child: child)),
                    ),
                  if (current != null) current,
                ],
              ),
              transitionBuilder: (child, animation) => SlideTransition(
                position: Tween(
                  begin: Offset(child.key == ValueKey(_pageKey) ? 1 : -1, 0),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
              child: Padding(
                key: ValueKey(_pageKey),
                padding: EdgeInsets.all(4 * theme.scaling),
                child: _AuthenticationSessionPage(key: _pageKey, session: session),
              ),
            ),
          ),
        ),
        actions: [
          if (visible.length > 1)
            Text("${visible.length - 1} more waiting").small().muted(),
          const Spacer(),
          SecondaryButton(
            onPressed: live ? () async {
              try {
                await auth.cancel(session);
              } catch (e) {
                debugPrint("Failed to cancel authentication for session `${session.path}`: $e");
              }
            } : null,
            child: const Text("Cancel"),
          ),
          PrimaryButton(
            onPressed: live && session.state == AuthenticationState.waitingForResponse
                ? () => _pageKey.currentState?.submit()
                : null,
            leading: !live || session.state != AuthenticationState.waitingForResponse
                ? const CircularProgressIndicator()
                : null,
            child: const Text("Authenticate"),
          ),
        ],
      ),
    );
  }
}

class _AuthenticationSessionPage extends StatefulWidget {
  final AuthenticationSession session;

  const _AuthenticationSessionPage({super.key, required this.session});

  @override
  State<_AuthenticationSessionPage> createState() => _AuthenticationSessionPageState();
}

class _AuthenticationSessionPageState extends State<_AuthenticationSessionPage> {
  final _password = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusField();
  }

  @override
  void didUpdateWidget(_AuthenticationSessionPage old) {
    super.didUpdateWidget(old);
    if (old.session.promptId != widget.session.promptId) _password.clear();
    if (old.session.promptId != widget.session.promptId ||
        old.session.state != widget.session.state) {
      _focusField();
    }
  }

  // autofocus won't steal focus from the outgoing page, so ask explicitly.
  void _focusField() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _focus.requestFocus();
  });

  @override
  void dispose() {
    _password.dispose();
    _focus.dispose();
    super.dispose();
  }

  void submit() {
    if (widget.session.state != AuthenticationState.waitingForResponse) return;
    () async {
      try {
        await context.read<AuthenticationAgentService>().respond(
          widget.session,
          _password.text,
        );
      } catch (e) {
        debugPrint("Failed to submit authentication session `${widget.session.path}`: $e");
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 8 * theme.scaling,
      children: [
        Text(session.message),
        if (session.identities.length > 1)
          Select<String>(
            value: session.selectedIdentity.isEmpty ? null : session.selectedIdentity,
            placeholder: const Text("Select a user"),
            itemBuilder: (context, id) => Text(
              session.identities
                      .where((i) => i.identity == id)
                      .firstOrNull
                      ?.displayName ??
                  id,
            ),
            onChanged: (id) async {
              if (id != null) {
                try {
                  await context.read<AuthenticationAgentService>().selectIdentity(
                    session,
                    id,
                  );
                } catch (e) {
                  debugPrint("Failed select identity for authentication session `${session.path}`: $e");
                }
              }
            },
            popup: SelectPopup(
              items: SelectItemList(
                children: [
                  for (final i in session.identities)
                    SelectItemButton(value: i.identity, child: Text(i.displayName)),
                ],
              ),
            ).call,
          ),
        TextField(
          controller: _password,
          focusNode: _focus,
          enabled: session.state == AuthenticationState.waitingForResponse,
          placeholder: Text(session.prompt),
          obscureText: !session.echoOn,
          onSubmitted: (_) => submit(),
          features: [
            const InputFeature.passwordToggle(
              mode: PasswordPeekMode.hold,
            ),
          ],
        ),
        if (session.infoMessage.isNotEmpty)
          Text(session.infoMessage).small().muted(),
        if (session.errorMessage.isNotEmpty)
          Text(
            session.errorMessage,
            style: theme.typography.small.copyWith(color: Colors.orange),
          ),
        Accordion(
          items: [
            AccordionItem(
              trigger: AccordionTrigger(child: Text('Details')),
              content: Table(
                rows: [
                  for (final detail in {"Action": session.actionId, ...session.details}.entries)
                    TableRow(
                      cells: [
                        TableCell(child: Text(detail.key)),
                        TableCell(child: Text(detail.value)),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}