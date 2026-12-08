import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The grey bar that stands for a section or group title while a page loads.
/// A share of the width on mobile; a short fixed bar on desktop, where a
/// share of the full content width would look longer than any real title.
class SkeletonTitleBar extends StatelessWidget {
  const SkeletonTitleBar({
    super.key,
    required this.fontSize,
    this.alwaysShareOfWidth = false,
  });

  final double fontSize;

  /// A page that stays in a narrow column on desktop keeps the share of the
  /// width there too, as the bar always was on that page.
  final bool alwaysShareOfWidth;

  /// Desktop width of the bar: the design's width of a title placeholder.
  static const double desktopWidth = 140;

  @override
  Widget build(BuildContext context) {
    if (alwaysShareOfWidth || FormFactor.of(context) != FormFactor.desktop) {
      return KSkeletonLine(fontSize: fontSize, widthFactor: 0.3);
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(
        width: desktopWidth,
        child: KSkeletonLine(fontSize: fontSize, widthFactor: 1),
      ),
    );
  }
}
