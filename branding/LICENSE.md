# Peercat branding

The code of Peercat is free software under the GNU General Public License, version 3 or (at your option) any later
version, with the additional permission in [LICENSE-EXCEPTION.md](../LICENSE-EXCEPTION.md); see
[LICENSE.md](../LICENSE.md).

The branding of Peercat is its name "Peercat" and its logo in every form: the image files in this folder, the app
icons (such as `windows/runner/resources/app_icon.ico` and the launcher and notification icons in
`android/app/src/main/res`) and the mark that `lib/app/widgets/cat_logo.dart` draws, also in the tray icon. The
interface icons from Material Symbols are not part of it; see [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md).

This file sets out how you may use the branding. It adds one term to the licence of the code, under section 7(c) of the
GNU GPL v3: a modified version that you distribute must be marked as different from Peercat (see "Modified versions").
Apart from that term, nothing in this file limits the permissions under copyright that the GNU General Public License or
the artwork licences below give you.

## The artwork

Copyright © 2026 Marek Grzyb.

The artwork, meaning the image files of the logo and the icons, is licensed under the Creative Commons
Attribution-ShareAlike 4.0 International licence (<https://creativecommons.org/licenses/by-sa/4.0/>) or, at your
option, under the GNU General Public License, version 3 or any later version, with the additional permission in
[LICENSE-EXCEPTION.md](../LICENSE-EXCEPTION.md). `logo.svg` is the preferred form for modifying the logo.

These licences cover only the copyright in the artwork. They grant no rights to use the name or the logo as a
trademark.

SPDX identifier: `CC-BY-SA-4.0 OR GPL-3.0-or-later WITH GPL-3.0-linking-exception`.

## The name and the logo

"Peercat" and the Peercat logo, in every form listed above, are trademarks of Marek Grzyb. As section 7(e) of the GNU
GPL v3 permits, no rights under trademark law to use them are granted, except the ones below.

You may use the name, the logo and the icons in these ways:

1. To redistribute official builds of Peercat, meaning the installers and packages that Marek Grzyb publishes as
   releases of Peercat, exactly as they were published, for example on mirrors or in software collections.
2. To distribute builds that you make from the source code of a release, or of any commit on the main branch, of the
   official repository, <https://github.com/GrzybDev/Peercat> (or the repository that its README names as its
   successor), for example in a software collection, a Linux distribution or a package manager. This item covers only
   builds that contain none of the Google Play Libraries defined in [LICENSE-EXCEPTION.md](../LICENSE-EXCEPTION.md).
   Your build may differ from that source code only by changes that:
   - are needed to build, package, sign or install it on your platform or to meet the packaging rules of your
     collection, such as build settings, file locations, packaging files and the versions of the libraries it is
     built with;
   - leave out files that your build does not use;
   - turn off the app's own update check;
   - fix a bug or a security problem, if the fix is in the official repository, or you have submitted it there and it
     has not been declined.

   Your build must not contain advertising or tracking. Apart from the changes above, it must not add features or
   other programs to the app, or change what the app does or the texts it shows.
3. To name, describe and link to the builds in items 1 and 2, for example in a package index or in the listing of a
   software collection.
4. To refer to Peercat truthfully, for example in an article or a review, or to say that your software works with
   Peercat.

Items 1 and 2 do not cover publishing Peercat as your own app, under your own developer account, in an app store such
as Google Play, Apple's App Store, the Microsoft Store, the Amazon Appstore or the Galaxy Store. F-Droid and other
F-Droid repositories, Flathub, the Snap Store, Linux distributions and package managers are not app stores in this
sense.

In every case, do not suggest that you made Peercat or that Marek Grzyb endorses you or your product, do not present
the builds in item 2 as official releases, and do not make the name or the logo part of your own name or logo.

## Modified versions

If you distribute a modified version of Peercat that item 2 does not cover, mark it as different from Peercat, as
section 7(c) of the GNU GPL v3 permits: give it a name of its own that cannot be confused with "Peercat", use that name
in the app and wherever you distribute it, and do not name Marek Grzyb as its publisher, for example in its Windows file
properties. You may say that it is based on Peercat. Names that other programs or the build use, such as the Dart
package name `peercat`, the name of the executable and the application id `dev.grzyb.peercat`, may stay.

The permissions above do not cover the logo or the icons for such a version, so give it a logo and icons of its own
that cannot be confused with Peercat's.

None of this section applies to source code that you publish, such as a fork used to work on changes: it may keep the
name and the icons as long as you do not distribute builds of it under the name or the icons.

For any other use of the name or the logo, ask first by opening an issue in the official repository.
