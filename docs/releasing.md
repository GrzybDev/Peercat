# Releasing

A release starts with a version tag. The tag runs [`release.yml`](../.github/workflows/release.yml), which builds every
platform and leaves a draft GitHub release; publishing the draft is a maintainer's decision. The Google Play bundle
comes from a second workflow, run by hand, and F-Droid builds its own APKs from the tag.

## Versions

The version is `version` in `pubspec.yaml`, such as `1.0.0+1`: the version users see, then the build number after the
`+`. The build number must be between 1 and 999, which `android/app/build.gradle.kts` checks, and rises with every
release, as Android updates an app only to a higher version code. Each split APK carries 1000 times its ABI's number
plus the build number (armeabi-v7a 1, arm64-v8a 2, x86_64 4), so build 1 gives 1001, 2001 and 4001; the Google Play
bundle carries the build number itself.

1. Raise `version` in `pubspec.yaml`.
2. Describe the release in `whatsNew` in each `lib/l10n/app_*.arb` and run `dart run tool/platform_texts.dart`, which
   writes it as the F-Droid changelog of the new version codes ([Translating](translating.md)).
3. Commit, and push the tag `v<version>`, such as `v1.0.1`, on that commit.

## What a release run does

The run first passes every job of [`ci.yml`](../.github/workflows/ci.yml) and fails when the tag is not `v` followed by
the version in `pubspec.yaml`. The builds then make these files:

| Job | Files |
|---|---|
| `windows` | `Peercat-win-Setup.exe`, `Peercat-win-Portable.zip`, Velopack's files |
| `linux` (x64, arm64) | `Peercat-linux-<arch>.AppImage`, `peercat-<version>-linux-<arch>.tar.gz`, Velopack's files |
| `android` | `Peercat-<version>-android-<abi>.apk` for each ABI, `desugar_jdk_libs-<version>-source.tar.gz` |
| `publish` | the source of the AppImage runtime and of its libfuse |

Velopack's files (`*.nupkg`, `releases.*.json`, `assets.*.json`, `RELEASES*`) are what installed copies update from
([Desktop](architecture/desktop.md#updates)); to try an update before publishing, point `PEERCAT_UPDATE_SOURCE` at a
folder of them. The Linux builds run in an Ubuntu 22.04 container, so they start on glibc 2.35 and later. The licences
of desugar_jdk_libs and of the AppImage runtime's libfuse ask for their source; when desugar_jdk_libs or vpk changes
version, the run fails until `DESUGAR_*`, or `APPIMAGE_RUNTIME_COMMIT` and `LIBFUSE_*`, in `release.yml` match.
`publish` creates the draft, titled with the tag and with generated notes, once every build succeeded. Debug symbols
stay as artefacts of the run (`symbols-*`) and are never released.

## Signing

The `android` job signs the APKs with the release key from the secrets `ANDROID_*`; Linux files are not signed. Windows
files are signed by hand on the machine that holds the certificate's smart card: the `windows` job hands the command of
the `codesign` action of [GrzybDev/actions](https://github.com/GrzybDev/actions) to `vpk pack`, which signs Peercat's
files, Velopack's stubs and the installer as it packs, while Microsoft's C++ runtime keeps Microsoft's signature. The
command uploads the files to a private signing store, reached through the secrets `AWS_*`, and takes back only copies
with a valid signature by the certificate that the variable `SIGNING_SUBJECT` names. While the job waits, run this on
the signing machine, from a clone of GrzybDev/actions, whose README describes the store:

```powershell
codesign\sign-pending.ps1 -Watch
```

It lists each round of files before the card asks for its PIN: enter it only when they belong to the running release.
Files not signed within 60 minutes fail the job.

## Google Play

[`release-play.yml`](../.github/workflows/release-play.yml) builds the Google Play bundle; run it by hand from the
version's tag (`gh workflow run release-play.yml --ref v<version>`). After CI's jobs it switches the checkout to the
Play variant ([Variants](architecture/variants.md)) and builds the bundle with the real AdMob app id and ad units from
the secrets `ADMOB_*`, signed with the upload key from the secrets `PLAY_UPLOAD_*`. It fails unless it runs from a tag
that matches `pubspec.yaml` with every secret set, and when the bundle names Google's test ids or lacks the Next-Gen ads
SDK or `RECEIVE_BOOT_COMPLETED`, which WorkManager needs after a reboot. The bundle is the run's artefact `play-bundle`,
which a maintainer uploads to the Play Console; it is never a file of the GitHub release.

## F-Droid

[`fdroid/dev.grzyb.peercat.yml`](../fdroid/dev.grzyb.peercat.yml) is Peercat's build recipe for F-Droid. F-Droid builds
each ABI from the version's tag with `--flavor foss`, unsigned, and publishes the APKs of the GitHub release, signed
with the key that `AllowedAPKSigningKeys` names, only when its own build matches them; Flutter writes the project's path
into the APKs, so the `android` job builds in the folders F-Droid uses, one ABI at a time. With `UpdateCheckMode: Tags`
and `AutoUpdateMode: Version`, F-Droid adds each new `v` tag by itself with the version codes of `VercodeOperation`,
and takes the listing and changelogs from `fastlane/metadata`. When the workflows move to another Flutter version, the
recipe's `srclibs` and `ndk` move with them.
