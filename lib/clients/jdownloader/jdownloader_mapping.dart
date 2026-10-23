import 'package:collection/collection.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server_settings.dart';

/// Starts the ids of packages and links in the link grabber, which
/// JDownloader handles with methods of their own.
const linkGrabberPrefix = 'grabber/';

/// The fields of a package that the list shows.
const packageFields = {
  'bytesLoaded': true,
  'bytesTotal': true,
  'comment': true,
  'enabled': true,
  'eta': true,
  'finished': true,
  'hosts': true,
  'priority': true,
  'running': true,
  'saveTo': true,
  'speed': true,
  'status': true,
};

/// The fields of a link that its state and the list need.
const linkFields = {
  'addedDate': true,
  'advancedStatus': true,
  'bytesLoaded': true,
  'bytesTotal': true,
  'enabled': true,
  'eta': true,
  'extractionStatus': true,
  'finished': true,
  'finishedDate': true,
  'host': true,
  'priority': true,
  'running': true,
  'skipped': true,
  'speed': true,
  'status': true,
};

/// The fields of a package in the link grabber that the list shows; its
/// counts make the package's answer change with its links' availability.
const collectedPackageFields = {
  'availableOfflineCount': true,
  'availableOnlineCount': true,
  'availableTempUnknownCount': true,
  'availableUnknownCount': true,
  'bytesTotal': true,
  'childCount': true,
  'comment': true,
  'enabled': true,
  'hosts': true,
  'priority': true,
  'saveTo': true,
};

/// The fields of a link in the link grabber that the list needs.
const collectedLinkFields = {
  'addedDate': true,
  'availability': true,
  'bytesTotal': true,
  'enabled': true,
  'host': true,
  'jobUUID': true,
  'priority': true,
};

/// Reads a link of the download list or of the link grabber.
///
/// [json] the link as JDownloader reports it; absent flags are false, as
/// JDownloader leaves out values equal to their defaults.
/// [serverId] the server the link belongs to.
/// [now] when the answer arrived, for wait countdowns.
/// [inLinkGrabber] whether the link waits in the link grabber, where it
/// has no download state yet.
HosterLink linkOf(
  Map<String, Object?> json, {
  required String serverId,
  required DateTime now,
  bool inLinkGrabber = false,
}) {
  final status = _statuses(json['advancedStatus']);
  final (state, problem, wait) = inLinkGrabber
      ? (
          json['enabled'] == true ? ItemState.collected : ItemState.stopped,
          null,
          null,
        )
      : _linkState(json, status);
  final bytesTotal = _positive(json['bytesTotal']);
  return HosterLink(
    id: ItemId(
      serverId,
      '${inLinkGrabber ? linkGrabberPrefix : ''}${json['uuid']}',
    ),
    // A link keeps its id when it moves to the download list, without the
    // mark of the link grabber.
    startedId: inLinkGrabber ? ItemId(serverId, '${json['uuid']}') : null,
    name: json['name'] as String? ?? '',
    state: state,
    rawState: _rawStateOf(status),
    statusText: json['status'] as String? ?? '',
    host: json['host'] as String?,
    url: json['url'] as String?,
    sizeBytes: bytesTotal,
    doneBytes: bytesTotal == null ? null : _int(json['bytesLoaded']),
    downloadRate: _speed(json),
    eta: state == .downloading ? _seconds(json['eta']) : null,
    waitUntil: wait == null ? null : now.add(wait),
    enabled: json['enabled'] == true,
    priority: priorityOf(json['priority']),
    availability: _availabilityOf(json, status),
    errorText: problem,
    addedAt: _date(json['addedDate']),
    finishedAt: _date(json['finishedDate']),
  );
}

/// Returns a link with the bytes and speed that JDownloader's polling reports
/// while the link transfers; it keeps its time left, as the polling's "eta"
/// of a link is its finish date.
///
/// [link] the link as the last read of the list gave it.
/// [json] the link's entry in the download progress of polling/poll.
HosterLink withLiveProgress(HosterLink link, Map<String, Object?> json) =>
    link.withProgress(
      doneBytes: link.sizeBytes == null ? null : _int(json['done']),
      downloadRate: _speed(json),
    );

/// Reads a package of the download list with its links.
///
/// [json] the package as JDownloader reports it.
/// [links] the package's links, in their order.
/// [serverId] the server the package belongs to.
DownloadItem packageOf(
  Map<String, Object?> json,
  List<HosterLink> links, {
  required String serverId,
}) {
  final (state, deciding) = packageStateOf(links, json);
  final bytesTotal = _positive(json['bytesTotal']);
  final bytesLoaded = _int(json['bytesLoaded']);
  final added = links.map((link) => link.addedAt).nonNulls;
  final finished = links.map((link) => link.finishedAt).nonNulls;
  return DownloadItem(
    id: ItemId(serverId, '${json['uuid']}'),
    name: json['name'] as String? ?? '',
    state: state,
    rawState: deciding?.rawState ?? json['status'] as String? ?? '',
    extras: PackageExtras(
      hosts: [...?(json['hosts'] as List?)?.whereType<String>()],
      links: links,
      priority: priorityOf(json['priority']),
      comment: json['comment'] as String?,
    ),
    progress: bytesTotal == null || bytesTotal == 0 || bytesLoaded == null
        ? null
        : (bytesLoaded / bytesTotal).clamp(0, 1).toDouble(),
    sizeBytes: bytesTotal,
    doneBytes: bytesTotal == null ? null : bytesLoaded,
    downloadRate: _speed(json),
    eta: state == .downloading ? _seconds(json['eta']) : null,
    addedAt: added.isEmpty ? null : added.min,
    finishedAt: state == .finished && finished.isNotEmpty ? finished.max : null,
    savePath: json['saveTo'] as String?,
    errorText: state == .error ? deciding?.errorText : null,
  );
}

/// Reads a package of the link grabber with the links it shows.
///
/// [json] the package as JDownloader reports it.
/// [links] the package's links that are shown, in their order.
/// [serverId] the server the package belongs to.
/// [checking] whether JDownloader is still finding out the availability of
/// links.
DownloadItem collectedPackageOf(
  Map<String, Object?> json,
  List<HosterLink> links, {
  required String serverId,
  bool checking = false,
}) {
  int count(LinkAvailability availability) =>
      links.where((link) => link.availability == availability).length;
  final added = links.map((link) => link.addedAt).nonNulls;
  // JDownloader's size counts mirrors once and only enabled links; with
  // some links left out, the shown ones are summed instead.
  final whole = links.length == _int(json['childCount']);
  final enabled = links.where((link) => link.enabled).toList();
  final sizes = (enabled.isEmpty ? links : enabled).map((l) => l.sizeBytes);
  return DownloadItem(
    id: ItemId(serverId, '$linkGrabberPrefix${json['uuid']}'),
    name: json['name'] as String? ?? '',
    state: .collected,
    rawState:
        'LinkGrabber: ONLINE ${count(.online)}, OFFLINE ${count(.offline)}, '
        'UNKNOWN ${count(.unknown)}',
    extras: PackageExtras(
      hosts: [...?(json['hosts'] as List?)?.whereType<String>()],
      links: links,
      priority: priorityOf(json['priority']),
      comment: json['comment'] as String?,
      checking: checking && count(.unknown) > 0,
    ),
    sizeBytes: whole
        ? _positive(json['bytesTotal'])
        : sizes.nonNulls.isEmpty
        ? null
        : sizes.nonNulls.sum,
    addedAt: added.isEmpty ? null : added.min,
    savePath: json['saveTo'] as String?,
  );
}

/// Sums up the states of a package's links into the package's state.
///
/// Disabled links do not count, so disabling a missing part lets the package
/// finish without it.
///
/// [links] the package's links.
/// [json] the package as JDownloader reports it, for a package without
/// links.
///
/// Returns the state and the link that decided it.
(ItemState, HosterLink?) packageStateOf(
  List<HosterLink> links,
  Map<String, Object?> json,
) {
  if (links.isEmpty) {
    return (
      json['finished'] == true
          ? ItemState.finished
          : json['running'] == true
          ? ItemState.downloading
          : ItemState.queued,
      null,
    );
  }
  final counted = links.where((link) => link.enabled).toList();
  if (counted.isEmpty) return (.stopped, links.first);
  HosterLink? inState(ItemState state) =>
      counted.firstWhereOrNull((link) => link.state == state);
  if (inState(.extracting) case final link?) return (.extracting, link);
  final active = _activeStates.map(inState).nonNulls.firstOrNull;
  if (active == null) {
    if (inState(.error) case final link?) return (.error, link);
  }
  if (counted.every((link) => link.state == .finished)) {
    return (.finished, counted.first);
  }
  if (active != null) return (active.state, active);
  if (counted.every(
    (link) => link.state == .stopped || link.state == .finished,
  )) {
    return (.stopped, inState(.stopped));
  }
  return (.queued, inState(.queued));
}

const List<ItemState> _activeStates = [
  ItemState.downloading,
  ItemState.waitingForUser,
  ItemState.waitingForHost,
  ItemState.verifying,
];

/// Reads JDownloader's priority name.
///
/// [value] the name, or null for the default.
HosterPriority priorityOf(Object? value) => switch (value) {
  'HIGHEST' => .highest,
  'HIGHER' => .higher,
  'HIGH' => .high,
  'LOW' => .low,
  'LOWER' => .lower,
  'LOWEST' => .lowest,
  _ => .normal,
};

/// Returns JDownloader's name for a priority.
///
/// [priority] the priority.
String priorityName(HosterPriority priority) => switch (priority) {
  .highest => 'HIGHEST',
  .higher => 'HIGHER',
  .high => 'HIGH',
  .normal => 'DEFAULT',
  .low => 'LOW',
  .lower => 'LOWER',
  .lowest => 'LOWEST',
};

/// Reads a captcha job.
///
/// [json] the job as JDownloader reports it.
/// [serverId] the server the captcha belongs to.
/// [now] when the answer arrived.
/// [packageOfLink] finds the package of a link, by the link's id.
CaptchaRequest captchaOf(
  Map<String, Object?> json, {
  required String serverId,
  required DateTime now,
  required ItemId? Function(int link) packageOfLink,
}) {
  final type = json['challengeType'] as String? ?? json['type'] as String?;
  final remaining = _int(json['remaining']);
  final created = _date(json['created']);
  final timeout = _int(json['timeout']) ?? 0;
  final link = _int(json['link']);
  return CaptchaRequest(
    id: ItemId(serverId, '${json['id']}'),
    kind: switch (type) {
      'BasicCaptchaChallenge' || 'ImageCaptchaChallenge' => .text,
      'ClickCaptchaChallenge' => .click,
      'MultiClickCaptchaChallenge' => .multiClick,
      'RecaptchaV2Challenge' || 'HCaptchaChallenge' => .browser,
      _ => .other,
    },
    host: json['hoster'] as String? ?? '',
    expiresAt: remaining != null
        ? now.add(Duration(milliseconds: remaining))
        : (created ?? now).add(Duration(milliseconds: timeout)),
    rawType: type ?? '',
    item: link == null ? null : packageOfLink(link),
    explanation: json['explain'] as String?,
  );
}

/// Reads a dialog.
///
/// [id] the dialog's id.
/// [json] the dialog as JDownloader reports it, with its properties.
/// [serverId] the server the dialog belongs to.
/// [now] when the dialog was first seen.
/// [answer] the fields of the answer to the dialog's type, by name, with the
/// values to pick for choice fields.
ServerDialog dialogOf(
  int id,
  Map<String, Object?> json, {
  required String serverId,
  required DateTime now,
  required Map<String, DialogField> answer,
}) {
  final properties = switch (json['properties']) {
    final Map<String, Object?> map => map,
    _ => const <String, Object?>{},
  };
  // Dialogs report their properties as text, numbers included.
  final timeout = int.tryParse('${properties['timeout']}');
  return ServerDialog(
    id: ItemId(serverId, '$id'),
    type: json['type'] as String? ?? '',
    title: properties['title'] as String?,
    message: properties['message'] as String?,
    expiresAt: timeout == null || timeout <= 0
        ? null
        : now.add(Duration(milliseconds: timeout)),
    fields: [
      for (final MapEntry(:key, :value) in answer.entries)
        if (!dialogAnswerFlags.contains(key)) value,
    ],
    canRemember: answer.containsKey('dontshowagainselected'),
    properties: properties,
  );
}

/// Reads an archive of a package.
///
/// [json] the archive's status as JDownloader reports it.
/// [settings] the archive's settings, with its passwords, if known.
/// [extraction] the extraction status of the package's files, by file name.
PackageArchive archiveOf(
  Map<String, Object?> json,
  Map<String, Object?>? settings,
  Map<Object?, Object?> extraction,
) {
  final parts = <String, ArchivePartState>{
    if (json['states'] case final Map<String, Object?> states)
      for (final MapEntry(:key, :value) in states.entries)
        key: switch (value) {
          'COMPLETE' => .complete,
          'INCOMPLETE' => .incomplete,
          _ => .missing,
        },
  };
  final results = {for (final part in parts.keys) extraction[part]};
  final passwords = settings?['passwords'];
  return PackageArchive(
    id: json['archiveId'] as String? ?? '',
    name: json['archiveName'] as String? ?? '',
    state: switch (json['controllerStatus']) {
      'RUNNING' => .running,
      'QUEUED' => .queued,
      _ when results.contains('ERROR_PW') => .wrongPassword,
      _ when results.any((result) => '$result'.startsWith('ERR')) => .failed,
      _ when results.contains('RUNNING') => .running,
      _ when results.contains('SUCCESSFUL') => .succeeded,
      _ => .pending,
    },
    parts: parts,
    password:
        settings?['finalPassword'] as String? ??
        (passwords is List ? passwords.whereType<String>().firstOrNull : null),
  );
}

/// The fields of every dialog answer that Peercat fills in itself.
const dialogAnswerFlags = {'closereason', 'dontshowagainselected'};

/// Returns the Java enum a dialog field's type names, or null for other
/// types.
///
/// [type] the type as JDownloader describes it, such as
/// `class org.jdownloader.settings.IfFileExistsAction`.
String? enumClassOf(String type) =>
    type.startsWith('class ') && !type.startsWith('class java.')
    ? type.substring('class '.length)
    : null;

const _postProcessing = {
  'EXTRACTION',
  'FFMPEG',
  'FLV_FIXER',
  'CONVERT',
  'MOVE_FILE',
};
const _userInput = {'CAPTCHA', 'WAIT_CAPTCHA_SLOT', 'USERIO'};
const _statusOrder = [
  'PluginProgress',
  'ConditionalSkipReason',
  'SkipReason',
  'FinalLinkState',
  'ExtractionStatus',
  'SingleDownloadController',
  'AvailableStatus',
  'LinkCrawlerRetry',
];

typedef _Statuses = Map<String, Map<String, Object?>>;

// A link reports several statuses at once, for example a finished download
// being unpacked, so the first matching rule wins.
(ItemState, String?, Duration?) _linkState(
  Map<String, Object?> json,
  _Statuses status,
) {
  String? id(String key) => status[key]?['id'] as String?;
  String? label(String key) => status[key]?['label'] as String?;
  final progress = id('PluginProgress');
  final finalState = id('FinalLinkState') ?? '';
  final extraction = id('ExtractionStatus') ?? json['extractionStatus'];
  if (json['enabled'] != true) return (.stopped, null, null);
  if (extraction == 'RUNNING' || _postProcessing.contains(progress)) {
    return (.extracting, null, null);
  }
  if (finalState.startsWith('FAILED') ||
      finalState == 'OFFLINE' ||
      finalState == 'PLUGIN_DEFECT') {
    return (.error, label('FinalLinkState') ?? finalState, null);
  }
  if (extraction is String && extraction.startsWith('ERR')) {
    return (.finished, label('ExtractionStatus') ?? extraction, null);
  }
  if (json['finished'] == true || finalState.startsWith('FINISHED')) {
    return (.finished, null, null);
  }
  if (progress == 'DOWNLOAD') return (.downloading, null, null);
  if (_userInput.contains(progress)) return (.waitingForUser, null, null);
  if (progress == 'WAIT') {
    return (.waitingForHost, null, _remainingOf(status['PluginProgress']!));
  }
  if (progress == 'HASH') return (.verifying, null, null);
  if (status['ConditionalSkipReason'] case final reason?) {
    final timeout = _int(reason['timeout']);
    return (
      .waitingForHost,
      null,
      timeout == null || timeout < 0 ? null : Duration(milliseconds: timeout),
    );
  }
  final skip = id('SkipReason');
  if (json['skipped'] == true || skip != null) {
    return skip == null || skip == 'MANUAL' || skip == 'CAPTCHA'
        ? (.stopped, null, null)
        : (.error, label('SkipReason') ?? skip, null);
  }
  if (json['running'] == true || progress != null) {
    return (.downloading, null, null);
  }
  return (.queued, null, null);
}

Duration? _remainingOf(Map<String, Object?> progress) {
  final eta = _int(progress['eta']);
  if (eta != null && eta > 0) return Duration(seconds: eta);
  final total = _int(progress['total']);
  final current = _int(progress['current']);
  if (total == null || current == null || total <= current) return null;
  return Duration(milliseconds: total - current);
}

String _rawStateOf(_Statuses status) => [
  for (final key in [
    ..._statusOrder.where(status.containsKey),
    ...status.keys.whereNot(_statusOrder.contains),
  ])
    switch (status[key]!) {
      {'id': final Object id, 'cause': final Object cause} =>
        '$key: $id ($cause)',
      {'id': final Object id} => '$key: $id',
      _ => key,
    },
].join(', ');

LinkAvailability _availabilityOf(Map<String, Object?> json, _Statuses status) =>
    switch (json['availability'] ?? status['AvailableStatus']?['id']) {
      'ONLINE' || 'TRUE' => .online,
      'OFFLINE' || 'FALSE' => .offline,
      _ => .unknown,
    };

_Statuses _statuses(Object? value) => {
  if (value is Map)
    for (final MapEntry(:key, :value) in value.entries)
      if (key is String && value is Map<String, Object?>) key: value,
};

int? _int(Object? value) => value is num ? value.toInt() : null;

int? _positive(Object? value) {
  final number = _int(value);
  return number == null || number < 0 ? null : number;
}

// JDownloader sends -1 for a package or link that has no connection yet.
int _speed(Map<String, Object?> json) => _positive(json['speed']) ?? 0;

Duration? _seconds(Object? value) {
  final seconds = _int(value);
  return seconds == null || seconds <= 0 ? null : Duration(seconds: seconds);
}

DateTime? _date(Object? value) {
  final milliseconds = _int(value);
  return milliseconds == null || milliseconds <= 0
      ? null
      : DateTime.fromMillisecondsSinceEpoch(milliseconds);
}

/// Builds a premium account from JDownloader's description of it.
///
/// [account] the fields `accountsV2/listAccounts` returns.
PremiumAccount accountOf(Map<String, Object?> account) {
  // JDownloader says -1 for what an account has no limit of, and 0 for
  // traffic used up.
  final until = _int(account['validUntil']);
  return PremiumAccount(
    id: '${account['uuid']}',
    host: '${account['hostname'] ?? ''}',
    username: '${account['username'] ?? ''}',
    enabled: account['enabled'] == true,
    problem: switch (account['errorType']) {
      'EXPIRED' => .expired,
      'INVALID' => .invalid,
      'TEMP_DISABLED' => .waiting,
      'PLUGIN_ERROR' => .failed,
      _ => account['valid'] == false ? .failed : null,
    },
    problemText: account['errorString'] as String?,
    validUntil: until == null || until <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(until, isUtc: true),
    trafficLeft: _positive(account['trafficLeft']),
    trafficMax: _positive(account['trafficMax']),
  );
}
