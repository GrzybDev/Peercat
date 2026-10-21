part of 'add_review.dart';

/// A server's check of a links group, while the review shows the group.
final class LinkCheck {
  /// Creates the check's state.
  ///
  /// [id] the check's id, as the server gave it.
  /// [found] the packages and links found so far.
  /// [running] whether the server is still checking.
  const new({required this.id, required this.found, required this.running});

  /// The check's id, as the server gave it.
  final String id;

  /// The packages and links found so far.
  final List<LinkGrabberPackage> found;

  /// Whether the server is still checking.
  final bool running;

  /// Every link found so far.
  Iterable<HosterLink> get links => found.expand((package) => package.links);

  /// How many links the check counts: those found, and while it runs at
  /// least those it was given.
  ///
  /// [given] how many links the check was given.
  int total(int given) => running ? max(links.length, given) : links.length;
}

/// The check of a links group on a server that checks links, by server
/// profile id and group; null while the server cannot check, and once a
/// check that found nothing in its time gave way to the plain add.
final AsyncNotifierProviderFamily<
  LinkCheckNotifier,
  LinkCheck?,
  (String, LinksGroup)
>
linkCheckProvider = AsyncNotifierProvider.autoDispose.family(
  LinkCheckNotifier.new,
);

/// Checks a links group and follows the check; the links it leaves on the
/// server go away with the review unless they were added.
class LinkCheckNotifier extends AsyncNotifier<LinkCheck?> {
  /// Creates the notifier.
  ///
  /// [_key] the server profile's id and the group.
  new(this._key);

  final (String, LinksGroup) _key;

  static const _every = Duration(seconds: 1);

  // Hosts that never answer would keep a check going without end.
  static const _longest = Duration(seconds: 30);

  var _kept = false;

  @override
  Future<LinkCheck?> build() async {
    final (serverId, group) = _key;
    // A check starts once the server answers and then goes on through a
    // blip in the connection, as it runs on the server; each call takes the
    // session's client of the moment.
    if (!ref.read(sessionProvider(serverId)).isConnected) {
      ref.watch(sessionProvider(serverId).select((state) => state.isConnected));
      return null;
    }
    final session = ref.read(sessionProvider(serverId).notifier);
    if (session.client is! LinkCheckSource) return null;
    LinkCheckSource source() => switch (session.client) {
      final LinkCheckSource source => source,
      _ => throw const Unreachable('Not connected'),
    };
    String? id;
    Timer? next;
    var alive = true;
    void drop() {
      final check = id;
      id = null;
      if (check != null && !_kept) {
        unawaited(
          Future.sync(() => source().dropCheck(check))
              .catchError((Object _) {}),
        );
      }
    }

    ref.onDispose(() {
      alive = false;
      next?.cancel();
      drop();
    });
    final check = await source().checkLinks(group.links);
    id = check;
    if (!alive) {
      drop();
      return null;
    }
    final clock = ref.read(clockProvider);
    final until = clock().add(_longest);
    var last = LinkCheck(id: check, found: const [], running: true);
    Future<LinkCheck?> read() async {
      try {
        final found = await source().checked(check);
        last = LinkCheck(
          id: check,
          found: found.packages,
          running: found.collecting,
        );
      } on ClientFailure {
        // The check goes on through a blip and is asked again.
      }
      if (!last.running || clock().isBefore(until)) return last;
      // A check that found nothing in its time gives way to the plain add,
      // whose choices then reach what the server finds later.
      if (last.found.isEmpty && !_kept) {
        drop();
        return null;
      }
      return LinkCheck(id: check, found: last.found, running: false);
    }

    void follow() => next = Timer(_every, () async {
      final now = await read();
      if (!alive) return;
      state = AsyncData(now);
      if (now?.running ?? false) follow();
    });

    final first = await read();
    if (alive && (first?.running ?? false)) follow();
    return first;
  }

  /// Keeps the check's links on the server when the review goes away, as
  /// they are being added.
  void keep() => _kept = true;

  /// Lets the review drop the check's links again, as adding them failed.
  void release() => _kept = false;
}

/// What the review chose of a check: offline links start unchosen.
extension on _Draft {
  bool picked(HosterLink link) =>
      !(hideOffline && link.availability == .offline) &&
      (picks[link.id] ?? link.availability != .offline);

  CheckedLinks checkedLinks(LinkCheck check) => CheckedLinks(
    check.id,
    skipped: {
      for (final link in check.links)
        if (!picked(link)) link.id,
    },
    packageNames: packageNames,
  );
}

class _CheckSummary extends StatelessWidget {
  const new({
    required this.check,
    required this.expected,
    required this.onRemoveOffline,
  });

  final LinkCheck check;
  final int expected;
  final VoidCallback? onRemoveOffline;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final links = check.links.toList();
    int count(LinkAvailability availability) =>
        links.where((link) => link.availability == availability).length;
    final online = count(.online);
    final offline = count(.offline);
    final unknown = count(.unknown);
    final total = check.total(expected);
    final done = check.running ? online + offline : links.length;
    final counts = [
      if (online > 0) strings.linksOnline(online),
      if (unknown > 0 && !check.running) strings.linksUnknown(unknown),
      if (offline > 0) strings.linksGone(offline),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: BorderRadius.circular(Radii.group),
      ),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      strings.linksChecked(done, total),
                      style: text.titleSmall!.copyWith(color: colors.ink),
                    ),
                    if (counts.isNotEmpty)
                      Text(
                        counts.join(' · '),
                        style: text.bodySmall!.copyWith(color: colors.muted),
                      ),
                  ],
                ),
              ),
              if (onRemoveOffline != null)
                TextButton(
                  onPressed: onRemoveOffline,
                  child: Text(strings.removeOffline),
                ),
            ],
          ),
          if (check.running)
            LinearProgressIndicator(
              // Until the first answer the bar only says the check runs.
              value: done == 0 ? null : done / total,
              borderRadius: BorderRadius.circular(2),
            ),
        ],
      ),
    );
  }
}

class _CheckedPackage extends StatelessWidget {
  const new({
    required this.package,
    required this.name,
    required this.links,
    required this.onRename,
  });

  final LinkGrabberPackage package;
  final String name;
  final int links;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        spacing: 10,
        children: [
          const SizedBox(width: 8),
          Icon(Symbols.inventory_2_rounded, color: colors.muted),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: text.titleSmall!.copyWith(color: colors.ink),
                ),
                Text(
                  [
                    strings.linkCount(links),
                    if (package.sizeBytes case final size? when size > 0)
                      Formats.of(context).bytes(size),
                  ].join(' · '),
                  style: text.bodySmall!.copyWith(color: colors.muted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: strings.renamePackage,
            onPressed: onRename,
            icon: const Icon(Symbols.edit_rounded),
          ),
        ],
      ),
    );
  }
}

class _Availability extends StatelessWidget {
  const new({required this.availability, required this.checking});

  final LinkAvailability availability;
  final bool checking;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final (icon, label, color) = switch (availability) {
      .online => (
        Symbols.check_circle_rounded,
        strings.linkOnline,
        colors.good,
      ),
      .offline => (Symbols.link_off_rounded, strings.stateOffline, colors.bad),
      .unknown when checking => (
        Symbols.hourglass_rounded,
        strings.linkChecking,
        colors.muted,
      ),
      .unknown => (Symbols.help_rounded, strings.linkUnknown, colors.muted),
    };
    return Row(
      mainAxisSize: .min,
      spacing: 4,
      children: [
        Icon(icon, size: 18, color: color, fill: 1),
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium!
              .copyWith(color: color),
        ),
      ],
    );
  }
}
