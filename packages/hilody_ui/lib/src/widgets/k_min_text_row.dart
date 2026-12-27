import 'package:material_ui/material_ui.dart';

import '../tokens/k_space.dart';
import 'k_inline_notice_row.dart';

/// One line of [leading], [text] and [actions], centred. When the text beside
/// the actions would be narrower than [minTextWidth] (at text scale 1), they
/// go below it, at the end edge, and wrap when narrow.
class KMinTextRow extends StatelessWidget {
  const KMinTextRow({
    super.key,
    required this.leading,
    required this.text,
    this.actions = const [],
    this.minTextWidth = 120,
  });

  final Widget leading;
  final Widget text;
  final List<Widget> actions;
  final double minTextWidth;

  @override
  Widget build(BuildContext context) => KInlineNoticeRow(
    icon: leading,
    text: text,
    action: actions.isEmpty
        ? null
        : Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: KSpace.x1,
            runSpacing: KSpace.x1,
            children: actions,
          ),
    forceStacked: false,
    minTextWidth:
        MediaQuery.textScalerOf(context).scale(14) / 14 * minTextWidth,
  );
}
