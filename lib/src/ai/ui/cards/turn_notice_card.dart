import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/loop/driver_results.dart';
import '../../state/chat_session.dart';
import '../../state/chat_view/message_view.dart';

final _log = Logger('ai.turn_notice_card');

/// Trailing error-styled notice after the newest turn when a tool batch was
/// interrupted (app closed or store write failed) or a Stop could not be saved.
///
/// Only rendered on the newest turn; tapping [Thử lại] invokes
/// `ChatSessionController.retry()` and re-enables the button once
/// `DriverStarted.done` completes if the notice is still mounted.
class TurnNoticeCard extends ConsumerStatefulWidget {
  const TurnNoticeCard({super.key, required this.item});

  final ChatTurnNoticeItem item;

  @override
  ConsumerState<TurnNoticeCard> createState() => _TurnNoticeCardState();
}

class _TurnNoticeCardState extends ConsumerState<TurnNoticeCard> {
  /// A retry is on its way: a second tap must not start another.
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      final result = await ref.read(chatSessionProvider.notifier).retry();
      if (result is DriverStarted) {
        await result.done;
      }
    } on Object catch (e, s) {
      _log.warning('retry failed: ${e.runtimeType}', e, s);
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (icon, title, body) = switch (widget.item.kind) {
      TurnNoticeKind.interruptedByClose => (
        KIcons.refresh,
        l10n.aiChatErrCutOffTitle,
        l10n.aiChatErrCutOffBody,
      ),
      TurnNoticeKind.interruptedByCloseWithDropped => (
        KIcons.refresh,
        l10n.aiChatErrCutOffTitle,
        l10n.aiChatErrCutOffBodyActions,
      ),
      TurnNoticeKind.saveFailed => (
        KIcons.warning,
        l10n.aiChatErrSaveFailedTitle,
        l10n.aiChatErrSaveFailedBody,
      ),
      TurnNoticeKind.stopSaveFailed => (
        KIcons.warning,
        l10n.aiChatErrStopSaveFailedTitle,
        l10n.aiChatErrStopSaveFailedBody,
      ),
    };
    return KActionCard(
      tone: KActionCardTone.error,
      icon: icon,
      title: title,
      subtitle: body,
      actions: [
        KActionCardAction(
          label: l10n.aiChatMessagesRetry,
          onPressed: _retrying ? null : () => unawaited(_retry()),
        ),
      ],
    );
  }
}
