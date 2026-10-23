import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/demo/demo_client.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';

void main() {
  test('the sample JDownloader has a package waiting for a start, whose '
      'priority its links take too, which moves to the downloads under a '
      'new id with its priority and leaves its unavailable link, and an add '
      'without a start waits too', () async {
    final now = DateTime.utc(2026, 10, 23, 9);
    final client = DemoClient(
      serverId: 'computer',
      server: .computer,
      clock: () => now,
    );
    await client.connect();
    List<DownloadItem> collected(List<DownloadItem> items) => [
      for (final item in items)
        if (item.state == .collected) item,
    ];
    List<HosterLink> links(DownloadItem item) =>
        (item.extras as PackageExtras).links;

    final [listed] = collected((await client.poll()).items);
    expect(links(listed).where((link) => link.availability == .offline), [
      isA<HosterLink>(),
    ]);

    await client.execute(SetPackagesPriority([listed.id], .high));
    final [course] = collected((await client.poll()).items);
    expect((course.extras as PackageExtras).priority, HosterPriority.high);
    expect(
      links(course).map((link) => link.priority),
      everyElement(HosterPriority.high),
    );

    await client.execute(StartItems([course.id]));
    final items = (await client.poll()).items;
    final [left] = collected(items);
    final started = items.lastWhere((item) => item.name == course.name);
    expect(left.id, course.id);
    expect(links(left).single.availability, LinkAvailability.offline);
    expect(started.id, isNot(course.id));
    expect(started.state, isNot(ItemState.collected));
    expect(links(started), hasLength(links(course).length - 1));
    expect((started.extras as PackageExtras).priority, HosterPriority.high);

    await client.add(
      AddLinks([
        Uri.parse('https://cloud.example.net/f/9/atlas.zip'),
      ], startPaused: true),
    );
    expect(collected((await client.poll()).items), hasLength(2));
  });
}
