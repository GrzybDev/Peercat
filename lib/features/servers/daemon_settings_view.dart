import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/dialog_controllers.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/number_stepper.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/servers/server_settings_page.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The current values of a daemon's part, for its row in the list.
///
/// [context] a context under the app's localisations.
/// [part] the part.
/// [settings] the daemon's settings.
String partSummary(
  BuildContext context,
  SettingsPart part,
  DaemonSettings settings,
) {
  final strings = AppLocalizations.of(context);
  final o = settings.options;
  final parts = switch (part) {
    .downloading => [
      ?o.downloadDir,
      if (o.incompleteDirEnabled ?? false)
        strings.incompleteIn(_baseName(o.incompleteDir ?? '')),
      if (o.renamePartialFiles ?? false) strings.partFiles,
    ],
  };
  return parts.join(' · ');
}

/// The settings of one part of a Transmission daemon.
class DaemonPart extends ConsumerWidget {
  /// Creates the part.
  ///
  /// [id] the server profile's id.
  /// [settings] the daemon's settings.
  /// [part] the part.
  const new({
    required this.id,
    required this.settings,
    required this.part,
    super.key,
  });

  /// The server profile's id.
  final String id;

  /// The daemon's settings.
  final DaemonSettings settings;

  /// The part.
  final SettingsPart part;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void set(DaemonOptions options) =>
        applySettings(context, ref, id, SetDaemonOptions(options));
    return switch (part) {
      .downloading => _Downloading(id: id, settings: settings, set: set),
    };
  }
}

typedef _Set = void Function(DaemonOptions options);

/// The default folder with its free space, unfinished files, starting and
/// the disk cache.
class _Downloading extends ConsumerWidget {
  const new({required this.id, required this.settings, required this.set});

  final String id;
  final DaemonSettings settings;
  final _Set set;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final o = settings.options;
    final free = ref.watch(
      sessionProvider(id).select((state) => state.stats.freeBytes),
    );
    final incomplete = o.incompleteDirEnabled ?? false;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Overline(strings.defaultFolder),
        PathField(
          path: o.downloadDir ?? '',
          trailing: free == null
              ? null
              : Text(
                  strings.freeSpace(formats.bytes(free)),
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: colors.goodText, fontWeight: .w700),
                ),
          onChanged: (path) => set(DaemonOptions(downloadDir: path)),
          title: strings.defaultFolder,
          absolute: true,
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            Column(
              crossAxisAlignment: .stretch,
              children: [
                SwitchListTile(
                  secondary: const Icon(Symbols.folder_special_rounded),
                  title: Text(strings.incompleteFolder),
                  subtitle: Text(strings.incompleteFolderHint),
                  value: incomplete,
                  onChanged: (value) =>
                      set(DaemonOptions(incompleteDirEnabled: value)),
                ),
                MotionSize(
                  duration: Motion.toggle,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Opacity(
                      opacity: incomplete ? 1 : 0.5,
                      child: PathField(
                        path: o.incompleteDir ?? '',
                        onChanged: (path) =>
                            set(DaemonOptions(incompleteDir: path)),
                        title: strings.incompleteFolder,
                        absolute: true,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.extension_rounded),
              title: Text(strings.partExtension),
              subtitle: Text(strings.partExtensionHint),
              value: o.renamePartialFiles ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(renamePartialFiles: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.play_circle_rounded),
              title: Text(strings.startAdded),
              subtitle: Text(strings.startAddedHint),
              value: o.startAddedTorrents ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(startAddedTorrents: value)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.delete_sweep_rounded),
              title: Text(strings.trashTorrents),
              subtitle: Text(strings.trashTorrentsHint),
              value: o.trashOriginalTorrentFiles ?? false,
              onChanged: (value) =>
                  set(DaemonOptions(trashOriginalTorrentFiles: value)),
            ),
            if (o.cacheSizeMegabytes case final cache?)
              StepperRow(
                icon: Symbols.memory_rounded,
                title: strings.diskCache,
                subtitle: strings.diskCacheHint,
                stepper: NumberStepper(
                  value: cache,
                  format: (value) => '$value MB',
                  step: 4,
                  min: 4,
                  max: 1024,
                  onChanged: (value) =>
                      set(DaemonOptions(cacheSizeMegabytes: value.toInt())),
                ),
              ),
          ],
        ),
        SettingsNote(strings.defaultFolderNote),
      ],
    );
  }
}

/// A path or address on the server; a tap edits it.
class PathField extends StatelessWidget {
  /// Creates the field.
  ///
  /// [path] the path now.
  /// [title] what the path is, the title of the editor.
  /// [onChanged] called with a new path.
  /// [icon] the field's icon, a folder by default.
  /// [trailing] shown at the field's end, such as the free space.
  /// [absolute] whether only an absolute path is taken.
  const new({
    required this.path,
    required this.title,
    required this.onChanged,
    this.icon = Symbols.folder_rounded,
    this.trailing,
    this.absolute = false,
    super.key,
  });

  /// The path now.
  final String path;

  /// What the path is.
  final String title;

  /// Called with a new path.
  final ValueChanged<String> onChanged;

  /// The field's icon.
  final IconData icon;

  /// Shown at the field's end.
  final Widget? trailing;

  /// Whether only an absolute path is taken.
  final bool absolute;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.line2),
        borderRadius: BorderRadius.circular(Radii.field),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.field),
        onTap: () async {
          final edited = await _edit(context);
          if (edited != null && edited != path) onChanged(edited);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            spacing: 10,
            children: [
              Icon(icon, size: 20, color: colors.muted),
              Expanded(
                child: Text(
                  path.isEmpty ? '—' : path,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: PeercatTypography.mono.copyWith(
                    color: colors.ink,
                    fontSize: 13.5,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _edit(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final controller = TextEditingController(text: path);
    String? error(String text) =>
        absolute && !_isAbsolute(text.trim()) ? strings.pathNotAbsolute : null;
    return showDialog<String>(
      context: context,
      builder: (context) => DialogControllers(
        controllers: [controller],
        child: StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 460,
              child: TextField(
                controller: controller,
                autofocus: true,
                style: PeercatTypography.mono,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  errorText: controller.text.isEmpty
                      ? null
                      : error(controller.text),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(strings.cancel),
              ),
              FilledButton(
                onPressed: error(controller.text) != null
                    ? null
                    : () => Navigator.pop(context, controller.text.trim()),
                child: Text(strings.save),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The daemon takes absolute paths only, on Linux or Windows alike.
  static bool _isAbsolute(String path) =>
      path.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
}

/// A note under a group of settings.
class SettingsNote extends StatelessWidget {
  /// Creates the note.
  ///
  /// [text] the note.
  const new(this.text, {super.key});

  /// The note.
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
      child: Row(
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          Icon(Symbols.info_rounded, size: 16, color: colors.muted),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: colors.muted),
            ),
          ),
        ],
      ),
    );
  }
}

String _baseName(String path) {
  final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? path : parts.last;
}
