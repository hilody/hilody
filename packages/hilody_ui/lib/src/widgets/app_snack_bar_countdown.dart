import 'package:material_ui/material_ui.dart';

import 'app_snack_bar.dart';
import 'floating_pill/k_floating_floor.dart';
import 'k_action_card_countdown.dart';

/// Floating snack bar with a sentence that changes every second and an action
/// that is disabled while [remaining] is above zero. The bar stays until the
/// count ends plus [lingerAfterEnd] instead of the usual 4 s. The count
/// follows a deadline on the wall clock ([now]), so a delayed timer never
/// leaves the text or the button behind real time. It replaces the snack bar
/// on screen and never shows a close button or an icon, like the other
/// snack bars.
void showCountdownSnackBar(
  BuildContext context, {
  required String Function(Duration remaining) sentence,
  required Duration remaining,
  required String actionLabel,
  required VoidCallback onAction,
  Duration lingerAfterEnd = const Duration(seconds: 4),
  DateTime Function() now = DateTime.now,
}) {
  final messenger = ScaffoldMessenger.of(context);
  obsoleteQueuedPersistentSnackBars(messenger);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: KFloatingFloor(
        child: _CountdownContent(
          sentence: sentence,
          remaining: remaining,
          actionLabel: actionLabel,
          now: now,
          onAction: () {
            messenger.hideCurrentSnackBar();
            onAction();
          },
        ),
      ),
      duration: remaining + lingerAfterEnd,
      persist: false,
      behavior: SnackBarBehavior.floating,
      // Start padding only: the action sits flush at the end like SnackBarAction.
      padding: const EdgeInsetsDirectional.only(start: 16),
    ),
  );
}

class _CountdownContent extends StatefulWidget {
  const _CountdownContent({
    required this.sentence,
    required this.remaining,
    required this.actionLabel,
    required this.onAction,
    required this.now,
  });

  final DateTime Function() now;
  final String Function(Duration remaining) sentence;
  final Duration remaining;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  State<_CountdownContent> createState() => _CountdownContentState();
}

class _CountdownContentState extends State<_CountdownContent> {
  // SnackBar's floating metrics.
  static const _barPadding = 16.0;
  static const _actionMargin = 8.0;
  static const _verticalPadding = 14.0;
  static const _defaultThreshold = 0.25;
  late final DateTime _until;
  late final KCountdownTicker _ticker = KCountdownTicker(_onTick);
  late Duration _remaining = widget.remaining;

  @override
  void initState() {
    super.initState();
    final start = widget.now();
    _until = start.add(widget.remaining);
    _ticker.schedule(_until, start);
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  void _onTick() {
    if (!mounted) return;
    final now = widget.now();
    var left = _until.difference(now);
    // A wall clock set backwards never shows more than the first value.
    if (left > widget.remaining) left = widget.remaining;
    if (left < Duration.zero) left = Duration.zero;
    setState(() => _remaining = left);
    _ticker.schedule(now.add(left), now);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.inversePrimary;
    final enabled = _remaining <= Duration.zero;
    // The ended sentence is announced once, when the count reaches zero.
    final text = Semantics(
      liveRegion: enabled,
      child: Text(widget.sentence(_remaining)),
    );
    final button = Padding(
      padding: const EdgeInsets.symmetric(horizontal: _actionMargin),
      child: TextButton(
        onPressed: enabled ? widget.onAction : null,
        style: TextButton.styleFrom(
          foregroundColor: color,
          disabledForegroundColor: color.withValues(alpha: 0.38),
          padding: const EdgeInsets.symmetric(horizontal: _barPadding),
        ),
        child: Text(widget.actionLabel),
      ),
    );
    final threshold =
        SnackBarTheme.of(context).actionOverflowThreshold ?? _defaultThreshold;
    // Material's own rule (SnackBar): the action goes below the sentence only
    // when its width is above [threshold] of the bar's width, so a wrapped
    // sentence keeps the action on its right. The bar has start padding only;
    // the end of the bar is the end of this content.
    return LayoutBuilder(
      builder: (context, box) {
        final label = TextPainter(
          text: TextSpan(
            text: widget.actionLabel,
            style: theme.textTheme.labelLarge,
          ),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final actionWidth = label.width + _actionMargin;
        label.dispose();
        final barWidth = box.maxWidth + _barPadding;
        final below = actionWidth / barWidth > threshold;
        const vertical = EdgeInsets.symmetric(vertical: _verticalPadding);
        if (!below) {
          return Row(
            children: [
              Expanded(
                child: Padding(padding: vertical, child: text),
              ),
              button,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(padding: vertical.copyWith(bottom: 0), child: text),
            Padding(
              padding: const EdgeInsets.only(bottom: _verticalPadding),
              child: Align(alignment: Alignment.centerRight, child: button),
            ),
          ],
        );
      },
    );
  }
}
