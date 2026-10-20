// Reads a real Transmission daemon and changes nothing on it:
// PEERCAT_TRANSMISSION_URL=http://host:9091/transmission/rpc flutter test test/live
// PEERCAT_TRANSMISSION_USER and PEERCAT_TRANSMISSION_PASSWORD are optional.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/transmission/transmission_client.dart';
import 'package:peercat/domain/server.dart';

void main() {
  final environment = Platform.environment;
  final address = environment['PEERCAT_TRANSMISSION_URL'];

  test('reads the torrents of a real daemon without changing them', () async {
    final client = TransmissionClient(
      serverId: 'live',
      connection: TransmissionConnection(
        addresses: [Uri.parse(address!)],
        username: environment['PEERCAT_TRANSMISSION_USER'],
      ),
      password: environment['PEERCAT_TRANSMISSION_PASSWORD'],
    );
    addTearDown(client.close);

    final info = await client.connect();
    final full = await client.poll();
    final delta = await client.poll();
    if (full.items.isNotEmpty) await client.details(full.items.first.id);

    expect(info.kind, ClientKind.transmission);
    expect(
      {for (final item in delta.items) item.id},
      {for (final item in full.items) item.id},
    );
    // The point of a live check is what it saw.
    // ignore: avoid_print
    print(
      'Transmission ${info.version} via ${info.route}: '
      '${full.items.length} torrents, '
      '${full.stats.freeBytes ?? '?'} bytes free',
    );
  }, skip: address == null ? 'Needs PEERCAT_TRANSMISSION_URL' : false);
}
