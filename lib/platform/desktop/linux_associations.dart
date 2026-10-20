import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:peercat/platform/desktop/associations.dart';
import 'package:peercat/platform/desktop/linux_mime_types.dart';

/// Registers Peercat with the Linux desktop for the current user: a desktop
/// file that names the link and file types it opens, its own MIME types for
/// link containers, and its icon, all under `$XDG_DATA_HOME`.
///
/// An AppImage or a tar.gz brings no system-wide entry, so Peercat writes
/// these at start, pointing at itself; the desktop's own database tools
/// pick them up.
class LinuxAssociations implements Associations {
  /// Creates the registration.
  ///
  /// [_executable] what the desktop runs to open a link or a file: the
  /// AppImage, or the bundle's executable.
  /// [_bundle] the folder of the bundle, which holds the templates under
  /// `share/`.
  /// [_dataHome] the user's data folder, `$XDG_DATA_HOME`.
  /// [_channel] the channel to the runner, which asks GIO.
  new({
    required this._executable,
    required this._bundle,
    required this._dataHome,
    this._channel = const MethodChannel('dev.grzyb.peercat/system'),
  });

  final String _executable;
  final String _bundle;
  final String _dataHome;
  final MethodChannel _channel;

  static const _desktopId = 'dev.grzyb.peercat.desktop';
  static const _mimeFile = 'dev.grzyb.peercat.xml';

  @override
  Future<void> sync({
    required Set<String> targets,
    required Set<String> known,
    required AssociationTexts texts,
  }) async {
    final share = p.join(_bundle, 'share');
    final template = File(p.join(share, 'applications', _desktopId));
    if (!template.existsSync()) return;
    final desktop = desktopFile(
      template: template.readAsStringSync(),
      executable: _executable,
      mimeTypes: [for (final target in targets) ?linuxMimeTypes[target]],
    );
    final applications = p.join(_dataHome, 'applications');
    if (_write(p.join(applications, _desktopId), desktop)) {
      await _run('update-desktop-database', [applications]);
    }
    final mime = File(p.join(share, 'mime', 'packages', _mimeFile));
    if (mime.existsSync() &&
        _write(
          p.join(_dataHome, 'mime', 'packages', _mimeFile),
          mime.readAsStringSync(),
        )) {
      await _run('update-mime-database', [p.join(_dataHome, 'mime')]);
    }
    final icons = Directory(p.join(share, 'icons'));
    if (icons.existsSync()) {
      for (final icon in icons.listSync(recursive: true).whereType<File>()) {
        final relative = p.relative(icon.path, from: share);
        final copy = File(p.join(_dataHome, relative));
        if (copy.existsSync() && copy.lengthSync() == icon.lengthSync()) {
          continue;
        }
        copy.parent.createSync(recursive: true);
        icon.copySync(copy.path);
      }
    }
  }

  @override
  Future<DefaultApp> defaultFor(String target) async {
    final type = linuxMimeTypes[target];
    if (type == null) return (peercat: false, other: null);
    final defaults = await _channel.invokeMapMethod<String, Object?>(
      'defaults',
      [type],
    );
    return switch (defaults?[type]) {
      {'id': _desktopId} => (peercat: true, other: null),
      {'name': final String name} => (peercat: false, other: name),
      _ => (peercat: false, other: null),
    };
  }

  // GIO sets the default after the user's click; GNOME has no page of
  // its own for these types.
  @override
  bool get setsDefaultItself => true;

  @override
  Future<bool> makeDefault(List<String> targets) async {
    try {
      await _channel.invokeMethod<void>('makeDefault', [
        for (final target in targets) ?linuxMimeTypes[target],
      ]);
      return true;
    } on PlatformException {
      return false;
    }
  }

  @override
  bool get hasSystemPage => (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '')
      .toUpperCase()
      .contains('KDE');

  @override
  Future<void> openSystemSettings() async {
    try {
      await Process.start('systemsettings', ['kcm_filetypes']);
    } on ProcessException {
      // A KDE session without its settings app.
    }
  }

  /// The desktop file to install: the bundle's template running
  /// [executable] for the given types.
  ///
  /// [template] the bundle's desktop file.
  /// [executable] the program to run, quoted as the desktop file
  /// specification asks.
  /// [mimeTypes] the types Peercat opens.
  static String desktopFile({
    required String template,
    required String executable,
    required List<String> mimeTypes,
  }) {
    // Inside quotes the specification reserves ", `, $ and \; a literal %
    // is doubled.
    final quoted = executable
        .replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}')
        .replaceAll('%', '%%');
    return [
      for (final line in template.split('\n'))
        if (line.startsWith('Exec='))
          'Exec="$quoted" %U'
        else if (line.startsWith('TryExec='))
          'TryExec=$executable'
        else if (line.startsWith('MimeType='))
          'MimeType=${[for (final type in mimeTypes) '$type;'].join()}'
        else
          line,
    ].join('\n');
  }

  // Writes a file whose content differs; returns whether it did.
  static bool _write(String path, String content) {
    final file = File(path);
    if (file.existsSync() && file.readAsStringSync() == content) return false;
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
    return true;
  }

  // The database tools are optional; without them the desktop reads the
  // files at its next scan.
  static Future<void> _run(String tool, List<String> arguments) async {
    try {
      await Process.run(tool, arguments);
    } on ProcessException {
      // Not installed.
    }
  }
}
