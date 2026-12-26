import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_art.dart';
import '../../media/domain/track_id.dart';
import '../../playback/state/playback_position_provider.dart';
import '../../plugins/domain/package/lyrics_spec.dart';
import '../../text/domain/romanizer.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_display_prefs.dart';
import '../domain/lyrics_style.dart';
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
import 'style/lyrics_skin_paint.dart';
import 'style/lyrics_style_look.dart';
import 'reading/lyrics_dict_prompt.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'synced_lyrics_list.dart';
import 'synced_lyrics_playback.dart';
import 'synced_lyrics_scroll.dart';
import 'synced_lyrics_translation.dart';
import 'translation/line_translation.dart';
import 'translation/shown_translation.dart';

/// Synced lyrics that follow playback: the current line is highlighted and
/// kept at [anchor]; a scroll by hand stops that and shows the round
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
    this.style = plainLyricsStyle,
    this.skin,
    this.reply = false,
    this.art = TrackArt.none,
    this.bubbleMax = _anyWidth,
    this.column = double.infinity,
    this.trackId,
    this.onDownloadDict,
    this.dictPrompt = true,
    this.unsung = lyricUnsung,
    this.wideScene = false,
    this.sample,
  });

  /// See [SyncedLyricsPlayback.sample].
  final LyricsSample? sample;

  final Lyrics lyrics;

  /// Font size of a line, with the user's font scale applied.
  final double lineSize;
  final double sidePadding;

  /// Height of the area, for the room above and below the lines.
  final double viewportHeight;
  final LyricsDim dim;
  final LyricsAlign align;
  final LyricsAutoReturn autoReturn;

  /// Fixed for the life of the view: the owner keys it by the style.
  final LyricsStyle style;

  /// The skin over [style], fixed like it.
  final LyricsSpec? skin;

  /// The setting for a translation as a reply, for a style that can.
  final bool reply;

  /// For a style with pictures: the cover of the playing song and the widest a
  /// bubble may be.
  final TrackArt art;
  final double Function({required bool big}) bubbleMax;

  static double _anyWidth({required bool big}) => double.infinity;

  /// For a style that sets its rows in a column of its own: its width.
  final double column;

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

  /// See [LyricsStage.wideScene].
  final bool wideScene;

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

  @override
  LyricClock? get lyricClock => _clock;

  @override
  LyricsSample? get sample => widget.sample;

  /// The position the rows are drawn by.
  ValueListenable<Duration>? get _time => widget.sample?.position ?? _clock;

  /// Reduced motion: nothing is swept.
  bool _still = false;

  /// Tickers are off: the view is covered.
  bool _covered = false;

  @override
  bool get covered => _covered;

  TextScaler? _textScaler;

  @override
  Lyrics get currentLyrics => widget.lyrics;

  @override
  Duration? get autoReturnDelay =>
      _look.autoReturn(context, widget.autoReturn.delay);

  @override
  int get lineCount => widget.lyrics.lines.length;

  /// The view is built for one set of lyrics and one style.
  late final LyricsStyleLook _look = lyricsStyleLook(
    widget.style,
    widget.lyrics.lines,
    skin: widget.skin,
  );

  /// Replies show: the setting is on and a translation is shown under the
  /// lines. Set by build.
  bool _replies = false;

  @override
  double get anchor => _look.anchor(replies: _replies);

  @override
  void setActiveIndex(int index) =>
      super.setActiveIndex(_look.shownLine(index));

  @override
  bool get anchorsFoot => _look.anchorsFoot;

  @override
  bool get anchorsTop => _look.anchorsTop;

  @override
  BuildContext? builtLine(int index) => _built[index];

  @override
  double keptOffset(RenderObject line, double want) => _look.keptOffset(
    line,
    want,
    index: lineIndex < 0 ? 0 : lineIndex,
    height: scroll.position.viewportDimension,
    still: _still,
  );

  @override
  void initState() {
    super.initState();
    initPlayback();
    revealAfterLayout();
    if (widget.sample case final sample?) _look.songLasts(sample.length);
    if (widget.sample == null &&
        (_look.clocksEveryLine ||
            widget.lyrics.lines.any((line) => line.words.isNotEmpty))) {
      _clock = LyricClock(
        ref,
        entryId: ref.read(playingLyricsProvider).entryId,
      );
      activeLine.addListener(_watchLine);
      // The length may arrive after the line it ends.
      ref.listenManual(
        playbackPositionProvider.select((report) => report.value?.duration),
        (before, length) {
          _look.songLasts(length);
          if (before != length) _watchLine();
        },
        fireImmediately: true,
      );
    }
    _look.attach(
      active: activeLine,
      scroll: scroll,
      clock: _time,
      browsing: locateSide,
      follow: () {
        if (mounted && !paused) reveal(animate: true);
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    final was = _covered;
    _covered = !TickerMode.valuesOf(context).enabled;
    if (was && !_covered) revealAfterLayout();
    _watchLine();
    final scaler = MediaQuery.textScalerOf(context);
    // A line anchored by its foot can grow out of the view; the others stay as
    // they are.
    if (_look.anchorsFoot && _textScaler != null && _textScaler != scaler) {
      reanchor();
    }
    _textScaler = scaler;
  }

  void _watchLine() {
    final index = activeLine.value;
    _clock?.watch(
      (_still && !_look.clocksStill(index)) || _covered
          ? null
          : index < 0
          ? _look.introRange
          : _look.clockRange(
              index,
              lyricSweepRange(widget.lyrics.lines[index].words),
            ),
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
    _look.dispose();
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
      index == lineCount
      ? _estimatedCredit
      : _look.extent(index, _estimatedLine, _textScaler!);

  bool _hasRuby(LyricsReading? reading, int index) =>
      reading?.readingFor(widget.lyrics.lines[index])?.hasRuby ?? false;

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
      look: _look,
      art: widget.art,
      bubbleMax: widget.bubbleMax,
      replies: _replies,
      trackId: id,
      column: widget.column,
      nextRuby: _look.nextRuby(i, (next) => _hasRuby(reading, next)),
      clock: _still ? null : _time,
      unsung: _look.unsung(widget.unsung),
    );
    if (widget.sample?.translation case final translated?) {
      return make(LineTranslation(text: translated(i)));
    }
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
    if (widget.sample == null) {
      ref.listen<int>(playingLyricsLineProvider, (_, i) => onLineChanged(i));
    }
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
    _replies =
        _look.answers && widget.reply && layout != null && !layout.replace;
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
    final centered = widget.align == LyricsAlign.center;
    _estimatedLine =
        scaler.scale(widget.lineSize * _look.wordScale) * 1.3 +
        _look.rowExtra(scaler, centered: centered) +
        (hasReadingRuby
            ? scaler.scale(widget.lineSize * readingSize.rubyScale)
            : 0) +
        (hasReadingLine
            ? scaler.scale(widget.lineSize * readingSize.lineScale) * 1.3
            : 0) +
        (layout == null
            ? 0
            : scaler.scale(widget.lineSize * trSize.translation) * 1.3 +
                  _look.translationExtra(replies: _replies));
    final side = _look.listPadding(widget.sidePadding, centered: centered);
    final drawn = LyricsOverParts(
      built: _built,
      list: listController,
      size: widget.lineSize,
      ruby: (i) => _hasRuby(reading, i),
      centered: centered,
      scaler: scaler,
      scheme: Theme.of(context).colorScheme,
      still: _still,
      context: context,
    );
    final under = _look.under(drawn);
    final over = _look.over(drawn);
    final topRoom = _look.topRoom;
    Widget listFor(double height) => SyncedLyricsList(
      scroll: scroll,
      listController: listController,
      locateSide: locateSide,
      locates: _look.locates,
      onPointerInput: onPointerInput,
      onScrollUpdate: onScrollUpdate,
      onBackToLine: backToLine,
      estimateExtent: _estimateExtent,
      sidePadding: side,
      endPadding: _look.listEnd(scaler),
      viewportHeight: height,
      fadeTopOnlyScrolled: topRoom != null,
      under: under,
      over: over,
      topRoom: topRoom ?? height * anchor,
      bottomRoom: height * (1 - anchor),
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
    );
    final stage = LyricsStage(
      lyrics: lyrics,
      height: height,
      size: widget.lineSize,
      dim: widget.dim,
      activeLine: activeLine,
      paused: pausedChanges,
      clock: _time,
      scroll: scroll,
      onPointerInput: onPointerInput,
      backToLine: backToLine,
      takeOver: takeOver,
      seekToLine: seekToLine,
      onHeight: onViewportHeight,
      rewatch: _watchLine,
      trackId: id,
      art: widget.art,
      layout: layout,
      reading: (i) => reading?.readingFor(lyrics.lines[i]),
      readings: reading,
      readingSize: readingSize,
      locale: lyricsLocale,
      wideScene: widget.wideScene,
      sample: widget.sample,
    );
    final list = TranslationPresence(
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
            child: lyricsSkinFace(widget.skin, _look.frame(stage, listFor)),
          ),
        ],
      ),
    );
    return _look.wrap(list);
  }
}
