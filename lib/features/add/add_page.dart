import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/add/add_review.dart';
import 'package:peercat/features/add/qr_scan.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/mobile/qr_scanner.dart';

/// What the system handed over, ready for the review.
final class const AddIntake({
  /// The groups to review.
  required final List<AddGroup> groups,

  /// The server already chosen for them, if any.
  final String? server,
}) {
  /// Creates the intake.
  this;
}

final List<String> _pickable = [
  'torrent',
  'txt',
  for (final type in ContainerType.values) type.name,
];

/// Lets the user choose files to add.
///
/// [extensions] the extensions offered, every one Peercat adds by default.
Future<List<PickedFile>> pickFiles({List<String>? extensions}) async {
  // Android filters by MIME type, and it knows no type for most of these.
  final android = defaultTargetPlatform == .android;
  final files = await FilePicker.pickFiles(
    type: android ? FileType.any : FileType.custom,
    allowedExtensions: android ? null : extensions ?? _pickable,
  );
  return [
    for (final file in files)
      PickedFile(name: file.name, bytes: await file.readAsBytes()),
  ];
}

/// The one entry for adding: a field that takes a magnet link, a hash,
/// file-host links or a whole message, plus files; it recognises the groups
/// and sends each to the server that takes it.
class AddPage extends ConsumerStatefulWidget {
  /// Creates the page.
  ///
  /// [intake] what the system handed over, reviewed at once.
  /// [text] text to start the field with.
  const new({this.intake, this.text = '', super.key});

  /// What the system handed over, reviewed at once.
  final AddIntake? intake;

  /// Text to start the field with.
  final String text;

  @override
  ConsumerState<AddPage> createState() => _AddPageState();
}

enum _Source { paste, scan, file, list }

class _AddPageState extends ConsumerState<AddPage> {
  final _text = TextEditingController();
  final _files = <PickedFile>[];
  List<AddGroup> _fileGroups = const [];
  List<AddGroup> _groups = const [];
  late List<AddGroup>? _reviewing = widget.intake?.groups;

  @override
  void initState() {
    super.initState();
    _text
      ..text = widget.text
      ..addListener(_parse);
    _groups = parseText(widget.text);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _parse() =>
      setState(() => _groups = [...parseText(_text.text), ..._fileGroups]);

  // Files are read once as they change, not at every key typed.
  void _filesChanged() {
    _fileGroups = parseFiles(_files);
    _parse();
  }

  Future<void> _paste() async =>
      _append((await Clipboard.getData(Clipboard.kTextPlain))?.text);

  Future<void> _scan() async => _append(await scanQr(context, ref));

  void _append(String? text) {
    if (text == null || text.isEmpty) return;
    _text.text = _text.text.isEmpty ? text : '${_text.text}\n$text';
  }

  Future<void> _pick({List<String>? extensions}) async {
    final files = await pickFiles(extensions: extensions);
    if (files.isEmpty) return;
    _files.addAll(files);
    _filesChanged();
  }

  void _close() => context.canPop() ? context.pop() : context.go('/');

  @override
  Widget build(BuildContext context) {
    final reviewing = _reviewing;
    if (reviewing != null) {
      final intake = widget.intake;
      return AddReview(
        groups: reviewing,
        server: intake?.server,
        onBack: intake == null ? () => setState(() => _reviewing = null) : null,
        onDone: _close,
      );
    }
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final rightAway = ref.watch(settingsProvider.select((s) => s.addRightAway));
    final groups = _groups;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: strings.close,
          onPressed: _close,
          icon: const Icon(Symbols.close_rounded),
        ),
        title: Text(strings.navAdd),
        actions: [
          TextButton.icon(
            onPressed: () => unawaited(_paste()),
            icon: const Icon(Symbols.content_paste_rounded),
            label: Text(strings.pasteLinks),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              TextField(
                controller: _text,
                autofocus: true,
                minLines: 5,
                maxLines: 9,
                keyboardType: .multiline,
                style: PeercatTypography.mono.copyWith(
                  color: colors.ink,
                  fontSize: 13,
                ),
                decoration: InputDecoration(hintText: strings.addHint),
              ),
              MotionSize(
                duration: Motion.toggle * 2,
                alignment: Alignment.topCenter,
                child: groups.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          Overline(strings.recognised),
                          GroupCard(
                            children: [
                              for (final group in _summaries(groups))
                                _GroupSummary(groups: group),
                            ],
                          ),
                        ],
                      ),
              ),
              if (_files.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final file in _files)
                        InputChip(
                          avatar: const Icon(Symbols.draft_rounded),
                          label: Text(file.name),
                          onDeleted: () {
                            _files.remove(file);
                            _filesChanged();
                          },
                        ),
                    ],
                  ),
                ),
              Overline(strings.otherSources),
              ChoiceTiles<_Source>(
                selected: null,
                onSelected: (source) => unawaited(switch (source) {
                  .paste => _paste(),
                  .scan => _scan(),
                  .file => _pick(),
                  .list => _pick(extensions: const ['txt']),
                }),
                choices: [
                  Choice(
                    value: .paste,
                    icon: Symbols.content_paste_rounded,
                    title: strings.pasteLinks,
                    subtitle: strings.pasteHint,
                  ),
                  if (ref.watch(qrScannerProvider) != null)
                    Choice(
                      value: .scan,
                      icon: Symbols.qr_code_scanner_rounded,
                      title: strings.qrSource,
                      subtitle: strings.qrSourceHint,
                    ),
                  Choice(
                    value: .file,
                    icon: Symbols.upload_file_rounded,
                    title: strings.addFile,
                    subtitle: strings.addFileHint,
                  ),
                  Choice(
                    value: .list,
                    icon: Symbols.list_alt_rounded,
                    title: strings.textList,
                    subtitle: strings.textListHint,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Symbols.bolt_rounded),
                title: Text(strings.addRightAway),
                subtitle: Text(strings.addRightAwayHint),
                value: rightAway,
                onChanged: (value) => ref
                    .read(settingsProvider.notifier)
                    .update((s) => s.copyWith(addRightAway: value)),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: groups.isEmpty
                      ? null
                      : rightAway
                      ? () => unawaited(_addRightAway(groups))
                      : () => setState(() => _reviewing = groups),
                  child: Text(
                    rightAway
                        ? strings.addGroups(groups.length)
                        : strings.reviewGroups(groups.length),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Groups that cannot go without the review stay for it.
  Future<void> _addRightAway(List<AddGroup> groups) async {
    final messenger = ScaffoldMessenger.of(context);
    final strings = AppLocalizations.of(context);
    final sender = AddSender(ref);
    final left = <AddGroup>[];
    for (final group in groups) {
      if (!await sender.sendWithDefaults(group)) left.add(group);
    }
    if (!mounted) return;
    final added = groups.length - left.length;
    if (added > 0) {
      messenger.showSnackBar(
        SnackBar(content: Text(strings.addedCount(added))),
      );
    }
    if (left.isEmpty) {
      _close();
    } else {
      setState(() => _reviewing = left);
    }
  }

  // Magnet links count together on the summary; each is still sent alone.
  static List<List<AddGroup>> _summaries(List<AddGroup> groups) {
    final magnets = groups.whereType<MagnetGroup>().toList();
    return [
      if (magnets.isNotEmpty) magnets,
      for (final group in groups)
        if (group is! MagnetGroup) [group],
    ];
  }
}

class _GroupSummary extends ConsumerWidget {
  const new({required this.groups});

  final List<AddGroup> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final first = groups.first;
    final (icon, title, detail) = switch (first) {
      MagnetGroup() => (
        Symbols.link_rounded,
        strings.magnetCount(groups.length),
        [for (final group in groups.cast<MagnetGroup>()) ?group.name]
            .join(', '),
      ),
      TorrentGroup(:final file, :final torrent) => (
        Symbols.description_rounded,
        file.name,
        torrent.name,
      ),
      LinksGroup(:final links, :final hosts) => (
        Symbols.cloud_download_rounded,
        strings.hostingLinkCount(links.length),
        hosts.join(', '),
      ),
      ContainerGroup(:final file) => (
        Symbols.inventory_2_rounded,
        file.name,
        strings.fileTypeContainer,
      ),
    };
    final server = AddSender.defaultServer(ref, first);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        spacing: 12,
        children: [
          Icon(icon, color: colors.accent),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(title, style: text.titleSmall),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: 3,
                    overflow: .ellipsis,
                    style: text.bodySmall!.copyWith(color: colors.muted),
                  ),
              ],
            ),
          ),
          if (server != null)
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: colors.line),
                borderRadius: BorderRadius.circular(Radii.smallChip),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  mainAxisSize: .min,
                  spacing: 6,
                  children: [
                    Monogram(server),
                    Text(server.name, style: text.labelLarge),
                  ],
                ),
              ),
            )
          else
            Icon(Symbols.block_rounded, color: colors.muted),
        ],
      ),
    );
  }
}

/// The groups of what the system handed over, with files read.
///
/// [items] links and files from the system.
Future<List<AddGroup>> groupsOfIntake(List<IntakeItem> items) async {
  final groups = <AddGroup>[];
  for (final item in items) {
    switch (item) {
      case MagnetLink(:final uri):
        groups.add(MagnetGroup(uri));
      case SharedText(:final text):
        groups.addAll(parseText(text));
      case TorrentFile(:final path) || ContainerFile(:final path):
        try {
          final bytes = await File(path).readAsBytes();
          groups.addAll(
            parseFiles([PickedFile(name: p.basename(path), bytes: bytes)]),
          );
        } on FileSystemException {
          // A file gone before it was read has nothing left to add.
        }
    }
  }
  return groups;
}
