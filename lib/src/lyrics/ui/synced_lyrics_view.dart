import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_art.dart';
import '../../media/domain/track_id.dart';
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
import 'style/chat_layout.dart';
import 'style/chat_row.dart';
import 'style/route_row.dart';
import 'style/route_train.dart';
import 'reading/lyrics_dict_prompt.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'synced_lyrics_list.dart';
import 'synced_lyrics_playback.dart';
import 'synced_lyrics_scroll.dart';
import 'synced_lyrics_translation.dart';
import 'translation/line_translation.dart';
import 'translation/shown_translation.dart';

/// Chat: the foot of the sung bubble stands this far down, and the list
/// starts this close to the top.
const double _chatAnchor = 0.72;

/// The same with a reply bubble under every translated line.
const double _replyAnchor = 0.84;
const double _chatTopRoom = KSpace.x3;

/// Route: the top of the sung station stands this far down.
const double _routeAnchor = 0.34;

/// Route: space beside the list, at most this much less than the list style
/// has, and beside a centred track.
const double _routeEdge = 12;
const double _routeInset = 28;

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
    this.style = LyricsStyle.list,
    this.reply = false,
    this.art = TrackArt.none,
    this.bubbleMax = _anyWidth,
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

  /// Fixed for the life of the view: the owner keys it by the style.
  final LyricsStyle style;

  /// Chat style: the setting for a translation as a reply bubble.
  final bool reply;

  /// Chat style: the cover of the playing song and the widest a bubble may be.
  /// Its [sidePadding] is the space beside the chat column.
  final TrackArt art;
  final double Function({required bool big}) bubbleMax;

  static double _anyWidth({required bool big}) => double.infinity;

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

  @override
  LyricClock? get lyricClock => _clock;

  /// Reduced motion: nothing is swept.
  bool _still = false;

  /// Tickers are off: the view is covered.
  bool _covered = false;

  TextScaler? _textScaler;

  @override
  Lyrics get currentLyrics => widget.lyrics;

  @override
  Duration? get autoReturnDelay => widget.autoReturn.delay;

  @override
  int get lineCount => widget.lyrics.lines.length;

  bool get _chat => widget.style == LyricsStyle.chat;

  bool get _route => widget.style == LyricsStyle.route;

  RouteTrain? _train;

  /// Worked out once: the view is built for one set of lyrics.
  late final List<ChatLine> _chatLines = chatLines(widget.lyrics.lines);

  /// Replies show: the setting is on and a translation is shown under the
  /// lines. Set by build.
  bool _replies = false;

  @override
  double get anchor => _route
      ? _routeAnchor
      : !_chat
      ? super.anchor
      : _replies
      ? _replyAnchor
      : _chatAnchor;

  @override
  bool get anchorsFoot => _chat;

  @override
  bool get anchorsTop => _route;

  @override
  BuildContext? builtLine(int index) => _built[index];

  @override
  void initState() {
    super.initState();
    initPlayback();
    revealAfterLayout();
    // The train runs by the lines' own times, word times or not.
    if (_route || widget.lyrics.lines.any((line) => line.words.isNotEmpty)) {
      _clock = LyricClock(
        ref,
        entryId: ref.read(playingLyricsProvider).entryId,
      );
      activeLine.addListener(_watchLine);
    }
    if (_route) {
      _train = RouteTrain(
        lines: widget.lyrics.lines,
        rows: _chatLines,
        active: activeLine,
        scroll: scroll,
        clock: _clock,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _covered = !TickerMode.valuesOf(context).enabled;
    _watchLine();
    final scaler = MediaQuery.textScalerOf(context);
    // A chat line anchored by its foot can grow out of the view; the plain
    // list stays as it is.
    if (_chat && _textScaler != null && _textScaler != scaler) reanchor();
    _textScaler = scaler;
  }

  void _watchLine() {
    final index = activeLine.value;
    _clock?.watch(_still || _covered || index < 0 ? null : _range(index));
  }

  /// The stretch of line [index] the clock runs over: its words and, for the
  /// train, on to the next line.
  LyricRange? _range(int index) {
    final line = widget.lyrics.lines[index];
    final words = lyricSweepRange(line.words);
    final train = _train;
    if (train == null || train.rows[index].last) return words;
    final end = train.ends[index];
    if (end == null) return words;
    return (
      from: words == null || line.time < words.from ? line.time : words.from,
      to: words == null || end > words.to ? end : words.to,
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
    _train?.dispose();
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

  double _estimateExtent(int? index, double crossAxisExtent) {
    if (index == lineCount) return _estimatedCredit;
    if (!_chat && !_route) return _estimatedLine;
    // Any other answer here is taken as the height of every row, and none is
    // asked for on its own.
    if (index == null) return 0;
    // What a chat or route row has of its own, or nothing for a hidden one.
    final row = _chatLines[index];
    if (row.hidden) return 0;
    final note = MediaQuery.textScalerOf(context).scale(12) * 1.33;
    final gap = widget.lyrics.lines[index].isGap;
    if (_route) {
      if (gap) return 100;
      return _estimatedLine + (row.again != null ? note + 10 : 0);
    }
    final opens = row.first || gap;
    return _estimatedLine +
        (index > 0 && opens ? 14 - KSpace.x1 : 0) +
        (row.header ? note + 10 : 0) +
        (row.again != null ? note + 3 : 0);
  }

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
    final next = _route ? _chatLines.indexWhere((r) => !r.hidden, i + 1) : -1;
    final nextRuby =
        next >= 0 &&
        (reading?.readingFor(widget.lyrics.lines[next])?.hasRuby ?? false);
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
      chat: _chat
          ? ChatStyle(
              art: widget.art,
              bubbleMax: widget.bubbleMax,
              replies: _replies,
            )
          : null,
      chatLine: _chat || _route ? _chatLines[i] : null,
      route: _route,
      nextRuby: nextRuby,
      clock: _still ? null : _clock,
      // A bubble is a ground of its own, whatever the place; the route
      // style sings in the accent colour.
      unsung: _chat || _route ? lyricUnsungOnCover : widget.unsung,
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
    _replies = _chat && widget.reply && layout != null && !layout.replace;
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
    // A chat line has smaller words and a bubble around them.
    final centered = widget.align == LyricsAlign.center;
    _estimatedLine =
        scaler.scale(widget.lineSize * (_chat ? .8 : 1)) * 1.3 +
        (_chat ? KSpace.x1 : 0) +
        // What a station adds, or the line's own padding and gap.
        (_route
            ? routeRowExtra(scaler, centered: centered)
            : 2 * KSpace.x2 + KSpace.x1) +
        (hasReadingRuby
            ? scaler.scale(widget.lineSize * readingSize.rubyScale)
            : 0) +
        (hasReadingLine
            ? scaler.scale(widget.lineSize * readingSize.lineScale) * 1.3
            : 0) +
        (layout == null
            ? 0
            : scaler.scale(widget.lineSize * trSize.translation) * 1.3 +
                  // What a bubble adds: the rule above the translation, or a
                  // reply's own padding and the wider space between lines.
                  (_replies
                      ? 28
                      : _chat
                      ? 12
                      : 0));
    final side = _chat
        ? widget.sidePadding
        : _route
        ? centered
              ? _routeInset
              : math.max(_routeEdge, widget.sidePadding - _routeInset)
        : (widget.sidePadding - lyricsLineInset).clamp(0.0, double.infinity);
    final train = _train
      ?..still = _still
      ..pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    final scheme = Theme.of(context).colorScheme;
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
              fadeTopOnlyScrolled: _chat,
              over: train == null
                  ? null
                  : RepaintBoundary(
                      key: routeTrainKey,
                      child: CustomPaint(
                        key: train.frame,
                        painter: RouteTrainPainter(
                          train: train,
                          built: _built,
                          list: listController,
                          station: (i) => routeStation(
                            scaler,
                            size: widget.lineSize,
                            ruby:
                                reading?.readingFor(lyrics.lines[i])?.hasRuby ??
                                false,
                            centered: centered,
                          ),
                          centered: centered,
                          scaler: scaler,
                          scheme: scheme,
                        ),
                      ),
                    ),
              topRoom: _chat ? _chatTopRoom : height * anchor,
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
            ),
          ),
        ],
      ),
    );
    if (train == null) return list;
    // A row can grow without a scroll: a translation arriving while paused.
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        train.moved();
        return false;
      },
      child: list,
    );
  }
}
