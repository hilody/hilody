import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_space.dart';

/// Page body: side gutter, centred max width, vertical scroll. The list ends
/// above the bottom media padding (system bar, a floating dock) plus 32 dp
/// (mobile) or 48 dp (desktop).
class KPage extends StatelessWidget {
  const KPage({
    super.key,
    required this.children,
    this.maxWidth = KLayout.readable,
    this.buildAll = false,
  }) : slivers = null,
       onRefresh = null;

  /// A [KPage] whose body is [slivers] inside a [CustomScrollView] so a page
  /// can mix sections of rows and card grids without breaking lazy loading.
  /// On mobile, setting [onRefresh] wraps the scroll view in a
  /// [RefreshIndicator]; desktop ignores [onRefresh].
  const KPage.slivers({
    super.key,
    required List<Widget> this.slivers,
    this.maxWidth = KLayout.readable,
    this.buildAll = false,
    this.onRefresh,
  }) : children = const [];

  final List<Widget> children;
  final List<Widget>? slivers;
  final double maxWidth;

  /// True keeps every child built, also those far outside the viewport, so a
  /// page can scroll to any of them (a deep link to a section). Only for
  /// pages with a few dozen children; the default builds children lazily.
  final bool buildAll;

  /// Pull-to-refresh callback for [KPage.slivers] on mobile. Ignored on
  /// desktop (which refreshes from its menu).
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final gutter = desktop ? KLayout.gutterDesktop : KLayout.gutterMobile;
    // Breathing room under the last item, on top of the system inset.
    final tail = desktop ? KSpace.x9 : KSpace.x7;
    final padding = EdgeInsets.only(
      left: gutter,
      right: gutter,
      bottom: MediaQuery.paddingOf(context).bottom + tail,
    );
    final cacheExtent = buildAll
        ? const ScrollCacheExtent.pixels(double.maxFinite)
        : null;
    final Widget scroll;
    if (slivers == null) {
      scroll = ListView(
        padding: padding,
        scrollCacheExtent: cacheExtent,
        children: children,
      );
    } else {
      final pullRefresh = !desktop && onRefresh != null;
      final view = CustomScrollView(
        physics: pullRefresh ? const AlwaysScrollableScrollPhysics() : null,
        scrollCacheExtent: cacheExtent,
        slivers: [
          SliverPadding(
            padding: padding,
            sliver: SliverMainAxisGroup(slivers: slivers!),
          ),
        ],
      );
      scroll = pullRefresh
          ? RefreshIndicator(onRefresh: onRefresh!, child: view)
          : view;
    }
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: scroll,
      ),
    );
  }
}
