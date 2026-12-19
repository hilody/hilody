import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';

import 'card_harness.dart';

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
}
