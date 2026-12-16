import 'package:flutter/widgets.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_motion.dart';
import 'setup_section_pulse.dart';

/// Longest a page waits for its content before it reveals anyway.
const Duration kRevealWait = Duration(seconds: 2);

/// Holds the [KRevealTarget]s of one page by id and scrolls to one of them on
/// request: into view (alignment 0.1), one pulse, and on desktop the keyboard
/// focus moves to its first focusable control. With reduced motion it jumps.
/// The page that owns the controller wraps its content in a [KRevealScope].
class KRevealController {
  final Map<String, _KRevealTargetState> _targets = {};

  /// Whether a target with [id] is built right now.
  bool has(String id) => _targets[id]?.mounted ?? false;

  /// Reveals the target [id]. False when no such target is built (nothing
  /// moves) or when the target left while the scroll ran.
  Future<bool> reveal(String id) async {
    final target = _targets[id];
    if (target == null || !target.mounted) return false;
    final context = target.context;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    await Scrollable.ensureVisible(
      context,
      alignment: 0.1,
      duration: reduce ? Duration.zero : KMotion.slow,
      curve: KMotion.emphasized,
    );
    if (!target.mounted) return false;
    target.pulse();
    if (desktop) _focusFirstControl(target.context);
    return true;
  }

  /// The keyboard focus goes to the first focusable control inside [block].
  static void _focusFirstControl(BuildContext block) {
    for (final node in FocusScope.of(block).traversalDescendants) {
      final context = node.context;
      if (context == null) continue;
      var inside = false;
      context.visitAncestorElements((e) {
        inside = e == block;
        return !inside;
      });
      if (inside) {
        node.requestFocus();
        return;
      }
    }
  }
}

/// Makes [controller] reachable from the widgets below ([KRevealScope.of]).
class KRevealScope extends InheritedWidget {
  const KRevealScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final KRevealController controller;

  /// The controller of the nearest scope above [context]; asserts there is one.
  static KRevealController of(BuildContext context) {
    final controller = maybeOf(context);
    assert(controller != null, 'No KRevealScope above this context');
    return controller!;
  }

  /// The controller of the nearest scope above [context], or null. Does not
  /// rebuild the caller (the controller never changes).
  static KRevealController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<KRevealScope>()?.controller;

  @override
  bool updateShouldNotify(KRevealScope old) => controller != old.controller;
}

/// A block a link can lead to: registers under [id] in the [KRevealScope]
/// above and pulses its card when revealed. Without a scope it only wraps
/// the pulse.
class KRevealTarget extends StatefulWidget {
  const KRevealTarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<KRevealTarget> createState() => _KRevealTargetState();
}

class _KRevealTargetState extends State<KRevealTarget> {
  final _pulse = GlobalKey<SetupSectionPulseState>();
  KRevealController? _controller;
  String? _registeredId;

  /// Plays the pulse of the card.
  void pulse() => _pulse.currentState?.pulse();

  void _register() {
    final controller = KRevealScope.maybeOf(context);
    if (controller == _controller && widget.id == _registeredId) return;
    _unregister();
    _controller = controller;
    _registeredId = widget.id;
    controller?._targets[widget.id] = this;
  }

  void _unregister() {
    final controller = _controller;
    final id = _registeredId;
    if (controller != null && id != null && controller._targets[id] == this) {
      controller._targets.remove(id);
    }
    _controller = null;
    _registeredId = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _register();
  }

  @override
  void didUpdateWidget(KRevealTarget old) {
    super.didUpdateWidget(old);
    _register();
  }

  @override
  void dispose() {
    _unregister();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SetupSectionPulse(key: _pulse, child: widget.child);
}
