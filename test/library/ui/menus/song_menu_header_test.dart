import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/song_menu_header.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/ui/track_block.dart';

import 'menu_fixtures.dart';

void main() {
  const art = TrackArt.local(coverKey: null, seed: 'x');

  test(
    'a local song shows artist on line 2 and duration on line 3 (no album)',
    () {
      final h = songMenuHeader(
        l10n,
        title: 'So What',
        art: art,
        artist: 'Miles',
        duration: const Duration(minutes: 9, seconds: 22),
      );
      expect(h.title, 'So What');
      expect(h.subtitle, 'Miles');
      expect(h.note, '9:22');
      expect(h.fixedThreeLines, isTrue);
      expect(h.noteDanger, isFalse);
    },
  );

  test(
    'a local song without duration or artist keeps empty slots for 3 lines',
    () {
      final h = songMenuHeader(l10n, title: 'T', art: art);
      expect(h.subtitle, '');
      expect(h.note, '');
      expect(h.fixedThreeLines, isTrue);
    },
  );

  test(
    'a remote song shows artist on line 2 and "m:ss · source" on line 3',
    () {
      final h = songMenuHeader(
        l10n,
        title: 'Blinding Lights',
        art: art,
        artist: 'The Weeknd',
        remote: true,
        sourceName: 'Audius',
        duration: const Duration(minutes: 3, seconds: 20),
      );
      expect(h.subtitle, 'The Weeknd');
      expect(h.note, '3:20 · Audius');
      expect(h.fixedThreeLines, isTrue);
      expect(h.noteDanger, isFalse);
    },
  );

  test('a remote song with no artist says "Unknown artist" and source alone without duration', () {
    final h = songMenuHeader(
      l10n,
      title: 'T',
      art: art,
      artist: '',
      remote: true,
      sourceName: 'Audius',
    );
    expect(h.subtitle, 'Unknown artist');
    expect(h.note, 'Audius');
    expect(h.noteDanger, isFalse);
  });

  test('a removed plugin formats "m:ss · Plugin removed · source" and flags noteDanger', () {
    final withDuration = songMenuHeader(
      l10n,
      title: 'T',
      art: art,
      artist: 'A',
      remote: true,
      sourceName: 'Audius',
      duration: const Duration(minutes: 3, seconds: 20),
      pluginGone: true,
    );
    expect(withDuration.note, '3:20 · Plugin removed · Audius');
    expect(withDuration.noteDanger, isTrue);

    final withoutDuration = songMenuHeader(
      l10n,
      title: 'T',
      art: art,
      artist: 'A',
      remote: true,
      sourceName: 'Audius',
      pluginGone: true,
    );
    expect(withoutDuration.note, 'Plugin removed · Audius');
    expect(withoutDuration.noteDanger, isTrue);
  });

  test('a removed plugin without a known source still formats "m:ss · Plugin removed" in error', () {
    final withDuration = songMenuHeader(
      l10n,
      title: 'T',
      art: art,
      artist: 'A',
      remote: true,
      duration: const Duration(minutes: 3, seconds: 20),
      pluginGone: true,
    );
    expect(withDuration.note, '3:20 · Plugin removed');
    expect(withDuration.noteDanger, isTrue);

    final blankSourceNoDuration = songMenuHeader(
      l10n,
      title: 'T',
      art: art,
      artist: 'A',
      remote: true,
      sourceName: '   ',
      pluginGone: true,
    );
    expect(blankSourceNoDuration.note, 'Plugin removed');
    expect(blankSourceNoDuration.noteDanger, isTrue);
  });

  test(
    'remote status blocks mirror list-row text and error flag on line 3',
    () {
      const duration = Duration(minutes: 6, seconds: 18);
      final cloudCases = <(CloudAvailability, String, String, bool)>[
        (
          CloudAvailability.gone,
          'Navidrome',
          '6:18 · No longer on Navidrome',
          true,
        ),
        (
          CloudAvailability.needsLogin,
          'Navidrome',
          '6:18 · Sign in again · Navidrome',
          true,
        ),
        (
          CloudAvailability.unreachable,
          'Rclone',
          '6:18 · Can’t connect · Rclone',
          false,
        ),
        (
          CloudAvailability.offline,
          'Rclone',
          '6:18 · Network required · Rclone',
          false,
        ),
        (
          CloudAvailability.removed,
          'Rclone',
          '6:18 · Account deleted · Rclone',
          false,
        ),
      ];
      for (final (availability, name, expectedNote, expectedDanger)
          in cloudCases) {
        final block = cloudTrackBlock(l10n, (
          uid: 'src:1',
          kind: 'subsonic',
          name: name,
          availability: availability,
        ));
        final h = songMenuHeader(
          l10n,
          title: 'Moon',
          art: art,
          artist: 'Fixture',
          remote: true,
          sourceName: name,
          duration: duration,
          block: block,
        );
        expect(h.note, expectedNote, reason: availability.name);
        expect(h.noteDanger, expectedDanger, reason: availability.name);
      }

      final pluginInfo = TrackInfo(
        id: TrackId(2),
        title: 'Starboy',
        status: TrackAvailability.remote,
        relPath: 'r1',
        remote: const RemoteTrackInfo(
          sourceId: 2,
          installId: 'audius',
          locator: 'r1',
        ),
      );
      final removedBlock = trackBlockOf(l10n, pluginInfo, (
        state: TrackSourceState.removed,
        name: 'Audius',
      ));
      final removedHead = songMenuHeader(
        l10n,
        title: 'Starboy',
        art: art,
        artist: 'The Weeknd',
        remote: true,
        sourceName: 'Audius',
        duration: const Duration(minutes: 3, seconds: 20),
        block: removedBlock,
      );
      expect(removedHead.note, '3:20 · Plugin removed · Audius');
      expect(removedHead.noteDanger, isTrue);

      final lockedBlock = trackBlockOf(l10n, pluginInfo, (
        state: TrackSourceState.locked,
        name: 'Audius',
      ));
      final lockedHead = songMenuHeader(
        l10n,
        title: 'Starboy',
        art: art,
        artist: 'The Weeknd',
        remote: true,
        sourceName: 'Audius',
        duration: const Duration(minutes: 3, seconds: 20),
        block: lockedBlock,
      );
      expect(lockedHead.note, '3:20 · Audius');
      expect(lockedHead.noteDanger, isFalse);
    },
  );

  test(
    'missingSongMenuHeader keeps artist on line 2 and missing note on line 3',
    () {
      final info = TrackInfo(
        id: TrackId(1),
        title: 'Gone',
        status: TrackAvailability.missing,
        relPath: 'gone.mp3',
        artist: 'Miles',
      );
      final h = missingSongMenuHeader(info, note: l10n.historyMenuMissing);
      expect(h.title, 'Gone');
      expect(h.subtitle, 'Miles');
      expect(h.note, l10n.historyMenuMissing);
      expect(h.fixedThreeLines, isTrue);
      expect(h.noteDanger, isFalse);
    },
  );
}
