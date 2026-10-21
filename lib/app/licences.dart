import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:peercat/app/third_party_notices.dart';
import 'package:peercat_ads/peercat_ads.dart';

/// The address of Peercat's source code.
const sourceRepository = 'https://github.com/GrzybDev/Peercat';

/// The page about what Peercat does with data.
final Uri privacyPage = Uri.parse('https://grzyb.dev/peercat/privacy');

/// Returns the page of the source code of this build's version.
Uri get sourceOfThisVersion =>
    Uri.parse('$sourceRepository/tree/v${appBuildName ?? ''}');

/// Adds what Flutter's own list of licences lacks: the components that
/// THIRD-PARTY-NOTICES.md lists for this platform's build and, in the Google
/// Play build, the ad libraries. The texts load only when the list opens.
void registerLicences() => LicenseRegistry.addLicense(() async* {
  final platform = defaultTargetPlatform.name;
  final notices = readNotices(
    await rootBundle.loadString('THIRD-PARTY-NOTICES.md'),
  );
  for (final notice in notices) {
    if (notice.builds.any((build) => build.toLowerCase() == platform)) {
      yield LicenseEntryWithLineBreaks([notice.name], notice.text);
    }
  }
  yield* Stream.fromIterable(adLicenses());
});
