import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import '../../../l10n/gen/app_localizations.dart';
import 'synced_lyrics_scroll.dart';

/// Share of the height the top and bottom edges fade over.
const double _edgeFade = 0.12;

/// Lazy scrolling viewport for synced lyrics: soft edge fade, pointer and
/// scroll hooks for manual takeover, mounted-element tracking for exact
/// anchoring, and the floating locate button.
class SyncedLyricsList extends StatelessWidget {
  const SyncedLyricsList({
    super.key,
    required this.scroll,
    required this.listController,
    required this.locateSide,
    required this.onPointerInput,
    required this.onScrollUpdate,
    required this.onBackToLine,
    required this.estimateExtent,
    required this.sidePadding,
    required this.viewportHeight,
    required this.lineCount,
    required this.builtLines,
    required this.lineBuilder,
    this.creditBuilder,
  });

  final ScrollController scroll;
  final ListController listController;
  final ValueListenable<KLocateSide> locateSide;
  final void Function(PointerEvent event) onPointerInput;
  final bool Function(ScrollUpdateNotification notification) onScrollUpdate;
  final VoidCallback onBackToLine;
  final double Function(int? index, double crossAxisExtent) estimateExtent;
  final double sidePadding;
  final double viewportHeight;
  final int lineCount;
  final Map<int, BuildContext> builtLines;
  final Widget Function(BuildContext context, int index) lineBuilder;
  final WidgetBuilder? creditBuilder;

  @override
  Widget build(BuildContext context) {
    final hasCredit = creditBuilder != null;
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: Listener(
              onPointerSignal: onPointerInput,
              onPointerPanZoomUpdate: onPointerInput,
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: onScrollUpdate,
                // Desktop platforms give every scrollable a scrollbar that
                // fades in and out on each scroll; auto-scroll would flash it
                // at every line. Wheel, touch and trackpad still work.
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: false),
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (rect) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x00000000),
                        Color(0xFF000000),
                        Color(0xFF000000),
                        Color(0x00000000),
                      ],
                      stops: [0, _edgeFade, 1 - _edgeFade, 1],
                    ).createShader(rect),
                    child: SuperListView.builder(
                      // Hand the first move to the page even in a single-update drag.
                      dragStartBehavior: scroll is KPullScrollController
                          ? DragStartBehavior.down
                          : DragStartBehavior.start,
                      controller: scroll,
                      listController: listController,
                      extentEstimation: estimateExtent,
                      // Each line has its own repaint boundary, and nothing
                      // off screen is worth keeping.
                      addAutomaticKeepAlives: false,
                      addRepaintBoundaries: false,
                      // Room above and below so the first and last lines can
                      // reach the anchor.
                      padding: EdgeInsets.fromLTRB(
                        sidePadding,
                        viewportHeight * lyricsAnchor,
                        sidePadding,
                        viewportHeight * (1 - lyricsAnchor),
                      ),
                      itemCount: lineCount + (hasCredit ? 1 : 0),
                      itemBuilder: (context, i) {
                        if (i == lineCount) return creditBuilder!(context);
                        return _BuiltLine(
                          index: i,
                          built: builtLines,
                          child: lineBuilder(context, i),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: KSpace.x4,
            bottom: KSpace.x4,
            child: ValueListenableBuilder<KLocateSide>(
              valueListenable: locateSide,
              builder: (context, side, _) => KLocateButton(
                side: side,
                tooltip: AppLocalizations.of(context).lyricsBackToLine,
                onPressed: onBackToLine,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Records its element in [built] under [index] while it is mounted, so the
/// view finds the render object of a built line without a key per line.
class _BuiltLine extends StatefulWidget {
  const _BuiltLine({
    required this.index,
    required this.built,
    required this.child,
  });

  final int index;
  final Map<int, BuildContext> built;
  final Widget child;

  @override
  State<_BuiltLine> createState() => _BuiltLineState();
}

class _BuiltLineState extends State<_BuiltLine> {
  @override
  void initState() {
    super.initState();
    widget.built[widget.index] = context;
  }

  @override
  void didUpdateWidget(_BuiltLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index || oldWidget.built != widget.built) {
      _forget(oldWidget);
      widget.built[widget.index] = context;
    }
  }

  @override
  void dispose() {
    _forget(widget);
    super.dispose();
  }

  void _forget(_BuiltLine of) {
    if (identical(of.built[of.index], context)) of.built.remove(of.index);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
