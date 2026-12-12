import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

/// Keeps the scrollable under [child] with the group of [groupKey] at its top
/// until the user takes over.
///
/// It jumps there once (no animation: nothing was shown before) and again
/// whenever the list's metrics change, because a group above it (lyrics) can
/// fill late and push it down. The first pointer down, wheel or key press on
/// the list ends this for good. A key that is not built (unknown group, group
/// without rows) leaves the list at the top.
class SongInfoGroupAligner extends StatefulWidget {
  const SongInfoGroupAligner({
    super.key,
    required this.groupKey,
    required this.child,
  });

  final GlobalKey groupKey;
  final Widget child;

  @override
  State<SongInfoGroupAligner> createState() => _SongInfoGroupAlignerState();
}

class _SongInfoGroupAlignerState extends State<SongInfoGroupAligner> {
  bool _userTookOver = false;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _schedule();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  // Any key press, whoever has focus: the user is driving the list now.
  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent) _takeOver();
    return false;
  }

  void _takeOver() => _userTookOver = true;

  void _schedule() {
    if (_userTookOver || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || _userTookOver) return;
      final target = widget.groupKey.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(target, duration: Duration.zero);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _takeOver(),
      onPointerSignal: (_) => _takeOver(),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          _schedule();
          return false;
        },
        child: widget.child,
      ),
    );
  }
}
