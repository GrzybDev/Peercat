# Desktop

On Windows and Linux, closing the window keeps Peercat running in the tray, so the servers stay watched for the tray
icon and the notifications. `DesktopServices` starts the window, the tray icon, the taskbar button and the registration
for links and files, and `DesktopController` keeps them in step with the settings. Most of them wrap nativeapi, whose
three packages `pubspec.yaml` pins together: upgrade them deliberately and retest the tray, the window and the taskbar.

## Window and tray

Peercat draws its own title bar on Windows, and on Linux where a compositor runs. Closing the window asks whether to
hide it to the tray or to quit, until the answer is remembered; where no tray shows the icon, closing quits. The
taskbar button, or the launcher entry on Linux, shows the overall progress and how many things need attention. While
the window is hidden on Windows, Peercat asks for a low memory priority and the efficiency mode (EcoQoS).

The tray icon is the cat's head with a badge that counts what needs attention; Linux panels do not tell whether they
are light or dark, so there it keeps the logo's colours. Its tooltip gives the total speeds (a switch in Settings ›
Computer), what is active, what waits and how many servers answer. Its menu opens Peercat, adds from the clipboard or
a file, lists what needs attention, and resumes, pauses, limits and slows down all connected servers or each alone.
Windows builds the menu as it opens; a Linux tray reads it over D-Bus at any time, so there it is rebuilt on changes.

On Windows a click on the icon opens a compact window of 380 by 600 logical pixels above the icon, or below it when the
taskbar is at the top, with the speeds, the chart, what needs attention, what is active, and pausing and the slow mode
for every server; it hides when it loses the focus. A double click opens the full window, as a click does on Linux,
whose trays do not tell where their icons are. Linux shows tray icons only where a StatusNotifierWatcher runs with a
host, as on KDE, Xfce, Cinnamon and GNOME with the AppIndicator extension. `LinuxTrayHost` follows the watcher on the
session bus and registers the icon again when a panel restarts; without a tray, a start in the tray shows the window
after ten seconds.

In a window at least 800 logical pixels wide, the transfers screen switches between the list with its details panel
and a dense table: columns to choose, resize and sort by, selection with click, Ctrl and Shift, keyboard commands, a
context menu, the filters in a side list and the details below or beside the table.

## Start, shortcut and single instance

Starting with the system writes the system's own autostart entry, named `dev.grzyb.peercat` (a Run key value on
Windows); with Start in the tray on, it passes `--minimized` and the window stays hidden. On Linux the entry starts the
AppImage file itself and is rewritten at each start, as an AppImage may have moved. The global shortcut, `Ctrl+Alt+P`
by default, shows or hides the window: a hot key on Windows, a key grab on X11. Wayland gives programs no global key
grab, and nativeapi's grab there reaches only X11 windows in focus, so a Wayland session's settings leave it out.

One Peercat runs per user session. On Windows a later launch, such as a magnet link opened in a browser, hands its
arguments, with file paths made absolute, to the running window and exits before it starts an engine. On Linux the GTK
application of the same id hands them over D-Bus; without a session bus, each launch runs on its own.

Release builds register Peercat for the current user for the kinds of links and files left on in Settings › File and
link associations: in the registry on Windows, and on Linux as a desktop entry, MIME types and icons under
`$XDG_DATA_HOME`, made from the bundle's `share/` folder ([Translating](../translating.md) covers their texts).

## Files on this computer

Opening an item's file or folder, or showing it in the file manager, needs its path on this computer. `localPathOf` in
`lib/domain/local_paths.dart` maps a server's path through the first of that server's mappings (Settings › Computer ›
Path mapping) whose folder holds it, such as a NAS folder and the share it is mounted as; Windows paths compare without
case. A server at a loopback address needs no mapping. Explorer selects the item on Windows, and on Linux the file
manager does through the freedesktop `FileManager1` interface, or else the item's folder opens.

## Updates

The Windows installation and the AppImage update themselves through Velopack, the AppImage only on glibc 2.39 or
newer, which Velopack's Linux library needs; on older systems every look fails. `Updater` calls Velopack's C library,
which the build downloads pinned to a version and hash and which loads only while an update is looked for or applied.
A build started from its folder, the tar.gz and distribution packages have no updater and show no updates. On
Windows the runner answers Velopack's install, update and uninstall hooks without a window; before an uninstall it
removes what Peercat wrote for the user, such as the autostart entry and the link and file handlers.

`updatesProvider` looks a minute after the start and then once a day while Settings › About › Look for updates every
day is on; hourly ticks compare the clock with the last look, since timers stand still while the computer sleeps, and
retry a failed look. It reads Peercat's GitHub releases without pre-releases, downloads away from the UI thread and
installs the new version when Peercat quits, or at once with the restart button. An update downloaded by a run that
the system ended installs at the next start, before any window shows. `PEERCAT_UPDATE_SOURCE` names a folder of
packages that `vpk pack` made to update from instead, to try a release before it is published.

Code: `lib/platform/desktop/`, `lib/features/tray/`, `lib/app/desktop_controller.dart`, `lib/app/desktop_bridge.dart`,
`lib/features/settings/updates.dart`, `windows/runner/`, `linux/runner/`.
