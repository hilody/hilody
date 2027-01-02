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
import '../../data/conversation_store_fixtures.dart';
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
      'F1: Ask-mode mixed round read card (allowed, no ConfirmPart) stays '
      'normal while a write sibling is pending',
      (tester) async {
        final readCall = writeCall('search_library', {
          'query': 'synth-pop',
        }, id: 't1-r1-1');
        final writeSibling = writeCall('queue_tracks', {
          'trackIds': [1, 2],
        }, id: 't1-r1-2');
        final assistant = chatMessage(
          2,
          role: AiMessageRole.assistant,
          state: AiMessageState.complete,
          parts: [readCall, writeSibling],
        );
        final allowedRead = toolRow(
          3,
          state: AiMessageState.allowed,
          parts: [readCall],
        );
        final pendingWrite = toolRow(
          4,
          state: AiMessageState.pending,
          parts: [
            writeSibling,
            ConfirmPart(callId: writeSibling.id, status: ConfirmStatus.pending),
          ],
        );
        final setup = await pumpCard(
          tester,
          allowedRead,
          messages: [userRow(1), assistant, allowedRead, pendingWrite],
        );
        setup.session.setTurn(TurnState.awaitingConfirm);
        await settle(tester);

        expect(find.text('Tìm trong thư viện'), findsOneWidget);
        expect(find.text('Không chạy'), findsNothing);
        expect(
          find.text('Việc trước trong lượt này bị gián đoạn.'),
          findsNothing,
        );
        final card = tester.widget<KActionCard>(find.byType(KActionCard));
        expect(card.tone, KActionCardTone.normal);
      },
    );

    testWidgets(
      'F1: Auto-mode allowed card during streaming commit window stays normal',
      (tester) async {
        final call = writeCall('create_playlist', {
          'name': 'Dua Lipa mix',
          'trackIds': [1, 2, 3, 4, 5],
        }, id: 't1-r1-1');
        final assistant = chatMessage(
          2,
          role: AiMessageRole.assistant,
          state: AiMessageState.complete,
          parts: [call],
        );
        final autoAllowed = toolRow(
          3,
          state: AiMessageState.allowed,
          parts: [call],
        );
        final setup = await pumpCard(
          tester,
          autoAllowed,
          messages: [userRow(1), assistant, autoAllowed],
        );
        setup.session.setTurn(TurnState.streaming);
        await settle(tester);

        expect(
          find.text('Tạo playlist “Dua Lipa mix” · 5 bài'),
          findsOneWidget,
        );
        expect(find.text('Tự động · Tạo playlist'), findsOneWidget);
        expect(find.text('Không chạy'), findsNothing);
        expect(
          find.text('Việc trước trong lượt này bị gián đoạn.'),
          findsNothing,
        );
        final card = tester.widget<KActionCard>(find.byType(KActionCard));
        expect(card.tone, KActionCardTone.normal);
      },
    );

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
      'F1: auto-mode allowed card renders state 5 on failed save or pending '
      'recovery without a prior barrier row',
      (tester) async {
        final call = writeCall('create_playlist', {
          'name': 'Dua Lipa mix',
          'trackIds': [1, 2, 3, 4, 5],
        }, id: 't1-r1-1');
        final assistant = chatMessage(
          2,
          role: AiMessageRole.assistant,
          state: AiMessageState.complete,
          parts: [call],
        );
        final autoAllowed = toolRow(
          3,
          state: AiMessageState.allowed,
          parts: [call],
        );
        final setup = await pumpCard(
          tester,
          autoAllowed,
          messages: [userRow(1), assistant, autoAllowed],
          view: internalErrorView,
        );
        setup.session.setTurn(TurnState.error);
        await settle(tester);

        expect(find.text('Không chạy'), findsOneWidget);
        expect(
          find.text('Việc trước trong lượt này bị gián đoạn.'),
          findsOneWidget,
        );

        setup.session.setView(null);
        setup.session.setTurn(TurnState.idle);
        setup.session.setRecoveryPending(true);
        await settle(tester);

        expect(find.text('Không chạy'), findsOneWidget);
        expect(find.text('Lượt bị gián đoạn khi đóng Hilody.'), findsOneWidget);
      },
    );

    testWidgets(
      'Allow and Deny stay enabled during in-flight Stop and disable only on '
      'failed Stop debt or pending recovery',
      (tester) async {
        final setup = await pumpCard(tester, _row(), preview: _preview(2));
        final allow = find.text('Cho phép');
        final deny = find.text('Từ chối');

        expect(tester.getSemantics(allow), isSemantics(isEnabled: true));
        expect(tester.getSemantics(deny), isSemantics(isEnabled: true));

        // Bare Stop debt (in-flight normal Stop, no error/internalErrorView):
        // buttons must stay enabled.
        setup.session.setStopDebt(true);
        await settle(tester);
        expect(tester.getSemantics(allow), isSemantics(isEnabled: true));
        expect(tester.getSemantics(deny), isSemantics(isEnabled: true));

        // Failed Stop (Stop debt + error + internalErrorView): disabled.
        setup.session.setTurn(TurnState.error);
        setup.session.setView(internalErrorView);
        await settle(tester);
        expect(tester.getSemantics(allow), isSemantics(isEnabled: false));
        expect(tester.getSemantics(deny), isSemantics(isEnabled: false));
        await tester.tap(allow, warnIfMissed: false);
        await tester.tap(deny, warnIfMissed: false);
        await settle(tester);
        expect(_answers(setup), isEmpty);

        setup.session.setStopDebt(false);
        setup.session.setTurn(TurnState.awaitingConfirm);
        setup.session.setView(null);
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
      'F2: normal Stop with closeOpenCards held shows no notice and does not '
      'dim Allow/Deny; failing it and reopening shows notice and dims buttons',
      (tester) async {
        late ChatHarness harness;
        late int conv1;
        await tester.runAsync(() async {
          harness = await ChatHarness.create();
          conv1 = await harness.session.newConversation();
          await queuedCard(harness, conv1);
        });
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox());
          await tester.runAsync(() => harness.dispose());
        });

        Widget buildChatView() => UncontrolledProviderScope(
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
                  return ChatMessageList(conversationId: conv1, messages: msgs);
                },
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildChatView());
        await pumpUntil(
          tester,
          () =>
              find.text('Cho phép').evaluate().isNotEmpty &&
              isSemantics(isEnabled: true)
                  .matches(tester.getSemantics(find.text('Cho phép')), {}),
          what:
              'pending confirm card Allow button to finish preview and enable',
        );

        // Hold the Stop while its save is in flight.
        final save = Completer<void>();
        addTearDown(() {
          if (!save.isCompleted) save.complete();
        });
        harness.standIn.onStop = (driver) async {
          driver.env.stopDebt.mark(driver.conversationId);
          await save.future;
          driver.emit(TurnState.error, view: internalErrorView);
        };
        late Future<void> stopFuture;
        await tester.runAsync(() async {
          stopFuture = harness.session.stop();
          await pumpEventQueue();
        });
        await settle(tester);

        // Stop debt is marked in flight, but close has not failed yet:
        // no notice and Allow/Deny are not dimmed.
        expect(harness.container.read(chatSessionProvider).hasStopDebt, isTrue);
        expect(find.byType(TurnNoticeCard), findsNothing);
        expect(
          tester.getSemantics(find.text('Cho phép')),
          isSemantics(isEnabled: true),
        );
        expect(
          tester.getSemantics(find.text('Từ chối')),
          isSemantics(isEnabled: true),
        );

        // Now fail the held close write: notice appears and Allow/Deny dim.
        await tester.runAsync(() async {
          // A reopened chat finds the save still failing.
          harness.standIn.onInspect = (driver) async =>
              driver.emit(TurnState.error, view: internalErrorView);
          save.complete();
          await stopFuture;
        });
        await pumpUntil(
          tester,
          () => find.byType(TurnNoticeCard).evaluate().isNotEmpty,
          what: 'TurnNoticeCard after Stop close fails',
        );

        expect(find.byType(TurnNoticeCard), findsOneWidget);
        expect(find.text('Hilody chưa lưu được lệnh Dừng'), findsOneWidget);
        expect(
          tester.getSemantics(find.text('Cho phép')),
          isSemantics(isEnabled: false),
        );
        expect(
          tester.getSemantics(find.text('Từ chối')),
          isSemantics(isEnabled: false),
        );

        // Switch away and reopen conv1 while storage still fails: notice and
        // dimmed buttons stay.
        var reopened = false;
        Object? reopenError;
        await tester.runAsync(() async {
          unawaited(
            (() async {
              try {
                final conv2 = await harness.session.newConversation();
                expect(conv2, isNot(conv1));
                expect(await harness.session.open(conv1), isTrue);
                reopened = true;
              } catch (e) {
                reopenError = e;
              }
            })(),
          );
        });
        await pumpUntil(
          tester,
          () => reopened || reopenError != null,
          what: 'switch away and reopen conv1',
        );
        expect(reopenError, isNull);
        await pumpUntil(
          tester,
          () => find.byType(TurnNoticeCard).evaluate().isNotEmpty,
          what: 'TurnNoticeCard after reopening conv1 with failing storage',
        );

        expect(find.byType(TurnNoticeCard), findsOneWidget);
        expect(find.text('Hilody chưa lưu được lệnh Dừng'), findsOneWidget);
        expect(
          tester.getSemantics(find.text('Cho phép')),
          isSemantics(isEnabled: false),
        );
        expect(
          tester.getSemantics(find.text('Từ chối')),
          isSemantics(isEnabled: false),
        );
      },
    );

    testWidgets(
      'req 7: reopening a conversation with an unsaved Stop while storage '
      'still fails keeps Allow/Deny disabled and shows Stop notice until retry '
      'commits',
      (tester) async {
        late ChatHarness harness;
        late int conv1;
        await tester.runAsync(() async {
          harness = await ChatHarness.create();
          conv1 = await harness.session.newConversation();
          await queuedCard(harness, conv1);

          // The Stop fails to save: the debt stays set.
          harness.standIn.onStop = (driver) async {
            driver.env.stopDebt.mark(driver.conversationId);
            driver.emit(TurnState.error, view: internalErrorView);
          };
          harness.standIn.onInspect = (driver) async {
            if (driver.env.stopDebt.hasDebt(driver.conversationId)) {
              driver.emit(TurnState.error, view: internalErrorView);
            }
          };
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

        // [Thử lại] asks the engine to go on with the turn.
        await tester.tap(find.text('Thử lại'));
        await pumpUntil(
          tester,
          () => harness.standIn.log.contains('retry $conv1'),
          what: 'the retry to reach the engine',
        );
      },
    );
  });

  group('online songs (Q4 A) and auto-mode after source read (Q11 B)', () {
    testWidgets(
      'Q4 A: pending playlist confirm card shows online-to-Library count when newToLibrary > 0',
      (tester) async {
        await pumpCard(
          tester,
          _row(),
          preview: ToolPreview(
            summary: 'Divide',
            tracks: songsOf(6),
            newToLibrary: 4,
          ),
        );
        expect(find.text('4 bài online sẽ vào Thư viện'), findsOneWidget);
      },
    );

    testWidgets(
      'Q4 A: allowed waiting playlist card keeps the online-to-Library count',
      (tester) async {
        await pumpCard(
          tester,
          _row(state: AiMessageState.allowed, status: ConfirmStatus.allowed),
          preview: ToolPreview(
            summary: 'Gym Mix',
            tracks: songsOf(2),
            newToLibrary: 2,
          ),
        );
        expect(find.text('2 bài online sẽ vào Thư viện'), findsOneWidget);
      },
    );

    testWidgets('Q4 A: zero online songs omits the online-to-Library line', (
      tester,
    ) async {
      await pumpCard(
        tester,
        _row(),
        preview: ToolPreview(
          summary: 'Local Mix',
          tracks: songsOf(3),
          newToLibrary: 0,
        ),
      );
      expect(find.textContaining('sẽ vào Thư viện'), findsNothing);
    });

    testWidgets(
      'F5: Auto card made by the source rule renders caption from saved askReason',
      (tester) async {
        final removeCall = writeCall('remove_from_queue', {
          'entryIds': [1, 2, 3],
        }, id: 't1-r2-1');
        final confirmRow = toolRow(
          3,
          state: AiMessageState.pending,
          parts: [
            removeCall,
            ConfirmPart(
              callId: removeCall.id,
              status: ConfirmStatus.pending,
              askReason: ConfirmAskReason.autoAfterSource,
            ),
          ],
        );

        await pumpCard(
          tester,
          confirmRow,
          messages: [userRow(1), confirmRow],
          preview: ToolPreview(summary: '', tracks: songsOf(3)),
        );
        expect(
          find.text('Vì AI vừa đọc kết quả từ nguồn online.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('an Auto card made after a web search says so', (tester) async {
      final removeCall = writeCall('remove_from_queue', {
        'entryIds': [1],
      }, id: 't1-r2-1');
      final confirmRow = toolRow(
        3,
        state: AiMessageState.pending,
        parts: [
          removeCall,
          ConfirmPart(
            callId: removeCall.id,
            status: ConfirmStatus.pending,
            askReason: ConfirmAskReason.autoAfterWeb,
          ),
        ],
      );

      await pumpCard(
        tester,
        confirmRow,
        messages: [userRow(1), confirmRow],
        preview: ToolPreview(summary: '', tracks: songsOf(1)),
      );
      expect(find.text('Vì AI vừa đọc trang web.'), findsOneWidget);
    });

    testWidgets('an Auto card made after an earlier turn read says so', (
      tester,
    ) async {
      final removeCall = writeCall('remove_from_queue', {
        'entryIds': [1],
      }, id: 't1-r2-1');
      final confirmRow = toolRow(
        3,
        state: AiMessageState.pending,
        parts: [
          removeCall,
          ConfirmPart(
            callId: removeCall.id,
            status: ConfirmStatus.pending,
            askReason: ConfirmAskReason.autoAfterEarlierRead,
          ),
        ],
      );

      await pumpCard(
        tester,
        confirmRow,
        messages: [userRow(1), confirmRow],
        preview: ToolPreview(summary: '', tracks: songsOf(1)),
      );
      expect(
        find.text('Vì cuộc này đã đọc nội dung từ bên ngoài.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'F5: Ask card shows no Auto-after-source caption, even after switching the chat to Auto',
      (tester) async {
        final searchCall = writeCall('search_source', {
          'query': 'ed sheeran',
        }, id: 't1-r1-1');
        final searchRow = toolRow(
          2,
          state: AiMessageState.done,
          parts: [
            searchCall,
            const ToolResultPart(
              id: 't1-r1-1',
              name: 'search_source',
              content: [
                TextPart(
                  '{"source":"YouTube","items":["1|Shape of You|Ed Sheeran"]}',
                ),
              ],
            ),
            const SentPart(
              callId: 't1-r1-1',
              state: SentState.finished,
              installId: 'yt',
              source: 'YouTube',
              hosts: ['youtube.com'],
              runs: [
                SentRun(
                  script: 'music.search',
                  fields: [SentField(label: 'query', value: 'ed sheeran')],
                ),
              ],
            ),
          ],
        );
        final removeCall = writeCall('remove_from_queue', {
          'entryIds': [1, 2, 3],
        }, id: 't1-r2-1');
        final confirmRow = toolRow(
          3,
          state: AiMessageState.pending,
          parts: [
            removeCall,
            ConfirmPart(callId: removeCall.id, status: ConfirmStatus.pending),
          ],
        );

        final setup = await pumpCard(
          tester,
          confirmRow,
          messages: [userRow(1), searchRow, confirmRow],
          preview: ToolPreview(summary: '', tracks: songsOf(3)),
        );
        expect(
          find.text('Vì AI vừa đọc kết quả từ nguồn online.'),
          findsNothing,
        );

        // Switching the chat to Auto must not add the caption to an Ask card.
        setup.container
            .read(fakeChatBindingProvider.notifier)
            .set(permission: AiPermission.auto);
        await settle(tester);
        expect(
          find.text('Vì AI vừa đọc kết quả từ nguồn online.'),
          findsNothing,
        );
      },
    );
  });
}

/// A pending "add 2 songs to the queue" card in [conversation], as a round that
/// waits for the user leaves it.
Future<void> queuedCard(ChatHarness harness, int conversation) async {
  await addUser(harness.store, conversation, 'thêm 2 bài');
  final message = await addStreaming(
    harness.store,
    conversation,
    install: harness.installId,
  );
  final call = ToolCallPart.parsed(
    id: 'c1',
    name: 'queue_tracks',
    args: const {
      'trackIds': [1, 2],
    },
  );
  await harness.store.completeRound(
    messageId: message,
    finalParts: [call],
    calls: [ToolCardDraft(call: call, needsConfirm: true)],
  );
  harness.standIn.driverNow.emit(TurnState.awaitingConfirm);
}
