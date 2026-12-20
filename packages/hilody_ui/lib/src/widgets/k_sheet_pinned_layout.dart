import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Lays out a sheet body with a pinned [header] above [pinnedBuilder], and
/// folds [header] into a single [CustomScrollView] with
/// [unpinnedSliversBuilder] when the available height is too short (such as
/// landscape phones with the keyboard open) so nothing overflows and every
/// control stays reachable.
///
/// [header] is kept under a stable [GlobalKey] so crossing the height threshold
/// (e.g. when the software keyboard opens) preserves stateful controls such as
/// search text fields and their focus. The [ScrollController] handed to
/// [pinnedBuilder] and the internal [CustomScrollView] controller transfer
/// their scroll offset across threshold crossings so the user keeps their place
/// in the list.
class KSheetPinnedLayout extends StatefulWidget {
  const KSheetPinnedLayout({
    super.key,
    required this.header,
    required this.pinnedBuilder,
    required this.unpinnedSliversBuilder,
    this.minBodyHeight = 84,
  });

  final Widget header;

  /// Builds the body below [header] when pinned; attach the supplied
  /// [ScrollController] to the list so scroll position survives layout flips.
  final Widget Function(BuildContext context, ScrollController controller)
  pinnedBuilder;

  /// Builds the slivers below [header] only when the layout switches to its
  /// unpinned [CustomScrollView] form.
  final List<Widget> Function(BuildContext context) unpinnedSliversBuilder;

  /// Minimum height (at 100 % text scale) reserved for the scrollable body
  /// below [header] (at least one result row plus list padding). The pin
  /// threshold is `measuredHeaderHeight + minBodyHeight * textScale`.
  final double minBodyHeight;

  @override
  State<KSheetPinnedLayout> createState() => _KSheetPinnedLayoutState();
}

class _KSheetPinnedLayoutState extends State<KSheetPinnedLayout> {
  final GlobalKey _headerKey = GlobalKey();
  ScrollController _pinnedController = ScrollController();
  ScrollController _unpinnedController = ScrollController();
  bool? _lastPinned;
  double _lastHeaderHeight = 0;
  double? _measuredHeaderHeight;
  bool _headerResyncScheduled = false;

  @override
  void dispose() {
    _pinnedController.dispose();
    _unpinnedController.dispose();
    super.dispose();
  }

  void _onHeaderHeight(double height) {
    final prev = _measuredHeaderHeight;
    _measuredHeaderHeight = height;
    _lastHeaderHeight = height;
    if (prev == null || (prev - height).abs() > 1.0) {
      if (_headerResyncScheduled) return;
      _headerResyncScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _headerResyncScheduled = false;
        if (mounted) setState(() {});
      });
    }
  }

  void _disposeController(ScrollController controller) {
    if (!controller.hasClients) {
      controller.dispose();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    }
  }

  double _currentHeaderHeight() {
    final box = _headerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      _lastHeaderHeight = box.size.height;
    }
    return _lastHeaderHeight;
  }

  double _transferOffset({
    required bool toPinned,
    required double newViewportHeight,
    required double headerHeight,
  }) {
    final from = toPinned ? _unpinnedController : _pinnedController;
    if (!from.hasClients) return 0;
    final pos = from.position;
    if (!pos.hasContentDimensions || !pos.hasViewportDimension) return 0;
    final oldOffset = pos.pixels;
    final atBottom = oldOffset >= pos.maxScrollExtent - 1.0;
    if (toPinned) {
      final listOffset = oldOffset - headerHeight;
      if (listOffset <= 0) return 0;
      final newListViewport = math.max(0.0, newViewportHeight - headerHeight);
      final delta = pos.viewportDimension - newListViewport;
      return math.max(0.0, listOffset + (atBottom ? delta : delta * 0.5));
    }
    if (oldOffset <= 0) return 0;
    final delta = pos.viewportDimension - newViewportHeight;
    final adjusted = math.max(
      0.0,
      oldOffset + (atBottom ? delta : delta * 0.5),
    );
    return adjusted + headerHeight;
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.5);
    // Use the real measured header height once laid out; before frame 0, fall
    // back to a mobile sheet header + search bar estimate so short viewports
    // start unpinned without a first-frame overflow.
    final headerEstimate =
        _measuredHeaderHeight ?? (170.0 * (1.0 + (scale - 1.0) * 0.35));
    final threshold = headerEstimate + widget.minBodyHeight * scale;
    final keyedHeader = KeyedSubtree(
      key: _headerKey,
      child: _HeaderHeightProbe(
        onHeight: _onHeaderHeight,
        child: widget.header,
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final pinned =
            !constraints.hasBoundedHeight || constraints.maxHeight >= threshold;
        if (_lastPinned != null && _lastPinned != pinned) {
          final headerHeight = _currentHeaderHeight();
          final newViewportHeight = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : 0.0;
          final target = _transferOffset(
            toPinned: pinned,
            newViewportHeight: newViewportHeight,
            headerHeight: headerHeight,
          );
          if (pinned) {
            _disposeController(_pinnedController);
            _pinnedController = ScrollController(initialScrollOffset: target);
          } else {
            _disposeController(_unpinnedController);
            _unpinnedController = ScrollController(initialScrollOffset: target);
          }
        }
        _lastPinned = pinned;
        if (pinned) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              keyedHeader,
              Expanded(child: widget.pinnedBuilder(context, _pinnedController)),
            ],
          );
        }
        return CustomScrollView(
          controller: _unpinnedController,
          slivers: [
            SliverToBoxAdapter(child: keyedHeader),
            ...widget.unpinnedSliversBuilder(context),
          ],
        );
      },
    );
  }
}

class _HeaderHeightProbe extends SingleChildRenderObjectWidget {
  const _HeaderHeightProbe({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHeaderHeightProbe(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHeaderHeightProbe renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _RenderHeaderHeightProbe extends RenderProxyBox {
  _RenderHeaderHeightProbe(this.onHeight);

  ValueChanged<double> onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (_last != h) {
      _last = h;
      onHeight(h);
    }
  }
}
