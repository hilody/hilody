import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_display_prefs.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_settings.dart';
import 'lyrics_credit_line.dart' show hasCreditItem;
import 'lyrics_line.dart';
import 'synced_lyrics_list.dart';
import 'synced_lyrics_playback.dart';
import 'synced_lyrics_scroll.dart';
import 'synced_lyrics_translation.dart';
import 'translation/line_translation.dart';
import 'translation/shown_translation.dart';

/// Synced lyrics that follow playback: the current line is highlighted and
/// kept at [lyricsAnchor]; a scroll by hand stops that and shows the round
/// button "Về dòng đang hát"; pressing a line seeks to it.
///
/// A position tick costs nothing here: [playingLyricsLineProvider] notifies
/// only when the line changes, and that moves one shared index, so two lines
/// rebuild and nothing else. Lines are built lazily, only near the viewport
/// (a file may hold thousands); [SyncedLyricsScroll] reaches a line that is
/// not built yet. Only this view's own scroll moves, never an enclosing one.
/// The view is built for one [Lyrics] of one queue entry: the owner keys it by
/// them.
class SyncedLyricsView extends ConsumerStatefulWidget {
  const SyncedLyricsView({
    super.key,
    required this.lyrics,
    required this.lineSize,
    required this.sidePadding,
    required this.viewportHeight,
    required this.dim,
    required this.align,
    required this.autoReturn,
    this.trackId,
  });

  final Lyrics lyrics;

  /// Font size of a line, with the user's font scale applied.
  final double lineSize;
  final double sidePadding;

  /// Height of the area, for the room above and below the lines.
  final double viewportHeight;
  final LyricsDim dim;
  final LyricsAlign align;
  final LyricsAutoReturn autoReturn;

  /// The track whose translation the lines show; null shows none. Watching
  /// it is what asks for the translation, so it is only watched while
  /// translation is on.
  final TrackId? trackId;

  @override
  ConsumerState<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends ConsumerState<SyncedLyricsView>
    with
        SyncedLyricsScroll<SyncedLyricsView>,
        SyncedLyricsPlayback<SyncedLyricsView> {
  /// The elements of the lines built now (near the viewport), by index.
  final Map<int, BuildContext> _built = {};

  @override
  Lyrics get currentLyrics => widget.lyrics;

  @override
  Duration? get autoReturnDelay => widget.autoReturn.delay;

  @override
  int get lineCount => widget.lyrics.lines.length;

  @override
  BuildContext? builtLine(int index) => _built[index];

  @override
  void initState() {
    super.initState();
    initPlayback();
    revealAfterLayout();
  }

  @override
  void didUpdateWidget(SyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewportHeight != widget.viewportHeight) {
      onViewportHeight(widget.viewportHeight);
    }
    // Sizes changed (font scale setting): lines may have grown or shrunk,
    // the measured heights of lines not on screen are stale.
    if (oldWidget.lineSize != widget.lineSize) {
      if (listController.isAttached) listController.invalidateAllExtents();
      revealAfterLayout();
    }
  }

  @override
  void dispose() {
    disposeScroll();
    disposePlayback();
    super.dispose();
  }

  /// Height of a one-row line before it is measured: the text row plus the
  /// line's own padding; set in build, read by the list during layout.
  /// Wrapped lines are measured when they lay out.
  double _estimatedLine = 0;

  /// Height of the credit line after the lyrics before it is measured.
  static const double _estimatedCredit = KSpace.x4 + 16;

  double _estimateExtent(int? index, double crossAxisExtent) =>
      index == lineCount ? _estimatedCredit : _estimatedLine;

  Widget _line(int i, TrackId? id, TranslationLayout? layout) {
    Widget make(LineTranslation? translation) => LyricsLine(
      index: i,
      line: widget.lyrics.lines[i],
      active: activeLine,
      onTap: () => seekToLine(i),
      size: widget.lineSize,
      dim: widget.dim,
      align: widget.align,
      translation: translation,
      translationSize: ref.read(translationSizeProvider),
    );
    return translatedLine(
      trackId: id,
      layout: layout,
      line: widget.lyrics.lines[i],
      make: make,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    ref.listen<int>(playingLyricsLineProvider, (_, i) => onLineChanged(i));
    final height = widget.viewportHeight;
    final id = widget.trackId;
    final layout = id == null ? null : ref.watch(translationLayoutProvider(id));
    if (id != null && layout != null) {
      watchTranslationHeights(ref, id, reanchor);
      ref.listen(translationLayoutProvider(id), (_, _) => reanchor());
      // Every translated line changes height with the size.
      ref.listen(translationSizeProvider, (_, _) => reanchor());
    }
    final trSize = ref.watch(translationSizeProvider);
    final scaler = MediaQuery.textScalerOf(context);
    _estimatedLine =
        scaler.scale(widget.lineSize) * 1.3 +
        2 * KSpace.x2 +
        KSpace.x1 +
        (layout == null
            ? 0
            : scaler.scale(widget.lineSize * trSize.translation) * 1.3);
    final side = (widget.sidePadding - lyricsLineInset).clamp(
      0.0,
      double.infinity,
    );
    return TranslationPresence(
      trackId: id,
      active: layout != null,
      child: SyncedLyricsList(
        scroll: scroll,
        listController: listController,
        locateSide: locateSide,
        onPointerInput: onPointerInput,
        onScrollUpdate: onScrollUpdate,
        onBackToLine: backToLine,
        estimateExtent: _estimateExtent,
        sidePadding: side,
        viewportHeight: height,
        lineCount: lyrics.lines.length,
        builtLines: _built,
        lineBuilder: (context, i) => _line(i, id, layout),
        creditBuilder: hasCreditItem(lyrics, layout)
            ? (_) => lyricsCreditItem(
                lyrics,
                translatedTrack: layout == null ? null : id,
                centered: widget.align == LyricsAlign.center,
              )
            : null,
      ),
    );
  }
}
