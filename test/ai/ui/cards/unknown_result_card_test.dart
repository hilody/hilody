import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/domain/tools/read_tools.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/domain/tools/write_tools.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/ui/cards/sent_line.dart';

import 'card_harness.dart';

class _ProWriteTool extends AiTool {
  const _ProWriteTool();

  @override
  String get name => 'pro_tag_tracks';
  @override
  String get description => 'Updates track tags.';
  @override
  AiToolGroup get group => AiToolGroup.queueEdit;
  @override
  ToolRisk get risk => ToolRisk.write;
  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': <String, Object?>{},
  };

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async =>
      const ToolOutcome.ok('{}');
}

AiMessage _unknown(ToolCallPart call, {String? result}) => toolRow(
  2,
  state: AiMessageState.unknown,
  parts: [call, ?(result == null ? null : errorResult(call, result))],
);

void main() {
  testWidgets('a write cut off by closing the app: no actions', (tester) async {
    final call = writeCall('queue_tracks', {
      'trackIds': [1, 2, 3, 4, 5, 6, 7, 8],
    });
    await pumpCard(tester, _unknown(call));
    expect(
      find.text('Không rõ kết quả: thêm 8 bài vào hàng đợi'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Hilody bị đóng khi việc này đang chạy nên không biết đã xong chưa. '
        'Xem Hàng đợi trước khi nhờ AI làm lại.',
      ),
      findsOneWidget,
    );
    expectNoButtons();
  });

  testWidgets('a write that timed out says so and points at the playlist', (
    tester,
  ) async {
    final call = writeCall('add_to_playlist', {
      'playlistId': 3,
      'trackIds': [1, 2],
    });
    await pumpCard(tester, _unknown(call, result: writeTimedOutText));
    expect(
      find.text('Không rõ kết quả: thêm 2 bài vào playlist'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Việc này chạy quá lâu nên không biết đã xong chưa. '
        'Xem playlist trước khi nhờ AI làm lại.',
      ),
      findsOneWidget,
    );
    expectNoButtons();
  });

  testWidgets('live save failure uses neutral interrupted wording (state 3)', (
    tester,
  ) async {
    final call = writeCall('queue_tracks', {
      'trackIds': [1, 2, 3, 4, 5],
    });
    final row = _unknown(call);
    await pumpCard(
      tester,
      row,
      messages: [userRow(1), row],
      view: internalErrorView,
    );
    expect(
      find.text('Không rõ kết quả: thêm 5 bài vào hàng đợi'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Việc này bị gián đoạn, không rõ đã xong chưa. '
        'Xem Hàng đợi trước khi nhờ AI làm lại.',
      ),
      findsOneWidget,
    );
    expectNoButtons();
  });

  testWidgets(
    'a read tool unknown after live save failure omits queue advice',
    (tester) async {
      final call = writeCall('search_library', {'query': 'synth-pop'});
      final row = _unknown(call);
      await pumpCard(
        tester,
        row,
        messages: [userRow(1), row],
        view: internalErrorView,
      );
      expect(find.text('Không rõ kết quả: Tìm trong thư viện'), findsOneWidget);
      expect(
        find.text('Việc này bị gián đoạn, không rõ đã xong chưa.'),
        findsOneWidget,
      );
      expect(find.textContaining('Xem Hàng đợi'), findsNothing);
      expectNoButtons();
    },
  );

  testWidgets(
    'F6: a non-listed write tool registered with ToolRisk.write keeps the '
    'check-before-retrying hint',
    (tester) async {
      final call = writeCall('pro_tag_tracks', const {});
      final row = _unknown(call);
      await pumpCard(
        tester,
        row,
        messages: [userRow(1), row],
        extra: [
          aiToolRegistryProvider.overrideWithValue(
            AiToolRegistry([
              readToolProvider,
              writeToolProvider,
              const BuiltinToolProvider([_ProWriteTool()]),
            ]),
          ),
        ],
      );
      expect(find.text('Không rõ kết quả: pro_tag_tracks'), findsOneWidget);
      expect(
        find.text(
          'Hilody bị đóng khi việc này đang chạy nên không biết đã xong chưa. '
          'Xem Hàng đợi trước khi nhờ AI làm lại.',
        ),
        findsOneWidget,
      );
      expectNoButtons();
    },
  );

  testWidgets('a tool that is not a source tool shows no sent line', (
    tester,
  ) async {
    final call = writeCall('web_lookup', const {});
    final row = toolRow(
      2,
      state: AiMessageState.unknown,
      parts: [
        call,
        SentPart(callId: call.id, state: SentState.started),
      ],
    );
    await pumpCard(tester, row, messages: [userRow(1), row]);

    expect(find.byType(SentLine), findsNothing);
    expectNoButtons();
  });

  testWidgets(
    'restart-recovered source read shows read-closed body, Có thể đã gửi line, and no queue advice',
    (tester) async {
      final call = writeCall('browse_source', {'page': 'album', 'ref': 'a1.0'});
      final row = toolRow(
        2,
        state: AiMessageState.unknown,
        parts: [
          call,
          SentPart(
            callId: call.id,
            state: SentState.started,
            installId: 'yt',
            source: 'YouTube',
            runs: const [
              SentRun(
                script: 'album',
                fields: [
                  SentField(label: 'album id', value: 'raw_yt_album_42'),
                  SentField(label: 'title', value: 'Divide'),
                ],
              ),
            ],
          ),
        ],
      );
      await pumpCard(tester, row, messages: [userRow(1), row]);

      expect(find.text('Không rõ kết quả: album trên YouTube'), findsOneWidget);
      expect(
        find.text('Hilody bị đóng khi việc này đang chạy.'),
        findsOneWidget,
      );
      expect(find.textContaining('Xem Hàng đợi'), findsNothing);
      expect(find.textContaining('Xem playlist'), findsNothing);
      expect(
        find.text('Có thể đã gửi mã album “Divide” tới YouTube'),
        findsOneWidget,
      );
      expect(find.textContaining('raw_yt_album_42'), findsNothing);
      expectNoButtons();
    },
  );
}
