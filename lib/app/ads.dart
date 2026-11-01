import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/session.dart';

/// Whether screens may hold an ad: only while a real server is connected,
/// never for the sample servers alone or while every server is unreachable.
final adsAllowedProvider = Provider<bool>(
  (ref) =>
      ref.watch(
        profilesProvider.select(
          (profiles) => profiles.any((p) => p.connection is! DemoConnection),
        ),
      ) &&
      ref.watch(totalsProvider.select((totals) => totals.connected > 0)),
);
