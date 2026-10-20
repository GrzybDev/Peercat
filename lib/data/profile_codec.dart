import 'package:peercat/domain/server.dart';

/// Returns the values of a server profile to store; secrets are not among
/// them.
///
/// [profile] the profile.
Map<String, Object?> profileToJson(ServerProfile profile) => {
  'id': profile.id,
  'name': profile.name,
  'color': profile.color.name,
  if (profile.askForPassword) 'askForPassword': true,
  if (profile.pathMappings.isNotEmpty)
    'pathMappings': [
      for (final mapping in profile.pathMappings)
        {'remote': mapping.remote, 'local': mapping.local},
    ],
  'connection': switch (profile.connection) {
    TransmissionConnection(
      :final addresses,
      :final username,
      pinnedCertificate: final pinned,
    ) =>
      {
        'kind': 'transmission',
        'addresses': [for (final address in addresses) '$address'],
        'username': ?username,
        'pinnedCertificate': ?pinned,
      },
    MyJDownloaderConnection(
      :final email,
      :final deviceId,
      :final deviceName,
      :final preferDirect,
    ) =>
      {
        'kind': 'myJDownloader',
        'email': email,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'preferDirect': preferDirect,
      },
    JDownloaderLocalConnection(
      :final address,
      :final username,
      pinnedCertificate: final pinned,
    ) =>
      {
        'kind': 'jdownloaderLocal',
        'address': '$address',
        'username': ?username,
        'pinnedCertificate': ?pinned,
      },
    DemoConnection(:final server) => {'kind': 'demo', 'server': server.name},
  },
};

/// Reads a profile written by [profileToJson], or returns null for one this
/// version cannot use.
///
/// [json] the stored values.
ServerProfile? profileFromJson(Map<String, Object?> json) {
  final connection = switch (json['connection']) {
    {'kind': 'transmission', 'addresses': final List<Object?> addresses} =>
      TransmissionConnection(
        addresses: [
          for (final address in addresses)
            if (address is String) ?Uri.tryParse(address),
        ],
        username: _text(json['connection'], 'username'),
        pinnedCertificate: _text(json['connection'], 'pinnedCertificate'),
      ),
    {
      'kind': 'myJDownloader',
      'email': final String email,
      'deviceId': final String deviceId,
      'deviceName': final String deviceName,
    } =>
      MyJDownloaderConnection(
        email: email,
        deviceId: deviceId,
        deviceName: deviceName,
        preferDirect: _map(json['connection'])['preferDirect'] != false,
      ),
    {'kind': 'jdownloaderLocal', 'address': final String address} =>
      switch (Uri.tryParse(address)) {
        final Uri uri => JDownloaderLocalConnection(
          address: uri,
          username: _text(json['connection'], 'username'),
          pinnedCertificate: _text(json['connection'], 'pinnedCertificate'),
        ),
        null => null,
      },
    {'kind': 'demo', 'server': final String server} => switch (DemoServer.values
        .asNameMap()[server]) {
      final DemoServer server => DemoConnection(server: server),
      null => null,
    },
    _ => null,
  };
  if (connection == null) return null;
  if (json case {'id': final String id, 'name': final String name}) {
    return ServerProfile(
      id: id,
      name: name,
      connection: connection,
      color: ServerColor.values.asNameMap()[json['color']] ?? .teal,
      askForPassword: json['askForPassword'] == true,
      pathMappings: [
        if (json['pathMappings'] case final List<Object?> mappings)
          for (final mapping in mappings)
            if (mapping case {
              'remote': final String remote,
              'local': final String local,
            })
              PathMapping(remote: remote, local: local),
      ],
    );
  }
  return null;
}

Map<String, Object?> _map(Object? value) =>
    value is Map<String, Object?> ? value : const {};

String? _text(Object? map, String key) => _map(map)[key] as String?;
