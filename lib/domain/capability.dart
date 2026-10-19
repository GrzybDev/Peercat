/// Something a connected server can do; screens offer only what the server
/// supports, and several selected items offer only what all of them support.
enum Capability {
  /// Start and stop items.
  startStop,

  /// Start items ahead of the queue.
  forceStart,

  /// Remove items from the list, keeping their data.
  remove,

  /// Remove items together with their downloaded data.
  removeWithData,

  /// Check the data already on disk.
  verify,

  /// Ask trackers for more peers now.
  reannounce,

  /// Move items within the queue.
  queueMove,

  /// Attach labels to items.
  labels,

  /// Move an item's data to another folder.
  setLocation,

  /// Rename items.
  rename,

  /// Choose which files of an item to download and with what priority.
  files,

  /// List and edit an item's trackers.
  trackers,

  /// List an item's peers.
  peers,

  /// Limit the speed of single items.
  itemSpeedLimits,

  /// Limit sharing by ratio or idle time.
  seedLimits,

  /// Share speed limits among items in named groups.
  bandwidthGroups,

  /// Download the pieces of an item in order, for example to play it early.
  sequentialDownload,

  /// Limit the server's overall speed.
  globalSpeedLimits,

  /// Switch the server to its alternative, slower speed limits.
  alternativeSpeed,

  /// Report the free space in the download folder.
  freeSpace,

  /// Change the server's own settings.
  serverSettings,

  /// Add magnet links.
  addMagnet,

  /// Add torrent files.
  addTorrentFile,

  /// Add links to files on websites and file hosts.
  addLinks,

  /// Add link containers such as `.dlc`.
  addContainers,

  /// Review added links before they download.
  linkGrabber,

  /// Reset, force, enable and prioritise single links of a package.
  links,

  /// Ask a person to solve captchas.
  captchas,

  /// Ask a person to answer the client's own dialogs.
  dialogs,

  /// Unpack downloaded archives.
  extraction,

  /// Manage premium accounts at file hosts.
  accounts,

  /// Start, pause and stop all downloads at once.
  globalStartStop,
}
