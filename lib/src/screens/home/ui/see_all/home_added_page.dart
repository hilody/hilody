import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/home/home_windows.dart';
import '../../../../library/state/home/home_see_all_list.dart';
import '../../../../library/state/home/home_shelf_providers.dart';
import '../../../../library/ui/detail/detail_header.dart';
import '../../home_locations.dart';
import '../added_window_chips.dart';
import 'home_song_list_page.dart';

/// Mới thêm: the window chips and the newest songs added in that window.
///
/// The page opens on [window], the `?window=` value of its location; a
/// missing or unknown one uses the choice in force (the session's, else the
/// default). A pick on the chips becomes the session choice (the Home shelf
/// follows) and the page's own choice: the list starts over from the top. The
/// location stays as opened, so the desktop history keeps one entry for the
/// page however many chips are tried; a new location (another `window`)
/// opens on its own value again.
class HomeAddedPage extends ConsumerStatefulWidget {
  const HomeAddedPage({super.key, this.window});

  final String? window;

  @override
  ConsumerState<HomeAddedPage> createState() => _HomeAddedPageState();
}

class _HomeAddedPageState extends ConsumerState<HomeAddedPage> {
  /// The chip picked on this page; null until the first pick.
  HomeAddedChoice? _picked;

  @override
  void didUpdateWidget(HomeAddedPage old) {
    super.didUpdateWidget(old);
    if (old.window != widget.window) _picked = null;
  }

  void _pick(HomeAddedChoice choice) {
    ref.read(addedWindowChoiceProvider.notifier).choose(choice);
    setState(() => _picked = choice);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final choice =
        _picked ??
        HomeLocations.addedChoiceOf(widget.window) ??
        ref.watch(effectiveAddedChoiceProvider).value;
    if (choice == null) {
      // The default is not known yet: the header only, not a list that may
      // change a moment later.
      return DetailFrame(
        title: l10n.homeShelfAdded,
        titleInContent: false,
        fallback: HomeLocations.root,
        child: const SizedBox.shrink(),
      );
    }
    return HomeSongListPage(
      // A new choice is a new list: scroll position and loaded rows restart.
      key: ValueKey(choice.slug),
      title: l10n.homeShelfAdded,
      shelfId: 'added',
      provider: homeSeeAllAddedProvider(choice),
      emptyText: l10n.homeAddedEmpty,
      chips: AddedWindowChips(selected: choice, onPicked: _pick),
    );
  }
}
