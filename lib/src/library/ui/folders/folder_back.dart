import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'folder_locations.dart';

/// What a Folders page carries through the replaces that move between
/// levels: [entry], the level the page was opened at (a replaced page is a new
/// page and could not remember it), [left], the folder a move up just left,
/// which the level above tints (null for a move that is not up: a row tap, a
/// menu link, the view switch), and [keepFilter], whether the replace keeps
/// the filter text across the location change (view switches and "search all
/// folders").
class FolderRouteExtra {
  const FolderRouteExtra({
    required this.entry,
    this.left,
    this.keepFilter = false,
  });

  final FolderLocation entry;
  final FolderLocation? left;
  final bool keepFilter;
}

/// Moves the Folders page to [to] without adding a page: the page is replaced.
/// Pass [left] only for a move up, and [keepFilter] when switching views so
/// the filter text carries over.
void moveToFolder(
  BuildContext context,
  FolderLocation to, {
  required FolderLocation entry,
  FolderLocation? left,
  bool keepFilter = false,
}) => context.replace(
  to.path,
  extra: FolderRouteExtra(entry: entry, left: left, keepFilter: keepFilter),
);

/// Back on the Folders page goes up one folder before it leaves the tab.
///
/// The page leaves (`canPop`) at the top of the tab, and at the level it was
/// opened at: a Folders page pushed from another page ("Go to folder" from an
/// album) can be drilled into, and Back climbs the same levels and then
/// returns to the page it came from. Climbing is `replace`, so the pages
/// below stay as they were.
class FolderBackGuard extends StatelessWidget {
  const FolderBackGuard({
    super.key,
    required this.parent,
    required this.entry,
    required this.current,
    required this.left,
    required this.filterOpen,
    required this.child,
  });

  /// Where Back goes from the level on screen; null at the top of the tab.
  final FolderLocation? parent;

  /// The level the page was opened at (carried through replaces).
  final FolderLocation entry;

  /// The level on screen.
  final FolderLocation current;

  /// The folder on screen as the tree resolved it (a stale link opens its
  /// nearest ancestor); it is what the level above tints after Back.
  final FolderLocation? left;

  /// The filter field is open: Back closes it first (the list frame does
  /// that), and this guard stays out of the way.
  final bool filterOpen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final up = parent;
    return PopScope(
      canPop: up == null || current == entry || filterOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && up != null && !filterOpen) {
          moveToFolder(context, up, entry: entry, left: left ?? current);
        }
      },
      child: child,
    );
  }
}
