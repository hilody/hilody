import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import 'k_action_card_countdown.dart';
import 'k_inline_notice_action.dart';

/// The text action of a `KInlineNotice` that is locked until an absolute time.
/// Before [retryAt] it is disabled and shows [retryLabelOf] (refreshed every
/// second); from then on it is the plain enabled action and [readyAnnouncement]
/// is said once. Owns its ticker, so a tick rebuilds only the button. Used by
/// the notice only; not exported.
class KInlineNoticeRetryAction extends StatefulWidget {
  const KInlineNoticeRetryAction({
    super.key,
    required this.label,
    required this.onTap,
    required this.retryAt,
    required this.retryLabelOf,
    required this.readyAnnouncement,
    required this.now,
    required this.foreground,
    required this.filled,
    required this.prominent,
    required this.busy,
    required this.busyLabel,
    required this.semanticsLabel,
    this.error = false,
  });

  final String label;
  final VoidCallback? onTap;
  final DateTime retryAt;
  final String Function(Duration left) retryLabelOf;
  final String readyAnnouncement;
  final DateTime Function() now;
  final Color foreground;
  final bool filled;
  final bool prominent;
  final bool busy;
  final String? busyLabel;
  final String? semanticsLabel;
  final bool error;

  @override
  State<KInlineNoticeRetryAction> createState() => _RetryActionState();
}

class _RetryActionState extends State<KInlineNoticeRetryAction> {
  late final KCountdownTicker _ticker = KCountdownTicker(_onTick);

  /// Time was left at the last look: the next time-up is announced once.
  bool _counting = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(KInlineNoticeRetryAction old) {
    super.didUpdateWidget(old);
    if (old.retryAt != widget.retryAt) {
      _counting = false;
      _arm();
    }
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  bool get _locked => widget.retryAt.isAfter(widget.now());

  /// Time left in whole seconds, rounded up, so a locked action never reads
  /// 0:00 (same rule as `KCountdownLeft.at`).
  Duration _leftRoundedUp() {
    final ms = widget.retryAt.difference(widget.now()).inMilliseconds;
    return Duration(seconds: (ms / 1000).ceil());
  }

  void _onTick() {
    if (!mounted) return;
    if (!_locked && _counting) {
      unawaited(
        SemanticsService.sendAnnouncement(
          View.of(context),
          widget.readyAnnouncement,
          Directionality.of(context),
        ),
      );
    }
    setState(() {});
    _arm();
  }

  void _arm() {
    if (!_locked) {
      _counting = false;
      _ticker.cancel();
      return;
    }
    _counting = true;
    _ticker.schedule(widget.retryAt, widget.now());
  }

  @override
  Widget build(BuildContext context) {
    final locked = _locked;
    return KInlineNoticeAction(
      label: locked ? widget.retryLabelOf(_leftRoundedUp()) : widget.label,
      onTap: locked ? null : widget.onTap,
      enabled: !locked,
      error: widget.error,
      foreground: widget.foreground,
      filled: widget.filled,
      primary: true,
      prominent: widget.prominent,
      busy: widget.busy,
      busyLabel: widget.busyLabel,
      semanticsLabel: locked ? null : widget.semanticsLabel,
    );
  }
}
