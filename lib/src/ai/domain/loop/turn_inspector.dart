import '../../../plugins/domain/package/chat_spec.dart';
import '../conversation/ai_message.dart';
import '../output/chat_outcome.dart';
import 'card_answers.dart';
import 'card_results.dart';
import 'chat_loop.dart';
import 'loop_actions.dart';
import 'loop_context.dart';
import 'loop_state.dart';

/// Reads the stored latest turn and reports what the chat is doing, without
/// running anything. Used when a conversation opens and after a change made
/// outside a flight.
class TurnInspector {
  const TurnInspector({
    required this.ctx,
    required this.loop,
    required this.cards,
    required this.blocked,
    required this.epoch,
    required this.setState,
    required this.setView,
    required this.report,
  });

  final LoopContext ctx;
  final ChatLoop loop;
  final CardAnswers cards;

  /// Whether a flight, recovery, uncommitted Stop, queued Stop, or disposal
  /// owns the state now.
  final bool Function() blocked;

  /// Monotonic counter incremented on every flight start, Stop, or disposal so
  /// an inspection whose snapshot was taken earlier discards its publication.
  final int Function() epoch;
  final void Function(TurnState state) setState;
  final void Function(ChatOutcomeView? view) setView;
  final void Function(Object error, StackTrace stack) report;

  bool _stale(int startEpoch) => blocked() || epoch() != startEpoch;

  /// Sets the turn state from the store. Cards past 24 hours are marked
  /// expired. Returns what a tap could do next; null when blocked or
  /// superseded by a flight or Stop.
  Future<LoopAction?> inspect() async {
    if (blocked()) return null;
    final startEpoch = epoch();
    try {
      var action = await _peek(startEpoch);
      if (action == null) return null;
      if (action is ExpireCards) {
        final snap = await ctx.snapshot();
        if (_stale(startEpoch)) return null;
        if (snap != null) {
          await cards.expire(snap, action.cardIds);
          if (_stale(startEpoch)) return null;
          action = await _peek(startEpoch);
        }
      }
      return action;
    } on Object catch (e, s) {
      report(e, s);
      return const Done();
    }
  }

  Future<LoopAction?> _peek(int startEpoch) async {
    final snap = await ctx.snapshot();
    if (_stale(startEpoch)) return null;
    final transcript = snap?.transcript;
    if (snap == null || transcript == null) {
      if (_stale(startEpoch)) return null;
      setState(TurnState.idle);
      return const Done();
    }
    final plugin = await ctx.env.plugin(snap.conversation);
    if (_stale(startEpoch)) return null;
    final settings = await ctx.env.settings();
    if (_stale(startEpoch)) return null;
    final action = loop.next(
      transcript,
      settings,
      plugin?.capabilities ?? const ChatCapabilities(),
      armed: false,
      now: ctx.now(),
    );
    final last = transcript.assistants.lastOrNull;
    if (_stale(startEpoch)) return null;
    if (action is Done && action.limitReached) {
      setView(limitReachedView);
      setState(TurnState.error);
    } else if (action is Done && action.tooLarge) {
      setView(tooLargeView);
      setState(TurnState.error);
    } else {
      setState(switch (action) {
        AwaitConfirms() => TurnState.awaitingConfirm,
        _ when last != null && last.state == AiMessageState.error =>
          TurnState.error,
        _ => TurnState.idle,
      });
    }
    return action;
  }
}
