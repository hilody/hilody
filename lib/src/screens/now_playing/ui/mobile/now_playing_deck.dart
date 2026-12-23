import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/remote_sources.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/domain/queue_neighbours.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/state/up_next_provider.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../../../plugins/state/remote_sources_provider.dart';

const _infoPage = 'info';
const _nextPage = 'next';

/// The card at the bottom of the phone Now Playing page: facts of the current
/// song, and what plays next.
class NowPlayingDeck extends ConsumerStatefulWidget {
  const NowPlayingDeck({
    super.key,
    required this.onQueue,
    required this.onInfo,
  });

  final VoidCallback onQueue;
  final VoidCallback onInfo;

  @override
  ConsumerState<NowPlayingDeck> createState() => _NowPlayingDeckState();
}

class _NowPlayingDeckState extends ConsumerState<NowPlayingDeck> {
  String _page = _nextPage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KBottomDeck(
      pages: [
        KDeckPage(
          id: _infoPage,
          label: l10n.playbackDeckInfo,
          text: _infoText(l10n),
          icon: KIcons.info,
          onOpen: widget.onInfo,
        ),
        _upNext(l10n),
      ],
      page: _page,
      onChanged: (id) => setState(() => _page = id),
      fallback: _nextPage,
      bottomInset: MediaQuery.viewPaddingOf(context).bottom,
      previousLabel: l10n.playbackDeckPreviousPage,
      nextLabel: l10n.playbackDeckNextPage,
    );
  }

  /// Null only while a read is pending: a failed read or a song that is gone
  /// reads as unknown.
  String? _infoText(AppLocalizations l10n) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    if (id == null) return null;
    final (pending, known, album, plays, remote) = ref.watch(
      trackInfoProvider(id).select(
        (a) => (
          !a.hasValue && !a.hasError,
          a.value != null,
          a.value?.album,
          a.value?.playCount ?? 0,
          a.value?.remote,
        ),
      ),
    );
    if (pending) return null;
    if (!known) return l10n.libraryInfoUnknown;
    // The app counts no listens of a plugin's source: its name only.
    if (remote != null) return _sourceName(l10n, remote.installId);
    final parts = [
      if (album != null && album.isNotEmpty) album,
      if (plays > 0) l10n.playbackDeckPlays(plays),
    ];
    return parts.isEmpty ? l10n.libraryInfoUnknown : parts.join(' · ');
  }

  String? _sourceName(AppLocalizations l10n, String installId) {
    final (name, unread) = ref.watch(
      remoteSourcesProvider.select(
        (s) => (s.nameOf(installId), s == RemoteSources.unknown),
      ),
    );
    if (name != null) return name;
    // Rows that cannot be read stay unknown for good: no skeleton then.
    if (unread &&
        !ref.watch(streamingPluginRowsProvider.select((a) => a.hasError))) {
      return null;
    }
    return l10n.libraryInfoUnknown;
  }

  KDeckPage _upNext(AppLocalizations l10n) {
    KDeckPage page(String? text, {Widget? cover}) => KDeckPage(
      id: _nextPage,
      label: l10n.playbackDeckNext,
      text: text,
      icon: KIcons.queue,
      leading: cover,
      onOpen: widget.onQueue,
    );
    return switch (ref.watch(upNextProvider)) {
      NoNeighbour() => page(l10n.playbackNoticeQueueEnd),
      UnknownNeighbour() => page(l10n.playbackDeckReshuffle),
      KnownNeighbour(:final item) => _song(l10n, item.trackId, page),
    };
  }

  KDeckPage _song(
    AppLocalizations l10n,
    TrackId id,
    KDeckPage Function(String?, {Widget? cover}) page,
  ) {
    final (pending, title, artist, art) = ref.watch(
      trackInfoProvider(id).select(
        (a) => (
          !a.hasValue && !a.hasError,
          a.value?.title,
          a.value?.artist,
          TrackArt.ofOrNone(a.value),
        ),
      ),
    );
    if (title == null) {
      return page(pending ? null : l10n.libraryInfoUnknown);
    }
    return page(
      artist == null || artist.isEmpty ? title : '$title – $artist',
      cover: TrackCover(
        art: art,
        size: CoverSize.thumb,
        dimension: KBottomDeck.leadingSize,
        decodeSize: KBottomDeck.leadingSize,
        radius: KRadius.xs,
      ),
    );
  }
}
