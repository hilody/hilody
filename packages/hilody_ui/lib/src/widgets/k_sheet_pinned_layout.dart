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
    this.dataVersion,
  });

  /// Change this when the data is replaced, even if its extent stays the same.
  final Object? dataVersion;

  final Widget header;

  /// Builds the body below [header] when pinned; attach the supplied
  /// [ScrollController] to the list so scroll position survives layout flips.
  final Widget Function(BuildContext context, ScrollController controller)
  pinnedBuilder;

  /// Builds the slivers below [header] only when the layout switches to its
  /// unpinned [CustomScrollView] form.
  final List<Widget> Function(BuildContext context) unpinnedSliversBuilder;

  /// Minimum height (at 100 % text scale) reserved for the scrollable body
  /// viewport below [header]. The pin threshold is
  /// `measuredHeaderHeight + minBodyHeight * textScale` (at 200 % portrait with
  /// the keyboard open, the sheet stays pinned with the first row partially
  /// visible).
  final double minBodyHeight;

  @override
  State<KSheetPinnedLayout> createState() => _KSheetPinnedLayoutState();
}

class _KSheetPinnedLayoutState extends State<KSheetPinnedLayout> {
  final GlobalKey _headerKey = GlobalKey();
  late ScrollController _pinnedController = _OneShotScrollController(
    onFreshAttach: _resetBottomAnchor,
    isAnchoredAtBottom: () => _anchoredAtBottom,
  );
  late ScrollController _unpinnedController = _OneShotScrollController(
    onFreshAttach: _resetBottomAnchor,
    isAnchoredAtBottom: () => _anchoredAtBottom,
  );
  bool? _lastPinned;
  bool _anchoredAtBottom = false;
  double _lastHeaderHeight = 0;
  double? _measuredHeaderHeight;
  bool _headerResyncScheduled = false;

  @override
  void didUpdateWidget(KSheetPinnedLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dataVersion != widget.dataVersion) _resetBottomAnchor();
  }

  void _resetBottomAnchor() {
    _anchoredAtBottom = false;
  }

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

  bool _onScrollMetricsNotification(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false;
    final metrics = notification.metrics;
    if (metrics.hasContentDimensions && metrics.maxScrollExtent <= 0) {
      _anchoredAtBottom = false;
    }
    return false;
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollUpdateNotification ||
        notification is ScrollEndNotification) {
      final metrics = notification.metrics;
      if (metrics.hasContentDimensions) {
        _anchoredAtBottom =
            metrics.maxScrollExtent > 0 &&
            metrics.pixels >= metrics.maxScrollExtent - 1.0;
      }
    }
    return false;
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
    // Equal-length replacement data can leave the old pixels exactly at
    // the end. Only a scroll may restore the anchor after a version change.
    if (toPinned) {
      if (_anchoredAtBottom) {
        return math.max(
          0.0,
          pos.maxScrollExtent + pos.viewportDimension - newViewportHeight,
        );
      }
      final listOffset = oldOffset - headerHeight;
      if (listOffset <= 0) return 0;
      final newListViewport = math.max(0.0, newViewportHeight - headerHeight);
      final delta = pos.viewportDimension - newListViewport;
      return math.max(0.0, listOffset + delta * 0.5);
    }
    if (_anchoredAtBottom) {
      return math.max(
        0.0,
        pos.maxScrollExtent +
            pos.viewportDimension -
            newViewportHeight +
            headerHeight,
      );
    }
    if (oldOffset <= 0) return 0;
    final delta = pos.viewportDimension - newViewportHeight;
    final adjusted = math.max(0.0, oldOffset + delta * 0.5);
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
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onScrollMetricsNotification,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pinned =
                !constraints.hasBoundedHeight ||
                constraints.maxHeight >= threshold;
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
                _pinnedController = _OneShotScrollController(
                  initialScrollOffset: target,
                  onFreshAttach: _resetBottomAnchor,
                  isAnchoredAtBottom: () => _anchoredAtBottom,
                );
              } else {
                _disposeController(_unpinnedController);
                _unpinnedController = _OneShotScrollController(
                  initialScrollOffset: target,
                  onFreshAttach: _resetBottomAnchor,
                  isAnchoredAtBottom: () => _anchoredAtBottom,
                );
              }
            }
            _lastPinned = pinned;
            if (pinned) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  keyedHeader,
                  Expanded(
                    child: widget.pinnedBuilder(context, _pinnedController),
                  ),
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
        ),
      ),
    );
  }
}

/// Applies its [initialScrollOffset] only to the first [ScrollPosition] that
/// attaches, so remounting a list (e.g. results -> empty -> new results) starts
/// at the top instead of reapplying an earlier threshold-transfer offset, and
/// notifies [onFreshAttach] so any bottom anchor scoped to the previous list is
/// cleared.
class _OneShotScrollController extends ScrollController {
  _OneShotScrollController({
    double initialScrollOffset = 0,
    this.onFreshAttach,
    required this.isAnchoredAtBottom,
  }) : _pendingOffset = initialScrollOffset,
       super(keepScrollOffset: false);

  double? _pendingOffset;
  final VoidCallback? onFreshAttach;
  final bool Function() isAnchoredAtBottom;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    final pending = _pendingOffset;
    _pendingOffset = null;
    if (pending == null) onFreshAttach?.call();
    return _AnchoredScrollPosition(
      physics: physics,
      context: context,
      initialPixels: pending ?? 0.0,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
      isAnchoredAtBottom: isAnchoredAtBottom,
      onDataChanged: onFreshAttach,
    );
  }
}

class _AnchoredScrollPosition extends ScrollPositionWithSingleContext {
  _AnchoredScrollPosition({
    required super.physics,
    required super.context,
    required this.onDataChanged,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
    required this.isAnchoredAtBottom,
  });

  final bool Function() isAnchoredAtBottom;
  final VoidCallback? onDataChanged;
  double? _contentExtent;
  bool _viewportChanged = false;

  @override
  bool applyViewportDimension(double viewportDimension) {
    final prev = hasViewportDimension ? this.viewportDimension : null;
    final accepted = super.applyViewportDimension(viewportDimension);
    if (prev != null && (prev - viewportDimension).abs() > 0.5) {
      _viewportChanged = true;
    }
    return accepted;
  }

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final resized = _viewportChanged;
    _viewportChanged = false;
    final previous = _contentExtent;
    if (resized && previous != null && isAnchoredAtBottom()) {
      // A large shrink may move the last row outside the cache. In that
      // pass maxScrollExtent is only an estimate. Lay out the known end
      // first, then accept the extent measured with the last row present.
      final target =
          minScrollExtent + math.max(0.0, previous - viewportDimension);
      if ((pixels - target).abs() > 0.5) {
        correctPixels(target);
        return false;
      }
    }
    final extent = maxScrollExtent - minScrollExtent + viewportDimension;
    _contentExtent = extent;
    if (previous != null && (extent - previous).abs() > 0.5) {
      onDataChanged?.call();
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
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
