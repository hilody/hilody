import 'package:material_ui/material_ui.dart';

/// A [BackButtonListener] whose callback never changes identity.
///
/// The framework asks the listener registered last first, and a
/// [BackButtonListener] registers again whenever its callback changes. A shell
/// that builds a new closure every time would move itself in front of the
/// listeners of the panels and sheets below it on each rebuild (a rotation, a
/// song starting), and Back would leave the tab before it closed them. This
/// one registers once, and calls the latest [onBack].
class StableBackListener extends StatefulWidget {
  const StableBackListener({
    super.key,
    required this.onBack,
    required this.child,
  });

  final Future<bool> Function() onBack;
  final Widget child;

  @override
  State<StableBackListener> createState() => _StableBackListenerState();
}

class _StableBackListenerState extends State<StableBackListener> {
  // A method tear-off of one State is equal to itself: the listener never
  // sees a new callback.
  Future<bool> _call() => widget.onBack();

  @override
  Widget build(BuildContext context) =>
      BackButtonListener(onBackButtonPressed: _call, child: widget.child);
}
