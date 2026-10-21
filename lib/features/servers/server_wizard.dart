import 'dart:async';
import 'dart:math';

import 'package:animations/animations.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/monogram.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/password_field.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/address.dart';
import 'package:peercat/clients/jdownloader/jdownloader_client.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/clients/lan_search.dart';
import 'package:peercat/clients/transmission/transmission_client.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/data/secret_store.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/qr_scan.dart';
import 'package:peercat/features/servers/connection_test.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/mobile/qr_scanner.dart';

/// Adds the sample servers, for trying Peercat without a server.
///
/// [ref] reads the profiles.
/// [strings] the texts of the user's language, for the servers' names.
void addDemoServers(WidgetRef ref, AppLocalizations strings) {
  final profiles = ref.read(profilesProvider.notifier);
  for (final (server, name, color) in [
    (DemoServer.nas, strings.demoNas, ServerColor.teal),
    (DemoServer.seedbox, strings.demoSeedbox, ServerColor.violet),
    (DemoServer.computer, strings.demoComputer, ServerColor.raspberry),
  ]) {
    profiles.save(
      ServerProfile(
        id: 'demo-${server.name}',
        name: name,
        connection: DemoConnection(server: server),
        color: color,
      ),
    );
  }
}

/// The steps of adding a server.
enum _Step { program, transmission, local, signIn, devices, test }

/// Adds a server in three steps, or edits one: the program, how to reach
/// it, and a test of the connection.
class ServerWizard extends ConsumerStatefulWidget {
  /// Creates the wizard.
  ///
  /// [editing] the id of the profile to edit, or null for a new server.
  /// [found] a server the network search found, to add.
  const new({this.editing, this.found, super.key});

  /// The id of the profile to edit, or null for a new server.
  final String? editing;

  /// A server the network search found, to add.
  final FoundServer? found;

  @override
  ConsumerState<ServerWizard> createState() => _ServerWizardState();
}

class _ServerWizardState extends ConsumerState<ServerWizard> {
  final _history = <_Step>[];
  _Step _step = .program;
  var _forward = true;
  ClientKind? _program;

  final _name = TextEditingController();
  final _addresses = [TextEditingController()];
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _email = TextEditingController();
  bool _askPassword = false;
  late ServerColor _color = _freeColor();
  String? _pinned;
  bool _passwordKept = false;

  ConnectionTest? _test;
  MyJDownloaderSignIn? _signIn;
  final _devices = <String>{};
  bool _preferDirect = true;
  bool _busy = false;
  Object? _failure;

  ServerProfile? get _editing => widget.editing == null
      ? null
      : ref
            .read(profilesProvider)
            .firstWhereOrNull((profile) => profile.id == widget.editing);

  @override
  void initState() {
    super.initState();
    if (widget.found case final found?) {
      _program = found.kind;
      _history.add(.program);
      _step = found.kind == .transmission ? .transmission : .local;
      _setAddresses(['${found.address}']);
    }
    final profile = _editing;
    if (profile == null) return;
    _name.text = profile.name;
    _color = profile.color;
    _askPassword = profile.askForPassword;
    switch (profile.connection) {
      case TransmissionConnection(
        :final addresses,
        :final username,
        :final pinnedCertificate,
      ):
        _program = .transmission;
        _step = .transmission;
        _setAddresses([for (final address in addresses) '$address']);
        _user.text = username ?? '';
        _pinned = pinnedCertificate;
        _passwordKept = !profile.askForPassword;
      case JDownloaderLocalConnection(
        :final address,
        :final username,
        :final pinnedCertificate,
      ):
        _program = .jdownloader;
        _step = .local;
        _setAddresses(['$address']);
        _user.text = username ?? '';
        _pinned = pinnedCertificate;
        _passwordKept = username != null;
      case MyJDownloaderConnection(:final email, :final preferDirect):
        _program = .jdownloader;
        _step = .signIn;
        _email.text = email;
        _preferDirect = preferDirect;
      case DemoConnection():
        _step = .program;
    }
  }

  @override
  void dispose() {
    for (final controller in [_name, ..._addresses, _user, _password, _email]) {
      controller.dispose();
    }
    _test?.dispose();
    super.dispose();
  }

  void _setAddresses(List<String> values) {
    for (final controller in _addresses) {
      controller.dispose();
    }
    _addresses
      ..clear()
      ..addAll([
        for (final value in values) TextEditingController(text: value),
      ]);
  }

  ServerColor _freeColor() {
    final profiles = ref.read(profilesProvider);
    final used = {for (final profile in profiles) profile.color};
    return ServerColor.values.firstWhereOrNull((c) => !used.contains(c)) ??
        ServerColor.values[profiles.length % ServerColor.values.length];
  }

  void _go(_Step step) => setState(() {
    _history.add(_step);
    _forward = true;
    _step = step;
    _failure = null;
  });

  bool _back() {
    if (_history.isEmpty) return false;
    setState(() {
      _forward = false;
      _step = _history.removeLast();
      _failure = null;
    });
    return true;
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(ref.read(profilesProvider).isEmpty ? '/' : '/servers');
    }
  }

  int get _stepNumber => switch (_step) {
    .program => 1,
    .transmission || .local || .signIn => 2,
    .devices || .test => 3,
  };

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final colors = PeercatColors.of(context);
    final title = switch (_step) {
      .program => _editing == null ? strings.newServer : _editing!.name,
      .transmission => strings.programTransmission,
      .local => strings.localApiTitle,
      .signIn => strings.programJdownloader,
      .devices => strings.devicesTitle,
      .test => strings.connectionTest,
    };
    return PopScope(
      canPop: _history.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _history.isEmpty
              ? IconButton(
                  tooltip: strings.close,
                  onPressed: _close,
                  icon: const Icon(Symbols.close_rounded),
                )
              : IconButton(
                  tooltip: strings.back,
                  onPressed: _back,
                  icon: const Icon(Symbols.arrow_back_rounded),
                ),
          title: Column(
            crossAxisAlignment: .start,
            children: [
              Text(title, style: text.titleLarge!.copyWith(fontSize: 20)),
              Text(
                strings.stepOf(_stepNumber, 3),
                style: text.bodySmall!.copyWith(color: colors.muted),
              ),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: PageTransitionSwitcher(
                duration: motion(context, Motion.sheetIn),
                reverse: !_forward,
                transitionBuilder: (child, primary, secondary) =>
                    SharedAxisTransition(
                      animation: primary,
                      secondaryAnimation: secondary,
                      transitionType: .horizontal,
                      fillColor: colors.bg,
                      child: child,
                    ),
                // The transition's fill sits between the scaffold and the
                // list tiles, which draw on the nearest material.
                child: Material(
                  key: ValueKey(_step),
                  type: MaterialType.transparency,
                  child: _page(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _page() => switch (_step) {
    .program => _programPage(),
    .transmission => _connectionForm(local: false),
    .local => _connectionForm(local: true),
    .signIn => _signInPage(),
    .devices => _devicesPage(),
    .test => _testPage(),
  };

  Widget _scaffold({required List<Widget> children, required Widget action}) =>
      Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: children,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: SizedBox(width: double.infinity, child: action),
          ),
        ],
      );

  Widget _programPage() {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return _scaffold(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(strings.whichProgram, style: text.titleMedium),
        ),
        ChoiceTiles<ClientKind>(
          perRow: 2,
          selected: _program,
          onSelected: (value) => setState(() => _program = value),
          choices: [
            Choice(
              value: ClientKind.transmission,
              icon: Symbols.hub_rounded,
              title: strings.programTransmission,
              subtitle: strings.programTransmissionHint,
            ),
            Choice(
              value: ClientKind.jdownloader,
              icon: Symbols.cloud_download_rounded,
              title: strings.programJdownloader,
              subtitle: strings.programJdHint,
            ),
          ],
        ),
        Overline(strings.otherWays),
        GroupCard(
          children: [
            if (ref.watch(qrScannerProvider) != null)
              ListTile(
                leading: const Icon(Symbols.qr_code_scanner_rounded),
                title: Text(strings.qrScan),
                subtitle: Text(strings.qrScanServersHint),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => unawaited(scanToAdd(context, ref)),
              ),
            ListTile(
              leading: const Icon(Symbols.wifi_find_rounded),
              title: Text(strings.lanSearch),
              subtitle: Text(strings.lanSearchHint),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () => context.go('/servers/search'),
            ),
            ListTile(
              leading: const Icon(Symbols.science_rounded),
              title: Text(strings.sampleData),
              subtitle: Text(strings.sampleDataHint),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () {
                addDemoServers(ref, strings);
                context.go('/');
              },
            ),
          ],
        ),
      ],
      action: FilledButton(
        onPressed: _program == null
            ? null
            : () => _go(_program == .transmission ? .transmission : .signIn),
        child: Text(strings.next),
      ),
    );
  }

  Widget _connectionForm({required bool local}) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final first = local ? null : transmissionAddress(_addresses.first.text);
    return _scaffold(
      children: [
        _Label(strings.fieldName),
        TextField(
          controller: _name,
          textInputAction: .next,
          onChanged: (_) => setState(() {}),
        ),
        _Label(local ? strings.fieldAddress : strings.fieldAddresses),
        for (final (index, controller) in _addresses.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: controller,
              keyboardType: .url,
              autocorrect: false,
              onChanged: (_) => setState(() {}),
              style: Theme.of(context).textTheme.bodyLarge,
              decoration: InputDecoration(
                hintText: local ? '127.0.0.1:3128' : '192.168.1.20:9091',
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(12),
                  child: _AddressNumber(index + 1),
                ),
                suffixIcon: index == 0
                    ? null
                    : IconButton(
                        tooltip: strings.removeAddress,
                        onPressed: () => setState(
                          () => _addresses.removeAt(index).dispose(),
                        ),
                        icon: const Icon(Symbols.close_rounded),
                      ),
              ),
            ),
          ),
        if (first case (:final uri, :final fromWebInterface))
          Row(
            spacing: 6,
            children: [
              Icon(Symbols.check_circle_rounded, size: 16, color: colors.good),
              Expanded(
                child: Text(
                  fromWebInterface
                      ? strings.webInterfaceDetected(uri.path)
                      : strings.rpcAddress('$uri'),
                  style: text.bodySmall!.copyWith(color: colors.goodText),
                ),
              ),
            ],
          ),
        if (!local)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () =>
                  setState(() => _addresses.add(TextEditingController())),
              icon: const Icon(Symbols.add_rounded),
              label: Text(strings.addBackupAddress),
            ),
          ),
        if (local && _localWarning) _Note(strings.localApiWarning),
        Row(
          spacing: 10,
          crossAxisAlignment: .start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  _Label(local ? strings.proxyUser : strings.fieldUser),
                  TextField(controller: _user, autocorrect: false),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  _Label(local ? strings.proxyPassword : strings.fieldPassword),
                  PasswordField(
                    controller: _password,
                    hint: _passwordKept ? strings.passwordKept : null,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (!local)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(strings.askPassword),
            subtitle: Text(strings.askPasswordHint),
            value: _askPassword,
            onChanged: (value) => setState(() => _askPassword = value),
          ),
        _Label(strings.colorAndLetter),
        _ColorPicker(
          name: _name.text,
          selected: _color,
          onSelected: (color) => setState(() => _color = color),
        ),
      ],
      action: FilledButton.icon(
        onPressed: _name.text.trim().isEmpty || _draftConnection() == null
            ? null
            : _startTest,
        icon: const Icon(Symbols.network_check_rounded),
        label: Text(strings.testConnection),
      ),
    );
  }

  bool get _localWarning {
    final address = localApiAddress(_addresses.first.text);
    return address != null && routeOf(address) != .lan;
  }

  ServerConnection? _draftConnection() {
    final user = _user.text.trim();
    if (_step == .local) {
      final address = localApiAddress(_addresses.first.text);
      if (address == null) return null;
      return JDownloaderLocalConnection(
        address: address,
        username: user.isEmpty ? null : user,
        pinnedCertificate: _pinned,
      );
    }
    final addresses = [
      for (final controller in _addresses)
        if (controller.text.trim().isNotEmpty)
          transmissionAddress(controller.text)?.uri,
    ];
    if (addresses.isEmpty || addresses.contains(null)) return null;
    return TransmissionConnection(
      addresses: addresses.nonNulls.toList(),
      username: user.isEmpty ? null : user,
      pinnedCertificate: _pinned,
    );
  }

  Future<String?> _typedOrKeptPassword() async {
    final typed = _password.text;
    if (typed.isNotEmpty) return typed;
    final editing = _editing;
    if (editing == null || !_passwordKept) return null;
    return await ref.read(secretStoreProvider).password(editing.id);
  }

  void _startTest() {
    final connection = _draftConnection();
    if (connection == null) return;
    final address = switch (connection) {
      TransmissionConnection(:final addresses) => addresses.first,
      JDownloaderLocalConnection(:final address) => address,
      _ => null,
    };
    if (address == null) return;
    _test?.dispose();
    final test = ConnectionTest(
      address: address,
      pinned: _pinned,
      connect: (pinned) async {
        final password = await _typedOrKeptPassword();
        final client = switch (connection) {
          final TransmissionConnection transmission => TransmissionClient(
            serverId: 'test',
            connection: TransmissionConnection(
              addresses: [transmission.addresses.first],
              username: transmission.username,
              pinnedCertificate: pinned,
            ),
            password: password,
          ),
          final JDownloaderLocalConnection local => JDownloaderClient.local(
            serverId: 'test',
            connection: JDownloaderLocalConnection(
              address: local.address,
              username: local.username,
              pinnedCertificate: pinned,
            ),
            password: password,
          ),
          _ => throw StateError('No test for $connection'),
        } as DownloadClient;
        try {
          return await client.connect();
        } finally {
          await client.close();
        }
      },
    );
    _test = test;
    _go(.test);
    unawaited(test.run());
  }

  Widget _testPage() {
    final strings = AppLocalizations.of(context);
    final test = _test!;
    return ListenableBuilder(
      listenable: test,
      builder: (context, _) => _scaffold(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(switch (test.device) {
              final device? => strings.probeMyJd(_nameOf(device)),
              null => '${test.address.host} · ${strings.stepOf(3, 3)}',
            }, style: Theme.of(context).textTheme.bodySmall),
          ),
          ConnectionTestView(test: test, onCancel: _back),
        ],
        action: test.passed
            ? FilledButton.icon(
                onPressed: test.device == null ? _saveConnection : _saveDevices,
                icon: const Icon(Symbols.check_rounded),
                label: Text(strings.saveServer),
              )
            : OutlinedButton(
                onPressed: test.stopped ? test.run : null,
                child: Text(strings.tryAgain),
              ),
      ),
    );
  }

  Future<void> _saveConnection() async {
    final connection = _draftConnection();
    final test = _test;
    if (connection == null || test == null) return;
    final pinned = test.pinned;
    final id = _editing?.id ?? _newId();
    final profile = ServerProfile(
      id: id,
      name: _name.text.trim(),
      connection: switch (connection) {
        TransmissionConnection(:final addresses, :final username) =>
          TransmissionConnection(
            addresses: addresses,
            username: username,
            pinnedCertificate: pinned,
          ),
        JDownloaderLocalConnection(:final address, :final username) =>
          JDownloaderLocalConnection(
            address: address,
            username: username,
            pinnedCertificate: pinned,
          ),
        _ => connection,
      },
      color: _color,
      askForPassword: _askPassword,
      pathMappings: _editing?.pathMappings ?? const [],
    );
    final secrets = ref.read(secretStoreProvider);
    if (_askPassword) {
      await secrets.setPassword(id, null);
    } else if (_password.text.isNotEmpty) {
      await secrets.setPassword(id, _password.text);
    }
    ref.read(profilesProvider.notifier).save(profile);
    if (mounted) _close();
  }

  Widget _signInPage() {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return _scaffold(
      children: [
        Row(
          spacing: 12,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(Radii.chip),
              ),
              child: Icon(Symbols.hub_rounded, color: colors.accent),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(strings.signInMyJd, style: text.titleMedium),
                  Text(
                    strings.signInHint,
                    style: text.bodySmall!.copyWith(color: colors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        _Label(strings.fieldEmail),
        TextField(
          controller: _email,
          keyboardType: .emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
        ),
        _Label(strings.fieldPassword),
        PasswordField(controller: _password, onSubmitted: _signInNow),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: _busy ? null : _signInNow,
          icon: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Icon(Symbols.login_rounded),
          label: Text(strings.signIn),
        ),
        if (_failure case final ClientFailure failure)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              failureText(strings, failure),
              style: text.bodySmall!.copyWith(color: colors.badText),
            ),
          ),
        const SizedBox(height: 14),
        _Note(strings.myJdPrivacy, icon: Symbols.lock_rounded, accent: true),
        const SizedBox(height: 14),
        GroupCard(
          children: [
            ListTile(
              leading: const Icon(Symbols.lan_rounded),
              title: Text(strings.localApiTitle),
              subtitle: Text(strings.localApiHint),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () {
                if (_addresses.first.text.isEmpty) {
                  _addresses.first.text = '127.0.0.1:3128';
                }
                _go(.local);
              },
            ),
          ],
        ),
      ],
      action: const SizedBox.shrink(),
    );
  }

  Future<void> _signInNow([String? _]) async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final signIn = await MyJDownloaderSession.signIn(
        email: email,
        password: password,
        appKey: peercatIdentifier,
      );
      if (!mounted) return;
      final devices = signIn.devices.where((device) => device.type == 'jd');
      setState(() {
        _signIn = signIn;
        _devices
          ..clear()
          ..addAll(devices.take(1).map((device) => device.id));
        if (_name.text.isEmpty && devices.isNotEmpty) {
          _name.text = _shortName(devices.first.name);
        }
      });
      _password.clear();
      _go(.devices);
    } on ClientFailure catch (failure) {
      if (mounted) setState(() => _failure = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // "JDownloader@WORKSTATION" reads better as "Workstation".
  static String _shortName(String device) {
    final name = device.contains('@') ? device.split('@').last : device;
    if (name.isEmpty) return device;
    return name[0].toUpperCase() + name.substring(1).toLowerCase();
  }

  Widget _devicesPage() {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final devices = [
      ...?_signIn?.devices.where((device) => device.type == 'jd'),
    ];
    return _scaffold(
      children: [
        if (devices.isEmpty)
          _Note(strings.noDevices)
        else
          for (final device in devices)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _DeviceTile(
                name: device.name,
                selected: _devices.contains(device.id),
                onTap: () => setState(() {
                  if (!_devices.remove(device.id)) _devices.add(device.id);
                }),
              ),
            ),
        if (_devices.length == 1) ...[
          _Label(strings.nameInApp),
          TextField(controller: _name),
        ],
        Overline(strings.connectionMode),
        ChoiceTiles<bool>(
          selected: _preferDirect,
          onSelected: (value) => setState(() => _preferDirect = value),
          choices: [
            Choice(
              value: true,
              icon: Symbols.bolt_rounded,
              title: strings.directWhenPossible,
              subtitle: strings.directHint,
            ),
            Choice(
              value: false,
              icon: Symbols.hub_rounded,
              title: strings.alwaysRelay,
              subtitle: strings.relayHint,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            _signIn?.secrets.email ?? '',
            style: text.bodySmall!.copyWith(color: colors.muted),
          ),
        ),
      ],
      action: _devices.length == 1
          ? FilledButton.icon(
              onPressed: _startDeviceTest,
              icon: const Icon(Symbols.network_check_rounded),
              label: Text(strings.testConnection),
            )
          : FilledButton(
              onPressed: _devices.isEmpty ? null : _saveDevices,
              child: Text(strings.addDevices(_devices.length)),
            ),
    );
  }

  void _startDeviceTest() {
    final signIn = _signIn;
    final device = signIn?.devices.firstWhereOrNull(
      (device) => _devices.contains(device.id),
    );
    if (signIn == null || device == null) return;
    _test?.dispose();
    final test = ConnectionTest.myJDownloader(
      session: MyJDownloaderSession(
        signIn.secrets,
        appKey: peercatIdentifier,
        onSecretsChanged: (renewed) => _signIn = MyJDownloaderSignIn(
          secrets: renewed,
          devices: signIn.devices,
        ),
      ),
      device: device,
      preferDirect: _preferDirect,
    );
    _test = test;
    _go(.test);
    unawaited(test.run());
  }

  String _nameOf(MyJDownloaderDevice device) {
    final typed = _name.text.trim();
    return _devices.length == 1 && typed.isNotEmpty
        ? typed
        : _shortName(device.name);
  }

  Future<void> _saveDevices() async {
    final signIn = _signIn;
    if (signIn == null) return;
    final secrets = ref.read(secretStoreProvider);
    final profiles = ref.read(profilesProvider.notifier);
    final chosen = signIn.devices.where((d) => _devices.contains(d.id));
    var color = _color;
    var edited = _editing;
    for (final device in chosen) {
      final id = edited?.id ?? _newId();
      await secrets.setMyJDownloader(id, signIn.secrets);
      profiles.save(
        ServerProfile(
          id: id,
          name: _nameOf(device),
          connection: MyJDownloaderConnection(
            email: signIn.secrets.email,
            deviceId: device.id,
            deviceName: device.name,
            preferDirect: _preferDirect,
          ),
          color: color,
          pathMappings: edited?.pathMappings ?? const [],
        ),
      );
      edited = null;
      color = ServerColor.values[(color.index + 1) % ServerColor.values.length];
    }
    if (mounted) _close();
  }

  static String _newId() {
    final random = Random().nextInt(1 << 30).toRadixString(36);
    return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}$random';
  }
}

class _Label extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 6),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall!
          .copyWith(color: PeercatColors.of(context).ink2, fontWeight: .w600),
    ),
  );
}

class _AddressNumber extends StatelessWidget {
  const new(this.number);

  final int number;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: number == 1 ? colors.accent : colors.sunk,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$number',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: number == 1 ? colors.onAccent : colors.ink2,
        ),
      ),
    );
  }
}

class _ColorPicker extends StatelessWidget {
  const new({
    required this.name,
    required this.selected,
    required this.onSelected,
  });

  final String name;
  final ServerColor selected;
  final ValueChanged<ServerColor> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final profile = ServerProfile(
      id: '',
      name: name,
      connection: const DemoConnection(server: .nas),
    );
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final color in ServerColor.values)
          Semantics(
            selected: color == selected,
            button: true,
            child: GestureDetector(
              onTap: () => onSelected(color),
              child: AnimatedContainer(
                duration: motion(context, Motion.toggle),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: color == selected
                        ? colors.accent
                        : Colors.transparent,
                    width: 2.5,
                  ),
                ),
                child: color == selected
                    ? Monogram(profile.copyWith(color: color), size: 38)
                    : Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: serverColorOf(color, colors),
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const new({required this.name, required this.selected, required this.onTap});

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Material(
      color: selected ? colors.accentSoft : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.tile),
        side: BorderSide(
          color: selected ? colors.accent : colors.line2,
          width: 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.tile),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            spacing: 12,
            children: [
              Icon(
                Symbols.computer_rounded,
                color: selected ? colors.accent : colors.ink2,
                fill: selected ? 1 : 0,
              ),
              Expanded(
                child: Text(
                  name,
                  style: text.titleSmall!.copyWith(
                    color: selected ? colors.accentText : colors.ink,
                  ),
                ),
              ),
              Checkbox(value: selected, onChanged: (_) => onTap()),
            ],
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const new(this.text, {this.icon = Symbols.info_rounded, this.accent = false});

  final String text;
  final IconData icon;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final (background, foreground) = accent
        ? (colors.accentSoft, colors.accentText)
        : (colors.attnSoft, colors.attnText);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Row(
        crossAxisAlignment: .start,
        spacing: 10,
        children: [
          Icon(icon, size: 20, color: foreground),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall!
                  .copyWith(color: foreground, fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}
