import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/local_paths.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Where this computer finds each server's folders, so that files on a NAS
/// open too, with whether each folder is reachable.
class PathMappingSettings extends ConsumerWidget {
  /// Creates the part.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final servers = ref.watch(profilesProvider);
    final header = text.labelMedium!.copyWith(color: colors.ink2);
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Overline(strings.pathMappings),
        GroupCard(
          children: [
            ColoredBox(
              color: colors.sunk,
              child: _Row(
                server: Text(strings.columnServer, style: header),
                remote: Text(strings.onServer, style: header),
                local: Text(strings.onThisComputer, style: header),
                check: Text(strings.mappingCheck, style: header),
              ),
            ),
            for (final server in servers)
              if (server.pathMappings.isEmpty)
                _Row(
                  server: _Server(server),
                  remote: const Text('—'),
                  local: const Text('—'),
                  check: _Check(runsHere(server) ? .sameDisk : .notApplicable),
                )
              else
                for (final (index, mapping) in server.pathMappings.indexed)
                  _Row(
                    server: _Server(server),
                    remote: _Path(mapping.remote),
                    local: _Path(mapping.local),
                    check: _Reachable(mapping.local),
                    onTap: () => unawaited(
                      editMapping(context, ref, server: server, index: index),
                    ),
                  ),
            if (servers.isNotEmpty)
              ListTile(
                leading: Icon(Symbols.add_rounded, color: colors.accentText),
                title: Text(
                  strings.addMapping,
                  style: TextStyle(color: colors.accentText),
                ),
                onTap: () => unawaited(editMapping(context, ref)),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Row(
            crossAxisAlignment: .start,
            spacing: 8,
            children: [
              Icon(Symbols.info_rounded, size: 16, color: colors.ink2),
              Expanded(
                child: Text(
                  strings.pathMappingsNote,
                  style: text.bodySmall!.copyWith(color: colors.ink2),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Adds a mapping, or changes or removes one of a server's.
///
/// [context] a context under the app's navigator.
/// [ref] reads and changes the profiles.
/// [server] the server whose mapping changes, or null to add one.
/// [index] the place of the mapping that changes in the server's list.
Future<void> editMapping(
  BuildContext context,
  WidgetRef ref, {
  ServerProfile? server,
  int? index,
}) async {
  final result = await showDialog<_Edit>(
    context: context,
    builder: (_) => _MappingDialog(
      server: server,
      mapping: server != null && index != null
          ? server.pathMappings[index]
          : null,
    ),
  );
  if (result == null) return;
  final profiles = ref.read(profilesProvider.notifier);
  final all = ref.read(profilesProvider);
  // Moving a mapping to another server takes it from the first one.
  if (server != null && index != null) {
    final old = all.firstWhere((profile) => profile.id == server.id);
    profiles.save(
      old.copyWith(pathMappings: [...old.pathMappings]..removeAt(index)),
    );
  }
  final mapping = result.mapping;
  if (mapping == null) return;
  final target = ref
      .read(profilesProvider)
      .firstWhere((profile) => profile.id == result.serverId);
  final mappings = [...target.pathMappings];
  if (server?.id == result.serverId && index != null) {
    mappings.insert(index, mapping);
  } else {
    mappings.add(mapping);
  }
  profiles.save(target.copyWith(pathMappings: mappings));
}

class _Row extends StatelessWidget {
  const new({
    required this.server,
    required this.remote,
    required this.local,
    required this.check,
    this.onTap,
  });

  final Widget server;
  final Widget remote;
  final Widget local;
  final Widget check;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        spacing: 12,
        children: [
          Expanded(flex: 3, child: server),
          Expanded(flex: 4, child: remote),
          Expanded(flex: 4, child: local),
          Expanded(flex: 3, child: check),
        ],
      ),
    ),
  );
}

class _Server extends StatelessWidget {
  const new(this.server);

  final ServerProfile server;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Monogram(server),
      Flexible(child: Text(server.name, maxLines: 1, overflow: .ellipsis)),
    ],
  );
}

class _Path extends StatelessWidget {
  const new(this.path);

  final String path;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: path,
    child: Text(
      path,
      maxLines: 1,
      overflow: .ellipsis,
      style: PeercatTypography.mono.copyWith(fontSize: 12.5),
    ),
  );
}

enum _State { available, unavailable, sameDisk, notApplicable }

class _Check extends StatelessWidget {
  const new(this.state, {super.key});

  final _State state;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final (icon, label, color) = switch (state) {
      .available => (
        Symbols.check_circle_rounded,
        strings.mappingAvailable,
        colors.good,
      ),
      .sameDisk => (
        Symbols.check_circle_rounded,
        strings.mappingSameDisk,
        colors.good,
      ),
      .unavailable => (
        Symbols.error_rounded,
        strings.mappingUnavailable,
        colors.badText,
      ),
      .notApplicable => (
        Symbols.do_not_disturb_on_rounded,
        strings.mappingNotApplicable,
        colors.muted,
      ),
    };
    return Row(
      spacing: 6,
      children: [
        Icon(icon, size: 16, fill: 1, color: color),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: .ellipsis,
            style: Theme.of(context).textTheme.bodySmall!.copyWith(
              color: color,
              fontWeight: state == .notApplicable ? null : FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

// Whether this computer reaches a folder, checked once when shown; a share
// that does not answer takes its time without holding up the page.
// ignore_for_file: avoid_slow_async_io
class _Reachable extends StatefulWidget {
  const new(this.path);

  final String path;

  @override
  State<_Reachable> createState() => _ReachableState();
}

class _ReachableState extends State<_Reachable> {
  late Future<bool> _exists = Directory(widget.path).exists();

  @override
  void didUpdateWidget(_Reachable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _exists = Directory(widget.path).exists();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _exists,
    builder: (context, snapshot) => AnimatedSwitcher(
      duration: const Duration(milliseconds: 150),
      child: switch (snapshot.data) {
        null => const Text('…', key: ValueKey('checking')),
        final exists => _Check(
          key: ValueKey(exists),
          exists ? .available : .unavailable,
        ),
      },
    ),
  );
}

/// What the dialog decided: the mapping for a server, or none to remove it.
typedef _Edit = ({String serverId, PathMapping? mapping});

class _MappingDialog extends ConsumerStatefulWidget {
  const new({required this.server, required this.mapping});

  final ServerProfile? server;
  final PathMapping? mapping;

  @override
  ConsumerState<_MappingDialog> createState() => _MappingDialogState();
}

class _MappingDialogState extends ConsumerState<_MappingDialog> {
  late String? _serverId =
      widget.server?.id ?? ref.read(profilesProvider).firstOrNull?.id;
  late final _remote = TextEditingController(text: widget.mapping?.remote);
  late final _local = TextEditingController(text: widget.mapping?.local);

  @override
  void dispose() {
    _remote.dispose();
    _local.dispose();
    super.dispose();
  }

  bool get _complete =>
      _serverId != null &&
      _remote.text.trim().isNotEmpty &&
      _local.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final servers = ref.watch(profilesProvider);
    final folders = _serverId == null
        ? const <String>{}
        : {
            for (final item
                in ref.watch(sessionProvider(_serverId!)).items.values)
              ?item.savePath,
          };
    return AlertDialog(
      title: Text(
        widget.mapping == null ? strings.addMapping : strings.editMapping,
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 14,
          children: [
            if (servers.length > 1)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final server in servers)
                    ChoiceChip(
                      avatar: Monogram(server),
                      label: Text(server.name),
                      selected: _serverId == server.id,
                      onSelected: (_) => setState(() => _serverId = server.id),
                    ),
                ],
              ),
            TextField(
              controller: _remote,
              style: PeercatTypography.mono,
              decoration: InputDecoration(
                labelText: strings.mappingRemote,
                hintText: '/mnt/data/downloads',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (folders.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final folder in folders.take(4))
                    ActionChip(
                      label: Text(folder, style: PeercatTypography.mono),
                      onPressed: () => setState(() => _remote.text = folder),
                    ),
                ],
              ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: TextField(
                    controller: _local,
                    style: PeercatTypography.mono,
                    decoration: InputDecoration(
                      labelText: strings.mappingLocal,
                      hintText: Platform.isWindows
                          ? r'\\NAS\downloads'
                          : '/mnt/nas',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => unawaited(_choose()),
                  icon: const Icon(Symbols.folder_open_rounded),
                  label: Text(strings.choose),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        if (widget.mapping != null)
          TextButton(
            onPressed: () => Navigator.pop<_Edit>(context, (
              serverId: widget.server!.id,
              mapping: null,
            )),
            child: Text(strings.remove),
          ),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: _complete
              ? () => Navigator.pop<_Edit>(context, (
                  serverId: _serverId!,
                  mapping: PathMapping(
                    remote: _remote.text.trim(),
                    local: _local.text.trim(),
                  ),
                ))
              : null,
          child: Text(strings.save),
        ),
      ],
    );
  }

  Future<void> _choose() async {
    final folder = await FilePicker.getDirectoryPath(
      initialDirectory: _local.text.isEmpty ? null : _local.text,
    );
    if (folder != null) setState(() => _local.text = folder);
  }
}
