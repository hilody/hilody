import '../conversation/ai_message.dart';
import '../conversation/parts.dart';
import '../output/ai_error_code.dart';
import '../output/chat_output_parser.dart';
import 'card_results.dart';

/// When a round already ended by item limit, write timeout, user stop or
/// oversize blob (for instance after a sibling skip threw and left a later
/// row `allowed`), returns the skip wording those open rows must receive
/// instead of running. Null for a normal round.
({String text, String? reason})? haltedRoundSkip(List<AiMessage> cards) {
  for (final c in cards) {
    if (isLimitToolRow(c) || resultTextOf(c) == limitSkippedText) {
      return (text: limitSkippedText, reason: null);
    }
  }
  for (final c in cards) {
    if (isInterruptedBarrier(c)) {
      return (text: interruptedSkippedText, reason: 'interrupted');
    }
  }
  for (final c in cards) {
    final text = resultTextOf(c);
    if (text == writeTimedOutText ||
        text == writeTimedOutBeforeChangeText ||
        text == writeStillRunningText ||
        c.parts.any((p) => p is ErrorPart && p.code == batchHaltedCode)) {
      return (text: writeStillRunningText, reason: null);
    }
  }
  for (final c in cards) {
    final text = resultTextOf(c);
    // Match only a ToolBatch stop (`writeStoppedBeforeChangeText`,
    // `confirm.reason == 'stopped'`, or `batchStoppedCode`), not a bare
    // `stoppedByUserText` from a switch's `skipOpen(onlyAllowed: true)`,
    // which leaves pending cards open for the user to allow afterwards.
    if (text == writeStoppedBeforeChangeText ||
        confirmOf(c)?.reason == 'stopped' ||
        c.parts.any((p) => p is ErrorPart && p.code == batchStoppedCode)) {
      return (text: stoppedByUserText, reason: 'stopped');
    }
  }
  for (final c in cards) {
    if (resultTextOf(c) == tooLargeSkippedText ||
        confirmOf(c)?.reason == AiErrorCode.tooLarge.wire) {
      return (text: tooLargeSkippedText, reason: AiErrorCode.tooLarge.wire);
    }
  }
  return null;
}

/// The error the model gets for a call the app refuses before it runs.
String refusalText(ChatCallRefusal refusal) => 'not run: ${refusal.modelText}';
