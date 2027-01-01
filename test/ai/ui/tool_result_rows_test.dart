import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/ui/cards/source_collection_rows.dart';
import 'package:hilody/src/ai/ui/cards/track_rows_preview.dart';
import 'package:hilody/src/ai/ui/tool_card.dart';
import 'package:hilody/src/ai/ui/tool_result_rows.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart'
    show trackRowLoaderProvider;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/chat_ui_support.dart';

Future<void> _pumpTool(
  WidgetTester tester,
  AiMessage message, {
  Locale locale = const Locale('vi'),
}) async {
  final session = FakeChatSession();
  final container = ProviderContainer(
    overrides: [
      ...chatUiOverrides(session: session),
      trackRowLoaderProvider.overrideWithValue((ids) async => []),
    ],
  );
  addTearDown(container.dispose);
  container.read(fakeChatMessagesProvider.notifier).set([message]);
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
        home: Scaffold(
          body: SingleChildScrollView(child: ToolCard(message: message)),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  test('source result splits songs, collections, genres, tabs, and info', () {
    const json =
        '{"source":"YouTube",'
        '"info":{"title":"Divide","artist":"Ed Sheeran","year":2017,"trackCount":16,"description":"ignored"},'
        '"items":["101|Shape of You|Ed Sheeran|Divide|233"],'
        '"collections":["a1.0|album|Divide|Ed Sheeran","a1.1|artist|Ed Sheeran|"],'
        '"genres":["g1.0|Pop","g1.1|2000"],'
        '"tabs":["t1.0|Trending"]}';

    final view = toolResultView('browse_source', json);
    expect(view, isA<ToolSourceResult>());
    final src = view as ToolSourceResult;
    expect(src.info?.title, 'Divide');
    expect(src.info?.artist, 'Ed Sheeran');
    expect(src.info?.year, 2017);
    expect(src.info?.trackCount, 16);
    expect(src.songs, hasLength(1));
    expect(src.songs.single.trackId, 101);
    expect(src.songs.single.title, 'Shape of You');
    expect(src.collections, hasLength(2));
    expect(src.collections[0].kind, 'album');
    expect(src.collections[0].title, 'Divide');
    expect(src.collections[1].kind, 'artist');
    expect(src.genres, ['Pop', '2000']);
    expect(src.tabs, ['Trending']);
  });

  test('audit 09-15: get_track_info retains tag fields while counting songs', () {
    const json =
        '{"total":1,"items":["42|Blinding Lights|The Weeknd|After Hours|2019|Synth-pop|en|200"]}';
    expect(isSongListTool('get_track_info'), isTrue);
    final view = toolResultView('get_track_info', json);
    expect(view, isA<ToolLines>());
    final lines = (view as ToolLines).lines;
    expect(lines.single, contains('Synth-pop'));
    expect(lines.single, contains('200'));
  });

  testWidgets('numeric genre title renders as a genre text line, not a song', (
    tester,
  ) async {
    final msg = chatMessage(
      1,
      role: AiMessageRole.tool,
      state: AiMessageState.done,
      parts: [
        ToolCallPart.parsed(
          id: 'c1',
          name: 'browse_source',
          args: const {'page': 'genres'},
        ),
        const ToolResultPart(
          id: 'c1',
          name: 'browse_source',
          content: [
            TextPart(
              '{"source":"NhacCuaTui","items":[],"genres":["g1.0|2000","g1.1|Pop"]}',
            ),
          ],
        ),
        const SentPart(
          callId: 'c1',
          state: SentState.finished,
          source: 'NhacCuaTui',
          hosts: ['nhaccuatui.com'],
          runs: [
            SentRun(
              script: 'genres',
              fields: [SentField(label: 'page', value: 'genres')],
            ),
          ],
        ),
      ],
    );

    await _pumpTool(tester, msg);
    expect(find.text('Thể loại trên NhacCuaTui'), findsOneWidget);
    expect(find.text('2 thể loại'), findsOneWidget);

    await tester.tap(find.text('Thể loại trên NhacCuaTui'));
    await tester.pumpAndSettle();

    expect(find.text('Thể loại'), findsOneWidget);
    expect(find.text('2000'), findsOneWidget);
    expect(find.text('Pop'), findsOneWidget);
    expect(find.textContaining('g1.0'), findsNothing);
    expect(find.byType(TrackRowsPreview), findsNothing);
    expect(find.byType(SourceCollectionRows), findsNothing);
  });

  testWidgets(
    'open source card renders info line, songs, and round-artist / square-album collections (non-tappable)',
    (tester) async {
      final msg = chatMessage(
        2,
        role: AiMessageRole.tool,
        state: AiMessageState.done,
        parts: [
          ToolCallPart.parsed(
            id: 'c2',
            name: 'browse_source',
            args: const {'page': 'artist', 'ref': 'a1.0'},
          ),
          const ToolResultPart(
            id: 'c2',
            name: 'browse_source',
            content: [
              TextPart(
                '{"source":"YouTube",'
                '"info":{"title":"Ed Sheeran","trackCount":10,"description":"Must not appear"},'
                '"items":["101|Shape of You|Ed Sheeran|Divide|233"],'
                '"collections":["a2.0|album|Divide|2017","a2.1|artist|Stormzy|"]}',
              ),
            ],
          ),
          const SentPart(
            callId: 'c2',
            state: SentState.finished,
            source: 'YouTube',
            hosts: ['youtube.com'],
            runs: [
              SentRun(
                script: 'music.artist',
                fields: [
                  SentField(label: 'artist id', value: 'raw_artist_id'),
                  SentField(label: 'title', value: 'Ed Sheeran'),
                ],
              ),
            ],
          ),
        ],
      );

      await _pumpTool(tester, msg);
      await tester.tap(find.text('Nghệ sĩ trên YouTube'));
      await tester.pumpAndSettle();

      // Info line present; description dropped; JSON Params block dropped.
      expect(find.text('Ed Sheeran · 10 bài'), findsOneWidget);
      expect(find.textContaining('Must not appear'), findsNothing);
      expect(find.text('Tham số'), findsNothing);

      // Songs & collections both rendered.
      expect(find.text('Bài'), findsOneWidget);
      expect(find.text('Shape of You'), findsOneWidget);
      expect(find.text('Album, nghệ sĩ, playlist'), findsOneWidget);
      expect(find.text('Divide'), findsOneWidget);
      expect(find.text('Album · 2017'), findsOneWidget);
      expect(find.text('Stormzy'), findsOneWidget);
      expect(find.text('Nghệ sĩ'), findsOneWidget);

      // Artist cover is circular; album cover is square; rows are non-tappable.
      final covers = tester
          .widgetList<KCover>(
            find.descendant(
              of: find.byType(SourceCollectionRows),
              matching: find.byType(KCover),
            ),
          )
          .toList();
      expect(covers, hasLength(2));
      expect(covers[0].circle, isFalse);
      expect(covers[1].circle, isTrue);
      expect(
        find.descendant(
          of: find.byType(SourceCollectionRows),
          matching: find.byType(InkWell),
        ),
        findsNothing,
      );
    },
  );
}
