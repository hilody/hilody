import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_art.dart';
import '../../media/domain/track_id.dart';
import '../../playback/state/playback_position_provider.dart';
import '../../plugins/domain/package/lyrics_spec.dart';
import '../../text/domain/romanizer.dart';
import '../domain/lyric_stanzas.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_display_prefs.dart';
import '../domain/lyrics_style.dart';
import '../domain/reading/deck_reading.dart';
import '../domain/reading/lyrics_reading.dart';
import '../domain/reading/reading_prefs.dart';
import '../domain/translation/translation_size.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/reading/lyrics_reading_provider.dart';
import '../state/reading/reading_settings.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_settings.dart';
import 'lyric_clock.dart';
import 'lyric_sweep.dart';
import 'lyrics_credit_line.dart' show hasCreditItem;
import 'lyrics_line.dart';
import 'lyrics_low_anchor.dart';
import 'lyrics_text_styles.dart' show LyricsDimFloor;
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

/// The view low on the Now Playing deck. Its sung line stands as low as the
/// words still end by [floor], with the lines before it above; rows rest [top]
/// under the top of the view. It takes no touch of its own, shows no notice,
/// credit or button, and does not fade.
typedef LyricsDeckView = ({
  double top,
  double floor,
  bool low,
  bool translates,
});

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
    this.deck,
  });

  /// Set for the view low on the Now Playing deck.
  final LyricsDeckView? deck;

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

  /// The lines drawn: on the deck, a long wait for the first one is a line of
  /// its own.
  late final List<LyricLine> _lines =
      widget.deck != null && lyricStretch(widget.lyrics.lines, -1) != null
      ? [const LyricLine(Duration.zero, ''), ...widget.lyrics.lines]
      : widget.lyrics.lines;
  late final List<Duration?> _ends = lyricLineEnds(_lines);

  @override
  int get linesBefore => _lines.length - widget.lyrics.lines.length;

  @override
  int get lineCount => _lines.length;

  /// On the deck: the lines with rows out of sight, whose clock has to run.
  final Set<int> _rolling = {};

  /// How long the song is.
  Duration? _length;

  void _onRolls(int index, bool rolls) {
    final changed = rolls ? _rolling.add(index) : _rolling.remove(index);
    if (mounted && changed && index == activeLine.value) _watchLine();
  }

  /// The view is built for one set of lyrics and one style.
  late final LyricsStyleLook _look = lyricsStyleLook(
    widget.style,
    _lines,
    skin: widget.skin,
  );

  /// Replies show: the setting is on and a translation is shown under the
  /// lines. Set by build.
  bool _replies = false;

  // On the deck a jump brings the line to the top, then places it.
  @override
  double get anchor =>
      widget.deck != null ? 0 : _look.anchor(replies: _replies);

  @override
  void setActiveIndex(int index) => super.setActiveIndex(
    widget.deck != null
        ? lyricShownLine(
            _lines,
            _ends,
            math.min(index + linesBefore, _lines.length - 1),
          )
        : _look.shownLine(index),
  );

  @override
  bool get anchorsFoot => widget.deck == null && _look.anchorsFoot;

  @override
  bool get anchorsTop => widget.deck == null && _look.anchorsTop;

  @override
  bool get placesItself => widget.deck != null;

  @override
  double? ownOffset(RenderObject object) {
    final deck = widget.deck;
    if (deck == null) return null;
    return lyricsLowOffset(
      current: object,
      index: lineIndex < 0 ? 0 : lineIndex,
      lineAt: (i) {
        final line = _built[i]?.findRenderObject();
        return line != null && line.attached ? line : null;
      },
      room: deck.floor - deck.top,
      tail: _look.deckTail(deck.low),
    );
  }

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

  /// On the deck: false until the list stands on its line. A view built as
  /// its page comes in would show the start of the song first.
  late bool _placed = widget.deck == null;

  /// Two frames: one jumps near the line, one builds it and stands it.
  void _showAfter(int frames) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (frames == 1) return setState(() => _placed = true);
      _showAfter(frames - 1);
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  @override
  void initState() {
    super.initState();
    initPlayback();
    revealAfterLayout();
    if (!_placed) _showAfter(2);
    if (widget.sample case final sample?) _look.songLasts(sample.length);
    if (widget.sample == null &&
        (widget.deck != null ||
            _look.clocksEveryLine ||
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
          _length = length;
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
        // The deck stands the line by itself.
        if (mounted && !paused && widget.deck == null) reveal(animate: true);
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
    final rolls = _rolling.contains(index);
    final LyricRange? range;
    if (_covered || (_still && !rolls && !_look.clocksStill(index))) {
      range = null;
    } else if (index < 0) {
      range = _look.introRange;
    } else {
      final words = lyricSweepRange(_lines[index].words);
      range = rolls && words == null
          ? lyricRollRange(_lines, index, const [], _length)
          : _look.clockRange(index, words);
    }
    _clock?.watch(range);
  }

  @override
  void didUpdateWidget(SyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewportHeight != widget.viewportHeight) {
      onViewportHeight(widget.viewportHeight);
    }
    if (oldWidget.deck != widget.deck) reanchor();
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
      reading?.readingFor(_lines[index])?.hasRuby ?? false;

  Widget _line(
    int i,
    TrackId? id,
    TranslationLayout? layout,
    LyricsReading? reading,
    ReadingSize readingSize,
    Locale? lyricsLocale,
  ) {
    final lyricLine = _lines[i];
    final deck = widget.deck;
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
      reading: deck == null
          ? lineReading
          : deckReading(
              lineReading,
              translating:
                  translation != null &&
                  (translation.text != null || translation.pending),
              low: deck.low,
              big: false,
            ),
      readingSize: readingSize,
      locale: lyricsLocale,
      deck: deck == null ? null : _lineDeck(i, deck, readingSize),
      look: _look,
      art: widget.art,
      bubbleMax: widget.bubbleMax,
      replies: _replies,
      trackId: id,
      column: widget.column,
      nextRuby: _look.nextRuby(i, (next) => _hasRuby(reading, next)),
      clock: _still && !_look.clocksStill(i) ? null : _time,
      unsung: _look.unsung(widget.unsung, Theme.of(context).colorScheme),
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

  /// What line [i] is given on the deck: the sizes chosen for the full lyrics
  /// against the usual ones, which a low row does not go over.
  LyricsLineDeck _lineDeck(int i, LyricsDeckView deck, ReadingSize reading) {
    double chosen(double of, double usual) =>
        deck.low && of > usual ? 1 : of / usual;
    return LyricsLineDeck(
      limit: deck.floor - deck.top - _look.wordsRoom(deck.low),
      range: lyricRollRange(_lines, i, _lines[i].words, _length),
      position: _time,
      onRolls: (rolls) => _onRolls(i, rolls),
      translationSize:
          _look.deckTranslationSize *
          chosen(
            ref.read(translationSizeProvider).translation,
            TranslationSize.medium.translation,
          ),
      readingSize: 14 * chosen(reading.lineScale, ReadingSize.medium.lineScale),
      low: deck.low,
      rtl:
          !_look.rtlStaysLeft &&
          lyricDirectionOf(_lines[i].text) == TextDirection.rtl,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    if (widget.sample == null) {
      ref.listen<int>(playingLyricsLineProvider, (_, i) => onLineChanged(i));
    }
    final height = widget.viewportHeight - (widget.deck?.top ?? 0);
    final id = widget.trackId;
    final readingKey = (trackId: id, lyrics: lyrics);
    final layout = id == null || widget.deck?.translates == false
        ? null
        : ref.watch(translationLayoutProvider(id));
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
        scaler.scale(widget.lineSize * _look.wordScale) * _look.rowHeight +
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
      locates: widget.deck == null && _look.locates,
      fades: widget.deck == null,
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
      topRoom: widget.deck != null ? 0 : topRoom ?? height * anchor,
      bottomRoom: height * (1 - anchor),
      lineCount: lineCount,
      builtLines: _built,
      lineBuilder: (context, i) =>
          _line(i, id, layout, reading, readingSize, lyricsLocale),
      creditBuilder:
          widget.deck == null && hasCreditItem(lyrics, layout, reading: reading)
          ? (_) => Padding(
              padding: EdgeInsets.symmetric(horizontal: _look.creditInset),
              child: lyricsCreditItem(
                lyrics,
                translatedTrack: layout == null ? null : id,
                readingSource: reading?.source,
                centered: widget.align == LyricsAlign.center,
              ),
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
      reading: (i) => reading?.readingFor(_lines[i]),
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
            child: lyricsSkinFace(
              widget.skin,
              widget.deck == null
                  ? _look.frame(stage, listFor)
                  : _look.deckStage(stage, listFor),
            ),
          ),
        ],
      ),
    );
    final deck = widget.deck;
    if (deck == null) return _look.wrap(list);
    final theme = Theme.of(context);
    return IgnorePointer(
      // The rows that leave at the top are cut where the first one rests.
      child: Padding(
        padding: EdgeInsets.only(top: deck.top),
        child: Theme(
          data: theme.copyWith(
            extensions: [
              ...theme.extensions.values,
              const LyricsDimFloor(0, added: .82),
            ],
          ),
          child: Opacity(opacity: _placed ? 1 : 0, child: _look.wrap(list)),
        ),
      ),
    );
  }
}
