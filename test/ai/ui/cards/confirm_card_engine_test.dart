import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/state/chat_messages_provider.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/ui/cards/turn_notice_card.dart';
import 'package:hilody/src/ai/ui/message_list.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../state/chat_harness.dart';
import '../../support/engine_defaults.dart';
import 'card_harness.dart';

void main() {
  group('interrupted / unsettled state (state 5 and req 7)', () {
    testWidgets(
      'F2: normal Stop with closeOpenCards held shows no notice and does not '
      'dim Allow/Deny; failing it and reopening shows notice and dims buttons',
      (tester) async {
        late _FailingCloseStore flakyStore;
        late ChatHarness harness;
        late int conv1;
        await tester.runAsync(() async {
          harness = await ChatHarness.create(
            core: engineCore,
            toolProviders: engineTools,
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

        // Hold closeOpenCards on a completer while Stop is in flight.
        final holdClose = Completer<void>();
        final reachedClose = Completer<void>();
        addTearDown(() {
          if (!holdClose.isCompleted) holdClose.complete();
        });
        flakyStore.holdClose = holdClose;
        flakyStore.reachedClose = reachedClose;
        late Future<void> stopFuture;
        await tester.runAsync(() async {
          stopFuture = harness.session.stop();
          await reachedClose.future;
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
          flakyStore.failClose = true;
          holdClose.complete();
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
        late _FailingCloseStore flakyStore;
        late ChatHarness harness;
        late int conv1;
        await tester.runAsync(() async {
          harness = await ChatHarness.create(
            core: engineCore,
            toolProviders: engineTools,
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
  Completer<void>? holdClose;
  Completer<void>? reachedClose;

  @override
  Future<int?> closeOpenCards(
    int conversationId, {
    required List<AiPart>? Function(AiMessage card) skipParts,
    List<AiPart>? appendUser,
  }) async {
    if (appendUser == null) {
      final hold = holdClose;
      if (hold != null) {
        holdClose = null;
        reachedClose?.complete();
        await hold.future;
      }
      if (failClose) {
        throw StateError('injected closeOpenCards failure');
      }
    }
    return super.closeOpenCards(
      conversationId,
      skipParts: skipParts,
      appendUser: appendUser,
    );
  }
}
