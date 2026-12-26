import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';

/// The floating arrow that ends setup: 64 x 64, rounded 20, primary fill.
///
/// When [visible] turns true it scales in (no scale with reduced motion);
/// while not visible it takes no taps or focus and is not in the semantics
/// tree.
/// `onPressed: null` while visible dims it and shows [disabledTooltip]; [busy]
/// swaps the arrow for a progress ring instead.
class SetupNextButton extends StatelessWidget {
  const SetupNextButton({
    super.key,
    required this.onPressed,
    required this.visible,
    required this.semanticLabel,
    this.disabledTooltip,
    this.busy = false,
    this.busyLabel,
  });

  final VoidCallback? onPressed;
  final bool visible;
  final String semanticLabel;
  final String? disabledTooltip;

  /// Setup is being finished: the arrow gives way to a progress ring and the
  /// button takes no tap. Keeps its full colour (it is working, not off).
  final bool busy;

  /// What a screen reader says while [busy]; falls back to [semanticLabel].
  final String? busyLabel;

  static const double _size = KSpace.x10;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final enabled = onPressed != null && !busy;
    Widget button = Semantics(
      button: true,
      enabled: enabled,
      liveRegion: busy,
      label: busy ? (busyLabel ?? semanticLabel) : semanticLabel,
      excludeSemantics: true,
      onTap: enabled ? onPressed : null,
      child: Material(
        color: scheme.primary,
        elevation: enabled ? 3 : 0,
        shape: KShape.of(KRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          child: SizedBox.square(
            dimension: _size,
            child: busy
                ? Padding(
                    padding: const EdgeInsets.all(KSpace.x5),
                    child: _BusyRing(color: scheme.onPrimary, spin: !reduce),
                  )
                : Icon(
                    KIcons.arrowForward,
                    size: KIconSize.lg,
                    color: scheme.onPrimary,
                  ),
          ),
        ),
      ),
    );
    if (!enabled && !busy) {
      button = Opacity(opacity: 0.38, child: button);
      final tip = disabledTooltip;
      if (tip != null) button = Tooltip(message: tip, child: button);
    }
    return ExcludeSemantics(
      excluding: !visible,
      // Nor the keyboard: Enter would press a button nobody can see.
      child: ExcludeFocus(
        excluding: !visible,
        child: IgnorePointer(
          ignoring: !visible,
          child: AnimatedScale(
            scale: visible ? 1 : 0,
            duration: reduce ? Duration.zero : KMotion.normal,
            curve: Curves.easeOutBack,
            child: button,
          ),
        ),
      ),
    );
  }
}

/// A ring that is a clear arc from its first frame (an indeterminate
/// progress indicator starts as a dot, and the frame after the tap may be the
/// only one drawn for a while). It turns; without [spin] it stands still.
class _BusyRing extends StatefulWidget {
  const _BusyRing({required this.color, required this.spin});

  final Color color;
  final bool spin;

  @override
  State<_BusyRing> createState() => _BusyRingState();
}

class _BusyRingState extends State<_BusyRing>
    with SingleTickerProviderStateMixin {
  static const double _arc = 0.7;

  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: KMotion.busyTurn,
  );

  @override
  void initState() {
    super.initState();
    if (widget.spin) _turn.repeat();
  }

  @override
  void didUpdateWidget(_BusyRing old) {
    super.didUpdateWidget(old);
    if (widget.spin && !_turn.isAnimating) _turn.repeat();
    if (!widget.spin) _turn.stop();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
    turns: _turn,
    // reuse-ok: raw-progress: the setup button's own busy ring
    child: CircularProgressIndicator(
      value: _arc,
      strokeWidth: 3,
      color: widget.color,
    ),
  );
}
