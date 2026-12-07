import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/domain/track_art.dart';
import 'package:kanaru/src/media/state/remote_cover_colors_provider.dart';

import 'support/fake_saved_queue_store.dart';
import 'support/saved_queue_harness.dart';

const _cover = RemoteCoverRef(
  installId: 'inst-1',
  kind: RemoteCoverKind.track,
  itemId: 'r1',
  url: 'https://cdn.example/a.jpg',
);

/// A saved queue whose first picture is the cover of an online song.
PlaylistDetail _withRemoteCover(PlaylistDetail d) {
  final s = d.summary;
  return PlaylistDetail(
    summary: PlaylistSummary(
      id: s.id,
      uid: s.uid,
      name: s.name,
      description: s.description,
      isFavorites: false,
      trackCount: s.trackCount,
      durationMs: s.durationMs,
      createdAt: s.createdAt,
      updatedAt: s.updatedAt,
      autoCovers: const [TrackArt.remote(_cover, seed: 'q')],
      savedQueue: s.savedQueue,
    ),
    entries: d.entries,
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('vi'));

  testWidgets('the page asks for the colours of a plugin first picture', (
    tester,
  ) async {
    final requests = <({RemoteCoverRef ref, bool urgent})>[];
    await pumpSavedQueues(
      tester,
      store: FakeSavedQueueStore([
        _withRemoteCover(
          savedQueue(
            'a',
            savedAt: DateTime(2026, 11, 21, 21, 17).millisecondsSinceEpoch,
            ids: [1, 2],
            remote: {1, 2},
          ),
        ),
      ]),
      start: '/playlists/queues/a',
      overrides: [
        remoteCoverColorsProvider.overrideWith((ref, request) {
          requests.add(request);
          return const AsyncData<CoverColors?>(
            CoverColors(seed: 0xFF22AA44, palette: [0xFF22AA44]),
          );
        }),
      ],
    );
    expect(
      requests.where((r) => r.urgent && r.ref == _cover),
      isNotEmpty,
      reason: 'the tint reads the remote cover',
    );
  });
}
