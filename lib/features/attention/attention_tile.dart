import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/transfers/item_actions.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// One thing that waits for a person, with its main action at hand.
class AttentionTile extends ConsumerWidget {
  /// Creates the tile.
  ///
  /// [entry] what waits.
  /// [dense] whether it is one line of a compact list, as on a desktop.
  const new({required this.entry, this.dense = false, super.key});

  /// What waits.
  final AttentionEntry entry;

  /// Whether it is one line of a compact list.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final look = _Look.of(entry, strings, colors);
    final (primary, secondary) = _actions(context, ref, strings);
    final subtitle = Row(
      spacing: 5,
      children: [
        Monogram(entry.server),
        Flexible(
          child: Text(
            [entry.server.name, ...look.facts].join(' · '),
            maxLines: 1,
            overflow: .ellipsis,
            style: text.bodySmall!.copyWith(color: colors.muted),
          ),
        ),
        if (look.expires case final expires?) CountdownChip(until: expires),
      ],
    );
    final icon = Container(
      width: dense ? 34 : 40,
      height: dense ? 34 : 40,
      decoration: BoxDecoration(
        color: look.iconBackground,
        borderRadius: BorderRadius.circular(Radii.chip),
      ),
      child: Icon(
        look.icon,
        color: look.iconColor,
        fill: 1,
        size: dense ? 20 : 22,
      ),
    );
    final primaryButton = FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: look.urgent ? colors.attnFill : colors.accentSoft,
        foregroundColor: look.urgent ? colors.onAttn : colors.accentText,
      ),
      onPressed: primary.$2,
      child: Text(primary.$1, maxLines: 1, overflow: .ellipsis),
    );
    if (dense) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          spacing: 10,
          children: [
            icon,
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                spacing: 2,
                children: [
                  Text(
                    look.title,
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: text.titleSmall,
                  ),
                  subtitle,
                ],
              ),
            ),
            Flexible(child: primaryButton),
          ],
        ),
      );
    }
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.group),
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: .antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: .stretch,
          children: [
            Container(
              width: 4,
              color: look.urgent ? colors.attnFill : colors.bad,
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                child: Column(
                  crossAxisAlignment: .start,
                  spacing: 10,
                  children: [
                    Row(
                      crossAxisAlignment: .start,
                      spacing: 12,
                      children: [
                        icon,
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            spacing: 3,
                            children: [
                              Text(look.title, style: text.titleSmall),
                              subtitle,
                            ],
                          ),
                        ),
                      ],
                    ),
                    Row(
                      spacing: 8,
                      children: [
                        const SizedBox(width: 44),
                        primaryButton,
                        if (secondary case (final label, final onTap))
                          OutlinedButton(onPressed: onTap, child: Text(label)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  ((String, VoidCallback), (String, VoidCallback)?) _actions(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations strings,
  ) {
    final actions = ItemActions(ref, context);
    switch (entry) {
      case CaptchaEntry(:final captcha):
        return (
          (
            strings.solve,
            () => context.push(
              '/captcha/${captcha.id.serverId}/${captcha.id.nativeId}',
            ),
          ),
          (
            strings.skip,
            () => unawaited(
              actions.run([
                captcha.id,
              ], (_) => SkipCaptcha(captcha.id, .single)),
            ),
          ),
        );
      case DialogEntry(:final dialog):
        return (
          (strings.answer, () => unawaited(showServerDialog(context, dialog))),
          null,
        );
      case ProblemEntry(:final item, :final problem):
        final ids = [item.id];
        List<ItemId> offline() => [
          for (final link in (item.extras as PackageExtras).links)
            if (link.availability == .offline) link.id,
        ];
        return switch (problem) {
          .diskFull => (
            (
              strings.solve,
              () => unawaited(DetailsActions(ref, context).move(item)),
            ),
            (strings.retry, () => unawaited(actions.start(ids))),
          ),
          .offline => (
            (
              strings.disableUnavailable,
              () => unawaited(
                actions.run(
                  ids,
                  (_) => SetLinksEnabled(offline(), enabled: false),
                ),
              ),
            ),
            (
              strings.check,
              () => unawaited(actions.run(ids, (_) => ResetLinks(offline()))),
            ),
          ),
          .tracker => (
            (
              strings.announce,
              () => unawaited(actions.run(ids, ReannounceItems.new)),
            ),
            null,
          ),
          .other => (
            (strings.retry, () => unawaited(actions.start(ids))),
            null,
          ),
        };
    }
  }
}

/// How an attention entry looks: its icon and facts.
final class _Look {
  const new({
    required this.icon,
    required this.iconBackground,
    required this.iconColor,
    required this.title,
    required this.facts,
    required this.urgent,
    this.expires,
  });

  factory of(
    AttentionEntry entry,
    AppLocalizations strings,
    PeercatColors colors,
  ) => switch (entry) {
    CaptchaEntry(:final captcha, :final item) => _Look(
      icon: Symbols.pin_rounded,
      iconBackground: colors.attnFill,
      iconColor: colors.onAttn,
      title: strings.attentionCaptcha(item?.name ?? captcha.host),
      facts: [captcha.host],
      urgent: true,
      expires: captcha.expiresAt,
    ),
    DialogEntry(:final dialog) => _Look(
      icon: Symbols.help_rounded,
      iconBackground: colors.attnFill,
      iconColor: colors.onAttn,
      title: dialog.title ?? strings.jdDialog,
      facts: [strings.jdDialog],
      urgent: true,
      expires: dialog.expiresAt,
    ),
    ProblemEntry(:final item, :final problem) => switch (problem) {
      .diskFull => _Look(
        icon: Symbols.hard_drive_rounded,
        iconBackground: colors.badSoft,
        iconColor: colors.badText,
        title: strings.attentionDiskFull,
        facts: [item.name],
        urgent: false,
      ),
      .offline => _Look(
        icon: Symbols.link_off_rounded,
        iconBackground: colors.badSoft,
        iconColor: colors.badText,
        title: strings.attentionOffline(item.name),
        facts: [
          ...{
            for (final link in (item.extras as PackageExtras).links)
              if (link.availability == .offline) ?link.host,
          },
        ],
        urgent: false,
      ),
      .tracker => _Look(
        icon: Symbols.campaign_rounded,
        iconBackground: colors.badSoft,
        iconColor: colors.badText,
        title: strings.attentionTracker(item.name),
        facts: [?item.errorText],
        urgent: false,
      ),
      .other => _Look(
        icon: Symbols.priority_high_rounded,
        iconBackground: colors.bad,
        iconColor: colors.onBad,
        title: strings.attentionError(item.name),
        facts: [?item.errorText],
        urgent: false,
      ),
    },
  };

  final IconData icon;
  final Color iconBackground;
  final Color iconColor;
  final String title;
  final List<String> facts;
  final bool urgent;
  final DateTime? expires;
}

/// The short names of what waits, for "3 more: dialog, no space, file".
///
/// [entries] what waits.
/// [strings] the texts of the user's language.
String attentionKinds(
  Iterable<AttentionEntry> entries,
  AppLocalizations strings,
) => {
  for (final entry in entries)
    switch (entry) {
      CaptchaEntry() => strings.kindCaptcha,
      DialogEntry() => strings.kindDialog,
      ProblemEntry(problem: .diskFull) => strings.kindDiskFull,
      ProblemEntry(problem: .offline) => strings.kindOffline,
      ProblemEntry(problem: .tracker) => strings.kindTracker,
      ProblemEntry(problem: .other) => strings.kindError,
    },
}.join(', ');

/// Answers a JDownloader dialog with tiles for its choices, the option to
/// remember the answer and the time left before JDownloader answers by
/// itself.
///
/// [context] a context under the app.
/// [dialog] the dialog.
Future<void> showServerDialog(BuildContext context, ServerDialog dialog) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _DialogSheet(dialog: dialog),
    );

class _DialogSheet extends ConsumerStatefulWidget {
  const new({required this.dialog});

  final ServerDialog dialog;

  @override
  ConsumerState<_DialogSheet> createState() => _DialogSheetState();
}

class _DialogSheetState extends ConsumerState<_DialogSheet> {
  late final DialogField? _choice = widget.dialog.fields.firstWhereOrNull(
    (field) => field.options.isNotEmpty,
  );
  late String? _value = _choice?.options.firstOrNull?.value;
  bool _remember = false;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final dialog = widget.dialog;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 12,
          children: [
            Row(
              spacing: 12,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: colors.attnFill,
                    borderRadius: BorderRadius.circular(Radii.chip),
                  ),
                  child: Icon(
                    Symbols.help_rounded,
                    color: colors.onAttn,
                    fill: 1,
                  ),
                ),
                Expanded(
                  child: Text(
                    dialog.title ?? strings.jdDialog,
                    style: text.headlineSmall,
                  ),
                ),
              ],
            ),
            if (dialog.message case final message?)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(Radii.tile),
                  border: Border.all(color: colors.line),
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    const Icon(Symbols.description_rounded),
                    Expanded(
                      child: SelectableText(
                        message,
                        style: PeercatTypography.mono.copyWith(
                          color: colors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_choice case final field?)
              ChoiceTiles<String>(
                selected: _value,
                onSelected: (value) => setState(() => _value = value),
                choices: [
                  for (final option in field.options)
                    Choice(
                      value: option.value,
                      icon: switch (option.value) {
                        'OVERWRITE_FILE' =>
                          Symbols.published_with_changes_rounded,
                        'SKIP_FILE' => Symbols.skip_next_rounded,
                        'AUTO_RENAME' => Symbols.content_copy_rounded,
                        _ => Symbols.radio_button_checked_rounded,
                      },
                      title: switch (option.value) {
                        'OVERWRITE_FILE' => strings.fileOverwrite,
                        'SKIP_FILE' => strings.skip,
                        'AUTO_RENAME' => strings.fileKeepBoth,
                        _ => option.label,
                      },
                    ),
                ],
              ),
            if (dialog.canRemember)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(strings.rememberChoice),
                subtitle: Text(strings.rememberChoiceHint),
                value: _remember,
                onChanged: (value) => setState(() => _remember = value),
              ),
            if (dialog.expiresAt case final expires?)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.attnSoft,
                  borderRadius: BorderRadius.circular(Radii.tile),
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    CountdownChip(until: expires),
                    Expanded(
                      child: Text(
                        strings.dialogDefaultHint,
                        style: text.bodySmall!.copyWith(color: colors.attnText),
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(strings.later),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: _answer,
                    child: Text(strings.answer),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _answer() {
    final field = _choice;
    unawaited(
      ItemActions(ref, context).run(
        [widget.dialog.id],
        (_) => AnswerDialog(
          widget.dialog.id,
          .ok,
          dontAskAgain: _remember,
          fields: {if (field != null && _value != null) field.name: _value},
        ),
      ),
    );
    Navigator.pop(context);
  }
}

/// The captcha's entry in the attention queue while it waits.
final ProviderFamily<CaptchaEntry?, ItemId> captchaEntryProvider =
    Provider.family(
      (ref, id) => ref
          .watch(attentionProvider)
          .whereType<CaptchaEntry>()
          .where((entry) => entry.captcha.id == id)
          .firstOrNull,
    );
