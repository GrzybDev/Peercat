import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/dialog_controllers.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/password_field.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The part of a server's card that says the password is typed at each
/// connection, with the buttons to type it and to edit the server.
class PasswordPrompt extends StatelessWidget {
  /// Creates the part.
  ///
  /// [profile] the server.
  const new(this.profile, {super.key});

  /// The server.
  final ServerProfile profile;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: colors.attnSoft,
            borderRadius: BorderRadius.circular(Radii.tile),
          ),
          child: Row(
            spacing: 10,
            children: [
              Icon(Symbols.key_rounded, size: 20, color: colors.attnText),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  spacing: 1,
                  children: [
                    Text(
                      strings.passwordEachConnection,
                      style: text.titleSmall!.copyWith(color: colors.attnText),
                    ),
                    Text(
                      strings.passwordNotKept,
                      style: text.bodySmall!.copyWith(color: colors.attnText),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => unawaited(askPassword(context, profile)),
                icon: const Icon(Symbols.key_rounded),
                label: Text(
                  strings.enterPassword,
                  maxLines: 1,
                  overflow: .ellipsis,
                ),
              ),
            ),
            OutlinedButton(
              onPressed: () => context.go('/servers/${profile.id}/edit'),
              child: Text(strings.serverEdit),
            ),
          ],
        ),
      ],
    );
  }
}

/// The address a server is reached at first, as its host and port, for
/// connections that have addresses.
///
/// [connection] how the server is reached.
String? connectionAddress(ServerConnection connection) => switch (connection) {
  TransmissionConnection(:final addresses) => switch (addresses.firstOrNull) {
    final address? => '${address.host}:${address.port}',
    null => null,
  },
  JDownloaderLocalConnection(:final address) =>
    '${address.host}:${address.port}',
  MyJDownloaderConnection() || DemoConnection() => null,
};

/// Asks for the password of a server that asks for it at each connection
/// and connects with it, keeping it in memory only; the dialog stays open
/// until the server takes the password or the user cancels.
///
/// [context] a context under the app's navigator.
/// [profile] the server.
Future<void> askPassword(BuildContext context, ServerProfile profile) {
  final controller = TextEditingController();
  return showDialog<void>(
    context: context,
    builder: (context) => DialogControllers(
      controllers: [controller],
      child: _PasswordDialog(profile: profile, controller: controller),
    ),
  );
}

class _PasswordDialog extends ConsumerStatefulWidget {
  const new({required this.profile, required this.controller});

  final ServerProfile profile;
  final TextEditingController controller;

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final _focus = FocusNode();
  bool _connecting = false;
  bool _closed = false;
  ClientFailure? _failure;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _connect() {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _failure = null;
    });
    ref
        .read(sessionProvider(widget.profile.id).notifier)
        .connectWith(widget.controller.text);
  }

  // A session that tries again by itself after a failure may connect with
  // the password while the dialog still shows that failure; it closes then
  // too, once, as the session keeps changing while the dialog fades out.
  void _settle(SessionState session) {
    if (_closed) return;
    if (session.isConnected) {
      _closed = true;
      Navigator.pop(context);
    } else if (session.failure case final ClientFailure failure
        when _connecting) {
      setState(() {
        _connecting = false;
        _failure = failure;
      });
      // A refused password is retyped rather than corrected.
      _focus.requestFocus();
      widget.controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.controller.text.length,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    ref.listen(
      sessionProvider(widget.profile.id),
      (_, session) => _settle(session),
    );
    final connection = widget.profile.connection;
    final detail = [
      ?switch (connection) {
        TransmissionConnection(:final username) ||
        JDownloaderLocalConnection(:final username) => username,
        MyJDownloaderConnection() || DemoConnection() => null,
      },
      ?connectionAddress(connection),
    ].join(' · ');
    final duration = motion(context, Motion.toggle);
    return AlertDialog(
      title: Column(
        crossAxisAlignment: .start,
        spacing: 4,
        children: [
          Text(strings.passwordFor(widget.profile.name)),
          if (detail.isNotEmpty)
            Text(
              detail,
              style: text.bodyMedium!.copyWith(
                fontSize: 13.5,
                color: colors.muted,
              ),
            ),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .start,
          children: [
            Text(
              strings.fieldPassword,
              style: text.bodySmall!.copyWith(
                color: colors.muted,
                fontWeight: const FontWeight(650),
              ),
            ),
            const SizedBox(height: 6),
            PasswordField(
              controller: widget.controller,
              focusNode: _focus,
              autofocus: true,
              onSubmitted: (_) => _connect(),
            ),
            MotionSize(
              duration: duration,
              alignment: Alignment.topCenter,
              child: switch (_failure) {
                final failure? => Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    spacing: 6,
                    children: [
                      Icon(
                        Symbols.error_rounded,
                        size: 16,
                        color: colors.badText,
                      ),
                      Expanded(
                        child: Text(
                          failureText(strings, failure),
                          style: text.bodySmall!.copyWith(
                            color: colors.badText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                null => const SizedBox(width: double.infinity),
              },
            ),
          ],
        ),
      ),
      actions: [
        ElevatedButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: _connect,
          // The label keeps its place under the progress, so the button
          // does not change its width.
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedOpacity(
                duration: duration,
                opacity: _connecting ? 0 : 1,
                child: Text(strings.connect),
              ),
              if (_connecting)
                SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: colors.onAccent,
                    semanticsLabel: strings.statusConnecting,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
