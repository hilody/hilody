import 'package:material_ui/material_ui.dart';

import '../tokens/k_space.dart';
import 'k_inline_notice_row.dart';

/// Arrangement of the parts of a `KInlineNotice`: icon, text, buttons and ×.
/// Used by the notice only; not exported.
class KInlineNoticeLayout extends StatelessWidget {
  const KInlineNoticeLayout({
    super.key,
    required this.icon,
    required this.text,
    required this.underText,
    required this.stacked,
    this.action,
    this.second,
    this.dismiss,
    this.trailing,
  });

  final Widget icon;
  final Widget text;
  final Widget? action;
  final Widget? second;
  final Widget? dismiss;

  /// Icon action at the end of the first line (never stacked).
  final Widget? trailing;

  /// Buttons sit in a row under the text, at the end edge of the strip (the ×
  /// stays at the top right, on the text's line).
  final bool underText;

  /// The one button goes under the text, at the end, whatever the measure
  /// says (a title line, or a large text scale); otherwise the row measures.
  final bool stacked;

  static const double _gap = KSpace.x3;

  @override
  Widget build(BuildContext context) {
    if (underText) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              icon,
              const SizedBox(width: _gap),
              Expanded(child: text),
              ?trailing,
              ?dismiss,
            ],
          ),
          if (action != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KSpace.x1),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: KSpace.x2,
                runSpacing: KSpace.x1,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [action!, ?second],
              ),
            ),
        ],
      );
    }
    return KInlineNoticeRow(
      icon: icon,
      text: text,
      action: action,
      trailing: trailing,
      forceStacked: stacked,
    );
  }
}
