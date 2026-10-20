import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:meta/meta.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Something that stops a download until a person acts, on one server.
@immutable
sealed class AttentionEntry {
  /// Creates the entry.
  ///
  /// [server] the server it happens on.
  const new(this.server);

  /// The server it happens on.
  final ServerProfile server;

  /// A key that stays the same while the entry waits.
  String get key;
}

/// A captcha a download waits for.
final class CaptchaEntry extends AttentionEntry {
  /// Creates the entry.
  ///
  /// [server] the server.
  /// [captcha] the captcha.
  /// [item] the package that waits, when known.
  const new(super.server, this.captcha, this.item);

  /// The captcha.
  final CaptchaRequest captcha;

  /// The package that waits, when known.
  final DownloadItem? item;

  @override
  String get key => 'captcha/${captcha.id}';
}

/// A question of the server's own, such as what to do with an existing
/// file.
final class DialogEntry extends AttentionEntry {
  /// Creates the entry.
  ///
  /// [server] the server.
  /// [dialog] the question.
  const new(super.server, this.dialog);

  /// The question.
  final ServerDialog dialog;

  @override
  String get key => 'dialog/${dialog.id}';
}

/// What went wrong with an item.
enum Problem {
  /// The download folder is full.
  diskFull,

  /// A file host no longer offers a file.
  offline,

  /// A tracker answers with an error.
  tracker,

  /// Any other error.
  other,
}

/// An item stopped by a problem.
final class ProblemEntry extends AttentionEntry {
  /// Creates the entry.
  ///
  /// [server] the server.
  /// [item] the item.
  /// [problem] what went wrong.
  const new(super.server, this.item, this.problem);

  /// The item.
  final DownloadItem item;

  /// What went wrong.
  final Problem problem;

  @override
  String get key => 'item/${item.id}';
}

/// What went wrong with an item in error, or null for one without an error.
///
/// [item] the item.
Problem? problemOf(DownloadItem item) {
  if (item.state != .error) return null;
  final text = '${item.errorText} ${item.rawState}'.toLowerCase();
  if (text.contains('no space') ||
      text.contains('disk_full') ||
      text.contains('disk full')) {
    return .diskFull;
  }
  return switch (item.extras) {
    TorrentExtras(problem: .trackerError) => .tracker,
    PackageExtras(:final links)
        when links.any((link) => link.availability == .offline) =>
      .offline,
    _ => .other,
  };
}

/// The one-line title of an entry, as lists, the tray and notifications show
/// it.
///
/// [entry] the entry.
/// [strings] the texts of the user's language.
String attentionTitle(AttentionEntry entry, AppLocalizations strings) =>
    switch (entry) {
      CaptchaEntry(:final captcha, :final item) => strings.attentionCaptcha(
        item?.name ?? captcha.host,
      ),
      DialogEntry(:final dialog) => dialog.title ?? strings.jdDialog,
      ProblemEntry(:final item, :final problem) => switch (problem) {
        .diskFull => strings.attentionDiskFull,
        .offline => strings.attentionOffline(item.name),
        .tracker => strings.attentionTracker(item.name),
        .other => strings.attentionError(item.name),
      },
    };

/// Everything on every server that waits for a person: captchas and
/// dialogs first, then problems.
final attentionProvider = Provider<List<AttentionEntry>>((ref) {
  final questions = <AttentionEntry>[];
  final problems = <ProblemEntry>[];
  for (final (server, session) in ref.watch(allSessionsProvider)) {
    for (final item in session.attention) {
      questions.add(switch (item) {
        CaptchaRequest(item: final package) => CaptchaEntry(
          server,
          item,
          package == null ? null : session.items[package.nativeId],
        ),
        final ServerDialog dialog => DialogEntry(server, dialog),
      });
    }
    for (final item in session.items.values) {
      if (problemOf(item) case final problem?) {
        problems.add(ProblemEntry(server, item, problem));
      }
    }
  }
  problems.sort((a, b) => a.problem.index.compareTo(b.problem.index));
  return [...questions, ...problems];
});
