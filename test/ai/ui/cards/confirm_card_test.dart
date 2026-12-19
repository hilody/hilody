import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/driver_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/state/chat_messages_provider.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/card_view.dart';
import 'package:hilody/src/ai/ui/cards/turn_notice_card.dart';
import 'package:hilody/src/ai/ui/message_list.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../../support/hilody_ui_finders.dart';
import '../../state/chat_harness.dart';
import '../support/chat_list_harness.dart';
import '../support/chat_ui_support.dart';
import 'card_harness.dart';

final _call = writeCall('create_playlist', {
  'name': 'Giống Lạc trôi',
  'trackIds': [100, 101, 102, 103, 104, 105],
});

AiMessage _row({
  AiMessageState state = AiMessageState.pending,
  ConfirmStatus status = ConfirmStatus.pending,
}) => toolRow(
  2,
  state: state,
  parts: [
    _call,
    ConfirmPart(callId: _call.id, status: status),
  ],
);

ToolPreview _preview(int songs) =>
    ToolPreview(summary: 'Giống Lạc trôi', tracks: songsOf(songs));

List<String> _answers(CardSetup setup) => [
  for (final c in setup.session.calls)
    if (c.startsWith('allow') || c.startsWith('deny')) c,
];

void main() {
  testWidgets('shows the action, what it needs and both answers', (
    tester,
  ) async {
    await pumpCard(tester, _row(), preview: _preview(6));
    expect(find.text('Tạo playlist “Giống Lạc trôi” · 6 bài'), findsOneWidget);
    expect(find.text('Tạo playlist · cần bạn cho phép'), findsOneWidget);
    expect(find.text('Từ chối'), findsOneWidget);
    expect(find.text('Cho phép'), findsOneWidget);
    // The six songs are listed in full.
    for (var i = 0; i < 6; i++) {
      expect(find.text('Bài $i'), findsOneWidget);
    }
  });

  testWidgets('without a preview the card still names the call', (
    tester,
  ) async {
    await pumpCard(tester, _row());
    expect(find.text('Tạo playlist “Giống Lạc trôi” · 6 bài'), findsOneWidget);
    expect(find.text('Bài 0'), findsNothing);
    expect(find.text('Cho phép'), findsOneWidget);
  });

  testWidgets('Allow calls controller once on double tap', (tester) async {
    final setup = await pumpCard(tester, _row(), preview: _preview(6));
    setup.session.cardAnswerGate = Completer<void>();
    await tester.tap(find.text('Cho phép'));
    await tester.tap(find.text('Cho phép'));
    // Declining meanwhile is the same answer, not a second one.
    await tester.tap(find.text('Từ chối'));
    await tester.pump();
    setup.session.cardAnswerGate!.complete();
    await settle(tester);
    expect(_answers(setup), ['allow t1-r1-1']);
    expect(setup.session.lastShownTrackIds, [100, 101, 102, 103, 104, 105]);
  });

  testWidgets('Allow without a preview passes null shownTrackIds', (
    tester,
  ) async {
    final setup = await pumpCard(tester, _row());
    await tester.tap(find.text('Cho phép'));
    await settle(tester);
    expect(_answers(setup), ['allow t1-r1-1']);
    expect(setup.session.lastShownTrackIds, isNull);
  });

  testWidgets(
    'Allow is disabled while preview loads, enabled after it completes, and '
    'sends the preview ids',
    (tester) async {
      final gate = Completer<ToolPreview?>();
      final setup = await pumpCard(tester, _row(), previewFuture: gate.future);
      final allow = find.text('Cho phép');
      final deny = find.text('Từ chối');

      // While preview is pending, Allow is disabled and Deny stays enabled.
      expect(tester.getSemantics(allow), isSemantics(isEnabled: false));
      expect(tester.getSemantics(deny), isSemantics(isEnabled: true));
      await tester.tap(allow);
      await tester.pump();
      expect(_answers(setup), isEmpty);

      // Once preview settles, Allow is enabled and sends the preview's ids.
      gate.complete(_preview(2));
      await settle(tester);
      expect(tester.getSemantics(allow), isSemantics(isEnabled: true));
      await tester.tap(allow);
      await settle(tester);
      expect(_answers(setup), ['allow t1-r1-1']);
      expect(setup.session.lastShownTrackIds, [100, 101]);
    },
  );

  testWidgets(
    'Allow becomes enabled after a preview settles to null (failure/refusal)',
    (tester) async {
      final gate = Completer<ToolPreview?>();
      final setup = await pumpCard(tester, _row(), previewFuture: gate.future);
      final allow = find.text('Cho phép');
      expect(tester.getSemantics(allow), isSemantics(isEnabled: false));

      gate.complete(null);
      await settle(tester);
      expect(tester.getSemantics(allow), isSemantics(isEnabled: true));
      await tester.tap(allow);
      await settle(tester);
      expect(_answers(setup), ['allow t1-r1-1']);
      expect(setup.session.lastShownTrackIds, isNull);
    },
  );

  testWidgets(
    'folded card with 7 preview songs sends all 7 preview ids on Allow',
    (tester) async {
      final callWithExtra = writeCall('create_playlist', {
        'name': 'Giống Lạc trôi',
        'trackIds': [100, 101, 102, 103, 104, 105, 106, 107],
      });
      final row = toolRow(
        2,
        state: AiMessageState.pending,
        parts: [
          callWithExtra,
          ConfirmPart(callId: callWithExtra.id, status: ConfirmStatus.pending),
        ],
      );
      final setup = await pumpCard(tester, row, preview: _preview(7));
      // Card is folded: 5 rows rendered and 2 behind "+2 bài".
      expect(find.text('Bài 4'), findsOneWidget);
      expect(find.text('Bài 5'), findsNothing);
      expect(find.text('+2 bài'), findsOneWidget);

      await tester.tap(find.text('Cho phép'));
      await settle(tester);
      expect(_answers(setup), ['allow t1-r1-1']);
      expect(setup.session.lastShownTrackIds, [
        100,
        101,
        102,
        103,
        104,
        105,
        106,
      ]);
    },
  );

  testWidgets('both answers are disabled while one is on its way', (
    tester,
  ) async {
    final setup = await pumpCard(tester, _row(), preview: _preview(6));
    setup.session.cardAnswerGate = Completer<void>();
    setup.session.cardAnswer = CardAnswer.notPending;
    final allow = find.text('Cho phép');
    final deny = find.text('Từ chối');
    expect(tester.getSemantics(allow), isSemantics(isEnabled: true));
    await tester.tap(allow);
    await tester.pump();
    expect(tester.getSemantics(allow), isSemantics(isEnabled: false));
    expect(tester.getSemantics(deny), isSemantics(isEnabled: false));
    // A refused answer leaves the card open: the buttons come back.
    setup.session.cardAnswerGate!.complete();
    await settle(tester);
    expect(tester.getSemantics(allow), isSemantics(isEnabled: true));
  });

  testWidgets('Deny calls controller once on double tap', (tester) async {
    final setup = await pumpCard(tester, _row(), preview: _preview(6));
    setup.session.cardAnswerGate = Completer<void>();
    await tester.tap(find.text('Từ chối'));
    await tester.tap(find.text('Từ chối'));
    await tester.pump();
    setup.session.cardAnswerGate!.complete();
    await settle(tester);
    expect(_answers(setup), ['deny t1-r1-1']);
  });

  testWidgets('a refused answer leaves the card ready for another try', (
    tester,
  ) async {
    final setup = await pumpCard(tester, _row(), preview: _preview(6));
    setup.session.cardAnswer = CardAnswer.notPending;
    await tester.tap(find.text('Cho phép'));
    await settle(tester);
    await tester.tap(find.text('Cho phép'));
    await settle(tester);
    expect(_answers(setup), ['allow t1-r1-1', 'allow t1-r1-1']);
  });

  testWidgets('an allowed card waits without buttons', (tester) async {
    await pumpCard(
      tester,
      _row(state: AiMessageState.allowed, status: ConfirmStatus.allowed),
      preview: _preview(6),
    );
    expect(find.text('Bạn đã cho phép · Tạo playlist'), findsOneWidget);
    expectNoButtons();
  });

  testWidgets(
    'allowed card with approvedTrackIds lists only approved songs on reopen '
    'while a sibling stays pending',
    (tester) async {
      const track1 = TrackRefSnapshot(
        trackId: 1,
        title: 'Bài Một',
        artist: 'Ca sĩ A',
      );
      const track2 = TrackRefSnapshot(
        trackId: 2,
        title: 'Bài Hai',
        artist: 'Ca sĩ B',
      );
      const track3 = TrackRefSnapshot(
        trackId: 3,
        title: 'Bài Ba',
        artist: 'Ca sĩ C',
      );
      final call1 = writeCall('queue_tracks', {
        'trackIds': [1, 2],
      }, id: 't1-r1-1');
      final siblingCall = writeCall('queue_tracks', {
        'trackIds': [3],
      }, id: 't1-r1-2');

      var track2Visible = false;
      final previewOverride = chatConfirmPreviewProvider.overrideWith((
        ref,
        call,
      ) async {
        if (call.argsJson.contains('[1,2]')) {
          return ToolPreview(
            summary: '',
            tracks: track2Visible ? const [track1, track2] : const [track1],
          );
        }
        return const ToolPreview(summary: '', tracks: [track3]);
      });

      // Allow [1, 2] while only 1 is visible, leaving the sibling pending.
      final beforeReopen = await pumpChatList(
        tester,
        locale: const Locale('vi'),
        extra: [previewOverride],
      );
      final pendingSibling = toolRow(
        3,
        state: AiMessageState.pending,
        parts: [
          siblingCall,
          ConfirmPart(callId: siblingCall.id, status: ConfirmStatus.pending),
        ],
      );
      await beforeReopen.setMessages(tester, [
        userRow(1),
        toolRow(
          2,
          state: AiMessageState.pending,
          parts: [
            call1,
            ConfirmPart(callId: call1.id, status: ConfirmStatus.pending),
          ],
        ),
        pendingSibling,
      ]);
      expect(find.text('Bài Một'), findsOneWidget);
      expect(find.text('Bài Hai'), findsNothing);
      await tester.tap(find.text('Cho phép').first);
      await settle(tester);
      expect(beforeReopen.session.lastShownTrackIds, [1]);

      // Track 2 becomes visible; reopen the chat while sibling stays pending.
      track2Visible = true;
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      final reopened = await pumpChatList(
        tester,
        locale: const Locale('vi'),
        extra: [previewOverride],
      );
      await reopened.setMessages(tester, [
        userRow(1),
        toolRow(
          2,
          state: AiMessageState.allowed,
          parts: [
            call1,
            ConfirmPart(
              callId: call1.id,
              status: ConfirmStatus.allowed,
              approvedTrackIds: beforeReopen.session.lastShownTrackIds,
            ),
          ],
        ),
        pendingSibling,
      ]);
      expect(find.text('Bạn đã cho phép · Sửa hàng đợi'), findsOneWidget);
      expect(find.text('Thêm 1 bài vào hàng đợi'), findsNWidgets(2));
      expect(find.text('Thêm 2 bài vào hàng đợi'), findsNothing);
      expect(find.text('Bài Một'), findsOneWidget);
      expect(find.text('Bài Hai'), findsNothing);
      // Sibling remains pending and actionable.
      expect(find.text('Bài Ba'), findsOneWidget);
      expect(find.text('Cho phép'), findsOneWidget);
    },
  );

  testWidgets(
    'allowed card with null approvedTrackIds preserves legacy preview display',
    (tester) async {
      const track1 = TrackRefSnapshot(
        trackId: 1,
        title: 'Bài Một',
        artist: 'Ca sĩ A',
      );
      const track2 = TrackRefSnapshot(
        trackId: 2,
        title: 'Bài Hai',
        artist: 'Ca sĩ B',
      );
      final call = writeCall('queue_tracks', {
        'trackIds': [1, 2],
      });
      await pumpCard(
        tester,
        toolRow(
          2,
          state: AiMessageState.allowed,
          parts: [
            call,
            ConfirmPart(callId: call.id, status: ConfirmStatus.allowed),
          ],
        ),
        preview: const ToolPreview(summary: '', tracks: [track1, track2]),
      );
      expect(find.text('Thêm 2 bài vào hàng đợi'), findsOneWidget);
      expect(find.text('Bài Một'), findsOneWidget);
      expect(find.text('Bài Hai'), findsOneWidget);
      expectNoButtons();
    },
  );

  testWidgets('allowed card with empty approvedTrackIds shows 0 songs', (
    tester,
  ) async {
    const track1 = TrackRefSnapshot(
      trackId: 1,
      title: 'Bài Một',
      artist: 'Ca sĩ A',
    );
    final call = writeCall('queue_tracks', {
      'trackIds': [1],
    });
    await pumpCard(
      tester,
      toolRow(
        2,
        state: AiMessageState.allowed,
        parts: [
          call,
          ConfirmPart(
            callId: call.id,
            status: ConfirmStatus.allowed,
            approvedTrackIds: const [],
          ),
        ],
      ),
      preview: const ToolPreview(summary: '', tracks: [track1]),
    );
    expect(find.text('Thêm 0 bài vào hàng đợi'), findsOneWidget);
    expect(find.text('Bài Một'), findsNothing);
    expectNoButtons();
  });

  testWidgets('a card of an older turn has no buttons', (tester) async {
    final card = _row();
    await pumpCard(tester, card, messages: [card, userRow(3)]);
    expect(find.text('Tạo playlist “Giống Lạc trôi” · 6 bài'), findsOneWidget);
    expectNoButtons();
  });

  testWidgets('track list shows 5 rows then +N', (tester) async {
    await pumpCard(tester, _row(), preview: _preview(12));
    for (var i = 0; i < 5; i++) {
      expect(find.text('Bài $i'), findsOneWidget);
    }
    expect(find.text('Bài 5'), findsNothing);
    expect(find.text('+7 bài'), findsOneWidget);
    await tester.tap(find.text('+7 bài'));
    await settle(tester);
    expect(find.text('+7 bài'), findsNothing);
    // Twelve rows: a box eight rows tall, rows built as they scroll in.
    expect(find.text('Bài 7'), findsOneWidget);
    expect(find.text('Bài 11'), findsNothing);
    expect(cappedBottomFade, findsOneWidget);
    await tester.drag(find.byType(KCappedList), const Offset(0, -2000));
    await settle(tester);
    expect(find.text('Bài 11'), findsOneWidget);
    expect(cappedBottomFade, findsNothing);
    expect(cappedTopFade, findsOneWidget);
  });

  testWidgets('eight songs opened show whole, no box', (tester) async {
    await pumpCard(tester, _row(), preview: _preview(8));
    await tester.tap(find.text('+3 bài'));
    await settle(tester);
    expect(cappedBottomFade, findsNothing);
    expect(cappedTopFade, findsNothing);
    expect(find.text('Bài 7'), findsOneWidget);
  });

  testWidgets('six songs show all of them, no +N', (tester) async {
    await pumpCard(tester, _row(), preview: _preview(6));
    expect(find.text('Bài 5'), findsOneWidget);
    expect(find.textContaining('+'), findsNothing);
  });

  testWidgets('the two buttons share the row', (tester) async {
    await pumpCard(tester, _row(), preview: _preview(2));
    final deny = tester.getRect(find.text('Từ chối'));
    final allow = tester.getRect(find.text('Cho phép'));
    expect(deny.top, allow.top);
    expect(deny.right, lessThan(allow.left));
  });

  testWidgets('denied by new message shows the title without buttons', (
    tester,
  ) async {
    final skipped = toolRow(
      2,
      state: AiMessageState.skipped,
      parts: [
        _call,
        ConfirmPart(callId: _call.id, status: ConfirmStatus.deniedByNewMessage),
        errorResult(_call, newMessageText),
      ],
    );
    await pumpCard(tester, skipped);
    expect(find.text('Đã từ chối (bạn đã gửi tin khác)'), findsOneWidget);
    expect(
      find.text('Tạo playlist “Giống Lạc trôi” · 6 bài · không có gì thay đổi'),
      findsOneWidget,
    );
    expect(find.text('Cho phép'), findsNothing);
    expectNoButtons();
  });

  testWidgets('one-button cards put the button at the end', (tester) async {
    final queue = writeCall('queue_tracks', {
      'trackIds': [1, 2, 3],
    });
    final done = toolRow(
      2,
      state: AiMessageState.done,
      parts: [
        queue,
        const ToolResultPart(
          id: 't1-r1-1',
          name: 'queue_tracks',
          content: [TextPart('{"queued":3}')],
        ),
        DonePart(callId: queue.id, added: songsOf(3)),
      ],
    );
    await pumpCard(tester, done);
    expect(find.text('Mở hàng đợi'), findsOneWidget);
    expectButtonAtEnd(tester, 'Mở hàng đợi');
  });

  group('interrupted / unsettled state (state 5 and req 7)', () {
    testWidgets(
      'auto-mode allowed waiting card after error renders as skipped (state 5)',
      (tester) async {
        final firstCall = writeCall('queue_tracks', {
          'trackIds': [1, 2, 3, 4, 5],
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
        final running = toolRow(
          3,
          state: AiMessageState.running,
          parts: [firstCall],
        );
        // Auto mode: no ConfirmPart, state stays allowed when earlier save failed.
        final autoAllowed = toolRow(
          4,
          state: AiMessageState.allowed,
          parts: [secondCall],
        );
        final setup = await pumpCard(
          tester,
          autoAllowed,
          messages: [userRow(1), assistant, running, autoAllowed],
          view: internalErrorView,
        );
        setup.session.setTurn(TurnState.error);
        await settle(tester);

        expect(find.text('Không chạy'), findsOneWidget);
        expect(
          find.text(
            'Tạo playlist “Dua Lipa mix” · 5 bài · không có gì thay đổi',
          ),
          findsOneWidget,
        );
        expect(
          find.text('Việc trước trong lượt này bị gián đoạn.'),
          findsOneWidget,
        );
        expect(find.textContaining('Bạn đã cho phép'), findsNothing);
        expectNoButtons();
        final card = tester.widget<KActionCard>(find.byType(KActionCard));
        expect(card.tone, KActionCardTone.finished);
      },
    );

    testWidgets(
      'Allow and Deny stay disabled while Stop debt or recovery is pending',
      (tester) async {
        final setup = await pumpCard(tester, _row(), preview: _preview(2));
        final allow = find.text('Cho phép');
        final deny = find.text('Từ chối');

        expect(tester.getSemantics(allow), isSemantics(isEnabled: true));
        expect(tester.getSemantics(deny), isSemantics(isEnabled: true));

        setup.session.setStopDebt(true);
        await settle(tester);
        expect(tester.getSemantics(allow), isSemantics(isEnabled: false));
        expect(tester.getSemantics(deny), isSemantics(isEnabled: false));
        await tester.tap(allow, warnIfMissed: false);
        await tester.tap(deny, warnIfMissed: false);
        await settle(tester);
        expect(_answers(setup), isEmpty);

        setup.session.setStopDebt(false);
        await settle(tester);
        expect(tester.getSemantics(allow), isSemantics(isEnabled: true));
        expect(tester.getSemantics(deny), isSemantics(isEnabled: true));

        setup.session.setRecoveryPending(true);
        await settle(tester);
        expect(tester.getSemantics(allow), isSemantics(isEnabled: false));
        expect(tester.getSemantics(deny), isSemantics(isEnabled: false));

        setup.session.setRecoveryPending(false);
        await settle(tester);
        expect(tester.getSemantics(allow), isSemantics(isEnabled: true));
        expect(tester.getSemantics(deny), isSemantics(isEnabled: true));
      },
    );

    testWidgets(
      'req 7: reopening a conversation with an unsaved Stop while storage '
      'still fails keeps Allow/Deny disabled and shows Stop notice until retry '
      'commits',
      (tester) async {
        late _FailingCloseStore flakyStore;
        late ChatHarness harness;
        late int conv1;
        await tester.runAsync(() async {
          harness = await ChatHarness.create(
            makeStore: (db) => flakyStore = _FailingCloseStore(db),
          );
          conv1 = await harness.session.newConversation();
          await harness.store.setPermission(conv1, AiPermission.ask);
          harness.engine.rounds.add(
            ScriptedRound.calls([
              {
                'id': 'c1',
                'name': 'queue_tracks',
                'args': {
                  'trackIds': [1, 2],
                },
              },
            ]),
          );
          await harness.sendAndWait('thêm 2 bài');
          expect(harness.engine.inputs, hasLength(1));

          // Stop fails to commit to SQLite: Stop debt stays set.
          flakyStore.failClose = true;
          await harness.session.stop();
          expect(
            harness.container.read(chatSessionProvider).hasStopDebt,
            isTrue,
          );

          // Switch away to a new conversation, then reopen conv1 while storage
          // is STILL failing.
          final conv2 = await harness.session.newConversation();
          expect(conv2, isNot(conv1));
          expect(await harness.session.open(conv1), isTrue);
          expect(
            harness.container.read(chatSessionProvider).hasStopDebt,
            isTrue,
          );
        });
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox());
          await tester.runAsync(() => harness.dispose());
        });

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: harness.container,
            child: MaterialApp(
              locale: const Locale('vi'),
              theme: buildHilodyTheme(brightness: Brightness.light),
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    final msgs = ref.watch(chatMessagesProvider(conv1)).value;
                    if (msgs == null || msgs.messages.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return ChatMessageList(
                      conversationId: conv1,
                      messages: msgs,
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await pumpUntil(
          tester,
          () => find.byType(TurnNoticeCard).evaluate().isNotEmpty,
          what: 'TurnNoticeCard after reopening with unsaved Stop',
        );

        final allow = find.text('Cho phép');
        final deny = find.text('Từ chối');
        expect(allow, findsOneWidget);
        expect(deny, findsOneWidget);
        expect(tester.getSemantics(allow), isSemantics(isEnabled: false));
        expect(tester.getSemantics(deny), isSemantics(isEnabled: false));

        // Stop save-failure notice (req 6) is rendered with [Thử lại].
        expect(find.byType(TurnNoticeCard), findsOneWidget);
        expect(find.text('Hilody chưa lưu được lệnh Dừng'), findsOneWidget);
        expect(
          find.text('Các việc còn lại không chạy. Bấm Thử lại để lưu lại.'),
          findsOneWidget,
        );

        // Storage recovers; tapping [Thử lại] saves the Stop and ends idle
        // without asking the model again.
        flakyStore.failClose = false;
        await tester.tap(find.text('Thử lại'));
        await pumpUntil(
          tester,
          () =>
              !harness.container.read(chatSessionProvider).hasStopDebt &&
              find.text('Không chạy: bạn đã dừng').evaluate().isNotEmpty,
          what: 'Stop retry to commit and clear notice',
        );

        expect(find.byType(TurnNoticeCard), findsNothing);
        expect(find.text('Không chạy: bạn đã dừng'), findsOneWidget);
        expect(harness.engine.inputs, hasLength(1));
      },
    );
  });
}

class _FailingCloseStore extends ConversationStore {
  _FailingCloseStore(super.db);

  bool failClose = false;

  @override
  Future<int?> closeOpenCards(
    int conversationId, {
    required List<AiPart>? Function(AiMessage card) skipParts,
    List<AiPart>? appendUser,
  }) {
    if (failClose && appendUser == null) {
      throw StateError('injected closeOpenCards failure');
    }
    return super.closeOpenCards(
      conversationId,
      skipParts: skipParts,
      appendUser: appendUser,
    );
  }
}
