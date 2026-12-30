import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/tools/read_tools.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/domain/variables/variable_filler.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';

import '../../domain/tools/fake_tool_env.dart';

AiMessage _user(int id, List<AiPart> parts) => AiMessage(
  id: id,
  conversationId: 1,
  seq: id,
  role: AiMessageRole.user,
  parts: parts,
  state: AiMessageState.complete,
  createdAt: DateTime(2026, 11, 29),
);

void main() {
  group('tool results', () {
    AiMessage result(String tool, String json) => _user(1, [
      ToolResultPart(id: 'c', name: tool, content: [TextPart(json)]),
    ]);

    test('queue variable and get_queue exclude an unavailable song from knownTrackIds', () async {
      final env = fakeEnv(
        library: FakeLibrary(trackCount: 1, remoteIds: {2}),
        playback: FakePlayback(
          q: const QueueSnapshot(
            items: [
              QueueEntryRef(entryId: 900, trackId: 1),
              QueueEntryRef(entryId: 901, trackId: 2),
              QueueEntryRef(entryId: 902, trackId: 99),
            ],
            current: 0,
          ),
        ),
      );
      final filled = await fillVariables(
        text: '{{queue}}',
        env: env,
        groupEnabled: (_) => true,
        varBypass: false,
      ) as FillDone;
      final varIds = knownTrackIds([_user(1, filled.parts)]);
      expect(varIds, {1, 2});
      expect(varIds, isNot(contains(99)));

      final toolOutcome = await const GetQueueTool().run({}, env);
      expect(toolOutcome.isError, isFalse);
      final toolIds = knownTrackIds([result('get_queue', toolOutcome.text)]);
      expect(toolIds, {1, 2});
      expect(toolIds, isNot(contains(99)));
    });
  });
}
