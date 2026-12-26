import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import 'k_icon_tab_row.dart';

/// Row of icon tabs that scrolls sideways; the selected tab shows its label over
/// a primary underline (see [KIconTabRow]) and scrolls to the centre.
///
/// A page that replaces the bar (switching lists) passes the old row's
/// [initialOffset], learnt from [onOffsetChanged], so the row starts where it
/// was and only then glides to the new centre.
class KSubTabBar extends StatefulWidget {
  const KSubTabBar({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    required this.icons,
    this.initialOffset = 0,
    this.onOffsetChanged,
  }) : assert(icons.length == labels.length);

  final List<String> labels;

  /// One icon per label.
  final List<IconData> icons;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final double initialOffset;

  /// Reports the row's scroll offset whenever it changes.
  final ValueChanged<double>? onOffsetChanged;

  @override
  State<KSubTabBar> createState() => _KSubTabBarState();
}

class _KSubTabBarState extends State<KSubTabBar> {
  late final ScrollController _controller = ScrollController(
    initialScrollOffset: widget.initialOffset,
  )..addListener(_report);
  late List<GlobalKey> _keys = _newKeys();

  List<GlobalKey> _newKeys() =>
      List.generate(widget.labels.length, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
    _centreAfterFrame();
  }

  @override
  void didUpdateWidget(KSubTabBar old) {
    super.didUpdateWidget(old);
    if (old.labels.length != widget.labels.length) _keys = _newKeys();
    if (old.selectedIndex != widget.selectedIndex ||
        old.labels.length != widget.labels.length) {
      _centreAfterFrame();
    }
  }

  void _report() => widget.onOffsetChanged?.call(_controller.offset);

  void _centreAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final index = widget.selectedIndex;
      final tabContext = index >= 0 && index < _keys.length
          ? _keys[index].currentContext
          : null;
      if (tabContext == null) return;
      final reduce = MediaQuery.disableAnimationsOf(context);
      Scrollable.ensureVisible(
        tabContext,
        alignment: 0.5,
        duration: reduce ? Duration.zero : KMotion.normal,
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
      child: KIconTabRow(
        labels: widget.labels,
        icons: widget.icons,
        selectedIndex: widget.selectedIndex,
        onSelected: widget.onSelected,
        itemKeys: _keys,
      ),
    );
  }
}
