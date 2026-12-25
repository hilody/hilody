import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../../text/domain/romanizer.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_display_prefs.dart';
import '../domain/reading/lyrics_reading.dart';
import '../domain/reading/reading_prefs.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/reading/lyrics_reading_provider.dart';
import '../state/reading/reading_settings.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_settings.dart';
import 'lyric_clock.dart';
import 'lyric_sweep.dart';
import 'lyrics_credit_line.dart' show hasCreditItem;
import 'lyrics_line.dart';
import 'reading/lyrics_dict_prompt.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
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
    this.onDownloadDict,
    this.dictPrompt = true,
    this.unsung = lyricUnsung,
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

  /// The track whose translation and per-track reading overrides apply; null
  /// uses global reading settings and shows no translation.
  final TrackId? trackId;

  /// Optional override callback when the user taps Download on the dictionary
  /// prompt; defaults to `dictCatalogProvider.download(lang)`.
  final void Function(ReadingLang lang)? onDownloadDict;

  /// Whether the notice about a missing dictionary may take room here.
  final bool dictPrompt;

  /// Opacity of the unsung part of a line sung word by word.
  final double unsung;

  @override
  ConsumerState<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends ConsumerState<SyncedLyricsView>
    with
        SyncedLyricsScroll<SyncedLyricsView>,
        SyncedLyricsPlayback<SyncedLyricsView> {
  /// The elements of the lines built now (near the viewport), by index.
  final Map<int, BuildContext> _built = {};

  /// Runs over the sung line's words; null for lyrics without word times.
  LyricClock? _clock;

  /// Reduced motion: nothing is swept.
  bool _still = false;

  /// Tickers are off: the view is covered.
  bool _covered = false;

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
    if (widget.lyrics.lines.any((line) => line.words.isNotEmpty)) {
      _clock = LyricClock(
        ref,
        entryId: ref.read(playingLyricsProvider).entryId,
      );
      activeLine.addListener(_watchLine);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _covered = !TickerMode.valuesOf(context).enabled;
    _watchLine();
  }

  void _watchLine() {
    final index = activeLine.value;
    _clock?.watch(
      _still || _covered || index < 0
          ? null
          : lyricSweepRange(widget.lyrics.lines[index].words),
    );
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
      keepPlaceAfterLayout();
    }
  }

  @override
  void dispose() {
    _clock?.dispose();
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

  Widget _line(
    int i,
    TrackId? id,
    TranslationLayout? layout,
    LyricsReading? reading,
    ReadingSize readingSize,
    Locale? lyricsLocale,
  ) {
    final lyricLine = widget.lyrics.lines[i];
    final lineReading = reading?.readingFor(lyricLine);
    Widget make(LineTranslation? translation) => LyricsLine(
      index: i,
      line: lyricLine,
      active: activeLine,
      onTap: () => seekToLine(i),
      size: widget.lineSize,
      dim: widget.dim,
      align: widget.align,
      translation: translation,
      translationSize: ref.read(translationSizeProvider),
      reading: lineReading,
      readingSize: readingSize,
      locale: lyricsLocale,
      clock: _still ? null : _clock,
      unsung: widget.unsung,
    );
    return translatedLine(
      trackId: id,
      layout: layout,
      line: lyricLine,
      make: make,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    ref.listen<int>(playingLyricsLineProvider, (_, i) => onLineChanged(i));
    final height = widget.viewportHeight;
    final id = widget.trackId;
    final readingKey = (trackId: id, lyrics: lyrics);
    final layout = id == null ? null : ref.watch(translationLayoutProvider(id));
    // Listen to translation layout changes even when translation starts off so
    // an off -> on transition with cached data still re-anchors the active line.
    if (id != null) {
      ref.listen(translationLayoutProvider(id), (_, _) => reanchor());
    }
    if (id != null && layout != null) {
      watchTranslationHeights(ref, id, reanchor);
      // Every translated line changes height with the size.
      ref.listen(translationSizeProvider, (_, _) => reanchor());
    }
    // Re-anchor whenever readings arrive, toggle, change style, or change size.
    ref.listen(
      lyricsReadingProvider(readingKey).select((v) => v.asData?.value),
      (_, _) => reanchor(),
    );
    ref.listen(readingSizeProvider, (_, _) => reanchor());
    // Re-anchor when the dictionary prompt appears or is dismissed because the
    // lyrics list viewport height changes.
    ref.listen(lyricsDictPromptProvider(readingKey), (_, _) => reanchor());

    final reading = ref.watch(lyricsReadingProvider(readingKey)).asData?.value;
    final readingSize = ref.watch(readingSizeProvider);
    final lyricsLocale = readingLangLocale(
      ref.watch(lyricsDetectedLangProvider(readingKey)),
    );
    final trSize = ref.watch(translationSizeProvider);
    final scaler = MediaQuery.textScalerOf(context);
    final hasReadingRuby =
        reading != null && reading.byText.values.any((r) => r.hasRuby);
    final hasReadingLine =
        reading != null && reading.byText.values.any((r) => r.hasText);
    _estimatedLine =
        scaler.scale(widget.lineSize) * 1.3 +
        2 * KSpace.x2 +
        KSpace.x1 +
        (hasReadingRuby
            ? scaler.scale(widget.lineSize * readingSize.rubyScale)
            : 0) +
        (hasReadingLine
            ? scaler.scale(widget.lineSize * readingSize.lineScale) * 1.3
            : 0) +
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.dictPrompt)
            LyricsDictPrompt(
              readingKey: readingKey,
              sidePadding: widget.sidePadding,
              onDownload: widget.onDownloadDict,
            ),
          Expanded(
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
              lineBuilder: (context, i) =>
                  _line(i, id, layout, reading, readingSize, lyricsLocale),
              creditBuilder: hasCreditItem(lyrics, layout, reading: reading)
                  ? (_) => lyricsCreditItem(
                      lyrics,
                      translatedTrack: layout == null ? null : id,
                      readingSource: reading?.source,
                      centered: widget.align == LyricsAlign.center,
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
