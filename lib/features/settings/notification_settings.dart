import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Which events each server tells about, the quiet hours, the summary after
/// a return and grouped series.
class NotificationSettings extends ConsumerStatefulWidget {
  /// Creates the part.
  const new({super.key});

  @override
  ConsumerState<NotificationSettings> createState() =>
      _NotificationSettingsState();
}

class _NotificationSettingsState extends ConsumerState<NotificationSettings>
    with WidgetsBindingObserver {
  bool _permitted = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_checkPermission());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // The user may allow notifications in the system settings meanwhile.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == .resumed) unawaited(_checkPermission());
  }

  Future<void> _checkPermission() async {
    final permitted = await ref.read(notificationServiceProvider).isPermitted();
    if (mounted) setState(() => _permitted = permitted);
  }

  Future<void> _allow() async {
    final permitted = await ref
        .read(notificationServiceProvider)
        .requestPermission();
    if (mounted) setState(() => _permitted = permitted);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final servers = ref.watch(profilesProvider);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 12),
        MotionSize(
          duration: const Duration(milliseconds: 200),
          child: _permitted
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.cardGap),
                  child: _Blocked(onAllow: () => unawaited(_allow())),
                ),
        ),
        if (servers.isEmpty)
          GroupCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.dns_rounded),
                title: Text(strings.noServersYet),
              ),
            ],
          )
        else
          _Grid(servers: servers, settings: settings),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.bedtime_rounded),
              title: Text(strings.quietHours),
              subtitle: Text(
                strings.quietHoursHint(
                  _time(context, settings.quietFrom),
                  _time(context, settings.quietTo),
                ),
              ),
              value: settings.quietHours,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(quietHours: value)),
            ),
            MotionSize(
              duration: const Duration(milliseconds: 200),
              alignment: Alignment.topCenter,
              child: settings.quietHours
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(72, 0, 16, 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (label, minute, from) in [
                            (strings.quietFrom, settings.quietFrom, true),
                            (strings.quietTo, settings.quietTo, false),
                          ])
                            ActionChip(
                              avatar: const Icon(Symbols.schedule_rounded),
                              label: Text('$label ${_time(context, minute)}'),
                              onPressed: () =>
                                  unawaited(_pickTime(minute, from: from)),
                            ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.history_rounded),
              title: Text(strings.summaryAfterReturn),
              subtitle: Text(strings.summaryAfterReturnHint),
              value: settings.summaryAfterReturn,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(summaryAfterReturn: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.stacks_rounded),
              title: Text(strings.groupSeries),
              subtitle: Text(strings.groupSeriesHint),
              value: settings.groupSeries,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(groupSeries: value)),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _pickTime(int minute, {required bool from}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    );
    if (picked == null) return;
    final chosen = picked.hour * 60 + picked.minute;
    ref
        .read(settingsProvider.notifier)
        .update(
          (s) => from
              ? s.copyWith(quietFrom: chosen)
              : s.copyWith(quietTo: chosen),
        );
  }

  static String _time(BuildContext context, int minute) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );
}

class _Blocked extends StatelessWidget {
  const new({required this.onAllow});

  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.attnSoft,
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          spacing: 10,
          children: [
            Icon(Symbols.notifications_off_rounded, color: colors.attnText),
            Expanded(
              child: Text(
                strings.notificationsBlocked,
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: colors.attnText),
              ),
            ),
            FilledButton(
              onPressed: onAllow,
              child: Text(strings.notificationsAllow),
            ),
          ],
        ),
      ),
    );
  }
}

/// The grid of events and servers; a dash marks an event a server's program
/// never reports.
class _Grid extends ConsumerWidget {
  const new({required this.servers, required this.settings});

  final List<ServerProfile> servers;
  final AppSettings settings;

  static const _cell = 44.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    Widget row(Widget label, List<Widget> cells, {bool header = false}) =>
        Padding(
          padding: EdgeInsets.fromLTRB(14, header ? 8 : 10, 8, header ? 8 : 10),
          child: Row(
            children: [
              Expanded(child: label),
              for (final cell in cells)
                SizedBox(
                  width: _cell,
                  child: Center(child: cell),
                ),
            ],
          ),
        );
    return GroupCard(
      children: [
        ColoredBox(
          color: colors.sunk,
          child: row(
            Text(
              strings.noticeEvent,
              style: text.labelMedium!.copyWith(color: colors.ink2),
            ),
            [
              for (final server in servers)
                Tooltip(
                  message: server.name,
                  child: Monogram(server, size: 22),
                ),
            ],
            header: true,
          ),
        ),
        for (final kind in NoticeKind.values)
          row(
            Column(
              crossAxisAlignment: .start,
              children: [
                Text(_title(strings, kind), style: text.titleSmall),
                Text(
                  _hint(strings, kind),
                  style: text.bodySmall!.copyWith(color: colors.ink2),
                ),
              ],
            ),
            [
              for (final server in servers)
                if (_reports(server.connection.kind, kind))
                  Checkbox(
                    semanticLabel: strings.noticeCell(
                      _title(strings, kind),
                      server.name,
                    ),
                    value: settings.noticesOf(server.id).contains(kind),
                    onChanged: (on) => ref
                        .read(settingsProvider.notifier)
                        .update(
                          (s) => s.copyWith(
                            notices: {
                              ...s.notices,
                              server.id: on ?? false
                                  ? {...s.noticesOf(server.id), kind}
                                  : s.noticesOf(server.id).difference({kind}),
                            },
                          ),
                        ),
                  )
                else
                  Tooltip(
                    message: strings.noticeNotReported(server.name),
                    child: Text(
                      '—',
                      style: text.bodyMedium!.copyWith(color: colors.muted),
                    ),
                  ),
            ],
          ),
      ],
    );
  }

  static bool _reports(ClientKind client, NoticeKind kind) => switch (kind) {
    .tracker => client == .transmission,
    .captcha || .dialog => client == .jdownloader,
    .finished || .error || .connection || .added => true,
  };

  static String _title(AppLocalizations strings, NoticeKind kind) =>
      switch (kind) {
        .finished => strings.noticeKindFinished,
        .error => strings.noticeKindError,
        .tracker => strings.noticeKindTracker,
        .captcha => strings.noticeKindCaptcha,
        .dialog => strings.noticeKindDialog,
        .connection => strings.noticeKindConnection,
        .added => strings.noticeKindAdded,
      };

  static String _hint(AppLocalizations strings, NoticeKind kind) =>
      switch (kind) {
        .finished => strings.noticeKindFinishedHint,
        .error => strings.noticeKindErrorHint,
        .tracker => strings.noticeKindTrackerHint,
        .captcha || .dialog => strings.noticeKindJdOnly,
        .connection => strings.noticeKindConnectionHint,
        .added => strings.noticeKindAddedHint,
      };
}
