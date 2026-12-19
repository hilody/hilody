import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/membership/saved_items.dart'
    show SavedItemSnapshot;
import '../../../library/ui/detail/detail_header.dart';
import '../../../library/ui/detail/detail_tint.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/paging/card_page_merge.dart' show maxPagedRows;
import '../../state/actions/online_library_state.dart'
    show savedArtistLine, savedItemKindOf;
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_queue.dart' show detailRowQueue;
import '../../state/detail/detail_state.dart';
import '../../state/detail/online_detail_controller.dart';
import '../../state/online_data_providers.dart' show onlineTrackWriterProvider;
import '../rows/online_card_cover.dart';
import '../rows/online_card_kind_label.dart';
import '../search/online_locations.dart';
import '../search/online_source_gate.dart';
import 'detail_body.dart';
import 'detail_failure_views.dart';
import 'detail_states.dart';

final _log = Logger('online.detail');

/// An album, playlist or artist page of one install: the library's detail
/// frame (back, title in the header once it scrolls out of the content) over
/// the state of [onlineDetailProvider]. The source gate sends the user to the
/// online root when the plugin is gone.
///
/// [nameHint] is the name of the card the user tapped: the only name a page
/// that cannot load has to show. [ownerHint] is that card's owner, the
/// playlist hero's second line when the plugin names none.
class OnlineDetailPage extends StatelessWidget {
  const OnlineDetailPage({
    super.key,
    required this.installId,
    required this.id,
    required this.kind,
    this.nameHint,
    this.ownerHint,
  }) : assert(
         kind == OnlineCardKind.album ||
             kind == OnlineCardKind.playlist ||
             kind == OnlineCardKind.artist,
       );

  final String installId;

  /// The plugin's id, as it came.
  final String id;
  final OnlineCardKind kind;
  final String? nameHint;
  final String? ownerHint;

  @override
  Widget build(BuildContext context) => OnlineSourceGate(
    installId: installId,
    builder: (context, sourceName) => _Loaded(
      installId: installId,
      id: id,
      kind: kind,
      nameHint: nameHint,
      ownerHint: ownerHint,
      sourceName: sourceName,
    ),
  );
}

class _Loaded extends ConsumerStatefulWidget {
  const _Loaded({
    required this.installId,
    required this.id,
    required this.kind,
    required this.nameHint,
    required this.ownerHint,
    required this.sourceName,
  });

  final String installId;
  final String id;
  final OnlineCardKind kind;
  final String? nameHint;
  final String? ownerHint;
  final String sourceName;

  @override
  ConsumerState<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends ConsumerState<_Loaded> {
  DetailKey? _trackedKey;
  bool _refreshedFirst = false;
  bool _refreshedComplete = false;

  void _maybeRefresh(DetailKey key, DetailLoaded loaded) {
    final savedKind = savedItemKindOf(key.kind);
    if (savedKind == null) return;
    final tracks = detailRowQueue(loaded);
    if (tracks.isEmpty) return;
    final isEnd = loaded.next == null;
    if (!_refreshedFirst) {
      _refreshedFirst = true;
      if (isEnd) _refreshedComplete = true;
    } else if (!_refreshedComplete && isEnd) {
      _refreshedComplete = true;
    } else {
      return;
    }
    unawaited(
      Future<void>.microtask(() => _runRefresh(key, savedKind, loaded, tracks)),
    );
  }

  Future<void> _runRefresh(
    DetailKey key,
    String savedKind,
    DetailLoaded loaded,
    List<OnlineCard> tracks,
  ) async {
    if (!mounted) return;
    final cappedCards = tracks.take(maxPagedRows).toList();
    final truncated = tracks.length > maxPagedRows;
    final hitCap =
        truncated || (loaded.capped && cappedCards.length >= maxPagedRows);
    final complete = loaded.next == null && !loaded.capped && !hitCap;
    final snapshot = SavedItemSnapshot(
      title: loaded.header.title,
      artistLine: savedArtistLine(
        key.kind,
        artists: loaded.header.artists,
        subtitle: loaded.header.subtitle,
        fallback: widget.ownerHint,
      ),
      year: loaded.header.year,
      trackCount: cappedCards.length,
      capped: hitCap,
    );
    try {
      await ref
          .read(onlineTrackWriterProvider)
          .refreshSavedItem(
            key.browse.installId,
            kind: savedKind,
            remoteId: key.id,
            snapshot: snapshot,
            cards: cappedCards,
            complete: complete,
            capped: hitCap,
          );
    } on Object catch (e) {
      _log.warning('saved item refresh failed: ${e.runtimeType}');
    }
  }

  @override
  Widget build(BuildContext context) {
    // The key comes from the install row as it is now, so an updated plugin
    // starts a new load and a removed one lets the gate leave.
    final row = ref.watch(installedPluginProvider(widget.installId)).value;
    if (row == null) return const SizedBox.shrink();
    final DetailKey key = (
      browse: (
        installId: widget.installId,
        installedAt: row.installedAt,
        packageSha256: row.packageSha256,
      ),
      kind: widget.kind,
      id: widget.id,
    );
    if (_trackedKey != key) {
      _trackedKey = key;
      _refreshedFirst = false;
      _refreshedComplete = false;
    }
    final state = ref.watch(onlineDetailProvider(key));
    if (state is DetailLoaded) {
      _maybeRefresh(key, state);
    }
    final controller = ref.read(onlineDetailProvider(key).notifier);
    final name =
        widget.nameHint ??
        onlineCardKindLabel(AppLocalizations.of(context), widget.kind);
    void retry() => unawaited(controller.retry());
    final loaded = state is DetailLoaded ? state : null;
    final empty =
        loaded != null && loaded.rows.isEmpty && loaded.sections.isEmpty;
    // The tint follows the cover the hero shows: only a loaded page with a
    // hero has one; the skeleton waits plain, failures and the empty view none.
    final tint = switch (state) {
      DetailLoading() => const DetailTint(loading: true),
      DetailLoaded(:final header) when !empty => watchRemoteCoverTint(
        ref,
        onlineItemCoverRef(
          widget.installId,
          widget.kind,
          widget.id,
          header.artworkUrl,
        ),
      ),
      _ => DetailTint.none,
    };
    return DetailFrame(
      tint: tint,
      shellActions: false,
      title: loaded?.header.title ?? '',
      titleInContent: !empty,
      fallback: OnlineLocations.root,
      child: switch (state) {
        DetailLoading() => DetailSkeleton(
          circle: widget.kind == OnlineCardKind.artist,
          numbered: widget.kind != OnlineCardKind.artist,
        ),
        DetailNeedsConfig(:final fieldTitles) => DetailNeedsConfigView(
          installId: widget.installId,
          sourceName: widget.sourceName,
          fieldTitles: fieldTitles,
        ),
        DetailFailed(:final failure, :final retryAt, :final span) =>
          DetailFailedView(
            failure: failure,
            name: name,
            installId: widget.installId,
            sourceName: widget.sourceName,
            retryAt: retryAt,
            span: span,
            onRetry: retry,
          ),
        DetailLoaded() when empty => const DetailEmptyView(),
        DetailLoaded() => DetailBody(
          detailKey: key,
          loaded: state,
          sourceName: widget.sourceName,
          ownerHint: widget.ownerHint,
        ),
      },
    );
  }
}
