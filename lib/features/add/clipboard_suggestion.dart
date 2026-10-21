import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// Puts text on the clipboard as Peercat's own, which is never offered back
/// for adding.
///
/// [ref] the reference of the widget that copies.
/// [text] the text.
Future<void> copyToClipboard(WidgetRef ref, String text) async {
  ref.read(_notOfferedProvider.notifier).text = text.trim();
  await Clipboard.setData(ClipboardData(text: text));
}

// The clipboard's text not to offer: one offered once already, or
// Peercat's own.
final _notOfferedProvider = NotifierProvider<_NotOffered, String?>(
  _NotOffered.new,
);

class _NotOffered extends Notifier<String?> {
  @override
  String? build() => null;

  String? get text => state;

  set text(String? value) => state = value;
}

/// Offers a link that was copied elsewhere when Peercat comes back to the
/// front, as the settings ask; a tap opens it in the add flow, and nothing
/// is added without one.
class ClipboardSuggestion extends ConsumerStatefulWidget {
  /// Creates the offer.
  ///
  /// [child] the app below.
  const new({required this.child, super.key});

  /// The app below.
  final Widget child;

  @override
  ConsumerState<ClipboardSuggestion> createState() =>
      _ClipboardSuggestionState();
}

class _ClipboardSuggestionState extends ConsumerState<ClipboardSuggestion> {
  late final AppLifecycleListener _lifecycle;

  // Long enough to read a link and reach for the button.
  static const _shown = Duration(seconds: 8);

  @override
  void initState() {
    super.initState();
    // A desktop window comes back with its focus, a phone app as it resumes.
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_offer()));
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_offer()));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _offer() async {
    if (!ref.read(settingsProvider).suggestClipboard) return;
    final router = ref.read(routerProvider);
    // The compact tray window and the add flow have no room for an offer;
    // the add flow is pushed, so only the top page's location tells it.
    final location = router.state.uri.path;
    if (location == '/tray' || location.startsWith('/add')) return;
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (text == null || text.isEmpty || !mounted) return;
    if (text == ref.read(_notOfferedProvider.notifier).text) return;
    final groups = parseText(text);
    if (groups.isEmpty) return;
    ref.read(_notOfferedProvider.notifier).text = text;
    final context = router.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final strings = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: _shown,
          content: Row(
            spacing: 12,
            children: [
              const Icon(Symbols.content_paste_rounded),
              Expanded(
                child: Text(
                  switch (groups) {
                    [MagnetGroup(:final name?)] => strings.clipboardOfferOne(
                      name,
                    ),
                    _ => strings.clipboardOfferMany(
                      groups.fold(
                        0,
                        (sum, group) =>
                            sum +
                            (group is LinksGroup ? group.links.length : 1),
                      ),
                    ),
                  },
                  maxLines: 2,
                  overflow: .ellipsis,
                ),
              ),
            ],
          ),
          action: SnackBarAction(
            label: strings.clipboardAdd,
            onPressed: () => unawaited(router.push('/add', extra: text)),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
