// Compares a build with its target size in tool/footprint_budgets.json and
// warns when it is larger; the targets guide, they do not fail a build.
//
// Usage: dart run tool/size_check.dart <budget> <file or folder>
// The budgets are in MiB; a folder counts every file under it.
import 'dart:convert';
import 'dart:io';

void main(List<String> arguments) {
  if (arguments.length != 2) {
    stderr.writeln('Usage: dart run tool/size_check.dart <budget> <path>');
    exit(64);
  }
  final [name, path] = arguments;
  final budgets = jsonDecode(
    File('tool/footprint_budgets.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final budget = (budgets[name] as num?)?.toDouble();
  if (budget == null) {
    stderr.writeln('No budget named $name');
    exit(64);
  }
  final size = sizeOf(path) / (1024 * 1024);
  final report =
      '$name: ${size.toStringAsFixed(2)} MiB, '
      '${size <= budget ? 'within' : 'over'} the target of '
      '${budget.toStringAsFixed(2)} MiB';
  // GitHub Actions shows a line in this form as a warning on the run.
  stdout.writeln(size <= budget ? report : '::warning::$report');
}

/// Returns the bytes of a file, or of every file under a folder.
///
/// [path] the file or folder.
int sizeOf(String path) => switch (FileSystemEntity.typeSync(path)) {
  .file => File(path).lengthSync(),
  .directory =>
    Directory(path)
        .listSync(recursive: true)
        .whereType<File>()
        .fold(0, (sum, file) => sum + file.lengthSync()),
  _ => throw ArgumentError.value(path, 'path', 'Nothing there'),
};
