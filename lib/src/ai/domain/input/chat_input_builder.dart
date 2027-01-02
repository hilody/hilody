import '../../../plugins/domain/package/chat_spec.dart';
import '../conversation/parts.dart' show skillToolScope;
import '../loop/loop_ports.dart';
import '../tools/ai_tool.dart';
import '../tools/web_search_port.dart';
import 'byte_budget.dart';
import 'history_turns.dart';

/// Result of building one request.
sealed class ChatInputResult {
  const ChatInputResult();
}

final class ChatInputBuilt extends ChatInputResult {
  const ChatInputBuilt(this.input, {required this.bytes});

  /// The plugin's `input` object (chat contract), ready for `jsonEncode`.
  final Map<String, Object?> input;
  final int bytes;
}

/// Nothing is left to trim and the request still does not fit: the chat gets
/// the `too_large` card.
final class ChatInputTooLarge extends ChatInputResult {
  const ChatInputTooLarge({required this.bytes, required this.limit});

  final int bytes;
  final int limit;
}

/// A request never ends with an assistant turn (Gemini answers 400, Claude
/// rejects prefill): the cut-off partial text of a failed round is dropped, so
/// Retry asks again from the last user or tool message. A turn with calls stays.
List<Map<String, Object?>> dropTrailingPlainAssistant(
  List<Map<String, Object?>> messages,
) {
  var end = messages.length;
  while (end > 0 && _isPlainAssistant(messages[end - 1])) {
    end--;
  }
  return end == messages.length ? messages : messages.sublist(0, end);
}

bool _isPlainAssistant(Map<String, Object?> m) =>
    m['role'] == 'assistant' &&
    !(m['parts']! as List<Object?>).any(
      (p) => p is Map && p['type'] == 'tool_call',
    );

enum _Mode { whole, flat, dropped, userOnly }

/// Builds the input of one round.
///
/// [history] is every stored row of the conversation in `seq` order, the
/// current turn last (its user message is the one just sent). [tools] are
/// the tools of this request (`offeredTools`); [finalRound] sends the same
/// tools with `toolChoice: "none"`.
///
/// Older turns are sent whole only while [binding] matches the plugin
/// install, generation, version and model they were written with, else
/// flattened to text. While the current turn's skill narrows the tools, so is an
/// older turn that called a tool this request does not offer: a provider may
/// refuse calls to tools it is not given, and a model may go on calling them.
/// An older turn that searched the web is always flattened: text of a web page
/// must not be read again by a later turn, which could act on it.
/// When the input is over the limit, trimming goes:
/// flatten the oldest turns, drop the oldest turns (the first user message
/// stays), elide the oldest tool-result contents of the current turn (calls,
/// results and blobs stay as pairs), then [ChatInputTooLarge]. A turn is
/// always whole or flattened: a blob never loses its calls, nor the reverse.
ChatInputResult buildChatInput({
  required ChatBinding binding,
  required List<HistoryRow> history,
  required List<AiTool> tools,
  required ChatCapabilities capabilities,
  required String system,
  required String boundary,
  bool finalRound = false,
  int? maxOutputTokens,
}) {
  final turns = groupTurns(history);
  final limit = chatInputByteLimit(
    context: capabilities.context,
    maxOutputTokens: maxOutputTokens,
  );
  final offered = capabilities.tools ? tools : const <AiTool>[];
  final offeredNames = {for (final t in offered) t.name};
  final current = turns.length - 1;
  // Only then: a chat without such a skill keeps its calls and results.
  final narrowed =
      turns.isNotEmpty &&
      skillToolScope(turns[current].user.message.parts) != null;
  final toolNames = narrowed ? [...offeredNames] : null;
  final modes = [
    for (final (i, t) in turns.indexed)
      t.isWholeFor(binding) &&
              (i == current ||
                  (!t.calls(webSearchToolName) &&
                      (!narrowed || t.callsOnly(offeredNames))))
          ? _Mode.whole
          : _Mode.flat,
  ];
  final elidable = turns.isEmpty || modes[current] != _Mode.whole
      ? const <String>[]
      : elidableResultIds(turns[current]);
  var elideCount = 0;

  Map<String, Object?> assemble() {
    final messages = <Map<String, Object?>>[];
    for (var i = 0; i < turns.length; i++) {
      final mode = modes[i];
      if (mode == _Mode.dropped) continue;
      messages.addAll(
        wireTurn(
          turns[i],
          whole: mode == _Mode.whole,
          skillBoundary: i == current ? boundary : null,
          skillToolNames: i == current ? toolNames : null,
          elided: i == current ? elidable.take(elideCount).toSet() : const {},
          userOnly: mode == _Mode.userOnly,
        ),
      );
    }
    return {
      'v': 1,
      'model': binding.model,
      'system': system,
      'boundary': boundary,
      'messages': dropTrailingPlainAssistant(mergeSameRole(messages)),
      'tools': [for (final t in offered) t.toWire()],
      'toolChoice': finalRound ? 'none' : 'auto',
      'options': {'maxOutputTokens': maxOutputTokens},
    };
  }

  // The exact size of the first try, merges of same-role neighbours
  // included. Most requests end here.
  var input = assemble();
  var bytes = jsonByteLength(input);
  // A turn that is still running is never flattened: its blob did not fit,
  // so the request cannot carry it (the loop ends such a turn after the round
  // that stored the marker).
  if (turns.isNotEmpty && turns[current].hasOversizeBlob) {
    return ChatInputTooLarge(bytes: bytes, limit: limit);
  }
  if (bytes <= limit) return ChatInputBuilt(input, bytes: bytes);

  // Trimming works on sizes: each turn is encoded once per mode and the total
  // is a sum, so a long chat is not re-encoded for every step. The sum is an
  // upper bound of the exact size (merging neighbours only shortens it).
  final base = jsonByteLength({...input, 'messages': const <Object?>[]});
  final cache = <(int, _Mode), int>{};
  int sizeOf(int i, _Mode mode) => cache[(i, mode)] ??= mode == _Mode.dropped
      ? 0
      : [
          for (final m in wireTurn(
            turns[i],
            whole: mode == _Mode.whole,
            skillBoundary: i == current ? boundary : null,
            skillToolNames: i == current ? toolNames : null,
            userOnly: mode == _Mode.userOnly,
          ))
            jsonByteLength(m) + 1,
        ].fold(0, (a, b) => a + b);
  final savings = [
    for (final id in elidable) elisionSaving(turns[current], id),
  ];
  // Kept up to date by the difference of each step: summing every turn again
  // per step would be quadratic in the length of the chat.
  var total = base;
  for (var i = 0; i < turns.length; i++) {
    total += sizeOf(i, modes[i]);
  }
  void setMode(int i, _Mode mode) {
    total += sizeOf(i, mode) - sizeOf(i, modes[i]);
    modes[i] = mode;
  }

  bool fits() => total <= limit;

  // 1. Flatten the oldest older turns that still carry tool data.
  for (var i = 0; i < current && !fits(); i++) {
    if (modes[i] == _Mode.whole && turns[i].hasToolData) setMode(i, _Mode.flat);
  }
  // 2. Drop the oldest turns, keeping the first user message.
  for (var i = 1; i < current && !fits(); i++) {
    setMode(i, _Mode.dropped);
  }
  if (!fits() && current > 0) setMode(0, _Mode.userOnly);
  // 3. Elide the oldest tool results of the current turn.
  while (!fits() && elideCount < elidable.length) {
    total -= savings[elideCount++];
  }

  input = assemble();
  bytes = jsonByteLength(input);
  if (bytes > limit) return ChatInputTooLarge(bytes: bytes, limit: limit);
  return ChatInputBuilt(input, bytes: bytes);
}
