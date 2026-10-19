import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const PeercatApp());
}

/// The root widget of Peercat.
class PeercatApp extends StatelessWidget {
  /// Creates the root widget.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Peercat',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2B4EE6)),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF2B4EE6),
        brightness: Brightness.dark,
      ),
      home: const Scaffold(),
    );
  }
}
