import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Peercat's updates from its GitHub releases, through Velopack's C library,
/// which loads only while an update is looked for or applied.
class Updater {
  /// Creates the updater for a library.
  ///
  /// [library] the path of Velopack's library.
  new(this.library);

  /// The path of Velopack's library.
  final String library;

  /// Peercat's repository, with its source code and its releases.
  static const repository = 'https://github.com/GrzybDev/Peercat';

  /// The environment variable that names a folder of releases to update
  /// from instead, for trying a release before it is published.
  static const sourceVariable = 'PEERCAT_UPDATE_SOURCE';

  /// Returns the updater of a Peercat that Velopack installed: on Windows
  /// with its Update.exe, on Linux as an AppImage; null for one started
  /// from its build folder or installed by a distribution.
  static Updater? create() {
    final folder = p.dirname(Platform.resolvedExecutable);
    final installed = Platform.isWindows
        ? File(p.join(p.dirname(folder), 'Update.exe')).existsSync()
        : Platform.environment.containsKey('APPIMAGE');
    final library = Platform.isWindows
        ? p.join(folder, 'velopack_libc.dll')
        : p.join(folder, 'lib', 'libvelopack_libc.so');
    return installed && File(library).existsSync() ? Updater(library) : null;
  }

  /// Looks for a newer version and downloads it, away from the UI's thread
  /// as both wait for the network.
  ///
  /// Returns the downloaded version, or null when this one is the newest.
  /// Throws [UpdateFailure] when Velopack fails.
  Future<String?> download() {
    final library = this.library;
    return Isolate.run(() => _Velopack(library).download());
  }

  /// Hands a downloaded update to Velopack's updater, which waits for
  /// Peercat to quit and applies the update.
  ///
  /// [restart] whether the new version starts afterwards.
  /// [arguments] what the new version starts with.
  /// Returns whether an update was waiting; Peercat must quit at once then.
  /// Throws [UpdateFailure] when Velopack fails.
  bool applyOnQuit({
    required bool restart,
    List<String> arguments = const [],
  }) => _Velopack(library).applyOnQuit(restart: restart, arguments: arguments);

  /// Hands an update that an earlier run downloaded to Velopack's updater,
  /// which applies it once Peercat quits and starts it again: a run that the
  /// system ends, as it does one in the tray, never quits to install it.
  ///
  /// [arguments] the arguments Peercat started with.
  /// Returns whether an update was waiting; Peercat must quit at once then.
  /// Throws [UpdateFailure] when Velopack fails.
  bool applyOnStart(List<String> arguments) =>
      // Velopack marks the run it starts after applying an update, also a
      // failed one, which must not try again and start Peercat over and over.
      !Platform.environment.containsKey('VELOPACK_RESTART') &&
      applyOnQuit(restart: true, arguments: arguments);
}

/// Velopack could not look for, download or apply an update.
final class UpdateFailure implements Exception {
  /// Creates the failure.
  ///
  /// [message] what Velopack said.
  const new(this.message);

  /// What Velopack said.
  final String message;

  @override
  String toString() => message;
}

/// The updater of an installed desktop Peercat, or null; the desktop start
/// replaces it.
final updaterProvider = Provider<Updater?>((ref) => null);

final class _Asset extends Struct {
  external Pointer<Utf8> packageId;
  external Pointer<Utf8> version;
}

final class _UpdateInfo extends Struct {
  external Pointer<_Asset> targetFullRelease;
}

typedef _NewSource = Pointer<Void> Function(
  Pointer<Utf8> url,
  Pointer<Utf8> token,
  // C's flags are positional.
  // ignore: avoid_positional_boolean_parameters
  bool pre,
);
typedef _NewFolderSource = Pointer<Void> Function(Pointer<Utf8> folder);
typedef _NewManager = bool Function(
  Pointer<Void> source,
  Pointer<Void> options,
  Pointer<Void> locator,
  Pointer<Pointer<Void>> manager,
);
typedef _Check = int Function(
  Pointer<Void> manager,
  Pointer<Pointer<_UpdateInfo>> info,
);
typedef _Download = bool Function(
  Pointer<Void> manager,
  Pointer<_UpdateInfo> info,
  Pointer<Void> progress,
  Pointer<Void> userData,
);
typedef _Pending = bool Function(
  Pointer<Void> manager,
  Pointer<Pointer<_Asset>> asset,
);
typedef _Apply = bool Function(
  Pointer<Void> manager,
  Pointer<_Asset> asset,
  // C's flags are positional.
  // ignore: avoid_positional_boolean_parameters
  bool silent,
  bool restart,
  Pointer<Pointer<Utf8>> arguments,
  int count,
);
typedef _Free = void Function(Pointer<Void> value);
typedef _LastError = int Function(Pointer<Utf8> buffer, int size);

// The calls of Velopack's C API that Peercat makes, each with its own
// manager, as a manager cannot cross isolates.
final class _Velopack {
  new(String path) : _library = _open(path);

  final DynamicLibrary _library;

  // Velopack builds its Linux library against glibc 2.39, newer than the
  // oldest system Peercat starts on, where it does not load.
  static DynamicLibrary _open(String path) {
    try {
      return DynamicLibrary.open(path);
      // dart:ffi reports a library that fails to load as an ArgumentError.
      // ignore: avoid_catching_errors
    } on ArgumentError catch (error) {
      throw UpdateFailure('${error.message}');
    }
  }

  static const _updateAvailable = 0;

  late final _NewSource _newSource = _library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Bool),
        _NewSource
      >('vpkc_new_source_github');
  late final _NewFolderSource _newFolderSource = _library
      .lookupFunction<Pointer<Void> Function(Pointer<Utf8>), _NewFolderSource>(
        'vpkc_new_source_file',
      );
  late final _NewManager _newManager = _library
      .lookupFunction<
        Bool Function(
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Pointer<Void>>,
        ),
        _NewManager
      >('vpkc_new_update_manager_with_source');
  late final _Check _check = _library
      .lookupFunction<
        Int8 Function(Pointer<Void>, Pointer<Pointer<_UpdateInfo>>),
        _Check
      >('vpkc_check_for_updates');
  late final _Download _download = _library
      .lookupFunction<
        Bool Function(
          Pointer<Void>,
          Pointer<_UpdateInfo>,
          Pointer<Void>,
          Pointer<Void>,
        ),
        _Download
      >('vpkc_download_updates');
  late final _Pending _pending = _library
      .lookupFunction<
        Bool Function(Pointer<Void>, Pointer<Pointer<_Asset>>),
        _Pending
      >('vpkc_update_pending_restart');
  late final _Apply _apply = _library
      .lookupFunction<
        Bool Function(
          Pointer<Void>,
          Pointer<_Asset>,
          Bool,
          Bool,
          Pointer<Pointer<Utf8>>,
          Size,
        ),
        _Apply
      >('vpkc_wait_exit_then_apply_updates');
  late final _Free _freeSource = _library
      .lookupFunction<Void Function(Pointer<Void>), _Free>('vpkc_free_source');
  late final _Free _freeManager = _library
      .lookupFunction<Void Function(Pointer<Void>), _Free>(
        'vpkc_free_update_manager',
      );
  late final _Free _freeInfo = _library
      .lookupFunction<Void Function(Pointer<Void>), _Free>(
        'vpkc_free_update_info',
      );
  late final _Free _freeAsset = _library
      .lookupFunction<Void Function(Pointer<Void>), _Free>('vpkc_free_asset');
  late final _LastError _lastError = _library
      .lookupFunction<Size Function(Pointer<Utf8>, Size), _LastError>(
        'vpkc_get_last_error',
      );

  String? download() => _withManager((manager) {
    final info = calloc<Pointer<_UpdateInfo>>();
    try {
      final result = _check(manager, info);
      if (result < 0) throw _failure();
      if (result != _updateAvailable) return null;
      final version = info.value.ref.targetFullRelease.ref.version
          .toDartString();
      if (!_download(manager, info.value, nullptr, nullptr)) throw _failure();
      return version;
    } finally {
      if (info.value != nullptr) _freeInfo(info.value.cast());
      calloc.free(info);
    }
  });

  bool applyOnQuit({
    required bool restart,
    required List<String> arguments,
  }) => _withManager((manager) {
    final asset = calloc<Pointer<_Asset>>();
    final texts = [for (final argument in arguments) argument.toNativeUtf8()];
    // One more slot, as an allocation of no bytes may fail.
    final list = calloc<Pointer<Utf8>>(texts.length + 1);
    for (final (i, text) in texts.indexed) {
      list[i] = text;
    }
    try {
      if (!_pending(manager, asset)) return false;
      if (!_apply(manager, asset.value, true, restart, list, texts.length)) {
        throw _failure();
      }
      return true;
    } finally {
      if (asset.value != nullptr) _freeAsset(asset.value.cast());
      texts.forEach(calloc.free);
      calloc
        ..free(list)
        ..free(asset);
    }
  });

  T _withManager<T>(T Function(Pointer<Void> manager) use) {
    final folder = Platform.environment[Updater.sourceVariable];
    final url = (folder ?? Updater.repository).toNativeUtf8();
    final source = folder == null
        ? _newSource(url, nullptr, false)
        : _newFolderSource(url);
    final manager = calloc<Pointer<Void>>();
    try {
      if (source == nullptr ||
          !_newManager(source, nullptr, nullptr, manager)) {
        throw _failure();
      }
      return use(manager.value);
    } finally {
      if (manager.value != nullptr) _freeManager(manager.value);
      if (source != nullptr) _freeSource(source);
      calloc
        ..free(manager)
        ..free(url);
    }
  }

  UpdateFailure _failure() {
    const size = 1024;
    final buffer = calloc<Uint8>(size).cast<Utf8>();
    try {
      _lastError(buffer, size);
      return UpdateFailure(buffer.toDartString());
    } finally {
      calloc.free(buffer);
    }
  }
}
