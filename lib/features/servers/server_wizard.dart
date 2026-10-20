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
import 'package:peercat/clients/http/address.dart';
import 'package:peercat/clients/transmission/transmission_client.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/data/secret_store.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/servers/connection_test.dart';
import 'package:peercat/features/servers/connection_test_view.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The steps of adding a server.
enum _Step { program, transmission, test }

/// Adds a server in three steps, or edits one: the program, how to reach
/// it, and a test of the connection.
class ServerWizard extends ConsumerStatefulWidget {
  /// Creates the wizard.
  ///
  /// [editing] the id of the profile to edit, or null for a new server.
  const new({this.editing, super.key});

  /// The id of the profile to edit, or null for a new server.
  final String? editing;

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
  bool _askPassword = false;
  late ServerColor _color = _freeColor();
  String? _pinned;
  bool _passwordKept = false;

  ConnectionTest? _test;

  ServerProfile? get _editing => widget.editing == null
      ? null
      : ref
            .read(profilesProvider)
            .firstWhereOrNull((profile) => profile.id == widget.editing);

  @override
  void initState() {
    super.initState();
    final profile = _editing;
    if (profile == null) return;
    _name.text = profile.name;
    _color = profile.color;
    _askPassword = profile.askForPassword;
    if (profile.connection case TransmissionConnection(
      :final addresses,
      :final username,
      :final pinnedCertificate,
    )) {
      _program = .transmission;
      _step = .transmission;
      _setAddresses([for (final address in addresses) '$address']);
      _user.text = username ?? '';
      _pinned = pinnedCertificate;
      _passwordKept = !profile.askForPassword;
    }
  }

  @override
  void dispose() {
    for (final controller in [_name, ..._addresses, _user, _password]) {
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
  });

  bool _back() {
    if (_history.isEmpty) return false;
    setState(() {
      _forward = false;
      _step = _history.removeLast();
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
    .transmission => 2,
    .test => 3,
  };

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final colors = PeercatColors.of(context);
    final title = switch (_step) {
      .program => _editing == null ? strings.newServer : _editing!.name,
      .transmission => strings.programTransmission,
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
    .transmission => _connectionForm(),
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
          ],
        ),
      ],
      action: FilledButton(
        onPressed: _program == null ? null : () => _go(.transmission),
        child: Text(strings.next),
      ),
    );
  }

  Widget _connectionForm() {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final first = transmissionAddress(_addresses.first.text);
    return _scaffold(
      children: [
        _Label(strings.fieldName),
        TextField(
          controller: _name,
          textInputAction: .next,
          onChanged: (_) => setState(() {}),
        ),
        _Label(strings.fieldAddresses),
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
                hintText: '192.168.1.20:9091',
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
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () =>
                setState(() => _addresses.add(TextEditingController())),
            icon: const Icon(Symbols.add_rounded),
            label: Text(strings.addBackupAddress),
          ),
        ),
        Row(
          spacing: 10,
          crossAxisAlignment: .start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  _Label(strings.fieldUser),
                  TextField(controller: _user, autocorrect: false),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  _Label(strings.fieldPassword),
                  _PasswordField(
                    controller: _password,
                    hint: _passwordKept ? strings.passwordKept : null,
                  ),
                ],
              ),
            ),
          ],
        ),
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

  ServerConnection? _draftConnection() {
    final user = _user.text.trim();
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
          _ => throw StateError('No test for $connection'),
        };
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
            child: Text(
              '${test.address.host} · ${strings.stepOf(3, 3)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          ConnectionTestView(test: test, onCancel: _back),
        ],
        action: test.passed
            ? FilledButton.icon(
                onPressed: _saveConnection,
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

class _PasswordField extends StatefulWidget {
  const new({required this.controller, this.hint});

  final TextEditingController controller;
  final String? hint;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return TextField(
      controller: widget.controller,
      obscureText: !_visible,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: const [AutofillHints.password],
      decoration: InputDecoration(
        hintText: widget.hint,
        suffixIcon: IconButton(
          tooltip: _visible ? strings.hidePassword : strings.showPassword,
          onPressed: () => setState(() => _visible = !_visible),
          icon: Icon(
            _visible
                ? Symbols.visibility_off_rounded
                : Symbols.visibility_rounded,
          ),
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
      connection: const TransmissionConnection(addresses: []),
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
