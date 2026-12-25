import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/home/home_shelf_providers.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import 'home_local_copies_shelf.dart';
import 'home_shelves.dart';

/// The shelves of Home, chosen by what the library and the play history hold:
///
/// * nothing read yet, or the library check failed: nothing;
/// * no library song and nothing played: the empty state;
/// * songs but nothing played: Mới thêm and a hint card;
/// * otherwise the five shelves in their fixed order (a listener who only
///   streams has no library song and still gets all five).
///
/// A failed read of the play history with no earlier value counts as "played":
/// the shelves show, the Nghe gần đây one as a blank row.
class HomeBody extends ConsumerWidget {
  const HomeBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTracks = ref.watch(homeHasTracksProvider).value;
    final recent = ref.watch(homeRecentProvider);
    final played = recent.value;
    final recentPending = !recent.hasValue && !recent.hasError;
    if (hasTracks == null || recentPending) return const SizedBox.shrink();
    final nothingPlayed = played != null && played.isEmpty;
    final l10n = AppLocalizations.of(context);
    if (nothingPlayed && !hasTracks) {
      return SizedBox(
        height: _emptyHeight,
        child: KEmpty(icon: KIcons.home, message: l10n.emptyHome),
      );
    }
    if (nothingPlayed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HomeLocalCopiesShelf(),
          const HomeAddedShelf(),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
            child: KHintCard(
              icon: KIcons.history,
              title: l10n.homeNoPlaysTitle,
              body: l10n.homeNoPlaysBody,
            ),
          ),
        ],
      );
    }
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HomeRecentShelf(),
        HomeLocalCopiesShelf(),
        HomeAddedShelf(),
        HomeMemoriesShelf(),
        HomeAlbumsShelf(),
        HomeArtistsShelf(),
      ],
    );
  }

  /// Keeps the empty message in the upper middle of the page, as the
  /// full-height empty page did.
  static const double _emptyHeight = 360;
}
