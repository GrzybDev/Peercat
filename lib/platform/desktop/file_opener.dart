import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

// Mapped folders are often network shares, which can take seconds to
// answer; the checks wait without holding up the window.
// ignore_for_file: avoid_slow_async_io

/// Opens files and folders on a desktop, or null on a phone, where the
/// servers' files are out of reach.
final fileOpenerProvider = Provider<FileOpener?>((ref) => null);

/// Opens files and folders on this computer with the programs the system
/// chose for them, and shows them in the file manager.
class FileOpener {
  /// Opens a file or a folder.
  ///
  /// [path] the file or folder.
  /// Returns whether the system opened it.
  Future<bool> open(String path) async {
    if (await FileSystemEntity.type(path) == .notFound) return false;
    return await launchUrl(Uri.file(path));
  }

  /// Shows a file or a folder selected in the file manager, or opens the
  /// folder that holds it where the file manager cannot select.
  ///
  /// [path] the file or folder.
  /// Returns whether it was found.
  Future<bool> reveal(String path) async {
    if (await FileSystemEntity.type(path) == .notFound) return false;
    if (Platform.isWindows) {
      // Explorer reads "/select," and the path as separate words; one quoted
      // word opens the Documents folder instead.
      await Process.start('explorer.exe', ['/select,', path]);
      return true;
    }
    if (Platform.isLinux && await _showItems(path)) return true;
    return await launchUrl(Uri.directory(p.dirname(path)));
  }

  // The freedesktop file manager interface, which Nautilus, Dolphin, Nemo
  // and Thunar offer.
  static Future<bool> _showItems(String path) async {
    final bus = DBusClient.session();
    try {
      await bus.callMethod(
        destination: 'org.freedesktop.FileManager1',
        path: DBusObjectPath('/org/freedesktop/FileManager1'),
        interface: 'org.freedesktop.FileManager1',
        name: 'ShowItems',
        values: [
          DBusArray.string([Uri.file(path).toString()]),
          const DBusString(''),
        ],
        replySignature: DBusSignature(''),
      );
      return true;
    } on Object {
      return false;
    } finally {
      await bus.close();
    }
  }
}
