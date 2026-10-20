/// What the system opens a kind of link or file with.
typedef DefaultApp = ({bool peercat, String? other});

/// The names the system shows for Peercat and its kinds of links and files,
/// in the user's language.
typedef AssociationTexts = ({
  String description,
  String magnetName,
  String torrentName,
  String containerName,
});

/// Peercat's registration with the desktop as a handler of magnet links,
/// torrent files and link containers, for the current user only.
///
/// Targets are the scheme `magnet` and file extensions with their dot.
abstract interface class Associations {
  /// Registers Peercat for [targets] and withdraws it from the rest of
  /// [known], changing only what differs.
  ///
  /// [targets] the scheme and the extensions Peercat opens.
  /// [known] every scheme and extension Peercat can open.
  /// [texts] the names the system shows.
  Future<void> sync({
    required Set<String> targets,
    required Set<String> known,
    required AssociationTexts texts,
  });

  /// What the system opens a target with.
  ///
  /// [target] the scheme or an extension.
  Future<DefaultApp> defaultFor(String target);

  /// Whether [makeDefault] makes Peercat the default by itself rather than
  /// opening the system's page, where the user chooses.
  bool get setsDefaultItself;

  /// Makes Peercat the default for some targets after the user asked, or
  /// opens the system's page for it.
  ///
  /// [targets] the scheme or the extensions of one kind.
  /// Returns whether Peercat is the default now.
  Future<bool> makeDefault(List<String> targets);

  /// Whether the desktop has a page of file associations of its own besides
  /// the one [makeDefault] may open, as KDE does.
  bool get hasSystemPage;

  /// Opens the desktop's own page of file associations.
  Future<void> openSystemSettings();
}
