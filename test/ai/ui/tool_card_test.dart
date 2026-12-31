import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart'
    show stoppedByUserText;
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/state/chat_core_provider.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/ui/cards/sent_line.dart';
import 'package:hilody/src/ai/ui/cards/source_collection_rows.dart';
import 'package:hilody/src/ai/ui/tool_card.dart';
import 'package:hilody/src/ai/ui/tool_result_rows.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart'
    show trackRowLoaderProvider;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/chat_ui_support.dart';
import '../../support/hilody_ui_finders.dart';
import '../support/stand_in_chat_core.dart';

Future<void> _pump(
  WidgetTester tester,
  AiMessage message, {
  bool disableAnimations = false,
  TurnState turnState = TurnState.idle,
  Locale? locale,
  double textScale = 1.0,
  Size? size,
  Map<String, Object?>? Function(String text)? decodeResult,
}) async {
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }
  final session = FakeChatSession();
  final container = ProviderContainer(
    overrides: [
      chatCoreProvider.overrideWithValue(StandInChatCore()),
      ...chatUiOverrides(session: session),
      trackRowLoaderProvider.overrideWithValue((ids) async => []),
    ],
  );
  addTearDown(container.dispose);
  container.read(fakeChatMessagesProvider.notifier).set([message]);
  container.read(chatSessionProvider);
  session.setTurn(turnState);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ToolCard(message: message, decodeResult: decodeResult),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

AiMessage _tool({
  required AiMessageState state,
  bool result = true,
}) => chatMessage(
  1,
  role: AiMessageRole.tool,
  state: state,
  parts: [
    ToolCallPart.parsed(
      id: 'c1',
      name: 'search_library',
      args: const {'genre': 'V-Pop', 'limit': 50},
    ),
    if (result)
      const ToolResultPart(
        id: 'c1',
        name: 'search_library',
        content: [
          TextPart(
            '{"total":1284,"items":["215|Noi nay co anh|Son Tung","216|B|C"]}',
          ),
        ],
      ),
  ],
);

void main() {
  testWidgets('folded by default, opens to the arguments and the result', (
    tester,
  ) async {
    await _pump(tester, _tool(state: AiMessageState.done));
    expect(find.text('Search the library'), findsOneWidget);
    expect(
      find.text('2 / 1,284 songs · the AI can look further'),
      findsOneWidget,
    );
    expect(find.text('Parameters'), findsNothing);
    expect(find.text('Result'), findsNothing);

    await tester.tap(find.text('Search the library'));
    await tester.pumpAndSettle();
    expect(find.text('Parameters'), findsOneWidget);
    expect(find.textContaining('"genre": "V-Pop"'), findsOneWidget);
    // A compact song row each: title and artist, no id and no pipe table.
    expect(find.text('Noi nay co anh'), findsOneWidget);
    expect(find.text('Son Tung'), findsOneWidget);
    expect(find.textContaining('215'), findsNothing);
    expect(find.textContaining(' | '), findsNothing);
    expect(cappedBottomFade, findsNothing);

    await tester.tap(find.text('Search the library'));
    await tester.pumpAndSettle();
    expect(find.text('Parameters'), findsNothing);
  });

  testWidgets('running state shows the running title instead of the name', (
    tester,
  ) async {
    await _pump(
      tester,
      _tool(state: AiMessageState.running, result: false),
      turnState: TurnState.runningTools,
    );
    expect(find.text('Running: Search the library'), findsOneWidget);
    expect(find.text('Search the library'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('with animations off a running card holds still', (tester) async {
    await _pump(
      tester,
      _tool(state: AiMessageState.running, result: false),
      disableAnimations: true,
      turnState: TurnState.runningTools,
    );
    // A spinner that keeps animating would never settle.
    await tester.pumpAndSettle();
    expect(find.text('Running: Search the library'), findsOneWidget);
  });

  testWidgets(
    'running row when turnState != runningTools shows unknown result with no '
    'spinner (state 4)',
    (tester) async {
      final write = chatMessage(
        2,
        role: AiMessageRole.tool,
        state: AiMessageState.running,
        parts: [
          ToolCallPart.parsed(
            id: 'c1',
            name: 'queue_tracks',
            args: const {
              'trackIds': [1, 2, 3, 4, 5],
            },
          ),
        ],
      );
      await _pump(
        tester,
        write,
        turnState: TurnState.error,
        locale: const Locale('vi'),
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('Đang chạy:'), findsNothing);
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
    },
  );

  group('long results', () {
    AiMessage tool(String name, String json) => chatMessage(
      1,
      role: AiMessageRole.tool,
      state: AiMessageState.done,
      parts: [
        ToolCallPart.parsed(id: 'c1', name: name, args: const {}),
        ToolResultPart(id: 'c1', name: name, content: [TextPart(json)]),
      ],
    );

    String songs(int n) =>
        '{"total":$n,"items":[${[for (var i = 1; i <= n; i++) '"$i|Song $i|Artist $i|Album|2020"'].join(',')}]}';

    Future<void> open(WidgetTester tester, AiMessage m, String name) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(tester, m);
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    testWidgets('1000 songs: all rows, 8 built at a time, own scroll', (
      tester,
    ) async {
      await open(
        tester,
        tool('search_library', songs(1000)),
        'Search the library',
      );
      expect(find.textContaining('Song '), findsAtLeast(8));
      expect(
        tester.widgetList(find.textContaining('Song ')).length,
        lessThan(15),
      );
      expect(find.text('Song 1'), findsOneWidget);
      expect(find.text('Song 100'), findsNothing);
      expect(cappedBottomFade, findsOneWidget);
      expect(cappedTopFade, findsNothing);
      // No cap of 30: scrolling reaches the last row.
      final list = find.descendant(
        of: find.byType(KCappedList),
        matching: find.byType(ListView),
      );
      await tester.drag(list, const Offset(0, -100000));
      await tester.pumpAndSettle();
      expect(cappedTopFade, findsOneWidget);
    });

    testWidgets('8 songs show whole, no box', (tester) async {
      await open(
        tester,
        tool('search_library', songs(8)),
        'Search the library',
      );
      expect(find.byType(ListView), findsNothing);
      expect(find.text('Song 8'), findsOneWidget);
      expect(cappedBottomFade, findsNothing);
    });

    testWidgets('queue rows read the song from the id / title cells', (
      tester,
    ) async {
      await open(
        tester,
        tool(
          'get_queue',
          '{"total":2,"items":["7|42|Title A|Band|Alb|2019","8||(unavailable)"]}',
        ),
        'Queue',
      );
      expect(find.text('Title A'), findsOneWidget);
      expect(find.text('(unavailable)'), findsOneWidget);
      expect(find.textContaining('|'), findsNothing);
    });

    testWidgets('a list that is not songs stays text lines, same cap', (
      tester,
    ) async {
      final rows = [for (var i = 1; i <= 20; i++) '"$i|Playlist $i|3"'];
      await open(
        tester,
        tool('list_playlists', '{"total":20,"items":[${rows.join(',')}]}'),
        'List playlists',
      );
      expect(find.text('1 | Playlist 1 | 3'), findsOneWidget);
      expect(find.text('20 | Playlist 20 | 3'), findsNothing);
      expect(cappedBottomFade, findsOneWidget);
    });
  });

  group('source tools, sent line, and audit 09-18', () {
    testWidgets(
      'finished search card shows sent line collapsed & open, drops Tham số, lists all hosts + hostsMore',
      (tester) async {
        final msg = chatMessage(
          10,
          role: AiMessageRole.tool,
          state: AiMessageState.done,
          parts: [
            ToolCallPart.parsed(
              id: 's1',
              name: 'search_source',
              args: const {'query': 'blinding lights', 'source': 'nct'},
            ),
            const ToolResultPart(
              id: 's1',
              name: 'search_source',
              content: [
                TextPart(
                  '{"source":"NhacCuaTui","items":["1|Blinding Lights|The Weeknd"],'
                  '"collections":["a1.0|playlist|Pop Hits 2020|NhacCuaTui"]}',
                ),
              ],
            ),
            const SentPart(
              callId: 's1',
              state: SentState.finished,
              installId: 'nct',
              source: 'NhacCuaTui',
              hosts: [
                'nhaccuatui.com',
                'graph.nhaccuatui.com',
                'stc-id.nixcdn.com',
              ],
              hostsMore: true,
              runs: [
                SentRun(
                  script: 'search',
                  fields: [SentField(label: 'query', value: 'blinding lights')],
                ),
              ],
            ),
          ],
        );

        await _pump(
          tester,
          msg,
          locale: const Locale('vi'),
          size: const Size(360, 800),
        );
        expect(find.text('Tìm trên NhacCuaTui'), findsOneWidget);
        expect(find.text('1 bài · 1 playlist'), findsOneWidget);
        const expectedSent =
            'Đã gửi “blinding lights” tới NhacCuaTui · '
            'nhaccuatui.com, graph.nhaccuatui.com, stc-id.nixcdn.com, và các host khác';
        // Sent line is visible while collapsed.
        expect(find.text(expectedSent), findsOneWidget);
        expect(find.byIcon(KIcons.onlineSent), findsOneWidget);
        // Header row keeps at least 48 dp height on mobile.
        expect(
          tester.getSize(find.byType(InkWell).first).height,
          greaterThanOrEqualTo(48),
        );

        // Open card: sent line remains visible, JSON Tham số block is absent.
        await tester.tap(find.text('Tìm trên NhacCuaTui'));
        await tester.pumpAndSettle();
        expect(find.text(expectedSent), findsOneWidget);
        expect(find.text('Tham số'), findsNothing);
        expect(find.text('Blinding Lights'), findsOneWidget);
        expect(find.text('Pop Hits 2020'), findsOneWidget);
      },
    );

    testWidgets('network error keeps sent line and colours summary as error', (
      tester,
    ) async {
      final msg = chatMessage(
        11,
        role: AiMessageRole.tool,
        state: AiMessageState.error,
        parts: [
          ToolCallPart.parsed(
            id: 's2',
            name: 'search_source',
            args: const {'query': 'shape of you'},
          ),
          const ToolResultPart(
            id: 's2',
            name: 'search_source',
            isError: true,
            content: [TextPart('network unavailable')],
          ),
          const SentPart(
            callId: 's2',
            state: SentState.finished,
            installId: 'yt',
            source: 'YouTube',
            hosts: ['youtube.com'],
            runs: [
              SentRun(
                script: 'search',
                fields: [SentField(label: 'query', value: 'shape of you')],
              ),
            ],
          ),
        ],
      );

      await _pump(tester, msg, locale: const Locale('vi'));
      final errFinder = find.text('Không kết nối được tới YouTube');
      expect(errFinder, findsOneWidget);
      final scheme = Theme.of(tester.element(errFinder)).colorScheme;
      expect(tester.widget<Text>(errFinder).style?.color, scheme.error);
      expect(
        find.text('Đã gửi “shape of you” tới YouTube · youtube.com'),
        findsOneWidget,
      );
    });

    testWidgets(
      'refused call shows Không gửi gì and keeps reason in normal colour',
      (tester) async {
        final msg = chatMessage(
          12,
          role: AiMessageRole.tool,
          state: AiMessageState.error,
          parts: [
            ToolCallPart.parsed(
              id: 's3',
              name: 'search_source',
              args: const {'query': 'blinding lights'},
            ),
            const ToolResultPart(
              id: 's3',
              name: 'search_source',
              isError: true,
              content: [TextPart('source is locked (Free allows 2 sources)')],
            ),
            const SentPart(
              callId: 's3',
              state: SentState.nothing,
              installId: 'yt',
              source: 'YouTube',
            ),
          ],
        );

        await _pump(tester, msg, locale: const Locale('vi'));
        final reason = find.text('YouTube đang khoá (bản Free dùng 2 nguồn)');
        expect(reason, findsOneWidget);
        final scheme = Theme.of(tester.element(reason)).colorScheme;
        expect(
          tester.widget<Text>(reason).style?.color,
          scheme.onSurfaceVariant,
        );
        expect(find.text('Không gửi gì'), findsOneWidget);
        expect(find.byIcon(KIcons.onlineNotSent), findsOneWidget);
      },
    );

    testWidgets(
      'started-only record with non-timeout error still shows Có thể đã gửi',
      (tester) async {
        final msg = chatMessage(
          13,
          role: AiMessageRole.tool,
          state: AiMessageState.error,
          parts: [
            ToolCallPart.parsed(
              id: 's4',
              name: 'search_source',
              args: const {'query': 'blinding lights'},
            ),
            const ToolResultPart(
              id: 's4',
              name: 'search_source',
              isError: true,
              content: [TextPart('source server error, try again')],
            ),
            const SentPart(
              callId: 's4',
              state: SentState.started,
              installId: 'yt',
              source: 'YouTube',
              runs: [
                SentRun(
                  script: 'search',
                  fields: [SentField(label: 'query', value: 'blinding lights')],
                ),
              ],
            ),
          ],
        );

        await _pump(tester, msg, locale: const Locale('vi'));
        expect(find.text('YouTube gặp lỗi'), findsOneWidget);
        expect(
          find.text('Có thể đã gửi “blinding lights” tới YouTube'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'F2: finished record with hosts + timeout shows Có thể đã gửi and keeps hosts',
      (tester) async {
        final msg = chatMessage(
          131,
          role: AiMessageRole.tool,
          state: AiMessageState.error,
          parts: [
            ToolCallPart.parsed(
              id: 's4t',
              name: 'search_source',
              args: const {'query': 'blinding lights'},
            ),
            const ToolResultPart(
              id: 's4t',
              name: 'search_source',
              isError: true,
              content: [TextPart('source timed out')],
            ),
            const SentPart(
              callId: 's4t',
              state: SentState.finished,
              installId: 'yt',
              source: 'YouTube',
              hosts: ['youtube.com'],
              runs: [
                SentRun(
                  script: 'search',
                  fields: [SentField(label: 'query', value: 'blinding lights')],
                ),
              ],
            ),
          ],
        );

        await _pump(tester, msg, locale: const Locale('vi'));
        expect(find.text('YouTube không trả lời sau 25 giây'), findsOneWidget);
        expect(
          find.text(
            'Có thể đã gửi “blinding lights” tới YouTube · youtube.com',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'F2: finished record with hosts + Stop shows Có thể đã gửi and keeps hosts',
      (tester) async {
        for (final stopText in const ['cancelled', stoppedByUserText]) {
          final msg = chatMessage(
            132,
            role: AiMessageRole.tool,
            state: AiMessageState.error,
            parts: [
              ToolCallPart.parsed(
                id: 's4s',
                name: 'search_source',
                args: const {'query': 'blinding lights'},
              ),
              ToolResultPart(
                id: 's4s',
                name: 'search_source',
                isError: true,
                content: [TextPart(stopText)],
              ),
              const SentPart(
                callId: 's4s',
                state: SentState.finished,
                installId: 'yt',
                source: 'YouTube',
                hosts: ['youtube.com'],
                runs: [
                  SentRun(
                    script: 'search',
                    fields: [
                      SentField(label: 'query', value: 'blinding lights'),
                    ],
                  ),
                ],
              ),
            ],
          );

          await _pump(tester, msg, locale: const Locale('vi'));
          expect(find.text('Bạn đã dừng'), findsOneWidget);
          expect(
            find.text(
              'Có thể đã gửi “blinding lights” tới YouTube · youtube.com',
            ),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets(
      'running search card shows Đang tìm trên {source}… and Đang gửi line',
      (tester) async {
        final msg = chatMessage(
          14,
          role: AiMessageRole.tool,
          state: AiMessageState.running,
          parts: [
            ToolCallPart.parsed(
              id: 's5',
              name: 'search_source',
              args: const {'query': 'shape of you'},
            ),
            const SentPart(
              callId: 's5',
              state: SentState.started,
              installId: 'yt',
              source: 'YouTube',
              runs: [
                SentRun(
                  script: 'search',
                  fields: [SentField(label: 'query', value: 'shape of you')],
                ),
              ],
            ),
          ],
        );

        await _pump(
          tester,
          msg,
          locale: const Locale('vi'),
          turnState: TurnState.runningTools,
          disableAnimations: true,
        );
        await tester.pumpAndSettle();
        expect(find.text('Đang tìm trên YouTube…'), findsOneWidget);
        expect(find.text('shape of you'), findsOneWidget);
        expect(
          find.text('Đang gửi “shape of you” tới YouTube'),
          findsOneWidget,
        );
      },
    );

    testWidgets('a tool that is not a source tool renders no sent line', (
      tester,
    ) async {
      final msg = chatMessage(
        16,
        role: AiMessageRole.tool,
        state: AiMessageState.done,
        parts: [
          ToolCallPart.parsed(id: 'w1', name: 'web_lookup', args: const {}),
          const ToolResultPart(
            id: 'w1',
            name: 'web_lookup',
            content: [TextPart('{}')],
          ),
          const SentPart(callId: 'w1', state: SentState.started),
        ],
      );

      await _pump(tester, msg);
      expect(find.byType(SentLine), findsNothing);

      await tester.tap(find.text('web_lookup'));
      await tester.pumpAndSettle();
      expect(find.byType(SentLine), findsNothing);
    });

    testWidgets('list_sources never renders a sent line', (tester) async {
      final msg = chatMessage(
        15,
        role: AiMessageRole.tool,
        state: AiMessageState.done,
        parts: [
          ToolCallPart.parsed(id: 's6', name: 'list_sources', args: const {}),
          const ToolResultPart(
            id: 's6',
            name: 'list_sources',
            content: [
              TextPart(
                '{"current":"yt","items":["yt|YouTube|ready|search,home","nct|NhacCuaTui|ready|search"]}',
              ),
            ],
          ),
          const SentPart(callId: 's6', state: SentState.nothing),
        ],
      );

      await _pump(tester, msg, locale: const Locale('vi'));
      expect(find.text('Nguồn nhạc online'), findsOneWidget);
      expect(find.text('2 nguồn · đang dùng YouTube'), findsOneWidget);
      expect(find.byType(SentLine), findsNothing);
      expect(find.text('Không gửi gì'), findsNothing);

      await tester.tap(find.text('Nguồn nhạc online'));
      await tester.pumpAndSettle();
      expect(find.byType(SentLine), findsNothing);
      expect(find.text('YouTube · đang dùng · sẵn sàng'), findsOneWidget);
      expect(find.text('NhacCuaTui · sẵn sàng'), findsOneWidget);
    });

    testWidgets('album sent line shows item title, never the raw plugin id', (
      tester,
    ) async {
      final msg = chatMessage(
        16,
        role: AiMessageRole.tool,
        state: AiMessageState.done,
        parts: [
          ToolCallPart.parsed(
            id: 's7',
            name: 'browse_source',
            args: const {'page': 'album', 'ref': 'a1.0'},
          ),
          const ToolResultPart(
            id: 's7',
            name: 'browse_source',
            content: [
              TextPart(
                '{"source":"YouTube","info":{"title":"Divide","artist":"Ed Sheeran","year":2017,"trackCount":16},"items":["1|Eraser|Ed Sheeran"]}',
              ),
            ],
          ),
          const SentPart(
            callId: 's7',
            state: SentState.finished,
            installId: 'yt',
            source: 'YouTube',
            hosts: ['youtube.com'],
            runs: [
              SentRun(
                script: 'album',
                fields: [
                  SentField(label: 'album id', value: 'raw_yt_album_secret_99'),
                  SentField(label: 'title', value: 'Divide'),
                ],
              ),
            ],
          ),
        ],
      );

      await _pump(tester, msg, locale: const Locale('vi'));
      expect(
        find.text('Đã gửi mã album “Divide” tới YouTube · youtube.com'),
        findsOneWidget,
      );
      expect(find.textContaining('raw_yt_album_secret_99'), findsNothing);
      expect(find.textContaining('a1.0'), findsNothing);
    });

    testWidgets('audit 09-18: decodes result JSON once across open/close', (
      tester,
    ) async {
      var decodeCalls = 0;
      Map<String, Object?>? countingDecode(String text) {
        decodeCalls++;
        return decodeToolResult(text);
      }

      final msg = _tool(state: AiMessageState.done);
      await _pump(tester, msg, decodeResult: countingDecode);
      expect(decodeCalls, 1);

      // Opening, closing, and reopening the same message never decodes again.
      await tester.tap(find.text('Search the library'));
      await tester.pumpAndSettle();
      expect(find.text('Noi nay co anh'), findsOneWidget);
      expect(decodeCalls, 1);

      await tester.tap(find.text('Search the library'));
      await tester.pumpAndSettle();
      expect(decodeCalls, 1);

      await tester.tap(find.text('Search the library'));
      await tester.pumpAndSettle();
      expect(decodeCalls, 1);
    });

    testWidgets(
      '200% text scale with long Vietnamese query and long host list does not overflow on mobile or desktop',
      (tester) async {
        final msg = chatMessage(
          17,
          role: AiMessageRole.tool,
          state: AiMessageState.done,
          parts: [
            ToolCallPart.parsed(
              id: 's8',
              name: 'search_source',
              args: const {
                'query': 'nhạc tiếng Anh nghe khi lái xe đêm khuya giống Blinding Lights của The Weeknd nhưng chậm hơn',
              },
            ),
            const ToolResultPart(
              id: 's8',
              name: 'search_source',
              content: [
                TextPart(
                  '{"source":"NhacCuaTui","items":["1|Blinding Lights|The Weeknd"]}',
                ),
              ],
            ),
            const SentPart(
              callId: 's8',
              state: SentState.finished,
              installId: 'nct',
              source: 'NhacCuaTui',
              hosts: [
                'nhaccuatui.com',
                'graph.nhaccuatui.com',
                'stc-id.nixcdn.com',
                'api-v2.streaming-cdn.example.com',
                'edge-asia-southeast.streaming-cdn.example.com',
              ],
              hostsMore: true,
              runs: [
                SentRun(
                  script: 'search',
                  fields: [
                    SentField(
                      label: 'query',
                      value: 'nhạc tiếng Anh nghe khi lái xe đêm khuya giống Blinding Lights của The Weeknd nhưng chậm hơn',
                    ),
                  ],
                ),
              ],
            ),
          ],
        );

        for (final (size, expectedShell) in const [
          (Size(360, 900), FormFactor.mobile),
          (Size(KBreakpoints.desktop, 900), FormFactor.desktop),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await _pump(
            tester,
            msg,
            locale: const Locale('vi'),
            textScale: 2.0,
            size: size,
          );
          expect(
            FormFactor.of(tester.element(find.byType(ToolCard))),
            expectedShell,
          );
          expect(tester.takeException(), isNull);
          expect(find.textContaining('và các host khác'), findsOneWidget);
          expect(
            find.textContaining('nhạc tiếng Anh nghe khi lái xe đêm khuya'),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets(
      'F7: open source card at 200% text scale with songs and collections does not overflow on mobile or desktop',
      (tester) async {
        final msg = chatMessage(
          18,
          role: AiMessageRole.tool,
          state: AiMessageState.done,
          parts: [
            ToolCallPart.parsed(
              id: 's9',
              name: 'search_source',
              args: const {'query': 'ed sheeran divide'},
            ),
            const ToolResultPart(
              id: 's9',
              name: 'search_source',
              content: [
                TextPart(
                  '{"source":"YouTube","items":['
                  '"1|Shape of You (Acoustic Live at Wembley Stadium)|Ed Sheeran",'
                  '"2|Castle on the Hill (Extended Version)|Ed Sheeran"],'
                  '"collections":['
                  '"a1.0|album|Divide (Deluxe Edition Extended)|Ed Sheeran",'
                  '"a1.1|album|Equals (Tour Edition)|Ed Sheeran"]}',
                ),
              ],
            ),
            const SentPart(
              callId: 's9',
              state: SentState.finished,
              installId: 'yt',
              source: 'YouTube',
              hosts: ['youtube.com', 'music.youtube.com'],
              runs: [
                SentRun(
                  script: 'search',
                  fields: [
                    SentField(label: 'query', value: 'ed sheeran divide'),
                  ],
                ),
              ],
            ),
          ],
        );

        for (final (size, expectedShell) in const [
          (Size(360, 900), FormFactor.mobile),
          (Size(KBreakpoints.desktop, 900), FormFactor.desktop),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await _pump(
            tester,
            msg,
            locale: const Locale('vi'),
            textScale: 2.0,
            size: size,
          );
          expect(
            FormFactor.of(tester.element(find.byType(ToolCard))),
            expectedShell,
          );
          await tester.tap(find.text('Tìm trên YouTube'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Bài'), findsOneWidget);
          expect(find.text('Album'), findsOneWidget);
          expect(
            find.text('Shape of You (Acoustic Live at Wembley Stadium)'),
            findsOneWidget,
          );
          expect(find.text('Divide (Deluxe Edition Extended)'), findsOneWidget);
        }
      },
    );

    testWidgets(
      'F7: album rows screen-reader label uses localized album label, never English sections',
      (tester) async {
        final msg = chatMessage(
          19,
          role: AiMessageRole.tool,
          state: AiMessageState.done,
          parts: [
            ToolCallPart.parsed(
              id: 's10',
              name: 'search_source',
              args: const {'query': 'divide'},
            ),
            const ToolResultPart(
              id: 's10',
              name: 'search_source',
              content: [
                TextPart(
                  '{"source":"YouTube","items":[],'
                  '"collections":['
                  '"a1.0|album|Divide|Ed Sheeran",'
                  '"a1.1|album|Multiply|Ed Sheeran"]}',
                ),
              ],
            ),
            const SentPart(
              callId: 's10',
              state: SentState.finished,
              installId: 'yt',
              source: 'YouTube',
              hosts: ['youtube.com'],
            ),
          ],
        );

        final semantics = tester.ensureSemantics();
        try {
          await _pump(tester, msg, locale: const Locale('en'));
          await tester.tap(find.text('Search on YouTube'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byType(SourceCollectionRows),
              matching: find.bySemanticsLabel('2 albums'),
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp('section', caseSensitive: false)),
            findsNothing,
          );

          await tester.pumpWidget(const SizedBox());
          await _pump(tester, msg, locale: const Locale('vi'));
          await tester.tap(find.text('Tìm trên YouTube'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byType(SourceCollectionRows),
              matching: find.bySemanticsLabel('2 album'),
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp('section', caseSensitive: false)),
            findsNothing,
          );
        } finally {
          semantics.dispose();
        }
      },
    );
  });
}
