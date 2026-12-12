import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const SegepesApp());
}

class SegepesApp extends StatelessWidget {
  const SegepesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'SEGEPES',
      home: Scaffold(),
    );
  }
}
