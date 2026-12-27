import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_icon_button.dart';
import 'k_seek_style_card.dart';
import 'k_seek_style_card_strip.dart';
import 'preview_card.dart';

/// Width of a tall card, and of one at 200 % text.
const double _tallWidth = 178;
const double _tallWidthBig = 280;

const double _gap = KSpace.x3;
const double _side = KSpace.x4;

/// A tile cut at an edge comes in whole with this much of its neighbour.
const double _peek = 36;

/// Outer width of the phone screen where a sideways swipe belongs to the
/// system's back gesture.
const double _edge = 24;

const double _arrowSize = 40;

/// A row with more places than this builds them as they come near.
const int _lazyFrom = 24;

/// Width of a 5:2 tile in a row [width] wide: always a part of one more tile
/// shows.
double previewStripTileWidth(
  double width, {
  required bool desktop,
  required double textScale,
}) {
  final min =
      (desktop ? 160.0 : 140.0) *
      (textScale >= KPreviewCardGroup.stackTextScale ? 1.6 : 1);
  final room = width - _side;
  double tile(double shown) => (room - shown.floor() * _gap) / shown;
  final shown = const [
    5.25,
    4.25,
    3.25,
    2.25,
    1.5,
  ].firstWhere((v) => tile(v) >= min, orElse: () => 1.25);
  return math.max(0, tile(shown).floorToDouble());
}

/// A single choice made by how it looks, as one row that scrolls sideways,
/// in one frame with [below] (what the choice is and its own settings).
///
/// 5:2 tiles by default (built only near the screen once there are dozens);
/// [tall] keeps the full picture cards of the options. The mark sits under each. The row opens at
/// the chosen one and never reorders. Keyboard: one Tab stop, left / right
/// choose (an unreadable card only takes focus), Home / End. Screen reader: a
/// group named [label], each card saying its place ([positionLabel]).
class KPreviewStrip<T> extends StatefulWidget {
  const KPreviewStrip({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    required this.label,
    required this.positionLabel,
    required this.scrollBackLabel,
    required this.scrollForwardLabel,
    this.tall = false,
    this.loading = false,
    this.addAction,
    this.below = const [],
  });

  final List<KPreviewOption<T>> options;
  final T? selected;
  final ValueChanged<T> onChanged;

  /// Spoken name of the group.
  final String label;

  /// "{title}, {index} of {count}" ([index] from 1).
  final String Function(String title, int index, int count) positionLabel;

  /// Names of the desktop arrow buttons.
  final String scrollBackLabel;
  final String scrollForwardLabel;

  final bool tall;

  /// Two placeholder tiles stand where more options will be.
  final bool loading;

  /// A trailing dashed "Add" tile (5:2 rows only).
  final KPreviewAddAction? addAction;

  /// Rows under the strip, inside the frame.
  final List<Widget> below;

  @override
  State<KPreviewStrip<T>> createState() => _KPreviewStripState<T>();
}

class _KPreviewStripState<T> extends State<KPreviewStrip<T>> {
  final Map<T, FocusNode> _nodes = {};
  ScrollController? _scroll;
  double _width = 0;
  double _tile = 0;

  /// The row has been put at the chosen card.
  bool _centred = false;

  /// The choice changed: bring its card into view after this frame.
  bool _reveal = false;

  bool _canBack = false;
  bool _canForward = false;

  double get _extent => _tile + _gap;

  int get _selected =>
      widget.options.indexWhere((o) => o.value == widget.selected);

  FocusNode _node(T value) => _nodes[value] ??= FocusNode();

  @override
  void didUpdateWidget(KPreviewStrip<T> old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal = true;
    final values = {for (final o in widget.options) o.value};
    for (final value in _nodes.keys.toList()) {
      if (values.contains(value)) continue;
      final node = _nodes.remove(value)!;
      // Its card still holds it until this frame is built.
      WidgetsBinding.instance.addPostFrameCallback((_) => node.dispose());
    }
  }

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _scroll?.dispose();
    super.dispose();
  }

  double _clamp(double offset) {
    final max = 2 * _side + _count * _extent - _gap - _width;
    return offset.clamp(0, math.max(0, max));
  }

  double _centreOf(int i) =>
      _clamp(_side + i * _extent + _tile / 2 - _width / 2);

  void _go(double offset, {bool jump = false}) {
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return;
    if (jump || MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(offset);
    } else {
      unawaited(
        scroll.animateTo(
          offset,
          duration: KMotion.fast,
          curve: KMotion.emphasized,
        ),
      );
    }
  }

  /// Brings the card at [i] whole into view.
  void _show(int i, {bool jump = false}) {
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return;
    final left = _side + i * _extent - _peek;
    final right = _side + i * _extent + _tile + _peek;
    if (left < scroll.offset) {
      _go(_clamp(left), jump: jump);
    } else if (right > scroll.offset + _width) {
      _go(_clamp(right - _width), jump: jump);
    }
  }

  void _afterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final i = _selected;
      if (i >= 0 && !_centred) {
        _centred = true;
        _reveal = false;
        _go(_centreOf(i), jump: true);
      } else if (i >= 0 && _reveal) {
        _reveal = false;
        _show(i);
      }
      _updateArrows();
    });
  }

  void _updateArrows() {
    final scroll = _scroll;
    if (!mounted || scroll == null || !scroll.hasClients) return;
    final at = scroll.position;
    final back = at.pixels > 4;
    final forward = at.pixels < at.maxScrollExtent - 4;
    if (back == _canBack && forward == _canForward) return;
    setState(() {
      _canBack = back;
      _canForward = forward;
    });
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || isKeyChord()) return KeyEventResult.ignored;
    final options = widget.options;
    final focused = options.indexWhere(
      (o) => _nodes[o.value]?.hasPrimaryFocus ?? false,
    );
    if (focused < 0) return KeyEventResult.ignored;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final next = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowRight => focused + (rtl ? -1 : 1),
      LogicalKeyboardKey.arrowLeft => focused + (rtl ? 1 : -1),
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => options.length - 1,
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    if (next < 0 || next >= options.length || next == focused) {
      return KeyEventResult.handled;
    }
    _show(next, jump: true);
    final option = options[next];
    // A card not built yet takes the focus when it is.
    _node(option.value).requestFocus();
    setState(() {});
    if (!option.unreadable && option.value != widget.selected) {
      widget.onChanged(option.value);
    }
    return KeyEventResult.handled;
  }

  Widget _card(int i, int stop) {
    final option = widget.options[i];
    final selected = option.value == widget.selected;
    final node = _node(option.value)..skipTraversal = i != stop;
    return KSeekStyleCard(
      look: widget.tall
          ? KSeekStyleCardLook.markBelow
          : KSeekStyleCardLook.tile,
      preview: option.preview,
      title: option.title,
      semanticLabel: widget.positionLabel(
        option.title,
        i + 1,
        widget.options.length,
      ),
      status: option.status,
      caption: option.caption,
      customisable: option.customisable,
      fullPicture: option.fullPicture,
      enabled: option.enabled,
      focusNode: node,
      selected: selected,
      fallback: option.fallback,
      fallbackLabel: option.fallbackLabel,
      selectedHint: option.selectedHint,
      unreadable: option.unreadable,
      onTap: () => option.unreadable
          ? option.onReselect?.call()
          : selected && option.onReselect != null
          ? option.onReselect!()
          : widget.onChanged(option.value),
      onLongPress: option.onLongPress,
    );
  }

  Widget _placeholder(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget box(double? width, double height) => SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: KRadius.sm),
      ),
    );
    return ExcludeSemantics(
      child: Column(
        children: [
          box(_tile, _tile / seekStyleTileAspect),
          const SizedBox(height: KSpace.x3),
          box(_tile * 0.6, KSpace.x3),
        ],
      ),
    );
  }

  /// Every place of the row: the cards, then "Add" or the placeholders.
  int get _count =>
      widget.options.length +
      (widget.addAction != null ? 1 : 0) +
      (widget.loading ? 2 : 0);

  Widget _place(BuildContext context, int i, int stop) {
    final add = widget.addAction;
    if (i < widget.options.length) return _card(i, stop);
    if (widget.loading) return _placeholder(context);
    return SeekStyleAddTile(
      label: add!.label,
      semanticLabel: add.semanticLabel,
      onTap: add.onTap,
    );
  }

  Widget _built(BuildContext context, int stop) => SingleChildScrollView(
    controller: _scroll,
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: _side, vertical: KSpace.x1),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: _gap,
      children: [
        for (var i = 0; i < _count; i++)
          SizedBox(width: _tile, child: _place(context, i, stop)),
      ],
    ),
  );

  /// Dozens of tiles: only those near the screen are built. A tile has one
  /// fixed height, so the row can be told it.
  Widget _lazy(BuildContext context, int stop) => SizedBox(
    height:
        _tile / seekStyleTileAspect +
        seekStyleTileBelow(context) +
        2 * KSpace.x1,
    child: ListView.builder(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        _side,
        KSpace.x1,
        _side - _gap,
        KSpace.x1,
      ),
      itemExtent: _extent,
      itemCount: _count,
      // The Tab stop stays built while the row is scrolled away from it.
      itemBuilder: (context, i) => _KeepAlive(
        keep: i == stop,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: _gap),
          child: _place(context, i, stop),
        ),
      ),
    ),
  );

  Widget _arrow(BuildContext context, {required bool forward}) {
    final step =
        math.max(1, (_width / _extent).floor()) * _extent * (forward ? 1 : -1);
    return PositionedDirectional(
      start: forward ? null : KSpace.x1,
      end: forward ? KSpace.x1 : null,
      top: KSpace.x1 + _tile / seekStyleTileAspect / 2 - _arrowSize / 2,
      // Not a Tab stop: the row's own keys move through it.
      child: ExcludeFocus(
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          shape: const CircleBorder(),
          elevation: 1,
          child: KIconButton(
            shape: KIconButtonShape.circle,
            icon: forward ? KIcons.chevronRight : KIcons.chevronLeft,
            tooltip: forward
                ? widget.scrollForwardLabel
                : widget.scrollBackLabel,
            onPressed: () => _go(_clamp(_scroll!.offset + step)),
          ),
        ),
      ),
    );
  }

  /// Swallows sideways drags that start at a screen edge; taps go through.
  Widget _edgeZone({required bool left}) => Positioned(
    left: left ? 0 : null,
    right: left ? null : 0,
    top: 0,
    bottom: 0,
    width: _edge,
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onHorizontalDragStart: (_) {},
    ),
  );

  Widget _row(BuildContext context, double width) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final tile = widget.tall
        ? math.min(
            scale >= KPreviewCardGroup.stackTextScale
                ? _tallWidthBig
                : _tallWidth,
            math.max(0.0, width - 2 * _side),
          )
        : previewStripTileWidth(width, desktop: desktop, textScale: scale);
    if (width != _width || tile != _tile) {
      _width = width;
      _tile = tile;
      _centred = false;
    }
    final i = _selected;
    _scroll ??= ScrollController(initialScrollOffset: i < 0 ? 0 : _centreOf(i));
    _afterLayout();
    final focused = widget.options.indexWhere(
      (o) => _nodes[o.value]?.hasPrimaryFocus ?? false,
    );
    final stop = focused >= 0 ? focused : math.max(0, i);
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            _afterArrows();
            return false;
          },
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (_) {
              _updateArrows();
              return false;
            },
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                scrollbars: false,
                dragDevices: PointerDeviceKind.values.toSet(),
              ),
              child: !widget.tall && _count > _lazyFrom
                  ? _lazy(context, stop)
                  : _built(context, stop),
            ),
          ),
        ),
        if (!desktop) ...[_edgeZone(left: true), _edgeZone(left: false)],
        if (desktop && !widget.tall && _canBack)
          _arrow(context, forward: false),
        if (desktop && !widget.tall && _canForward)
          _arrow(context, forward: true),
      ],
    );
  }

  // Metrics arrive during layout: update after the frame.
  void _afterArrows() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateArrows());

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    shape: KShape.of(KRadius.lg),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.only(top: KSpace.x2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            explicitChildNodes: true,
            label: widget.label,
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _onKey,
              child: LayoutBuilder(
                builder: (context, c) => _row(context, c.maxWidth),
              ),
            ),
          ),
          ...widget.below,
          const SizedBox(height: KSpace.x2),
        ],
      ),
    ),
  );
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.keep, required this.child});

  final bool keep;
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keep;

  @override
  void didUpdateWidget(_KeepAlive old) {
    super.didUpdateWidget(old);
    if (old.keep != widget.keep) updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
