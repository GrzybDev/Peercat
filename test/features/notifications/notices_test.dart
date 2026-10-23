import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/data/seen_items.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/notifications/notices.dart';
import 'package:peercat/features/sessions/session.dart';

import '../sessions/fake_client.dart';

final _nas = ServerProfile(
  id: 'nas',
  name: 'NAS',
  connection: TransmissionConnection(
    addresses: [Uri.parse('http://192.168.1.20:9091/transmission/rpc')],
  ),
);

SessionState _state(
  List<DownloadItem> items, {
  List<AttentionItem> attention = const [],
}) => SessionState(
  phase: .connected,
  items: {for (final item in items) item.id.nativeId: item},
  attention: attention,
  updatedAt: DateTime.utc(2026, 10, 20, 12),
);

CaptchaRequest _captcha(String id) => CaptchaRequest(
  id: ItemId('nas', id),
  kind: .text,
  host: 'files.example',
  expiresAt: DateTime.utc(2026, 10, 20, 13),
  rawType: 'ImageCaptcha',
);

List<String> _describe(List<Notice> notices) => [
  for (final notice in notices)
    [
      notice.kind.name,
      ?notice.item?.name,
      if (notice.entry != null) 'waits',
    ].join(' '),
];

void main() {
  test('tells what finished, failed, was added and asks between two polls', () {
    final before = _state([
      torrent('a', name: 'Alpha'),
      torrent('b', name: 'Bravo'),
      torrent('c', name: 'Charlie'),
      torrent('d', name: 'Delta', state: .error, errorText: 'No space left'),
    ]);
    final after = _state(
      [
        torrent('a', name: 'Alpha', state: .seeding, progress: 1),
        torrent('b', name: 'Bravo', state: .error, errorText: 'disk full'),
        torrent('c', name: 'Charlie', progress: 0.7),
        torrent('d', name: 'Delta', state: .error, errorText: 'No space left'),
        torrent('e', name: 'Echo'),
      ],
      attention: [_captcha('c1')],
    );

    expect(_describe(noticesBetween(_nas, before, after)), [
      'finished Alpha',
      'error Bravo waits',
      'added Echo',
      'captcha waits',
    ], reason: 'Delta failed before already; Charlie only moved on');
  });

  test('a stopped torrent at full progress counts as finished once', () {
    final before = _state([torrent('a', name: 'Alpha', progress: 0.99)]);
    final stopped = _state([
      torrent('a', name: 'Alpha', state: .stopped, progress: 1),
    ]);
    final seeding = _state([
      torrent('a', name: 'Alpha', state: .seeding, progress: 1),
    ]);

    expect(_describe(noticesBetween(_nas, before, stopped)), [
      'finished Alpha',
    ]);
    expect(noticesBetween(_nas, stopped, seeding), isEmpty);
  });

  test('says nothing about items on the first data, only about questions', () {
    const connecting = SessionState(phase: .connecting);
    final first = _state(
      [torrent('a', state: .seeding, progress: 1)],
      attention: [_captcha('c1')],
    );

    expect(_describe(noticesBetween(_nas, connecting, first)), [
      'captcha waits',
    ]);
    expect(
      noticesBetween(_nas, first, _state([...first.items.values])),
      isEmpty,
      reason: 'the captcha was asked already',
    );
  });

  test('says nothing of packages waiting for a start, neither as they arrive '
      'nor since the last visit, and tells of them once started', () {
    final before = _state([torrent('a', name: 'Alpha')]);
    final collected = _state([
      torrent('a', name: 'Alpha'),
      collectedPackage('c', serverId: 'nas', name: 'Course'),
    ]);
    final started = _state([
      torrent('a', name: 'Alpha'),
      torrent('d', name: 'Course', state: .queued),
    ]);

    expect(noticesBetween(_nas, before, collected), isEmpty);
    expect(noticesSince(_nas, seenOf(before), collected), isEmpty);
    expect(seenOf(collected), seenOf(before));
    expect(_describe(noticesBetween(_nas, collected, started)), [
      'added Course',
    ]);
  });

  test('tells what changed since Peercat last saw a server', () {
    final seen = seenOf(
      _state([
        torrent('a', name: 'Alpha'),
        torrent('b', name: 'Bravo', state: .seeding, progress: 1),
        torrent('c', name: 'Charlie', state: .error, errorText: 'gone'),
      ]),
    );
    expect(seen, const SeenItems(done: {'b'}, failed: {'c'}, other: {'a'}));

    final now = _state([
      torrent('a', name: 'Alpha', state: .seeding, progress: 1),
      torrent('b', name: 'Bravo', state: .seeding, progress: 1),
      torrent('c', name: 'Charlie', state: .error, errorText: 'gone'),
      torrent('d', name: 'Echo'),
    ]);

    expect(_describe(noticesSince(_nas, seen, now)), [
      'finished Alpha',
      'added Echo',
    ]);
    expect(
      SeenItems.fromJson(seen.toJson()),
      seen,
      reason: 'it survives storing',
    );
  });
}
