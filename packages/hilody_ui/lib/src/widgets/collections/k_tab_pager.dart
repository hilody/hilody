import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_motion.dart';

/// One page per tab, following a selection the caller holds. A change of
/// [selectedIndex] moves the pages to it (one jump, or one animation whose
/// passing pages are ignored); a swipe reports through [onSettled] when the
/// page has come to rest. Desktop never swipes.
class KTabPager extends StatefulWidget {
  const KTabPager({
    super.key,
    required this.tabCount,
    required this.selectedIndex,
    required this.onSettled,
    required this.itemBuilder,
    this.position,
  });

  final int tabCount;
  final int selectedIndex;

  /// A drag came to rest on another page.
  final ValueChanged<int> onSettled;
  final IndexedWidgetBuilder itemBuilder;

  /// Written with the pager's fractional page on every scroll frame, for the
  /// tab bar's underline. Only listeners of it repaint.
  final ValueNotifier<double>? position;

  @override
  State<KTabPager> createState() => _KTabPagerState();
}

class _KTabPagerState extends State<KTabPager> {
  late final PageController _pages;
  int _move = 0;
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _pages = PageController(initialPage: widget.selectedIndex)
      ..addListener(_publish);
  }

  @override
  void didUpdateWidget(KTabPager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex == widget.selectedIndex) return;
    // Claim the move now: a scroll that ends before the frame must not select
    // the old page back, and an older move must not clear the flag.
    final mine = ++_move;
    _moving = true;
    // A jump during build would repaint the tab bar mid-frame.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _goTo(widget.selectedIndex, mine),
    );
  }

  void _publish() {
    final position = widget.position;
    if (position == null || !_pages.hasClients) return;
    final metrics = _pages.position;
    if (!metrics.haveDimensions) return;
    position.value = _pages.page ?? position.value;
  }

  @override
  void dispose() {
    _pages.removeListener(_publish);
    _pages.dispose();
    super.dispose();
  }

  Future<void> _goTo(int i, int mine) async {
    try {
      if (!mounted || !_pages.hasClients || mine != _move) return;
      await KMotion.goToPage(context, _pages, i);
    } finally {
      if (mine == _move) _moving = false;
    }
  }

  bool _onScrollEnd(ScrollEndNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.horizontal || _moving) {
      return false;
    }
    final page = _pages.page?.round();
    if (page != null && page != widget.selectedIndex) widget.onSettled(page);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return NotificationListener<ScrollEndNotification>(
      onNotification: _onScrollEnd,
      child: PageView.builder(
        controller: _pages,
        itemCount: widget.tabCount,
        physics: desktop ? const NeverScrollableScrollPhysics() : null,
        itemBuilder: widget.itemBuilder,
      ),
    );
  }
}
