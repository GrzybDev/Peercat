import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/jdownloader/jdownloader_mapping.dart';
import 'package:peercat/domain/item.dart';

final _now = DateTime.utc(2026, 10, 20, 12);

HosterLink _link(
  Map<String, Object?> status, {
  bool enabled = true,
  Map<String, Object?> fields = const {},
}) => linkOf(
  {
    'uuid': 1792450320101,
    'packageUUID': 1792450381540,
    'name': 'whiskers.part1.rar',
    'enabled': ?(enabled ? true : null),
    'advancedStatus': status,
    ...fields,
  },
  serverId: 'desk',
  now: _now,
);

Map<String, Object?> _status(String id, {String? label}) => {
  'id': id,
  'label': label ?? id,
  'iconKey': 'help',
};

void main() {
  group('a link', () {
    test('without "enabled" is disabled, as JDownloader leaves out false', () {
      final link = _link({
        'PluginProgress': _status('DOWNLOAD'),
      }, enabled: false);

      expect(link.state, ItemState.stopped);
      expect(link.enabled, isFalse);
    });

    test('being unpacked or converted is extracting', () {
      for (final status in [
        {'ExtractionStatus': _status('RUNNING')},
        {'PluginProgress': _status('EXTRACTION')},
        {'PluginProgress': _status('FFMPEG')},
        {'PluginProgress': _status('FLV_FIXER')},
        {'PluginProgress': _status('CONVERT')},
        {'PluginProgress': _status('MOVE_FILE')},
      ]) {
        expect(_link(status).state, ItemState.extracting, reason: '$status');
      }
    });

    test('that failed, went offline or broke its plugin is an error', () {
      for (final id in ['FAILED', 'FAILED_CRC32', 'OFFLINE', 'PLUGIN_DEFECT']) {
        final link = _link({
          'FinalLinkState': _status(id, label: 'Label of $id'),
        });

        expect(link.state, ItemState.error, reason: id);
        expect(link.errorText, 'Label of $id');
      }
    });

    test('finished but not unpacked is finished with the unpacking error', () {
      final link = _link(
        {
          'FinalLinkState': _status('FINISHED'),
          'ExtractionStatus': _status('ERROR_PW', label: 'Wrong password'),
        },
        fields: {'finished': true},
      );

      expect(link.state, ItemState.finished);
      expect(link.errorText, 'Wrong password');
    });

    test('finished from this or another mirror is finished', () {
      expect(
        _link({'FinalLinkState': _status('FINISHED_MIRROR')}).state,
        ItemState.finished,
      );
      expect(_link({}, fields: {'finished': true}).state, ItemState.finished);
    });

    test('loading data is downloading, with speed and time left', () {
      final link = _link(
        {'PluginProgress': _status('DOWNLOAD')},
        fields: {
          'running': true,
          'bytesTotal': 31457280,
          'bytesLoaded': 7385088,
          'speed': 40738,
          'eta': 585,
        },
      );

      expect(link.state, ItemState.downloading);
      expect(link.downloadRate, 40738);
      expect(link.doneBytes, 7385088);
      expect(link.eta, const Duration(seconds: 585));
    });

    test('waiting for a captcha or another answer waits for the user', () {
      for (final id in ['CAPTCHA', 'WAIT_CAPTCHA_SLOT', 'USERIO']) {
        expect(
          _link({'PluginProgress': _status(id)}).state,
          ItemState.waitingForUser,
          reason: id,
        );
      }
    });

    test('in a wait time of the host waits for the host until its end', () {
      final byEta = _link({
        'PluginProgress': {..._status('WAIT'), 'eta': 95},
      });
      final byProgress = _link({
        'PluginProgress': {
          ..._status('WAIT'),
          'current': 15000,
          'total': 60000,
        },
      });

      expect(byEta.state, ItemState.waitingForHost);
      expect(byEta.waitUntil, _now.add(const Duration(seconds: 95)));
      expect(byProgress.waitUntil, _now.add(const Duration(seconds: 45)));
    });

    test('checking its checksum is verifying', () {
      expect(
        _link({'PluginProgress': _status('HASH')}).state,
        ItemState.verifying,
      );
    });

    test('held back by a condition waits for the host, counting down', () {
      final busy = _link({
        'ConditionalSkipReason': {
          ..._status('WaitingSkipReason', label: '503-Service Unavailable'),
          'cause': 'FILE_TEMP_UNAVAILABLE',
          'timeout': 894131,
        },
        'AvailableStatus': _status('UNCHECKABLE'),
      });
      final account = _link({
        'ConditionalSkipReason': _status('WaitForAccountSkipReason'),
      });

      expect(busy.state, ItemState.waitingForHost);
      expect(busy.waitUntil, _now.add(const Duration(milliseconds: 894131)));
      expect(
        busy.rawState,
        'ConditionalSkipReason: WaitingSkipReason (FILE_TEMP_UNAVAILABLE), '
        'AvailableStatus: UNCHECKABLE',
      );
      expect(account.state, ItemState.waitingForHost);
      expect(account.waitUntil, isNull);
    });

    test(
      'skipped by the user is stopped, skipped by a problem is an error',
      () {
        expect(
          _link({'SkipReason': _status('MANUAL')}).state,
          ItemState.stopped,
        );
        expect(
          _link({'SkipReason': _status('CAPTCHA')}).state,
          ItemState.stopped,
        );
        expect(_link({}, fields: {'skipped': true}).state, ItemState.stopped);

        final noAccount = _link({
          'SkipReason': _status('NO_ACCOUNT', label: 'No premium account'),
        });
        expect(noAccount.state, ItemState.error);
        expect(noAccount.errorText, 'No premium account');
      },
    );

    test('starting without progress yet is downloading', () {
      final link = _link(
        {
          'SingleDownloadController': {
            'iconKey': 'run',
            'label': 'Starting...',
          },
        },
        fields: {'running': true},
      );

      expect(link.state, ItemState.downloading);
      expect(link.rawState, 'SingleDownloadController');
    });

    test('with nothing going on is queued', () {
      final link = _link({'AvailableStatus': _status('TRUE')});

      expect(link.state, ItemState.queued);
      expect(link.availability, LinkAvailability.online);
    });

    test('of the link grabber has an id the link grabber methods know', () {
      final link = linkOf(
        {'uuid': 1792451263135, 'availability': 'OFFLINE'},
        serverId: 'desk',
        now: _now,
        inLinkGrabber: true,
      );

      expect(
        link.id,
        const ItemId('desk', '${linkGrabberPrefix}1792451263135'),
      );
      expect(link.availability, LinkAvailability.offline);
      expect(link.state, ItemState.stopped, reason: 'switched off');
      expect(
        linkOf(
          {'uuid': 1792451263136, 'enabled': true},
          serverId: 'desk',
          now: _now,
          inLinkGrabber: true,
        ).state,
        ItemState.collected,
      );
    });
  });

  group('a package of the link grabber', () {
    HosterLink link(int uuid, {int? size, bool enabled = true}) => linkOf(
      {
        'uuid': uuid,
        'availability': uuid.isEven ? 'ONLINE' : 'OFFLINE',
        'bytesTotal': ?size,
        'enabled': enabled,
        'addedDate': 1792451260000 + uuid,
      },
      serverId: 'desk',
      now: _now,
      inLinkGrabber: true,
    );
    final json = {
      'uuid': 1792451263100,
      'name': 'Photography course',
      'childCount': 3,
      'bytesTotal': 3000,
      'saveTo': '/output/Photography course',
    };

    test('waits for a start with the size JDownloader sums up, and tells '
        'its links in the raw state', () {
      final item = collectedPackageOf(json, [
        link(2, size: 1000),
        link(3),
        link(4, size: 2000, enabled: false),
      ], serverId: 'desk');

      expect(
        item.id,
        const ItemId('desk', '${linkGrabberPrefix}1792451263100'),
      );
      expect(item.state, ItemState.collected);
      expect(item.sizeBytes, 3000);
      expect(item.progress, isNull);
      expect(item.addedAt, DateTime.fromMillisecondsSinceEpoch(1792451260002));
      expect(item.rawState, 'LinkGrabber: ONLINE 2, OFFLINE 1, UNKNOWN 0');
    });

    test('with some links left out sums up the enabled ones it shows, and '
        'checks only while some are unknown', () {
      final item = collectedPackageOf(
        json,
        [link(2, size: 1000), link(4, size: 2000, enabled: false)],
        serverId: 'desk',
        checking: true,
      );

      expect(item.sizeBytes, 1000);
      expect((item.extras as PackageExtras).checking, isFalse);
    });
  });

  group('a package', () {
    HosterLink inState(ItemState state, {bool enabled = true}) => HosterLink(
      id: ItemId('desk', '${state.index}'),
      name: state.name,
      state: state,
      rawState: 'raw ${state.name}',
      enabled: enabled,
      errorText: state == .error ? 'File not found' : null,
    );

    ItemState stateOf(List<ItemState> states) =>
        packageStateOf([for (final state in states) inState(state)], {}).$1;

    test('is extracting while any link is', () {
      expect(
        stateOf([.downloading, .error, .extracting]),
        ItemState.extracting,
      );
    });

    test('shows an error only when nothing else moves', () {
      expect(stateOf([.finished, .error, .queued]), ItemState.error);
      expect(stateOf([.error, .downloading]), ItemState.downloading);
      expect(stateOf([.error, .waitingForHost]), ItemState.waitingForHost);
    });

    test('is finished when every enabled link is', () {
      final missingPart = inState(.error, enabled: false);

      expect(stateOf([.finished, .finished]), ItemState.finished);
      expect(
        packageStateOf([inState(.finished), missingPart], {}).$1,
        ItemState.finished,
      );
    });

    test(
      'ranks downloading over waiting for the user, the host and checks',
      () {
        expect(
          stateOf([.verifying, .waitingForHost, .waitingForUser, .downloading]),
          ItemState.downloading,
        );
        expect(
          stateOf([.verifying, .waitingForHost, .waitingForUser]),
          ItemState.waitingForUser,
        );
        expect(
          stateOf([.queued, .verifying, .waitingForHost]),
          ItemState.waitingForHost,
        );
        expect(stateOf([.queued, .verifying]), ItemState.verifying);
      },
    );

    test('is stopped when nothing is left to do but skipped links', () {
      expect(stateOf([.finished, .stopped]), ItemState.stopped);
      expect(
        packageStateOf([inState(.queued, enabled: false)], {}).$1,
        ItemState.stopped,
      );
      expect(stateOf([.finished, .stopped, .queued]), ItemState.queued);
    });

    test('without links follows its own flags', () {
      expect(packageStateOf([], {'finished': true}).$1, ItemState.finished);
      expect(packageStateOf([], {'running': true}).$1, ItemState.downloading);
      expect(packageStateOf([], {}).$1, ItemState.queued);
    });

    test('takes its raw state and error from the link that decided', () {
      final item = packageOf(
        {
          'uuid': 1792450381540,
          'name': 'Peercat samples',
          'bytesTotal': 4065536,
          'bytesLoaded': 4065536,
          'eta': -2147483648,
          'finished': true,
          'saveTo': '/output/Peercat samples',
          'hosts': ['peercat-jd-files'],
        },
        [inState(.finished), inState(.error)],
        serverId: 'desk',
      );

      expect(item.state, ItemState.error);
      expect(item.errorText, 'File not found');
      expect(item.rawState, 'raw error');
      expect(item.progress, 1);
      expect(item.eta, isNull, reason: 'JDownloader sends infinity as minimum');
      expect(item.savePath, '/output/Peercat samples');
    });

    test('of empty files has no progress rather than a division by zero', () {
      final item = packageOf(
        {'uuid': 1792450381540, 'bytesTotal': 0, 'bytesLoaded': 0},
        const [],
        serverId: 'desk',
      );

      expect(item.progress, isNull);
    });
  });

  group('a captcha', () {
    test('tells its kind, its host, its package and when it expires', () {
      final captcha = captchaOf(
        {
          'id': 1792452000001,
          'hoster': 'files.example.org',
          'link': 1792450320101,
          'type': 'ClickCaptchaChallenge',
          'challengeType': 'ClickCaptchaChallenge',
          'explain': 'Click the cat',
          'timeout': 300000,
          'remaining': 240000,
          'created': 1792451940000,
        },
        serverId: 'desk',
        now: _now,
        packageOfLink: (link) =>
            link == 1792450320101 ? const ItemId('desk', '17') : null,
      );

      expect(captcha.kind, CaptchaKind.click);
      expect(captcha.host, 'files.example.org');
      expect(captcha.item, const ItemId('desk', '17'));
      expect(captcha.expiresAt, _now.add(const Duration(minutes: 4)));
      expect(captcha.explanation, 'Click the cat');
    });

    test('of every challenge type gets the kind the solving screen needs', () {
      CaptchaKind kindOf(String type) => captchaOf(
        {'id': 1, 'challengeType': type, 'timeout': 1000},
        serverId: 'desk',
        now: _now,
        packageOfLink: (_) => null,
      ).kind;

      expect(kindOf('BasicCaptchaChallenge'), CaptchaKind.text);
      expect(kindOf('ImageCaptchaChallenge'), CaptchaKind.text);
      expect(kindOf('MultiClickCaptchaChallenge'), CaptchaKind.multiClick);
      expect(kindOf('RecaptchaV2Challenge'), CaptchaKind.browser);
      expect(kindOf('HCaptchaChallenge'), CaptchaKind.browser);
      expect(kindOf('CutCaptchaChallenge'), CaptchaKind.other);
    });
  });

  test('an archive tells its parts, its password and how unpacking went', () {
    final archive = archiveOf(
      {
        'archiveId': '57fdecf9',
        'archiveName': 'whiskers',
        'controllerId': -1,
        'controllerStatus': 'NA',
        'states': {
          'whiskers.part1.rar': 'COMPLETE',
          'whiskers.part2.rar': 'INCOMPLETE',
          'whiskers.part3.rar': 'MISSING',
        },
        'type': 'RAR_MULTI',
      },
      {
        'archiveId': '57fdecf9',
        'passwords': ['whiskers-in-boots'],
      },
      {'whiskers.part1.rar': 'ERROR_PW', 'whiskers.part2.rar': 'NA'},
    );

    expect(archive.state, ExtractionState.wrongPassword);
    expect(archive.password, 'whiskers-in-boots');
    expect(archive.parts, {
      'whiskers.part1.rar': ArchivePartState.complete,
      'whiskers.part2.rar': ArchivePartState.incomplete,
      'whiskers.part3.rar': ArchivePartState.missing,
    });
  });

  test('an account with its traffic used up keeps its limit, while -1 '
      'means no limit and no end', () {
    Map<String, Object?> account(Map<String, Object?> fields) => {
      'uuid': 1792400000001,
      'hostname': 'cloud.example.net',
      'username': 'whiskers',
      'enabled': true,
      'valid': true,
      ...fields,
    };

    final used = accountOf(
      account({
        'validUntil': 1798675200000,
        'trafficLeft': 0,
        'trafficMax': 10000000000,
      }),
    );
    final unlimited = accountOf(
      account({'validUntil': -1, 'trafficLeft': -1, 'trafficMax': -1}),
    );

    expect(used.problem, isNull);
    expect(used.trafficLeft, 0);
    expect(used.trafficMax, 10000000000);
    expect(used.validUntil, DateTime.utc(2026, 12, 31));
    expect(unlimited.trafficLeft, isNull);
    expect(unlimited.trafficMax, isNull);
    expect(unlimited.validUntil, isNull);
  });
}
