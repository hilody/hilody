import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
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
///
/// The text is measured again only for another [spans] or [ruby] list or a new
/// layout: keep one list, and do not change it in place.
class KTextSweep extends StatefulWidget {
  const KTextSweep({
    super.key,
    required this.spans,
    required this.position,
    required this.unsung,
    this.ruby = const [],
    required this.child,
  });

  final List<KSweepSpan> spans;
  final ValueListenable<Duration>? position;
  final double unsung;
  final List<KRubySpan> ruby;
  final Widget child;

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
    required this.dim,
    required this.pixelRatio,
    required super.child,
  });

  final List<KSweepSpan> spans;
  final ValueListenable<Duration>? position;
  final double unsung;
  final List<KRubySpan> ruby;
  final Animation<double> dim;
  final double pixelRatio;

  @override
  _RenderSweep createRenderObject(BuildContext context) =>
      _RenderSweep(dim)..update(this);

  @override
  void updateRenderObject(BuildContext context, _RenderSweep renderObject) =>
      renderObject.update(this);
}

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

  /// [_progress] as last painted; null when the text was drawn as it is.
  double? _painted;
  TextAlign? _align;
  double _soft = 0;

  void update(_Sweep widget) {
    if (!identical(_spans, widget.spans) || !identical(_ruby, widget.ruby)) {
      _boxes = null;
    }
    _spans = widget.spans;
    _ruby = widget.ruby;
    _unsung = widget.unsung;
    _pixelRatio = widget.pixelRatio;
    _lastEnd = _spans.fold(
      Duration.zero,
      (last, span) => span.end > last ? span.end : last,
    );
    if (_position != widget.position) {
      if (attached) _position?.removeListener(_moved);
      _position = widget.position;
      if (attached) _position?.addListener(_moved);
    }
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position?.addListener(_moved);
    _dim.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _position?.removeListener(_moved);
    _dim.removeListener(markNeedsPaint);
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
        (_progress(at) - painted).abs() < 1) {
      return;
    }
    markNeedsPaint();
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

  @override
  void paint(PaintingContext context, Offset offset) {
    final live = _position?.value;
    if (live != null) _shown = live;
    final at = _shown;
    final done =
        at == null || (_position == null && _dim.value == 0) || at >= _lastEnd;
    final paragraph = done ? null : _paragraphIn(child);
    if (paragraph == null || at == null) {
      _painted = null;
      super.paint(context, offset);
      return;
    }
    if (_boxes == null || _align != paragraph.textAlign) _measure(paragraph);
    _painted = _progress(at);
    context.canvas.saveLayer(null, Paint());
    super.paint(context, offset);
    _dimUnreached(context.canvas, offset, at);
    context.canvas.restore();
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

    final found = <List<(Rect, bool)>>[];
    for (final span in _spans) {
      final boxes = <(Rect, bool)>[];
      var from = span.from;
      while (from < span.to) {
        var removed = 0;
        KRubySpan? cluster;
        var to = span.to;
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
      found.add(boxes);
    }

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
  }

  /// Multiplies the opacity of everything [at] has not reached.
  void _dimUnreached(Canvas canvas, Offset offset, Duration at) {
    final alpha = 1 + (_unsung - 1) * _dim.value;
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
