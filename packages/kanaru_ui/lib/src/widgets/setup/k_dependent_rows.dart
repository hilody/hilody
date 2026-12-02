import 'package:flutter/widgets.dart';

import '../../tokens/k_motion.dart';

/// Rows that only make sense while their parent row is on (a setting that
/// depends on another one). While [visible] is false the rows are gone: not
/// built, so out of the focus and semantics trees. They open and close with a
/// size + fade transition ([KMotion.normal], [KMotion.dialogCurve]), instantly
/// with reduced motion. Place it right under the parent row; the values of the
/// hidden rows are the caller's state and stay untouched.
class KDependentRows extends StatefulWidget {
  const KDependentRows({super.key, required this.visible, required this.child});

  /// Whether the parent is on, so the dependent rows show.
  final bool visible;

  /// The dependent row, or a [Column] of them.
  final Widget child;

  @override
  State<KDependentRows> createState() => _KDependentRowsState();
}

class _KDependentRowsState extends State<KDependentRows>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: KMotion.normal,
    value: widget.visible ? 1 : 0,
  )..addStatusListener((_) => setState(() {}));

  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _controller,
    curve: KMotion.dialogCurve,
  );

  @override
  void didUpdateWidget(KDependentRows old) {
    super.didUpdateWidget(old);
    if (widget.visible == old.visible) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = widget.visible ? 1 : 0;
    } else if (widget.visible) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Fully closed: nothing is built.
    if (!widget.visible && _controller.isDismissed) {
      return const SizedBox.shrink();
    }
    return ExcludeFocus(
      excluding: !widget.visible,
      child: ExcludeSemantics(
        excluding: !widget.visible,
        child: IgnorePointer(
          ignoring: !widget.visible,
          child: SizeTransition(
            sizeFactor: _curved,
            // Anchored to the top: rows grow downward from the parent row.
            alignment: AlignmentDirectional.topStart,
            child: FadeTransition(opacity: _curved, child: widget.child),
          ),
        ),
      ),
    );
  }
}
