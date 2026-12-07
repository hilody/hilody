import 'package:material_ui/material_ui.dart';

import '../tokens/k_layout.dart';
import '../tokens/k_shape.dart';
import 'k_bottom_bar_button.dart';

/// One button of a [KBottomBar]: an icon pair and the name that is its tooltip
/// and its accessible label.
class KBottomBarItem {
  const KBottomBarItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Floating icon-only navigation bar: [KLayout.bottomBar] tall, raised, with
/// equal-width buttons inside a small side padding. A tight height from the parent
/// (the one-row layout) wins over the default. The chosen button shows a pill and its filled icon;
/// [selectedIndex] null highlights none.
///
/// The bar has no outer margin and no system-inset handling: its parent sets
/// its width and position. No items renders nothing. Each button is a
/// button node with a selected state, named by its label (the tooltip adds no
/// second announcement); Tab, Enter and Space work.
class KBottomBar extends StatelessWidget {
  const KBottomBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<KBottomBarItem> items;
  final int? selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 3,
      shadowColor: scheme.shadow,
      color: scheme.surfaceContainerHigh,
      shape: KShape.of(KRadius.floating),
      child: SizedBox(
        height: KLayout.bottomBar,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KLayout.bottomBarPadding,
          ),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: KBottomBarButton(
                    item: items[i],
                    selected: i == selectedIndex,
                    onPressed: () => onSelected(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
