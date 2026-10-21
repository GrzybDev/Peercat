import 'package:meta/meta.dart';

/// Which theme the app uses.
enum ThemeChoice {
  /// The system's theme.
  system,

  /// Always light.
  light,

  /// Always dark.
  dark,
}

/// The screen Peercat opens on.
enum StartScreen {
  /// The dashboard with speeds, attention and servers.
  dashboard,

  /// The list of every transfer.
  transfers,
}

/// A section of the dashboard that can be hidden and moved.
enum DashboardSection {
  /// The speed chart.
  speed,

  /// What needs attention; it cannot be hidden, only disappears when empty.
  attention,

  /// The active transfers.
  active,

  /// The server cards.
  servers,

  /// The transfers finished since the last visit.
  finished,

  /// The shortcuts for adding.
  quickAdd,
}

/// How much a list row shows.
enum Density {
  /// One line.
  compact,

  /// Two lines.
  standard,

  /// Three lines.
  detailed,
}

/// What lists are sorted by.
enum SortKey {
  /// Items that need a person first, then by state.
  attention,

  /// The name.
  name,

  /// How much is done.
  progress,

  /// The download speed.
  downloadSpeed,

  /// The upload speed.
  uploadSpeed,

  /// The time left.
  eta,

  /// The share ratio.
  ratio,

  /// The size.
  size,

  /// When the item was added.
  added,

  /// The position in the queue, finished items last.
  queue,
}

/// How lists are grouped.
enum Grouping {
  /// One list.
  none,

  /// By server.
  server,

  /// By label.
  label,
}

/// What the transfer screen on a desktop shows.
enum TransfersView {
  /// Rows with a details panel on the right.
  list,

  /// A dense table with a filter panel and a details panel below.
  table,
}

/// A column of the desktop transfer table.
enum TableColumn {
  /// The item's name; always shown.
  name,

  /// The server.
  server,

  /// The size.
  size,

  /// How much is done, as a bar.
  progress,

  /// What the item is doing.
  state,

  /// The peers sending to the server.
  seeds,

  /// The peers receiving from the server.
  peers,

  /// The download speed.
  downloadSpeed,

  /// The upload speed.
  uploadSpeed,

  /// The time left.
  eta,

  /// The share ratio.
  ratio,

  /// When the item was added.
  added,

  /// The place in the queue.
  queue,

  /// The labels.
  labels,

  /// The folder on the server.
  folder,

  /// The tracker or the file hosts.
  tracker,
}

/// How often the data refreshes while the window is hidden.
enum HiddenRefresh {
  /// Every 20 seconds.
  seconds20,

  /// Every minute.
  minute,

  /// Not at all.
  paused,
}

/// How often a phone checks the servers in the background for the
/// notifications, at most; while nothing moves it checks hourly.
enum BackgroundPeriod {
  /// Never.
  off,

  /// Every 15 minutes, as often as Android allows.
  quarterHour,

  /// Every hour.
  hour;

  /// The time between checks, or null for none.
  Duration? get every => switch (this) {
    off => null,
    quarterHour => const Duration(minutes: 15),
    hour => const Duration(hours: 1),
  };
}

/// What closing the window does on a desktop.
enum CloseAction {
  /// Ask each time.
  ask,

  /// Hide the window and keep running in the tray.
  minimize,

  /// End the app.
  quit,
}

/// Where the folder of an added item comes from.
enum DestinationChoice {
  /// The folder last used on the chosen server.
  lastUsed,

  /// The server's default folder.
  serverDefault,
}

/// The kinds of links and files that the system hands over to Peercat.
enum IntakeKind {
  /// `magnet:` links.
  magnet,

  /// `.torrent` files.
  torrent,

  /// JDownloader link containers.
  container,

  /// `.nzb` files.
  nzb,

  /// Metalink files.
  metalink;

  /// The link scheme or the file extensions of the kind, as the system
  /// names them: `magnet` or extensions with their dot.
  List<String> get targets => switch (this) {
    magnet => const ['magnet'],
    torrent => const ['.torrent'],
    container => const ['.dlc', '.ccf', '.rsdf', '.sfdl', '.sft', '.crawljob'],
    nzb => const ['.nzb'],
    metalink => const ['.metalink', '.meta4'],
  };
}

/// The events Peercat can tell about in a notification, the rows of the
/// notification settings.
enum NoticeKind {
  /// A download or a package finished.
  finished,

  /// An item stopped on an error, such as a full disk or a file gone from
  /// its host.
  error,

  /// A tracker answers with an error; torrents only.
  tracker,

  /// A captcha waits to be solved; JDownloader only.
  captcha,

  /// JDownloader asks a question.
  dialog,

  /// The connection to a server was lost, or came back.
  connection,

  /// An item was added, also by another program.
  added;

  /// The events a server tells about until the user chooses.
  static const Set<NoticeKind> defaults = {
    finished,
    error,
    tracker,
    captcha,
    dialog,
    connection,
  };
}

/// The user's choices for the app, kept on this device.
@immutable
final class const AppSettings({
  /// Which theme the app uses.
  final ThemeChoice theme = .system,

  /// Whether the dark theme uses black surfaces, for OLED screens.
  final bool pureBlack = false,

  /// The language code, or null for the system's language.
  final String? language,

  /// The screen Peercat opens on.
  final StartScreen startScreen = .dashboard,

  /// The dashboard's sections in their order.
  final List<DashboardSection> sections = DashboardSection.values,

  /// The dashboard's sections that are hidden.
  final Set<DashboardSection> hiddenSections = const {},

  /// Whether speeds and times left are smoothed.
  final bool averageSpeeds = true,

  /// Whether dates are shown as "3 min ago" instead of in full.
  final bool relativeDates = true,

  /// How often the data refreshes while the app is in front.
  final Duration refresh = const Duration(seconds: 5),

  /// How often the data refreshes while the window is hidden.
  final HiddenRefresh hiddenRefresh = .seconds20,

  /// How often a phone checks the servers in the background.
  final BackgroundPeriod backgroundChecks = .quarterHour,

  /// Whether a phone keeps watching the servers while the app is not in
  /// front and the screen is on, with a lasting notification.
  final bool liveMode = false,

  /// Whether added links and files skip the review step.
  final bool addRightAway = false,

  /// Whether added items start at once.
  final bool startRightAway = true,

  /// Where the folder of an added item comes from.
  final DestinationChoice destination = .lastUsed,

  /// Whether a link in the clipboard is offered when the app comes back.
  final bool suggestClipboard = false,

  /// The server each kind of link or file goes to; a kind without one asks.
  final Map<IntakeKind, String> defaultServers = const {},

  /// The kinds of links and files Peercat does not take from the system.
  final Set<IntakeKind> disabledIntake = const {IntakeKind.metalink},

  /// How much a list row shows.
  final Density density = .standard,

  /// What lists are sorted by.
  final SortKey sort = .attention,

  /// Whether the sort runs from the largest or most urgent.
  final bool descending = true,

  /// How lists are grouped.
  final Grouping grouping = .none,

  /// What the transfer screen on a desktop shows.
  final TransfersView transfersView = .list,

  /// Whether the details panel of the table sits below it instead of on the
  /// right.
  final bool detailsBelow = true,

  /// Whether the table shows the details of the chosen item.
  final bool tableDetails = true,

  /// Whether the table shows the list of filters beside it.
  final bool tableFilters = true,

  /// The widths the user gave the table's columns; the others keep their
  /// own.
  final Map<TableColumn, double> tableWidths = const {},

  /// The columns of the desktop table, in order.
  final List<TableColumn> tableColumns = const [
    .name,
    .server,
    .size,
    .progress,
    .state,
    .seeds,
    .peers,
    .downloadSpeed,
    .uploadSpeed,
    .eta,
    .ratio,
  ],

  /// What closing the window does on a desktop.
  final CloseAction closeAction = .ask,

  /// The events each server tells about, by profile id; a server not listed
  /// tells about [NoticeKind.defaults].
  final Map<String, Set<NoticeKind>> notices = const {},

  /// Whether notifications keep quiet at night, except for captchas.
  final bool quietHours = false,

  /// When the quiet hours start, in minutes after midnight.
  final int quietFrom = 23 * 60,

  /// When the quiet hours end, in minutes after midnight.
  final int quietTo = 7 * 60,

  /// Whether what changed while Peercat did not watch is told in one
  /// notification when it watches again.
  final bool summaryAfterReturn = true,

  /// Whether several events of a kind at once make one notification.
  final bool groupSeries = true,

  /// Whether starting with the system keeps the window in the tray.
  final bool startHidden = true,

  /// Whether the tray icon shows also while the window is open.
  final bool trayAlways = true,

  /// Whether the tray icon's tooltip tells the speeds.
  final bool tooltipSpeeds = true,

  /// The key combination that shows or hides the window from anywhere, such
  /// as `Ctrl+Alt+P`, or empty for none.
  final String showShortcut = 'Ctrl+Alt+P',

  /// Whether an installed desktop Peercat looks for a new version once a
  /// day and downloads it.
  final bool checkUpdates = true,
}) {
  /// Creates the settings.
  this;

  /// Reads settings written by [toJson], keeping the default of every value
  /// that is missing or unknown.
  ///
  /// [json] the stored values.
  factory fromJson(Map<String, Object?> json) {
    const defaults = AppSettings();
    T pick<T extends Enum>(List<T> values, String key, T fallback) =>
        values.asNameMap()[json[key]] ?? fallback;
    Set<T> picks<T extends Enum>(List<T> values, String key, Set<T> fallback) =>
        switch (json[key]) {
          final List<Object?> names => {
            for (final name in names) ?values.asNameMap()[name],
          },
          _ => fallback,
        };
    final sections = picks(
      DashboardSection.values,
      'sections',
      const <DashboardSection>{},
    );
    return AppSettings(
      theme: pick(ThemeChoice.values, 'theme', defaults.theme),
      pureBlack: json['pureBlack'] == true,
      language: json['language'] as String?,
      startScreen: pick(StartScreen.values, 'startScreen', .dashboard),
      // Sections that a later version adds join at the end.
      sections: sections.isEmpty
          ? defaults.sections
          : [
              ...sections,
              for (final section in DashboardSection.values)
                if (!sections.contains(section)) section,
            ],
      hiddenSections: picks(
        DashboardSection.values,
        'hiddenSections',
        const <DashboardSection>{},
      ).difference(const {DashboardSection.attention}),
      averageSpeeds: json['averageSpeeds'] != false,
      relativeDates: json['relativeDates'] != false,
      refresh: switch (json['refreshSeconds']) {
        final int seconds when seconds > 0 => Duration(seconds: seconds),
        _ => defaults.refresh,
      },
      hiddenRefresh: pick(HiddenRefresh.values, 'hiddenRefresh', .seconds20),
      backgroundChecks: pick(
        BackgroundPeriod.values,
        'backgroundChecks',
        .quarterHour,
      ),
      liveMode: json['liveMode'] == true,
      addRightAway: json['addRightAway'] == true,
      startRightAway: json['startRightAway'] != false,
      destination: pick(DestinationChoice.values, 'destination', .lastUsed),
      suggestClipboard: json['suggestClipboard'] == true,
      defaultServers: {
        if (json['defaultServers'] case final Map<String, Object?> servers)
          for (final MapEntry(:key, :value) in servers.entries)
            if ((IntakeKind.values.asNameMap()[key], value) case (
              final IntakeKind kind,
              final String server,
            ))
              kind: server,
      },
      disabledIntake: picks(
        IntakeKind.values,
        'disabledIntake',
        defaults.disabledIntake,
      ),
      density: pick(Density.values, 'density', .standard),
      sort: pick(SortKey.values, 'sort', .attention),
      descending: json['descending'] != false,
      grouping: pick(Grouping.values, 'grouping', .none),
      transfersView: pick(TransfersView.values, 'transfersView', .list),
      detailsBelow: json['detailsBelow'] != false,
      tableDetails: json['tableDetails'] != false,
      tableFilters: json['tableFilters'] != false,
      tableWidths: {
        if (json['tableWidths'] case final Map<String, Object?> widths)
          for (final MapEntry(:key, :value) in widths.entries)
            if ((TableColumn.values.asNameMap()[key], value) case (
              final column?,
              final num width,
            ))
              column: width.toDouble(),
      },
      tableColumns: switch (json['tableColumns']) {
        // The name column cannot be hidden, so it is always first.
        final List<Object?> names => [
          TableColumn.name,
          for (final name in names)
            if (TableColumn.values.asNameMap()[name] case final column?
                when column != .name)
              column,
        ],
        _ => defaults.tableColumns,
      },
      closeAction: pick(CloseAction.values, 'closeAction', .ask),
      notices: {
        if (json['notices'] case final Map<String, Object?> servers)
          for (final MapEntry(:key, :value) in servers.entries)
            if (value is List<Object?>)
              key: {
                for (final name in value) ?NoticeKind.values.asNameMap()[name],
              },
      },
      quietHours: json['quietHours'] == true,
      quietFrom: switch (json['quietFrom']) {
        final int minute when minute >= 0 && minute < 24 * 60 => minute,
        _ => defaults.quietFrom,
      },
      quietTo: switch (json['quietTo']) {
        final int minute when minute >= 0 && minute < 24 * 60 => minute,
        _ => defaults.quietTo,
      },
      summaryAfterReturn: json['summaryAfterReturn'] != false,
      groupSeries: json['groupSeries'] != false,
      startHidden: json['startHidden'] != false,
      trayAlways: json['trayAlways'] != false,
      tooltipSpeeds: json['tooltipSpeeds'] != false,
      showShortcut: switch (json['showShortcut']) {
        final String shortcut => shortcut,
        _ => defaults.showShortcut,
      },
      checkUpdates: json['checkUpdates'] != false,
    );
  }

  /// The events a server tells about.
  ///
  /// [serverId] the server profile's id.
  Set<NoticeKind> noticesOf(String serverId) =>
      notices[serverId] ?? NoticeKind.defaults;

  /// Whether a moment falls in the quiet hours.
  ///
  /// [moment] the moment, in local time.
  bool isQuiet(DateTime moment) {
    if (!quietHours) return false;
    final minute = moment.hour * 60 + moment.minute;
    return quietFrom <= quietTo
        ? minute >= quietFrom && minute < quietTo
        : minute >= quietFrom || minute < quietTo;
  }

  /// Returns the values to store.
  Map<String, Object?> toJson() => {
    'theme': theme.name,
    'pureBlack': pureBlack,
    'language': ?language,
    'startScreen': startScreen.name,
    'sections': [for (final section in sections) section.name],
    'hiddenSections': [for (final section in hiddenSections) section.name],
    'averageSpeeds': averageSpeeds,
    'relativeDates': relativeDates,
    'refreshSeconds': refresh.inSeconds,
    'hiddenRefresh': hiddenRefresh.name,
    'backgroundChecks': backgroundChecks.name,
    'liveMode': liveMode,
    'addRightAway': addRightAway,
    'startRightAway': startRightAway,
    'destination': destination.name,
    'suggestClipboard': suggestClipboard,
    'defaultServers': {
      for (final MapEntry(:key, :value) in defaultServers.entries)
        key.name: value,
    },
    'disabledIntake': [for (final kind in disabledIntake) kind.name],
    'density': density.name,
    'sort': sort.name,
    'descending': descending,
    'grouping': grouping.name,
    'transfersView': transfersView.name,
    'detailsBelow': detailsBelow,
    'tableDetails': tableDetails,
    'tableFilters': tableFilters,
    'tableWidths': {
      for (final MapEntry(:key, :value) in tableWidths.entries) key.name: value,
    },
    'tableColumns': [for (final column in tableColumns) column.name],
    'closeAction': closeAction.name,
    'notices': {
      for (final MapEntry(:key, :value) in notices.entries)
        key: [for (final kind in value) kind.name],
    },
    'quietHours': quietHours,
    'quietFrom': quietFrom,
    'quietTo': quietTo,
    'summaryAfterReturn': summaryAfterReturn,
    'groupSeries': groupSeries,
    'startHidden': startHidden,
    'trayAlways': trayAlways,
    'tooltipSpeeds': tooltipSpeeds,
    'showShortcut': showShortcut,
    'checkUpdates': checkUpdates,
  };

  /// Returns the settings with the given values replaced.
  ///
  /// [theme] which theme the app uses.
  /// [pureBlack] whether the dark theme uses black surfaces.
  /// [language] the language code.
  /// [clearLanguage] whether to follow the system's language again.
  /// [startScreen] the screen Peercat opens on.
  /// [sections] the dashboard's sections in their order.
  /// [hiddenSections] the dashboard's hidden sections.
  /// [averageSpeeds] whether speeds are smoothed.
  /// [relativeDates] whether dates are relative.
  /// [refresh] how often the data refreshes in front.
  /// [hiddenRefresh] how often the data refreshes while hidden.
  /// [backgroundChecks] how often a phone checks in the background.
  /// [liveMode] whether a phone keeps watching while not in front.
  /// [addRightAway] whether added items skip the review.
  /// [startRightAway] whether added items start at once.
  /// [destination] where the folder of an added item comes from.
  /// [suggestClipboard] whether a link in the clipboard is offered.
  /// [defaultServers] the server of each kind of link or file.
  /// [disabledIntake] the kinds Peercat does not take from the system.
  /// [density] how much a list row shows.
  /// [sort] what lists are sorted by.
  /// [descending] whether the sort runs from the largest.
  /// [grouping] how lists are grouped.
  /// [transfersView] what the desktop transfer screen shows.
  /// [detailsBelow] whether the table's details panel is below it.
  /// [tableDetails] whether the table shows the chosen item's details.
  /// [tableFilters] whether the table shows the list of filters.
  /// [tableWidths] the widths the user gave the table's columns.
  /// [tableColumns] the columns of the desktop table, in order.
  /// [closeAction] what closing the window does.
  /// [notices] the events each server tells about.
  /// [quietHours] whether notifications keep quiet at night.
  /// [quietFrom] when the quiet hours start, in minutes after midnight.
  /// [quietTo] when the quiet hours end, in minutes after midnight.
  /// [summaryAfterReturn] whether changes found later are told at once.
  /// [groupSeries] whether events of a kind at once make one notification.
  /// [startHidden] whether starting with the system keeps to the tray.
  /// [trayAlways] whether the tray icon shows also with the window open.
  /// [tooltipSpeeds] whether the tray icon's tooltip tells the speeds.
  /// [showShortcut] the key combination that shows or hides the window.
  /// [checkUpdates] whether new versions are looked for and downloaded.
  AppSettings copyWith({
    ThemeChoice? theme,
    bool? pureBlack,
    String? language,
    bool clearLanguage = false,
    StartScreen? startScreen,
    List<DashboardSection>? sections,
    Set<DashboardSection>? hiddenSections,
    bool? averageSpeeds,
    bool? relativeDates,
    Duration? refresh,
    HiddenRefresh? hiddenRefresh,
    BackgroundPeriod? backgroundChecks,
    bool? liveMode,
    bool? addRightAway,
    bool? startRightAway,
    DestinationChoice? destination,
    bool? suggestClipboard,
    Map<IntakeKind, String>? defaultServers,
    Set<IntakeKind>? disabledIntake,
    Density? density,
    SortKey? sort,
    bool? descending,
    Grouping? grouping,
    TransfersView? transfersView,
    bool? detailsBelow,
    bool? tableDetails,
    bool? tableFilters,
    Map<TableColumn, double>? tableWidths,
    List<TableColumn>? tableColumns,
    CloseAction? closeAction,
    Map<String, Set<NoticeKind>>? notices,
    bool? quietHours,
    int? quietFrom,
    int? quietTo,
    bool? summaryAfterReturn,
    bool? groupSeries,
    bool? startHidden,
    bool? trayAlways,
    bool? tooltipSpeeds,
    String? showShortcut,
    bool? checkUpdates,
  }) => AppSettings(
    theme: theme ?? this.theme,
    pureBlack: pureBlack ?? this.pureBlack,
    language: clearLanguage ? null : language ?? this.language,
    startScreen: startScreen ?? this.startScreen,
    sections: sections ?? this.sections,
    hiddenSections: hiddenSections ?? this.hiddenSections,
    averageSpeeds: averageSpeeds ?? this.averageSpeeds,
    relativeDates: relativeDates ?? this.relativeDates,
    refresh: refresh ?? this.refresh,
    hiddenRefresh: hiddenRefresh ?? this.hiddenRefresh,
    backgroundChecks: backgroundChecks ?? this.backgroundChecks,
    liveMode: liveMode ?? this.liveMode,
    addRightAway: addRightAway ?? this.addRightAway,
    startRightAway: startRightAway ?? this.startRightAway,
    destination: destination ?? this.destination,
    suggestClipboard: suggestClipboard ?? this.suggestClipboard,
    defaultServers: defaultServers ?? this.defaultServers,
    disabledIntake: disabledIntake ?? this.disabledIntake,
    density: density ?? this.density,
    sort: sort ?? this.sort,
    descending: descending ?? this.descending,
    grouping: grouping ?? this.grouping,
    transfersView: transfersView ?? this.transfersView,
    detailsBelow: detailsBelow ?? this.detailsBelow,
    tableDetails: tableDetails ?? this.tableDetails,
    tableFilters: tableFilters ?? this.tableFilters,
    tableWidths: tableWidths ?? this.tableWidths,
    tableColumns: tableColumns ?? this.tableColumns,
    closeAction: closeAction ?? this.closeAction,
    notices: notices ?? this.notices,
    quietHours: quietHours ?? this.quietHours,
    quietFrom: quietFrom ?? this.quietFrom,
    quietTo: quietTo ?? this.quietTo,
    summaryAfterReturn: summaryAfterReturn ?? this.summaryAfterReturn,
    groupSeries: groupSeries ?? this.groupSeries,
    startHidden: startHidden ?? this.startHidden,
    trayAlways: trayAlways ?? this.trayAlways,
    tooltipSpeeds: tooltipSpeeds ?? this.tooltipSpeeds,
    showShortcut: showShortcut ?? this.showShortcut,
    checkUpdates: checkUpdates ?? this.checkUpdates,
  );
}
