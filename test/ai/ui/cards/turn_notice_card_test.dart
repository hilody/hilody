import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/driver_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/state/chat_view/card_view.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';
import 'package:hilody/src/ai/ui/cards/turn_notice_card.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/chat_list_harness.dart';
import '../support/chat_ui_support.dart';
import 'card_harness.dart';

const _vi = Locale('vi');

AiMessage _roundAssistant(
  int id,
  List<ToolCallPart> calls, {
  String text = '',
}) => AiMessage(
  id: id,
  conversationId: 1,
  seq: id,
  role: AiMessageRole.assistant,
  parts: [if (text.isNotEmpty) TextPart(text), ...calls],
  state: AiMessageState.complete,
  createdAt: DateTime(2026, 12, 18, 21, 30),
  installId: cardPluginId,
  model: 'claude-sonnet-4-5',
);

AiMessage _doneWrite(
  int id,
  ToolCallPart call, {
  List<AiPart> extra = const [],
}) => toolRow(
  id,
  state: AiMessageState.done,
  parts: [
    call,
    ToolResultPart(
      id: call.id,
      name: call.name,
      content: const [TextPart('{"ok":true}')],
    ),
    DonePart(callId: call.id, added: songsOf(3)),
    ...extra,
  ],
);

void main() {
  final queueCall = writeCall('queue_tracks', {
    'trackIds': [1, 2, 3, 4, 5],
  }, id: 't1-r1-1');
  final playlistCall = writeCall('create_playlist', {
    'name': 'Dua Lipa mix',
    'trackIds': [1, 2, 3, 4, 5],
  }, id: 't1-r1-2');

  group('turnNoticeOf and chatItemsOf', () {
    test('last-call crash after restart produces interruptedByClose notice '
        'without changing turnEdgesOf or existing card keys (RC-10)', () {
      final messages = [
        userRow(1),
        _roundAssistant(2, [queueCall]),
        toolRow(3, state: AiMessageState.unknown, parts: [queueCall]),
      ];

      expect(turnNoticeOf(messages), TurnNoticeKind.interruptedByClose);
      expect(turnEdgesOf(messages), (latestUserSeq: 1, newestSeq: 3));

      final items = chatItemsOf(messages);
      expect(items.map((i) => i.runtimeType).toList(), [
        ChatUserItem,
        ChatCardItem,
        ChatTurnNoticeItem,
      ]);
      final notice = items.last as ChatTurnNoticeItem;
      expect(notice.kind, TurnNoticeKind.interruptedByClose);
      expect(notice.message.id, 3);

      // Crash on the last call of a multi-call round also drops no later action.
      final lastOfTwo = [
        userRow(1),
        _roundAssistant(2, [queueCall, playlistCall]),
        _doneWrite(3, queueCall),
        toolRow(4, state: AiMessageState.unknown, parts: [playlistCall]),
      ];
      expect(turnNoticeOf(lastOfTwo), TurnNoticeKind.interruptedByClose);
    });

    test(
      'D5/D6 interrupted skipped card produces interruptedByCloseWithDropped',
      () {
        final messages = [
          userRow(1),
          _roundAssistant(2, [queueCall, playlistCall]),
          _doneWrite(3, queueCall),
          toolRow(
            4,
            state: AiMessageState.skipped,
            parts: [
              playlistCall,
              ConfirmPart(
                callId: playlistCall.id,
                status: ConfirmStatus.denied,
                reason: 'interrupted',
              ),
              errorResult(playlistCall, interruptedSkippedText),
            ],
          ),
        ];
        expect(
          turnNoticeOf(messages),
          TurnNoticeKind.interruptedByCloseWithDropped,
        );
      },
    );

    test(
      'live internalErrorView with interrupted barrier produces saveFailed',
      () {
        final messages = [
          userRow(1),
          _roundAssistant(2, [queueCall, playlistCall]),
          toolRow(3, state: AiMessageState.running, parts: [queueCall]),
          toolRow(4, state: AiMessageState.allowed, parts: [playlistCall]),
        ];
        expect(
          turnNoticeOf(messages, saveFailed: true),
          TurnNoticeKind.saveFailed,
        );
        // While actively running tools, no notice appears.
        expect(turnNoticeOf(messages, runningTools: true), isNull);
      },
    );

    test('failed Stop with no interrupted barrier produces stopSaveFailed, '
        'while in-flight Stop without failure produces no notice (F2)', () {
      final messages = [
        userRow(1),
        _roundAssistant(2, [queueCall]),
        toolRow(
          3,
          state: AiMessageState.pending,
          parts: [
            queueCall,
            ConfirmPart(callId: queueCall.id, status: ConfirmStatus.pending),
          ],
        ),
      ];
      expect(turnNoticeOf(messages, hasStopDebt: true), isNull);
      expect(
        turnNoticeOf(messages, saveFailed: true, hasStopDebt: true),
        TurnNoticeKind.stopSaveFailed,
      );
    });

    test(
      'failed Stop with an interrupted barrier still uses saveFailed (D4)',
      () {
        final messages = [
          userRow(1),
          _roundAssistant(2, [queueCall, playlistCall]),
          toolRow(3, state: AiMessageState.unknown, parts: [queueCall]),
          toolRow(4, state: AiMessageState.allowed, parts: [playlistCall]),
        ];
        expect(
          turnNoticeOf(messages, saveFailed: true, hasStopDebt: true),
          TurnNoticeKind.saveFailed,
        );
      },
    );

    test('limit, too_large, plugin_removed, clean timeout, clean stop, '
        'flattened round, later assistant, and older turn show no notice', () {
      final limit = [
        userRow(1),
        _roundAssistant(2, [queueCall]),
        toolRow(
          3,
          state: AiMessageState.error,
          parts: [
            queueCall,
            errorResult(queueCall, limitSkippedText),
            const ErrorPart(code: limitReachedCode, kind: 'invalidResponse'),
          ],
        ),
      ];
      expect(turnNoticeOf(limit, saveFailed: true), isNull);

      final tooLarge = [
        userRow(1),
        failedRow(2, code: 'too_large', kind: 'invalidResponse'),
        toolRow(
          3,
          state: AiMessageState.skipped,
          parts: [playlistCall, errorResult(playlistCall, tooLargeSkippedText)],
        ),
      ];
      expect(turnNoticeOf(tooLarge, saveFailed: true), isNull);

      final pluginRemoved = [
        userRow(1),
        failedRow(2, code: 'plugin_removed', state: AiMessageState.stopped),
        toolRow(
          3,
          state: AiMessageState.skipped,
          parts: [
            playlistCall,
            errorResult(playlistCall, interruptedSkippedText),
          ],
        ),
      ];
      expect(turnNoticeOf(pluginRemoved, saveFailed: true), isNull);

      final cleanTimeout = [
        userRow(1),
        _roundAssistant(2, [queueCall, playlistCall]),
        toolRow(
          3,
          state: AiMessageState.unknown,
          parts: [queueCall, errorResult(queueCall, writeTimedOutText)],
        ),
        toolRow(
          4,
          state: AiMessageState.skipped,
          parts: [
            playlistCall,
            errorResult(playlistCall, writeStillRunningText),
          ],
        ),
      ];
      expect(turnNoticeOf(cleanTimeout), isNull);

      final cleanStop = [
        userRow(1),
        _roundAssistant(2, [queueCall, playlistCall]),
        _doneWrite(
          3,
          queueCall,
          extra: const [ErrorPart(code: batchStoppedCode, kind: 'stopped')],
        ),
        toolRow(
          4,
          state: AiMessageState.skipped,
          parts: [playlistCall, errorResult(playlistCall, stoppedByUserText)],
        ),
      ];
      expect(turnNoticeOf(cleanStop), isNull);

      final flattened = [
        userRow(1),
        chatMessage(2, state: AiMessageState.complete, parts: const []),
        toolRow(3, state: AiMessageState.unknown, parts: const []),
      ];
      expect(turnNoticeOf(flattened), isNull);

      final withLaterAssistant = [
        userRow(1),
        _roundAssistant(2, [queueCall]),
        toolRow(3, state: AiMessageState.unknown, parts: [queueCall]),
        chatMessage(4, parts: const [TextPart('Đã xong.')]),
      ];
      expect(turnNoticeOf(withLaterAssistant), isNull);

      final olderTurn = [
        userRow(1),
        _roundAssistant(2, [queueCall]),
        toolRow(3, state: AiMessageState.unknown, parts: [queueCall]),
        userRow(4),
        chatMessage(5, parts: const [TextPart('Tiếp theo.')]),
      ];
      expect(turnNoticeOf(olderTurn), isNull);
    });
  });

  group('in ChatMessageList', () {
    testWidgets('crash mid-batch renders unknown (closed), skipped (prior), '
        'and crash notice with Thử lại at the end', (tester) async {
      final setup = await pumpChatList(tester, locale: _vi);
      await setup.setMessages(tester, [
        userRow(1),
        _roundAssistant(2, [queueCall, playlistCall]),
        toolRow(3, state: AiMessageState.unknown, parts: [queueCall]),
        toolRow(
          4,
          state: AiMessageState.skipped,
          parts: [
            playlistCall,
            errorResult(playlistCall, interruptedSkippedText),
          ],
        ),
      ]);

      expect(
        find.text('Không rõ kết quả: thêm 5 bài vào hàng đợi'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Hilody bị đóng khi việc này đang chạy nên không biết đã xong chưa. '
          'Xem Hàng đợi trước khi nhờ AI làm lại.',
        ),
        findsOneWidget,
      );
      expect(find.text('Không chạy'), findsOneWidget);
      expect(
        find.text('Việc trước trong lượt này bị gián đoạn.'),
        findsOneWidget,
      );
      expect(find.byType(TurnNoticeCard), findsOneWidget);
      expect(find.text('Lượt trả lời bị ngắt khi đóng Hilody'), findsOneWidget);
      expect(
        find.text(
          'Các việc còn lại không chạy. Hilody không tự gửi lại khi mở; '
          'bấm Thử lại để AI làm tiếp.',
        ),
        findsOneWidget,
      );
      expect(find.text('Thử lại'), findsOneWidget);

      final noticeCard = tester.widget<KActionCard>(
        find.descendant(
          of: find.byType(TurnNoticeCard),
          matching: find.byType(KActionCard),
        ),
      );
      expect(noticeCard.icon, KIcons.refresh);
      expect(noticeCard.tone, KActionCardTone.error);

      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      expect(setup.session.calls, contains('retry'));

      // Once retry appends a later assistant row, the notice disappears.
      await setup.setMessages(tester, [
        userRow(1),
        _roundAssistant(2, [queueCall, playlistCall]),
        toolRow(3, state: AiMessageState.unknown, parts: [queueCall]),
        toolRow(
          4,
          state: AiMessageState.skipped,
          parts: [
            playlistCall,
            errorResult(playlistCall, interruptedSkippedText),
          ],
        ),
        chatMessage(5, parts: const [TextPart('Mình đã tiếp tục.')]),
      ]);
      expect(find.byType(TurnNoticeCard), findsNothing);
    });

    testWidgets(
      'last-call crash after restart keeps the 25/11 cut-off body when no '
      'action was dropped (RC-10, F4)',
      (tester) async {
        final setup = await pumpChatList(tester, locale: _vi);
        await setup.setMessages(tester, [
          userRow(1),
          _roundAssistant(2, [queueCall]),
          toolRow(3, state: AiMessageState.unknown, parts: [queueCall]),
        ]);

        expect(
          find.text('Không rõ kết quả: thêm 5 bài vào hàng đợi'),
          findsOneWidget,
        );
        expect(find.byType(TurnNoticeCard), findsOneWidget);
        expect(
          find.text('Lượt trả lời bị ngắt khi đóng Hilody'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Phần đã nhận vẫn ở trên. Hilody không tự gửi lại khi mở; '
            'bấm Thử lại để AI làm tiếp.',
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('Các việc còn lại không chạy'),
          findsNothing,
        );
        expect(find.text('Thử lại'), findsOneWidget);
      },
    );

    testWidgets('D5 restart shows Hilody-closed reason and crash notice', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, locale: _vi);
      await setup.setMessages(tester, [
        userRow(1),
        _roundAssistant(2, [queueCall, playlistCall]),
        _doneWrite(3, queueCall),
        toolRow(
          4,
          state: AiMessageState.skipped,
          parts: [
            playlistCall,
            ConfirmPart(
              callId: playlistCall.id,
              status: ConfirmStatus.denied,
              reason: 'interrupted',
            ),
            errorResult(playlistCall, interruptedSkippedText),
          ],
        ),
      ]);

      expect(find.text('Không chạy'), findsOneWidget);
      expect(find.text('Lượt bị gián đoạn khi đóng Hilody.'), findsOneWidget);
      expect(find.byType(TurnNoticeCard), findsOneWidget);
      expect(find.text('Lượt trả lời bị ngắt khi đóng Hilody'), findsOneWidget);
    });

    testWidgets('live save failure renders neutral unknown (no spinner), '
        'auto waiting card as Không chạy, and save-failure notice', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, locale: _vi);
      setup.session.setTurn(TurnState.error);
      setup.session.setView(internalErrorView);
      await setup.setMessages(tester, [
        userRow(1),
        _roundAssistant(2, [queueCall, playlistCall]),
        toolRow(3, state: AiMessageState.running, parts: [queueCall]),
        toolRow(4, state: AiMessageState.allowed, parts: [playlistCall]),
      ]);

      expect(find.byType(CircularProgressIndicator), findsNothing);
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
      expect(find.text('Không chạy'), findsOneWidget);
      expect(
        find.text('Việc trước trong lượt này bị gián đoạn.'),
        findsOneWidget,
      );
      expect(find.byType(TurnNoticeCard), findsOneWidget);
      expect(
        find.text('Hilody chưa lưu được kết quả của việc vừa làm'),
        findsOneWidget,
      );
      expect(
        find.text('Các việc còn lại không chạy. Bấm Thử lại để AI làm tiếp.'),
        findsOneWidget,
      );
      final noticeCard = tester.widget<KActionCard>(
        find.descendant(
          of: find.byType(TurnNoticeCard),
          matching: find.byType(KActionCard),
        ),
      );
      expect(noticeCard.icon, KIcons.warning);
      expect(noticeCard.tone, KActionCardTone.error);
    });

    testWidgets('req 6: failed Stop shows Stop wording and warning icon', (
      tester,
    ) async {
      final setup = await pumpChatList(
        tester,
        locale: _vi,
        extra: [
          chatConfirmPreviewProvider.overrideWith((ref, c) async => null),
        ],
      );
      setup.session.setTurn(TurnState.error);
      setup.session.setView(internalErrorView);
      setup.session.setStopDebt(true);
      await setup.setMessages(tester, [
        userRow(1),
        _roundAssistant(2, [queueCall]),
        toolRow(
          3,
          state: AiMessageState.pending,
          parts: [
            queueCall,
            ConfirmPart(callId: queueCall.id, status: ConfirmStatus.pending),
          ],
        ),
      ]);

      expect(find.byType(TurnNoticeCard), findsOneWidget);
      expect(find.text('Hilody chưa lưu được lệnh Dừng'), findsOneWidget);
      expect(
        find.text('Các việc còn lại không chạy. Bấm Thử lại để lưu lại.'),
        findsOneWidget,
      );
      expect(find.textContaining('AI làm tiếp'), findsNothing);
      final noticeCard = tester.widget<KActionCard>(
        find.descendant(
          of: find.byType(TurnNoticeCard),
          matching: find.byType(KActionCard),
        ),
      );
      expect(noticeCard.icon, KIcons.warning);
      expect(noticeCard.tone, KActionCardTone.error);
      // Pending card buttons are disabled while Stop debt is set.
      expect(
        tester.getSemantics(find.text('Cho phép')),
        isSemantics(isEnabled: false),
      );
      expect(
        tester.getSemantics(find.text('Từ chối')),
        isSemantics(isEnabled: false),
      );
    });

    testWidgets('limit / too_large / plugin_removed with trailing tool rows '
        'show no extra TurnNoticeCard', (tester) async {
      final setup = await pumpChatList(tester, locale: _vi);
      setup.session.setTurn(TurnState.error);

      // Limit
      setup.session.setView(limitReachedView);
      await setup.setMessages(tester, [
        userRow(1),
        _roundAssistant(2, [queueCall]),
        toolRow(
          3,
          state: AiMessageState.error,
          parts: [
            queueCall,
            errorResult(queueCall, limitSkippedText),
            const ErrorPart(code: limitReachedCode, kind: 'invalidResponse'),
          ],
        ),
      ]);
      expect(find.byType(TurnNoticeCard), findsNothing);

      // Too large
      setup.session.setView(tooLargeView);
      await setup.setMessages(tester, [
        userRow(1),
        failedRow(2, code: 'too_large', kind: 'invalidResponse'),
        toolRow(
          3,
          state: AiMessageState.skipped,
          parts: [playlistCall, errorResult(playlistCall, tooLargeSkippedText)],
        ),
      ]);
      expect(find.byType(TurnNoticeCard), findsNothing);

      // Plugin removed
      setup.session.setView(null);
      await setup.setMessages(tester, [
        userRow(1),
        failedRow(2, code: 'plugin_removed', state: AiMessageState.stopped),
        toolRow(
          3,
          state: AiMessageState.skipped,
          parts: [
            playlistCall,
            errorResult(playlistCall, interruptedSkippedText),
          ],
        ),
      ]);
      expect(find.byType(TurnNoticeCard), findsNothing);
    });

    testWidgets('09-14: TurnNoticeCard re-enables Thử lại when retry done '
        'completes with no row and no state change', (tester) async {
      final setup = await pumpChatList(tester, locale: _vi);
      await setup.setMessages(tester, [
        userRow(1),
        _roundAssistant(2, [queueCall]),
        toolRow(3, state: AiMessageState.unknown, parts: [queueCall]),
      ]);

      final done = Completer<void>();
      setup.session.retryResult = DriverStarted(done.future);
      final button = find.text('Thử lại');
      expect(tester.getSemantics(button), isSemantics(isEnabled: true));

      await tester.tap(button);
      await tester.pump();
      expect(tester.getSemantics(button), isSemantics(isEnabled: false));
      // Second tap while in-flight is ignored.
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      expect(setup.session.calls.where((c) => c == 'retry'), hasLength(1));

      // done completes with no new row and no turnState change.
      done.complete();
      await tester.pump();
      await tester.pump();
      expect(tester.getSemantics(button), isSemantics(isEnabled: true));

      final secondDone = Completer<void>();
      setup.session.retryResult = DriverStarted(secondDone.future);
      await tester.tap(button);
      await tester.pump();
      expect(setup.session.calls.where((c) => c == 'retry'), hasLength(2));
      secondDone.complete();
      await tester.pump();
    });
  });
}
