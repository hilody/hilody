import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/data/loop_store_adapter.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/domain/tools/source_port.dart';
import 'package:hilody/src/ai/domain/tools/source_refs.dart';
import 'package:hilody/src/ai/domain/tools/source_tools.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';

import '../../../database/support/test_db.dart';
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
  pages: _allPages,
);

void main() {
  final registry = AiToolRegistry([sourceToolProvider]);
  AiTool tool(String name) => registry.byName(name)!;

  group('SourceRefIssuer', () {
    test(
      'issues non-numeric row-scoped handles and preserves values and titles',
      () {
        final issuer = SourceRefIssuer(412);
        final a0 = issuer.issueCollection(
          kind: 'album',
          value: 'MPREb_123',
          title: 'Divide',
        );
        final a1 = issuer.issueCollection(
          kind: 'playlist',
          value: 'PL_9',
          title: 'Hits',
        );
        final g0 = issuer.issueGenre(
          value: encodeScriptCallHandleValue(script: 'genre', input: 'pop'),
          title: 'Pop',
        );
        final t0 = issuer.issueTab(
          value: encodeScriptCallHandleValue(script: 'tab', input: 'charts'),
          title: 'Charts',
        );
        final n = issuer.issueNext('tok_page_2');

        expect(
          [a0, a1, g0, t0, n],
          ['a412.0', 'a412.1', 'g412.0', 't412.0', 'n412'],
        );
        for (final h in [a0, a1, g0, t0, n]) {
          expect(RegExp(r'^\d+$').hasMatch(h), isFalse);
        }
        expect(
          issuer.handles['a412.0'],
          const SentHandle(kind: 'album', value: 'MPREb_123', title: 'Divide'),
        );
        expect(
          issuer.handles['n412'],
          const SentHandle(kind: 'next', value: 'tok_page_2'),
        );
        expect(decodeScriptCallHandleValue(issuer.handles['g412.0']!.value), (
          script: 'genre',
          input: 'pop',
        ));
      },
    );
  });

  group('handle validation in tools', () {
    final refs = SourceRefs.fromParts(const [
      SentPart(
        callId: 'c1',
        state: SentState.finished,
        installId: 'src.yt',
        handles: {
          'a10.0': SentHandle(
            kind: 'album',
            value: 'yt_alb_1',
            title: 'Divide',
          ),
          'g10.0': SentHandle(
            kind: 'genre',
            value: '{"script":"genre","input":"pop"}',
            title: 'Pop',
          ),
          't10.0': SentHandle(
            kind: 'tab',
            value: '{"script":"tab","input":"charts"}',
            title: 'Charts',
          ),
          'n10': SentHandle(kind: 'next', value: 'yt_next_token'),
        },
      ),
      SentPart(
        callId: 'c2',
        state: SentState.finished,
        installId: 'src.nct',
        handles: {
          'a20.0': SentHandle(
            kind: 'album',
            value: 'nct_alb_1',
            title: 'NCT Alb',
          ),
          'n20': SentHandle(kind: 'next', value: 'nct_next_token'),
        },
      ),
    ]);

    test('invented ref is refused and port is not called', () async {
      final sources = FakeSources(list: const [_yt]);
      final o = await tool('browse_source').run({
        'page': 'album',
        'ref': 'a999.0',
      }, fakeEnv(sources: sources, sourceRefs: refs));
      expect(o.isError, isTrue);
      expect(o.text, refNotFromResultText);
      expect(o.sent!.state, SentState.nothing);
      expect(sources.browseCalls, isEmpty);
    });

    test(
      'ref from another install is refused and port is not called',
      () async {
        final sources = FakeSources(list: const [_yt, _nct]);
        final o = await tool('browse_source').run({
          'page': 'album',
          'source': 'src.yt',
          'ref': 'a20.0',
        }, fakeEnv(sources: sources, sourceRefs: refs));
        expect(o.isError, isTrue);
        expect(o.text, refNotFromResultText);
        expect(o.sent!.state, SentState.nothing);
        expect(sources.browseCalls, isEmpty);

        final nextOther = await tool('search_source').run({
          'query': 'pop',
          'source': 'src.yt',
          'next': 'n20',
        }, fakeEnv(sources: sources, sourceRefs: refs));
        expect(nextOther.isError, isTrue);
        expect(nextOther.text, refNotFromResultText);
        expect(nextOther.sent!.state, SentState.nothing);
        expect(sources.searchCalls, isEmpty);
      },
    );

    test('wrong handle kind is refused and port is not called', () async {
      final sources = FakeSources(list: const [_yt]);
      final env = fakeEnv(sources: sources, sourceRefs: refs);

      // album handle passed to playlist
      final albumAsPlaylist = await tool('browse_source')
          .run({'page': 'playlist', 'ref': 'a10.0'}, env);
      expect(albumAsPlaylist.isError, isTrue);
      expect(albumAsPlaylist.text, refNotFromResultText);

      // genre handle passed to tab
      final genreAsTab = await tool('browse_source')
          .run({'page': 'tab', 'ref': 'g10.0'}, env);
      expect(genreAsTab.isError, isTrue);
      expect(genreAsTab.text, refNotFromResultText);

      // next handle passed as ref
      final nextAsRef = await tool('browse_source')
          .run({'page': 'album', 'ref': 'n10'}, env);
      expect(nextAsRef.isError, isTrue);
      expect(nextAsRef.text, refNotFromResultText);

      // album handle passed as next
      final albumAsNext = await tool('search_source')
          .run({'query': 'pop', 'next': 'a10.0'}, env);
      expect(albumAsNext.isError, isTrue);
      expect(albumAsNext.text, refNotFromResultText);

      expect(sources.browseCalls, isEmpty);
      expect(sources.searchCalls, isEmpty);
    });

    test(
      'ref from another conversation is refused via ConversationStore',
      () async {
        final db = openTestDb();
        addTearDown(db.close);
        final store = ConversationStore(db);
        final loopStore = LoopStoreAdapter(store);
        final conv1 = await store.create(
          title: 'Conv 1',
          installId: 'chat.p',
          installGeneration: 1,
          model: 'm1',
          permission: AiPermission.auto,
        );
        final conv2 = await store.create(
          title: 'Conv 2',
          installId: 'chat.p',
          installGeneration: 1,
          model: 'm1',
          permission: AiPermission.auto,
        );
        final stored = await store.append(
          NewAiMessage(
            conversationId: conv1.id,
            role: AiMessageRole.tool,
            state: AiMessageState.done,
            parts: const [
              SentPart(
                callId: 'c1',
                state: SentState.finished,
                installId: 'src.yt',
                handles: {
                  'a77.0': SentHandle(
                    kind: 'album',
                    value: 'alb_77',
                    title: 'Conv1 Alb',
                  ),
                },
              ),
            ],
          ),
        );
        expect(stored.message.id, greaterThan(0));

        final conv2Refs = SourceRefs.fromParts(
          await loopStore.sentParts(conv2.id),
        );
        final sources = FakeSources(list: const [_yt]);
        final o = await tool('browse_source').run({
          'page': 'album',
          'ref': 'a77.0',
        }, fakeEnv(sources: sources, sourceRefs: conv2Refs));
        expect(o.isError, isTrue);
        expect(o.text, refNotFromResultText);
        expect(sources.browseCalls, isEmpty);

        // Same handle resolves in conv1.
        final conv1Refs = SourceRefs.fromParts(
          await loopStore.sentParts(conv1.id),
        );
        final ok = await tool('browse_source').run({
          'page': 'album',
          'ref': 'a77.0',
        }, fakeEnv(sources: sources, sourceRefs: conv1Refs));
        expect(ok.isError, isFalse);
        expect(sources.browseCalls.single.value, 'alb_77');
      },
    );

    test('next handle maps back to the stored token in search_source and browse_source', () async {
      final sources = FakeSources(list: const [_yt]);
      final env = fakeEnv(sources: sources, sourceRefs: refs);

      final s = await tool('search_source')
          .run({'query': 'pop', 'next': 'n10'}, env);
      expect(s.isError, isFalse);
      expect(sources.searchCalls.single.nextToken, 'yt_next_token');

      final b = await tool('browse_source')
          .run({'page': 'genre', 'ref': 'g10.0', 'next': 'n10'}, env);
      expect(b.isError, isFalse);
      expect(
        sources.browseCalls.single.value,
        '{"script":"genre","input":"pop"}',
      );
      expect(sources.browseCalls.single.valueTitle, 'Pop');
      expect(sources.browseCalls.single.nextToken, 'yt_next_token');
    });
  });
}
