/// A component that THIRD-PARTY-NOTICES.md lists: the builds that carry it,
/// the Maven libraries it names, its text for Flutter's licence page followed
/// by every text it refers to, and the texts that its Licence field names.
typedef Notice = ({
  String name,
  List<String> builds,
  List<String> maven,
  String text,
  List<String> licences,
});

final _reference = RegExp(r'see\s+"([^"]+)"');
final _field = RegExp(r'^- ([A-Z][a-z ]*): (.*)$');

/// The components of THIRD-PARTY-NOTICES.md, in its order.
///
/// Throws a [FormatException] when a component refers with `see "<heading>"`
/// to a licence text or upstream notice that the file lacks.
///
/// [markdown] the text of THIRD-PARTY-NOTICES.md.
List<Notice> readNotices(String markdown) {
  final sections = _sections(markdown);
  final texts = {
    for (final (:part, :title, :body) in sections)
      if (part != 'Components') title: _plain('$title\n\n$body'),
  };
  List<String> referred(String name, String text) => [
    for (final heading in {
      for (final reference in _reference.allMatches(text))
        reference[1]!.replaceAll(RegExp(r'\s+'), ' '),
    })
      texts[heading] ??
          (throw FormatException(
            '$name refers to "$heading", which THIRD-PARTY-NOTICES.md lacks',
          )),
  ];
  Notice notice(String name, String body) {
    final fields = _fields(body);
    return (
      name: name,
      builds: (fields['Builds'] ?? '').split(RegExp(', | and ')),
      maven: [
        for (final MapEntry(:key, :value) in fields.entries)
          if (key.startsWith('Maven '))
            for (final library in RegExp('`([^`]+)`').allMatches(value))
              library[1]!,
      ],
      text: [_plain(body), ...referred(name, body)].join('\n\n'),
      licences: referred(name, fields['Licence'] ?? ''),
    );
  }

  return [
    for (final (:part, :title, :body) in sections)
      if (part == 'Components') notice(title, body),
  ];
}

// The `### ` sections with the `## ` part each belongs to; lines inside code
// fences are licence texts, whose headings are not the file's.
List<({String part, String title, String body})> _sections(String markdown) {
  final sections = <({String part, String title, String body})>[];
  var part = '';
  String? title;
  final body = <String>[];
  var fenced = false;
  void close() {
    if (title case final title?) {
      sections.add((part: part, title: title, body: body.join('\n').trim()));
    }
    body.clear();
  }

  for (final line in markdown.replaceAll('\r\n', '\n').split('\n')) {
    if (line.startsWith('```')) fenced = !fenced;
    if (!fenced && line.startsWith('## ')) {
      close();
      title = null;
      part = line.substring(3);
    } else if (!fenced && line.startsWith('### ')) {
      close();
      title = line.substring(4);
    } else {
      body.add(line);
    }
  }
  close();
  return sections;
}

// The `- Key: value` lines of a component, each value with the indented lines
// that continue it.
Map<String, String> _fields(String body) {
  final fields = <String, String>{};
  String? key;
  for (final line in body.split('\n')) {
    if (_field.firstMatch(line) case final field?) {
      key = field[1]!;
      fields[key] = field[2]!;
    } else if (key != null && line.startsWith('  ')) {
      fields[key] = '${fields[key]} ${line.trim()}';
    } else {
      key = null;
    }
  }
  return fields;
}

// A section as Flutter's licence page lays out text, which joins the lines of
// a paragraph: each field a paragraph of its own, the licence texts without
// their fences and no code marks.
String _plain(String section) {
  final lines = <String>[];
  var fenced = false;
  for (final line in section.split('\n')) {
    if (line.startsWith('```')) {
      fenced = !fenced;
    } else if (fenced) {
      lines.add(line);
    } else if (line.startsWith('- ')) {
      lines.addAll(['', line.substring(2).replaceAll('`', '')]);
    } else {
      lines.add(line.trimLeft().replaceAll('`', ''));
    }
  }
  return lines.join('\n').trim();
}
