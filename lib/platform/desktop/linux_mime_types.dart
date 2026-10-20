/// The MIME type the Linux desktop knows each link scheme and file extension
/// by, keyed as `IntakeKind.targets` names them.
const Map<String, String> linuxMimeTypes = {
  'magnet': 'x-scheme-handler/magnet',
  '.torrent': 'application/x-bittorrent',
  '.dlc': 'application/x-dlc',
  '.ccf': 'application/x-ccf',
  '.rsdf': 'application/x-rsdf',
  '.sfdl': 'application/x-sfdl',
  '.sft': 'application/x-sft',
  '.crawljob': 'application/x-crawljob',
  '.nzb': 'application/x-nzb',
  '.metalink': 'application/metalink+xml',
  '.meta4': 'application/metalink4+xml',
};
