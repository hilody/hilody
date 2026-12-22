import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../extension/state/registry_entries.dart';
import '../state/mobile_sidebar_state.dart';
import 'nav_groups.dart';
import 'sidebar_list.dart';
import 'sidebar_tail.dart';

/// Contents of the mobile push sidebar: one scrolling list of logo and name,
/// the nav items, theme, sleep timer and Settings. 256 dp wide, plus the left
/// system inset (a notch in landscape): the content stays 256 wide and the page
/// slides by the sum.
class MobileSidebar extends ConsumerWidget {
  const MobileSidebar({
    super.key,
    required this.items,
    required this.selectedId,
    required this.onSelect,
  });

  /// Width of the sidebar's content, without the inset.
  static const double width = 256;

  /// How far the sidebar reaches (and the page slides) in [context].
  static double extentOf(BuildContext context) =>
      width + MediaQuery.paddingOf(context).left;

  /// Items to list, in nav order (callers drop those with `sidebar == false`).
  final List<NavItem> items;
  final String? selectedId;
  final ValueChanged<NavItem> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inset = MediaQuery.paddingOf(context);
    final parts = splitNavItems(items);
    Widget row(NavItem item, {FocusNode? focusNode}) => SidebarNavRow(
      item: item,
      selected: item.id == selectedId,
      expanded: true,
      leadingInset: KSpace.x4,
      soonAsText: true,
      onSelect: onSelect,
      focusNode: focusNode,
    );
    return SizedBox(
      width: width + inset.left,
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        // The system insets are outside the scroll: no row is drawn or tapped
        // under a status or navigation bar.
        child: Padding(
          padding: EdgeInsets.only(
            left: inset.left,
            top: inset.top,
            bottom: inset.bottom,
          ),
          child: SidebarList(
            head: const _Head(),
            items: parts.main,
            rowBuilder: row,
            padding: const EdgeInsets.fromLTRB(
              KSpace.x3,
              KSpace.x3,
              KSpace.x3,
              KSpace.x2,
            ),
            tail: SidebarTail(
              footer: parts.footer,
              rowBuilder: row,
              expanded: true,
              leadingInset: KSpace.x4,
              themeAsSegments: true,
              // The row goes with the sidebar, which slides away at this tap:
              // focus returns to the menu button that opened it.
              sleepKeepsFocus: false,
              sleepFallbackFocus: () =>
                  ref.read(mobileSidebarOpenProvider.notifier).openedFrom,
              beforeSleepOpen: () =>
                  ref.read(mobileSidebarOpenProvider.notifier).close(),
            ),
          ),
        ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: KLayout.minTarget + KSpace.x4,
      child: Row(
        spacing: KSpace.x3,
        children: [
          const SizedBox(width: KSpace.x3),
          const HilodyLogo(size: KIconSize.lg),
          // Flexible: at a large text size the name gives way instead of
          // running out of the 232 dp.
          Flexible(
            child: Text(
              'Hilody',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ],
      ),
    );
  }
}
