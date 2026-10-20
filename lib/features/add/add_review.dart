import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/add/add_targets.dart';
import 'package:peercat/features/dashboard/first_run.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Sends groups to servers.
final class AddSender {
  /// Creates the sender.
  ///
  /// [ref] the reference of the widget that sends.
  new(this.ref);

  /// The reference of the widget that sends.
  final WidgetRef ref;

  /// The server a group goes to.
  ///
  /// [ref] the reference of a building widget.
  /// [group] the group.
  static ServerProfile? defaultServer(WidgetRef ref, AddGroup group) =>
      defaultTarget(
        ref.watch(addTargetsProvider(neededFor(group))),
        ref.watch(settingsProvider),
        group,
      );

  /// Adds a group to a server with the choices made.
  ///
  /// [group] the group.
  /// [server] the server.
  /// [choices] the choices of the review.
  Future<AddResult> send(
    AddGroup group,
    ServerProfile server,
    AddChoices choices,
  ) => ref
      .read(sessionProvider(server.id).notifier)
      .add(choices.requestFor(group));
}

/// Each group reviewed in turn, then sent to its server; a group no server
/// takes explains which program would.
class AddReview extends ConsumerStatefulWidget {
  /// Creates the review.
  ///
  /// [groups] the groups, in order.
  /// [onBack] goes back to the input.
  /// [onDone] closes the review once every group is handled.
  const new({
    required this.groups,
    required this.onBack,
    required this.onDone,
    super.key,
  });

  /// The groups, in order.
  final List<AddGroup> groups;

  /// Goes back to the input.
  final VoidCallback onBack;

  /// Closes the review once every group is handled.
  final VoidCallback onDone;

  @override
  ConsumerState<AddReview> createState() => _AddReviewState();
}

class _AddReviewState extends ConsumerState<AddReview> {
  late final List<_Draft> _drafts = [
    for (final group in widget.groups) _Draft(group),
  ];
  final _handled = <int>{};
  var _index = 0;
  var _sending = false;
  ClientFailure? _failure;

  @override
  void dispose() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    super.dispose();
  }

  _Draft get _draft => _drafts[_index];

  // The first group after the current one that is still to handle.
  int? get _nextIndex {
    for (var i = 1; i < _drafts.length; i++) {
      final index = (_index + i) % _drafts.length;
      if (!_handled.contains(index)) return index;
    }
    return null;
  }

  void _next() {
    _handled.add(_index);
    final next = _nextIndex;
    if (next == null) return widget.onDone();
    setState(() {
      _index = next;
      _failure = null;
    });
  }

  Future<void> _add(ServerProfile server) async {
    final draft = _draft;
    setState(() {
      _sending = true;
      _failure = null;
    });
    try {
      await AddSender(ref).send(
        draft.group,
        server,
        draft.choices(startDefault: ref.read(settingsProvider).startRightAway),
      );
      if (mounted) _next();
    } on ClientFailure catch (failure) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final draft = _draft;
    final server = AddSender.defaultServer(ref, draft.group);
    final many = _drafts.length > 1;
    final Widget body;
    final Widget actions;
    if (server == null) {
      body = _NoServer(group: draft.group);
      actions = const SizedBox.shrink();
    } else {
      body = _GroupForm(key: ObjectKey(draft), draft: draft, server: server);
      final next = _nextLabel(strings);
      actions = Row(
        spacing: 8,
        children: [
          if (many)
            OutlinedButton(
              onPressed: _sending ? null : _next,
              child: Text(strings.skip),
            ),
          Expanded(
            child: FilledButton(
              onPressed: _sending ? null : () => unawaited(_add(server)),
              child: _sending
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : Text(
                      next == null ? strings.add : strings.addAndNext(next),
                      overflow: .ellipsis,
                    ),
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.back,
          onPressed: widget.onBack,
          icon: const Icon(Symbols.arrow_back_rounded),
        ),
        titleSpacing: 0,
        title: _Title(
          title: strings.reviewTitle,
          subtitle: [
            if (many) strings.groupOf(_index + 1, _drafts.length),
            if (server != null) _withProgram(strings, server),
          ].join(' · '),
        ),
        actions: [
          IconButton(
            tooltip: strings.close,
            onPressed: widget.onDone,
            icon: const Icon(Symbols.close_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: AnimatedSwitcher(
            duration: motion(context, Motion.toggle * 2),
            child: KeyedSubtree(
              key: ValueKey((_index, server == null)),
              child: body,
            ),
          ),
        ),
      ),
      bottomNavigationBar: server == null
          ? null
          : SafeArea(
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      mainAxisSize: .min,
                      spacing: 8,
                      children: [
                        if (_failure case final failure?)
                          _FailureNote(failureText(strings, failure)),
                        actions,
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  String? _nextLabel(AppLocalizations strings) => switch (_nextIndex) {
    final index? => groupName(strings, _drafts[index].group).toLowerCase(),
    null => null,
  };
}

/// The short name of a group's kind.
///
/// [strings] the texts of the user's language.
/// [group] the group.
String groupName(AppLocalizations strings, AddGroup group) => switch (group) {
  MagnetGroup() => strings.groupTorrent,
};

/// What a group is, in the case that follows a negation: "no server takes
/// magnet links".
///
/// [strings] the texts of the user's language.
/// [group] the group.
String groupWhat(AppLocalizations strings, AddGroup group) => switch (group) {
  MagnetGroup() => strings.whatMagnet,
};

/// One group's choices while it is reviewed.
final class _Draft {
  new(this.group);

  final AddGroup group;
  final folder = TextEditingController();
  bool? start;

  AddChoices choices({bool startDefault = true}) =>
      AddChoices(destination: _text(folder), start: start ?? startDefault);

  static String? _text(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  void dispose() {
    folder.dispose();
  }
}

class _Title extends StatelessWidget {
  const new({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: .start,
      children: [
        Text(title),
        if (subtitle.isNotEmpty)
          Text(
            subtitle,
            overflow: .ellipsis,
            style: text.bodySmall!.copyWith(color: colors.muted),
          ),
      ],
    );
  }
}

String _withProgram(AppLocalizations strings, ServerProfile profile) =>
    '${profile.name} (${programName(strings, profile.connection.kind)})';

IconData _iconOf(AddGroup group) => switch (group) {
  MagnetGroup() => Symbols.link_rounded,
};

class _GroupForm extends ConsumerStatefulWidget {
  const new({required this.draft, required this.server, super.key});

  final _Draft draft;
  final ServerProfile server;

  @override
  ConsumerState<_GroupForm> createState() => _GroupFormState();
}

class _GroupFormState extends ConsumerState<_GroupForm> {
  _Draft get _draft => widget.draft;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final server = widget.server;
    final startDefault = ref.watch(
      settingsProvider.select((s) => s.startRightAway),
    );
    final head = <Widget>[_GroupHeader(group: _draft.group)];
    final settings = <Widget>[
      Overline(strings.targetFolder),
      _FolderField(server: server, controller: _draft.folder),
      SwitchListTile(
        contentPadding: const EdgeInsets.only(top: 8),
        title: Text(strings.startRightAway),
        subtitle: Text(strings.startRightAwayHint),
        value: _draft.start ?? startDefault,
        onChanged: (value) {
          setState(() => _draft.start = value);
          ref
              .read(settingsProvider.notifier)
              .update((s) => s.copyWith(startRightAway: value));
        },
      ),
    ];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          sliver: SliverList.list(children: [...head, ...settings]),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const new({required this.group});

  final AddGroup group;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final (kicker, title) = switch (group) {
      MagnetGroup(:final link, :final name) => (
        strings.intakeMagnet,
        name ?? _hashOf(link) ?? '$link',
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        spacing: 12,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.accentSoft,
              borderRadius: BorderRadius.circular(Radii.field),
            ),
            child: SizedBox.square(
              dimension: 40,
              child: Icon(_iconOf(group), color: colors.accentText),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  kicker,
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
                Text(
                  title,
                  maxLines: 2,
                  overflow: .ellipsis,
                  style: text.titleSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String? _hashOf(Uri link) => (link.queryParametersAll['xt'] ?? [])
      .map((xt) => xt.split(':').last)
      .firstOrNull;
}

class _FolderField extends ConsumerWidget {
  const new({required this.server, required this.controller});

  final ServerProfile server;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final free = ref.watch(
      sessionProvider(server.id).select((s) => s.stats.freeBytes),
    );
    return TextField(
      controller: controller,
      style: PeercatTypography.mono.copyWith(color: colors.ink, fontSize: 14),
      decoration: InputDecoration(
        prefixIcon: const Icon(Symbols.folder_rounded),
        hintText: strings.serverDefaultFolder,
        suffixText: free == null
            ? null
            : strings.freeSpace(Formats.of(context).bytes(free)),
        suffixStyle: text.labelMedium!.copyWith(color: colors.goodText),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Row(
      spacing: 8,
      crossAxisAlignment: .start,
      children: [
        Icon(Symbols.info_rounded, size: 18, color: colors.muted),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall!
                .copyWith(color: colors.muted),
          ),
        ),
      ],
    );
  }
}

class _FailureNote extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.badSoft,
        borderRadius: BorderRadius.circular(Radii.field),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          spacing: 8,
          children: [
            Icon(Symbols.error_rounded, color: colors.bad, size: 20),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: colors.badText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// No added server takes the group; says which program would and leads to
/// adding one, then comes back to the same group.
class _NoServer extends ConsumerWidget {
  const new({required this.group});

  final AddGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final profiles = ref.watch(profilesProvider);
    final program = switch (group) {
      MagnetGroup() => strings.noServerTorrents,
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      children: [
        const SizedBox(height: 16),
        const Center(
          child: ServerConstellation(nodeIcon: Symbols.question_mark_rounded),
        ),
        const SizedBox(height: 16),
        Text(
          strings.noServerTitle(groupWhat(strings, group)),
          textAlign: .center,
          style: text.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          [
            program,
            if (profiles.isEmpty)
              strings.noServersYet
            else
              strings.addedServers(
                [for (final profile in profiles) _withProgram(strings, profile)]
                    .join(', '),
              ),
          ].join(' '),
          textAlign: .center,
          style: text.bodyMedium!.copyWith(color: colors.ink2),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: () => unawaited(context.push('/servers/new')),
          icon: const Icon(Symbols.add_rounded),
          label: Text(strings.addServer),
        ),
        const SizedBox(height: 16),
        Center(child: _Note(strings.nothingSent)),
      ],
    );
  }
}
