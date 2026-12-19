import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/may_execute.dart';
import 'package:hilody/src/ai/ui/cards/skipped_card.dart';

import '../support/chat_ui_support.dart';
import 'card_harness.dart';

final _call = writeCall('create_playlist', {
  'name': 'Giống Lạc trôi',
  'trackIds': [1, 2, 3, 4, 5, 6],
});

const _nothing = 'Tạo playlist “Giống Lạc trôi” · 6 bài · không có gì thay đổi';

/// A call that did not run: [confirm] is its confirm part (none in Auto),
/// [text] what the model was told.
AiMessage _skipped(String text, {ConfirmPart? confirm}) => toolRow(
  2,
  state: AiMessageState.skipped,
  parts: [_call, ?confirm, errorResult(_call, text)],
);

ConfirmPart _confirm(ConfirmStatus status, {String? reason}) =>
    ConfirmPart(callId: _call.id, status: status, reason: reason);

void main() {
  final cases =
      <
        ({
          String name,
          AiMessage message,
          SkipReason reason,
          String title,
          String? why,
        })
      >[
        (
          name: 'declined by the user',
          message: _skipped(
            deniedByUserText,
            confirm: _confirm(ConfirmStatus.denied, reason: 'user'),
          ),
          reason: SkipReason.declined,
          title: 'Đã từ chối',
          why: null,
        ),
        (
          name: 'declined by a new message',
          message: _skipped(
            newMessageText,
            confirm: _confirm(ConfirmStatus.deniedByNewMessage),
          ),
          reason: SkipReason.declinedByNewMessage,
          title: 'Đã từ chối (bạn đã gửi tin khác)',
          why: null,
        ),
        (
          name: 'expired after 24 hours',
          message: _skipped(
            expiredText,
            confirm: _confirm(ConfirmStatus.expired),
          ),
          reason: SkipReason.expired,
          title: 'Đã hết hạn',
          why: 'Thẻ chờ quá 24 giờ. Muốn làm thì nhắn lại cho AI.',
        ),
        (
          name: 'refused by the check once the chat is read-only',
          message: _skipped(
            notAllowedNowText(ExecRefusal.readOnly),
            confirm: _confirm(
              ConfirmStatus.denied,
              reason: ExecRefusal.readOnly.code,
            ),
          ),
          reason: SkipReason.refusedNow,
          title: 'Đã từ chối: không còn được phép',
          why: 'Bạn đã chuyển cuộc này sang Chỉ đọc trước khi việc này chạy.',
        ),
        (
          name: 'refused because the tool group is off',
          message: _skipped(
            notAllowedNowText(ExecRefusal.groupOff),
            confirm: _confirm(
              ConfirmStatus.denied,
              reason: ExecRefusal.groupOff.code,
            ),
          ),
          reason: SkipReason.refusedNow,
          title: 'Đã từ chối: không còn được phép',
          why: 'Bạn đã tắt nhóm công cụ này trước khi việc này chạy.',
        ),
        (
          name: 'refused because the plugin changed',
          message: _skipped(
            notAllowedNowText(ExecRefusal.pluginChanged),
            confirm: _confirm(
              ConfirmStatus.denied,
              reason: ExecRefusal.pluginChanged.code,
            ),
          ),
          reason: SkipReason.refusedNow,
          title: 'Đã từ chối: không còn được phép',
          why: 'Plugin của cuộc này đã đổi trước khi việc này chạy.',
        ),
        (
          name: 'refused because the model changed',
          message: _skipped(
            notAllowedNowText(ExecRefusal.modelChanged),
            confirm: _confirm(
              ConfirmStatus.denied,
              reason: ExecRefusal.modelChanged.code,
            ),
          ),
          reason: SkipReason.refusedNow,
          title: 'Đã từ chối: không còn được phép',
          why: 'Model của cuộc này đã đổi trước khi việc này chạy.',
        ),
        (
          name: 'refused because the call changed after Allow',
          message: _skipped(
            notAllowedNowText(ExecRefusal.hashMismatch),
            confirm: _confirm(
              ConfirmStatus.denied,
              reason: ExecRefusal.hashMismatch.code,
            ),
          ),
          reason: SkipReason.refusedNow,
          title: 'Đã từ chối: không còn được phép',
          why: 'Việc này đã thay đổi sau khi bạn cho phép, nên Hilody không chạy.',
        ),
        (
          name: 'refused in Auto mode (no confirm part, read from the text)',
          message: _skipped(notAllowedNowText(ExecRefusal.groupOff)),
          reason: SkipReason.refusedNow,
          title: 'Đã từ chối: không còn được phép',
          why: 'Bạn đã tắt nhóm công cụ này trước khi việc này chạy.',
        ),
        (
          name: 'stopped by the user',
          message: _skipped(stoppedByUserText),
          reason: SkipReason.stopped,
          title: 'Không chạy: bạn đã dừng',
          why: null,
        ),
        (
          name: 'a waiting card stopped by the user',
          message: _skipped(
            stoppedByUserText,
            confirm: _confirm(ConfirmStatus.denied),
          ),
          reason: SkipReason.stopped,
          title: 'Không chạy: bạn đã dừng',
          why: null,
        ),
        (
          name: 'skipped after the item limit',
          message: _skipped(limitSkippedText),
          reason: SkipReason.itemLimit,
          title: 'Không chạy',
          why: 'AI đã đạt giới hạn thay đổi cho tin này.',
        ),
        (
          name: 'skipped because the chat grew too large',
          message: _skipped(
            tooLargeSkippedText,
            confirm: _confirm(ConfirmStatus.denied, reason: 'too_large'),
          ),
          reason: SkipReason.tooLarge,
          title: 'Không chạy',
          why: 'Cuộc này quá dài để gửi.',
        ),
        (
          name: 'skipped because an earlier action was interrupted (Auto)',
          message: _skipped(interruptedSkippedText),
          reason: SkipReason.interrupted,
          title: 'Không chạy',
          why: 'Việc trước trong lượt này bị gián đoạn.',
        ),
        (
          name: 'skipped because an earlier action was interrupted (Ask)',
          message: _skipped(
            interruptedSkippedText,
            confirm: _confirm(ConfirmStatus.denied, reason: 'interrupted'),
          ),
          reason: SkipReason.interrupted,
          title: 'Không chạy',
          why: 'Việc trước trong lượt này bị gián đoạn.',
        ),
        (
          name: 'skipped for a reason this build does not know',
          message: _skipped('not run: something new'),
          reason: SkipReason.other,
          title: 'Không chạy',
          why: null,
        ),
      ];

  for (final c in cases) {
    testWidgets('${c.name}: no actions', (tester) async {
      expect(skipReasonOf(c.message), c.reason);
      await pumpCard(tester, c.message);
      expect(find.text(c.title), findsOneWidget);
      expect(find.text(_nothing), findsOneWidget);
      if (c.why != null) expect(find.text(c.why!), findsOneWidget);
      expectNoButtons();
    });
  }

  test('the engine result wording maps to a reason in one place', () {
    expect(skipFromResultText(expiredText).reason, SkipReason.expired);
    expect(skipFromResultText(limitSkippedText).reason, SkipReason.itemLimit);
    expect(skipFromResultText(deniedByUserText).reason, SkipReason.declined);
    expect(
      skipFromResultText(interruptedSkippedText).reason,
      SkipReason.interrupted,
    );
    expect(skipFromResultText('not run: something new').reason, isNull);
    expect(skipFromResultText(null).reason, isNull);
    final refused = skipFromResultText(notAllowedNowText(ExecRefusal.groupOff));
    expect(refused.reason, SkipReason.refusedNow);
    expect(refused.refusal, ExecRefusal.groupOff);
  });

  testWidgets('a skipped read names the tool, not an action', (tester) async {
    final read = writeCall('search_library', {'query': 'v-pop'});
    final message = toolRow(
      2,
      state: AiMessageState.skipped,
      parts: [read, errorResult(read, stoppedByUserText)],
    );
    await pumpCard(tester, message);
    expect(find.text('Không chạy: bạn đã dừng'), findsOneWidget);
    expect(
      find.text('Tìm trong thư viện · không có gì thay đổi'),
      findsOneWidget,
    );
  });

  testWidgets(
    'interrupted confirm card keeps Không chạy (never Đã từ chối) after flatten',
    (tester) async {
      // After flattening, ToolCallPart and ToolResultPart are stripped and only
      // the ConfirmPart remains.
      final flattened = toolRow(
        2,
        state: AiMessageState.skipped,
        parts: [_confirm(ConfirmStatus.denied, reason: 'interrupted')],
      );
      expect(skipReasonOf(flattened), SkipReason.interrupted);
      await pumpCard(tester, flattened);
      expect(find.text('Không chạy'), findsOneWidget);
      expect(find.text('Đã từ chối'), findsNothing);
      expectNoButtons();
    },
  );

  testWidgets(
    'interrupted card after an earlier unknown call names the earlier action',
    (tester) async {
      final firstCall = writeCall('queue_tracks', {
        'trackIds': [1, 2],
      }, id: 't1-r1-1');
      final secondCall = writeCall('create_playlist', {
        'name': 'Giống Blinding Lights',
        'trackIds': [1, 2, 3, 4, 5, 6],
      }, id: 't1-r1-2');
      final assistant = chatMessage(
        2,
        role: AiMessageRole.assistant,
        state: AiMessageState.complete,
        parts: [firstCall, secondCall],
      );
      final unknown = toolRow(
        3,
        state: AiMessageState.unknown,
        parts: [firstCall],
      );
      final skipped = toolRow(
        4,
        state: AiMessageState.skipped,
        parts: [secondCall, errorResult(secondCall, interruptedSkippedText)],
      );
      await pumpCard(
        tester,
        skipped,
        messages: [userRow(1), assistant, unknown, skipped],
      );
      expect(find.text('Không chạy'), findsOneWidget);
      expect(
        find.text('Việc trước trong lượt này bị gián đoạn.'),
        findsOneWidget,
      );
      expectNoButtons();
    },
  );

  testWidgets(
    'D5 interrupted card with no prior interrupted call names Hilody closing',
    (tester) async {
      final firstCall = writeCall('queue_tracks', {
        'trackIds': [1, 2],
      }, id: 't1-r1-1');
      final secondCall = writeCall('create_playlist', {
        'name': 'Dua Lipa mix',
        'trackIds': [1, 2, 3, 4, 5],
      }, id: 't1-r1-2');
      final assistant = chatMessage(
        2,
        role: AiMessageRole.assistant,
        state: AiMessageState.complete,
        parts: [firstCall, secondCall],
      );
      final done = toolRow(
        3,
        state: AiMessageState.done,
        parts: [
          firstCall,
          ToolResultPart(
            id: firstCall.id,
            name: firstCall.name,
            content: const [TextPart('{"queued":2}')],
          ),
        ],
      );
      final skipped = toolRow(
        4,
        state: AiMessageState.skipped,
        parts: [
          secondCall,
          ConfirmPart(
            callId: secondCall.id,
            status: ConfirmStatus.denied,
            reason: 'interrupted',
          ),
          errorResult(secondCall, interruptedSkippedText),
        ],
      );
      await pumpCard(
        tester,
        skipped,
        messages: [userRow(1), assistant, done, skipped],
      );
      expect(find.text('Không chạy'), findsOneWidget);
      expect(find.text('Lượt bị gián đoạn khi đóng Hilody.'), findsOneWidget);
      expectNoButtons();
    },
  );

  testWidgets(
    'quarantined card with missing call part (callOf == null) renders cleanly',
    (tester) async {
      final quarantined = toolRow(
        2,
        state: AiMessageState.skipped,
        parts: const [
          UnknownPart({'t': 'tool_call', 'id': 'c1', 'name': 'write_a'}),
        ],
      );
      expect(callOf(quarantined), isNull);
      expect(skipReasonOf(quarantined), SkipReason.other);
      await pumpCard(tester, quarantined);
      expect(find.text('Không chạy'), findsOneWidget);
      expectNoButtons();
    },
  );
}
