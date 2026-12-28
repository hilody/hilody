import 'package:material_ui/material_ui.dart';

/// [strip], then [header], over a [list] that has its own scroll. In a low
/// window or at large text the strip takes half the height at most and
/// scrolls, so the list keeps its room. A [strip] that comes or goes keeps the
/// scroll of the list.
class KStripOverList extends StatelessWidget {
  const KStripOverList({
    super.key,
    required this.strip,
    this.header,
    required this.list,
  });

  final Widget? strip;
  final Widget? header;
  final Widget list;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (strip case final strip?)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight / 2),
            child: SingleChildScrollView(primary: false, child: strip),
          ),
        ?header,
        Expanded(child: list),
      ],
    ),
  );
}
