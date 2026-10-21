import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The text of the GNU GPL, Peercat's licence, its paragraphs joined again
/// to fit any screen.
class LicenceText extends StatefulWidget {
  /// Creates the page.
  const new({super.key});

  @override
  State<LicenceText> createState() => _LicenceTextState();
}

class _LicenceTextState extends State<LicenceText> {
  late final Future<String> _text = DefaultAssetBundle.of(context)
      .loadString('LICENSE.md');

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = PeercatColors.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(strings.licenceTitle)),
      body: FutureBuilder(
        future: _text,
        builder: (context, snapshot) {
          final paragraphs = snapshot.data?.split(RegExp(r'\n[ \t]*\n'));
          if (paragraphs == null) return const SizedBox.shrink();
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: SelectionArea(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: paragraphs.length,
                  itemBuilder: (context, index) {
                    final raw = paragraphs[index];
                    // The licence centres its titles with leading spaces;
                    // their lines stay, the others flow.
                    final title = raw.startsWith('        ');
                    final joined = raw
                        .trim()
                        .split('\n')
                        .map((line) => line.trim())
                        .join(title ? '\n' : ' ');
                    return Padding(
                      padding: EdgeInsets.only(top: title ? 16 : 0, bottom: 10),
                      child: Text(
                        joined,
                        textAlign: title ? .center : .start,
                        style: title
                            ? text.titleSmall
                            : text.bodyMedium!.copyWith(
                                color: colors.ink2,
                                height: 1.45,
                              ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
