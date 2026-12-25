import 'package:material_ui/material_ui.dart';

/// Fades the last [height] dp of the scroll view in [child] while there is
/// more below, and keeps the keyboard focus above the fade. The fade is a mask
/// on the content itself, so it suits every background and takes no pointer.
class SidebarBottomFade extends StatefulWidget {
  const SidebarBottomFade({super.key, required this.child});

  static const double height = 32;

  final Widget child;

  @override
  State<SidebarBottomFade> createState() => SidebarBottomFadeState();
}

class SidebarBottomFadeState extends State<SidebarBottomFade> {
  bool _more = false;

  /// What the latest metrics say; [_more] follows it after the frame.
  bool _latest = false;

  /// Whether the bottom is faded now.
  @visibleForTesting
  bool get fading => _more;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_reveal);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_reveal);
    super.dispose();
  }

  /// Traversal brings a row to the bottom edge, under the fade: scroll on.
  void _reveal() {
    final manager = FocusManager.instance;
    if (manager.highlightMode != FocusHighlightMode.traditional) return;
    final focused = manager.primaryFocus?.context;
    if (focused == null ||
        focused.findAncestorStateOfType<SidebarBottomFadeState>() != this) {
      return;
    }
    // After the traversal's own scroll.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!focused.mounted) return;
      final box = focused.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      box.showOnScreen(
        rect: Rect.fromLTRB(
          0,
          0,
          box.size.width,
          box.size.height + SidebarBottomFade.height,
        ),
      );
    });
  }

  bool _update(ScrollMetrics metrics) {
    _latest = metrics.extentAfter > 0.5;
    if (_latest != _more) {
      // Metrics can change during layout.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _latest != _more) setState(() => _more = _latest);
      });
      // A post-frame callback asks for no frame itself.
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _update(n.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) => _update(n.metrics),
          // Always in the tree, so the list keeps its offset and focus.
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black,
                Colors.black,
                _more ? Colors.transparent : Colors.black,
              ],
              stops: [
                0,
                (1 - SidebarBottomFade.height / bounds.height).clamp(0, 1),
                1,
              ],
            ).createShader(bounds),
            child: widget.child,
          ),
        ),
      );
}
