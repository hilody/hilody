import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../app_snack_bar.dart';

/// Height of the strip a bottom sheet lends to a toast at 100 % text (a
/// floating snack bar with an action and its margin); it grows with the text
/// scale.
const double _toastStripHeight = 96;

/// Gives a modal sheet a [ScaffoldMessenger] of its own, so a toast shown
/// from inside the sheet with [KSheetToastHost.show] (an undo toast, say) is
/// drawn over the sheet and can be tapped. A plain snack bar goes to the root
/// scaffold, which is under the sheet's route.
///
/// Desktop side sheet: the content is the body of a transparent [Scaffold].
/// Mobile bottom sheet (sized to its content, so it cannot be a Scaffold
/// body, which would fill the sheet to its maximum height): a transparent
/// scaffold is laid over the bottom of the sheet only while a toast is up
/// (a scaffold takes touches, so it must not sit there otherwise).
class KSheetToastHost extends StatefulWidget {
  const KSheetToastHost({super.key, required this.child});

  final Widget child;

  /// Shows [message] over the sheet that holds [context]; outside a
  /// [KSheetToastHost] it is a plain [showAppSnackBar].
  static void show(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final host = context.findAncestorStateOfType<_KSheetToastHostState>();
    if (host == null) {
      showAppSnackBar(
        context,
        message,
        actionLabel: actionLabel,
        onAction: onAction,
      );
      return;
    }
    host._show(message, actionLabel: actionLabel, onAction: onAction);
  }

  @override
  State<KSheetToastHost> createState() => _KSheetToastHostState();
}

class _KSheetToastHostState extends State<KSheetToastHost> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  bool _toastUp = false;

  /// Counts toasts, so the close of a replaced one does not drop the strip
  /// under the toast that replaced it.
  int _latest = 0;

  void _show(String message, {String? actionLabel, VoidCallback? onAction}) {
    final mine = ++_latest;
    void present() {
      final messenger = _messenger.currentState;
      if (!mounted || messenger == null || mine != _latest) return;
      final shown = showAppSnackBarOn(
        messenger,
        message,
        actionLabel: actionLabel,
        onAction: onAction,
      );
      // A newer toast replaces this one and keeps the strip up.
      shown.closed.then((_) {
        if (mounted && mine == _latest) setState(() => _toastUp = false);
      });
    }

    if (_toastUp || FormFactor.of(context) == FormFactor.desktop) {
      _toastUp = true;
      present();
      return;
    }
    // The strip's scaffold must be in the tree before a toast can show.
    setState(() => _toastUp = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => present());
  }

  @override
  Widget build(BuildContext context) {
    if (FormFactor.of(context) == FormFactor.desktop) {
      return ScaffoldMessenger(
        key: _messenger,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: widget.child,
        ),
      );
    }
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return ScaffoldMessenger(
      key: _messenger,
      child: Stack(
        children: [
          widget.child,
          if (_toastUp)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: _toastStripHeight * scale.clamp(1, 2.5),
              child: const Scaffold(
                backgroundColor: Colors.transparent,
                body: SizedBox.shrink(),
              ),
            ),
        ],
      ),
    );
  }
}
