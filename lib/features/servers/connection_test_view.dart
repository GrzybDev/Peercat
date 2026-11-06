import 'dart:io';

import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/theme/typography.dart';
import 'package:peercat/app/widgets/entering.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/address.dart';
import 'package:peercat/clients/http/connection_probe.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_transport.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/servers/connection_test.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The connection test as a ladder of steps, each with its result and
/// time, and the choice to trust a self-signed certificate.
class ConnectionTestView extends StatelessWidget {
  /// Creates the ladder.
  ///
  /// [test] the running test.
  /// [onCancel] called when the user declines the certificate.
  const new({required this.test, required this.onCancel, super.key});

  /// The running test.
  final ConnectionTest test;

  /// Called when the user declines the certificate.
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: test,
    builder: (context, _) {
      final steps = test.steps;
      return Column(
        crossAxisAlignment: .stretch,
        children: [
          for (final (index, step) in steps.indexed)
            _StepTile(
              step: step,
              test: test,
              last: index == steps.length - 1,
              onCancel: onCancel,
            ),
        ],
      );
    },
  );
}

class _StepTile extends StatelessWidget {
  const new({
    required this.step,
    required this.test,
    required this.last,
    required this.onCancel,
  });

  final ProbeStep step;
  final ConnectionTest test;
  final bool last;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final result = test.results[step]!;
    final title = switch (step) {
      .dns => strings.probeDns,
      .connection => strings.probeConnection,
      .tls when result.status == .waiting => strings.probeTlsUntrustedTitle,
      .tls => strings.probeTls,
      .login => strings.probeLogin,
      .account => strings.probeAccount,
      .device => strings.probeDevice,
      .direct => strings.probeDirect,
      .version => strings.probeVersion,
    };
    final offered = step == .direct && result.status == .passed
        ? result.direct?.addresses ?? const <DirectAddressCheck>[]
        : const <DirectAddressCheck>[];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: .stretch,
        spacing: 14,
        children: [
          Column(
            children: [
              _Marker(
                status: result.status,
                goesDirect:
                    step == .direct &&
                        (result.status == .passed || result.status == .skipped)
                    ? _goesDirect(result)
                    : null,
              ),
              if (!last)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: result.status == .passed
                        ? colors.good.withValues(alpha: 0.4)
                        : colors.line,
                  ),
                ),
            ],
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 18),
              child: Column(
                crossAxisAlignment: .start,
                spacing: 3,
                children: [
                  Text(title, style: text.titleSmall),
                  AnimatedSwitcher(
                    duration: motion(context, Motion.toggle),
                    child: Text(
                      _detail(context, result),
                      key: ValueKey((result.status, result.took)),
                      style: text.bodySmall!.copyWith(
                        color: result.status == .failed
                            ? colors.badText
                            : colors.muted,
                      ),
                    ),
                  ),
                  if (step == .tls && result.status == .waiting)
                    _TrustCard(test: test, onCancel: onCancel),
                  if (offered.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(
                        crossAxisAlignment: .stretch,
                        spacing: 6,
                        children: [
                          for (final (index, check) in offered.indexed)
                            Entering(
                              index: index,
                              child: _OfferedAddress(check),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _detail(BuildContext context, ProbeResult result) {
    final strings = AppLocalizations.of(context);
    final ms = result.took?.inMilliseconds ?? 0;
    final address = test.address;
    if (result.status == .failed) {
      return switch (result.failure) {
        _ when step == .dns => strings.failureDns(address.host),
        _ when step == .connection => strings.failureConnection(address.port),
        _ when step == .tls => strings.failureTls,
        Unreachable() when step == .device => strings.failureDeviceOffline,
        final ClientFailure failure => failureText(strings, failure),
        _ => strings.failureUnreachable,
      };
    }
    if (result.status == .pending) {
      return step == .login && test.results[ProbeStep.tls]!.status == .waiting
          ? strings.probeWaitingForTrust
          : strings.probePending;
    }
    if (result.status != .passed && result.status != .skipped) return '';
    return switch (step) {
      .dns => strings.probeDnsDone(
        address.host,
        result.address?.address ?? '',
        ms,
      ),
      .connection => strings.probeConnectionDone(address.port, ms),
      .tls when result.status == .skipped => strings.probeTlsPlain,
      .tls => strings.probeTlsTrusted(ms),
      .login => strings.probeLoginDone,
      .account => strings.probeAccountDone(ms),
      .device => strings.probeDeviceDone(test.device?.name ?? ''),
      .direct => _directSummary(strings, result),
      .version => switch (test.info) {
        final ServerInfo info => strings.probeVersionDone(
          programName(strings, info.kind),
          info.version,
          test.device == null ? address.path : _routeName(strings, info.route),
        ),
        null => '',
      },
    };
  }

  static String _directSummary(AppLocalizations strings, ProbeResult result) {
    final addresses = result.direct?.addresses;
    if (result.status == .skipped || addresses == null) {
      return strings.probeDirectRelay;
    }
    if (addresses.isEmpty) return strings.probeDirectNone;
    final routes = [
      for (final check in addresses)
        if (check.reached case final address?) routeOf(address),
    ];
    if (routes.isEmpty) return strings.probeDirectUnanswered;
    return routes.any((route) => route != .internet)
        ? strings.probeDirectNearby
        : strings.probeDirectInternet;
  }

  static String _routeName(AppLocalizations strings, String? route) {
    final address = Uri.tryParse(route ?? '');
    if (address == null || address.host == myJDownloaderServer.host) {
      return strings.probeRouteRelay;
    }
    return strings.probeRouteDirect(routeLook(strings, routeOf(address)).name);
  }
}

bool _goesDirect(ProbeResult result) =>
    result.direct?.addresses.any((check) => check.reached != null) ?? false;

class _OfferedAddress extends StatelessWidget {
  const new(this.check);

  final DirectAddressCheck check;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final reached = check.reached != null;
    final outOfReach = !reached && _insideItsMachine(check.host);
    final (:name, :icon) = outOfReach
        ? (name: strings.routeContainer, icon: Symbols.deployed_code_rounded)
        : routeLook(strings, routeOf(Uri(host: check.host)));
    final host = check.host.contains(':') ? '[${check.host}]' : check.host;
    return Row(
      spacing: 8,
      children: [
        StatusPill(name, icon: icon, tone: reached ? .good : .neutral),
        // Room for the longest IPv4 address with its port, so that the
        // result wraps first; a long IPv6 address wraps too.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 160),
          child: Text(
            '$host:${check.port}',
            style: PeercatTypography.mono.copyWith(color: colors.ink),
          ),
        ),
        Expanded(
          child: Text(
            reached
                ? strings.directAnswers(check.took?.inMilliseconds ?? 0)
                : outOfReach
                ? strings.directOutOfReach
                : strings.directSilent,
            textAlign: .end,
            style: Theme.of(context).textTheme.bodySmall!.copyWith(
              color: reached ? colors.good : colors.muted,
              fontWeight: reached ? const FontWeight(650) : null,
            ),
          ),
        ),
      ],
    );
  }

  // A loopback address, or one of the bridges Docker gives its containers
  // from 172.17.0.0/16 to 172.31.0.0/16, leads only into the machine
  // JDownloader runs on.
  static bool _insideItsMachine(String host) {
    final ip = InternetAddress.tryParse(host);
    if (ip == null) return false;
    final [a, b, ...] = ip.rawAddress;
    return ip.isLoopback ||
        (ip.type == InternetAddressType.IPv4 && a == 172 && b >= 17 && b < 32);
  }
}

/// The name and icon of a kind of route.
///
/// [strings] the texts of the user's language.
/// [route] the route.
({String name, IconData icon}) routeLook(
  AppLocalizations strings,
  AddressRoute route,
) => switch (route) {
  .lan => (name: strings.routeLan, icon: Symbols.lan_rounded),
  .vpn => (name: strings.routeVpn, icon: Symbols.vpn_lock_rounded),
  .internet => (name: strings.routeInternet, icon: Symbols.public_rounded),
};

/// The name of a kind of program.
///
/// [strings] the texts of the user's language.
/// [kind] the kind.
String programName(AppLocalizations strings, ClientKind kind) => switch (kind) {
  .transmission => strings.programTransmission,
  .jdownloader => strings.programJdownloader,
};

/// The program a connected server runs with its version, such as
/// "Transmission 4.1.0".
///
/// [strings] the texts of the user's language.
/// [info] what the server is.
String programVersion(AppLocalizations strings, ServerInfo info) =>
    '${programName(strings, info.kind)} ${info.version}';

/// Says why a request to a server failed, for people.
///
/// [strings] the texts of the user's language.
/// [failure] the failure.
String failureText(AppLocalizations strings, ClientFailure failure) =>
    switch (failure) {
      Unauthorized() => strings.failureUnauthorized,
      TimedOut() => strings.failureTimeout,
      ProtocolError() => strings.failureProtocol,
      ServerError(:final message) => strings.failureServer(message),
      UntrustedCertificate() => strings.statusUntrusted,
      RateLimited() => strings.failureRateLimited,
      NothingToStart() => strings.linksAllGoneReason,
      Unreachable() || Unsupported() => strings.failureUnreachable,
    };

class _Marker extends StatelessWidget {
  const new({required this.status, this.goesDirect});

  final ProbeStatus status;
  final bool? goesDirect;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final (Color background, Color foreground, IconData? icon) = switch ((
      status,
      goesDirect,
    )) {
      (_, true) => (colors.accent, colors.onAccent, Symbols.bolt_rounded),
      (_, false) => (colors.sunk2, colors.muted, Symbols.cloud_rounded),
      (.passed, _) => (colors.good, colors.surface, Symbols.check_rounded),
      (.waiting, _) => (
        colors.attnFill,
        colors.onAttn,
        Symbols.priority_high_rounded,
      ),
      (.failed, _) => (colors.bad, colors.onBad, Symbols.close_rounded),
      (.skipped, _) => (colors.sunk, colors.muted, Symbols.remove_rounded),
      (.running || .pending, _) => (colors.sunk, colors.muted, null),
    };
    return AnimatedContainer(
      duration: motion(context, Motion.toggle),
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(status == .waiting ? 9 : 15),
      ),
      alignment: Alignment.center,
      child: switch (status) {
        .running => SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: colors.accent,
          ),
        ),
        .pending => Icon(
          Symbols.more_horiz_rounded,
          size: 18,
          color: foreground,
        ),
        _ => Icon(
          icon,
          size: 18,
          weight: 700,
          fill: goesDirect == null ? 0 : 1,
          color: foreground,
        ),
      },
    );
  }
}

class _TrustCard extends StatelessWidget {
  const new({required this.test, required this.onCancel});

  final ConnectionTest test;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    final certificate = test.certificate;
    if (certificate == null) return const SizedBox.shrink();
    final valid = Formats.of(context).date(certificate.validUntil);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.attnSoft,
        borderRadius: BorderRadius.circular(Radii.tile),
      ),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          Text(
            strings.probeTlsUntrustedBody,
            style: text.bodyMedium!.copyWith(
              color: colors.attnText,
              height: 1.4,
            ),
          ),
          SelectableText(
            'SHA-256\n${fingerprintPairs(certificate.sha256)}',
            style: PeercatTypography.mono.copyWith(color: colors.attnText),
          ),
          Text(
            '${_commonName(certificate)} · ${strings.validUntil(valid)}',
            style: text.bodySmall!.copyWith(color: colors.attnText),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.attnFill,
                  foregroundColor: colors.onAttn,
                ),
                onPressed: test.trust,
                child: Text(strings.trustCertificate),
              ),
              OutlinedButton(onPressed: onCancel, child: Text(strings.cancel)),
            ],
          ),
        ],
      ),
    );
  }

  static String _commonName(CertificateFacts certificate) {
    final match = RegExp('CN=([^,/]+)').firstMatch(certificate.subject);
    return match == null ? certificate.subject : 'CN=${match.group(1)}';
  }
}

/// A fingerprint in colon-separated pairs of capital hex digits, as servers
/// print theirs.
///
/// [hex] the fingerprint in hexadecimal.
String fingerprintPairs(String hex) => [
  for (var index = 0; index + 1 < hex.length; index += 2)
    hex.substring(index, index + 2).toUpperCase(),
].join(':');
