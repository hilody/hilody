import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/list_view_prefs.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/library_tabs.dart';
import '../../state/browse/song_list_providers.dart';
import '../browse/library_list_frame.dart';
import '../browse/library_list_scaffold.dart';
import '../browse/offline_note.dart';
import '../browse/play_actions.dart';
import '../browse/play_shuffle_buttons.dart';
import '../collections/collection_parts.dart' show CollectionViewSwitch;
import 'song_list.dart';

/// The Songs list: every visible track, in the remembered sort.
class SongsPage extends StatelessWidget {
  const SongsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final playContext = PlayContext(
      PlayContextKind.songs,
      label: l10n.libraryTabSongs,
    );
    return LibraryListScaffold(
      tab: LibraryTab.songs,
      child: LibraryListFrame(
        list: BrowseList.songs,
        filterHint: l10n.libraryFilterSongsHint,
        viewBuilder: (context, input) =>
            CollectionViewSwitch(list: BrowseList.songs, view: input.view),
        builder: (context, input) => (
          leading: _SongsBarLeading(input: input, playContext: playContext),
          body: SongList(
            scope: const SongScope.all(),
            sort: input.sort,
            filter: input.filter,
            playContext: playContext,
            grid: input.view == CollectionView.grid,
            leadingSlivers: [
              SliverToBoxAdapter(child: _SongsOfflineNote(input: input)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "no network" line over the songs listed now.
class _SongsOfflineNote extends ConsumerWidget {
  const _SongsOfflineNote({required this.input});

  final LibraryListInput input;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (
      scope: const SongScope.all(),
      sort: input.sort,
      filter: input.filter,
    );
    return OfflineNote(
      ids: ref.watch(songIdsProvider(key)).value ?? const [],
      gutter: libraryBarGutter(context),
    );
  }
}

/// Left group of the Songs bar: shuffle, play all and the count.
class _SongsBarLeading extends ConsumerWidget {
  const _SongsBarLeading({required this.input, required this.playContext});

  final LibraryListInput input;
  final PlayContext playContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (
      scope: const SongScope.all(),
      sort: input.sort,
      filter: input.filter,
    );
    final ids = ref.watch(songIdsProvider(key)).value;
    final list = ids ?? const <TrackId>[];
    final total = ref.watch(songCountProvider(const SongScope.all())).value;
    final shown = ids?.length;
    final enabled = list.isNotEmpty;
    final count = shown == null
        ? ''
        : input.filter.isNotEmpty && total != null
        ? l10n.libraryCountOf(shown, total, l10n.libraryUnitSongs)
        : l10n.librarySongCount(shown);
    final big = isBigText(MediaQuery.textScalerOf(context));
    return Row(
      // The bar may put its right group on a second line.
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayShuffleButtons(
          playLabel: l10n.libraryPlayAll,
          onPlay: enabled
              ? () => playAll(ref, context, list, playContext)
              : null,
          onShuffle: enabled
              ? () => shuffleAll(ref, context, list, playContext)
              : null,
        ),
        if (count.isNotEmpty)
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(left: KSpace.x3),
              child: Text(
                count,
                maxLines: big ? null : 1,
                overflow: big ? null : TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
