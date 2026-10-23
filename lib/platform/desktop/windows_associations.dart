import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:peercat/platform/desktop/associations.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:win32/win32.dart' show WindowsException;
import 'package:win32_registry/win32_registry.dart';

/// Registers Peercat with Windows as a handler of magnet links, torrent files
/// and link containers, for the current user only.
///
/// Peercat then appears in "Open with" and in the default apps settings;
/// becoming the default stays the user's choice, as Windows requires.
class WindowsAssociations implements Associations {
  /// Creates the registration for an executable.
  ///
  /// [executable] the path of Peercat's executable.
  /// [_launch] opens a link through the shell.
  /// [_associated] tells what Windows opens a link scheme or a file extension
  /// with, as [associated] does.
  new(
    String executable, {
    this._launch = launchUrl,
    this._associated = associated,
  }) : _executable = executable;

  final String _executable;
  final Future<bool> Function(Uri) _launch;
  final String? Function(String target, {bool name}) _associated;

  static const _appName = 'Peercat';
  static const _capabilitiesPath = r'Software\Peercat\Capabilities';
  static const _registeredAppsPath = r'Software\RegisteredApplications';
  static const _magnetProgId = 'Peercat.Magnet';
  static const _torrentProgId = 'Peercat.Torrent';
  static const _containerProgId = 'Peercat.Container';

  String get _openCommand => '"$_executable" "%1"';

  @override
  Future<void> sync({
    required Set<String> targets,
    required Set<String> known,
    required AssociationTexts texts,
  }) async {
    final (:description, :magnetName, :torrentName, :containerName) = texts;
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
  }

  @override
  Future<DefaultApp> defaultFor(String target) async {
    final progId = _associated(target);
    final own = isOwn(progId);
    return (
      peercat: own,
      other: progId == null || own
          ? null
          : _associated(target, name: true) ?? progId,
    );
  }

  // Windows keeps the choice to the user, on its own settings page.
  @override
  bool get setsDefaultItself => false;

  @override
  Future<bool> makeDefault(List<String> targets) async {
    await openSystemSettings();
    return false;
  }

  @override
  bool get hasSystemPage => false;

  // Explorer opens Documents for an ms-settings: link, while the shell opens
  // Settings.
  @override
  Future<void> openSystemSettings() =>
      _launch(Uri.parse('ms-settings:defaultapps?registeredAppUser=$_appName'));

  /// Whether a ProgId is one of Peercat's.
  ///
  /// [progId] the ProgId, if any.
  static bool isOwn(String? progId) =>
      progId == _magnetProgId ||
      progId == _torrentProgId ||
      progId == _containerProgId;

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

/// Returns what Windows opens a link scheme or a file extension with: its
/// ProgId, or the program's name; null when nothing opens it.
///
/// [target] a scheme such as `magnet` or an extension such as `.torrent`.
/// [name] whether to return the program's name instead of its ProgId.
String? associated(String target, {bool name = false}) => using((arena) {
  // Unlike the choice a user saved, the association also covers the program
  // Windows picks by itself, such as the only one registered for the target.
  // Without it Windows answers for an unclaimed target with its "Unknown"
  // fallback, the Open with dialog.
  const ignoreUnknown = 0x400;
  const friendlyAppName = 4;
  const progId = 20;
  final length = arena<Uint32>()..value = 512;
  final buffer = arena<Uint16>(length.value).cast<Utf16>();
  final result = _assocQueryString(
    ignoreUnknown,
    name ? friendlyAppName : progId,
    target.toNativeUtf16(allocator: arena),
    nullptr,
    buffer,
    length,
  );
  return result == 0 ? buffer.toDartString() : null;
});

typedef _AssocQueryNative = Int32 Function(
  Uint32,
  Int32,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Uint32>,
);
typedef _AssocQuery = int Function(
  int,
  int,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Utf16>,
  Pointer<Uint32>,
);

// The win32 package binds no AssocQueryString.
final _AssocQuery _assocQueryString = DynamicLibrary.open('shlwapi.dll')
    .lookupFunction<_AssocQueryNative, _AssocQuery>('AssocQueryStringW');
