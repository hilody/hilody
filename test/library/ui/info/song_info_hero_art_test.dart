import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/ui/info/song_info_hero.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/playback/ui/track_cover.dart';

import '../../../support/fake_remote_covers.dart';
import 'song_info_fixtures.dart';

const _remote = RemoteTrackInfo(
  sourceId: 3,
  installId: 'inst',
  locator: 'yt-1',
  coverUrl: 'https://img.example/1.jpg',
);

TrackInfo _info({RemoteTrackInfo? remote}) => TrackInfo(
  id: const TrackId(7),
  title: 'Blinding Lights',
  status: remote == null ? TrackAvailability.present : TrackAvailability.remote,
  relPath: 'a.flac',
  remote: remote,
);

Future<TrackCover> _hero(WidgetTester tester, TrackInfo info) async {
  final covers = FakeRemoteCovers();
  addTearDown(covers.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [remoteCoversProvider.overrideWithValue(covers)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SongInfoHero(info: info, details: fullDetails(id: 7)),
        ),
      ),
    ),
  );
  return tester.widget<TrackCover>(find.byType(TrackCover));
}

void main() {
  testWidgets('an online song hands its remote cover to the hero', (
    tester,
  ) async {
    final cover = await _hero(tester, _info(remote: _remote));
    expect(cover.art.remote, remoteCoverOfTrack(_remote));
  });

  testWidgets('a local song has no remote ref', (tester) async {
    final cover = await _hero(tester, _info());
    expect(cover.art.remote, isNull);
  });
}
