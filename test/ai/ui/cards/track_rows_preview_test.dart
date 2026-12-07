import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:kanaru/src/ai/ui/cards/track_rows_preview.dart';
import 'package:kanaru/src/library/state/browse/song_list_providers.dart'
    show TrackRowLoader, trackRowLoaderProvider;
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';

TrackInfo _info(
  int id, {
  String title = 'Lib',
  String? artist,
  List<String>? artists,
}) => TrackInfo(
  id: TrackId(id),
  title: title,
  artist: artist,
  artists: artists ?? const [],
  status: TrackAvailability.present,
  relPath: 'a.flac',
);

Future<void> _pump(
  WidgetTester tester,
  List<TrackRefSnapshot> tracks,
  TrackRowLoader loader,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [trackRowLoaderProvider.overrideWithValue(loader)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: TrackRowsPreview(tracks: tracks)),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

const _unknown = 'Unknown artist';

void main() {
  testWidgets('no artist in the library or the snapshot: unknown artist', (
    tester,
  ) async {
    await _pump(tester, [
      const TrackRefSnapshot(trackId: 1, title: 'Stored'),
    ], (ids) async => [_info(1)]);
    expect(find.text('Stored'), findsOneWidget);
    expect(find.text(_unknown), findsOneWidget);
  });

  testWidgets('several artists show as in the other rows', (tester) async {
    await _pump(
      tester,
      [const TrackRefSnapshot(trackId: 1, title: 'Stored', artist: 'A')],
      (ids) async => [
        _info(1, artist: 'A', artists: ['A', 'B']),
      ],
    );
    expect(find.text('A, B'), findsOneWidget);
  });

  testWidgets('the stored artist is kept when the library has none', (
    tester,
  ) async {
    await _pump(tester, [
      const TrackRefSnapshot(trackId: 1, title: 'Stored', artist: 'Kept'),
    ], (ids) async => [_info(1)]);
    expect(find.text('Kept'), findsOneWidget);
    expect(find.text(_unknown), findsNothing);
  });

  testWidgets('while the library read is loading: stored artist or no line', (
    tester,
  ) async {
    final never = Completer<List<TrackInfo>>();
    await _pump(tester, [
      const TrackRefSnapshot(trackId: 1, title: 'One', artist: 'Stored'),
      const TrackRefSnapshot(trackId: 2, title: 'Two'),
    ], (ids) => never.future);
    expect(find.text('Stored'), findsOneWidget);
    expect(find.text(_unknown), findsNothing);
  });

  testWidgets('a song that left the library never says unknown artist', (
    tester,
  ) async {
    await _pump(tester, [
      const TrackRefSnapshot(trackId: 1, title: 'Gone'),
    ], (ids) async => const []);
    expect(find.text('Gone'), findsOneWidget);
    expect(find.text(_unknown), findsNothing);
  });

  testWidgets('a failed read never says unknown artist', (tester) async {
    await _pump(tester, [
      const TrackRefSnapshot(trackId: 1, title: 'Failed'),
    ], (ids) async => throw StateError('read failed'));
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text(_unknown), findsNothing);
  });

  testWidgets('a song stored by id only takes title and artist line', (
    tester,
  ) async {
    await _pump(tester, [
      const TrackRefSnapshot(trackId: 1, title: ''),
    ], (ids) async => [_info(1, title: 'From library', artist: 'Lib artist')]);
    expect(find.text('From library'), findsOneWidget);
    expect(find.text('Lib artist'), findsOneWidget);
    // One without any artist.
    await _pump(tester, [
      const TrackRefSnapshot(trackId: 2, title: ''),
    ], (ids) async => [_info(2, title: 'Bare')]);
    expect(find.text(_unknown), findsOneWidget);
  });
}
