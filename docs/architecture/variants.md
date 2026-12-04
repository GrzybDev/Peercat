# Variants

Peercat has two builds. The FOSS build is every committed file as it is: the GitHub releases, F-Droid and every
desktop build. The Google Play build is the same Android app with ads; it swaps one Dart package and builds the
Android flavor `play`.

## What the Google Play build adds

Ads appear in three places: on the dashboard, at the end of the statistics and at the end of one server's statistics,
and only while a real server is connected, never for the sample servers alone (`adsAllowedProvider` in
`lib/app/ads.dart`). Each place shows a native ad drawn as one of Peercat's cards, or a banner when no native ad comes.
Nothing of Google's SDKs runs before a place first asks for an ad; then Google's consent form appears where the law
requires it, and the settings offer Google's privacy choices where they are required. A link under the dashboard's ad
and an entry in the settings play an optional rewarded ad, which hides all ads for 24 hours. The app's list of
licences adds the components that [THIRD-PARTY-NOTICES.md](../../THIRD-PARTY-NOTICES.md) marks `Builds: Google Play`.

## Packages and flavors

`pubspec.yaml` takes the package `peercat_ads` from `packages/ads_none`, whose `AdSlot` and `AdSettings` draw nothing.
`packages/ads_admob` is a package of the same name with the same public names, built on `google_mobile_ads`, which it
pins exactly together with the WebView packages that plugin brings; it has its own texts
([Translating](../translating.md)). Only the dashboard and statistics pages may place an `AdSlot`.

Android has the flavors `foss` and `play`, with one application id and different signing keys, and every Android build
and run names one with `--flavor`. `android/app/src/play` adds the AdMob app id to the manifest and registers the
native ad card (`AdCardFactory`), which is written against Google's Next-Gen ads SDK; `google_mobile_ads` compiles
against that SDK only with `--dart-define=USE_NEXT_GEN_SDK=true`, so every Play build and run passes it.
`android/app/src/foss` holds an empty counterpart. No Gradle file names a Google library: the ads SDK reaches the Play
build only through `google_mobile_ads`. The AdMob app id comes from the Gradle property `peercat.admobAppId` and the ad
units from `PEERCAT_AD_*` defines, which only the Play release passes ([Releasing](../releasing.md)); every other build
serves Google's test ads.

## Switching a checkout

```sh
dart run tool/variant.dart play
flutter run --flavor play --dart-define=USE_NEXT_GEN_SDK=true
dart run tool/variant.dart foss
```

`play` writes `pubspec_overrides.yaml`, which git ignores, to point `peercat_ads` at `packages/ads_admob`, and runs
`flutter pub get`; `foss` deletes it and runs `flutter pub get` again. The committed `pubspec.lock` is always the FOSS
one: CI's checks, the release's Android job and the F-Droid recipe run `flutter pub get --enforce-lockfile` on it, so it
must name no Play package, and `foss` must bring it back unchanged. CI analyses and tests `packages/ads_admob` inside
its own folder, as the root analysis leaves it out.

## Keeping Google's code out of the FOSS build

- `dart run tool/variant.dart check` changes nothing and fails when `pubspec.lock` or `.dart_tool/package_config.json`
  names `google_mobile_ads` or `packages/ads_admob`, or when a file other than the dashboard and statistics pages
  places an ad.
- CI fails when a Gradle file names a coordinate of the Google Play libraries, Play Billing or Firebase, which
  F-Droid's scanner refuses.
- `tool/apk_check.dart` fails when an APK holds classes of the Google Play libraries, Firebase or Play Billing, asks
  for the advertising id, carries Google's encrypted dependency metadata in its signing block (the Gradle file keeps
  that block out of APKs) or ships the desktop-only `libcnativeapi.so`.
- F-Droid's own scanner checks the release APKs in CI.
- `tool/licences.dart` fails when a Dart package or a Maven library is under a licence that may not be combined with
  Peercat's, or when THIRD-PARTY-NOTICES.md lacks a Maven library; it accepts the Google Play Libraries only with
  `--play`, which CI's Play job passes after building the bundle with test ads.

[CONTRIBUTING.md](../../CONTRIBUTING.md#android) has the commands. The Google Play build may link Google's libraries,
which are not free software, through the additional permission in [LICENSE-EXCEPTION.md](../../LICENSE-EXCEPTION.md):
it covers only the libraries it defines, only a build that contains them relies on it, and contributions are accepted
under it.

Code: `packages/ads_none/`, `packages/ads_admob/`, `lib/app/ads.dart`, `android/app/src/foss/`, `android/app/src/play/`,
`tool/variant.dart`, `tool/apk_check.dart`, `tool/licences.dart`.
