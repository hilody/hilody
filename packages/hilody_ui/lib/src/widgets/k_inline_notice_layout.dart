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
    required this.compact,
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

  /// Buttons sit in a row under the text (the × stays at the top right).
  final bool underText;

  /// The one button goes under the text, at the end, whatever the measure
  /// says (a title line, or a large text scale); otherwise the row measures.
  final bool stacked;
  final bool compact;

  static const double _gap = KSpace.x3;

  @override
  Widget build(BuildContext context) {
    if (underText) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          icon,
          const SizedBox(width: _gap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text,
                if (action != null)
                  Padding(
                    padding: EdgeInsets.only(
                      top: KSpace.x1,
                      bottom: compact ? 0 : KSpace.x1,
                    ),
                    child: Wrap(
                      spacing: KSpace.x2,
                      runSpacing: KSpace.x1,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [action!, ?second],
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
          ?dismiss,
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
