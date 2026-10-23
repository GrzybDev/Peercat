part of 'command.dart';

/// Where all downloads of a server go next.
enum DownloadsControl {
  /// Start downloading.
  start,

  /// Pause running downloads, keeping their connections.
  pause,

  /// Stop all downloads.
  stop,
}

/// Starts, pauses or stops all downloads of a server at once.
final class ControlDownloads extends ClientCommand {
  /// Creates the command.
  ///
  /// [control] what to do.
  const new(this.control);

  /// What to do.
  final DownloadsControl control;
}

/// A command for chosen links of packages.
sealed class LinksCommand extends ClientCommand {
  /// Creates the command.
  ///
  /// [links] the links, at least one.
  new(this.links) : assert(links.isNotEmpty, 'At least one link');

  /// The links.
  final List<ItemId> links;
}

/// Downloads links again from the start, for example after an error.
final class ResetLinks extends LinksCommand {
  /// Creates the command.
  ///
  /// [links] the links in the download list.
  new(super.links);
}

/// Starts links now, ahead of the queue and of waits.
final class ForceLinks extends LinksCommand {
  /// Creates the command.
  ///
  /// [links] the links in the download list.
  new(super.links);
}

/// Allows or forbids links to download.
final class SetLinksEnabled extends LinksCommand {
  /// Creates the command.
  ///
  /// [links] the links.
  /// [enabled] whether they may download.
  new(super.links, {required this.enabled});

  /// Whether the links may download.
  final bool enabled;
}

/// Changes how urgently links download.
final class SetLinksPriority extends LinksCommand {
  /// Creates the command.
  ///
  /// [links] the links.
  /// [priority] the new priority.
  new(super.links, this.priority);

  /// The new priority.
  final HosterPriority priority;
}

/// Changes how urgently packages download, together with every link in
/// them.
final class SetPackagesPriority extends ItemsCommand {
  /// Creates the command.
  ///
  /// [ids] the packages.
  /// [priority] the new priority.
  new(super.ids, this.priority);

  /// The new priority.
  final HosterPriority priority;
}

/// A point clicked in a captcha image, in the image's pixels.
typedef CaptchaPoint = ({int x, int y});

/// Answers a captcha.
final class SolveCaptcha extends ClientCommand {
  /// Answers with the text in the image.
  ///
  /// [id] the captcha.
  /// [text] the text.
  const new text(this.id, String this.text) : points = const [];

  /// Answers with the points clicked in the image.
  ///
  /// [id] the captcha.
  /// [points] the points, at least one.
  new points(this.id, this.points)
    : text = null,
      assert(points.isNotEmpty, 'At least one point');

  /// The captcha.
  final ItemId id;

  /// The text, for a captcha of [CaptchaKind.text].
  final String? text;

  /// The points, for captchas to click.
  final List<CaptchaPoint> points;
}

/// What a skipped captcha leaves out.
enum CaptchaSkip {
  /// Only this captcha.
  single,

  /// Every captcha of the same file host.
  host,

  /// Every captcha of the same package.
  package,

  /// Every captcha.
  all,

  /// Nothing: the file host shows a new image instead.
  newImage,
}

/// Skips a captcha, so its download waits or fails without it.
final class SkipCaptcha extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the captcha.
  /// [scope] what else is skipped with it.
  const new(this.id, this.scope);

  /// The captcha.
  final ItemId id;

  /// What else is skipped with it.
  final CaptchaSkip scope;
}

/// How a server dialog is answered.
enum DialogAnswer {
  /// Accept, the dialog's main choice.
  ok,

  /// Decline.
  cancel,
}

/// Answers a server's own dialog.
final class AnswerDialog extends ClientCommand {
  /// Creates the command.
  ///
  /// [id] the dialog.
  /// [answer] the choice.
  /// [dontAskAgain] whether the server keeps the choice for next time.
  /// [fields] the values of the dialog's own fields, by the server's names.
  const new(
    this.id,
    this.answer, {
    this.dontAskAgain = false,
    this.fields = const {},
  });

  /// The dialog.
  final ItemId id;

  /// The choice.
  final DialogAnswer answer;

  /// Whether the server keeps the choice for next time.
  final bool dontAskAgain;

  /// The values of the dialog's own fields, by the server's names.
  final Map<String, Object?> fields;
}
