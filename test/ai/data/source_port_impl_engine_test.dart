import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/source_port_impl.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/item_caps.dart';
import 'package:hilody/src/ai/domain/tools/source_port.dart';
import 'package:hilody/src/ai/domain/tools/source_tools.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/title_language.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/domain/source/source_list.dart';
import 'package:hilody/src/plugins/data/run/plugin_pauses.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_store.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import '../../online/tracks/tracks_test_support.dart';
import '../../plugins/data/store_test_support.dart';
import '../domain/loop/loop_fixtures.dart';
import '../domain/tools/fake_tool_env.dart';

import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/permission.dart';

class _NoopDetector implements TitleLanguageDetector {
  @override
  Future<List<String?>> detect(List<String> titles) async =>
      List<String?>.filled(titles.length, null);
}

class _FakeTimer implements Timer {
  _FakeTimer({
    required this.fireAt,
    required this.period,
    required this.callback,
  });

  DateTime fireAt;
  final Duration? period;
  final void Function(Timer timer) callback;
  var _tick = 0;
  var _active = true;

  @override
  int get tick => _tick;

  @override
  bool get isActive => _active;

  @override
  void cancel() {
    _active = false;
  }
}

/// Deterministic virtual clock and timer zone so cancel-poll and deadline
/// tests run without wall-clock sleeps.
class _FakeClock {
  _FakeClock(this.now);

  DateTime now;
  final List<_FakeTimer> _timers = [];

  T run<T>(T Function() body) => runZoned(
    body,
    zoneSpecification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, f) {
        final d = duration < Duration.zero ? Duration.zero : duration;
        final t = _FakeTimer(
          fireAt: now.add(d),
          period: null,
          callback: (_) => f(),
        );
        _timers.add(t);
        return t;
      },
      createPeriodicTimer: (self, parent, zone, period, f) {
        final p = period <= Duration.zero
            ? const Duration(microseconds: 1)
            : period;
        final t = _FakeTimer(fireAt: now.add(p), period: p, callback: f);
        _timers.add(t);
        return t;
      },
    ),
  );

  Future<void> _drainMicrotasks() async {}

  Future<void> elapse(Duration delta) async {
    final target = now.add(delta);
    await _drainMicrotasks();
    while (true) {
      _timers.removeWhere((t) => !t.isActive);
      _FakeTimer? next;
      for (final t in _timers) {
        if (!t.fireAt.isAfter(target) &&
            (next == null || t.fireAt.isBefore(next.fireAt))) {
          next = t;
        }
      }
      if (next == null) break;
      now = next.fireAt;
      next._tick++;
      if (next.period != null) {
        next.fireAt = now.add(next.period!);
      } else {
        next._active = false;
      }
      next.callback(next);
      await _drainMicrotasks();
    }
    now = target;
    await _drainMicrotasks();
  }
}

/// Extends [FakePluginRunner] so tests can attach `contactedHosts` to a
/// caller-cancelled run (simulating an in-flight request when cut by priority).
class _HostAwareRunner extends FakePluginRunner {
  List<String> cancelledHosts = const [];

  @override
  Future<RunOutcome> run(request, {cancel}) async {
    final outcome = await super.run(request, cancel: cancel);
    if (outcome is RunCancelled &&
        outcome.contactedHosts.isEmpty &&
        cancelledHosts.isNotEmpty) {
      return RunCancelled(outcome.reason, contactedHosts: cancelledHosts);
    }
    return outcome;
  }
}

const _fullScripts = {
  'music.search': 'search.js',
  'music.stream': 'stream.js',
  'music.home': 'home.js',
  'music.genre': 'genre.js',
  'music.album': 'album.js',
  'music.playlist': 'playlist.js',
  'music.artist': 'artist.js',
  'music.related': 'related.js',
  'tab': 'tab.js',
};

const _fullCaps = OnlineCapabilities(
  home: true,
  genre: true,
  album: true,
  playlist: true,
  artist: true,
  related: true,
);

/// Simulates `ToolBatch._execute`'s real `recordSent` validation (`isValidStartSent`,
/// `canExtendStartSent`) so tests verify strict sent-record compliance.
class _StrictStartRecorder {
  SentPart? committed;
  final List<ToolSent> calls = [];
  bool Function(int callIndex, ToolSent sent)? allow;

  Future<bool> call(ToolSent sent) async {
    calls.add(sent);
    final idx = calls.length;
    if (allow != null && !allow!(idx, sent)) return false;
    final incoming = snapshotSentPart(
      sent.toPart('c1'),
      state: SentState.started,
    );
    final valid = committed == null
        ? isValidStartSent(incoming)
        : canExtendStartSent(committed!, incoming);
    if (!valid) return false;
    committed = committed == null
        ? incoming
        : mergeSentParts(committed!, incoming);
    return true;
  }
}

void main() {
  late AppDatabase db;
  late PluginRows pluginRows;
  late PluginConfigStore configStore;
  late OnlineTrackWriter trackWriter;
  late _HostAwareRunner runner;
  late InstallRunQueue queue;
  late PluginPauses pauses;
  late Set<String> locked;
  late StreamingRunClient searchClient;
  late OnlineBrowseClient browseClient;
  late DateTime now;
  late OnlineSourcesView view;
  late Map<String, SourceScripts> scriptsById;

  final idA = testInstallId(1);
  final idB = testInstallId(2);

  SourcePortImpl makePort({
    Duration cancelPollInterval = aiSourceCancelPollInterval,
    Duration queueMaxWait = aiSourceQueueMaxWait,
  }) => SourcePortImpl(
    readSources: () async => view,
    readScripts: (id) async => scriptsById[id] ?? const SourceNotInstalled(),
    readPauses: () => pauses,
    readPluginRows: () => pluginRows,
    readConfigStore: () => configStore,
    readSearchClient: () => searchClient,
    readBrowseClient: () => browseClient,
    readTrackWriter: () => trackWriter,
    readDb: () => db,
    now: () => now,
    cancelPollInterval: cancelPollInterval,
    queueMaxWait: queueMaxWait,
  );

  DeclaredScripts declared(String id) => DeclaredScripts(id, _fullScripts);

  setUp(() async {
    // Real time base: the tools compute their deadline from the real clock.
    now = DateTime.now();
    db = openTestDb();
    pluginRows = PluginRows(db, clock: () => now.millisecondsSinceEpoch);
    configStore = configOf(db, pluginRows);
    trackWriter = OnlineTrackWriter(
      db,
      pluginRows,
      configStore,
      storageOf(db),
      detector: _NoopDetector(),
      readRules: () => LibraryReadRules.defaults,
      albumGrouping: () => AlbumGrouping.defaults,
      now: () => now.millisecondsSinceEpoch,
    );
    runner = _HostAwareRunner();
    queue = InstallRunQueue();
    pauses = PluginPauses(now: () => now);
    locked = <String>{};
    searchClient = StreamingRunClient(
      runner,
      queue: queue,
      lockedIds: () async => locked,
    );
    browseClient = OnlineBrowseClient(runner, queue, () async => locked);

    await installStreaming(
      pluginRows,
      installId: idA,
      source: const PluginSource.repo('https://repo.example/a.json', 'a'),
      manifest: streamingWith(name: 'YouTube', script: _fullScripts),
    );
    await installStreaming(
      pluginRows,
      installId: idB,
      source: const PluginSource.repo('https://repo.example/b.json', 'b'),
      manifest: streamingWith(name: 'NhacCuaTui', script: _fullScripts),
    );

    view = OnlineSourcesView(
      unlocked: true,
      currentId: idA,
      rows: [
        SourceRowData(
          installId: idA,
          name: 'YouTube',
          capabilities: _fullCaps,
          locked: false,
          pinned: false,
          usedAt: null,
          isCurrent: true,
          broken: false,
        ),
        SourceRowData(
          installId: idB,
          name: 'NhacCuaTui',
          capabilities: _fullCaps,
          locked: false,
          pinned: false,
          usedAt: null,
          isCurrent: false,
          broken: false,
        ),
      ],
    );
    scriptsById = {
      idA: SourceReady(declared(idA)),
      idB: SourceReady(declared(idB)),
    };
  });

  tearDown(() async {
    pauses.dispose();
    await db.close();
  });

  group('broken current, related resolution, bad inputs, cancel, settings, artist/home', () {
    test('blank query, 201-rune query, and URL-shaped stored id return error text without throwing', () async {
      final port = makePort();
      final env = fakeEnv(sources: FakeSources());
      final wiredEnv = env.copyWith(sources: port);
      final reported = <Object>[];

      Future<ToolOutcome> runGuarded(
        AiTool tool,
        Map<String, Object?> args,
      ) async {
        try {
          return await tool.run(args, wiredEnv);
        } on Object catch (e) {
          reported.add(e);
          rethrow;
        }
      }

      const searchTool = SearchSourceTool();
      const browseTool = BrowseSourceTool();

      final blank = await runGuarded(searchTool, {'query': '   '});
      expect(blank.isError, isTrue);
      expect(blank.sent!.state, SentState.nothing);

      final long201 = await runGuarded(searchTool, {'query': 'a' * 201});
      expect(long201.isError, isTrue);
      expect(long201.sent!.state, SentState.nothing);

      // Plant a URL-shaped locator in DB for idA
      final srcIds = await trackWriter.insertMissingCards(idA, [
        track('valid_tmp', title: 'Bad'),
      ]);
      final badTrackId = srcIds.single.value;
      await db.customStatement(
        'UPDATE tracks SET locator = ?, rel_path = ? WHERE id = ?',
        [
          'https://evil.example/track/1',
          'https://evil.example/track/1',
          badTrackId,
        ],
      );

      final urlId = await runGuarded(browseTool, {
        'page': 'related',
        'trackId': badTrackId,
      });
      expect(urlId.isError, isTrue);
      expect(urlId.text, contains('invalid'));
      expect(urlId.sent!.state, SentState.nothing);
      expect(reported, isEmpty);
      expect(runner.calls, isEmpty);
    });

    test('end-to-end chat turn runs list_sources, search_source, and browse_source via handles', () async {
      runner.answer(
        idA,
        'music.search',
        RunOk(
          jsonEncode({
            'items': [
              {'id': 'trk_e2e', 'title': 'Shape of You', 'artist': 'Ed'},
              {
                'kind': 'album',
                'id': 'alb_e2e',
                'title': 'Divide',
                'artist': 'Ed',
              },
            ],
            'next': 'tok_e2e',
          }),
          contactedHosts: const ['music.youtube.com'],
        ),
      );
      runner.answer(
        idA,
        'music.album',
        RunOk(
          jsonEncode({
            'title': 'Divide',
            'items': [
              {'id': 'trk_alb_1', 'title': 'Eraser', 'artist': 'Ed'},
            ],
          }),
          contactedHosts: const ['album.youtube.com'],
        ),
      );

      final port = makePort();
      late Rig rig;
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: sourceToolProvider.tools,
        script: [
          replies(
            '',
            calls: [
              toolCall('list_sources', const {}),
              toolCall('search_source', const {'query': 'shape'}),
            ],
          ),
          replies('found it'),
        ],
      );
      addTearDown(rig.dispose);
      rig.env.toolEnv = fakeEnv().copyWith(sources: port);

      await rig.send('find shape of you');
      expect(rig.errors, isEmpty);

      final cards = await rig.cards();
      expect(cards, hasLength(2));
      expect(cards[0].state, AiMessageState.done);
      expect(cards[1].state, AiMessageState.done);

      final listSent = cards[0].parts.whereType<SentPart>().single;
      expect(listSent.state, SentState.nothing);

      final searchCard = cards[1];
      final searchSent = searchCard.parts.whereType<SentPart>().single;
      expect(searchSent.state, SentState.finished);
      expect(searchSent.hosts, ['music.youtube.com']);
      final expectedHandle = 'a${searchCard.id}.0';
      expect(
        searchSent.handles.keys,
        containsAll([expectedHandle, 'n${searchCard.id}']),
      );

      // Follow-up turn resolves the issued handle from the stored SentPart.
      rig.runner.script.addAll([
        replies(
          '',
          calls: [
            toolCall('browse_source', {'page': 'album', 'ref': expectedHandle}),
          ],
        ),
        replies('opened album'),
      ]);
      await rig.send('open that album');
      expect(rig.errors, isEmpty);

      final allCards = await rig.cards();
      expect(allCards, hasLength(3));
      final browseCard = allCards.last;
      expect(browseCard.state, AiMessageState.done);
      final browseSent = browseCard.parts.whereType<SentPart>().single;
      expect(browseSent.state, SentState.finished);
      expect(browseSent.hosts, ['album.youtube.com']);
      expect(browseSent.runs.single.script, 'music.album');
      expect(runner.calls.last.input, {'id': 'alb_e2e'});
    });
  });

  group('cap per start, rate-limit stop, paused expiry, cancel in writer, shared budget, hostsMore', () {
    test('paused install refusal is remembered after pause expires within turn, then accepted next turn', () async {
      final port = makePort();
      pauses.pause(idA, const Duration(seconds: 20));
      runner.answer(
        idA,
        'music.search',
        RunOk(
          jsonEncode({
            'items': [
              {'id': 'after_pause', 'title': 'Ready Again'},
            ],
          }),
        ),
      );

      final searchTool = const SearchSourceTool();
      final first = await searchTool.run({
        'query': 'hello',
      }, fakeEnv().copyWith(sources: port, now: () => now));
      expect(first.isError, isTrue);
      expect(first.text, contains('source is paused'));
      expect(
        first.sent,
        ToolSent.nothing(installId: idA, source: 'YouTube', rateLimited: true),
      );
      expect(runner.calls, isEmpty);

      // Pause expires inside the same turn.
      now = now.add(const Duration(seconds: 30));
      final sameTurnUsage = TurnItemUsage.fromParts([first.sent!.toPart('c1')]);
      final second = await searchTool.run({
        'query': 'hello',
      }, fakeEnv(usage: sameTurnUsage).copyWith(sources: port, now: () => now));
      expect(second.isError, isTrue);
      expect(second.text, contains('rate-limited'));
      expect(second.sent!.state, SentState.nothing);
      expect(runner.calls, isEmpty);

      // Next turn is accepted.
      final nextTurn = await searchTool.run({
        'query': 'hello',
      }, fakeEnv().copyWith(sources: port, now: () => now));
      expect(nextTurn.isError, isFalse);
      expect(runner.calls, hasLength(1));
    });

    test('the AI\'s runs never carry the web sign-in', () async {
      final port = makePort();
      final detail = RunOk(
        jsonEncode({
          'title': 'D',
          'artists': <Object?>[],
          'items': <Object?>[],
        }),
      );
      runner
        ..answer(
          idA,
          'music.search',
          RunOk(
            jsonEncode({
              'items': [
                {'id': 'trk_1', 'title': 'Song'},
                for (final kind in ['album', 'playlist', 'artist'])
                  {'kind': kind, 'id': '${kind}_1', 'title': kind},
              ],
            }),
          ),
        )
        ..answer(
          idA,
          'music.home',
          RunOk(
            jsonEncode([
              {'title': 'Mine', 'input': 'mine', 'script': 'tab'},
            ]),
          ),
        )
        ..answer(idA, 'tab', RunOk(jsonEncode({'items': <Object?>[]})))
        ..answer(idA, 'music.album', detail)
        ..answer(idA, 'music.playlist', detail)
        ..answer(idA, 'music.artist', detail)
        ..answer(
          idA,
          'music.genre',
          RunOk(
            jsonEncode([
              {'title': 'Pop', 'input': 'pop'},
            ]),
          ),
        )
        ..answer(
          idA,
          'music.related',
          RunOk(jsonEncode({'items': <Object?>[]})),
        );

      final found = await const SearchSourceTool().run({
        'query': 'q',
      }, fakeEnv().copyWith(sources: port, now: () => now));
      final refs = SourceRefs.fromParts([found.sent!.toPart('c1')]);
      final handles = found.sent!.handles;
      var sources = refs;
      Future<ToolOutcome> browse(Map<String, Object?> args) async {
        final out = await const BrowseSourceTool().run(
          args,
          fakeEnv(sourceRefs: sources).copyWith(sources: port, now: () => now),
        );
        expect(out.isError, isFalse, reason: out.text);
        return out;
      }

      await browse({'page': 'home'});
      for (final kind in ['album', 'playlist', 'artist']) {
        final ref = handles.entries.firstWhere((e) => e.value.kind == kind).key;
        await browse({'page': kind, 'ref': ref});
      }
      final genres = await browse({'page': 'genres'});
      sources = SourceRefs.fromParts([genres.sent!.toPart('c2')]);
      // The same script answers the list and one genre.
      runner.answer(
        idA,
        'music.genre',
        RunOk(jsonEncode({'items': <Object?>[]})),
      );
      await browse({'page': 'genre', 'ref': genres.sent!.handles.keys.first});
      // A chat from before role names stored the script without its role.
      sources = SourceRefs.fromParts([
        SentPart(
          callId: 'c3',
          state: SentState.finished,
          installId: idA,
          handles: const {
            'g9.0': SentHandle(
              kind: 'genre',
              value: '{"script":"genre","input":"pop"}',
              title: 'Pop',
            ),
          },
        ),
      ]);
      await browse({'page': 'genre', 'ref': 'g9.0'});
      // The only song of the search.
      final song = RegExp(r'(\d+)\|Song').firstMatch(found.text)!.group(1)!;
      await browse({'page': 'related', 'trackId': int.parse(song)});

      expect(
        [for (final c in runner.calls) (c.script, c.webSession)],
        [
          for (final s in [
            'music.search',
            'music.home',
            'tab',
            'music.album',
            'music.playlist',
            'music.artist',
            'music.genre',
            'music.genre',
            'music.genre',
            'music.related',
          ])
            (s, false),
        ],
      );
    });

    test('shared 25 s budget from tool entry covers delayed setup plus slow run and refuses expired starts', () async {
      final clock = _FakeClock(now);
      var setupDelay = const Duration(seconds: 20);
      final port = SourcePortImpl(
        readSources: () async => view,
        readScripts: (id) async {
          clock.now = clock.now.add(setupDelay);
          return scriptsById[id] ?? const SourceNotInstalled();
        },
        readPauses: () => pauses,
        readPluginRows: () => pluginRows,
        readConfigStore: () => configStore,
        readSearchClient: () => searchClient,
        readBrowseClient: () => browseClient,
        readTrackWriter: () => trackWriter,
        readDb: () => db,
        now: () => clock.now,
      );

      // 1. Setup consumes 20 s of the 25 s budget -> slow run times out after 5 s more.
      await clock.run(() async {
        final runStarted = Completer<void>();
        runner.on(idA, 'music.home', (req, cancel) async {
          if (!runStarted.isCompleted) runStarted.complete();
          final done = Completer<RunOutcome>();
          cancel?.listen(() {
            if (!done.isCompleted) {
              done.complete(const RunCancelled(RunCancelReason.caller));
            }
          });
          return done.future;
        });

        final future = const BrowseSourceTool().run({
          'page': 'home',
        }, fakeEnv(now: () => clock.now).copyWith(sources: port));
        await runStarted.future;

        var settled = false;
        unawaited(future.then((_) => settled = true));
        await clock.elapse(const Duration(seconds: 4));
        expect(settled, isFalse);

        await clock.elapse(const Duration(seconds: 1));
        expect(settled, isTrue);
        final outcome = await future;
        expect(outcome.isError, isTrue);
        expect(outcome.text, 'source timed out');
      });

      // 2. Setup consumes the entire 25 s budget -> start refused before dispatch.
      runner.calls.clear();
      setupDelay = sourcePortDeadline;
      final rec = _StrictStartRecorder();
      final expired = await const BrowseSourceTool().run(
        {'page': 'home'},
        fakeEnv(
          now: () => clock.now,
          recordSent: rec.call,
        ).copyWith(sources: port),
      );
      expect(expired.isError, isTrue);
      expect(expired.text, 'source timed out');
      expect(expired.sent!.state, SentState.nothing);
      expect(rec.calls, isEmpty);
      expect(runner.calls, isEmpty);
    });

    test('hostsMore is preserved across attempts into final ToolSent, tool outcome, and persisted SentPart', () async {
      final port = makePort();
      runner.answer(
        idA,
        'music.home',
        RunOk(
          jsonEncode([
            {'title': 'Top', 'script': 'tab', 'input': 'top'},
          ]),
          contactedHosts: const ['h1.example'],
          hostsMore: true,
        ),
      );
      runner.answer(
        idA,
        'tab',
        RunOk(
          jsonEncode({
            'sections': [
              {
                'title': 'Hits',
                'items': [
                  {'id': 'hm_1', 'title': 'Track 1'},
                ],
              },
            ],
          }),
          contactedHosts: const ['h2.example'],
          hostsMore: false,
        ),
      );

      final outcome = await const BrowseSourceTool().run({
        'page': 'home',
      }, fakeEnv().copyWith(sources: port));
      expect(outcome.isError, isFalse);
      expect(outcome.sent!.hosts, ['h1.example', 'h2.example']);
      expect(outcome.sent!.hostsMore, isTrue);

      final startedPart = SentPart(
        callId: 'c1',
        state: SentState.started,
        installId: idA,
        source: 'YouTube',
        runs: [outcome.sent!.runs.first],
      );
      final merged = mergeSentParts(startedPart, outcome.sent!.toPart('c1'));
      expect(merged.hostsMore, isTrue);
      expect(merged.hosts, ['h1.example', 'h2.example']);
    });
  });

  group('the byte cut', () {
    test('counts the next page handle of a page that has one', () {
      SourceSongRow row(int length) => SourceSongRow(
        trackId: 0,
        title: 'x' * min(length, 200),
        artist: 'y' * max(0, length - 200),
      );
      final full = [for (var i = 0; i < 100; i++) row(200)];
      int kept(List<SourceSongRow> songs, {required bool hasNext}) =>
          pickSourceRows(
            sourceName: 'YouTube',
            info: null,
            songs: songs,
            collections: const [],
            tabs: const [],
            dropped: 0,
            hasNext: hasNext,
          ).songs;
      final head = full.sublist(0, kept(full, hasNext: false) - 1);

      // A last row that fits only while there is no next page to name.
      final edge =
          [
            for (var n = 0; n <= 400; n++) [...head, row(n)],
          ].where(
            (songs) =>
                kept(songs, hasNext: false) == songs.length &&
                kept(songs, hasNext: true) == head.length,
          );

      expect(edge, isNotEmpty);
    });
  });
}
