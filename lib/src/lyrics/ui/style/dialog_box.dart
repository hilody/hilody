import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/package/seekbar_spec.dart' show SeekbarMotion;
import '../../domain/lyrics.dart';
import '../../state/lyrics_settings.dart';
import '../lyric_clock.dart' show LyricRange;
import '../lyric_pages.dart';
import '../lyric_sweep.dart';
import '../lyric_typing.dart';
import 'chat_row.dart' show lyricGapSeconds;
import 'code_art.dart';
import 'dialog_skin.dart';
import 'dialog_skin_art.dart';

/// Finds the frame of the dialog box, its page number and its end mark.
const Key dialogBoxKey = ValueKey('dialog-box');
const Key dialogPageKey = ValueKey('dialog-page');
const Key dialogMarkKey = ValueKey('dialog-mark');
const Key dialogFocusKey = ValueKey('dialog-focus');

/// The widest the box may be.
const double dialogMaxWidth = 620;

/// How much less room a box on the deck leaves over and under its words.
typedef DialogTrim = ({double top, double bottom});

const DialogTrim _whole = (top: 0, bottom: 0);

/// What a box on the deck keeps clear at the end of its last row, for the page
/// number and the end mark.
const double _endRoom = 46;

/// Room around the words inside [frame]; under them it holds the page number
/// as the text grows.
EdgeInsets _room(
  BuildContext context,
  DialogFrame? frame, [
  DialogTrim trim = _whole,
]) {
  final insets = dialogInsets(frame);
  final style = Theme.of(context).textTheme.labelMedium!;
  final number =
      MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
  return EdgeInsets.fromLTRB(
    insets.side,
    insets.top - trim.top,
    insets.side,
    trim == _whole
        ? math.max(insets.top, number.ceilToDouble() + insets.pageFoot)
        // The last row stops short of the number instead.
        : insets.top - trim.bottom,
  );
}

/// The most rows of words the box holds, and of translation and reading.
const int _rows = 3;
const int _subRows = 2;

/// Only the longest lines are measured: a longer one that is missed turns
/// pages.
const int dialogMeasured = 40;

/// Gap above the rows added under the words.
const double _subGap = 4;

/// Opacity of the unsung part with the hint on.
const double _hintUnsung = 0.72;

/// Size of the words of the box: a line size of the area, made smaller.
double dialogTextSize(double lineSize) => math.max(20, lineSize * 0.8);

TextStyle dialogTextStyle(
  BuildContext context,
  double size,
  Locale? locale, {
  FontWeight weight = FontWeight.w700,
  double height = 1.4,
}) => Theme.of(context).textTheme.bodyLarge!.copyWith(
  fontSize: size,
  height: height,
  fontWeight: weight,
  letterSpacing: 0,
  color: Theme.of(context).colorScheme.onSurface,
  locale: locale,
);

TextStyle dialogSubStyle(BuildContext context, {double scale = 1}) =>
    Theme.of(context).textTheme.bodyMedium!.copyWith(
      fontSize: 14 * scale,
      height: 1.4,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );

/// What the box says.
class DialogSaid {
  const DialogSaid({
    required this.text,
    this.ruby = const [],
    this.words = const [],
    this.above,
    this.reading,
    this.translation,
    this.rtl = false,
    this.locale,
    this.gap,
  });

  final String text;
  final List<KRubySpan> ruby;

  /// Word times on [text].
  final List<LyricWord> words;

  /// The original, small, when a translation took its place.
  final String? above;
  final String? reading;
  final String? translation;

  /// [translation] is written right to left.
  final bool rtl;
  final Locale? locale;

  /// A stretch without words: dots and the seconds left, instead of a line.
  final ({Duration start, Duration end})? gap;

  KRubyText rubyText(TextStyle style, double readingScale) => KRubyText(
    text,
    spans: ruby,
    style: style,
    readingScale: readingScale,
    locale: locale,
    textDirection: lyricDirectionOf(text),
  );
}

/// The rows of words a line takes at [width], and the height of the tallest.
({int rows, double row}) dialogRows(
  BuildContext context,
  KRubyText line, {
  required double width,
}) {
  final painter = line.painter(context, maxWidth: width);
  final metrics = painter.computeLineMetrics();
  final rows = math.max(1, metrics.length);
  final row = metrics.fold(0.0, (tall, line) => math.max(tall, line.height));
  painter.dispose();
  return (rows: rows, row: row);
}

double _subRow(BuildContext context, double scale) =>
    MediaQuery.textScalerOf(context).scale(14 * scale) * 1.4;

/// The one height of the box of a song: the rows of words it keeps room for,
/// those of translation and reading, and the height of all of them.
typedef DialogFit = ({int rows, int subRows, int readingRows, double height});

/// Measures the [dialogMeasured] longest of [lines] for the box whose words are
/// [width] wide and may be [maxHeight] tall with their rows. Short of room, the
/// added rows go first, then rows of words.
DialogFit dialogFit(
  BuildContext context, {
  required List<LyricLine> lines,
  required KRubyText Function(int index) line,
  required String? Function(int index) reading,
  required bool translated,
  bool Function(int index)? ruby,
  int minReadingRows = 0,
  required double width,
  required double maxHeight,
  int maxRows = _rows,
  int maxSubRows = _subRows,
  double subScale = 1,
}) {
  final longest = [
    for (var i = 0; i < lines.length; i++)
      if (!lines[i].isGap) i,
  ]..sort((a, b) => lines[b].text.length.compareTo(lines[a].text.length));
  var rows = math.min(2, maxRows);
  var row = 0.0;
  var readingRows = math.min(minReadingRows, maxSubRows);
  final sub = dialogSubStyle(context, scale: subScale);
  final scaler = MediaQuery.textScalerOf(context);
  var wordsFull = false;
  // Rows with furigana are taller: one of them is measured, however short.
  final measuredLines = longest.take(dialogMeasured).toList();
  var annotated = ruby == null ? null : longest.where(ruby).firstOrNull;
  if (annotated != null && !measuredLines.contains(annotated)) {
    measuredLines.last = annotated;
  }
  for (final i in measuredLines) {
    final text = reading(i);
    final readingDone = text == null || readingRows >= maxSubRows;
    if (wordsFull && readingDone && i != annotated) continue;
    if (i == annotated) annotated = null;
    final measured = dialogRows(context, line(i), width: width);
    rows = math.max(rows, math.min(measured.rows, maxRows));
    row = math.max(row, measured.row);
    wordsFull = rows >= maxRows;
    if (!readingDone) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: sub),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout(maxWidth: width);
      readingRows = math.max(
        readingRows,
        math.min(painter.computeLineMetrics().length, maxSubRows),
      );
      painter.dispose();
    }
  }
  if (row == 0) row = scaler.scale(20) * 1.4;

  var subRows = maxSubRows;
  final translationRows = translated ? maxSubRows : 0;
  double height() {
    final added =
        math.min(translationRows, subRows) + math.min(readingRows, subRows);
    return rows * row +
        added * _subRow(context, subScale) +
        (added > 0 ? _subGap : 0);
  }

  while (height() > maxHeight && (subRows > 1 || rows > 1)) {
    if (subRows > 1) {
      subRows--;
    } else {
      rows--;
    }
  }
  return (
    rows: rows,
    subRows: subRows,
    readingRows: readingRows,
    height: height(),
  );
}

/// The speaker's picture and name above the frame, or the picture inside it.
class DialogFace {
  const DialogFace({
    required this.name,
    this.picture,
    this.inside = false,
    this.shape = DialogShape.square,
    this.insideSide = _insideSide,
    this.bare = false,
  });

  /// Neither a name nor a picture, and no room over the frame for them.
  final bool bare;

  final String name;

  /// A square picture of the given side.
  final Widget Function(double side)? picture;
  final bool inside;
  final DialogShape shape;

  /// Side of a picture inside the frame.
  final double insideSide;

  static const double _side = 76;
  static const double _roundSide = 84;
  static const double _bigSide = 44;
  static const double _insideSide = 52;

  /// The least height of the words that holds a picture inside the frame
  /// with the same room over and under it.
  double get leastHeight => inside && picture != null ? insideSide : 0;

  double side({required bool big}) => picture == null
      ? 0
      : inside
      ? insideSide
      : big
      ? _bigSide
      : shape == DialogShape.round
      ? _roundSide
      : _side;

  /// The name grows with the text; it sits [_nameSink] into the frame.
  static double nameHeight(TextScaler scaler) => scaler.scale(14) * 26 / 14;
  static const double _nameSink = 12;

  /// How far the picture stands above the frame.
  double _pictureRise({required bool big}) {
    if (picture == null || inside) return 14;
    final overlap = big
        ? 10
        : switch (shape) {
            DialogShape.round => 18,
            DialogShape.arch => 6,
            DialogShape.square || DialogShape.soft => 14,
          };
    return height(big: big) - overlap;
  }

  /// An arch is taller than it is wide.
  double height({required bool big}) =>
      side(big: big) +
      (picture != null && !inside && !big && shape == DialogShape.arch
          ? 12
          : 0);

  /// The room above the frame, for the picture and the name.
  double rise({required bool big, required TextScaler scaler}) => bare
      ? 0
      : math.max(
          _pictureRise(big: big),
          (nameHeight(scaler) - _nameSink).ceilToDouble(),
        );
}

/// Room of the frame around its words, [width] wide, with [face].
({double width, double height}) dialogChrome(
  BuildContext context,
  DialogFace face, [
  DialogFrame? frame,
  DialogTrim trim = _whole,
]) {
  final room = _room(context, frame, trim);
  return (
    width:
        room.horizontal +
        (face.inside && face.picture != null ? face.insideSide + 12 : 0),
    height: room.vertical,
  );
}

/// The box of a visual novel: the sung line typed as it is sung, the singer's
/// name and picture. A line with word times too long for [fit] turns pages with
/// the voice; anything else too tall for [height] scrolls inside.
class DialogBox extends ConsumerStatefulWidget {
  const DialogBox({
    super.key,
    required this.said,
    required this.fit,
    required this.face,
    required this.height,
    required this.width,
    required this.size,
    required this.position,
    required this.line,
    this.running = true,
    this.showPicture = true,
    this.big = false,
    this.readingScale = 0.5,
    this.onTap,
    this.label,
    this.pending = false,
    this.scrolls = true,
    this.drawing = const DialogDrawing(),
    this.playing,
    this.trim = _whole,
    this.roll,
  });

  final DialogTrim trim;

  /// Set on the deck: a translation of one row rolls with the time of its line
  /// instead of ending in an ellipsis, and the last row keeps clear of the
  /// page number.
  final ({
    ValueListenable<Duration>? position,
    LyricRange range,
    ValueChanged<bool> onRolls,
  })?
  roll;

  final DialogSaid said;
  final DialogFit fit;
  final DialogFace face;

  /// Height of the words and the rows under them.
  final double height;

  /// Width of the words.
  final double width;

  /// Font size of the words.
  final double size;

  /// What types the words and turns the pages.
  final ValueListenable<Duration>? position;

  /// The line said, for the countdown of a gap.
  final LyricLine line;

  /// The countdown runs.
  final bool running;

  /// The picture fades out, keeping its room, while the log is open.
  final bool showPicture;
  final bool big;
  final double readingScale;
  final VoidCallback? onTap;
  final String? label;
  final bool pending;

  /// Words too tall scroll inside; else they end in an ellipsis and every
  /// drag is left to what is around the box.
  final bool scrolls;

  /// The skin's frame, mark and face.
  final DialogDrawing drawing;

  /// Whether the song runs, for a box that must not ask the player.
  final ValueListenable<bool>? playing;

  @override
  ConsumerState<DialogBox> createState() => _DialogBoxState();
}

class _DialogBoxState extends ConsumerState<DialogBox> {
  List<({int from, int to})> _pages = const [];
  List<KSweepSpan> _spans = const [];
  int _page = 0;

  /// The line (or the page) is sung to its end.
  bool _ended = false;

  /// The keyboard stands on the box.
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    widget.position?.addListener(_moved);
    widget.playing?.addListener(_played);
  }

  @override
  void didUpdateWidget(DialogBox old) {
    super.didUpdateWidget(old);
    if (old.playing != widget.playing) {
      old.playing?.removeListener(_played);
      widget.playing?.addListener(_played);
    }
    if (old.position != widget.position) {
      old.position?.removeListener(_moved);
      widget.position?.addListener(_moved);
    }
  }

  @override
  void dispose() {
    widget.position?.removeListener(_moved);
    widget.playing?.removeListener(_played);
    super.dispose();
  }

  void _played() => setState(() {});

  void _moved() {
    final (page, ended) = _at();
    if (page != _page || ended != _ended) {
      setState(() {
        _page = page;
        _ended = ended;
      });
    }
  }

  /// The page holding what was sung last, and whether nothing more of it is to
  /// come.
  (int, bool) _at() {
    final words = widget.said.words;
    final position = widget.position;
    if (words.isEmpty || position == null) return (0, true);
    final at = position.value;
    var reached = 0;
    while (reached < _spans.length && at >= _spans[reached].start) {
      reached++;
    }
    var page = 0;
    if (reached > 0) {
      final from = _spans[reached - 1].from;
      while (page + 1 < _pages.length && _pages[page + 1].from <= from) {
        page++;
      }
    }
    final waits =
        page + 1 < _pages.length &&
        reached < _spans.length &&
        _spans[reached].from >= _pages[page + 1].from;
    return (page, at >= words.last.end || waits);
  }

  @override
  Widget build(BuildContext context) {
    final said = widget.said;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final face = widget.face;
    final big = widget.big;
    final scaler = MediaQuery.textScalerOf(context);
    final rise = face.rise(big: big, scaler: scaler);
    final side = face.side(big: big);
    final picture = face.picture;
    final inside = face.inside && picture != null;
    final still = MediaQuery.disableAnimationsOf(context);
    final bool playing = widget.playing?.value ?? ref.watch(isPlayingProvider);
    // Before the frame: its page number and end mark go by the pages.
    final words = said.gap == null ? _words(context) : null;
    if (words == null) _pages = const [];

    final onTap = widget.onTap;
    final skinFrame = widget.drawing.spec.frame;
    final insets = dialogInsets(skinFrame);
    final room = _room(context, skinFrame, widget.trim);
    // The words scroll, so they are clipped: the room for marks that rise
    // above their row is taken from the margin over them.
    final over = _over(context);
    Widget content = Padding(
      padding: room.copyWith(
        top: room.top - over,
        left: inside ? insets.side + side + 12 : null,
      ),
      child: SizedBox(
        width: double.infinity,
        height: widget.height + over,
        child:
            words ??
            Padding(
              padding: EdgeInsets.only(top: over),
              child: _DialogGap(
                line: widget.line,
                end: said.gap!.end,
                start: said.gap!.start,
                running: widget.running,
                size: widget.size,
                weight: widget.drawing.type.weight,
              ),
            ),
      ),
    );
    if (onTap != null) {
      // Inside the frame, so the ink is seen on its ground and the words
      // under it still take a drag and the wheel.
      content = Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          excludeFromSemantics: true,
          borderRadius: KRadius.lg,
          hoverColor: scheme.onSurface.withValues(alpha: .08),
          highlightColor: scheme.onSurface.withValues(alpha: .16),
          focusColor: Colors.transparent,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: content,
        ),
      );
    }
    final frame = CustomPaint(
      key: dialogBoxKey,
      painter: skinFrame == null
          ? _FramePainter(scheme)
          : DialogFramePainter(
              frame: skinFrame,
              image: CodeArtScope.of(
                context,
                theme.brightness == Brightness.dark
                    ? skinFrame.darkImage ?? skinFrame.image
                    : skinFrame.image,
              ),
              fill: scheme.surfaceContainerHigh,
              dpr: MediaQuery.devicePixelRatioOf(context),
              words: room,
            ),
      child: content,
    );

    final marked = said.gap == null && said.text.isNotEmpty;
    final drawing = widget.drawing;
    // A skin's name is set in its font, at its size, in the same 26 dp.
    final nameSize = 14 * drawing.type.scale;
    final nameStyle =
        (drawing.skin == null
                ? theme.textTheme.labelLarge!
                : theme.textTheme.bodyLarge!)
            .copyWith(
              fontSize: nameSize,
              height: 26 / nameSize,
              letterSpacing: drawing.skin == null ? null : 0,
              fontWeight: drawing.skin == null
                  ? FontWeight.w700
                  : drawing.type.weight,
              color: scheme.onPrimary,
            );
    Widget box = Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: EdgeInsets.only(top: rise),
          child: frame,
        ),
        if (picture != null)
          Positioned(
            left: inside ? insets.side - 2 : 10,
            top: inside ? rise + room.top : rise - face._pictureRise(big: big),
            child: AnimatedOpacity(
              opacity: widget.showPicture ? 1 : 0,
              duration: still ? Duration.zero : KMotion.lineFade,
              child: picture(side),
            ),
          ),
        // No name, no name box.
        if (face.name.isNotEmpty)
          Positioned(
            left: picture == null || inside ? 14 : side + 18,
            right: 14,
            top: 0,
            height: rise + DialogFace._nameSink,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: widget.drawing.corner ?? KRadius.sm,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    face.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: nameStyle,
                  ),
                ),
              ),
            ),
          ),
        if (_pages.length > 1)
          Positioned(
            right: insets.markSide + 24,
            // The box of the deck is shorter under its words: the number
            // stands clear of the line inside the frame.
            bottom: insets.pageFoot + (widget.roll == null ? 0 : 4),
            child: Text(
              '${math.min(_page, _pages.length - 1) + 1}/${_pages.length}',
              key: dialogPageKey,
              style: theme.textTheme.labelMedium!.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        if (marked && (!playing || _ended))
          Positioned(
            right: insets.markSide,
            bottom: insets.markFoot,
            child: _DialogMark(
              key: dialogMarkKey,
              paused: !playing,
              color: scheme.primary,
              skin: widget.drawing.spec.mark,
            ),
          ),
      ],
    );
    // The frame reads as one; its parts are pictures of what the label says.
    box = ExcludeSemantics(child: box);
    if (onTap == null) {
      if (said.gap == null) return box;
      return Semantics(
        container: true,
        label: AppLocalizations.of(context).lyricsGapLabel,
        child: box,
      );
    }
    return Semantics(
      container: true,
      button: true,
      focusable: true,
      focused: _focused,
      label: widget.label,
      onTap: onTap,
      onTapHint: AppLocalizations.of(context).lyricsDialogReplay,
      // The picture above the frame takes the tap too.
      child: GestureDetector(
        onTap: onTap,
        excludeFromSemantics: true,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            box,
            if (_focused &&
                FocusManager.instance.highlightMode ==
                    FocusHighlightMode.traditional)
              Positioned(
                left: -4,
                right: -4,
                top: rise - 4,
                bottom: -4,
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: dialogFocusKey,
                    decoration: BoxDecoration(
                      border: Border.all(color: scheme.primary, width: 2),
                      borderRadius: const BorderRadius.all(Radius.circular(22)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  double _over(BuildContext context) => math.min(
    // No more than the margin it is taken from.
    _room(context, widget.drawing.spec.frame, widget.trim).top,
    (MediaQuery.textScalerOf(context).scale(widget.size) *
            widget.drawing.type.over)
        .ceilToDouble(),
  );

  /// The words of the current page and the rows under them.
  Widget _words(BuildContext context) {
    final said = widget.said;
    final fit = widget.fit;
    final width = widget.width;
    final style = dialogTextStyle(
      context,
      widget.size,
      said.locale,
      weight: widget.drawing.type.weight,
      height: widget.drawing.type.height,
    );
    final whole = said.rubyText(style, widget.readingScale);
    final measured = dialogRows(context, whole, width: width);
    // Only word times tell when to turn a page.
    final paged = said.words.isNotEmpty && measured.rows > fit.rows;
    _pages = paged
        ? lyricPages(context, whole, width: width, maxRows: fit.rows).pages
        : [(from: 0, to: said.text.length)];
    _spans = lyricTypedSpans(said.text, said.words, ruby: said.ruby);
    final (now, ended) = _at();
    _page = now;
    _ended = ended;
    final page = _pages[math.min(_page, _pages.length - 1)];

    final ruby = [
      for (final span in said.ruby)
        if (span.start >= page.from && span.end <= page.to)
          KRubySpan(
            start: span.start - page.from,
            end: span.end - page.from,
            text: span.text,
          ),
    ];
    final spans = [
      for (final span in _spans)
        if (span.to > page.from && span.from < page.to)
          KSweepSpan(
            start: span.start,
            end: span.end,
            from: math.max(span.from, page.from) - page.from,
            to: math.min(span.to, page.to) - page.from,
          ),
    ];
    final text = said.text.substring(page.from, page.to);
    final direction = lyricDirectionOf(said.text);
    final cut = !widget.scrolls && !paged;
    Widget words = ruby.isEmpty
        ? Text(
            text,
            style: style,
            textDirection: direction,
            maxLines: cut ? fit.rows : null,
            overflow: cut ? TextOverflow.ellipsis : null,
          )
        : KRubyText(
            text,
            spans: ruby,
            style: style,
            readingScale: widget.readingScale,
            locale: said.locale,
            textDirection: direction,
          );
    // Reduced motion shows the whole page; its pages still turn on time.
    if (said.words.isNotEmpty &&
        widget.position != null &&
        !MediaQuery.disableAnimationsOf(context)) {
      words = KTextSweep(
        key: ValueKey(page),
        spans: spans,
        position: widget.position,
        unsung: ref.watch(lyricsHintProvider)
            ? widget.drawing.palette(Theme.of(context).colorScheme)?.unsung ??
                  _hintUnsung
            : 0,
        ruby: ruby,
        child: words,
      );
    }

    final sub = dialogSubStyle(context, scale: widget.drawing.subScale);
    Widget small(String text, {TextDirection? direction}) => Text(
      text,
      style: sub,
      maxLines: fit.subRows,
      overflow: TextOverflow.ellipsis,
      textDirection: direction,
    );
    final above = said.above;
    Widget translated(String text) {
      final direction = said.rtl ? TextDirection.rtl : null;
      final roll = widget.roll;
      if (roll == null || fit.subRows > 1) {
        return small(text, direction: direction);
      }
      final row = _subRow(context, widget.drawing.subScale).floorToDouble();
      return KRollRows(
        limit: row,
        moves: roll.position,
        onRolls: roll.onRolls,
        children: [
          KRollText(
            kind: KRollKind.translation,
            row: row,
            sung: (rows) {
              final at = roll.position?.value;
              final length = (roll.range.to - roll.range.from).inMicroseconds;
              if (at == null || length <= 0) return 0;
              return ((at - roll.range.from).inMicroseconds / length * rows)
                  .floor();
            },
            child: Text(
              text,
              style: sub.copyWith(height: 1),
              textDirection: direction,
              strutStyle: kRollStrut(
                sub,
                row,
                MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ],
      );
    }

    final added = [
      if (said.reading case final reading?) small(reading),
      if (said.translation case final translation?)
        translated(translation)
      else if (widget.pending)
        small('…'),
    ];
    if (widget.roll != null && added.isNotEmpty) {
      added.last = Padding(
        padding: const EdgeInsetsDirectional.only(end: _endRoom - 18),
        child: added.last,
      );
    }
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (above != null) small(above),
        words,
        if (added.isNotEmpty) const SizedBox(height: _subGap),
        ...added,
      ],
    );
    // Scrolls only what does not fit; a box that fits leaves a drag alone.
    return SingleChildScrollView(
      key: ValueKey(said.text),
      primary: false,
      padding: EdgeInsets.only(top: _over(context)),
      physics: widget.scrolls
          ? const _ScrollsWhenLonger()
          : const NeverScrollableScrollPhysics(),
      child: column,
    );
  }
}

/// Takes a drag only when there is something to scroll: a pull on the box
/// closes the screen otherwise.
class _ScrollsWhenLonger extends ClampingScrollPhysics {
  const _ScrollsWhenLonger({super.parent});

  @override
  _ScrollsWhenLonger applyTo(ScrollPhysics? ancestor) =>
      _ScrollsWhenLonger(parent: buildParent(ancestor));

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      position.maxScrollExtent > position.minScrollExtent;
}

/// The frame: a ring in the accent colour, the ground, a hairline inside.
class _FramePainter extends CustomPainter {
  const _FramePainter(this.scheme);

  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    RRect round(double inset, double radius) => RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(inset),
      Radius.circular(radius),
    );
    canvas
      ..drawRRect(round(0, 18), Paint()..color = scheme.primary)
      ..drawRRect(round(3, 15), Paint()..color = scheme.surfaceContainerHigh)
      ..drawRRect(
        round(7, 11),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = scheme.primary.withValues(alpha: .45),
      );
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.scheme != scheme;
}

/// ▼ when the line (or its page) is sung, ❚❚ while paused. It blinks only while
/// the song plays and animations are on.
class _DialogMark extends StatefulWidget {
  const _DialogMark({
    super.key,
    required this.paused,
    required this.color,
    this.skin,
  });

  final bool paused;
  final Color color;

  /// The skin's mark in place of ▼; ❚❚ stays.
  final DialogMarkSpec? skin;

  @override
  State<_DialogMark> createState() => _DialogMarkState();
}

class _DialogMarkState extends State<_DialogMark>
    with SingleTickerProviderStateMixin {
  Timer? _timer;
  bool _on = true;

  /// One cycle of a mark that moves instead of blinking.
  late final _motion = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(_DialogMark old) {
    super.didUpdateWidget(old);
    _run();
  }

  static const _turn = Duration(seconds: 3);

  void _run() {
    final animates =
        !widget.paused &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    final bob = widget.skin?.bob;
    final period = bob != null
        ? Duration(milliseconds: (bob.seconds * 1000).round())
        : widget.skin?.spin ?? false
        ? _turn
        : null;
    if (period == null || !animates) {
      _motion
        ..stop()
        ..value = 0;
    } else if (!_motion.isAnimating || _motion.duration != period) {
      _motion
        ..duration = period
        ..repeat();
    }
    if (!animates || period != null) {
      _timer?.cancel();
      _timer = null;
      _on = true;
    } else {
      _timer ??= Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => setState(() => _on = !_on),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final image = skin == null || widget.paused
        ? null
        : CodeArtScope.of(context, skin.image);
    final moves = skin != null && (skin.bob != null || skin.spin);
    // A moving mark is painted again, never built again: a build would lay
    // out and paint the whole stage at every frame. The opacity above the
    // painter is a layer of its own.
    return Opacity(
      opacity: _on ? 1 : 0,
      child: CustomPaint(
        size: const Size(16, 16),
        painter: _MarkPainter(
          widget.paused,
          widget.color,
          image: image,
          motion: moves ? _motion : null,
          bob: skin?.bob,
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.paused, this.color, {this.image, this.motion, this.bob})
    : super(repaint: motion);

  final bool paused;
  final Color color;

  /// The skin's mark, drawn in place of the built-in shape.
  final ui.Image? image;

  /// One cycle of a mark that moves; it turns unless it bobs.
  final Animation<double>? motion;
  final SeekbarMotion? bob;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    if (motion case final motion?) {
      final turn = 2 * math.pi * motion.value;
      if (bob case final bob?) {
        canvas.translate(0, bob.amount * math.sin(turn));
      } else {
        final middle = size.center(Offset.zero);
        canvas
          ..translate(middle.dx, middle.dy)
          ..rotate(turn)
          ..translate(-middle.dx, -middle.dy);
      }
    }
    if (image case final image?) {
      paintImage(
        canvas: canvas,
        rect: Offset.zero & size,
        image: image,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
      );
    } else if (paused) {
      canvas
        ..drawRect(const Rect.fromLTWH(3, 2, 3.5, 12), paint)
        ..drawRect(const Rect.fromLTWH(9.5, 2, 3.5, 12), paint);
    } else {
      canvas.drawPath(
        Path()
          ..moveTo(2, 4)
          ..lineTo(14, 4)
          ..lineTo(8, 13)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.paused != paused ||
      old.color != color ||
      old.image != image ||
      old.motion != motion ||
      old.bob != bob;
}

/// Three dots that fill and the seconds left of a stretch without words.
class _DialogGap extends ConsumerWidget {
  const _DialogGap({
    required this.line,
    required this.start,
    required this.end,
    required this.running,
    required this.size,
    required this.weight,
  });

  final FontWeight weight;
  final LyricLine line;
  final Duration start;
  final Duration end;
  final bool running;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final (:total, :left) = lyricGapSeconds(
      ref,
      start: start,
      end: end,
      running: running,
    );
    final filled = total <= 0 ? 0.0 : 3 * (total - left) / total;
    return Align(
      alignment: Alignment.topLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(right: 7),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primary.withValues(
                    alpha: MediaQuery.disableAnimationsOf(context)
                        ? 1
                        : .25 + .75 * (filled - i).clamp(0.0, 1.0),
                  ),
                ),
                child: const SizedBox.square(dimension: 10),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(left: 5),
            child: Text(
              AppLocalizations.of(context).lyricsChatGapLeft(left),
              style: dialogTextStyle(context, size * .85, null, weight: weight),
            ),
          ),
        ],
      ),
    );
  }
}
