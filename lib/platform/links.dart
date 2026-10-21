import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens web pages in the system's browser.
class LinkOpener {
  /// Creates the opener.
  const new();

  /// Opens a page.
  ///
  /// [url] the page's address.
  /// Returns whether a browser opened it.
  Future<bool> open(Uri url) => launchUrl(url, mode: .externalApplication);
}

/// The link opener; tests replace it.
final linkOpenerProvider = Provider<LinkOpener>((ref) => const LinkOpener());
