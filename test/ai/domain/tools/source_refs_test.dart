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
          value: encodeScriptCallHandleValue(
            script: 'music.genre',
            input: 'pop',
          ),
          title: 'Pop',
        );
        final t0 = issuer.issueTab(
          value: encodeScriptCallHandleValue(script: 'tab', input: 'charts'),
          title: 'Charts',
        );
        final n = issuer.issueNext(
          'tok_page_2',
          origin: const SourceNextOrigin(page: 'search', target: 'pop'),
        );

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
        expect(decodeNextHandleValue(issuer.handles['n412']!.value), (
          token: 'tok_page_2',
          origin: const SourceNextOrigin(page: 'search', target: 'pop'),
        ));
        expect(decodeScriptCallHandleValue(issuer.handles['g412.0']!.value), (
          script: 'music.genre',
          input: 'pop',
        ));
      },
    );
  });

  group('handle validation in tools', () {
    final refs = SourceRefs.fromParts([
      SentPart(
        callId: 'c1',
        state: SentState.finished,
        installId: 'src.yt',
        handles: {
          'a10.0': const SentHandle(
            kind: 'album',
            value: 'yt_alb_1',
            title: 'Divide',
          ),
          'a10.1': const SentHandle(
            kind: 'album',
            value: 'yt_alb_2',
            title: 'Multiply',
          ),
          'g10.0': const SentHandle(
            kind: 'genre',
            value: '{"script":"genre","input":"pop"}',
            title: 'Pop',
          ),
          't10.0': const SentHandle(
            kind: 'tab',
            value: '{"script":"tab","input":"charts"}',
            title: 'Charts',
          ),
          'n10': SentHandle(
            kind: 'next',
            value: encodeNextHandleValue(
              token: 'yt_search_next',
              origin: const SourceNextOrigin(page: 'search', target: 'pop'),
            ),
          ),
          'n11': SentHandle(
            kind: 'next',
            value: encodeNextHandleValue(
              token: 'yt_album_next',
              origin: const SourceNextOrigin(page: 'album', target: 'yt_alb_1'),
            ),
          ),
          'n12': SentHandle(
            kind: 'next',
            value: encodeNextHandleValue(
              token: 'yt_genre_next',
              origin: const SourceNextOrigin(
                page: 'genre',
                target: '{"script":"genre","input":"pop"}',
              ),
            ),
          ),
          'n13': SentHandle(
            kind: 'next',
            value: encodeNextHandleValue(
              token: 'yt_related_next',
              origin: const SourceNextOrigin(page: 'related', target: '99'),
            ),
          ),
          'n_legacy': const SentHandle(kind: 'next', value: 'raw_unscoped_tok'),
        },
      ),
      SentPart(
        callId: 'c2',
        state: SentState.finished,
        installId: 'src.nct',
        handles: {
          'a20.0': const SentHandle(
            kind: 'album',
            value: 'nct_alb_1',
            title: 'NCT Alb',
          ),
          'n20': SentHandle(
            kind: 'next',
            value: encodeNextHandleValue(
              token: 'nct_next_token',
              origin: const SourceNextOrigin(page: 'search', target: 'pop'),
            ),
          ),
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

    test('next handle is bound to its origin page kind and target, failing closed on mismatch or unknown origin', () async {
      final sources = FakeSources(
        list: const [_yt],
        seeds: const {99: SeedTrackFound(installId: 'src.yt')},
      );
      final env = fakeEnv(sources: sources, sourceRefs: refs);

      // Search next -> album page refused, zero starts.
      final searchToAlbum = await tool('browse_source')
          .run({'page': 'album', 'ref': 'a10.0', 'next': 'n10'}, env);
      expect(searchToAlbum.isError, isTrue);
      expect(searchToAlbum.text, refNotFromResultText);
      expect(searchToAlbum.sent!.state, SentState.nothing);

      // Album next -> search refused, zero starts.
      final albumToSearch = await tool('search_source')
          .run({'query': 'pop', 'next': 'n11'}, env);
      expect(albumToSearch.isError, isTrue);
      expect(albumToSearch.text, refNotFromResultText);
      expect(albumToSearch.sent!.state, SentState.nothing);

      // Search next with different query refused, zero starts.
      final diffQuery = await tool('search_source')
          .run({'query': 'rock', 'next': 'n10'}, env);
      expect(diffQuery.isError, isTrue);
      expect(diffQuery.text, refNotFromResultText);

      // Album next for album 1 passed to album 2 refused, zero starts.
      final diffAlbum = await tool('browse_source')
          .run({'page': 'album', 'ref': 'a10.1', 'next': 'n11'}, env);
      expect(diffAlbum.isError, isTrue);
      expect(diffAlbum.text, refNotFromResultText);

      // Legacy / unknown-origin next token fails closed, zero starts.
      final legacySearch = await tool('search_source')
          .run({'query': 'pop', 'next': 'n_legacy'}, env);
      expect(legacySearch.isError, isTrue);
      expect(legacySearch.text, refNotFromResultText);

      final legacyAlbum = await tool('browse_source')
          .run({'page': 'album', 'ref': 'a10.0', 'next': 'n_legacy'}, env);
      expect(legacyAlbum.isError, isTrue);
      expect(legacyAlbum.text, refNotFromResultText);

      expect(sources.searchCalls, isEmpty);
      expect(sources.browseCalls, isEmpty);

      // Matching pagination returns the original raw token for each page kind.
      final s = await tool('search_source')
          .run({'query': 'pop', 'next': 'n10'}, env);
      expect(s.isError, isFalse);
      expect(sources.searchCalls.single.nextToken, 'yt_search_next');

      final alb = await tool('browse_source')
          .run({'page': 'album', 'ref': 'a10.0', 'next': 'n11'}, env);
      expect(alb.isError, isFalse);
      expect(sources.browseCalls.last.value, 'yt_alb_1');
      expect(sources.browseCalls.last.nextToken, 'yt_album_next');

      final g = await tool('browse_source')
          .run({'page': 'genre', 'ref': 'g10.0', 'next': 'n12'}, env);
      expect(g.isError, isFalse);
      expect(
        sources.browseCalls.last.value,
        '{"script":"genre","input":"pop"}',
      );
      expect(sources.browseCalls.last.valueTitle, 'Pop');
      expect(sources.browseCalls.last.nextToken, 'yt_genre_next');

      final rel = await tool('browse_source')
          .run({'page': 'related', 'trackId': 99, 'next': 'n13'}, env);
      expect(rel.isError, isFalse);
      expect(sources.browseCalls.last.nextToken, 'yt_related_next');
    });
  });
}
