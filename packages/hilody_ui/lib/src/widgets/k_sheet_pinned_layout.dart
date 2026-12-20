import 'package:material_ui/material_ui.dart';

/// Lays out a sheet body with a pinned [header] above [pinnedBody], and folds
/// [header] into a single [CustomScrollView] with [unpinnedSlivers] when the
/// available height is too short (such as landscape phones with the keyboard
/// open) so nothing overflows and every control stays reachable.
///
/// [header] is kept under a stable [GlobalKey] so crossing the height threshold
/// (e.g. when the software keyboard opens) preserves stateful controls such as
/// search text fields and their focus.
class KSheetPinnedLayout extends StatefulWidget {
  const KSheetPinnedLayout({
    super.key,
    required this.header,
    required this.pinnedBody,
    required this.unpinnedSlivers,
    this.minPinnedHeight = 300,
  });

  final Widget header;
  final Widget pinnedBody;
  final List<Widget> unpinnedSlivers;

  /// Minimum height (at 100 % text scale) needed to keep [header] pinned above
  /// [pinnedBody]. Scaled with the current text scale so enlarged headers unpin
  /// before crowding out the body.
  final double minPinnedHeight;

  @override
  State<KSheetPinnedLayout> createState() => _KSheetPinnedLayoutState();
}

class _KSheetPinnedLayoutState extends State<KSheetPinnedLayout> {
  final GlobalKey _headerKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.5);
    final threshold = widget.minPinnedHeight * (1.0 + (scale - 1.0) * 0.6);
    final keyedHeader = KeyedSubtree(key: _headerKey, child: widget.header);
    return LayoutBuilder(
      builder: (context, constraints) {
        final pinned =
            !constraints.hasBoundedHeight || constraints.maxHeight >= threshold;
        if (pinned) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              keyedHeader,
              Expanded(child: widget.pinnedBody),
            ],
          );
        }
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: keyedHeader),
            ...widget.unpinnedSlivers,
          ],
        );
      },
    );
  }
}
