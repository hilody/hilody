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
    this.minPinnedHeight = 300,
  });

  final Widget header;

  /// Builds the body below [header] when pinned; attach the supplied
  /// [ScrollController] to the list so scroll position survives layout flips.
  final Widget Function(BuildContext context, ScrollController controller)
  pinnedBuilder;

  /// Builds the slivers below [header] only when the layout switches to its
  /// unpinned [CustomScrollView] form.
  final List<Widget> Function(BuildContext context) unpinnedSliversBuilder;

  /// Minimum height (at 100 % text scale) needed to keep [header] pinned above
  /// [pinnedBuilder]. Scaled with the current text scale so enlarged headers
  /// unpin before crowding out the body.
  final double minPinnedHeight;

  @override
  State<KSheetPinnedLayout> createState() => _KSheetPinnedLayoutState();
}

class _KSheetPinnedLayoutState extends State<KSheetPinnedLayout> {
  final GlobalKey _headerKey = GlobalKey();
  ScrollController _pinnedController = ScrollController();
  ScrollController _unpinnedController = ScrollController();
  bool? _lastPinned;
  double _lastHeaderHeight = 0;

  @override
  void dispose() {
    _pinnedController.dispose();
    _unpinnedController.dispose();
    super.dispose();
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
    final threshold = widget.minPinnedHeight * (1.0 + (scale - 1.0) * 0.6);
    final keyedHeader = KeyedSubtree(
      key: _headerKey,
      child: _HeaderHeightProbe(
        onHeight: (h) => _lastHeaderHeight = h,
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
