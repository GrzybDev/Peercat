import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:peercat/platform/notifications/notification_service.dart';

/// System notifications, started at launch.
final notificationServiceProvider = Provider<NotificationService>(
  (ref) => throw UnimplementedError('Overridden at launch'),
);

/// Creates the container of Peercat's providers, which never rebuilds a failed
/// provider by itself.
///
/// [overrides] the services started at launch.
ProviderContainer createAppContainer({List<Override> overrides = const []}) =>
    ProviderContainer(
      overrides: overrides,
      // Retrying is the session's decision: Riverpod would rebuild ten times
      // in ~38 s, and repeated refused sign-ins make Transmission lock out.
      retry: (_, _) => null,
    );
