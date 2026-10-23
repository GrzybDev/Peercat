import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/state_style.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// How an item reads in a list: the state's name and colour, the line of
/// facts after it and the number on the right.
///
/// The shared states are refined with what only some items tell, such as a
/// captcha behind "waiting for a person" or a missing file behind an error.
final class const ItemPresentation({
  /// The name of the state.
  required final String label,

  /// The colour of the state's name.
  required final Color labelColor,

  /// The facts after the state's name.
  required final String details,

  /// The state of the glyph and the bar.
  required final ItemState glyphState,

  /// What the glyph tells a screen reader in place of [label], when its
  /// look says more than the state's name.
  final String? glyphLabel,

  /// The facts before [alert], such as a package's link count.
  final String lead = '',

  /// A fact shown in the colour of problems after [lead], before the facts
  /// that shortening the line may cut, if any.
  final String? alert,

  /// Whether the server is still checking whether the item's files are
  /// there, told after [alert] in place of [details].
  final bool checking = false,

  /// The glyph's icon in place of the state's own, if any.
  final IconData? icon,

  /// The number on the right: a percentage or a share ratio.
  final String? value,

  /// The speed under the number.
  final String? speed,

  /// The progress shown by the bar, or null for none.
  final double? bar,

  /// A wait shown as a countdown on the right.
  final DateTime? waitUntil,
}) {
  /// Creates the presentation.
  this;

  /// Reads an item.
  ///
  /// [item] the item.
  /// [strings] the texts of the user's language.
  /// [formats] the formats of the user's language.
  /// [colors] the tokens of the current theme.
  /// [now] the current time, for relative dates.
  /// [relativeDates] whether dates are told relative to now.
  factory of(
    DownloadItem item, {
    required AppLocalizations strings,
    required Formats formats,
    required PeercatColors colors,
    required DateTime now,
    bool relativeDates = true,
  }) {
    final progress = item.progress;
    final size = item.sizeBytes;
    final percent = progress == null ? null : formats.percent(progress);
    String sized(String first) => [
      if (first.isNotEmpty) first,
      if (size != null) formats.bytes(size),
    ].join(' · ');
    final extras = item.extras;
    final ratio = switch (extras) {
      TorrentExtras(:final ratio?) => formats.ratio(ratio),
      _ => null,
    };
    final down = item.downloadRate > 0
        ? '↓${formats.speed(item.downloadRate)}'
        : null;
    final up = item.uploadRate > 0
        ? '↑${formats.speed(item.uploadRate)}'
        : null;
    final links = switch (extras) {
      PackageExtras(:final links) => links,
      TorrentExtras() => const <HosterLink>[],
    };
    final hosts = switch (extras) {
      PackageExtras(:final hosts) => hosts.join(', '),
      TorrentExtras() => '',
    };

    switch (item.state) {
      case .downloading:
        return ItemPresentation(
          label: strings.stateDownloading,
          labelColor: colors.accentText,
          glyphState: .downloading,
          details: [
            if (item.doneBytes case final done? when size != null)
              formats.bytesOf(done, size)
            else if (links.isNotEmpty)
              strings.linkCount(links.length),
            if (item.eta case final eta?) formats.duration(eta),
          ].join(' · '),
          value: percent,
          speed: down ?? up,
          bar: progress,
        );
      case .seeding:
        return ItemPresentation(
          label: strings.stateSeeding,
          labelColor: colors.upText,
          glyphState: .seeding,
          details: [
            if (ratio != null) strings.shareRatio(ratio),
            if (size != null) formats.bytes(size),
          ].join(' · '),
          value: ratio,
          speed: up,
        );
      case .stopped:
        final incomplete = progress != null && progress < 1;
        return ItemPresentation(
          label: strings.stateStopped,
          labelColor: colors.muted,
          glyphState: .stopped,
          details: incomplete && size != null
              ? strings.amountOf(percent!, formats.bytes(size))
              : [
                  if (links.isNotEmpty) strings.linkCount(links.length),
                  if (size != null) formats.bytes(size),
                ].join(' · '),
          value: incomplete ? percent : ratio,
          bar: incomplete ? progress : null,
        );
      case .queued:
        final toSeed =
            extras is TorrentExtras && extras.status == .queuedToSeed;
        final position = extras is TorrentExtras
            ? extras.queuePosition + 1
            : null;
        return ItemPresentation(
          label: toSeed ? strings.stateQueuedToSeed : strings.stateQueued,
          labelColor: colors.muted,
          glyphState: .queued,
          details: [
            if (position != null) strings.queuePosition(position),
            if (size != null) formats.bytes(size),
          ].join(' · '),
          value: toSeed ? ratio : percent,
          bar: toSeed ? null : progress,
        );
      case .collected:
        final gone = links
            .where((link) => link.availability == .offline)
            .length;
        final none = links.isNotEmpty && gone == links.length;
        final checking = extras is PackageExtras && extras.checking;
        return ItemPresentation(
          label: strings.stateCollected,
          labelColor: colors.accentText,
          glyphState: .collected,
          glyphLabel: none ? strings.stateCollectedAllGone : null,
          icon: none ? Symbols.link_off_rounded : null,
          lead: strings.linkCount(links.length),
          // The count of unavailable links is incomplete until the check
          // ends.
          alert: checking
              ? null
              : none
              ? strings.linksAllGone(links.length)
              : gone > 0
              ? strings.linksGone(gone)
              : null,
          checking: checking,
          details: checking || size == null ? '' : formats.bytes(size),
        );
      case .verifying:
        return ItemPresentation(
          label: strings.stateVerifying,
          labelColor: colors.accentText,
          glyphState: .verifying,
          details: sized(percent ?? ''),
          value: percent,
          bar: progress,
        );
      case .waitingForHost:
        final wait = links
            .map((link) => link.waitUntil)
            .nonNulls
            .fold<DateTime?>(
              null,
              (soonest, until) =>
                  soonest == null || until.isBefore(soonest) ? until : soonest,
            );
        return ItemPresentation(
          label: strings.stateWaitingForHost,
          labelColor: colors.attnText,
          glyphState: .waitingForHost,
          details: hosts,
          value: wait == null ? percent : null,
          bar: progress,
          waitUntil: wait,
        );
      case .waitingForUser:
        return ItemPresentation(
          label: strings.stateCaptcha,
          labelColor: colors.attnText,
          glyphState: .waitingForUser,
          icon: Symbols.pin_rounded,
          details: [
            if (links.isNotEmpty) strings.linkCount(links.length),
            if (hosts.isNotEmpty) hosts,
          ].join(' · '),
        );
      case .extracting:
        return ItemPresentation(
          label: strings.stateExtracting,
          labelColor: colors.accentText,
          glyphState: .extracting,
          details: sized(percent ?? ''),
          value: percent,
          bar: progress,
        );
      case .finished:
        return ItemPresentation(
          label: strings.stateFinished,
          labelColor: colors.goodText,
          glyphState: .finished,
          details: [
            if (size != null) formats.bytes(size),
            if (item.finishedAt case final finished?)
              formats.moment(finished, now, relative: relativeDates),
          ].join(' · '),
          value: ratio,
          speed: up,
        );
      case .error:
        final problem = problemOf(item);
        if (problem == .offline) {
          final missing = links
              .where((link) => link.availability == .offline)
              .length;
          return ItemPresentation(
            label: strings.stateOffline,
            labelColor: colors.badText,
            glyphState: .error,
            icon: Symbols.link_off_rounded,
            details: strings.linksOffline(missing, links.length),
          );
        }
        return ItemPresentation(
          label: strings.stateError,
          labelColor: colors.badText,
          glyphState: .error,
          // Unlike the server's own words for a full disk, Peercat's tell
          // where the space is missing.
          details: problem == .diskFull
              ? strings.attentionDiskFull
              : item.errorText ?? item.rawState,
          value: percent,
          bar: progress,
        );
    }
  }

  /// Whether the glyph is the softer "file unavailable" one.
  bool get isOffline => icon == Symbols.link_off_rounded;

  /// The glyph's look: the state's own, or the softer one of a file that is
  /// no longer offered.
  ///
  /// [colors] the tokens of the current theme.
  StateStyle styleOf(PeercatColors colors) {
    final style = StateStyle.of(glyphState, colors);
    if (isOffline) {
      return StateStyle(
        icon: Symbols.link_off_rounded,
        shape: .square,
        background: colors.badSoft,
        foreground: colors.badText,
        bar: colors.bad,
      );
    }
    if (icon case final icon?) {
      return StateStyle(
        icon: icon,
        shape: style.shape,
        background: style.background,
        foreground: style.foreground,
        bar: style.bar,
        outline: style.outline,
      );
    }
    return style;
  }
}

/// An icon for a file by its kind, guessed from its extension.
///
/// [path] the file's path or name.
IconData fileIconOf(String path) => switch (path
    .split('.')
    .last
    .toLowerCase()) {
  'mkv' || 'mp4' || 'avi' || 'mov' || 'webm' || 'm4v' => Symbols.movie_rounded,
  'srt' || 'ass' || 'sub' || 'vtt' => Symbols.subtitles_rounded,
  'jpg' || 'jpeg' || 'png' || 'webp' || 'gif' => Symbols.image_rounded,
  'mp3' ||
  'flac' ||
  'ogg' ||
  'opus' ||
  'm4a' ||
  'wav' => Symbols.music_note_rounded,
  'zip' || 'rar' || '7z' || 'tar' || 'gz' || 'xz' => Symbols.folder_zip_rounded,
  'iso' || 'img' => Symbols.album_rounded,
  _ => Symbols.draft_rounded,
};
