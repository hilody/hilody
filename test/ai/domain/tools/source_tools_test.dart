import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/domain/tools/item_caps.dart';
import 'package:hilody/src/ai/domain/tools/source_port.dart';
import 'package:hilody/src/ai/domain/tools/source_refs.dart';
import 'package:hilody/src/ai/domain/tools/source_tools.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/domain/tools/tool_rows.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';

import 'fake_tool_env.dart';

const _allPages = [
  'search',
  'home',
  'genres',
  'genre',
  'album',
  'playlist',
  'artist',
  'related',
];

const _yt = SourceInfo(
  id: 'src.yt',
  name: 'YouTube',
  state: SourceState.ready,
  pages: _allPages,
  current: true,
);

const _nct = SourceInfo(
  id: 'src.nct',
  name: 'NhacCuaTui',
  state: SourceState.ready,
  pages: ['search', 'album'],
);

Map<String, Object?> _decode(ToolOutcome o) {
  expect(o.isError, isFalse, reason: o.text);
  return jsonDecode(o.text) as Map<String, Object?>;
}

void main() {
  final registry = AiToolRegistry([sourceToolProvider]);
  AiTool tool(String name) => registry.byName(name)!;

  group('registration and schemas', () {
    test('registers list_sources, search_source, browse_source in onlineSources read group', () {
      expect(registry.all.map((t) => t.name), [
        'list_sources',
        'search_source',
        'browse_source',
      ]);
      for (final t in registry.all) {
        expect(t.group, AiToolGroup.onlineSources);
        expect(t.risk, ToolRisk.read);
        final props = (t.parameters['properties'] as Map)
            .cast<String, Object?>();
        expect(props.containsKey('offset'), isFalse);
      }

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final appRegistry = container.read(aiToolRegistryProvider);
      expect(appRegistry.byName('list_sources'), isNotNull);
      expect(appRegistry.byName('search_source'), isNotNull);
      expect(appRegistry.byName('browse_source'), isNotNull);
    });

    test(
      'songRowIdColumn lists search_source and browse_source at column 0',
      () {
        expect(songRowIdColumn['search_source'], 0);
        expect(songRowIdColumn['browse_source'], 0);
      },
    );
  });

  group('list_sources', () {
    test('returns current, all states including paused retry seconds, and SentState.nothing', () async {
      final sources = FakeSources(
        list: const [
          _yt,
          SourceInfo(
            id: 'src.locked',
            name: 'Locked',
            state: SourceState.locked,
            pages: ['search'],
          ),
          SourceInfo(
            id: 'src.paused',
            name: 'Paused',
            state: SourceState.paused,
            retryAfter: Duration(seconds: 42),
            pages: ['search'],
          ),
          SourceInfo(
            id: 'src.setup',
            name: 'Needs Setup',
            state: SourceState.needsSetup,
            pages: ['search'],
          ),
          SourceInfo(
            id: 'src.broken',
            name: 'Broken',
            state: SourceState.broken,
          ),
        ],
      );
      final o = await tool('list_sources').run({}, fakeEnv(sources: sources));
      final r = _decode(o);
      expect(o.sent, const ToolSent.nothing());
      expect(r['current'], 'src.yt');
      expect(r['items'], [
        'src.yt|YouTube|ready|search,home,genres,genre,album,playlist,artist,related',
        'src.locked|Locked|locked|search',
        'src.paused|Paused|paused (42s)|search',
        'src.setup|Needs Setup|needsSetup|search',
        'src.broken|Broken|broken|',
      ]);
    });

    test(
      'maps SourcePortUnavailable to non-thrown error with SentState.nothing',
      () async {
        final sources = FakeSources(
          listError: const SourcePortUnavailable(
            'source list not ready, try again',
          ),
        );
        final o = await tool('list_sources').run({}, fakeEnv(sources: sources));
        expect(o.isError, isTrue);
        expect(o.text, 'source list not ready, try again');
        expect(o.sent, const ToolSent.nothing());
      },
    );
  });

  group('search_source arg rules, limits, and caps', () {
    test(
      'rejects blank and >200-rune queries; accepts 200 emoji runes and trims',
      () async {
        final sources = FakeSources(list: const [_yt]);

        final blank = await tool('search_source')
            .run({'query': '   \t  '}, fakeEnv(sources: sources));
        expect(blank.isError, isTrue);
        expect(blank.sent, const ToolSent.nothing());
        expect(sources.searchCalls, isEmpty);

        final tooLong = await tool('search_source')
            .run({'query': '🎵' * 201}, fakeEnv(sources: sources));
        expect(tooLong.isError, isTrue);
        expect(tooLong.sent, const ToolSent.nothing());
        expect(sources.searchCalls, isEmpty);

        final exact200 = '🎵' * 200;
        final ok = await tool('search_source')
            .run({'query': '  $exact200  '}, fakeEnv(sources: sources));
        expect(ok.isError, isFalse);
        expect(sources.searchCalls.single.query, exact200);
        expect(sources.searchCalls.single.limit, sourcePageDefault);
      },
    );

    test('enforces default limit 20, max limit 50, and songs + collections <= limit', () async {
      final sources = FakeSources(
        list: const [_yt],
        onSearch: (_, _, {nextToken, required limit, required ctx}) async =>
            SourceOk(
              sourceName: 'YouTube',
              songs: [
                for (var i = 1; i <= 15; i++)
                  SourceSongRow(trackId: i, title: 'Song $i', artist: 'A'),
              ],
              collections: [
                for (var i = 0; i < 15; i++)
                  SourceCollectionRow(
                    kind: 'album',
                    value: 'alb_$i',
                    title: 'Album $i',
                  ),
              ],
              cut: 5,
              sent: const ToolSent(
                state: SentState.finished,
                installId: 'src.yt',
                source: 'YouTube',
                runs: [
                  SentRun(
                    script: 'search',
                    fields: [SentField(label: 'query', value: 'pop')],
                  ),
                ],
              ),
            ),
      );

      final overMax = await tool('search_source')
          .run({'query': 'pop', 'limit': 51}, fakeEnv(sources: sources));
      expect(overMax.isError, isTrue);
      expect(overMax.sent, const ToolSent.nothing());
      expect(sources.searchCalls, isEmpty);

      final zero = await tool('search_source')
          .run({'query': 'pop', 'limit': 0}, fakeEnv(sources: sources));
      expect(zero.isError, isTrue);
      expect(zero.sent, const ToolSent.nothing());
      expect(sources.searchCalls, isEmpty);

      final o = await tool('search_source').run({
        'query': 'pop',
        'limit': 20,
      }, fakeEnv(sources: sources, callRowId: 7));
      final r = _decode(o);
      final items = r['items'] as List;
      final collections = r['collections'] as List;
      expect(items.length, 15);
      expect(collections.length, 5);
      expect(items.length + collections.length, lessThanOrEqualTo(20));
      // 5 original cut + 10 collections trimmed past limit = 15
      expect(r['cut'], 15);
      expect(o.sent!.handles.length, 5);
      expect(o.sent!.handles.keys.first, 'a7.0');
    });

    test('per-turn global cap (8) and per-source cap (4) refuse before calling port', () async {
      final sources = FakeSources(list: const [_yt, _nct]);

      final globalHit = await tool('search_source').run(
        {'query': 'pop'},
        fakeEnv(
          sources: sources,
          usage: const TurnItemUsage(
            sourceRuns: maxSourceRunsPerTurn,
            sourceRunsByInstall: {'src.yt': 4, 'src.nct': 4},
          ),
        ),
      );
      expect(globalHit.isError, isTrue);
      expect(globalHit.sent!.state, SentState.nothing);
      expect(sources.searchCalls, isEmpty);

      final perSourceHit = await tool('search_source').run(
        {'query': 'pop', 'source': 'src.yt'},
        fakeEnv(
          sources: sources,
          usage: const TurnItemUsage(
            sourceRuns: 4,
            sourceRunsByInstall: {'src.yt': maxSourceRunsPerSource},
          ),
        ),
      );
      expect(perSourceHit.isError, isTrue);
      expect(perSourceHit.sent!.state, SentState.nothing);
      expect(sources.searchCalls, isEmpty);

      // Another source still within cap is allowed.
      final otherOk = await tool('search_source').run(
        {'query': 'pop', 'source': 'src.nct'},
        fakeEnv(
          sources: sources,
          usage: const TurnItemUsage(
            sourceRuns: 4,
            sourceRunsByInstall: {'src.yt': maxSourceRunsPerSource},
          ),
        ),
      );
      expect(otherOk.isError, isFalse);
      expect(sources.searchCalls, hasLength(1));
    });

    test('rate-limited source is refused for the rest of the turn without calling port', () async {
      final sources = FakeSources(list: const [_yt, _nct]);
      const usage = TurnItemUsage(
        sourceRuns: 1,
        sourceRunsByInstall: {'src.yt': 1},
        rateLimitedInstalls: {'src.yt'},
      );

      final refused = await tool('search_source')
          .run({'query': 'pop'}, fakeEnv(sources: sources, usage: usage));
      expect(refused.isError, isTrue);
      expect(refused.text, contains('rate-limited'));
      expect(refused.sent!.state, SentState.nothing);
      expect(sources.searchCalls, isEmpty);

      final other = await tool('search_source').run({
        'query': 'pop',
        'source': 'NhacCuaTui',
      }, fakeEnv(sources: sources, usage: usage));
      expect(other.isError, isFalse);
      expect(sources.searchCalls, hasLength(1));
    });

    test('non-ready current source refuses with list_sources hint and never switches', () async {
      final sources = FakeSources(
        list: const [
          SourceInfo(
            id: 'src.broken',
            name: 'Broken',
            state: SourceState.broken,
            current: true,
          ),
          _nct,
        ],
      );
      final o = await tool('search_source')
          .run({'query': 'pop'}, fakeEnv(sources: sources));
      expect(o.isError, isTrue);
      expect(o.text, contains('broken'));
      expect(o.text, contains('list_sources'));
      expect(o.sent, const ToolSent.nothing());
      expect(sources.searchCalls, isEmpty);
    });

    test('ambiguous case-insensitive source name is refused', () async {
      final sources = FakeSources(
        list: const [
          SourceInfo(
            id: 'src.1',
            name: 'Music',
            state: SourceState.ready,
            pages: ['search'],
          ),
          SourceInfo(
            id: 'src.2',
            name: 'music',
            state: SourceState.ready,
            pages: ['search'],
          ),
        ],
      );
      final o = await tool('search_source')
          .run({'query': 'pop', 'source': 'MUSIC'}, fakeEnv(sources: sources));
      expect(o.isError, isTrue);
      expect(o.text, contains('ambiguous'));
      expect(o.sent, const ToolSent.nothing());
      expect(sources.searchCalls, isEmpty);
    });
  });

  group('browse_source arg rules per page', () {
    test('validates required and forbidden args for every page before calling port', () async {
      final sources = FakeSources(list: const [_yt]);
      final env = fakeEnv(sources: sources);

      for (final page in const ['home', 'genres']) {
        expect(
          (await tool(
            'browse_source',
          ).run({'page': page, 'ref': 'a1.0'}, env)).isError,
          isTrue,
        );
        expect(
          (await tool(
            'browse_source',
          ).run({'page': page, 'trackId': 1}, env)).isError,
          isTrue,
        );
        expect(
          (await tool(
            'browse_source',
          ).run({'page': page, 'next': 'n1'}, env)).isError,
          isTrue,
        );
      }

      for (final page in const [
        'genre',
        'tab',
        'album',
        'playlist',
        'artist',
      ]) {
        expect(
          (await tool('browse_source').run({'page': page}, env)).isError,
          isTrue,
        );
        expect(
          (await tool(
            'browse_source',
          ).run({'page': page, 'ref': 'a1.0', 'trackId': 1}, env)).isError,
          isTrue,
        );
      }

      expect(
        (await tool('browse_source').run({'page': 'related'}, env)).isError,
        isTrue,
      );
      expect(
        (await tool(
          'browse_source',
        ).run({'page': 'related', 'trackId': 1, 'ref': 'a1.0'}, env)).isError,
        isTrue,
      );
      expect(sources.browseCalls, isEmpty);
    });

    test(
      'refuses page unsupported by target source before calling port',
      () async {
        final sources = FakeSources(list: const [_nct]);
        final o = await tool(
          'browse_source',
        ).run({'page': 'home', 'source': 'src.nct'}, fakeEnv(sources: sources));
        expect(o.isError, isTrue);
        expect(o.text, contains('not supported'));
        expect(o.sent!.state, SentState.nothing);
        expect(sources.browseCalls, isEmpty);
      },
    );

    test('calls env.sourceRefs() at most once even when both ref and next are given', () async {
      var refReads = 0;
      final sources = FakeSources(list: const [_yt]);
      final refs = SourceRefs.fromParts(const [
        SentPart(
          callId: 'c1',
          state: SentState.finished,
          installId: 'src.yt',
          handles: {
            'a1.0': SentHandle(kind: 'album', value: 'alb_1', title: 'Divide'),
            'n1': SentHandle(kind: 'next', value: 'tok_2'),
          },
        ),
      ]);
      final o = await tool('browse_source').run(
        {'page': 'album', 'ref': 'a1.0', 'next': 'n1'},
        fakeEnv(
          sources: sources,
          readSourceRefs: () async {
            refReads++;
            return refs;
          },
        ),
      );
      expect(o.isError, isFalse);
      expect(refReads, 1);
      expect(sources.browseCalls.single.value, 'alb_1');
      expect(sources.browseCalls.single.valueTitle, 'Divide');
      expect(sources.browseCalls.single.nextToken, 'tok_2');
    });
  });

  group('byte budget, sanitization, and knownTrackIds isolation', () {
    test('result stays <= 16 KiB with 50 long collections and issues handles only for kept rows', () async {
      final longTitle = 'Â' * 195; // multi-byte UTF-8 (~390 bytes each)
      final longArtist = 'É' * 195;
      final sources = FakeSources(
        list: const [_yt],
        onSearch: (_, _, {nextToken, required limit, required ctx}) async =>
            SourceOk(
              sourceName: 'YouTube',
              collections: [
                for (var i = 0; i < 50; i++)
                  SourceCollectionRow(
                    kind: 'album',
                    value: 'alb_$i',
                    title: '$longTitle $i',
                    artist: longArtist,
                  ),
              ],
              sent: const ToolSent(
                state: SentState.finished,
                installId: 'src.yt',
                source: 'YouTube',
                runs: [
                  SentRun(
                    script: 'search',
                    fields: [SentField(label: 'query', value: 'long')],
                  ),
                ],
              ),
            ),
      );

      final o = await tool('search_source').run({
        'query': 'long',
        'limit': 50,
      }, fakeEnv(sources: sources, callRowId: 99));
      expect(o.isError, isFalse);
      expect(utf8.encode(o.text).length, lessThanOrEqualTo(toolResultMaxBytes));
      final r = _decode(o);
      final kept = (r['collections'] as List).length;
      expect(kept, greaterThan(0));
      expect(kept, lessThan(50));
      expect(r['cut'], 50 - kept);
      expect(o.sent!.handles.length, kept);
    });

    test('genre titled "2025" leaves items empty, no top-level trackId, and knownTrackIds empty', () async {
      final sources = FakeSources(
        list: const [_yt],
        onBrowse:
            (
              _,
              _, {
              value,
              valueTitle,
              seedTrackId,
              nextToken,
              required limit,
              required ctx,
            }) async => SourceOk(
              sourceName: 'YouTube',
              genres: [
                SourceGenreRow(
                  value: encodeScriptCallHandleValue(
                    script: 'genre',
                    input: 'g_2025',
                  ),
                  title: '2025',
                ),
              ],
              sent: const ToolSent(
                state: SentState.finished,
                installId: 'src.yt',
                source: 'YouTube',
                runs: [
                  SentRun(
                    script: 'genre',
                    fields: [SentField(label: 'page', value: 'genres')],
                  ),
                ],
              ),
            ),
      );

      final o = await tool('browse_source')
          .run({'page': 'genres'}, fakeEnv(sources: sources, callRowId: 4));
      final r = _decode(o);
      expect(r['items'], isEmpty);
      expect(r.containsKey('trackId'), isFalse);
      expect(r['genres'], ['g4.0|2025']);

      final msg = AiMessage(
        id: 4,
        conversationId: 1,
        seq: 1,
        role: AiMessageRole.tool,
        state: AiMessageState.done,
        parts: [
          ToolResultPart(
            id: 't1-r1-0',
            name: 'browse_source',
            content: [TextPart(o.text)],
          ),
        ],
        createdAt: DateTime(2026),
      );
      expect(knownTrackIds([msg]), isEmpty);
    });

    test('song rows in search_source items populate knownTrackIds while collections do not', () async {
      final sources = FakeSources(
        list: const [_yt],
        onSearch: (_, _, {nextToken, required limit, required ctx}) async =>
            const SourceOk(
              sourceName: 'YouTube',
              songs: [
                SourceSongRow(
                  trackId: 42,
                  title: 'Song',
                  artist: 'A',
                  durationSec: 180,
                ),
              ],
              collections: [
                SourceCollectionRow(kind: 'album', value: '999', title: '999'),
              ],
              sent: ToolSent(
                state: SentState.finished,
                installId: 'src.yt',
                source: 'YouTube',
                runs: [
                  SentRun(
                    script: 'search',
                    fields: [SentField(label: 'query', value: 's')],
                  ),
                ],
              ),
            ),
      );
      final o = await tool('search_source')
          .run({'query': 's'}, fakeEnv(sources: sources, callRowId: 5));
      final msg = AiMessage(
        id: 5,
        conversationId: 1,
        seq: 1,
        role: AiMessageRole.tool,
        state: AiMessageState.done,
        parts: [
          ToolResultPart(
            id: 't1-r1-0',
            name: 'search_source',
            content: [TextPart(o.text)],
          ),
        ],
        createdAt: DateTime(2026),
      );
      expect(knownTrackIds([msg]), {42});
    });

    test(
      'sanitizes control and bidi characters in info and source name',
      () async {
        final sources = FakeSources(
          list: const [_yt],
          onBrowse:
              (
                _,
                _, {
                value,
                valueTitle,
                seedTrackId,
                nextToken,
                required limit,
                required ctx,
              }) async => const SourceOk(
                sourceName: 'You\u202eTube\x00',
                info: SourceDetailInfo(
                  title: 'Alb\u200bum\nLine2',
                  artist: 'Art\x07ist',
                  year: 2024,
                  trackCount: 12,
                ),
                sent: ToolSent(
                  state: SentState.finished,
                  installId: 'src.yt',
                  source: 'YouTube',
                  runs: [
                    SentRun(
                      script: 'album',
                      fields: [SentField(label: 'album id', value: 'alb_1')],
                    ),
                  ],
                ),
              ),
        );
        final refs = SourceRefs.fromParts(const [
          SentPart(
            callId: 'c1',
            state: SentState.finished,
            installId: 'src.yt',
            handles: {
              'a1.0': SentHandle(kind: 'album', value: 'alb_1', title: 'Alb'),
            },
          ),
        ]);
        final o = await tool('browse_source').run({
          'page': 'album',
          'ref': 'a1.0',
        }, fakeEnv(sources: sources, sourceRefs: refs));
        final r = _decode(o);
        expect(r['source'], 'YouTube');
        expect(r['info'], {
          'title': 'Album Line2',
          'artist': 'Artist',
          'year': 2024,
          'trackCount': 12,
        });
      },
    );
  });
}
