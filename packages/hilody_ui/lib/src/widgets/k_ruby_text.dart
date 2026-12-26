import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// One phonetic annotation positioned above UTF-16 slice `[start, end)` of a
/// string rendered by [KRubyText].
class KRubySpan {
  const KRubySpan({required this.start, required this.end, required this.text});

  /// Inclusive UTF-16 start offset in the base text.
  final int start;

  /// Exclusive UTF-16 end offset in the base text.
  final int end;

  /// Phonetic annotation drawn above `[start, end)`.
  final String text;

  @override
  bool operator ==(Object other) =>
      other is KRubySpan &&
      other.start == start &&
      other.end == end &&
      other.text == text;

  @override
  int get hashCode => Object.hash(start, end, text);

  @override
  String toString() => 'KRubySpan($start..$end, $text)';
}

/// Renders [text] with inline phonetic annotations ([spans]) centered above
/// their corresponding character runs (e.g. Japanese furigana or Chinese
/// pinyin).
///
/// Each annotated cluster is laid out as an atomic inline box aligned on the
/// base text's alphabetic baseline, so surrounding unannotated text aligns on
/// the same baseline and line wrapping never separates a base cluster from its
/// ruby annotation.
class KRubyText extends StatelessWidget {
  const KRubyText(
    this.text, {
    super.key,
    this.spans = const [],
    this.style,
    this.rubyStyle,
    this.readingScale = defaultReadingScale,
    this.rubyColor,
    this.rubyGap = 0,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.maxLines,
    this.overflow,
    this.strutStyle,
    this.trailing,
  });

  /// Ratio of ruby font size to the reading line scale (`0.84 * readingScale`).
  static const double rubySizeRatio = 0.84;

  /// Default reading line scale (`0.50` of the base text size).
  static const double defaultReadingScale = 0.50;

  final String text;
  final List<KRubySpan> spans;
  final TextStyle? style;
  final TextStyle? rubyStyle;

  /// Scale of the companion reading line relative to the base text size.
  /// Ignored when [rubyStyle] is supplied explicitly.
  final double readingScale;

  /// Color of the ruby annotation when [rubyStyle] is omitted.
  final Color? rubyColor;

  /// Vertical gap in logical pixels between the ruby text and its base text.
  final double rubyGap;

  final TextAlign? textAlign;
  final TextDirection? textDirection;

  /// Explicit locale for script-specific glyph selection (e.g. `ja`, `zh`,
  /// `ko`); applied to both base text and ruby annotations. Falls back to
  /// `style?.locale` or the enclosing `DefaultTextStyle.style.locale`.
  final Locale? locale;
  final int? maxLines;
  final TextOverflow? overflow;
  final StrutStyle? strutStyle;

  /// Drawn right after [text], on its last row, in a style of its own.
  final TextSpan? trailing;

  @override
  Widget build(BuildContext context) {
    final defaultTextStyle = DefaultTextStyle.of(context);
    final mergedBase = defaultTextStyle.style.merge(style);
    final effectiveLocale = locale ?? mergedBase.locale;
    final valid = _sanitizeSpans(spans, text);
    if (valid.isEmpty && trailing == null) {
      final plainStyle = effectiveLocale == null
          ? style
          : (style ?? const TextStyle()).copyWith(locale: effectiveLocale);
      return Text(
        text,
        style: plainStyle,
        locale: effectiveLocale,
        textAlign: textAlign,
        textDirection: textDirection,
        maxLines: maxLines,
        overflow: overflow,
        strutStyle: strutStyle,
      );
    }

    final baseStyle = effectiveLocale == null
        ? mergedBase
        : mergedBase.copyWith(locale: effectiveLocale);
    final effectiveRubyStyle = _resolveRubyStyle(
      context,
      baseStyle,
      effectiveLocale,
    );

    final children = _children(valid, baseStyle, effectiveRubyStyle);

    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(style: baseStyle, children: children),
        locale: effectiveLocale,
        textAlign: textAlign ?? defaultTextStyle.textAlign,
        textDirection: textDirection,
        maxLines: maxLines,
        overflow: overflow ?? defaultTextStyle.overflow,
        strutStyle: strutStyle,
      ),
    );
  }

  /// The text laid out at [maxWidth] as [build] draws it, to know its lines
  /// and height before building it. A ruby cluster is one code unit of the
  /// painter's text (see [textOffset]). The caller disposes it.
  ///
  /// shortcut: the web-only text spacing overrides of [MediaQuery] are not
  /// applied; add them if a platform of the app ever sets them.
  TextPainter painter(BuildContext context, {required double maxWidth}) {
    final defaults = DefaultTextStyle.of(context);
    final mergedBase = defaults.style.merge(style);
    final effectiveLocale = locale ?? mergedBase.locale;
    final valid = _sanitizeSpans(spans, text);
    final scaler = MediaQuery.textScalerOf(context);
    final align = textAlign ?? defaults.textAlign;
    if (valid.isEmpty && trailing == null) {
      return _layOut(
        context,
        TextSpan(
          style: _textStyle(
            context,
            effectiveLocale == null
                ? style
                : (style ?? const TextStyle()).copyWith(
                    locale: effectiveLocale,
                  ),
          ),
          text: text,
          locale: effectiveLocale,
        ),
        maxWidth: maxWidth,
        scaler: scaler,
        align: align,
        direction: textDirection,
        locale: effectiveLocale,
        maxLines: maxLines,
        overflow: overflow,
        strutStyle: strutStyle,
      );
    }
    final baseStyle = effectiveLocale == null
        ? mergedBase
        : mergedBase.copyWith(locale: effectiveLocale);
    final ruby = _resolveRubyStyle(context, baseStyle, effectiveLocale);
    final root = _textStyle(context, null);
    // What [WidgetSpan] does: the cluster is laid out unscaled and then
    // scaled as a whole by the factor of its font size.
    final size = baseStyle.fontSize ?? root.fontSize ?? kDefaultFontSize;
    final factor = size == 0 ? 0.0 : scaler.scale(size) / size;
    return _layOut(
      context,
      TextSpan(
        style: root,
        children: [
          TextSpan(
            style: baseStyle,
            children: _children(valid, baseStyle, ruby),
          ),
        ],
      ),
      placeholders: [
        for (final span in valid)
          _clusterSize(
            context,
            text.substring(span.start, span.end),
            span.text,
            baseStyle,
            ruby,
            maxWidth: maxWidth / factor,
            factor: factor,
          ),
      ],
      maxWidth: maxWidth,
      scaler: scaler,
      align: align,
      direction: textDirection,
      locale: effectiveLocale,
      maxLines: maxLines,
      overflow: overflow ?? defaults.overflow,
      strutStyle: strutStyle,
    );
  }

  /// The offset in [text] of the offset [painted] of a [painter]'s text.
  int textOffset(int painted) {
    var folded = 0;
    for (final span in _sanitizeSpans(spans, text)) {
      if (painted <= span.start - folded) break;
      folded += span.end - span.start - 1;
    }
    return painted + folded;
  }

  List<InlineSpan> _children(
    List<KRubySpan> valid,
    TextStyle baseStyle,
    TextStyle ruby,
  ) {
    final children = <InlineSpan>[];
    var cursor = 0;
    for (final span in valid) {
      if (span.start > cursor) {
        children.add(TextSpan(text: text.substring(cursor, span.start)));
      }
      children.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: _RubyCluster(
            base: text.substring(span.start, span.end),
            ruby: span.text,
            baseStyle: baseStyle,
            rubyStyle: ruby,
            gap: rubyGap,
          ),
        ),
      );
      cursor = span.end;
    }
    if (cursor < text.length) {
      children.add(TextSpan(text: text.substring(cursor)));
    }
    if (trailing != null) children.add(trailing!);
    return children;
  }

  /// The size [_RenderRubyCluster] takes, scaled as its line shows it.
  PlaceholderDimensions _clusterSize(
    BuildContext context,
    String base,
    String ruby,
    TextStyle baseStyle,
    TextStyle rubyStyle, {
    required double maxWidth,
    required double factor,
  }) {
    TextPainter measure(String data, TextStyle style) => _layOut(
      context,
      TextSpan(
        style: _textStyle(context, style),
        text: data,
        locale: style.locale,
      ),
      maxWidth: maxWidth,
      scaler: TextScaler.noScaling,
      align: TextAlign.center,
      locale: style.locale,
    );
    final above = measure(ruby, rubyStyle);
    final below = measure(base, baseStyle);
    final top = above.height + rubyGap;
    final result = PlaceholderDimensions(
      size:
          Size(
            math.min(math.max(above.width, below.width), maxWidth),
            top + below.height,
          ) *
          factor,
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      baselineOffset:
          (top +
              below.computeDistanceToActualBaseline(TextBaseline.alphabetic)) *
          factor,
    );
    above.dispose();
    below.dispose();
    return result;
  }

  TextStyle _resolveRubyStyle(
    BuildContext context,
    TextStyle baseStyle,
    Locale? effectiveLocale,
  ) {
    if (rubyStyle != null) {
      return effectiveLocale != null && rubyStyle!.locale == null
          ? rubyStyle!.copyWith(locale: effectiveLocale)
          : rubyStyle!;
    }
    final baseFontSize =
        baseStyle.fontSize ?? Theme.of(context).textTheme.bodyLarge?.fontSize;
    final rubyFontSize = baseFontSize == null
        ? null
        : baseFontSize * readingScale * rubySizeRatio;
    return baseStyle.copyWith(
      fontSize: rubyFontSize,
      fontWeight: FontWeight.w500,
      height: 1.0,
      letterSpacing: 0,
      color: rubyColor ?? baseStyle.color,
      // A ground behind the words is not one behind their readings.
      backgroundColor: Colors.transparent,
    );
  }
}

/// The style [Text] gives its root span.
TextStyle _textStyle(BuildContext context, TextStyle? style) {
  var effective = style == null || style.inherit
      ? DefaultTextStyle.of(context).style.merge(style)
      : style;
  if (MediaQuery.boldTextOf(context)) {
    effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
  }
  return effective;
}

/// A painter laid out as [Text] and [RenderParagraph] lay out [span].
TextPainter _layOut(
  BuildContext context,
  InlineSpan span, {
  required double maxWidth,
  required TextScaler scaler,
  TextAlign? align,
  TextDirection? direction,
  Locale? locale,
  int? maxLines,
  TextOverflow? overflow,
  StrutStyle? strutStyle,
  List<PlaceholderDimensions>? placeholders,
}) {
  final defaults = DefaultTextStyle.of(context);
  final cut =
      (overflow ?? span.style?.overflow ?? defaults.overflow) ==
      TextOverflow.ellipsis;
  final painter = TextPainter(
    text: span,
    textAlign: align ?? defaults.textAlign ?? TextAlign.start,
    textDirection: direction ?? Directionality.of(context),
    textScaler: scaler,
    maxLines: maxLines ?? defaults.maxLines,
    ellipsis: cut ? '\u2026' : null,
    locale: locale ?? Localizations.maybeLocaleOf(context),
    strutStyle: strutStyle,
    textWidthBasis: defaults.textWidthBasis,
    textHeightBehavior:
        defaults.textHeightBehavior ??
        DefaultTextHeightBehavior.maybeOf(context),
  );
  if (placeholders != null) painter.setPlaceholderDimensions(placeholders);
  return painter
    ..layout(maxWidth: defaults.softWrap || cut ? maxWidth : double.infinity);
}

bool _isUtf16Boundary(String text, int offset) {
  if (offset < 0 || offset > text.length) return false;
  if (offset == 0 || offset == text.length) return true;
  final prev = text.codeUnitAt(offset - 1);
  final curr = text.codeUnitAt(offset);
  return !(prev >= 0xD800 &&
      prev <= 0xDBFF &&
      curr >= 0xDC00 &&
      curr <= 0xDFFF);
}

List<KRubySpan> _sanitizeSpans(List<KRubySpan> spans, String text) {
  if (spans.isEmpty) return const [];
  var prevEnd = 0;
  for (final span in spans) {
    if (span.start < prevEnd ||
        span.end <= span.start ||
        span.end > text.length ||
        span.text.trim().isEmpty ||
        !_isUtf16Boundary(text, span.start) ||
        !_isUtf16Boundary(text, span.end)) {
      return const [];
    }
    prevEnd = span.end;
  }
  return spans;
}

enum _RubySlot { ruby, base }

class _RubyCluster
    extends SlottedMultiChildRenderObjectWidget<_RubySlot, RenderBox> {
  const _RubyCluster({
    required this.base,
    required this.ruby,
    required this.baseStyle,
    required this.rubyStyle,
    required this.gap,
  });

  final String base;
  final String ruby;
  final TextStyle baseStyle;
  final TextStyle rubyStyle;
  final double gap;

  @override
  Iterable<_RubySlot> get slots => _RubySlot.values;

  @override
  Widget? childForSlot(_RubySlot slot) => switch (slot) {
    // WidgetSpan already wraps its child in Flutter's auto-scaling inline box,
    // so both inner Texts disable MediaQuery text scaling to avoid scaling
    // twice (scale^2).
    _RubySlot.ruby => SelectionContainer.disabled(
      child: Text(
        ruby,
        style: rubyStyle,
        locale: rubyStyle.locale,
        textAlign: TextAlign.center,
        textScaler: TextScaler.noScaling,
      ),
    ),
    _RubySlot.base => Text(
      base,
      style: baseStyle,
      locale: baseStyle.locale,
      textAlign: TextAlign.center,
      textScaler: TextScaler.noScaling,
    ),
  };

  @override
  _RenderRubyCluster createRenderObject(BuildContext context) =>
      _RenderRubyCluster(gap);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderRubyCluster renderObject,
  ) {
    renderObject.gap = gap;
  }
}

class _RenderRubyCluster extends RenderBox
    with SlottedContainerRenderObjectMixin<_RubySlot, RenderBox> {
  _RenderRubyCluster(this._gap);

  double _gap;
  double get gap => _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  RenderBox? get _ruby => childForSlot(_RubySlot.ruby);
  RenderBox? get _base => childForSlot(_RubySlot.base);

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
    _ruby?.getMinIntrinsicWidth(height) ?? 0,
    _base?.getMinIntrinsicWidth(height) ?? 0,
  );

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(
    _ruby?.getMaxIntrinsicWidth(height) ?? 0,
    _base?.getMaxIntrinsicWidth(height) ?? 0,
  );

  @override
  double computeMinIntrinsicHeight(double width) =>
      (_ruby?.getMinIntrinsicHeight(width) ?? 0) +
      _gap +
      (_base?.getMinIntrinsicHeight(width) ?? 0);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      (_ruby?.getMaxIntrinsicHeight(width) ?? 0) +
      _gap +
      (_base?.getMaxIntrinsicHeight(width) ?? 0);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    final rubySize = _ruby?.getDryLayout(childConstraints) ?? Size.zero;
    final baseSize = _base?.getDryLayout(childConstraints) ?? Size.zero;
    return constraints.constrain(
      Size(
        math.max(rubySize.width, baseSize.width),
        rubySize.height + _gap + baseSize.height,
      ),
    );
  }

  @override
  double? computeDryBaseline(
    covariant BoxConstraints constraints,
    TextBaseline baseline,
  ) {
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    final rubyHeight = _ruby?.getDryLayout(childConstraints).height ?? 0;
    final base = _base;
    if (base == null) return null;
    final baseLine = base.getDryBaseline(childConstraints, baseline);
    return baseLine == null ? null : rubyHeight + _gap + baseLine;
  }

  @override
  void performLayout() {
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    var rubySize = Size.zero;
    final ruby = _ruby;
    if (ruby != null) {
      ruby.layout(childConstraints, parentUsesSize: true);
      rubySize = ruby.size;
    }
    var baseSize = Size.zero;
    final base = _base;
    if (base != null) {
      base.layout(childConstraints, parentUsesSize: true);
      baseSize = base.size;
    }
    final width = math.max(rubySize.width, baseSize.width);
    final height = rubySize.height + _gap + baseSize.height;
    size = constraints.constrain(Size(width, height));

    if (ruby != null) {
      (ruby.parentData! as BoxParentData).offset = Offset(
        (size.width - rubySize.width) / 2,
        0,
      );
    }
    if (base != null) {
      (base.parentData! as BoxParentData).offset = Offset(
        (size.width - baseSize.width) / 2,
        rubySize.height + _gap,
      );
    }
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final rubyHeight = _ruby?.size.height ?? 0;
    final base = _base;
    if (base == null) return null;
    final baseLine = base.getDistanceToActualBaseline(baseline);
    return baseLine == null ? null : rubyHeight + _gap + baseLine;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      final data = child.parentData! as BoxParentData;
      context.paintChild(child, offset + data.offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children) {
      final data = child.parentData! as BoxParentData;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }
}
