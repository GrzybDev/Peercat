import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The texts of the scanner's screen, in the app's language.
typedef QrScanTexts = ({
  String title,
  String hint,
  String close,
  String torch,
  String denied,
  String noCamera,
});

/// Reads a QR code with the camera, in a screen of Peercat's Android runner.
class QrScanner {
  /// Creates the scanner.
  const new();

  static const _channel = MethodChannel('dev.grzyb.peercat/qr');

  /// Opens the camera until it reads a code.
  ///
  /// [texts] the texts of the screen.
  /// Returns the code's text, or null when the user closed the camera.
  Future<String?> scan(QrScanTexts texts) =>
      _channel.invokeMethod<String>('scan', {
        'title': texts.title,
        'hint': texts.hint,
        'close': texts.close,
        'torch': texts.torch,
        'denied': texts.denied,
        'noCamera': texts.noCamera,
      });
}

/// The QR scanner, on Android only; tests replace it.
final qrScannerProvider = Provider<QrScanner?>(
  (ref) => defaultTargetPlatform == .android ? const QrScanner() : null,
);
