import 'dart:convert';
import 'dart:math';

/// An error JDownloader reported for a call.
final class JdError implements Exception {
  /// Creates the error.
  ///
  /// [type] the error's type, such as `FILE_NOT_FOUND`.
  /// [data] the details JDownloader added, if any.
  const new(this.type, [this.data]);

  /// The error's type, such as `FILE_NOT_FOUND`.
  final String type;

  /// The details JDownloader added, if any.
  final Object? data;

  @override
  String toString() => data == null ? type : '$type: $data';
}

/// Decodes a JSON object, or returns null for anything else.
///
/// [text] the JSON text.
Map<String, Object?>? jsonObjectOf(String? text) {
  try {
    return switch (jsonDecode(text ?? '')) {
      final Map<String, Object?> json => json,
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// Hands out request ids, which must grow with every call.
final class RequestIds {
  int _last = 0;

  /// Returns the next id: the current time in milliseconds, or one more than
  /// the previous id when calls come faster.
  int next() => _last = max(_last + 1, DateTime.now().millisecondsSinceEpoch);
}
