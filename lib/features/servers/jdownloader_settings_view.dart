import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/number_stepper.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/servers/daemon_settings_view.dart';
import 'package:peercat/features/servers/server_settings_page.dart';
import 'package:peercat/features/servers/server_settings_provider.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// JDownloader's simultaneous downloads, speed limit, accounts, reconnection
/// and what happens to links in its link grabber.
class GeneralPart extends ConsumerWidget {
  /// Creates the part.
  ///
  /// [id] the server profile's id.
  /// [settings] JDownloader's settings.
  const new({required this.id, required this.settings, super.key});

  /// The server profile's id.
  final String id;

  /// JDownloader's settings.
  final JDownloaderSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final o = settings.options;
    void set(JDownloaderOptions options) =>
        applySettings(context, ref, id, SetJDownloaderOptions(options));
    final problems = settings.accounts
        .where((account) => account.problem != null)
        .length;
    final desktop = AppLayout.of(context).isDesktop;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        if (!desktop) ...[
          const SharedSettingsNote(),
          const SizedBox(height: Spacing.cardGap),
        ] else
          const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            StepperRow(
              icon: Symbols.download_rounded,
              title: strings.simultaneousDownloads,
              stepper: NumberStepper(
                value: o.simultaneousDownloads ?? 1,
                format: (value) => '$value',
                min: 1,
                max: 20,
                onChanged: (value) => set(
                  JDownloaderOptions(simultaneousDownloads: value.toInt()),
                ),
              ),
            ),
            StepperRow(
              icon: Symbols.dns_rounded,
              title: strings.perHostDownloads,
              stepper: NumberStepper(
                value: o.perHostDownloads ?? 0,
                format: (value) => value == 0 ? strings.noLimitValue : '$value',
                max: 20,
                onChanged: (value) =>
                    set(JDownloaderOptions(perHostDownloads: value.toInt())),
              ),
            ),
            SpeedLimitRow(
              icon: const Icon(Symbols.speed_rounded),
              title: strings.speedLimit,
              limited: o.speedLimited ?? false,
              limit: o.speedLimit ?? 0,
              onLimited: (value) =>
                  set(JDownloaderOptions(speedLimited: value)),
              onLimit: (value) => set(JDownloaderOptions(speedLimit: value)),
            ),
          ],
        ),
        if (!desktop) ...[
          Overline(strings.jdAccounts),
          GroupCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.verified_rounded),
                title: Text(strings.premiumAccounts),
                subtitle: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: strings.accountCount(settings.accounts.length),
                      ),
                      if (problems > 0) ...[
                        const TextSpan(text: ' · '),
                        TextSpan(
                          text: strings.accountProblems(problems),
                          style: TextStyle(
                            color: colors.badText,
                            fontWeight: .w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => context.go('/servers/$id/settings/accounts'),
              ),
            ],
          ),
        ],
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            ListTile(
              leading: const Icon(Symbols.router_rounded),
              title: Text(strings.reconnect),
              subtitle: Text(strings.reconnectHint),
              trailing: FilledButton.tonal(
                onPressed: () => unawaited(_reconnect(context, ref)),
                child: Text(strings.reconnectNow),
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.autorenew_rounded),
              title: Text(strings.autoReconnect),
              subtitle: Text(strings.autoReconnectHint),
              value: o.autoReconnect ?? false,
              onChanged: (value) =>
                  set(JDownloaderOptions(autoReconnect: value)),
            ),
          ],
        ),
        Overline(strings.linkListGroup),
        GroupCard(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.play_circle_rounded),
              title: Text(strings.startAfterMove),
              subtitle: Text(strings.startAfterMoveHint),
              value: o.startAfterMove ?? false,
              onChanged: (value) =>
                  set(JDownloaderOptions(startAfterMove: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.auto_mode_rounded),
              title: Text(strings.autoConfirm),
              subtitle: Text(
                strings.autoConfirmHint(settings.autoConfirmDelay.inSeconds),
              ),
              value: o.autoConfirm ?? false,
              onChanged: (value) => set(JDownloaderOptions(autoConfirm: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.content_paste_search_rounded),
              title: Text(strings.clipboardMonitoring),
              subtitle: Text(strings.clipboardMonitoringHint),
              value: o.clipboardMonitoring ?? false,
              onChanged: (value) =>
                  set(JDownloaderOptions(clipboardMonitoring: value)),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _reconnect(BuildContext context, WidgetRef ref) async {
    final strings = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.reconnectTitle),
        content: Text(strings.reconnectBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.reconnectNow),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await changeSettings(context, ref, id, const ReconnectNow());
  }
}

/// The premium accounts with their end, traffic and problems, and whether
/// JDownloader uses them.
class AccountsPart extends ConsumerWidget {
  /// Creates the part.
  ///
  /// [id] the server profile's id.
  /// [settings] JDownloader's settings.
  const new({required this.id, required this.settings, super.key});

  /// The server profile's id.
  final String id;

  /// JDownloader's settings.
  final JDownloaderSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.workspace_premium_rounded),
              title: Text(strings.useAccounts),
              subtitle: Text(strings.useAccountsHint),
              value: settings.options.useAccounts ?? false,
              onChanged: (value) => applySettings(
                context,
                ref,
                id,
                SetJDownloaderOptions(JDownloaderOptions(useAccounts: value)),
              ),
            ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            for (final account in settings.accounts)
              _AccountRow(id: id, account: account),
            ListTile(
              leading: const Icon(Symbols.add_rounded),
              title: Text(
                strings.addAccount,
                style: TextStyle(
                  color: PeercatColors.of(context).accentText,
                  fontWeight: .w700,
                ),
              ),
              onTap: () => unawaited(_addAccount(context, ref)),
            ),
          ],
        ),
        SettingsNote(strings.accountsNote),
      ],
    );
  }

  Future<void> _addAccount(BuildContext context, WidgetRef ref) async {
    final hosts = switch (ref
        .read(serverSettingsProvider(id).notifier)
        .client) {
      final AccountHostsSource source => await source.accountHosts().catchError(
        (Object _) => <String>[],
      ),
      _ => const <String>[],
    };
    if (!context.mounted) return;
    final login = await showDialog<_Login>(
      context: context,
      builder: (context) => _LoginDialog(hosts: hosts),
    );
    if (login == null || !context.mounted) return;
    await changeSettings(
      context,
      ref,
      id,
      AddPremiumAccount(
        host: login.host,
        username: login.username,
        password: login.password,
      ),
    );
  }
}

class _AccountRow extends ConsumerWidget {
  const new({required this.id, required this.account});

  final String id;
  final PremiumAccount account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final text = Theme.of(context).textTheme;
    final problem = account.problem;
    final left = account.trafficLeft;
    final most = account.trafficMax;
    final until = account.validUntil;
    void run(ClientCommand command) => applySettings(context, ref, id, command);
    final row = Row(
      crossAxisAlignment: .start,
      spacing: 12,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: problem == null ? colors.srvSlate : colors.muted,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Text(
            account.host.isEmpty ? '?' : account.host[0].toUpperCase(),
            style: text.labelLarge!.copyWith(
              color: colors.onServer,
              fontWeight: .w800,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 4,
            children: [
              Text(account.host, style: text.titleSmall),
              if (problem != null)
                Row(
                  spacing: 6,
                  children: [
                    Icon(
                      Symbols.error_rounded,
                      size: 16,
                      color: colors.badText,
                    ),
                    Flexible(
                      child: Text(
                        _problemText(strings, formats, problem, until),
                        style: text.bodySmall!.copyWith(
                          color: colors.badText,
                          fontWeight: .w700,
                        ),
                      ),
                    ),
                  ],
                )
              else
                Text(
                  [
                    account.username,
                    if (until != null)
                      strings.accountValidUntil(formats.dayDate(until))
                    else
                      strings.noEnd,
                    if (most == null) strings.noTrafficLimit,
                  ].join(' · '),
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              if (problem == null && left != null && most != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: TweenAnimationBuilder<double>(
                    duration: motion(context, Motion.progress),
                    tween: Tween(end: most == 0 ? 0 : left / most),
                    builder: (context, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 5,
                      color: colors.accent,
                      backgroundColor: colors.sunk,
                    ),
                  ),
                ),
                Text(
                  strings.trafficLeft(formats.bytes(left), formats.bytes(most)),
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              ],
            ],
          ),
        ),
        Switch(
          value: account.enabled,
          onChanged: (value) =>
              run(SetAccountsEnabled([account.id], enabled: value)),
        ),
        PopupMenuButton<VoidCallback>(
          tooltip: strings.more,
          icon: const Icon(Symbols.more_vert_rounded),
          onSelected: (action) => action(),
          itemBuilder: (context) => [
            PopupMenuItem(
              value: () => run(RefreshAccounts([account.id])),
              child: Text(strings.refreshAccount),
            ),
            PopupMenuItem(
              value: () => unawaited(_changeLogin(context, ref)),
              child: Text(strings.changeLogin),
            ),
            PopupMenuItem(
              value: () => unawaited(_remove(context, ref)),
              child: Text(strings.remove),
            ),
          ],
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          row,
          // The actions take the row's whole width under the account.
          if (problem != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 42, top: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => run(RefreshAccounts([account.id])),
                    icon: const Icon(Symbols.refresh_rounded),
                    label: Text(strings.refreshAccount),
                  ),
                  OutlinedButton(
                    onPressed: () => unawaited(_changeLogin(context, ref)),
                    child: Text(strings.changeLogin),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _changeLogin(BuildContext context, WidgetRef ref) async {
    final login = await showDialog<_Login>(
      context: context,
      builder: (context) => _LoginDialog(account: account),
    );
    if (login == null || !context.mounted) return;
    await changeSettings(
      context,
      ref,
      id,
      ChangeAccountLogin(
        account.id,
        username: login.username,
        password: login.password,
      ),
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.removeAccountTitle(account.host)),
        content: Text(strings.removeAccountBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.bad,
              foregroundColor: colors.onBad,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.remove),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await changeSettings(context, ref, id, RemoveAccounts([account.id]));
  }

  static String _problemText(
    AppLocalizations strings,
    Formats formats,
    AccountProblem problem,
    DateTime? until,
  ) => switch (problem) {
    .expired when until != null => strings.accountExpiredOn(
      formats.dayDate(until),
    ),
    .expired => strings.accountExpired,
    .invalid => strings.accountInvalid,
    .waiting => strings.accountWaiting,
    .failed => strings.accountFailed,
  };
}

typedef _Login = ({String host, String username, String password});

/// Asks for a file host, a login name and a password; for an account that
/// exists, only for the login, as its password never comes back.
class _LoginDialog extends StatefulWidget {
  const new({this.hosts = const [], this.account});

  final List<String> hosts;
  final PremiumAccount? account;

  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  late final _host = TextEditingController(text: widget.account?.host);
  late final _username = TextEditingController(text: widget.account?.username);
  final _password = TextEditingController();
  var _hidden = true;

  @override
  void dispose() {
    _host.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _complete =>
      _host.text.trim().isNotEmpty &&
      _username.text.trim().isNotEmpty &&
      _password.text.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final account = widget.account;
    return AlertDialog(
      title: Text(
        account == null ? strings.addAccount : strings.changeLoginTitle,
      ),
      content: SizedBox(
        width: 420,
        child: ListenableBuilder(
          listenable: Listenable.merge([_host, _username, _password]),
          builder: (context, _) => Column(
            mainAxisSize: .min,
            spacing: 12,
            children: [
              if (account == null)
                Autocomplete<String>(
                  optionsBuilder: (value) {
                    final typed = value.text.trim().toLowerCase();
                    return typed.isEmpty
                        ? const []
                        : widget.hosts
                              .where((host) => host.contains(typed))
                              .take(8);
                  },
                  onSelected: (host) => _host.text = host,
                  fieldViewBuilder: (context, controller, focus, submit) =>
                      TextField(
                        controller: controller,
                        focusNode: focus,
                        autofocus: true,
                        keyboardType: .url,
                        onChanged: (text) => _host.text = text,
                        decoration: InputDecoration(
                          labelText: strings.fileHost,
                          hintText: 'cloud.example.net',
                        ),
                      ),
                )
              else
                Text(
                  account.host,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              TextField(
                controller: _username,
                autofocus: account != null,
                autofillHints: const [AutofillHints.username],
                decoration: InputDecoration(labelText: strings.fieldUser),
              ),
              TextField(
                controller: _password,
                obscureText: _hidden,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(
                  labelText: strings.fieldPassword,
                  suffixIcon: IconButton(
                    tooltip: _hidden
                        ? strings.showPassword
                        : strings.hidePassword,
                    onPressed: () => setState(() => _hidden = !_hidden),
                    icon: Icon(
                      _hidden
                          ? Symbols.visibility_rounded
                          : Symbols.visibility_off_rounded,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        ListenableBuilder(
          listenable: Listenable.merge([_host, _username, _password]),
          builder: (context, _) => FilledButton(
            onPressed: _complete
                ? () => Navigator.pop<_Login>(context, (
                    host: _host.text.trim(),
                    username: _username.text.trim(),
                    password: _password.text,
                  ))
                : null,
            child: Text(account == null ? strings.add : strings.save),
          ),
        ),
      ],
    );
  }
}
