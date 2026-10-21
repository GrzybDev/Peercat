import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';
import 'package:peercat/platform/desktop/updater.dart';

/// What the updater is doing.
enum UpdatePhase {
  /// Nothing yet.
  idle,

  /// Looking for a new version and downloading it.
  checking,

  /// No newer version was found.
  upToDate,

  /// A new version is downloaded and installs when Peercat quits.
  ready,

  /// Velopack is installing the new version as Peercat quits.
  installing,

  /// The last look failed, or the downloaded version could not be installed.
  failed,
}

/// The updater's state.
final class UpdateStatus {
  /// Creates the state.
  ///
  /// [phase] what the updater is doing.
  /// [version] the downloaded version, when one is ready or failed to
  /// install.
  /// [checkedAt] when the updater last looked.
  const new({this.phase = .idle, this.version, this.checkedAt});

  /// What the updater is doing.
  final UpdatePhase phase;

  /// The downloaded version, when one is ready or failed to install.
  final String? version;

  /// When the updater last looked.
  final DateTime? checkedAt;
}

/// Looks for new versions of an installed desktop Peercat, once a day while
/// the settings ask for it, and installs a downloaded one as Peercat quits.
final updatesProvider = NotifierProvider<UpdatesNotifier, UpdateStatus>(
  UpdatesNotifier.new,
);

/// Drives the [Updater].
class UpdatesNotifier extends Notifier<UpdateStatus> {
  // The first look waits until the start's own work is over.
  static const _firstCheck = Duration(minutes: 1);
  // A timer stands still while the computer sleeps, so short ticks compare
  // the clock with the last look; a failed look is tried again at the next.
  static const _tick = Duration(hours: 1);
  static const _between = Duration(days: 1);

  Timer? _timer;

  @override
  UpdateStatus build() {
    final updater = ref.watch(updaterProvider);
    ref
      ..onDispose(() => _timer?.cancel())
      ..listen(settingsProvider.select((s) => s.checkUpdates), (_, daily) {
        _timer?.cancel();
        if (updater == null || !daily) return;
        _timer = Timer(_firstCheck, () {
          unawaited(check());
          _timer = Timer.periodic(_tick, (_) {
            if (_due) unawaited(check());
          });
        });
      }, fireImmediately: true);
    if (updater != null) {
      ref.read(desktopServicesProvider)?.beforeQuit = () {
        if (state.phase == .ready) {
          try {
            updater.applyOnQuit(restart: false);
          } on UpdateFailure {
            // Peercat quits all the same; its next start tries again.
          }
        }
        // A look waits in Velopack's code, which nothing can stop.
        return state.phase == .checking;
      };
    }
    return const UpdateStatus();
  }

  bool get _due => switch (state) {
    UpdateStatus(phase: .upToDate, :final checkedAt?) =>
      !ref.read(clockProvider)().isBefore(checkedAt.add(_between)),
    _ => true,
  };

  /// Looks for a new version now and downloads it.
  Future<void> check() async {
    final updater = ref.read(updaterProvider);
    if (updater == null ||
        state.phase == .checking ||
        state.phase == .ready ||
        state.phase == .installing) {
      return;
    }
    state = UpdateStatus(phase: .checking, checkedAt: state.checkedAt);
    final now = ref.read(clockProvider)();
    try {
      final version = await updater.download();
      state = UpdateStatus(
        phase: version == null ? .upToDate : .ready,
        version: version,
        checkedAt: now,
      );
    } on UpdateFailure {
      state = UpdateStatus(phase: .failed, checkedAt: now);
    }
  }

  /// Quits Peercat to install the downloaded version and start it.
  void restart() {
    final updater = ref.read(updaterProvider);
    if (updater == null || state.phase != .ready) return;
    try {
      if (!updater.applyOnQuit(restart: true)) return;
    } on UpdateFailure {
      state = UpdateStatus(
        phase: .failed,
        version: state.version,
        checkedAt: state.checkedAt,
      );
      return;
    }
    state = UpdateStatus(phase: .installing, version: state.version);
    ref.read(desktopServicesProvider)?.quit();
  }
}

/// The updates of an installed desktop Peercat, in About; nothing for one
/// that Velopack did not install.
class UpdatesSection extends ConsumerWidget {
  /// Creates the section.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(updaterProvider) == null) return const SizedBox.shrink();
    final strings = AppLocalizations.of(context);
    final status = ref.watch(updatesProvider);
    final notifier = ref.read(updatesProvider.notifier);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GroupCard(
        children: [
          ListTile(
            leading: const Icon(Symbols.system_update_alt_rounded),
            title: Text(strings.updates),
            subtitle: Text(switch (status) {
              UpdateStatus(phase: .checking) => strings.updatesChecking,
              UpdateStatus(phase: .ready || .installing, :final version?) =>
                strings.updatesReady(version),
              UpdateStatus(phase: .failed, :final version?) =>
                strings.updatesInstallFailed(version),
              UpdateStatus(phase: .failed) => strings.updatesFailed,
              UpdateStatus(phase: .upToDate, :final checkedAt?) =>
                strings.updatesUpToDate(Formats.of(context).time(checkedAt)),
              _ => strings.updatesNotYet,
            }),
            trailing: switch (status.phase) {
              .checking || .installing => const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              .ready => FilledButton.tonal(
                onPressed: notifier.restart,
                child: Text(strings.updatesRestart),
              ),
              _ => TextButton(
                onPressed: () => unawaited(notifier.check()),
                child: Text(strings.updatesCheck),
              ),
            },
          ),
          SwitchListTile(
            secondary: const Icon(Symbols.event_repeat_rounded),
            title: Text(strings.updatesDaily),
            subtitle: Text(strings.updatesDailyHint),
            value: ref.watch(settingsProvider.select((s) => s.checkUpdates)),
            onChanged: (daily) => ref
                .read(settingsProvider.notifier)
                .update((s) => s.copyWith(checkUpdates: daily)),
          ),
        ],
      ),
    );
  }
}
