import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/domain/command.dart';

void main() {
  test('a command for items refuses an empty list, which Transmission would '
      'apply to every torrent', () {
    expect(() => RemoveItems(const [], deleteData: true), throwsAssertionError);
  });
}
