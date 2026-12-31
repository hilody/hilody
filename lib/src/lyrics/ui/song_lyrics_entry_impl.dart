import 'dart:async';

import 'package:flutter/widgets.dart' show BuildContext, VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart'
    show CloudSourceTraits;
import 'package:logging/logging.dart';

import '../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: type AppDatabase, from the SongLyricsEntry interface
import '../../database/app_database.dart';
import '../../extension/state/extension_providers.dart';
import '../../library/ui/menus/song_lyrics_entry.dart';
import '../../media/domain/track_id.dart';
// reuse-ok: ui-no-data: query watchLyricsFacts, for the row subtitle
import '../data/lyrics_facts_query.dart';
// reuse-ok: ui-no-data: rows.pickOfRow: maps the kept row to a pick
import '../data/online/online_row_mapper.dart' as rows;
// reuse-ok: ui-no-data: PinStore: reads and watches the kept online copy
import '../data/online/pin_store.dart';
import '../domain/online/online_rows.dart';
import '../state/online/online_lookup_providers.dart';
import '../domain/local_lyrics_pick.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_summary.dart';
import '../state/lyrics_loader_provider.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/lyrics_settings.dart';
import 'lyrics_for_track_modal.dart';
import 'lyrics_labels.dart';
import 'online/online_labels.dart';
import 'online/online_source_of.dart';

final _log = Logger('lyrics.song_menu_entry');

CloudSourceTraits? Function(String kind) _traitsOf(ProviderContainer c) =>
    (kind) =>
        c.read(extensionRegistryProvider).cloudSource(kind)?.source.traits;

/// The song menu's "Lyrics source" row: one database read of the song's
/// choice and kept online copy, then the loader's memory cache. A song not
/// read this session has no subtitle (the file is never read for a menu).
class LyricsSongEntry implements SongLyricsEntry {
  const LyricsSongEntry();

  @override
  Future<String?> label(
    AppDatabase db,
    ProviderContainer container,
    TrackId id,
    AppLocalizations l10n,
  ) async {
    final facts = await watchLyricsFacts(
      db,
      id,
      traitsOf: _traitsOf(container),
    ).first;
    if (facts != null && facts.off) {
      return lyricsSummaryLabel(l10n, LyricsSummary.off);
    }
    // A kept online copy shows unless the user chose the file's lyrics.
    if (facts == null || !facts.file) {
      final pin = await PinStore(db).read(id);
      if (pin != null) {
        // The same copy and the same rule as the modal's online row: text
        // parsed once, and a copy with nothing usable is no copy.
        final pick = await rows.pickOfRow(
          pin,
          container.read(lyricsParseRunnerProvider),
        );
        if (pick.usable) {
          return _pinLabel(
            l10n,
            pick,
            // A pin is the source's when it came from the track's own one.
            fromPlaying:
                facts?.item != null &&
                facts!.item!.installId == pick.providerId,
          );
        }
      }
    }
    // The playing song may show online lyrics found automatically. Only asked
    // while some lyrics view holds them: starting the provider reads the file.
    final playing = container.read(playingLyricsProvider.exists)
        ? container.read(playingLyricsProvider)
        : null;
    final online = playing?.trackId == id
        ? onlineShownOf(playing!.lyrics)
        : null;
    if (online != null) {
      return onlineSourceLabel(
        l10n,
        plugin: online.providerName,
        kind: online.kind,
        instrumental: online.instrumental,
        nameOnly: online.fromPlaying,
      );
    }
    final read = container.read(lyricsLoaderProvider).peek(id);
    if (read == null) return null;
    final pick = pickLocalLyrics(
      tag: read.tag,
      lrc: read.lrc,
      first: container.read(lyricsLocalFirstProvider),
    );
    final shown = pick.shown;
    final summary = read.unavailable != null || shown == null
        ? LyricsSummary.none
        : summaryOfLyrics(shown);
    return lyricsSummaryLabel(l10n, summary);
  }

  /// "NetEase · Đồng bộ" for the kept copy of the song, the kind from what
  /// the parsed copy holds; "ZingMP3" alone when it is the playing source's.
  String _pinLabel(
    AppLocalizations l10n,
    OnlinePick pick, {
    required bool fromPlaying,
  }) => onlineSourceLabel(
    l10n,
    plugin: pick.providerName,
    kind: pick.text?.kind ?? LyricsKind.plain,
    instrumental: pick.text == null && pick.instrumental,
    nameOnly: fromPlaying,
  );

  @override
  VoidCallback watchLabel(
    AppDatabase db,
    ProviderContainer container,
    TrackId id,
    AppLocalizations l10n,
    void Function(String? label) onChanged,
  ) {
    var disposed = false;
    var generation = 0;

    void refresh() {
      if (disposed) return;
      final gen = ++generation;
      unawaited(
        label(db, container, id, l10n).then(
          (next) {
            if (!disposed && gen == generation) onChanged(next);
          },
          onError: (Object e, StackTrace s) {
            _log.warning(
              'refreshing lyrics label of track ${id.value} failed',
              e,
              s,
            );
          },
        ),
      );
    }

    void onStreamError(Object e, StackTrace s) {
      _log.warning('watching lyrics label of track ${id.value} failed', e, s);
    }

    final factsSub = watchLyricsFacts(
      db,
      id,
      traitsOf: _traitsOf(container),
    ).skip(1).listen((_) => refresh(), onError: onStreamError);
    final pinSub = PinStore(db)
        .watch(id)
        .skip(1)
        .listen((_) => refresh(), onError: onStreamError);
    return () {
      disposed = true;
      unawaited(factsSub.cancel());
      unawaited(pinSub.cancel());
    };
  }

  @override
  Future<bool> open(
    BuildContext context,
    TrackId id, {
    VoidCallback? beforeNavigate,
  }) => showLyricsForTrack(
    context,
    id,
    followsPlaying: false,
    stacked: true,
    beforeNavigate: beforeNavigate,
  );
}
