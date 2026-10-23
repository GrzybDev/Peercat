# Contributing to Peercat

## Reporting issues

Open an issue at <https://github.com/GrzybDev/Peercat/issues> with the version of Peercat (Settings › About), the
system it runs on, the server and its version (Transmission's version or JDownloader's build), the steps that lead to
the problem, what happened and what was expected. Leave out passwords, tokens, e-mail addresses and the addresses of
servers on the internet.

## Building and testing

[README.md](README.md#building-from-source) lists the requirements. The commands below run in the repository root,
unless they say otherwise, and in a POSIX shell, such as Git Bash on Windows.

### Checks

Each of these must pass before a pull request; CI runs them on every pull request too:

```sh
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed .
dart run tool/platform_texts.dart --check
dart run tool/variant.dart check
flutter analyze
flutter test
```

`tool/platform_texts.dart` writes the Linux desktop entry, MIME types and AppStream metadata in `linux/packaging` and
the F-Droid texts in `fastlane/metadata` from the ARB files; after a change to the texts they use, run
`dart run tool/platform_texts.dart` and commit what it writes. `tool/variant.dart check` fails when the checkout would
let Google Play code into the FOSS build.

### Tests against real servers

The tests in `test/live` read a real server and change nothing on it; without their variables they are skipped.

```sh
PEERCAT_TRANSMISSION_URL=http://host:9091/transmission/rpc flutter test test/live/transmission_live_test.dart
PEERCAT_MYJD_EMAIL=... PEERCAT_MYJD_PASSWORD=... flutter test test/live/my_jdownloader_live_test.dart
```

`PEERCAT_TRANSMISSION_USER` and `PEERCAT_TRANSMISSION_PASSWORD` sign in to a daemon that asks for them;
`PEERCAT_MYJD_DEVICE` picks a JDownloader by its name instead of the first one.

The JDownloader fixtures are recorded from a disposable JDownloader whose local API is on and which reaches the
invented files at `http://peercat-jd-files:8000`. Recording deletes everything in its lists and download folders:

```sh
PEERCAT_JDOWNLOADER=http://127.0.0.1:13128 flutter test test/clients/jdownloader/jdownloader_recorder_test.dart
```

### Android

Every Android build and run takes `--flavor foss`:

```sh
flutter build apk --debug --flavor foss
flutter build apk --release --flavor foss --split-per-abi --split-debug-info=build/symbols
dart run tool/apk_check.dart build/app/outputs/flutter-apk/app-*-foss-release.apk
```

`tool/apk_check.dart` fails when an APK carries Google's proprietary libraries or anything else F-Droid refuses. On
Linux, F-Droid's own scanner checks the APKs too, with fdroidserver at the version that
[`.github/workflows/ci.yml`](.github/workflows/ci.yml) pins:

```sh
python3 -m pip install --user fdroidserver==<version>
fdroid scanner --exit-code build/app/outputs/flutter-apk/app-*-foss-release.apk
```

A release build is signed with the key that `android/key.properties` names (`storeFile`, `storePassword`, `keyAlias`,
`keyPassword`), or the file that `PEERCAT_KEY_PROPERTIES` points to; without one it is signed with the debug key, and
`PEERCAT_UNSIGNED=true` leaves it unsigned.

The Kotlin tests and the licence check use the Gradle wrapper and `android/local.properties`, which the first Android
build writes:

```sh
cd android
./gradlew :app:testFossReleaseUnitTest
./gradlew -q :app:dependencies --configuration fossReleaseRuntimeClasspath > ../build/gradle-dependencies.txt
cd ..
dart run tool/licences.dart build/gradle-dependencies.txt
```

`tool/licences.dart` fails when a Dart package or a Maven library is under a licence that may not be combined with
Peercat's, or when [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) does not name a Maven library.

### Windows and Linux

```sh
flutter build windows --release --split-debug-info=build/symbols
flutter build linux --release --split-debug-info=build/symbols
```

The Windows build lands in `build/windows/x64/runner/Release`, the Linux build in `build/linux/x64/release/bundle`, or
in `build/linux/arm64/release/bundle` on an arm64 machine, for which Flutter offers no SDK archive: there it runs from
a git checkout of its release tag. The first build downloads Velopack's library, pinned and checked against its hash,
from Velopack's GitHub releases.

An installed build looks for updates in a folder of packages that Velopack's `vpk pack` made, instead of GitHub, when
`PEERCAT_UPDATE_SOURCE` names that folder; [`.github/workflows/release.yml`](.github/workflows/release.yml) shows how
the releases are packed.

### Sizes

`tool/size_check.dart` compares a release build made as above with its target in `tool/footprint_budgets.json` and
warns when it is larger:

```sh
dart run tool/size_check.dart apk-arm64-v8a build/app/outputs/flutter-apk/app-arm64-v8a-foss-release.apk
dart run tool/size_check.dart windows-folder build/windows/x64/runner/Release
dart run tool/size_check.dart linux-x64-bundle build/linux/x64/release/bundle
```

## Code rules

- Material widgets come from the `material_ui` package, not from Flutter's own Material library. The analyser's rules
  (`very_good_analysis`) and `dart format` decide the style.
- `lib/domain` and `lib/clients` import no Flutter. `lib/features/<feature>` holds a feature's providers, pages and
  widgets, and `lib/platform` wraps each platform plugin in a small service of Peercat's own.
- State and dependency injection go through Riverpod 3 without code generation; no service locators and no repository
  or use-case layers.
- Keep the smallest clear solution: no speculative abstractions, near-duplicates or dead code.
- Every public member gets a one-sentence `///` summary and one short line per parameter (`[name] ...`), plus a line
  about the result only when the summary does not say it. Overrides take the documentation of what they override;
  private helpers whose name says it all get none.
- Comments only explain a non-obvious why: a constraint, a server's or a system's behaviour, a trade-off. They never
  narrate the code or tell the history of a change.
- Code, identifiers, comments and logs are in English. Texts that users see live only in the ARB files:
  `lib/l10n/app_en.arb` is the base and `lib/l10n/app_pl.arb` the Polish translation, and every text goes into both.
  Texts are neutral, factual and impersonal, promise nothing that does not exist and name no other apps; Polish texts
  are natural and gender-neutral and use Polish words instead of loanwords.
- Nothing blocks the UI thread, and nothing runs while Peercat is hidden or in the background unless it has to. A
  change that costs start time, memory, CPU, battery or network needs a reason.
- A command that changes items always passes a non-empty list of ids: without ids, Transmission applies it to every
  torrent.
- Screens use the colours, type and spacing of `lib/app/theme`.
- A new dependency comes at its latest stable version and passes `tool/licences.dart`; desktop plugins are pinned to
  exact versions. Dependencies are never patched or forked, and no Gradle file names a Google Play library.
- Third-party material that a build carries (a font, an image, a bundled library or program) gets its entry in
  [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md), laid out as the others, and its licence text there once, in the
  commit that adds it; the app's list of licences and `tool/licences.dart` read that file.
- Tests prove behaviour that can break, such as flows, edge cases and regressions, with invented data and recorded
  server responses in `test/fixtures`. Tests against a real server read its address from environment variables and
  skip without them; the live tests change nothing on the server, and the fixture recorder runs only against a
  disposable JDownloader.

## Commit rules

- One commit per reviewable unit: a feature, fix or refactor together with its tests, texts, translations and docs.
  Aim for 200 to 400 lines of hand-written code, and about 1,000 lines with tests at most.
- A subject line only: English, imperative, at most about 72 characters, no trailing period, no body and no trailers.
  Name screens by their role, never by the texts they show.
- A fix to a commit of the same pull request goes into that commit: `git commit --fixup=<commit>`, then
  `git rebase --autosquash main`.

## Pull requests

- Open a pull request against `main` from a branch of its own, with one topic per pull request.
- Say what changes and why, and link the issue it closes.
- For a change that users see, add screenshots in the light and the dark theme, at phone and desktop widths.
- Keep the branch on top of `main` by rebasing, not by merging `main` into it.

## Licence of contributions

Peercat is licensed under the GNU General Public License, version 3 or (at your option) any later version
([LICENSE.md](LICENSE.md)), with the additional permission for the Google Play Libraries in
[LICENSE-EXCEPTION.md](LICENSE-EXCEPTION.md). The permission lets the Google Play build of Peercat, which shows ads,
include your contribution.

By submitting a contribution, such as a pull request or a patch, you license it under these terms, including that
permission, and you agree that you have the right to license it under these terms. Code that you did not write may be
part of it only if its licence lets you license that code under these terms; code that is only under the GNU General
Public License, such as code from other GPL apps, does not. You keep the copyright in your contribution. No
contributor licence agreement, copyright assignment or sign-off line is required.

Changes to files under another licence, such as the fonts in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md), are
licensed under that licence. If you change the logo or the icons, you license your changes under both artwork
licences in [branding/LICENSE.md](branding/LICENSE.md), which also sets out how the name and the logo may be used.
