import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show AsyncNotifierProviderFamily, FutureProviderFamily;
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/number_stepper.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/add/add_targets.dart';
import 'package:peercat/features/dashboard/first_run.dart';
import 'package:peercat/features/details/details_actions.dart';
import 'package:peercat/features/details/details_page.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_presentation.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/l10n/app_localizations.dart';

part 'link_check.dart';

/// Sends groups to servers and remembers the folders used.
final class AddSender {
  /// Creates the sender.
  ///
  /// [ref] the reference of the widget that sends.
  new(this.ref);

  /// The reference of the widget that sends.
  final WidgetRef ref;

  /// The server a group goes to unless the user picks another.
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
  /// [name] the name to give the added item, if it differs.
  Future<AddResult> send(
    AddGroup group,
    ServerProfile server,
    AddChoices choices, {
    String? name,
  }) async {
    final session = ref.read(sessionProvider(server.id).notifier);
    final result = await session.add(choices.requestFor(group));
    if (choices.destination case final folder?) {
      ref.read(folderHistoryProvider.notifier).remember(server.id, folder);
    }
    if (result case AddResult(:final id?, duplicate: false) when name != null) {
      await session.execute(RenameItem(id, name));
    }
    return result;
  }

  /// Adds a group without the review, with the default folder and start.
  ///
  /// [group] the group.
  /// [server] the chosen server's id, or null for the default one.
  ///
  /// Returns whether it was added; a group that no server takes, that is
  /// already there or that fails needs the review.
  Future<bool> sendWithDefaults(AddGroup group, {String? server}) async {
    final settings = ref.read(settingsProvider);
    final targets = ref.read(addTargetsProvider(neededFor(group)));
    final target =
        targets.where((profile) => profile.id == server).firstOrNull ??
        defaultTarget(targets, settings, group);
    if (target == null) return false;
    final folder = settings.destination == .lastUsed
        ? ref.read(folderHistoryProvider)[target.id]?.firstOrNull
        : null;
    try {
      final result = await send(
        group,
        target,
        AddChoices(destination: folder, start: settings.startRightAway),
      );
      return !result.duplicate;
    } on ClientFailure {
      return false;
    }
  }
}

/// Each group reviewed in turn, then sent to its server; a group no server
/// takes explains which program would.
class AddReview extends ConsumerStatefulWidget {
  /// Creates the review.
  ///
  /// [groups] the groups, in order.
  /// [server] the server chosen before the review, if any.
  /// [onBack] goes back to the input, if there is one.
  /// [onDone] closes the review once every group is handled.
  const new({
    required this.groups,
    required this.onDone,
    this.server,
    this.onBack,
    super.key,
  });

  /// The groups, in order.
  final List<AddGroup> groups;

  /// The server chosen before the review, if any.
  final String? server;

  /// Goes back to the input, if there is one.
  final VoidCallback? onBack;

  /// Closes the review once every group is handled.
  final VoidCallback onDone;

  @override
  ConsumerState<AddReview> createState() => _AddReviewState();
}

class _AddReviewState extends ConsumerState<AddReview> {
  late final List<_Draft> _drafts = [
    for (final group in widget.groups) _Draft(group, server: widget.server),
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

  Future<void> _add(ServerProfile server, LinkCheck? check) async {
    final draft = _draft;
    final messenger = ScaffoldMessenger.of(context);
    final strings = AppLocalizations.of(context);
    setState(() {
      _sending = true;
      _failure = null;
    });
    final checking = switch (draft.group) {
      final LinksGroup group when check != null => ref.read(
        linkCheckProvider((server.id, group)).notifier,
      ),
      _ => null,
    };
    checking?.keep();
    try {
      final choices = draft.choices(
        startDefault: ref.read(settingsProvider).startRightAway,
        check: check,
      );
      final result = await AddSender(ref)
          .send(draft.group, server, choices, name: draft.renamed);
      if (!mounted) return;
      if (result case AddResult(:final id?, duplicate: true)) {
        setState(() => draft.duplicate = (server, id));
      } else {
        // Links added without a start wait in the list for one.
        if (draft.group is LinksGroup && !choices.start) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(strings.addedNotStarted(draft.linkCount(check))),
            ),
          );
        }
        _next();
      }
    } on ClientFailure catch (failure) {
      checking?.release();
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final draft = _draft;
    final targets = ref.watch(addTargetsProvider(neededFor(draft.group)));
    final settings = ref.watch(settingsProvider);
    final server =
        targets.where((profile) => profile.id == draft.server).firstOrNull ??
        defaultTarget(targets, settings, draft.group);
    final check = switch ((draft.group, server)) {
      (final LinksGroup group, final server?) =>
        ref.watch(linkCheckProvider((server.id, group))).value,
      _ => null,
    };
    final many = _drafts.length > 1;
    final duplicate = draft.duplicate;
    final width = switch (draft.group) {
      TorrentGroup() || LinksGroup() => 1180.0,
      _ => 640.0,
    };
    final Widget body;
    final Widget actions;
    if (server == null) {
      body = _NoServer(group: draft.group);
      actions = const SizedBox.shrink();
    } else if (duplicate != null) {
      body = _Duplicate(
        draft: draft,
        server: duplicate.$1,
        id: duplicate.$2,
        onChanged: () => setState(() {}),
      );
      actions = _DuplicateActions(
        draft: draft,
        server: duplicate.$1,
        id: duplicate.$2,
        onDone: _next,
      );
    } else {
      body = _GroupForm(
        key: ObjectKey(draft),
        draft: draft,
        server: server,
        targets: targets,
        onChanged: () => setState(() {}),
      );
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
              onPressed: _sending || !draft.ready(check)
                  ? null
                  : () => unawaited(_add(server, check)),
              child: _sending
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : Text(switch (draft.group) {
                      LinksGroup() when next == null =>
                        draft.start ?? settings.startRightAway
                            ? strings.addLinksNow(draft.linkCount(check))
                            : strings.addLinksPaused(draft.linkCount(check)),
                      _ when next != null => strings.addAndNext(next),
                      _ => strings.add,
                    }, overflow: .ellipsis),
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        leading: widget.onBack == null
            ? null
            : IconButton(
                tooltip: strings.back,
                onPressed: widget.onBack,
                icon: const Icon(Symbols.arrow_back_rounded),
              ),
        automaticallyImplyLeading: false,
        titleSpacing: widget.onBack == null ? 16 : 0,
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
          constraints: BoxConstraints(maxWidth: width),
          child: Column(
            children: [
              if (many)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: _GroupTabs(
                    groups: [for (final draft in _drafts) draft.group],
                    index: _index,
                    handled: _handled,
                    onSelected: (index) => setState(() {
                      _index = index;
                      _failure = null;
                    }),
                  ),
                ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: motion(context, Motion.toggle * 2),
                  child: KeyedSubtree(
                    key: ValueKey((_index, server == null, duplicate)),
                    child: body,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: server == null
          ? null
          : SafeArea(
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: Column(
                      mainAxisSize: .min,
                      spacing: 8,
                      children: [
                        if (_failure case final failure?)
                          _FailureNote(failureText(strings, failure)),
                        // Beside a list, the buttons sit under the choices.
                        LayoutBuilder(
                          builder: (context, constraints) =>
                              constraints.maxWidth >= splitReviewWidth
                              ? Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: SizedBox(width: 364, child: actions),
                                )
                              : actions,
                        ),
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

/// The short name of a group's kind, as on its tab.
///
/// [strings] the texts of the user's language.
/// [group] the group.
String groupName(AppLocalizations strings, AddGroup group) => switch (group) {
  MagnetGroup() || TorrentGroup() => strings.groupTorrent,
  LinksGroup() => strings.groupLinks,
  ContainerGroup() => strings.groupContainer,
};

/// What a group is, in the case that follows a negation: "no server takes
/// .torrent files".
///
/// [strings] the texts of the user's language.
/// [group] the group.
String groupWhat(AppLocalizations strings, AddGroup group) => switch (group) {
  MagnetGroup() => strings.whatMagnet,
  TorrentGroup() => strings.whatTorrent,
  LinksGroup() => strings.whatLinks,
  ContainerGroup(:final type) => strings.whatFiles(type.name),
};

/// One group's choices while it is reviewed.
final class _Draft {
  new(this.group, {this.server}) {
    if (group case TorrentGroup(:final torrent)) {
      name.text = torrent.name;
    }
  }

  final AddGroup group;
  String? server;
  final name = TextEditingController();
  final folder = TextEditingController();
  final packageName = TextEditingController();
  final password = TextEditingController();
  bool? start;
  Set<String> labels = const {};
  Set<int> unwanted = const {};
  Set<Uri> skipped = const {};
  Map<ItemId, bool> picks = const {};
  Map<ItemId, String> packageNames = const {};
  bool hideOffline = false;
  TorrentPriority? priority;
  int? peerLimit;
  bool queueFirst = false;
  bool advanced = false;
  bool folderTouched = false;
  (ServerProfile, ItemId)? duplicate;
  Future<ItemDetails>? existing;
  bool showOnly = false;

  bool ready(LinkCheck? check) => switch (group) {
    TorrentGroup(:final torrent) => unwanted.length < torrent.files.length,
    LinksGroup() => linkCount(check) > 0,
    _ => true,
  };

  // Before a check finds its first link, the group's own links stand in.
  int linkCount(LinkCheck? check) => switch (group) {
    LinksGroup(:final links) when check == null =>
      links.length - skipped.length,
    LinksGroup(:final links) when check!.running && check.links.isEmpty =>
      links.length,
    LinksGroup() => check!.links.where(picked).length,
    _ => 0,
  };

  String? get renamed {
    final value = name.text.trim();
    return switch (group) {
      TorrentGroup(:final torrent)
          when value.isNotEmpty && value != torrent.name =>
        value,
      _ => null,
    };
  }

  AddChoices choices({bool startDefault = true, LinkCheck? check}) =>
      AddChoices(
        destination: _text(folder),
        start: start ?? startDefault,
        labels: labels,
        unwantedFiles: unwanted,
        packageName: _text(packageName),
        archivePassword: _text(password),
        skippedLinks: skipped,
        checkedLinks: check == null ? null : checkedLinks(check),
        priority: priority,
        peerLimit: peerLimit,
        queueFirst: queueFirst,
      );

  static String? _text(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  void dispose() {
    name.dispose();
    folder.dispose();
    packageName.dispose();
    password.dispose();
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

class _GroupTabs extends StatelessWidget {
  const new({
    required this.groups,
    required this.index,
    required this.handled,
    required this.onSelected,
  });

  final List<AddGroup> groups;
  final int index;
  final Set<int> handled;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: BorderRadius.circular(Radii.button),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            for (final (i, group) in groups.indexed)
              Expanded(
                child: GestureDetector(
                  onTap: () => onSelected(i),
                  child: AnimatedContainer(
                    duration: motion(context, Motion.toggle),
                    height: 38,
                    decoration: BoxDecoration(
                      color: i == index ? colors.surface : null,
                      borderRadius: BorderRadius.circular(Radii.field),
                    ),
                    child: Row(
                      mainAxisAlignment: .center,
                      spacing: 6,
                      children: [
                        Icon(_iconOf(group), size: 18),
                        Flexible(
                          child: Text(
                            groupName(strings, group),
                            overflow: .ellipsis,
                            style: text.labelLarge!.copyWith(
                              color: i == index ? colors.ink : colors.muted,
                            ),
                          ),
                        ),
                        if (group case LinksGroup(:final links))
                          Text(
                            '${links.length}',
                            style: text.labelMedium!.copyWith(
                              color: colors.muted,
                            ),
                          ),
                        if (handled.contains(i))
                          Icon(
                            Symbols.check_circle_rounded,
                            size: 16,
                            fill: 1,
                            color: colors.good,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _withProgram(AppLocalizations strings, ServerProfile profile) =>
    '${profile.name} (${programName(strings, profile.connection.kind)})';

IconData _iconOf(AddGroup group) => switch (group) {
  MagnetGroup() => Symbols.link_rounded,
  TorrentGroup() => Symbols.description_rounded,
  LinksGroup() => Symbols.cloud_download_rounded,
  ContainerGroup() => Symbols.inventory_2_rounded,
};

/// The width from which the review shows its choices beside the list.
const splitReviewWidth = 880.0;

class _GroupForm extends ConsumerStatefulWidget {
  const new({
    required this.draft,
    required this.server,
    required this.targets,
    required this.onChanged,
    super.key,
  });

  final _Draft draft;
  final ServerProfile server;
  final List<ServerProfile> targets;
  final VoidCallback onChanged;

  @override
  ConsumerState<_GroupForm> createState() => _GroupFormState();
}

class _GroupFormState extends ConsumerState<_GroupForm> {
  _Draft get _draft => widget.draft;

  @override
  void initState() {
    super.initState();
    _fillFolder();
  }

  @override
  void didUpdateWidget(_GroupForm old) {
    super.didUpdateWidget(old);
    if (old.server.id != widget.server.id) _fillFolder();
  }

  // The folder follows the server until the user types one.
  void _fillFolder() {
    if (_draft.folderTouched) return;
    final settings = ref.read(settingsProvider);
    _draft.folder.text = settings.destination == .lastUsed
        ? ref.read(folderHistoryProvider)[widget.server.id]?.firstOrNull ?? ''
        : '';
  }

  void _update(VoidCallback change) {
    setState(change);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final group = _draft.group;
    final server = widget.server;
    final info = ref.watch(sessionProvider(server.id).select((s) => s.info));
    final capabilities = addCapabilitiesOf(server, info);
    final startDefault = ref.watch(
      settingsProvider.select((s) => s.startRightAway),
    );
    final check = group is LinksGroup
        ? ref.watch(linkCheckProvider((server.id, group))).value
        : null;
    final head = <Widget>[
      _GroupHeader(group: group),
      if (group is TorrentGroup) ...[
        Overline(strings.saveAs),
        TextField(
          controller: _draft.name,
          onChanged: (_) => widget.onChanged(),
          decoration: const InputDecoration(
            suffixIcon: Icon(Symbols.edit_rounded),
          ),
        ),
      ],
    ];
    final settings = <Widget>[
      Overline(strings.serverOverline),
      _ServerTiles(
        targets: widget.targets,
        selected: server.id,
        onSelected: (id) => _update(() => _draft.server = id),
      ),
      Overline(strings.targetFolder),
      _FolderField(
        server: server,
        controller: _draft.folder,
        onChanged: () => _draft.folderTouched = true,
      ),
      if (group is LinksGroup) ...[
        Overline(strings.packageOverline),
        GroupCard(
          children: [
            // A check names each package it made, renamed in the list.
            if (check == null)
              _FieldRow(
                icon: Symbols.package_2_rounded,
                child: TextField(
                  controller: _draft.packageName,
                  decoration: _bare.copyWith(
                    labelText: strings.packageName,
                    hintText: strings.packageNameHint,
                  ),
                ),
              ),
            _FieldRow(
              icon: Symbols.key_rounded,
              child: TextField(
                controller: _draft.password,
                decoration: _bare.copyWith(
                  labelText: strings.archivePassword,
                  hintText: strings.archivePasswordHint,
                ),
              ),
            ),
          ],
        ),
      ],
      if (capabilities.contains(Capability.labels))
        _LabelsRow(
          server: server,
          labels: _draft.labels,
          onChanged: (labels) => _update(() => _draft.labels = labels),
        ),
    ];
    // On a phone the options follow the list of files.
    final options = <Widget>[
      if (group is MagnetGroup || group is TorrentGroup) ...[
        Overline(strings.priority),
        ChoiceTiles<TorrentPriority>(
          selected: _draft.priority ?? .normal,
          onSelected: (priority) => _update(() => _draft.priority = priority),
          choices: [
            Choice(
              value: .low,
              icon: Symbols.south_rounded,
              title: strings.priorityLow,
            ),
            Choice(
              value: .normal,
              icon: Symbols.remove_rounded,
              title: strings.priorityNormal,
            ),
            Choice(
              value: .high,
              icon: Symbols.north_rounded,
              title: strings.priorityHigh,
            ),
          ],
        ),
      ],
      SwitchListTile(
        contentPadding: const EdgeInsets.only(top: 8),
        title: Text(strings.startRightAway),
        subtitle: Text(strings.startRightAwayHint),
        value: _draft.start ?? startDefault,
        onChanged: (value) {
          _update(() => _draft.start = value);
          ref
              .read(settingsProvider.notifier)
              .update((s) => s.copyWith(startRightAway: value));
        },
      ),
      if (group is MagnetGroup || group is TorrentGroup) ...[
        ListTile(
          contentPadding: .zero,
          title: Text(strings.advanced),
          trailing: AnimatedRotation(
            duration: motion(context, Motion.toggle),
            turns: _draft.advanced ? 0.5 : 0,
            child: const Icon(Symbols.expand_more_rounded),
          ),
          onTap: () => setState(() => _draft.advanced = !_draft.advanced),
        ),
        MotionSize(
          duration: Motion.toggle,
          alignment: Alignment.topCenter,
          child: _draft.advanced
              ? GroupCard(
                  children: [
                    StepperRow(
                      icon: Symbols.groups_rounded,
                      title: strings.factPeerLimit,
                      subtitle: _draft.peerLimit == null
                          ? strings.serverDefaultOf(server.name)
                          : null,
                      stepper: NumberStepper(
                        value: _draft.peerLimit,
                        format: (value) => '$value',
                        step: 5,
                        min: 5,
                        onChanged: (value) =>
                            _update(() => _draft.peerLimit = value.toInt()),
                      ),
                    ),
                    SwitchListTile(
                      secondary: const Icon(Symbols.vertical_align_top_rounded),
                      title: Text(strings.queueFirst),
                      value: _draft.queueFirst,
                      onChanged: (value) =>
                          _update(() => _draft.queueFirst = value),
                    ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    ];
    final list = <Widget>[
      if (group case TorrentGroup(:final torrent))
        ..._files(
          context,
          torrent.files.length,
          (index) {
            final file = torrent.files[index];
            // Every path of a torrent with folders starts with its own.
            final parts = file.path.split('/').skip(1).toList();
            return _CheckRow(
              checked: !_draft.unwanted.contains(file.index),
              icon: fileIconOf(file.path),
              title: parts.lastOrNull ?? file.path,
              subtitle: [
                if (parts.length > 1)
                  parts.sublist(0, parts.length - 1).join('/'),
                Formats.of(context).bytes(file.sizeBytes),
              ].join(' · '),
              onChanged: (wanted) => _update(
                () => _draft.unwanted = wanted
                    ? (_draft.unwanted.toSet()..remove(file.index))
                    : {..._draft.unwanted, file.index},
              ),
            );
          },
          chosen: torrent.files.length - _draft.unwanted.length,
          onAll: () {
            _update(() => _draft.unwanted = const {});
          },
          title: strings.filesOverline,
        ),
      if ((group, check) case (final LinksGroup group, final check?))
        ..._checked(context, group, check)
      else if (group case LinksGroup(:final links))
        ..._files(
          context,
          links.length,
          (index) {
            final link = links[index];
            return _CheckRow(
              checked: !_draft.skipped.contains(link),
              icon: Symbols.link_rounded,
              title:
                  link.pathSegments.where((s) => s.isNotEmpty).lastOrNull ??
                  '$link',
              subtitle: link.host,
              onChanged: (wanted) => _update(
                () => _draft.skipped = wanted
                    ? (_draft.skipped.toSet()..remove(link))
                    : {..._draft.skipped, link},
              ),
            );
          },
          chosen: _draft.linkCount(null),
          onAll: () {
            _update(() => _draft.skipped = const {});
          },
          title: strings.linksOverline,
        ),
    ];
    const end = SliverToBoxAdapter(child: SizedBox(height: 16));
    return LayoutBuilder(
      builder: (context, constraints) {
        if (list.isEmpty || constraints.maxWidth < splitReviewWidth) {
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                sliver: SliverList.list(children: [...head, ...settings]),
              ),
              ...list,
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.list(children: options),
              ),
              end,
            ],
          );
        }
        // Wide windows keep the choices beside the long list of files.
        return Row(
          crossAxisAlignment: .start,
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    sliver: SliverList.list(children: head),
                  ),
                  ...list,
                  end,
                ],
              ),
            ),
            SizedBox(
              width: 380,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 4, 16, 16),
                children: [...settings, ...options],
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _checked(
    BuildContext context,
    LinksGroup group,
    LinkCheck check,
  ) {
    final strings = AppLocalizations.of(context);
    final formats = Formats.of(context);
    bool shown(HosterLink link) =>
        !(_draft.hideOffline && link.availability == .offline);
    final rows = [
      for (final package in check.found)
        if (package.links.any(shown)) ...[
          package,
          ...package.links.where(shown),
        ],
    ];
    final hasOffline = check.links.any((link) => link.availability == .offline);
    String subtitleOf(HosterLink link) => [
      ?link.host,
      switch (link.availability) {
        .offline => strings.linkGone,
        .unknown when !check.running => strings.linkCheckedLater,
        _ when (link.sizeBytes ?? 0) > 0 => formats.bytes(link.sizeBytes!),
        _ => null,
      },
    ].nonNulls.join(' · ');
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Overline(
                strings.linksOverline(
                  _draft.linkCount(check),
                  check.total(group.links.length),
                ),
              ),
              _CheckSummary(
                check: check,
                expected: group.links.length,
                onRemoveOffline: hasOffline && !_draft.hideOffline
                    ? () => _update(() => _draft.hideOffline = true)
                    : null,
              ),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, index) => switch (rows[index]) {
            final LinkGrabberPackage package => _CheckedPackage(
              package: package,
              name: _draft.packageNames[package.id] ?? package.name,
              links: package.links.where(shown).length,
              onRename: () async {
                final name = await askName(
                  context,
                  title: strings.renamePackage,
                  name: _draft.packageNames[package.id] ?? package.name,
                );
                if (name == null) return;
                _update(
                  () => _draft.packageNames = {
                    for (final MapEntry(:key, :value)
                        in _draft.packageNames.entries)
                      if (key != package.id) key: value,
                    if (name != package.name) package.id: name,
                  },
                );
              },
            ),
            final HosterLink link => SizedBox(
              height: 58,
              child: _CheckRow(
                checked: _draft.picked(link),
                icon: Symbols.link_rounded,
                title: link.name,
                subtitle: subtitleOf(link),
                trailing: _Availability(
                  availability: link.availability,
                  checking: check.running,
                ),
                onChanged: (wanted) => _update(
                  () => _draft.picks = {..._draft.picks, link.id: wanted},
                ),
              ),
            ),
            _ => const SizedBox.shrink(),
          },
        ),
      ),
    ];
  }

  // Lazy, so a torrent with thousands of files builds only what shows.
  List<Widget> _files(
    BuildContext context,
    int count,
    Widget Function(int index) row, {
    required int chosen,
    required VoidCallback onAll,
    required String Function(int chosen, int count) title,
  }) {
    final strings = AppLocalizations.of(context);
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(
          child: Overline(
            title(chosen, count),
            trailing: chosen < count
                ? TextButton(onPressed: onAll, child: Text(strings.selectAll))
                : null,
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverFixedExtentList.builder(
          itemExtent: 58,
          itemCount: count,
          itemBuilder: (context, index) => row(index),
        ),
      ),
    ];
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
    final formats = Formats.of(context);
    final (kicker, title) = switch (group) {
      MagnetGroup(:final link, :final name) => (
        strings.intakeMagnet,
        name ?? _hashOf(link) ?? '$link',
      ),
      TorrentGroup(:final torrent) => (
        strings.intakeTorrent,
        [
          formats.bytes(torrent.files.fold(0, (sum, f) => sum + f.sizeBytes)),
          strings.fileCount(torrent.files.length),
          if (torrent.isPrivate)
            strings.privateTorrent
          else
            strings.publicTorrent,
        ].join(' · '),
      ),
      LinksGroup(:final links, :final hosts) => (
        strings.hostingLinkCount(links.length),
        hosts.join(', '),
      ),
      ContainerGroup(:final file) => (
        strings.fileTypeContainer,
        '${file.name} · ${formats.bytes(file.bytes.length)}',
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

/// The servers that take a group, as tiles with their free space.
class _ServerTiles extends StatelessWidget {
  const new({
    required this.targets,
    required this.selected,
    required this.onSelected,
  });

  final List<ServerProfile> targets;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final perRow = constraints.maxWidth >= 480 ? 3 : 2;
      final width = (constraints.maxWidth - 8 * (perRow - 1)) / perRow;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final profile in targets)
            SizedBox(
              width: width,
              child: _ServerTile(
                profile: profile,
                selected: profile.id == selected,
                onTap: () => onSelected(profile.id),
              ),
            ),
        ],
      );
    },
  );
}

class _ServerTile extends ConsumerWidget {
  const new({
    required this.profile,
    required this.selected,
    required this.onTap,
  });

  final ServerProfile profile;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final detail = serverDetail(context, ref, profile);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.accentSoft : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.tile),
          side: BorderSide(
            color: selected ? colors.accent : colors.line,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Column(
              spacing: 4,
              children: [
                Monogram(profile, size: 24),
                Text(
                  profile.name,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: text.titleSmall!.copyWith(
                    color: selected ? colors.accentText : colors.ink,
                  ),
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A server's free space, or how its connection stands while it has none.
///
/// [context] a context with the app's texts.
/// [ref] the reference of a building widget.
/// [profile] the server.
String serverDetail(
  BuildContext context,
  WidgetRef ref,
  ServerProfile profile,
) {
  final strings = AppLocalizations.of(context);
  final (phase, free) = ref.watch(
    sessionProvider(profile.id).select((s) => (s.phase, s.stats.freeBytes)),
  );
  if (free != null) return strings.freeSpace(Formats.of(context).bytes(free));
  return switch (phase) {
    .connected => strings.statusConnected,
    .connecting => strings.statusConnecting,
    _ => strings.statusRetrying,
  };
}

// The free space of a folder on a server, by server id and path.
final FutureProviderFamily<int?, (String, String)> _folderSpace = FutureProvider
    .autoDispose
    .family((ref, key) async {
      final (server, path) = key;
      if (ref.read(sessionProvider(server).notifier).client
          case final FreeSpaceSource source) {
        try {
          return await source.freeSpaceAt(path);
        } on ClientFailure {
          return null;
        }
      }
      return null;
    });

class _FolderField extends ConsumerStatefulWidget {
  const new({
    required this.server,
    required this.controller,
    required this.onChanged,
  });

  final ServerProfile server;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  ConsumerState<_FolderField> createState() => _FolderFieldState();
}

class _FolderFieldState extends ConsumerState<_FolderField> {
  // The space follows the typed path once typing pauses, so a path asks the
  // server once and not at every key.
  static const _pause = Duration(milliseconds: 600);

  late String _path = widget.controller.text.trim();
  Timer? _typing;

  // Another server fills in its own folder, which no typing reports.
  @override
  void didUpdateWidget(_FolderField old) {
    super.didUpdateWidget(old);
    if (old.server.id == widget.server.id) return;
    _typing?.cancel();
    _path = widget.controller.text.trim();
  }

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  void _typed() {
    widget.onChanged();
    _typing?.cancel();
    _typing = Timer(_pause, () {
      if (mounted) setState(() => _path = widget.controller.text.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final server = widget.server;
    final controller = widget.controller;
    final history = ref.watch(
      folderHistoryProvider.select((all) => all[server.id] ?? const []),
    );
    final items = ref.watch(sessionProvider(server.id).select((s) => s.items));
    final suggestions = folderSuggestions(history, items.values);
    final serverFree = ref.watch(
      sessionProvider(server.id).select((s) => s.stats.freeBytes),
    );
    final free = _path.isEmpty
        ? serverFree
        : ref.watch(_folderSpace((server.id, _path))).value;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        TextField(
          controller: controller,
          onChanged: (_) => _typed(),
          style: PeercatTypography.mono.copyWith(
            color: colors.ink,
            fontSize: 14,
          ),
          decoration: InputDecoration(
            prefixIcon: const Icon(Symbols.folder_rounded),
            hintText: strings.serverDefaultFolder,
            suffixText: free == null
                ? null
                : strings.freeSpace(Formats.of(context).bytes(free)),
            suffixStyle: text.labelMedium!.copyWith(color: colors.goodText),
          ),
        ),
        if (suggestions.isNotEmpty)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: .horizontal,
              children: [
                for (final (path, count) in suggestions.take(12))
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      avatar: Icon(
                        history.contains(path)
                            ? Symbols.history_rounded
                            : Symbols.folder_rounded,
                      ),
                      tooltip: path,
                      label: Text(
                        count > 1 ? '${_leaf(path)}  $count×' : _leaf(path),
                      ),
                      onPressed: () {
                        controller.text = path;
                        widget.onChanged();
                        setState(() => _path = path);
                      },
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  static String _leaf(String path) {
    final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
    return parts.lastOrNull ?? path;
  }
}

class _LabelsRow extends ConsumerStatefulWidget {
  const new({
    required this.server,
    required this.labels,
    required this.onChanged,
  });

  final ServerProfile server;
  final Set<String> labels;
  final ValueChanged<Set<String>> onChanged;

  @override
  ConsumerState<_LabelsRow> createState() => _LabelsRowState();
}

class _LabelsRowState extends ConsumerState<_LabelsRow> {
  final _controller = TextEditingController();
  var _typing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _add(String value) {
    final label = value.trim();
    setState(() {
      _controller.clear();
      _typing = false;
    });
    if (label.isNotEmpty) widget.onChanged({...widget.labels, label});
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final items = ref.watch(
      sessionProvider(widget.server.id).select((s) => s.items),
    );
    final counts = <String, int>{};
    for (final item in items.values) {
      for (final label in item.labels) {
        counts[label] = (counts[label] ?? 0) + 1;
      }
    }
    final known =
        counts.keys.where((label) => !widget.labels.contains(label)).toList()
          ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Overline(strings.factLabels),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: .center,
          children: [
            for (final label in widget.labels)
              InputChip(
                selected: true,
                showCheckmark: false,
                label: Text(label),
                onDeleted: () =>
                    widget.onChanged(widget.labels.toSet()..remove(label)),
              ),
            if (!_typing)
              ActionChip(
                avatar: const Icon(Symbols.add_rounded),
                label: Text(strings.labelsAdd),
                onPressed: () => setState(() => _typing = true),
              ),
          ],
        ),
        if (_typing) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            autofocus: true,
            onSubmitted: _add,
            decoration: InputDecoration(
              prefixIcon: const Icon(Symbols.sell_rounded),
              hintText: strings.labelHint,
            ),
          ),
          if (known.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final label in known.take(6))
                    ActionChip(
                      label: Text('$label  ${counts[label]}×'),
                      onPressed: () => _add(label),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

// Fields inside a card take the card's frame instead of their own.
const _bare = InputDecoration(
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  filled: false,
  floatingLabelBehavior: FloatingLabelBehavior.always,
);

class _FieldRow extends StatelessWidget {
  const new({required this.icon, required this.child});

  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
    child: Row(
      spacing: 12,
      children: [
        Icon(icon, color: PeercatColors.of(context).muted),
        Expanded(child: child),
      ],
    ),
  );
}

class _CheckRow extends StatelessWidget {
  const new({
    required this.checked,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onChanged,
    this.trailing,
  });

  final bool checked;
  final IconData icon;
  final String title;
  final String subtitle;
  final ValueChanged<bool> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => onChanged(!checked),
      borderRadius: BorderRadius.circular(Radii.field),
      child: Row(
        spacing: 10,
        children: [
          Checkbox(value: checked, onChanged: (value) => onChanged(value!)),
          Icon(icon, size: 20, color: colors.muted),
          Expanded(
            child: Column(
              mainAxisAlignment: .center,
              crossAxisAlignment: .start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: text.bodyMedium!.copyWith(
                    color: checked ? colors.ink : colors.muted,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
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

/// The server already has the torrent; offers the trackers the added link
/// brings instead of an error.
class _Duplicate extends ConsumerStatefulWidget {
  const new({
    required this.draft,
    required this.server,
    required this.id,
    required this.onChanged,
  });

  final _Draft draft;
  final ServerProfile server;
  final ItemId id;
  final VoidCallback onChanged;

  @override
  ConsumerState<_Duplicate> createState() => _DuplicateState();
}

class _DuplicateState extends ConsumerState<_Duplicate> {
  @override
  void initState() {
    super.initState();
    widget.draft.existing ??= ref
        .read(sessionProvider(widget.server.id).notifier)
        .details(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final hash = widget.id.nativeId;
    return FutureBuilder(
      future: widget.draft.existing,
      builder: (context, snapshot) {
        final trackers = _trackersOf(widget.draft, snapshot.data);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(Radii.tile),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  spacing: 12,
                  crossAxisAlignment: .start,
                  children: [
                    Icon(Symbols.file_copy_rounded, color: colors.accentText),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: .start,
                        spacing: 2,
                        children: [
                          Text(
                            strings.duplicateTitle(widget.server.name),
                            style: text.titleSmall!.copyWith(
                              color: colors.accentText,
                            ),
                          ),
                          Text(
                            strings.duplicateBody(
                              hash.length > 16
                                  ? '${hash.substring(0, 8)}…'
                                        '${hash.substring(hash.length - 6)}'
                                  : hash,
                            ),
                            style: text.bodySmall!.copyWith(
                              color: colors.accentText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            GroupCard(children: [ItemRow(widget.id)]),
            if (snapshot.hasData && trackers.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: _Note(strings.noNewTrackers),
              ),
            if (trackers.isNotEmpty) ...[
              Overline(strings.newTrackersOverline),
              GroupCard(
                children: [
                  for (final url in trackers)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        spacing: 12,
                        children: [
                          Icon(Symbols.add_circle_rounded, color: colors.muted),
                          Expanded(
                            child: Text(
                              url,
                              style: PeercatTypography.mono.copyWith(
                                color: colors.ink,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              ChoiceTiles(
                selected: widget.draft.showOnly,
                onSelected: (showOnly) {
                  widget.draft.showOnly = showOnly;
                  widget.onChanged();
                },
                choices: [
                  Choice(
                    value: false,
                    icon: Symbols.playlist_add_rounded,
                    title: strings.addTrackersChoice(trackers.length),
                    subtitle: strings.addTrackersHint,
                  ),
                  Choice(
                    value: true,
                    icon: Symbols.visibility_rounded,
                    title: strings.justShow,
                    subtitle: strings.justShowHint,
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

List<String> _trackersOf(_Draft draft, ItemDetails? details) =>
    details is TorrentDetails
    ? newTrackers(draft.group, [
        for (final tracker in details.trackers) tracker.announce,
      ])
    : const [];

class _DuplicateActions extends ConsumerWidget {
  const new({
    required this.draft,
    required this.server,
    required this.id,
    required this.onDone,
  });

  final _Draft draft;
  final ServerProfile server;
  final ItemId id;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    return FutureBuilder(
      future: draft.existing,
      builder: (context, snapshot) {
        final trackers = _trackersOf(draft, snapshot.data);
        final adds = trackers.isNotEmpty && !draft.showOnly;
        return Row(
          spacing: 8,
          children: [
            OutlinedButton(onPressed: onDone, child: Text(strings.cancel)),
            Expanded(
              child: FilledButton(
                onPressed: () {
                  final navigator = Navigator.of(context, rootNavigator: true);
                  if (adds) {
                    unawaited(
                      ref
                          .read(sessionProvider(server.id).notifier)
                          .execute(AddTrackers(id, trackers)),
                    );
                  }
                  // Closing the review pops the top route, which the details
                  // would be if they were pushed first.
                  onDone();
                  if (!adds) {
                    navigator.push(
                      MaterialPageRoute<void>(
                        builder: (_) => DetailsPage(id: id),
                      ),
                    );
                  }
                },
                child: Text(
                  adds ? strings.addTrackersButton : strings.justShow,
                ),
              ),
            ),
          ],
        );
      },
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
      MagnetGroup() || TorrentGroup() => strings.noServerTorrents,
      ContainerGroup(type: .nzb) => strings.noServerNzb,
      _ => strings.noServerLinks,
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      children: [
        if (group case TorrentGroup(:final file) || ContainerGroup(:final file))
          GroupCard(
            children: [
              ListTile(
                leading: const Icon(Symbols.draft_rounded),
                title: Text(file.name),
                subtitle: Text(Formats.of(context).bytes(file.bytes.length)),
              ),
            ],
          ),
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

/// Asks which server a file or link from the system goes to, with the
/// servers that cannot take it shown and why.
///
/// [context] a context under the app's navigator.
/// [group] the group to send.
///
/// Returns the chosen server's id, or null when the user cancels.
Future<String?> chooseTarget(BuildContext context, AddGroup group) =>
    showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _TargetChooser(group: group),
    );

class _TargetChooser extends ConsumerStatefulWidget {
  const new({required this.group});

  final AddGroup group;

  @override
  ConsumerState<_TargetChooser> createState() => _TargetChooserState();
}

class _TargetChooserState extends ConsumerState<_TargetChooser> {
  String? _selected;
  var _always = false;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final group = widget.group;
    final profiles = ref.watch(profilesProvider);
    final targets = ref.watch(addTargetsProvider(neededFor(group)));
    final selected =
        _selected ??
        defaultTarget(targets, ref.watch(settingsProvider), group)?.id;
    final (title, always) = switch (group) {
      MagnetGroup() => (strings.addLinkTitle, strings.alwaysSendMagnet),
      TorrentGroup() => (strings.addFileTitle, strings.alwaysSendTorrent),
      LinksGroup() => (strings.addLinkTitle, strings.alwaysSendLinks),
      ContainerGroup(:final type) => (
        strings.addFileTitle,
        strings.alwaysSendFiles(type.name),
      ),
    };
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Text(title, style: text.headlineSmall),
            const SizedBox(height: 12),
            _GroupHeader(group: group),
            Overline(strings.sendToServer),
            Column(
              spacing: 8,
              children: [
                for (final profile in profiles)
                  _TargetRow(
                    profile: profile,
                    refused: targets.contains(profile)
                        ? null
                        : strings.refusedBy(
                            programName(strings, profile.connection.kind),
                            groupWhat(strings, group),
                          ),
                    selected: profile.id == selected,
                    onTap: () => setState(() => _selected = profile.id),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(always),
              subtitle: Text(
                strings.alwaysSendHint,
                style: text.bodySmall!.copyWith(color: colors.muted),
              ),
              value: _always,
              onChanged: (value) => setState(() => _always = value),
            ),
            const SizedBox(height: 12),
            Row(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(strings.cancel),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: selected == null
                        ? null
                        : () {
                            if (_always) {
                              ref
                                  .read(settingsProvider.notifier)
                                  .update(
                                    (s) => s.copyWith(
                                      defaultServers: {
                                        ...s.defaultServers,
                                        group.kind: selected,
                                      },
                                    ),
                                  );
                            }
                            Navigator.pop(context, selected);
                          },
                    child: Text(strings.nextReview),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TargetRow extends ConsumerWidget {
  const new({
    required this.profile,
    required this.refused,
    required this.selected,
    required this.onTap,
  });

  final ServerProfile profile;
  final String? refused;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final refused = this.refused;
    final detail = refused ?? serverDetail(context, ref, profile);
    return Opacity(
      opacity: refused == null ? 1 : 0.55,
      child: Material(
        color: selected ? colors.accentSoft : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.tile),
          side: BorderSide(color: selected ? colors.accent : colors.line),
        ),
        clipBehavior: .antiAlias,
        child: InkWell(
          onTap: refused == null ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              spacing: 12,
              children: [
                Monogram(profile, size: 24),
                Expanded(
                  child: Column(
                    crossAxisAlignment: .start,
                    children: [
                      Text(profile.name, style: text.titleSmall),
                      Text(
                        detail,
                        style: text.bodySmall!.copyWith(color: colors.muted),
                      ),
                    ],
                  ),
                ),
                Icon(
                  refused != null
                      ? Symbols.block_rounded
                      : selected
                      ? Symbols.check_circle_rounded
                      : Symbols.radio_button_unchecked_rounded,
                  fill: selected ? 1 : 0,
                  color: selected ? colors.accent : colors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
