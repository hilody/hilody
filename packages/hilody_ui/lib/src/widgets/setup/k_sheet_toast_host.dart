import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../app_snack_bar.dart';
import '../k_modal_esc_scope.dart';

/// Floating snack bar metrics the strip height is derived from: margin round
/// the bar, padding inside it, room for the action, and spare pixels.
const double _barMargin = 16;
const double _barPaddingStart = 16;
const double _barPaddingVertical = 14;
const double _actionPadding = 24;
const double _minBarHeight = 48;
const double _spare = 8;

/// Gives a modal sheet a [ScaffoldMessenger] of its own, so a toast shown
/// from inside the sheet with [KSheetToastHost.show] (an undo toast, say) is
/// drawn over the sheet and can be tapped. A plain snack bar goes to the root
/// scaffold, which is under the sheet's route.
///
/// Desktop side sheet: the content is the body of a transparent [Scaffold].
/// Mobile bottom sheet (sized to its content, so it cannot be a Scaffold
/// body, which would fill the sheet to its maximum height): a transparent
/// scaffold is laid over the bottom of the sheet only while a toast is up
/// (a scaffold takes touches, so it must not sit there otherwise). The strip
/// is as tall as the toast needs: the message is measured at the current text
/// scale and the sheet's width, so a long message at 200 % text fits.
///
/// Inside a mobile host use [KSheetToastHost.show]: a plain `showAppSnackBar`
/// goes to the host's messenger, which has no scaffold until a toast mounts
/// the strip, so it queues and never shows.
class KSheetToastHost extends StatefulWidget {
  const KSheetToastHost({
    super.key,
    required this.child,
    this.overBottom = false,
  });

  final Widget child;

  /// On desktop too, lay the toast over the bottom of [child] only while it is
  /// up: for a part of a dialog sized to its content.
  final bool overBottom;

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
  double _stripHeight = 0;

  /// Counts toasts, so the close of a replaced one does not drop the strip
  /// under the toast that replaced it.
  int _latest = 0;

  void _show(String message, {String? actionLabel, VoidCallback? onAction}) {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _show(message, actionLabel: actionLabel, onAction: onAction);
        }
      });
      return;
    }
    final mine = ++_latest;
    _stripHeight = _measure(message, actionLabel);
    void present() {
      final messenger = _messenger.currentState;
      if (!mounted || messenger == null || mine != _latest) return;
      final shown = showAppSnackBarOn(
        messenger,
        message,
        actionLabel: actionLabel,
        onAction: onAction,
      );
      if (shown == null) return;
      // A newer toast replaces this one and keeps the strip up.
      shown.closed.then((_) {
        if (mounted && mine == _latest) setState(() => _toastUp = false);
      });
    }

    if (!_strip) {
      present();
      return;
    }
    if (_toastUp) {
      // A replacing toast may need another height.
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) => present());
      return;
    }
    // The strip's scaffold must be in the tree before a toast can show.
    setState(() => _toastUp = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => present());
  }

  bool get _strip =>
      widget.overBottom || FormFactor.of(context) != FormFactor.desktop;

  /// Height of the floating snack bar for [message] (and its action) at the
  /// current text scale and this host's width, with its margin.
  double _measure(String message, String? actionLabel) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final width = (context.size?.width ?? MediaQuery.sizeOf(context).width);
    double textWidth(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout();
      final result = painter.width;
      painter.dispose();
      return result;
    }

    final style =
        theme.snackBarTheme.contentTextStyle ?? theme.textTheme.bodyMedium;
    final action = actionLabel == null
        ? 0.0
        : textWidth(actionLabel, theme.textTheme.labelLarge) +
              2 * _actionPadding;
    final available =
        (width - 2 * _barMargin - _barPaddingStart - _barPaddingStart - action)
            .clamp(40.0, double.infinity);
    final painter = TextPainter(
      text: TextSpan(text: message, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout(maxWidth: available);
    final bar = (painter.height + 2 * _barPaddingVertical).clamp(
      _minBarHeight,
      double.infinity,
    );
    painter.dispose();
    return bar + 2 * _barMargin + _spare;
  }

  @override
  Widget build(BuildContext context) {
    if (!_strip) {
      return ScaffoldMessenger(
        key: _messenger,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          // The scaffold answers Esc with a disabled drawer action: pass it on.
          body: KEscForward(from: context, child: widget.child),
        ),
      );
    }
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
              height: _stripHeight,
              child: SnackBarTheme(
                data: SnackBarTheme.of(context)
                    .copyWith(insetPadding: const EdgeInsets.all(_barMargin)),
                child: const Scaffold(
                  backgroundColor: Colors.transparent,
                  body: SizedBox.shrink(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
