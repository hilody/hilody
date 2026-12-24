import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/library/domain/cloud/cloud_lyrics.dart';
import 'package:hilody/src/lyrics/domain/embedded_lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/playback/domain/playable.dart';

import '../../database/support/test_db.dart';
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

class _Cost implements NetworkCost {
  _Cost(this.current);

  @override
  final NetworkCostLevel current;

  @override
  Stream<NetworkCostLevel> get changes => const Stream.empty();

  @override
  Future<void> dispose() async {}
}

const _copy = LocalCopyFile(fileName: '1.flac', format: 'flac');
const _path = '/offline/1.flac';

/// A cloud track that plays from its local copy.
void main() {
  late _Server server;
  late LyricsHarness h;
  late TrackId id;
  late ProviderSubscription<TrackLyrics> sub;

  Future<void> start({bool offline = false, String? embedded}) async {
    server = _Server();
    h = LyricsHarness(
      extra: [
        cloudLyricsProvider.overrideWithValue(server),
        networkCostProvider.overrideWithValue(
          _Cost(
            offline ? NetworkCostLevel.offline : NetworkCostLevel.unmetered,
          ),
        ),
      ],
    );
    addTearDown(h.dispose);
    final source = await addSource(h.db, kind: SourceKind.subsonic);
    id = TrackId(
      await addTrack(h.db, source, locator: 's-1', status: TrackStatus.remote),
    );
    h.resolver.answers[id] = LocalCopy(
      _path,
      null,
      trackId: id.value,
      file: _copy,
    );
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

  test('offline asks nothing and does not stay loading', () async {
    await start(offline: true);
    await h.until(() => sub.read() is! LyricsLoading);
    expect(server.asked, 0);
  });
}
