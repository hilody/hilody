import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../extension/state/registry_entries.dart';
import 'nav_groups.dart';
import 'sidebar_bottom_fade.dart';
import 'sidebar_list.dart';
import 'sidebar_tail.dart';

/// Sidebar: 240 dp with labels, 72 dp rail with icons only. One scrolling list:
/// the nav items (a divider between the order bands in ARCHITECTURE.md), then
/// theme, sleep timer and the footer items (Settings). Its bottom fades while
/// there is more below.
///
/// The content is laid out at the width it is going to have and only clipped
/// while the width animates, so nothing overflows mid-change and the scroll
/// view keeps its place (and its offset) between rail and full.
class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.items,
    required this.selectedId,
    required this.expanded,
    required this.onSelect,
  });

  static const double fullWidth = 240;
  static const double railWidth = 72;

  /// Items to list, in nav order (callers drop those with `sidebar == false`).
  final List<NavItem> items;

  /// Id of the item marked selected; null marks none.
  final String? selectedId;
  final bool expanded;
  final ValueChanged<NavItem> onSelect;

  @override
  Widget build(BuildContext context) {
    final (:main, :footer) = splitNavItems(items);
    final width = expanded ? fullWidth : railWidth;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.fast;
    Widget row(NavItem item, {FocusNode? focusNode}) => SidebarNavRow(
      item: item,
      selected: item.id == selectedId,
      expanded: expanded,
      leadingInset: KSpace.x3,
      onSelect: onSelect,
      focusNode: focusNode,
    );
    return AnimatedContainer(
      key: const ValueKey('sidebar'),
      duration: duration,
      width: width,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
      ),
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minWidth: width,
        maxWidth: width,
        child: SidebarBottomFade(
          child: SidebarList(
            items: main,
            rowBuilder: row,
            padding: const EdgeInsets.fromLTRB(
              KSpace.x3,
              KSpace.x3,
              KSpace.x3,
              KSpace.x2,
            ),
            tail: SidebarTail(
              footer: footer,
              rowBuilder: row,
              expanded: expanded,
              leadingInset: KSpace.x3,
            ),
          ),
        ),
      ),
    );
  }
}
