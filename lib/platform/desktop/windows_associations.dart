import 'dart:ffi';
import 'dart:io';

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

  /// Registers the handler for [targets] and withdraws it from the other
  /// schemes and extensions Peercat knows, writing only what differs.
  ///
  /// [targets] the scheme `magnet` and the extensions, with their dot,
  /// Peercat opens.
  /// [known] every scheme and extension Peercat can open.
  /// [description] what Peercat does, shown in the default apps settings.
  /// [magnetName] the name of the magnet link type.
  /// [torrentName] the name of the torrent file type.
  /// [containerName] the name of the link container type.
  /// Returns whether anything changed.
  bool sync({
    required Set<String> targets,
    required Set<String> known,
    required String description,
    required String magnetName,
    required String torrentName,
    required String containerName,
  }) {
    var changed = false;
    void write(String path, String name, String value) {
      if (_read(path, name) == value) return;
      _write(path, name, value);
      changed = true;
    }

    void remove(String path, String name) {
      if (_read(path, name) == null) return;
      _remove(path, name);
      changed = true;
    }

    for (final (progId, name) in [
      (_magnetProgId, magnetName),
      (_torrentProgId, torrentName),
      (_containerProgId, containerName),
    ]) {
      final path = _classPath(progId);
      write(path, '', name);
      if (progId == _magnetProgId) write(path, 'URL Protocol', '');
      write('$path\\DefaultIcon', '', '"$_executable",0');
      write('$path\\shell\\open\\command', '', _openCommand);
    }

    write(_capabilitiesPath, 'ApplicationName', _appName);
    write(_capabilitiesPath, 'ApplicationDescription', description);
    for (final target in known) {
      final on = targets.contains(target);
      if (target == 'magnet') {
        on
            ? write(
                '$_capabilitiesPath\\URLAssociations',
                target,
                _magnetProgId,
              )
            : remove('$_capabilitiesPath\\URLAssociations', target);
        // Claiming the scheme itself would take it from another installed
        // client; only an unclaimed scheme, or Peercat's own, is touched.
        final scheme = _classPath(r'magnet\shell\open\command');
        final unclaimed = !_exists(CLASSES_ROOT, 'magnet');
        if (on && unclaimed) {
          write(_classPath('magnet'), '', magnetName);
          write(_classPath('magnet'), 'URL Protocol', '');
          write(scheme, '', _openCommand);
        } else if (!on && _read(scheme, '') == _openCommand) {
          _removeKey(_classPath('magnet'));
          changed = true;
        }
        continue;
      }
      final progId = target == '.torrent' ? _torrentProgId : _containerProgId;
      if (on) {
        write(_classPath('$target\\OpenWithProgids'), progId, '');
        write('$_capabilitiesPath\\FileAssociations', target, progId);
      } else {
        remove(_classPath('$target\\OpenWithProgids'), progId);
        remove('$_capabilitiesPath\\FileAssociations', target);
      }
    }
    write(_registeredAppsPath, _appName, _capabilitiesPath);
    if (changed) _notifyShell();
    return changed;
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

  static void _remove(String path, String name) {
    final key = CURRENT_USER.open(
      path,
      config: const RegistryOpenConfig(access: .readWrite),
    );
    try {
      key.removeValue(name);
    } finally {
      key.close();
    }
  }

  static void _removeKey(String path) {
    final split = path.lastIndexOf(r'\');
    final parent = CURRENT_USER.open(
      path.substring(0, split),
      config: const RegistryOpenConfig(access: .readWrite),
    );
    try {
      parent.removeSubkey(path.substring(split + 1));
    } finally {
      parent.close();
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

  // Explorer caches associations until told that they changed; the win32
  // package binds no SHChangeNotify.
  static void _notifyShell() {
    const assocChanged = 0x08000000;
    DynamicLibrary.open('shell32.dll').lookupFunction<
      Void Function(Int32, Uint32, Pointer<Void>, Pointer<Void>),
      void Function(int, int, Pointer<Void>, Pointer<Void>)
    >('SHChangeNotify')(assocChanged, 0, nullptr, nullptr);
  }
}
