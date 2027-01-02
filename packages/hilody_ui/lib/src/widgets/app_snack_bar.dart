import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_layout.dart';
import 'floating_pill/k_floating_floor.dart';
import 'k_esc_claim.dart';
import 'k_icon_button.dart';
import 'k_icon_button_colors.dart';

/// What Material puts above and below a snack bar's text.
const _textPadding = 14.0;

/// Persistent snack bars still waiting in a [ScaffoldMessenger]'s queue. A
/// newer replacement hides the leaving bar on screen, not a queued persistent
/// one behind it, which has no timeout and would block the newer bar forever.
/// Marking queued persistent bars obsolete makes each remove itself once when
/// built, without clearing the queue (so other toasts still complete).
final _queuedPersistent = Expando<List<_WaitingPersistent>>();

/// Marks every persistent snack bar currently waiting behind another toast on
/// [messenger] as obsolete so the next replacement takes its place.
void obsoleteQueuedPersistentSnackBars(ScaffoldMessengerState messenger) {
  final waiting = _queuedPersistent[messenger];
  if (waiting == null || waiting.isEmpty) return;
  for (final bar in waiting) {
    bar.obsolete = true;
  }
  waiting.clear();
}

/// The persistent bar each messenger has put on screen.
final _shownPersistent = Expando<_WaitingPersistent>();

/// Closes the persistent snack bar on screen, as its close icon does. False
/// when there is none, so the key that asked (Esc) stays free.
bool closePersistentSnackBar(ScaffoldMessengerState messenger) {
  final shown = _shownPersistent[messenger];
  if (shown == null || !shown.persistent || !shown.choose()) return false;
  messenger.hideCurrentSnackBar(reason: SnackBarClosedReason.dismiss);
  return true;
}

/// Floating snack bar through the nearest [ScaffoldMessenger]; replaces the
/// one on screen. The shell supplies the bottom inset so it clears the mini
/// player or player bar. By default it always closes after [duration], also
/// with an action (Material keeps an action snack bar until tapped unless
/// `persist: false`), so an "Undo" never outlives its undo window.
///
/// With [persistent] true, the bar stays on screen with a close icon until the
/// user taps its action, taps the close icon, swipes it away, or another snack
/// bar replaces it.
///
/// [onClosedWithoutAction] runs when it closes for any reason but a tap on the
/// action (timeout, swipe, close icon, replaced by another snack bar): an Undo
/// toast commits its removal there. Use a messenger that outlives the page
/// (capture it before an await, see [showAppSnackBarOn]): if the messenger is
/// disposed before the snack bar closes, the callback never runs.
void showAppSnackBar(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 4),
  VoidCallback? onClosedWithoutAction,
  bool persistent = false,
}) {
  showAppSnackBarOn(
    ScaffoldMessenger.of(context),
    message,
    actionLabel: actionLabel,
    onAction: onAction,
    duration: duration,
    onClosedWithoutAction: onClosedWithoutAction,
    persistent: persistent,
  );
}

/// [showAppSnackBar] on a [ScaffoldMessengerState] captured earlier, for
/// callers that show it after an await when their context may be gone.
///
/// With a null or unmounted [messenger] nothing is shown: null comes back and
/// [onClosedWithoutAction] runs at once.
///
/// [wrapContent] puts the message text inside another widget (a caller that
/// needs to know when the toast is built). [hideCurrent] false leaves the toast
/// on screen alone, for a caller that already removed its own. [persistent]
/// true keeps the bar open with a close icon until dismissed or replaced.
///
/// A persistent bar with an action may take a second one ([secondActionLabel],
/// [onSecondAction]). Both then sit, in that order, with the close icon on
/// their own row under the message, and either one closes the bar with
/// [SnackBarClosedReason.action]. [actionSemanticsLabel] is what a screen
/// reader says for the first action of a persistent bar instead of its label.
///
/// The bar also goes once [until] completes: off the screen if it is there,
/// dropped if still waiting for its turn. Other bars are left alone.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showAppSnackBarOn(
  ScaffoldMessengerState? messenger,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 4),
  VoidCallback? onClosedWithoutAction,
  Widget Function(Widget text)? wrapContent,
  bool hideCurrent = true,
  bool persistent = false,
  String? secondActionLabel,
  VoidCallback? onSecondAction,
  Future<void>? until,
  String? actionSemanticsLabel,
}) {
  if (messenger == null || !messenger.mounted) {
    // No bar means no Undo: what waits for the bar to close runs now.
    onClosedWithoutAction?.call();
    return null;
  }
  final hasAction = actionLabel != null && onAction != null;
  assert((secondActionLabel == null) == (onSecondAction == null));
  assert(secondActionLabel == null || (persistent && hasAction));
  obsoleteQueuedPersistentSnackBars(messenger);
  if (hideCurrent) messenger.hideCurrentSnackBar();
  final text = Text(message);
  final waiting = persistent || until != null
      ? _WaitingPersistent(persistent: persistent)
      : null;
  final SnackBar snackBar;
  if (persistent) {
    final entry = waiting!;
    (_queuedPersistent[messenger] ??= []).add(entry);
    snackBar = SnackBar(
      content: _OnPersistentShown(
        messenger: messenger,
        waiting: entry,
        child: ValueListenableBuilder(
          valueListenable: entry.chosen,
          builder: (context, chosen, child) => IgnorePointer(
            ignoring: chosen,
            child: ExcludeFocus(excluding: chosen, child: child!),
          ),
          // Esc with the focus on one of the bar's own buttons.
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (node, event) {
              const escape = SingleActivator(LogicalKeyboardKey.escape);
              if (!escape.accepts(event, HardwareKeyboard.instance)) {
                return KeyEventResult.ignored;
              }
              // A claimed press closed something else: only swallow it.
              if (KEscClaim.take(event)) closePersistentSnackBar(messenger);
              return KeyEventResult.handled;
            },
            // A floating pill stays clear of the bar's buttons.
            child: KFloatingFloor(
              child: _PersistentSnackBarContent(
                content: wrapContent == null ? text : wrapContent(text),
                actionLabel: hasAction ? actionLabel : null,
                onAction: hasAction ? onAction : null,
                actionSemanticsLabel: actionSemanticsLabel,
                secondActionLabel: secondActionLabel,
                onSecondAction: onSecondAction,
                waiting: entry,
                messenger: messenger,
              ),
            ),
          ),
        ),
      ),
      duration: duration,
      persist: true,
      behavior: SnackBarBehavior.floating,
      // Start padding only: action and close button sit flush at the end.
      padding: const EdgeInsetsDirectional.only(start: 16),
    );
  } else {
    final content = KFloatingFloor(
      above: _textPadding,
      child: wrapContent == null ? text : wrapContent(text),
    );
    snackBar = SnackBar(
      content: waiting == null
          ? content
          : _OnPersistentShown(
              messenger: messenger,
              waiting: waiting,
              child: content,
            ),
      duration: duration,
      persist: false,
      behavior: SnackBarBehavior.floating,
      action: hasAction
          ? SnackBarAction(label: actionLabel, onPressed: onAction)
          : null,
    );
  }
  final shown = messenger.showSnackBar(snackBar);
  if (waiting case final entry?) {
    if (until != null) {
      unawaited(
        until.whenComplete(() {
          if (!identical(_shownPersistent[messenger], entry)) {
            entry.obsolete = true;
          } else if (messenger.mounted && entry.choose()) {
            messenger.hideCurrentSnackBar();
          }
        }),
      );
    }
    unawaited(
      shown.closed.then((_) {
        entry.handled = true;
        _queuedPersistent[messenger]?.remove(entry);
        if (identical(_shownPersistent[messenger], entry)) {
          _shownPersistent[messenger] = null;
        }
      }),
    );
  }
  if (onClosedWithoutAction != null) {
    unawaited(
      shown.closed.then((reason) {
        if (reason != SnackBarClosedReason.action) onClosedWithoutAction();
      }),
    );
  }
  return shown;
}

/// A bar that may have to go before its time: a persistent one, or one with an
/// `until`.
class _WaitingPersistent {
  _WaitingPersistent({required this.persistent});

  final bool persistent;
  bool obsolete = false;
  bool handled = false;

  /// An action or the close icon was taken. The leaving bar is then dead to
  /// taps: a second button would run its callback too, and its own hide would
  /// replace the close reason of the first.
  final chosen = ValueNotifier(false);

  bool choose() {
    if (chosen.value) return false;
    return chosen.value = true;
  }
}

/// Removes an obsolete persistent bar once when it takes the screen, and skips
/// building its content (so caller wrappers never see a skipped bar).
class _OnPersistentShown extends StatefulWidget {
  const _OnPersistentShown({
    required this.messenger,
    required this.waiting,
    required this.child,
  });

  final ScaffoldMessengerState messenger;
  final _WaitingPersistent waiting;
  final Widget child;

  @override
  State<_OnPersistentShown> createState() => _OnPersistentShownState();
}

class _OnPersistentShownState extends State<_OnPersistentShown> {
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final bar = widget.waiting;
      if (bar.handled) return;
      bar.handled = true;
      _queuedPersistent[widget.messenger]?.remove(bar);
      if (!bar.obsolete) {
        _shownPersistent[widget.messenger] = bar;
      } else if (widget.messenger.mounted) {
        widget.messenger.removeCurrentSnackBar();
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.waiting.obsolete ? const SizedBox.shrink() : widget.child;
}

/// Content of a persistent snack bar: message, up to two actions, and a Fluent
/// close button ([KIcons.close]) matching Material's floating snack bar
/// metrics and 48 / 40 dp tap target.
class _PersistentSnackBarContent extends StatelessWidget {
  const _PersistentSnackBarContent({
    required this.content,
    required this.actionLabel,
    required this.onAction,
    required this.actionSemanticsLabel,
    required this.secondActionLabel,
    required this.onSecondAction,
    required this.waiting,
    required this.messenger,
  });

  static const _barPadding = 16.0;
  static const _actionMargin = 8.0;
  static const _verticalPadding = _textPadding;
  static const _defaultThreshold = 0.25;
  // The content cannot see the shell's dock, so its tallest usual height
  // (bottom bar, mini player, gaps) is kept free under the bar. A system
  // inset taller than the gap already counted raises the dock by the rest.
  static const _dockRoom = 156.0;
  static const _dockGap = 8.0;
  // The buttons' row and a line of the message to scroll.
  static const _minHeight = 100.0;

  /// Tallest the bar may be before Flutter puts its top above the screen.
  // shortcut: a keyboard opening under a bar already shown does not rebuild
  // it; give the bar a view observer if that is ever seen.
  double _maxHeight(BuildContext context) {
    // The scaffold strips the top and keyboard insets from the bar's
    // MediaQuery: read them from the view.
    final view = MediaQueryData.fromView(View.of(context));
    final inset =
        SnackBarTheme.of(context).insetPadding ??
        const EdgeInsets.fromLTRB(15, 5, 15, 10);
    final keyboard = view.viewInsets.bottom;
    final under = keyboard > 0
        ? keyboard + inset.bottom
        : math.max(
            inset.bottom,
            _dockRoom + math.max(0, view.viewPadding.bottom - _dockGap),
          );
    return math.max(
      _minHeight,
      MediaQuery.sizeOf(context).height -
          view.viewPadding.top -
          inset.top -
          under,
    );
  }

  final Widget content;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? actionSemanticsLabel;
  final String? secondActionLabel;
  final VoidCallback? onSecondAction;
  final _WaitingPersistent waiting;
  final ScaffoldMessengerState messenger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snackBarTheme = SnackBarTheme.of(context);
    final closeColor =
        snackBarTheme.closeIconColor ?? theme.colorScheme.onInverseSurface;
    final target = theme.materialTapTargetSize == MaterialTapTargetSize.padded
        ? KLayout.minTarget
        : KLayout.minTargetDesktop;
    final closeButton = KIconButtonColors(
      rest: closeColor,
      hover: closeColor,
      child: KIconButton(
        icon: KIcons.close,
        size: KIconSize.md,
        color: closeColor,
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        padding: EdgeInsets.all((target - KIconSize.md) / 2),
        onPressed: () {
          // The tap guards also cover a second tap before the next frame.
          if (!waiting.choose()) return;
          messenger.hideCurrentSnackBar(reason: SnackBarClosedReason.dismiss);
        },
      ),
    );
    const vertical = EdgeInsets.symmetric(vertical: _verticalPadding);
    final maxHeight = _maxHeight(context);
    // A message too tall for the window scrolls; the buttons stay in view.
    Widget scrolling(EdgeInsetsGeometry padding) => SingleChildScrollView(
      primary: false,
      padding: padding,
      // The scroll view cuts the message off Material's live region node,
      // which screen readers then find without a label to read.
      child: Semantics(container: true, liveRegion: true, child: content),
    );
    final beside = Expanded(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: scrolling(vertical),
      ),
    );
    if (actionLabel == null || onAction == null) {
      return Row(children: [beside, closeButton]);
    }
    // Only the two-action bar grows its buttons to the tap target: the one
    // action bar keeps Material's size.
    final minimumSize = secondActionLabel == null ? null : Size(64, target);
    final density = secondActionLabel == null ? null : VisualDensity.standard;
    Widget actionButton(String label, VoidCallback onPressed) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: _actionMargin),
      child: TextButtonTheme(
        data: TextButtonThemeData(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: _barPadding),
            minimumSize: minimumSize,
            visualDensity: density,
          ),
        ),
        child: SnackBarAction(
          label: label,
          onPressed: () {
            if (waiting.choose()) onPressed();
          },
        ),
      ),
    );
    var firstButton = actionButton(actionLabel!, onAction!);
    if (actionSemanticsLabel case final spoken?) {
      firstButton = Semantics(
        // Its own node: without it the whole bar reads as this button.
        container: true,
        button: true,
        label: spoken,
        onTap: () {
          if (!waiting.choose()) return;
          onAction!();
          // As Material's own action button does after its callback.
          messenger.hideCurrentSnackBar(reason: SnackBarClosedReason.action);
        },
        excludeSemantics: true,
        child: firstButton,
      );
    }
    Widget below(Widget actions) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: scrolling(
              const EdgeInsetsDirectional.only(
                top: _verticalPadding,
                end: _barPadding,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: _verticalPadding),
            child: actions,
          ),
        ],
      ),
    );
    if (secondActionLabel case final secondLabel?) {
      // A Wrap, not a Row: large text moves a button to the next line.
      return below(
        Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            firstButton,
            actionButton(secondLabel, onSecondAction!),
            closeButton,
          ],
        ),
      );
    }
    final threshold =
        snackBarTheme.actionOverflowThreshold ?? _defaultThreshold;
    return LayoutBuilder(
      builder: (context, box) {
        final label = TextPainter(
          text: TextSpan(text: actionLabel, style: theme.textTheme.labelLarge),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final actionAndIconWidth = label.width + _actionMargin + KIconSize.md;
        label.dispose();
        final barWidth = box.maxWidth + _barPadding;
        if (actionAndIconWidth / barWidth <= threshold) {
          return Row(children: [beside, firstButton, closeButton]);
        }
        return below(
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [firstButton, closeButton],
          ),
        );
      },
    );
  }
}
