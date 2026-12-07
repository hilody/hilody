import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/ai/domain/conversation/ai_message.dart';
import 'package:kanaru/src/ai/domain/conversation/parts.dart';
import 'package:kanaru/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:kanaru/src/ai/domain/tools/ai_tool.dart';
import 'package:kanaru/src/ai/ui/cards/track_rows_preview.dart';
import 'package:kanaru/src/library/state/browse/song_list_providers.dart'
    show TrackRowLoader, trackRowLoaderProvider;
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show buildKanaruTheme;
import 'package:material_ui/material_ui.dart';

import 'card_harness.dart';

const _unknown = 'Không rõ nghệ sĩ';

final _call = writeCall('create_playlist', {
  'name': 'Mix',
  'trackIds': [1],
});

AiMessage get _row => toolRow(
  2,
  state: AiMessageState.pending,
  parts: [
    _call,
    ConfirmPart(callId: _call.id, status: ConfirmStatus.pending),
  ],
);

TrackInfo _info(
  int id, {
  String title = 'Lib',
  String? artist,
  List<String> artists = const [],
}) => TrackInfo(
  id: TrackId(id),
  title: title,
  artist: artist,
  artists: artists,
  status: TrackAvailability.present,
  relPath: 'a.flac',
);

/// A confirm card that lists [tracks], with the library answering through
/// [library].
Future<void> _show(
  WidgetTester tester,
  List<TrackRefSnapshot> tracks, {
  Map<int, TrackInfo> library = const {},
}) => pumpCard(
  tester,
  _row,
  preview: ToolPreview(summary: 'Mix', tracks: tracks),
  library: library,
);

/// The song list alone, with a library read of its own: the card harness
/// fixes the loader, so a read that never ends or fails needs this pump.
Future<void> _showWithLoader(
  WidgetTester tester,
  List<TrackRefSnapshot> tracks,
  TrackRowLoader loader,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [trackRowLoaderProvider.overrideWithValue(loader)],
      child: MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: TrackRowsPreview(tracks: tracks)),
      ),
    ),
  );
  await settle(tester);
}

void main() {
  testWidgets('no artist in the library or the snapshot: unknown artist', (
    tester,
  ) async {
    await _show(
      tester,
      [const TrackRefSnapshot(trackId: 1, title: 'Stored')],
      library: {1: _info(1)},
    );
    expect(find.text('Stored'), findsOneWidget);
    expect(find.text(_unknown), findsOneWidget);
  });

  testWidgets('several artists show as in the other rows', (tester) async {
    await _show(
      tester,
      [const TrackRefSnapshot(trackId: 1, title: 'Stored', artist: 'A')],
      library: {
        1: _info(1, artist: 'A', artists: ['A', 'B']),
      },
    );
    expect(find.text('A, B'), findsOneWidget);
  });

  testWidgets('the stored artist is kept when the library has none', (
    tester,
  ) async {
    await _show(
      tester,
      [const TrackRefSnapshot(trackId: 1, title: 'Stored', artist: 'Kept')],
      library: {1: _info(1)},
    );
    expect(find.text('Kept'), findsOneWidget);
    expect(find.text(_unknown), findsNothing);
  });

  testWidgets('while the library read is loading: stored artist or no line', (
    tester,
  ) async {
    final never = Completer<List<TrackInfo>>();
    await _showWithLoader(tester, [
      const TrackRefSnapshot(trackId: 1, title: 'One', artist: 'Stored'),
      const TrackRefSnapshot(trackId: 2, title: 'Two'),
    ], (ids) => never.future);
    expect(find.text('One'), findsOneWidget);
    expect(find.text('Stored'), findsOneWidget);
    expect(find.text('Two'), findsOneWidget);
    expect(find.text(_unknown), findsNothing);
  });

  testWidgets('a song that left the library never says unknown artist', (
    tester,
  ) async {
    await _show(tester, [const TrackRefSnapshot(trackId: 1, title: 'Gone')]);
    expect(find.text('Gone'), findsOneWidget);
    expect(find.text(_unknown), findsNothing);
  });

  testWidgets('a failed read never says unknown artist', (tester) async {
    await _showWithLoader(tester, [
      const TrackRefSnapshot(trackId: 1, title: 'Failed'),
    ], (ids) async => throw StateError('read failed'));
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text(_unknown), findsNothing);
  });

  testWidgets('a song stored by id only takes title and artist line', (
    tester,
  ) async {
    await _show(
      tester,
      [
        const TrackRefSnapshot(trackId: 1, title: ''),
        const TrackRefSnapshot(trackId: 2, title: ''),
      ],
      library: {
        1: _info(1, title: 'From library', artist: 'Lib artist'),
        2: _info(2, title: 'Bare'),
      },
    );
    expect(find.text('From library'), findsOneWidget);
    expect(find.text('Lib artist'), findsOneWidget);
    expect(find.text('Bare'), findsOneWidget);
    expect(find.text(_unknown), findsOneWidget);
  });
}
