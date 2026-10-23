part of 'jdownloader_client.dart';

/// The packages that wait in JDownloader's link grabber until someone
/// starts them, read only when the numbers of each poll tell they changed.
final class _Collector {
  new(this._client);

  final JDownloaderClient _client;

  // While JDownloader collects or checks links, their numbers change with
  // every poll; the link grabber is read at this pace meanwhile.
  static const _busyPace = Duration(seconds: 15);
  static const _numberKeys = [
    'crawledPackageCount',
    'crawledLinksCount',
    'totalCrawledBytes',
    'crawledStatusOnline',
    'crawledStatusOffline',
    'crawledStatusUnknown',
  ];

  var _packages = const <Map<String, Object?>>[];
  final _links = <int, List<Map<String, Object?>>>{};
  final _seen = <int, String>{};
  // Jobs of Peercat's own whose links stay out of the list, with when they
  // show at the latest; null until the job is released.
  final _hidden = <int, DateTime?>{};
  // Packages whose links are read again although their own answer may not
  // have changed.
  final _touched = <int>{};
  String? _numbers;
  Object? _readState;
  DateTime? _readAt;
  var _stale = true;
  var _busy = false;

  /// Keeps the links of one of Peercat's own jobs out of the list.
  ///
  /// [job] the job's id.
  /// [until] when they show at the latest; null until [release].
  void hide(int job, {DateTime? until}) => _hidden[job] = until;

  /// Shows the links of a job again; the packages that hold them are read
  /// afresh at the next poll.
  ///
  /// [job] the job's id.
  void release(int job) {
    _hidden.remove(job);
    touch([
      for (final MapEntry(key: package, value: links) in _links.entries)
        if (links.any((link) => link['jobUUID'] == job)) package,
    ]);
  }

  /// Has the next poll read every package's links again, as after a new
  /// connection, when anything may have changed meanwhile.
  void markStale() => touch(_links.keys.toList());

  /// Has the next poll read the packages, and the links of those a command
  /// changed, as such a change may leave the numbers as they were.
  ///
  /// [packages] the changed packages' ids in the link grabber.
  void touch(Iterable<int> packages) {
    _stale = true;
    _touched.addAll(packages);
  }

  /// Has the next poll read the packages, and the links of those that hold
  /// the links a command changed.
  ///
  /// [links] the changed links' ids in the link grabber.
  void touchLinks(Iterable<int> links) {
    final changed = links.toSet();
    touch([
      for (final MapEntry(key: package, value: links) in _links.entries)
        if (links.any(
          (link) => changed.contains(JDownloaderClient._uuidOf(link)),
        ))
          package,
    ]);
  }

  /// The packages to show, read again when the poll's numbers changed.
  ///
  /// [numbers] the poll's `aggregatedNumbers`.
  /// [state] the poll's `linkGrabberState`.
  /// [scope] what the poll is for; a hidden one keeps the last packages.
  /// [now] when the poll began.
  /// [restructured] whether the download list's structure changed, as it
  /// does when JDownloader restarts and gives every package and link a new
  /// id while the numbers stay.
  Future<List<DownloadItem>> poll(
    Object? numbers,
    Object? state,
    PollScope scope,
    DateTime now, {
    bool restructured = false,
  }) async {
    final counts = numbers is Map<String, Object?>
        ? numbers
        : const <String, Object?>{};
    if (counts['crawledPackageCount'] case final int count when count > 0) {
      if (restructured) _stale = true;
      final fingerprint = [
        for (final key in _numberKeys) counts[key],
        state,
      ].join(',');
      if (scope == .front && _due(fingerprint, counts, state, now)) {
        await _read(fingerprint, counts, state, now);
      }
    } else {
      _packages = const [];
      _links.clear();
      _seen.clear();
      _touched.clear();
      _numbers = null;
      _readState = null;
      _busy = false;
    }
    _hidden.removeWhere((_, until) => until != null && !now.isBefore(until));
    return [
      for (final package in _packages)
        if (_shown(package, now) case final links when links.isNotEmpty)
          collectedPackageOf(
            package,
            links,
            serverId: _client.serverId,
            checking: _busy,
          ),
    ];
  }

  /// Fetches a package of the link grabber with its links' addresses.
  ///
  /// [package] the package's id in the link grabber.
  /// [now] when the details were asked for.
  Future<PackageDetails> details(int package, DateTime now) async {
    final [packages, links] = await Future.wait([
      _client._call('${JDownloaderClient._grabber}/queryPackages', [
        {
          ...collectedPackageFields,
          'packageUUIDs': [package],
        },
      ]),
      _client._queryLinks('${JDownloaderClient._grabber}/queryLinks', {
        ...collectedLinkFields,
        'url': true,
        'packageUUIDs': [package],
      }),
    ]);
    final json = JDownloaderClient._maps(packages).firstOrNull;
    if (json == null) throw ServerError('No package $package');
    return PackageDetails(
      item: collectedPackageOf(
        json,
        _visible(links! as List<Map<String, Object?>>, now),
        serverId: _client.serverId,
        checking: _busy,
      ),
    );
  }

  /// Moves the links of packages that may download to the download list,
  /// leaving those whose files are gone; disabled links move disabled.
  ///
  /// [packages] the packages' ids in the link grabber.
  ///
  /// Throws [NothingToStart] when none of their links may download, gone
  /// when none of them is left to show, as after JDownloader confirmed the
  /// packages by itself or they were started or removed in its window.
  Future<void> start(List<int> packages) async {
    // Read right before the move: a start held while the server was away
    // can go out before any poll has read the link grabber again.
    final links = [
      for (final link in await _client._queryLinks(
        '${JDownloaderClient._grabber}/queryLinks',
        {'availability': true, 'jobUUID': true, 'packageUUIDs': packages},
      ))
        if (!_hidden.containsKey(link['jobUUID'])) link,
    ];
    final moving = [
      for (final link in links)
        if (link['availability'] != 'OFFLINE') JDownloaderClient._uuidOf(link),
    ];
    // Even a move of nothing has a stopped JDownloader start its whole
    // download queue.
    if (moving.isEmpty) throw NothingToStart(gone: links.isEmpty);
    await _client._call('${JDownloaderClient._grabber}/moveToDownloadlist', [
      moving,
      <int>[],
    ]);
    touch(packages);
  }

  // While JDownloader checks links their numbers change with each poll, so
  // they are read at a pace, and at once when nothing is left to check or
  // the check ended, which may leave links of hosts it cannot check unknown.
  bool _due(
    String fingerprint,
    Map<Object?, Object?> counts,
    Object? state,
    DateTime now,
  ) {
    final changed = fingerprint != _numbers;
    final readAt = _readAt;
    final paced = readAt == null || now.difference(readAt) >= _busyPace;
    final ended = _readState == 'RUNNING' && state != 'RUNNING';
    final busy = _busy && _unknownOf(counts) > 0 && !ended;
    return _stale || (changed && (!busy || paced));
  }

  Future<void> _read(
    String fingerprint,
    Map<Object?, Object?> counts,
    Object? state,
    DateTime now,
  ) async {
    final stale = _stale;
    final touched = {..._touched};
    _stale = false;
    _touched.clear();
    try {
      final unknown = _unknownOf(counts);
      final [packages, collecting] = await Future.wait([
        _client._call('${JDownloaderClient._grabber}/queryPackages', [
          collectedPackageFields,
        ]),
        // Unknown links are not necessarily being checked, as checking can
        // be off in JDownloader.
        if (unknown > 0)
          _client._call('${JDownloaderClient._grabber}/isCollecting')
        else
          Future<Object?>.value(false),
      ]);
      final list = JDownloaderClient._maps(packages);
      final changed = [
        for (final package in list)
          if (touched.contains(JDownloaderClient._uuidOf(package)) ||
              _hasChanged(package))
            JDownloaderClient._uuidOf(package),
      ];
      if (changed.isNotEmpty) {
        final links = groupBy(
          await _client._queryLinks(
            '${JDownloaderClient._grabber}/queryLinks',
            {...collectedLinkFields, 'packageUUIDs': changed},
          ),
          JDownloaderClient._packageUuidOf,
        );
        for (final package in changed) {
          _links[package] = links[package] ?? const [];
        }
      }
      final kept = {
        for (final package in list) JDownloaderClient._uuidOf(package),
      };
      _links.removeWhere((package, _) => !kept.contains(package));
      _seen
        ..clear()
        ..addAll({
          for (final package in list)
            JDownloaderClient._uuidOf(package): jsonEncode(package),
        });
      _packages = list;
      _numbers = fingerprint;
      _readState = state;
      _readAt = now;
      _busy = unknown > 0 && (state == 'RUNNING' || collecting == true);
    } on Object {
      _stale = _stale || stale;
      _touched.addAll(touched);
      rethrow;
    }
  }

  static int _unknownOf(Map<Object?, Object?> counts) =>
      switch (counts['crawledStatusUnknown']) {
        final int unknown => unknown,
        _ => 0,
      };

  bool _hasChanged(Map<String, Object?> package) {
    final uuid = JDownloaderClient._uuidOf(package);
    return !_links.containsKey(uuid) || _seen[uuid] != jsonEncode(package);
  }

  List<HosterLink> _shown(Map<String, Object?> package, DateTime now) =>
      _visible(_links[JDownloaderClient._uuidOf(package)] ?? const [], now);

  List<HosterLink> _visible(List<Map<String, Object?>> links, DateTime now) => [
    for (final link in links)
      if (!_hidden.containsKey(link['jobUUID']))
        linkOf(link, serverId: _client.serverId, now: now, inLinkGrabber: true),
  ];
}
