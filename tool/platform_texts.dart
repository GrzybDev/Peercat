// Writes the Linux desktop entry, MIME types and AppStream metadata with
// their texts taken from the ARB files, which must exist before Dart runs.
//
// Usage: dart run tool/platform_texts.dart [--check]
// With --check it changes nothing and fails when a file is out of date.
import 'dart:convert';
import 'dart:io';

import 'package:peercat/data/app_settings.dart';
import 'package:peercat/platform/desktop/linux_mime_types.dart';

const _id = 'dev.grzyb.peercat';
const _base = 'en';
const _generated = 'Generated from lib/l10n by tool/platform_texts.dart.';

/// The generated files by their path in the repository.
///
/// [texts] the ARB texts by locale and key; the base locale is `en`.
Map<String, String> platformFiles(Map<String, Map<String, Object?>> texts) {
  final locales = [
    _base,
    ...texts.keys.where((l) => l != _base).toList()..sort(),
  ];
  Map<String, String> each(String key) => {
    for (final locale in locales) locale: texts[locale]![key]! as String,
  };
  return {
    'linux/packaging/$_id.desktop': _desktopEntry(
      genericName: each('appGenericName'),
      comment: each('appDescription'),
      keywords: each('appKeywords'),
    ),
    'linux/packaging/$_id.xml': _mimeInfo(each('fileTypeContainer')),
    'linux/packaging/$_id.metainfo.xml': _metainfo(
      summary: each('appDescription'),
      about: each('appAbout'),
    ),
  };
}

String _desktopEntry({
  required Map<String, String> genericName,
  required Map<String, String> comment,
  required Map<String, String> keywords,
}) {
  Iterable<String> localized(String key, Map<String, String> values) => [
    for (final MapEntry(key: locale, :value) in values.entries)
      '$key${locale == _base ? '' : '[$locale]'}=${_desktopValue(value)}',
  ];
  return [
    '# $_generated',
    '[Desktop Entry]',
    'Type=Application',
    'Name=Peercat',
    ...localized('GenericName', genericName),
    ...localized('Comment', comment),
    ...localized('Keywords', keywords),
    'Icon=$_id',
    'TryExec=peercat',
    'Exec=peercat %U',
    'Terminal=false',
    'Categories=Network;FileTransfer;P2P;',
    'MimeType=${linuxMimeTypes.values.map((type) => '$type;').join()}',
    'StartupNotify=true',
    'StartupWMClass=$_id',
    'SingleMainWindow=true',
    'X-GNOME-UsesNotifications=true',
    '',
  ].join('\n');
}

String _mimeInfo(Map<String, String> container) => [
  '<?xml version="1.0" encoding="UTF-8"?>',
  '<!-- $_generated -->',
  '<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">',
  // shared-mime-info knows every other kind but JDownloader's containers.
  for (final extension in IntakeKind.container.targets) ...[
    '  <mime-type type="${linuxMimeTypes[extension]}">',
    ..._localizedElements('    ', 'comment', container),
    '    <glob pattern="*$extension"/>',
    '  </mime-type>',
  ],
  '</mime-info>',
  '',
].join('\n');

String _metainfo({
  required Map<String, String> summary,
  required Map<String, String> about,
}) => [
  '<?xml version="1.0" encoding="UTF-8"?>',
  '<!-- $_generated -->',
  '<component type="desktop-application">',
  '  <id>$_id</id>',
  '  <metadata_license>CC0-1.0</metadata_license>',
  '  <project_license>GPL-3.0-or-later</project_license>',
  '  <name>Peercat</name>',
  // AppStream wants a summary without a closing full stop.
  ..._localizedElements('  ', 'summary', {
    for (final MapEntry(:key, :value) in summary.entries)
      key: value.endsWith('.') ? value.substring(0, value.length - 1) : value,
  }),
  '  <description>',
  ..._localizedElements('    ', 'p', about),
  '  </description>',
  '  <launchable type="desktop-id">$_id.desktop</launchable>',
  '  <url type="homepage">https://github.com/GrzybDev/Peercat</url>',
  '  <developer id="dev.grzyb">',
  '    <name>Marek Grzyb</name>',
  '  </developer>',
  '  <content_rating type="oars-1.1"/>',
  '</component>',
  '',
].join('\n');

Iterable<String> _localizedElements(
  String indent,
  String element,
  Map<String, String> values,
) => [
  for (final MapEntry(key: locale, :value) in values.entries)
    '$indent<$element${_lang(locale)}>${_xml.convert(value)}</$element>',
];

String _lang(String locale) => locale == _base ? '' : ' xml:lang="$locale"';

const _xml = HtmlEscape(HtmlEscapeMode.element);

// The desktop entry specification escapes backslashes and line breaks.
String _desktopValue(String value) => value
    .replaceAll(r'\', r'\\')
    .replaceAll('\n', r'\n')
    .replaceAll('\t', r'\t');

/// Writes the files, or with `--check` reports those out of date.
///
/// [arguments] the command line.
void main(List<String> arguments) {
  final check = arguments.contains('--check');
  final texts = {
    for (final file in Directory('lib/l10n').listSync().whereType<File>())
      if (RegExp(r'app_(\w+)\.arb$').firstMatch(file.path) case final match?)
        match[1]!:
            (jsonDecode(file.readAsStringSync()) as Map<String, Object?>),
  };
  final stale = <String>[];
  for (final MapEntry(key: path, value: content) in platformFiles(
    texts,
  ).entries) {
    final file = File(path);
    if (file.existsSync() && file.readAsStringSync() == content) continue;
    stale.add(path);
    if (!check) file.writeAsStringSync(content);
  }
  if (check && stale.isNotEmpty) {
    stderr.writeln(
      'Out of date, run dart run tool/platform_texts.dart: ${stale.join(', ')}',
    );
    exitCode = 1;
  }
}
