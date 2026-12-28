import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import 'k_ruby_text.dart';

/// One timed run of a [KTextSweep]: UTF-16 slice `[from, to)` of the text is
/// swept from [start] to [end]; equal times light it at once.
class KSweepSpan {
  const KSweepSpan({
    required this.start,
    required this.end,
    required this.from,
    required this.to,
  });

  final Duration start;
  final Duration end;
  final int from;
  final int to;
}

/// How the word being sung is told apart: the last of [words] that has
/// started, held over a rest until the next one; the last word lets go at its
/// end.
class KSweepMark {
  const KSweepMark({
    required this.words,
    this.ink,
    this.fill,
    this.underline = false,
    required this.unsung,
  });

  /// The timed words as they are sung, apart from the spans a sweep is of.
  final List<KSweepSpan> words;

  /// The colour of the letters of the word; emoji keep their own.
  final Color? ink;

  /// The rounded ground behind the word, or with [underline] the bar under it.
  final Color? fill;
  final bool underline;

  /// [KTextSweep.unsung] of this word alone; 0 as a sweep of 0 is.
  final double unsung;

  /// Equal marks draw the same over the same list of words.
  @override
  bool operator ==(Object other) =>
      other is KSweepMark &&
      identical(other.words, words) &&
      other.ink == ink &&
      other.fill == fill &&
      other.underline == underline &&
      other.unsung == unsung;

  @override
  int get hashCode => Object.hash(words, ink, fill, underline, unsung);

  /// This mark over [words].
  KSweepMark on(List<KSweepSpan> words) => KSweepMark(
    words: words,
    ink: ink,
    fill: fill,
    underline: underline,
    unsung: unsung,
  );
}

/// Scripts and marks that stand taller than plain letters.
const _tallLetters =
    r'[\u00C0-\u024F\u0590-\u08FF\u1E00-\u1EFF\u3040-\u9FFF\uAC00-\uD7AF'
    r'\uF900-\uFAFF\p{M}\p{Extended_Pictographic}]';
final _tall = RegExp(_tallLetters, unicode: true);

/// Chinese and Japanese, whose letters fill their boxes. A ruby cluster, which
/// only they have, is a placeholder in the paragraph.
final _cjk = RegExp(r'[\u3040-\u9FFF\uF900-\uFAFF\uFFFC]');

/// A grapheme drawn as a picture of its own colours.
const _pictographs = r'[\p{Extended_Pictographic}\p{Regional_Indicator}]';
final _picture = RegExp(_pictographs, unicode: true);

/// A caret that stands after the last span [KTextSweep] has reached: before the
/// first span until then, after the last one without a position. Left of its
/// character in right to left text.
class KSweepCaret {
  const KSweepCaret({
    required this.paint,
    required this.on,
    required this.moved,
  });

  /// Draws the caret beside [cell], a box of no width as tall as its row.
  final void Function(Canvas canvas, Rect cell, TextDirection direction) paint;

  /// Whether it is drawn now; a blink turns it.
  final ValueListenable<bool> on;

  /// Told where the caret stands, in the coordinates of [sweep], each time it
  /// moves; after the frame, never during it.
  final void Function(RenderBox sweep, Rect cell) moved;
}

/// Where something can stand on the word of a span of a [KTextSweep], in the
/// coordinates of [sweep]: [box] the row height of its first piece, [size] the
/// size of the letters, [baseline] and [top] the line they stand on and the
/// height to stand at; [high] letters fill their box (accents, Chinese,
/// Japanese, Arabic).
typedef KSweepPlace = ({
  RenderBox sweep,
  Rect box,
  double size,
  double baseline,
  double top,
  bool high,
});

/// Dims what [position] has not reached yet in the text [child] already draws:
/// [child] (a [Text] or a [KRubyText]) lays out and paints as always, so
/// wrapping, "…", ruby and semantics stay its own.
///
/// The unreached part is drawn at [unsung] of its opacity, with a soft edge
/// half a font size wide. The dimming fades in when the [position] arrives,
/// except at [unsung] 0, where the fade would show the whole text first. It
/// repaints only when that edge has moved a physical pixel or a span has ended.
/// A `null` [position] draws [child] as it is; losing it keeps the edge where it
/// was while the dimming fades out. [ruby] is the list given to a [KRubyText]
/// child.
class KTextSweep extends StatefulWidget {
  const KTextSweep({
    super.key,
    required this.spans,
    required this.position,
    required this.unsung,
    this.ruby = const [],
    this.caret,
    this.behind,
    this.behindSwept = false,
    this.behindTail = 0,
    this.mark,
    required this.child,
  });

  final List<KSweepSpan> spans;
  final ValueListenable<Duration>? position;
  final double unsung;
  final List<KRubySpan> ruby;
  final KSweepCaret? caret;

  /// Painted behind the text, one bar as wide as each of its rows; there with
  /// or without spans and a [position], and whole unless [behindSwept].
  final Color? behind;

  /// Dims [behind] with the text, so typed words and their bar come together.
  final bool behindSwept;

  /// How many characters at the end of the text have no [behind].
  final int behindTail;

  /// Drawn only with a [position].
  final KSweepMark? mark;
  final Widget child;

  /// The place of span [span] of the first sweep below [root], or of [root]
  /// itself; null without one, or before the text is laid out. It does not
  /// have to have been swept. With [pill] the word wears the ground of a
  /// [KSweepMark], which reaches higher than its letters.
  static KSweepPlace? placeOf(
    RenderObject root,
    int span, {
    bool pill = false,
  }) {
    _RenderSweep? found;
    void find(RenderObject object) {
      if (found != null) return;
      if (object is _RenderSweep) {
        found = object;
      } else {
        object.visitChildren(find);
      }
    }

    find(root);
    return found?.place(span, pill);
  }

  @override
  State<KTextSweep> createState() => _KTextSweepState();
}

class _KTextSweepState extends State<KTextSweep>
    with SingleTickerProviderStateMixin {
  /// 0: drawn as it is; 1: the unreached part at [KTextSweep.unsung].
  late final AnimationController _dim = AnimationController(
    vsync: this,
    duration: KMotion.lyricStep,
    value: widget.position == null ? 0 : 1,
  );

  @override
  void didUpdateWidget(KTextSweep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.position == null) == (oldWidget.position == null)) return;
    final target = widget.position == null ? 0.0 : 1.0;
    if (MediaQuery.disableAnimationsOf(context) ||
        (widget.unsung == 0 && target == 1)) {
      _dim.value = target;
    } else {
      // The curve of the line's colour: any other lets the text flash.
      _dim.animateTo(target, curve: KMotion.lyricStepCurve);
    }
  }

  @override
  void dispose() {
    _dim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Sweep(
    spans: widget.spans,
    position: widget.position,
    unsung: widget.unsung,
    ruby: widget.ruby,
    caret: widget.caret,
    behind: widget.behind,
    behindSwept: widget.behindSwept,
    behindTail: widget.behindTail,
    mark: widget.mark,
    dim: _dim,
    pixelRatio: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1,
    child: widget.child,
  );
}

class _Sweep extends SingleChildRenderObjectWidget {
  const _Sweep({
    required this.spans,
    required this.position,
    required this.unsung,
    required this.ruby,
    required this.caret,
    required this.behind,
    required this.behindSwept,
    required this.behindTail,
    required this.mark,
    required this.dim,
    required this.pixelRatio,
    required super.child,
  });

  final List<KSweepSpan> spans;
  final ValueListenable<Duration>? position;
  final double unsung;
  final List<KRubySpan> ruby;
  final KSweepCaret? caret;
  final Color? behind;
  final bool behindSwept;
  final int behindTail;
  final KSweepMark? mark;
  final Animation<double> dim;
  final double pixelRatio;

  @override
  _RenderSweep createRenderObject(BuildContext context) =>
      _RenderSweep(dim)..update(this);

  @override
  void updateRenderObject(BuildContext context, _RenderSweep renderObject) =>
      renderObject.update(this);
}

/// A word of a [KSweepMark]: [boxes] one per row, [ink] what takes its
/// colour, [areas] the full height of those rows, where it dims on its own.
typedef _WordBox = ({
  List<Rect> boxes,
  List<Rect> ink,
  List<Rect> areas,
  bool rtl,
  bool cjk,
});

/// One box of a span: [text] is the glyphs, [area] what is dimmed with them
/// (the full row height, out to the edges at the ends of a row).
typedef _SweepBox = ({Rect text, Rect area, int row, bool rtl});

class _RenderSweep extends RenderProxyBox {
  _RenderSweep(this._dim);

  final Animation<double> _dim;
  List<KSweepSpan> _spans = const [];
  List<KRubySpan> _ruby = const [];
  double _unsung = 1;
  ValueListenable<Duration>? _position;
  Duration? _shown;
  Duration _lastEnd = Duration.zero;

  /// Boxes per span, kept until the text is laid out or aligned anew.
  List<List<_SweepBox>>? _boxes;

  /// Width of each span's boxes, one after the other.
  List<double> _widths = const [];
  double _pixelRatio = 1;
  KSweepCaret? _caret;
  Color? _behind;
  bool _behindSwept = false;
  int _behindTail = 0;
  KSweepMark? _mark;

  /// With [_boxes], one per word of the mark.
  List<_WordBox> _words = const [];

  /// The word the mark was last painted on, -1 for none.
  int _word = -1;

  /// Of the text: the size of its letters, the depth of the first baseline
  /// below the top of its row, and whether a mark stands a whole letter high.
  double _size = 0;
  double _ascent = 0;
  bool _high = false;

  /// The caret as last painted, and the number of spans it stood after.
  Rect? _cell;
  int _reached = 0;

  /// [_progress] as last painted; null when the text was drawn as it is.
  double? _painted;
  TextAlign? _align;
  double _soft = 0;

  void update(_Sweep widget) {
    _spans = widget.spans;
    _ruby = widget.ruby;
    _unsung = widget.unsung;
    _behind = widget.behind;
    _behindSwept = widget.behindSwept;
    _behindTail = widget.behindTail;
    _mark = widget.mark;
    _pixelRatio = widget.pixelRatio;
    if (_caret?.on != widget.caret?.on) {
      if (attached) _caret?.on.removeListener(markNeedsPaint);
      if (attached) widget.caret?.on.addListener(markNeedsPaint);
    }
    _caret = widget.caret;
    if (_caret == null) _cell = null;
    _lastEnd = [
      ..._spans,
      ...?_mark?.words,
    ].fold(Duration.zero, (last, span) => span.end > last ? span.end : last);
    if (_position != widget.position) {
      if (attached) _position?.removeListener(_moved);
      _position = widget.position;
      if (attached) _position?.addListener(_moved);
    }
    _boxes = null;
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position?.addListener(_moved);
    _dim.addListener(markNeedsPaint);
    _caret?.on.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _position?.removeListener(_moved);
    _dim.removeListener(markNeedsPaint);
    _caret?.on.removeListener(markNeedsPaint);
    super.detach();
  }

  /// Repaints for a new position only if the picture differs.
  void _moved() {
    final at = _position!.value;
    final shown = _shown;
    if (shown != null && shown >= _lastEnd && at >= _lastEnd) return;
    final painted = _painted;
    if (painted != null &&
        _boxes != null &&
        (_progress(at) - painted).abs() < 1 &&
        _wordAt(at) == _word &&
        // The caret moves when a span starts, before the edge does.
        (_caret == null || _reachedAt(at) == _reached)) {
      return;
    }
    markNeedsPaint();
  }

  /// The word of the mark sung at [at], -1 for none.
  int _wordAt(Duration at) {
    final words = _mark?.words ?? const <KSweepSpan>[];
    var index = -1;
    while (index + 1 < words.length && at >= words[index + 1].start) {
      index++;
    }
    return index >= 0 && index == words.length - 1 && at >= words[index].end
        ? -1
        : index;
  }

  /// The spans, in text order, that have started at [at].
  int _reachedAt(Duration at) {
    var reached = 0;
    while (reached < _spans.length && at >= _spans[reached].start) {
      reached++;
    }
    return reached;
  }

  /// How much of span [i] is sung at [at], 0 to 1.
  double _done(int i, Duration at) {
    final span = _spans[i];
    return at >= span.end
        ? 1
        : at <= span.start
        ? 0
        : (at - span.start).inMicroseconds /
              (span.end - span.start).inMicroseconds;
  }

  /// How far the edge has come over all spans, in physical pixels. A span that
  /// ends counts one more, so its last part of a pixel is painted too.
  double _progress(Duration at) {
    var lit = 0.0;
    for (var i = 0; i < _spans.length; i++) {
      final done = _done(i, at);
      lit += done * (_widths[i] + _soft) * _pixelRatio;
      if (done == 1) lit += 1;
    }
    return lit;
  }

  @override
  void performLayout() {
    super.performLayout();
    _boxes = null;
  }

  /// The bar behind each row of the text, whatever the spans cover.
  void _paintBehind(Canvas canvas, Offset offset, Color colour) {
    final paragraph = _paragraphIn(child);
    if (paragraph == null) return;
    final origin =
        offset +
        MatrixUtils.transformPoint(paragraph.getTransformTo(this), Offset.zero);
    final rows = <Rect>[];
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    // Word by word, so the space a row breaks at is not under the bar.
    final boxes = RegExp(r'\S+')
        .allMatches(plain.substring(0, math.max(0, plain.length - _behindTail)))
        .expand(
          (word) => paragraph.getBoxesForSelection(
            TextSelection(baseOffset: word.start, extentOffset: word.end),
            boxHeightStyle: ui.BoxHeightStyle.max,
          ),
        );
    for (final box in boxes) {
      final rect = box.toRect();
      final row = rows.indexWhere(
        (r) => rect.center.dy > r.top && rect.center.dy < r.bottom,
      );
      if (row < 0) {
        rows.add(rect);
      } else {
        rows[row] = rows[row].expandToInclude(rect);
      }
    }
    // Typed words are held to the bar, their readings are not: it starts
    // where the words under the readings do.
    final bases = _behindSwept && _ruby.isNotEmpty
        ? _baseRects(paragraph)
        : const <Rect>[];
    final paint = Paint()..color = colour;
    for (final row in rows) {
      var bar = row.shift(origin);
      for (final base in bases) {
        final y = base.center.dy + offset.dy;
        if (y > bar.top && y < bar.bottom) {
          bar = Rect.fromLTRB(
            bar.left,
            base.top + offset.dy,
            bar.right,
            bar.bottom,
          );
        }
      }
      canvas.drawRect(bar, paint);
    }
  }

  /// Where the words of each ruby cluster stand: the lower of its two texts.
  List<Rect> _baseRects(RenderParagraph paragraph) {
    final bases = <Rect>[];
    paragraph.visitChildren((cluster) {
      Rect? lowest;
      void visit(RenderObject object) {
        if (object is! RenderParagraph) return object.visitChildren(visit);
        final rect = MatrixUtils.transformRect(
          object.getTransformTo(this),
          Offset.zero & object.size,
        );
        if (lowest == null || rect.top > lowest!.top) lowest = rect;
      }

      visit(cluster);
      if (lowest case final rect?) bases.add(rect);
    });
    return bases;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final live = _position?.value;
    if (live != null) _shown = live;
    final at = _shown;
    final done =
        at == null || (_position == null && _dim.value == 0) || at >= _lastEnd;
    final caret = _caret;
    final paragraph = done && caret == null ? null : _paragraphIn(child);
    if (paragraph != null &&
        (_boxes == null || _align != paragraph.textAlign)) {
      _measure(paragraph);
    }
    // Under the layer the dimming of the letters works on.
    if (_behind case final colour? when colour.a > 0) {
      final swept = _behindSwept && paragraph != null && !done;
      if (swept) context.canvas.saveLayer(null, Paint());
      _paintBehind(context.canvas, offset, colour);
      if (swept) {
        _dimUnreached(context.canvas, offset, at, _unsung);
        context.canvas.restore();
      }
    }
    if (paragraph == null || done) {
      _painted = null;
      _word = -1;
      super.paint(context, offset);
    } else {
      _painted = _progress(at);
      _word = _position == null ? -1 : _wordAt(at);
      final word = _word < 0 || _word >= _words.length ? null : _words[_word];
      // Under the layer: neither tinted with the letters nor dimmed.
      if (word != null) _paintMark(context.canvas, offset, word, at);
      context.canvas.saveLayer(null, Paint());
      super.paint(context, offset);
      if (word == null) {
        _dimUnreached(context.canvas, offset, at, _unsung);
      } else {
        _paintMarkedWord(context.canvas, offset, at, word);
      }
      context.canvas.restore();
    }
    if (caret != null && paragraph != null) {
      _paintCaret(context.canvas, offset, caret, _position == null ? null : at);
    }
  }

  /// The rounded ground or the bar under [word].
  void _paintMark(Canvas canvas, Offset offset, _WordBox word, Duration at) {
    final mark = _mark!;
    final colour = mark.fill;
    if (colour == null) return;
    final paint = Paint()..color = colour;
    final side = _size * (word.cjk ? .04 : .11);
    for (var i = 0; i < word.boxes.length; i++) {
      final box = word.boxes[i];
      final baseline = box.top + _ascent;
      var rect = mark.underline
          ? Rect.fromLTWH(
              box.left,
              baseline + _size * .2,
              box.width,
              math.max(2, _size * .09),
            )
          : Rect.fromLTRB(
              box.left - side,
              // Readings above the words are under it too.
              _ruby.isNotEmpty ? box.top : baseline - _size * (_high ? 1 : .86),
              box.right + side,
              baseline + _size * .28,
            );
      // Typed words: only as far as they are typed.
      if (_unsung == 0) {
        final typed = [
          for (var s = 0; s < _spans.length; s++)
            if (at >= _spans[s].start)
              for (final b in _boxes![s])
                if (b.text.center.dy > box.top && b.text.center.dy < box.bottom)
                  b.text,
        ];
        if (typed.isEmpty) continue;
        final reach = typed.reduce((a, b) => a.expandToInclude(b));
        final cut = word.rtl
            ? Rect.fromLTRB(
                reach.left - side,
                rect.top,
                rect.right,
                rect.bottom,
              )
            : Rect.fromLTRB(
                rect.left,
                rect.top,
                reach.right + side,
                rect.bottom,
              );
        if (!rect.overlaps(cut)) continue;
        rect = rect.intersect(cut);
      }
      if (mark.underline) {
        canvas.drawRect(rect.shift(offset), paint);
        continue;
      }
      // Round at the two true ends of the word, not where a row breaks it.
      final round = Radius.circular(_size * .3);
      final starts = i == 0 ? round : Radius.zero;
      final ends = i == word.boxes.length - 1 ? round : Radius.zero;
      final left = word.rtl ? ends : starts;
      final right = word.rtl ? starts : ends;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          rect.shift(offset),
          topLeft: left,
          bottomLeft: left,
          topRight: right,
          bottomRight: right,
        ),
        paint,
      );
    }
  }

  /// Tints [word] and dims the text in two parts: the word at its own
  /// opacity, the rest at the line's. Within the layer of the letters.
  void _paintMarkedWord(
    Canvas canvas,
    Offset offset,
    Duration at,
    _WordBox word,
  ) {
    final mark = _mark!;
    if (mark.ink case final ink?) {
      final paint = Paint()
        ..color = ink
        ..blendMode = BlendMode.srcIn
        ..isAntiAlias = false;
      // As tall as the row: marks of some faces stand out of their box.
      for (final rect in word.ink) {
        final area = word.areas.firstWhere(
          (area) => rect.center.dy < area.bottom,
          orElse: () => word.areas.last,
        );
        canvas.drawRect(
          Rect.fromLTRB(
            rect.left,
            area.top,
            rect.right,
            area.bottom,
          ).shift(offset),
          paint,
        );
      }
    }
    final areas = [for (final area in word.areas) area.shift(offset)];
    canvas.save();
    for (final area in areas) {
      canvas.clipRect(area, clipOp: ui.ClipOp.difference, doAntiAlias: false);
    }
    _dimUnreached(canvas, offset, at, _unsung);
    canvas.restore();
    canvas.save();
    canvas.clipPath(
      areas.fold(Path(), (path, area) => path..addRect(area)),
      doAntiAlias: false,
    );
    _dimUnreached(canvas, offset, at, _unsung == 0 ? 0 : mark.unsung);
    canvas.restore();
  }

  /// Draws [caret] after the last span reached at [at]; null is the end.
  void _paintCaret(
    Canvas canvas,
    Offset offset,
    KSweepCaret caret,
    Duration? at,
  ) {
    final boxes = _boxes!;
    final reached = _reached = at == null ? boxes.length : _reachedAt(at);
    // A mark may have no box of its own.
    var after = reached - 1;
    while (after >= 0 && boxes[after].isEmpty) {
      after--;
    }
    final _SweepBox box;
    if (after >= 0) {
      box = boxes[after].last;
    } else {
      final first = boxes.where((b) => b.isNotEmpty).firstOrNull;
      if (first == null) return;
      box = first.first;
    }
    // The leading edge before the first span, the trailing one after any.
    final x = box.rtl == (after >= 0) ? box.text.left : box.text.right;
    final cell = Rect.fromLTRB(x, box.text.top, x, box.text.bottom);
    if (cell != _cell) {
      _cell = cell;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (attached) _caret?.moved(this, cell);
      });
    }
    if (caret.on.value) {
      caret.paint(
        canvas,
        cell.shift(offset),
        box.rtl ? TextDirection.rtl : TextDirection.ltr,
      );
    }
  }

  RenderParagraph? _paragraphIn(RenderObject? object) {
    if (object == null || object is RenderParagraph) {
      return object as RenderParagraph?;
    }
    RenderParagraph? found;
    object.visitChildren((child) => found ??= _paragraphIn(child));
    return found;
  }

  void _measure(RenderParagraph paragraph) {
    _align = paragraph.textAlign;
    final fontSize = paragraph.textScaler.scale(
      paragraph.text.style?.fontSize ?? kDefaultFontSize,
    );
    _soft = fontSize / 2;
    // A ruby cluster is one placeholder character in the paragraph. KRubyText
    // draws plain text for a list it rejects.
    final clusters =
        paragraph.text
            .toPlainText(includeSemanticsLabels: false)
            .contains('\uFFFC')
        ? _ruby
        : const <KRubySpan>[];
    final origin = MatrixUtils.transformPoint(
      paragraph.getTransformTo(this),
      Offset.zero,
    );
    List<ui.TextBox> select(int from, int to) => paragraph.getBoxesForSelection(
      TextSelection(baseOffset: from, extentOffset: to),
      boxHeightStyle: ui.BoxHeightStyle.max,
    );

    // Where the characters [first, last) of the text stand in the paragraph.
    List<(Rect, bool)> boxesOf(int first, int last) {
      final boxes = <(Rect, bool)>[];
      var from = first;
      while (from < last) {
        var removed = 0;
        KRubySpan? cluster;
        var to = last;
        for (final c in clusters) {
          if (c.end <= from) {
            removed += c.end - c.start - 1;
          } else {
            if (c.start <= from) {
              cluster = c;
              to = math.min(to, c.end);
            } else {
              to = math.min(to, c.start);
            }
            break;
          }
        }
        final start = (cluster?.start ?? from) - removed;
        for (final box in select(
          start,
          cluster == null ? to - removed : start + 1,
        )) {
          final rtl = box.direction == TextDirection.rtl;
          var rect = box.toRect().shift(origin);
          if (cluster != null) {
            // A time inside a cluster takes its share of the characters.
            final length = cluster.end - cluster.start;
            final a = rect.width * (from - cluster.start) / length;
            final b = rect.width * (to - cluster.start) / length;
            rect = rtl
                ? Rect.fromLTRB(
                    rect.right - b,
                    rect.top,
                    rect.right - a,
                    rect.bottom,
                  )
                : Rect.fromLTRB(
                    rect.left + a,
                    rect.top,
                    rect.left + b,
                    rect.bottom,
                  );
          }
          // A mark that draws into its neighbour's box has no width of its own.
          if (rect.width > 0) boxes.add((rect, rtl));
        }
        from = to;
      }
      return boxes;
    }

    final found = [for (final span in _spans) boxesOf(span.from, span.to)];

    final rows = <Rect>[];
    final sorted = [for (final boxes in found) ...boxes.map((b) => b.$1)]
      ..sort((a, b) => a.center.dy.compareTo(b.center.dy));
    for (final rect in sorted) {
      if (rows.isNotEmpty && rect.center.dy < rows.last.bottom) {
        rows.last = rows.last.expandToInclude(rect);
      } else {
        rows.add(rect);
      }
    }
    // Neighbouring rows share one boundary: dimming twice would double it.
    final edges = [
      if (rows.isNotEmpty) rows.first.top - fontSize,
      for (var i = 1; i < rows.length; i++)
        (rows[i - 1].bottom + rows[i].top) / 2,
      if (rows.isNotEmpty) rows.last.bottom + fontSize,
    ];
    _boxes = [
      for (final boxes in found)
        [
          for (final (rect, rtl) in boxes)
            () {
              final row = rows.indexWhere((r) => rect.center.dy < r.bottom);
              return (
                text: rect,
                area: Rect.fromLTRB(
                  // A row that fades out runs past the edges of the widget.
                  rect.left <= rows[row].left
                      ? math.min(rect.left, -fontSize)
                      : rect.left,
                  edges[row],
                  rect.right >= rows[row].right
                      ? math.max(rect.right, size.width + fontSize)
                      : rect.right,
                  edges[row + 1],
                ),
                row: row,
                rtl: rtl,
              );
            }(),
        ],
    ];
    _widths = [
      for (final boxes in found)
        boxes.fold(0.0, (sum, box) => sum + box.$1.width),
    ];
    _ascent = 0;
    final mark = _mark;
    if (mark == null || rows.isEmpty) {
      _words = const [];
      return;
    }
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    _measureLetters(paragraph, plain);
    _words = [
      for (final word in mark.words)
        _wordBox(word, plain, boxesOf, rows, edges),
    ];
  }

  void _measureLetters(RenderParagraph paragraph, String plain) {
    // The words may be set on a span inside the root, which keeps the size of
    // the theme.
    double? lettered;
    for (
      InlineSpan? span = paragraph.text;
      span is TextSpan;
      span = span.children?.firstOrNull
    ) {
      lettered = span.style?.fontSize ?? lettered;
    }
    _size = paragraph.textScaler.scale(lettered ?? kDefaultFontSize);
    _ascent =
        paragraph.getDryBaseline(
          BoxConstraints(maxWidth: paragraph.size.width),
          TextBaseline.alphabetic,
        ) ??
        paragraph.textScaler.scale(
          paragraph.text.style?.fontSize ?? kDefaultFontSize,
        );
    _high = _tall.hasMatch(plain);
  }

  KSweepPlace? place(int span, bool pill) {
    final paragraph = hasSize ? _paragraphIn(child) : null;
    if (paragraph == null || !paragraph.hasSize) return null;
    if (_boxes == null || _align != paragraph.textAlign) _measure(paragraph);
    if (span >= _boxes!.length) return null;
    // A time of marks alone has no box of its own: the letter before it has.
    var at = span;
    while (at > 0 && _boxes![at].isEmpty) {
      at--;
    }
    final boxes = _boxes![at];
    if (boxes.isEmpty) return null;
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    if (_ascent == 0) _measureLetters(paragraph, plain);
    final box = boxes.first.text;
    final baseline = box.top + _ascent;
    // Readings stand above the letters: the top of the row, for every word.
    final read = _ruby.isNotEmpty && plain.contains('\uFFFC');
    var top = read ? box.top : baseline - _size * (_high ? .93 : .705);
    if (pill && !read) {
      top = math.min(top, baseline - _size * (_high ? 1 : .86));
    }
    return (
      sweep: this,
      box: box,
      size: _size,
      baseline: baseline,
      top: top,
      high: _high,
    );
  }

  _WordBox _wordBox(
    KSweepSpan word,
    String plain,
    List<(Rect, bool)> Function(int, int) boxesOf,
    List<Rect> rows,
    List<double> edges,
  ) {
    final boxes = boxesOf(word.from, word.to);
    final merged = <Rect>[];
    for (final (rect, _) in boxes) {
      if (merged.isNotEmpty && rect.center.dy < merged.last.bottom) {
        merged.last = merged.last.expandToInclude(rect);
      } else {
        merged.add(rect);
      }
    }
    // The word as the paragraph has it: a ruby cluster is one character.
    var from = word.from;
    var to = word.to;
    for (final c in _ruby) {
      if (!plain.contains('\uFFFC')) break;
      final extra = c.end - c.start - 1;
      if (c.end <= word.from) from -= extra;
      if (c.end <= word.to) to -= extra;
    }
    from = from.clamp(0, plain.length);
    to = to.clamp(from, plain.length);
    final text = plain.substring(from, to);
    // Pictures keep their colours, so the letters between them are tinted.
    final ink = <Rect>[];
    if (_picture.hasMatch(text)) {
      var at = word.from;
      for (final grapheme in text.characters) {
        // A ruby cluster stands for all its characters.
        final length = grapheme == '\uFFFC'
            ? _ruby
                  .where((c) => c.start == at)
                  .map((c) => c.end - c.start)
                  .firstOrNull
            : null;
        final next = at + (length ?? grapheme.length);
        if (!_picture.hasMatch(grapheme)) {
          ink.addAll(boxesOf(at, next).map((box) => box.$1));
        }
        at = next;
      }
    } else {
      ink.addAll(boxes.map((box) => box.$1));
    }
    return (
      boxes: merged,
      ink: ink,
      areas: [
        for (final rect in merged)
          () {
            final row = math.max(
              0,
              rows.indexWhere((r) => rect.center.dy < r.bottom),
            );
            return Rect.fromLTRB(
              rect.left,
              edges[row],
              rect.right,
              edges[row + 1],
            );
          }(),
      ],
      rtl: boxes.isNotEmpty && boxes.first.$2,
      cjk: _cjk.hasMatch(text),
    );
  }

  /// Multiplies the opacity of everything [at] has not reached.
  void _dimUnreached(Canvas canvas, Offset offset, Duration at, double unsung) {
    final alpha = 1 + (unsung - 1) * _dim.value;
    final dimmed = Color.fromRGBO(0, 0, 0, alpha);
    Paint mask() => Paint()
      ..blendMode = BlendMode.dstIn
      ..isAntiAlias = false;
    // Per row, the stretches left to right; `true` is to be dimmed.
    final rows = <int, List<(Rect, bool)>>{};
    for (var i = 0; i < _spans.length; i++) {
      final boxes = _boxes![i];
      // How far the soft edge has come into the current box.
      var reached = _done(i, at) * (_widths[i] + _soft) - _soft;
      for (final box in boxes) {
        final row = rows[box.row] ??= [];
        final area = box.area;
        if (reached + _soft <= 0) {
          row.add((area, true));
        } else if (reached >= box.text.width) {
          row.add((area, false));
        } else {
          final sign = box.rtl ? -1 : 1;
          final lit =
              (box.rtl ? box.text.right : box.text.left) + sign * reached;
          final unlit = lit + sign * _soft;
          final left = math.min(lit, unlit).clamp(area.left, area.right);
          final right = math.max(lit, unlit).clamp(area.left, area.right);
          final edge = Rect.fromLTRB(left, area.top, right, area.bottom);
          canvas.drawRect(
            edge.shift(offset),
            mask()
              ..shader = ui.Gradient.linear(
                Offset(offset.dx + lit, 0),
                Offset(offset.dx + unlit, 0),
                [const Color(0xFF000000), dimmed],
              ),
          );
          row
            ..add((edge, false))
            ..add((
              Rect.fromLTRB(area.left, area.top, left, area.bottom),
              box.rtl,
            ))
            ..add((
              Rect.fromLTRB(right, area.top, area.right, area.bottom),
              !box.rtl,
            ));
        }
        reached -= box.text.width;
      }
    }
    // Neighbouring dimmed stretches are one shape, so overlaps and the blanks
    // between words are dimmed once.
    for (final stretches in rows.values) {
      stretches.sort((a, b) => a.$1.left.compareTo(b.$1.left));
      Rect? run;
      void flush() {
        final rect = run;
        if (rect != null) {
          canvas.drawRect(rect.shift(offset), mask()..color = dimmed);
        }
        run = null;
      }

      for (final (rect, dim) in stretches) {
        if (rect.width <= 0) continue;
        if (dim) {
          run = run?.expandToInclude(rect) ?? rect;
        } else {
          flush();
        }
      }
      flush();
    }
  }
}
