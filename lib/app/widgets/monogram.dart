import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/domain/server.dart';

/// The colour of a server's identity in the current theme.
///
/// [color] the server's identity colour.
/// [colors] the tokens of the current theme.
Color serverColorOf(ServerColor color, PeercatColors colors) => switch (color) {
  .teal => colors.srvTeal,
  .violet => colors.srvViolet,
  .raspberry => colors.srvRaspberry,
  .slate => colors.srvSlate,
  .cocoa => colors.srvCocoa,
};

/// A server's letter on its identity colour, which marks its items and
/// cards; the colour never appears without the letter.
class Monogram extends StatelessWidget {
  /// Creates the monogram of a server profile.
  ///
  /// [profile] the server.
  /// [size] the side: 17 in rows, 26 in headers, 38 on cards.
  const new(this.profile, {this.size = 17, super.key});

  /// The server.
  final ServerProfile profile;

  /// The side.
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: serverColorOf(profile.color, colors),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Text(
        profile.monogram,
        style: TextStyle(
          color: colors.onServer,
          fontSize: size * 0.6,
          height: 1,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
