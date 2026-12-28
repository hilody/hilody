import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../media/domain/track_art.dart';
import '../../plugins/domain/package/lyrics_spec.dart';
import '../../playback/state/track_info_providers.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_display_prefs.dart';
import '../domain/lyrics_status.dart';
import '../domain/lyrics_style.dart';
import '../state/lyrics_settings.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/resolved_lyrics_style_provider.dart';
import 'lyric_sweep.dart';
import 'reading/lyrics_open.dart';
import 'lyrics_state_view.dart';
import 'now_playing_lyric_tap.dart';
import 'online/open_lyrics_plugin_store.dart';
import 'online/open_online_targets.dart';
import 'plain_lyrics_view.dart';
import 'style/lyrics_style_look.dart';
import 'synced_lyrics_view.dart';

/// The lyrics area of the playing track on the mobile lyrics screen or the
/// desktop tab: picks the synced view, the plain view or a state view from
/// the track's lyrics, and sizes them through [KLyricsMetricsBuilder] and the
/// user's font scale, alignment, dim level and auto-return.
///
/// Loading is blank (never the previous track's lines). Every other state
/// without lyrics is a [LyricsStateView]; its "find online" buttons open
/// `openFindOnline`, "add a source" the lyrics plugin store. The synced view is
/// keyed by the entry and its lyrics, so a new track builds a fresh view and
/// the same lyrics keep their scroll.
class LyricsBody extends ConsumerWidget {
  const LyricsBody({
    super.key,
    required this.surface,
    this.coverColumnShown = true,
    this.onOpenChoice,
  }) : assert(surface != KLyricsSurface.card, 'the card has its own widget');

  final KLyricsSurface surface;

  /// Desktop tab: whether the cover column is shown beside the lyrics.
  final bool coverColumnShown;

  /// Wired to the off state's button by the lyrics source owner; null hides
  /// the button.
  final VoidCallback? onOpenChoice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(playingLyricsProvider);
    final fontScale = ref.watch(lyricsFontScaleProvider).factor;
    final setAlign = ref.watch(lyricsAlignProvider);
    final dim = ref.watch(lyricsDimProvider);
    // Over the cover the view always comes back to the sung line.
    final autoReturn = surface == KLyricsSurface.cover
        ? LyricsAutoReturn.s5
        : ref.watch(lyricsAutoReturnProvider);
    // The lyrics on the cover are always the plain list.
    final resolved = surface == KLyricsSurface.cover
        ? const ResolvedLyricsStyle(plainLyricsStyle)
        : ref.watch(resolvedLyricsStyleProvider);
    final style = resolved.style;
    // Only the traits of the style are read here: the view makes its own look.
    final look = lyricsStyleLook(style, const [], skin: resolved.skin);
    final align = look.aligned(setAlign);
    final reply = look.watchReplies(ref);
    final desktop = surface == KLyricsSurface.tab;
    final trackId = playing.trackId;
    final art = look.showsCover && trackId != null
        ? TrackArt.ofOrNone(ref.watch(trackInfoProvider(trackId)).value)
        : TrackArt.none;
    // The lyrics on the cover only show the saved readings: they never ask
    // for a new one.
    if (surface != KLyricsSurface.cover) {
      watchLyricsOpen(context, ref, trackId);
    }
    return switch (playing.lyrics) {
      LyricsLoading() => const SizedBox.expand(),
      // Not the list in the meantime: the skin would replace it at once.
      LyricsShown() when resolved.pending => const SizedBox.expand(),
      LyricsShown(:final lyrics) => KLyricsMetricsBuilder(
        surface: surface,
        coverColumnShown: coverColumnShown,
        builder: (context, metrics) => _shown(
          playing,
          lyrics,
          metrics,
          style: style,
          skin: resolved.skin,
          look: look,
          reply: reply,
          art: art,
          fontScale: fontScale,
          align: align,
          dim: dim,
          autoReturn: autoReturn,
        ),
      ),
      // The state view switches over every state itself, so a new state is a
      // compile error there, not a silent blank here.
      final state => LyricsStateView(
        lyrics: state,
        desktop: desktop,
        onOpenChoice: onOpenChoice,
        onOpenSettings: () => openLyricsSourcesSettings(context, ref),
        onFindOnline: trackId == null
            ? null
            : () => openFindOnline(context, trackId),
        onAddSource: () => openLyricsPluginStore(context, ref),
      ),
    };
  }

  Widget _shown(
    PlayingLyrics playing,
    Lyrics lyrics,
    KLyricsMetrics metrics, {
    required LyricsStyle style,
    required LyricsSpec? skin,
    required LyricsStyleLook look,
    required bool reply,
    required TrackArt art,
    required double fontScale,
    required LyricsAlign align,
    required LyricsDim dim,
    required LyricsAutoReturn autoReturn,
  }) {
    final size = metrics.lineSize * fontScale;
    if (!lyrics.synced) {
      return PlainLyricsView(
        key: ValueKey((playing.entryId, lyrics)),
        lyrics: lyrics,
        // Over the cover the plain text keeps the card's size.
        lineSize: surface == KLyricsSurface.cover
            ? KLyricsMetrics.cardPlainLineSize /
                  KLyricsMetrics.plainScale *
                  fontScale
            : size,
        sidePadding: metrics.sidePadding,
        align: align,
        trackId: playing.trackId,
        dictPrompt: surface != KLyricsSurface.cover,
        look: look,
        column: metrics.codeColumn,
      );
    }
    // A new style lays the rows out again from the sung line, and so does a
    // change that reshapes the rows.
    return SyncedLyricsView(
      key: ValueKey((
        playing.entryId,
        lyrics,
        style,
        skin,
        look.shapedByAlign ? align : null,
        reply,
      )),
      style: style,
      skin: skin,
      reply: reply,
      lyrics: lyrics,
      lineSize: size,
      art: art,
      bubbleMax: metrics.chatBubbleMax,
      column: metrics.codeColumn,
      wideScene: metrics.wideScene,
      sidePadding: look.sidePadding(metrics),
      viewportHeight: metrics.viewportHeight,
      dim: dim,
      align: align,
      autoReturn: autoReturn,
      trackId: playing.trackId,
      dictPrompt: surface != KLyricsSurface.cover,
      unsung: surface == KLyricsSurface.cover
          ? lyricUnsungOnCover
          : lyricUnsung,
    );
  }
}
