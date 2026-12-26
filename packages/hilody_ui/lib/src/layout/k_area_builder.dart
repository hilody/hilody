import 'package:material_ui/material_ui.dart';

/// Hands [builder] the size of the area it was given, for what is drawn to
/// measure. Not for picking a layout by width.
class KAreaBuilder extends StatelessWidget {
  const KAreaBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, Size size) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => builder(context, box.biggest),
  );
}
