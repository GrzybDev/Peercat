import 'dart:async';

import 'package:flutter/services.dart' show appBuildName;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/layout.dart';
import 'package:peercat/app/licences.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/cat_logo.dart';
import 'package:peercat/app/widgets/choice_tiles.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/app/widgets/sections.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/dashboard/customize_sheet.dart';
import 'package:peercat/features/settings/licence_text.dart';
import 'package:peercat/features/settings/notification_settings.dart';
import 'package:peercat/features/settings/settings_sections.dart';
import 'package:peercat/features/settings/updates.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/links.dart';
import 'package:peercat_ads/peercat_ads.dart';

/// A part of the settings, a page of its own on a phone and an entry of the
/// side list on a desktop.
enum SettingsSection {
  /// Theme, language, dashboard, numbers and dates.
  appearance(Symbols.palette_rounded),

  /// Which events each server tells about.
  notifications(Symbols.notifications_rounded),

  /// How often servers are asked.
  refresh(Symbols.sync_rounded),

  /// What adding asks and where things go.
  adding(Symbols.add_link_rounded),

  /// What Peercat opens from the system.
  associations(Symbols.link_rounded),

  /// Start, tray and closing on a desktop.
  computer(Symbols.computer_rounded),

  /// Peercat itself.
  about(Symbols.info_rounded);

  new(this.icon);

  /// The section's icon.
  final IconData icon;

  /// The sections this platform has.
  static List<SettingsSection> get available => [
    for (final section in values)
      if (section != .computer || desktopSystem) section,
  ];

  /// The section's name.
  ///
  /// [strings] the texts of the user's language.
  String title(AppLocalizations strings) => switch (this) {
    .appearance => strings.settingsAppearance,
    .notifications => strings.settingsNotifications,
    .refresh => strings.settingsRefresh,
    .adding => strings.settingsAdding,
    .associations => strings.settingsAssociations,
    .computer => strings.settingsComputer,
    .about => strings.settingsAbout,
  };
}

/// The settings; on a phone a list that opens each part, on a desktop the
/// parts beside their list.
class SettingsPage extends ConsumerWidget {
  /// Creates the page.
  ///
  /// [section] the part shown, or null for the start of the settings.
  const new({this.section, super.key});

  /// The part shown, or null for the start of the settings.
  final SettingsSection? section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final section = this.section;
    if (AppLayout.of(context).isDesktop) {
      return _DesktopSettings(section: section ?? .appearance);
    }
    if (section != null) {
      return Scaffold(
        appBar: AppBar(title: Text(section.title(strings))),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [SectionBody(section)],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(strings.navSettings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          const AppearanceSettings(),
          Overline(strings.settingsApp),
          GroupCard(
            children: [
              _SectionLink(
                icon: Symbols.dns_rounded,
                title: strings.navServers,
                subtitle: strings.serversHint,
                onTap: () => context.go('/servers'),
              ),
              for (final section in SettingsSection.available)
                if (section != .appearance)
                  _SectionLink(
                    icon: section.icon,
                    title: section.title(strings),
                    subtitle: _hint(strings, ref, section),
                    onTap: () => context.go('/settings/${section.name}'),
                  ),
            ],
          ),
          const AdSettings(layout: _adSection),
        ],
      ),
    );
  }

  static String _hint(
    AppLocalizations strings,
    WidgetRef ref,
    SettingsSection section,
  ) {
    final settings = ref.watch(settingsProvider);
    return switch (section) {
      .notifications => strings.notificationsHint,
      .refresh => strings.refreshHint(settings.refresh.inSeconds),
      .adding =>
        settings.addRightAway ? strings.addingRightAway : strings.addingReview,
      .associations => strings.associationsHint,
      .computer => strings.computerHint,
      .about => strings.aboutHint,
      .appearance => '',
    };
  }
}

Widget _adSection(String title, List<Widget> rows) => Column(
  crossAxisAlignment: .stretch,
  children: [
    Overline(title),
    GroupCard(children: rows),
  ],
);

class _SectionLink extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Symbols.chevron_right_rounded),
    onTap: onTap,
  );
}

// On a desktop the parts switch in place, without a page transition.
class _DesktopSettings extends StatefulWidget {
  const new({required this.section});

  final SettingsSection section;

  @override
  State<_DesktopSettings> createState() => _DesktopSettingsState();
}

class _DesktopSettingsState extends State<_DesktopSettings> {
  late SettingsSection _section = widget.section;

  @override
  Widget build(BuildContext context) {
    final section = _section;
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: Row(
        crossAxisAlignment: .stretch,
        children: [
          Material(
            color: colors.surface,
            child: SizedBox(
              width: 248,
              child: ListView(
                padding: const EdgeInsets.all(10),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
                    child: Text(strings.navSettings, style: text.titleLarge),
                  ),
                  for (final entry in SettingsSection.available)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: ListTile(
                        dense: true,
                        selected: entry == section,
                        selectedTileColor: colors.accentSoft,
                        selectedColor: colors.accentText,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Radii.field),
                        ),
                        leading: Icon(entry.icon, size: 20),
                        title: Text(entry.title(strings)),
                        onTap: () => setState(() => _section = entry),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Radii.field),
                      ),
                      leading: const Icon(Symbols.dns_rounded, size: 20),
                      title: Text(strings.navServers),
                      trailing: const Icon(
                        Symbols.arrow_outward_rounded,
                        size: 16,
                      ),
                      onTap: () => context.go('/servers'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          VerticalDivider(width: 1, thickness: 1, color: colors.line),
          Expanded(
            child: AnimatedSwitcher(
              duration: motion(context, Motion.toggle * 2),
              child: ListView(
                key: ValueKey(section),
                padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
                children: [
                  Align(
                    alignment: AlignmentDirectional.topStart,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Column(
                        crossAxisAlignment: .stretch,
                        children: [
                          Text(
                            section.title(strings),
                            style: text.headlineSmall,
                          ),
                          SectionBody(section),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The settings of one part.
class SectionBody extends StatelessWidget {
  /// Creates the part.
  ///
  /// [section] the part.
  const new(this.section, {super.key});

  /// The part.
  final SettingsSection section;

  @override
  Widget build(BuildContext context) => switch (section) {
    .appearance => const AppearanceSettings(),
    .notifications => const NotificationSettings(),
    .refresh => const RefreshSettings(),
    .adding => const AddingSettings(),
    .associations => const AssociationsSettings(),
    .computer => const ComputerSettings(),
    .about => const AboutSettings(),
  };
}

/// Theme, language, the dashboard, numbers and dates.
class AppearanceSettings extends ConsumerWidget {
  /// Creates the settings.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final visible = [
      for (final section in settings.sections)
        if (!settings.hiddenSections.contains(section)) section,
    ];
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Overline(strings.settingsLook),
        ChoiceTiles<ThemeChoice>(
          selected: settings.theme,
          onSelected: (theme) =>
              notifier.update((s) => s.copyWith(theme: theme)),
          choices: [
            Choice(
              value: .system,
              icon: Symbols.brightness_auto_rounded,
              title: strings.themeSystem,
              subtitle: strings.themeSystemHint,
            ),
            Choice(
              value: .light,
              icon: Symbols.light_mode_rounded,
              title: strings.themeLight,
            ),
            Choice(
              value: .dark,
              icon: Symbols.dark_mode_rounded,
              title: strings.themeDark,
            ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        GroupCard(
          children: [
            ListTile(
              leading: const Icon(Symbols.translate_rounded),
              title: Text(strings.language),
              subtitle: Text(_languageName(strings, settings.language)),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () => unawaited(_chooseLanguage(context, ref)),
            ),
            ListTile(
              leading: const Icon(Symbols.space_dashboard_rounded),
              title: Text(strings.startScreenAndSections),
              subtitle: Text(
                [
                  if (settings.startScreen == .transfers)
                    strings.navTransfers
                  else
                    strings.navDashboard,
                  strings.sectionsShown(
                    visible.length,
                    settings.sections.length,
                  ),
                ].join(' · '),
              ),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () => unawaited(showCustomizeSheet(context)),
            ),
            SwitchListTile(
              secondary: const Icon(Symbols.contrast_rounded),
              title: Text(strings.pureBlack),
              subtitle: Text(strings.pureBlackHint),
              value: settings.pureBlack,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(pureBlack: value)),
            ),
          ],
        ),
        Overline(strings.settingsNumbers),
        GroupCard(
          children: [
            SwitchListTile(
              secondary: const Icon(Symbols.show_chart_rounded),
              title: Text(strings.averageSpeeds),
              subtitle: Text(strings.averageSpeedsHint),
              value: settings.averageSpeeds,
              onChanged: (value) =>
                  notifier.update((s) => s.copyWith(averageSpeeds: value)),
            ),
          ],
        ),
        const SizedBox(height: Spacing.cardGap),
        ChoiceTiles<bool>(
          selected: settings.relativeDates,
          onSelected: (relative) =>
              notifier.update((s) => s.copyWith(relativeDates: relative)),
          choices: [
            Choice(
              value: true,
              icon: Symbols.history_rounded,
              title: strings.relativeDates,
              subtitle: strings.relativeDatesHint,
            ),
            Choice(
              value: false,
              icon: Symbols.calendar_month_rounded,
              title: strings.fullDates,
              subtitle: strings.fullDatesHint,
            ),
          ],
        ),
      ],
    );
  }

  static String _languageName(AppLocalizations strings, String? code) =>
      switch (code) {
        'pl' => 'Polski',
        'en' => 'English',
        _ => strings.languageSystem,
      };

  static Future<void> _chooseLanguage(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final current = ref.read(settingsProvider).language;
    return showDialog<void>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(strings.language),
        children: [
          for (final code in [null, 'pl', 'en'])
            ListTile(
              title: Text(_languageName(strings, code)),
              trailing: code == current
                  ? const Icon(Symbols.check_rounded)
                  : null,
              onTap: () {
                ref
                    .read(settingsProvider.notifier)
                    .update(
                      (s) => code == null
                          ? s.copyWith(clearLanguage: true)
                          : s.copyWith(language: code),
                    );
                Navigator.pop(context);
              },
            ),
        ],
      ),
    );
  }
}

/// The about part: what Peercat is, its licence and the licences of what it
/// is built from.
class AboutSettings extends ConsumerWidget {
  /// Creates the part.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        const SizedBox(height: 16),
        Row(
          spacing: 14,
          children: [
            const CatLogo(size: 56),
            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(strings.appTitle, style: text.headlineSmall),
                  Text(
                    strings.appDescription,
                    style: text.bodyMedium!.copyWith(color: colors.ink2),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            '${strings.aboutVersion(appBuildName ?? '')}\n'
            '${strings.aboutLegalese}',
            style: text.bodySmall!.copyWith(color: colors.ink2, height: 1.45),
          ),
        ),
        GroupCard(
          children: [
            ListTile(
              leading: const Icon(Symbols.balance_rounded),
              title: Text(strings.licence),
              subtitle: const Text('GPL-3.0-or-later'),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(builder: (_) => const LicenceText()),
              ),
            ),
            ListTile(
              leading: const Icon(Symbols.library_books_rounded),
              title: Text(strings.componentLicences),
              trailing: const Icon(Symbols.chevron_right_rounded),
              onTap: () => showLicensePage(
                context: context,
                applicationName: strings.appTitle,
                applicationLegalese: strings.aboutLegalese,
                applicationIcon: const Padding(
                  padding: EdgeInsets.all(12),
                  child: CatLogo(size: 48),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Symbols.code_rounded),
              title: Text(strings.sourceCode),
              subtitle: Text(strings.sourceCodeHint),
              trailing: const Icon(Symbols.open_in_new_rounded),
              onTap: () => unawaited(
                ref.read(linkOpenerProvider).open(sourceOfThisVersion),
              ),
            ),
            ListTile(
              leading: const Icon(Symbols.shield_person_rounded),
              title: Text(strings.privacy),
              subtitle: Text(strings.privacyHint),
              trailing: const Icon(Symbols.open_in_new_rounded),
              onTap: () =>
                  unawaited(ref.read(linkOpenerProvider).open(privacyPage)),
            ),
          ],
        ),
        const UpdatesSection(),
        // The phone shows it at the end of the settings' start instead.
        if (AppLayout.of(context).isDesktop)
          const AdSettings(layout: _adSection),
      ],
    );
  }
}
