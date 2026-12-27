import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/library/domain/cloud/cloud_lyrics.dart';
import 'package:hilody/src/lyrics/domain/embedded_lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';

import '../../database/support/test_db.dart';
import '../../online/proxy/support/scripted_network_cost.dart';
import '../support/lyrics_harness.dart';

class _Server implements CloudLyrics {
  final answer = Completer<LyricsText?>();
  int asked = 0;

  @override
  Future<LyricsText?> fetch(
    String sourceUid,
    String locator, {
    String? revision,
    required CancelToken cancel,
  }) {
    asked++;
    return answer.future;
  }
}

const _copy = LocalCopyFile(fileName: '1.flac', format: 'flac');
const _path = '/offline/1.flac';

/// A cloud track that plays from its local copy.
void main() {
  late _Server server;
  late LyricsHarness h;
  late TrackId id;
  late ProviderSubscription<TrackLyrics> sub;
  late ScriptedCost cost;

  Future<void> start({
    bool offline = false,
    bool stream = false,
    bool locked = false,
    String? embedded,
    Duration? wait,
  }) async {
    server = _Server();
    cost = ScriptedCost();
    if (offline) cost.current = NetworkCostLevel.offline;
    h = LyricsHarness(
      extra: [
        cloudLyricsProvider.overrideWithValue(server),
        networkCostProvider.overrideWithValue(cost),
        if (locked)
          cloudSourceBlockProvider(SourceKind.subsonic)
              .overrideWithValue(CloudSourceBlock.locked),
        if (wait != null) cloudLyricsCopyWaitProvider.overrideWithValue(wait),
      ],
    );
    addTearDown(h.dispose);
    final source = await addSource(h.db, kind: SourceKind.subsonic);
    id = TrackId(
      await addTrack(h.db, source, locator: 's-1', status: TrackStatus.remote),
    );
    h.resolver.answers[id] = stream
        ? RemoteStream(
            Uri.parse('https://nav.example/s-1'),
            null,
            origin: const CloudOrigin('u', kind: 'subsonic'),
            sourceName: 'Nhà',
          )
        : LocalCopy(_path, null, trackId: id.value, file: _copy);
    if (embedded != null) {
      h.reader.tags[_path] = EmbeddedLyrics(text: embedded);
    }
    sub = h.container.listen(trackLyricsProvider(id), (_, _) {});
  }

  Future<void> shows(String line) => h.until(() {
    final state = sub.read();
    return state is LyricsShown && state.lyrics.lines.last.text == line;
  });

  test('the server is still asked', () async {
    await start();
    await h.until(() => server.asked == 1);
    server.answer.complete(const LyricsText('[00:01.00]from the server'));
    await shows('from the server');
  });

  test('embedded lyrics show while the server has not answered', () async {
    await start(embedded: '[00:01.00]in the file');
    await h.until(() => server.asked == 1);
    await shows('in the file');
  });

  Future<void> answer(String text) async {
    await h.until(() => server.asked == 1);
    server.answer.complete(LyricsText(text));
    await pumpEventQueue();
  }

  test('timed server lyrics replace untimed embedded ones', () async {
    await start(embedded: 'in the file');
    await shows('in the file');
    await answer('[00:01.00]from the server');
    await shows('from the server');
  });

  for (final (name, embedded, server) in [
    ('timed over untimed', '[00:01.00]in the file', 'from the server'),
    ('both timed', '[00:01.00]in the file', '[00:01.00]from the server'),
    ('both untimed', 'in the file', 'from the server'),
  ]) {
    test('embedded lyrics stay: $name', () async {
      await start(embedded: embedded);
      await answer(server);
      await shows('in the file');
    });
  }

  test('offline asks nothing and does not stay loading', () async {
    await start(offline: true);
    await h.until(() => sub.read() is! LyricsLoading);
    expect(server.asked, 0);
  });

  test('offline shows embedded lyrics at once', () async {
    await start(offline: true, embedded: '[00:01.00]in the file');
    await shows('in the file');
    expect(server.asked, 0);
  });

  test('the server is asked when the network comes back', () async {
    await start(offline: true);
    await h.until(() => cost.hasListener);
    cost.current = NetworkCostLevel.unmetered;
    cost.emit(NetworkCostLevel.unmetered);
    await answer('[00:01.00]from the server');
    await shows('from the server');
  });

  test('the network is no longer watched once nothing reads', () async {
    await start(offline: true);
    await h.until(() => cost.hasListener);
    sub.close();
    await h.until(() => !cost.hasListener);
  });

  test('a locked source is not asked, and embedded lyrics show', () async {
    await start(locked: true, embedded: '[00:01.00]in the file');
    await shows('in the file');
    await pumpEventQueue();
    expect(server.asked, 0);
  });

  test('a copy stops waiting for a silent server', () async {
    await start(wait: Duration.zero);
    await h.until(() => server.asked == 1);
    await h.until(() => sub.read() is! LyricsLoading);
  });

  test('a stream has no such limit', () async {
    await start(stream: true, wait: Duration.zero);
    await h.until(() => server.asked == 1);
    await pumpEventQueue();
    expect(sub.read(), isA<LyricsLoading>());
    await answer('[00:01.00]from the server');
    await shows('from the server');
  });
}
