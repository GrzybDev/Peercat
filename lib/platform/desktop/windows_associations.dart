import 'dart:io';

import 'package:peercat/domain/intake_item.dart';
import 'package:win32/win32.dart' show WindowsException;
import 'package:win32_registry/win32_registry.dart';

/// Registers Peercat with Windows as a handler of magnet links, torrent files
/// and link containers, for the current user only.
///
/// Peercat then appears in "Open with" and in the default apps settings;
/// becoming the default stays the user's choice, as Windows requires.
class WindowsAssociations {
  /// Creates the registration for an executable.
  ///
  /// [executable] the path of Peercat's executable.
  new(String executable) : _executable = executable;

  final String _executable;

  static const _appName = 'Peercat';
  static const _capabilitiesPath = r'Software\Peercat\Capabilities';
  static const _registeredAppsPath = r'Software\RegisteredApplications';
  static const _magnetProgId = 'Peercat.Magnet';
  static const _torrentProgId = 'Peercat.Torrent';
  static const _containerProgId = 'Peercat.Container';

  String get _openCommand => '"$_executable" "%1"';

  /// Whether this executable is registered as a handler.
  bool get isRegistered =>
      _read(_registeredAppsPath, _appName) == _capabilitiesPath &&
      _read(_classPath('$_torrentProgId\\shell\\open\\command'), '') ==
          _openCommand;

  /// Registers the handler; texts are stored as shown by Windows.
  ///
  /// [description] what Peercat does, shown in the default apps settings.
  /// [magnetName] the name of the magnet link type.
  /// [torrentName] the name of the torrent file type.
  /// [containerName] the name of the link container type.
  void register({
    required String description,
    required String magnetName,
    required String torrentName,
    required String containerName,
  }) {
    _writeClass(_magnetProgId, magnetName, urlProtocol: true);
    _writeClass(_torrentProgId, torrentName);
    _writeClass(_containerProgId, containerName);

    final fileTypes = {
      '.torrent': _torrentProgId,
      for (final type in ContainerType.values)
        '.${type.name}': _containerProgId,
    };
    for (final MapEntry(key: extension, value: progId) in fileTypes.entries) {
      _write(_classPath('$extension\\OpenWithProgids'), progId, '');
    }
    // Claiming the scheme itself would take it from another installed client;
    // only an unclaimed scheme is registered directly.
    if (!_exists(CLASSES_ROOT, 'magnet')) {
      _writeClass('magnet', magnetName, urlProtocol: true);
    }

    _write(_capabilitiesPath, 'ApplicationName', _appName);
    _write(_capabilitiesPath, 'ApplicationDescription', description);
    _write('$_capabilitiesPath\\URLAssociations', 'magnet', _magnetProgId);
    for (final MapEntry(key: extension, value: progId) in fileTypes.entries) {
      _write('$_capabilitiesPath\\FileAssociations', extension, progId);
    }
    _write(_registeredAppsPath, _appName, _capabilitiesPath);
  }

  /// Opens the system page where Peercat can be made the default app.
  Future<void> openDefaultAppsSettings() => Process.run('explorer.exe', [
    'ms-settings:defaultapps?registeredAppUser=$_appName',
  ]);

  /// The program the user chose for a link scheme or a file extension, as
  /// its ProgId, or null when none is chosen.
  ///
  /// [target] a scheme such as `magnet` or an extension such as `.torrent`.
  String? chosenProgId(String target) => _read(
    target.startsWith('.')
        ? r'Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts'
              '\\$target\\UserChoice'
        : r'Software\Microsoft\Windows\Shell\Associations\UrlAssociations'
              '\\$target\\UserChoice',
    'ProgId',
  );

  /// Whether a ProgId is one of Peercat's.
  ///
  /// [progId] the ProgId, if any.
  static bool isOwn(String? progId) =>
      progId == _magnetProgId ||
      progId == _torrentProgId ||
      progId == _containerProgId;

  /// The name a program gave its ProgId, or null when it gave none that can
  /// be shown.
  ///
  /// [progId] the ProgId.
  String? nameOf(String progId) {
    for (final (path, name) in [
      ('$progId\\Application', 'ApplicationName'),
      (progId, ''),
    ]) {
      if (!_exists(CLASSES_ROOT, path)) continue;
      final key = CLASSES_ROOT.open(path);
      try {
        final value = key.getString(name);
        // "@file,-id" names live in resources that only the shell resolves.
        if (value != null && value.isNotEmpty && !value.startsWith('@')) {
          return value;
        }
      } finally {
        key.close();
      }
    }
    return null;
  }

  void _writeClass(
    String name,
    String friendlyName, {
    bool urlProtocol = false,
  }) {
    final path = _classPath(name);
    _write(path, '', friendlyName);
    if (urlProtocol) _write(path, 'URL Protocol', '');
    _write('$path\\DefaultIcon', '', '"$_executable",0');
    _write('$path\\shell\\open\\command', '', _openCommand);
  }

  static String _classPath(String name) => 'Software\\Classes\\$name';

  static void _write(String path, String name, String value) {
    final key = CURRENT_USER.open(
      path,
      config: const RegistryOpenConfig(access: .readWrite, create: true),
    );
    try {
      key.setValue(name, RegistryValue.string(value));
    } finally {
      key.close();
    }
  }

  static String? _read(String path, String name) {
    if (!_exists(CURRENT_USER, path)) return null;
    final key = CURRENT_USER.open(path);
    try {
      return key.getString(name);
    } finally {
      key.close();
    }
  }

  static bool _exists(PredefinedRegistryKey root, String path) {
    try {
      root.open(path).close();
      return true;
    } on WindowsException {
      return false;
    }
  }
}
