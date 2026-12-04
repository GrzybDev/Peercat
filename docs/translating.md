# Translating Peercat

Every text Peercat shows is in ARB files, Flutter's JSON format for messages, so translating needs no code beyond
naming a new language in two places.

- `lib/l10n/app_en.arb`: the English base texts. The `@` entry after a text says where it appears when the text alone
  does not, and what its placeholders hold.
- `lib/l10n/app_pl.arb`: the Polish translation, with values only.
- `l10n.yaml`: names `app_en.arb` as the template. Flutter generates `lib/l10n/app_localizations*.dart` from the files
  (`generate: true` in `pubspec.yaml`); the generated files are not committed.
- `packages/ads_admob/lib/l10n/ads_en.arb` and `ads_pl.arb`: the texts of the ads, which only the Google Play build
  shows ([Variants](architecture/variants.md)). The package has its own `l10n.yaml`, and its generated
  `ad_localizations*.dart` are committed: `flutter pub get` in `packages/ads_admob` writes them again, and CI fails
  when they are out of date.

Keep the keys, the `{placeholders}` and the message syntax as they are, and translate only the text. Messages that
depend on a number or a choice use
[ICU MessageFormat](https://unicode-org.github.io/icu/userguide/format_parse/messages/) with the plural categories of
the language; in a `select`, keep the branch names:

```text
{count, plural, =1{1 active} other{{count} active}}
{count, plural, =1{1 aktywny} few{{count} aktywne} many{{count} aktywnych} other{{count} aktywnego}}
```

A text missing from a translation shows in English. Numbers and dates follow the language through intl, so the files
hold no number or date formats.

## Adding a language

1. Copy `lib/l10n/app_en.arb` to `app_<language>.arb`, using a code such as `de`, set `@@locale` to that code, leave
   out the `@` entries and translate the values.
2. Do the same with `packages/ads_admob/lib/l10n/ads_en.arb`, then run `flutter pub get` in `packages/ads_admob`.
3. Add the code and the language's own name to `_languageName` and to the list in `_chooseLanguage` in
   `lib/features/settings/settings_page.dart`.
4. Add the code and F-Droid's name for the locale, such as `de-DE`, to `_storeLocales` in `tool/platform_texts.dart`.
5. Run `dart run tool/platform_texts.dart`, then the checks in [CONTRIBUTING.md](../CONTRIBUTING.md#checks).

## Texts outside the app

Some texts are read without running Peercat: by Linux desktops and software centres, and by F-Droid.
`tool/platform_texts.dart` writes them from the ARB files:

| Files | Keys |
|---|---|
| `linux/packaging/dev.grzyb.peercat.desktop`, the desktop entry | `appGenericName`, `appDescription`, `appKeywords` |
| `linux/packaging/dev.grzyb.peercat.xml`, the MIME types of link containers | `fileTypeContainer` |
| `linux/packaging/dev.grzyb.peercat.metainfo.xml`, the AppStream metadata | `appDescription`, `appAbout` |
| `fastlane/metadata/android/` (F-Droid) | `appDescription`, `appAbout`, `appFeatures`, `appPrivacy`, `whatsNew` |

`appDescription` is F-Droid's short description, at most 80 characters. `appKeywords` is a list that separates and
ends its words with semicolons. `whatsNew` describes the coming release and becomes the changelog of its version codes
([Releasing](releasing.md)). After changing any of these keys, write the files again and commit them:

```sh
dart run tool/platform_texts.dart
```

With `--check` the script changes nothing and fails while a file is out of date, as it does in CI.

## Style

The rules are in [CONTRIBUTING.md](../CONTRIBUTING.md#code-rules): texts are neutral, factual and impersonal, promise
nothing that does not exist and name no other apps. Polish texts are natural and gender-neutral, and use Polish words
instead of loanwords where they exist.
