import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/data/match/play_match_store.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/ui/match/open_other_source.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../database/support/test_db.dart';
import 'match_fakes.dart';
import 'other_source_support.dart';

const _remember = 'Hilody nhớ bản bạn chọn cho bài này.';

void main() {
  late OtherSourceRig rig;

  setUp(() {
    rig = OtherSourceRig()
      ..matcher.answers['yt'] = (
        versions: [
          version('yt', 'Hello'),
          version('yt', 'Hello (Live)', ms: 250000),
        ],
        failure: null,
      );
  });

  testWidgets('a song that plays is swapped in its entry, nothing kept', (
    tester,
  ) async {
    await rig.open(tester, entryId: 7);
    await tapText(tester, 'YouTube · 3:20');
    expect(rig.swaps, [(const TrackId(50), 7)]);
    expect(rig.writer.written, ['yt/yt-Hello']);
    expect(rig.matcher.chosen, isEmpty);
    expect(rig.originals, isEmpty);
  });

  testWidgets('a blocked song remembers the pick and stays in its entry', (
    tester,
  ) async {
    rig.failure = PlayFailureKind.restricted;
    await rig.open(tester, entryId: 7);
    expect(find.text(_remember), findsOneWidget);
    // No original to go back to yet.
    expect(find.textContaining('Audius ·'), findsNothing);
    await tapText(tester, 'YouTube · 3:20');
    expect(rig.matcher.chosenKeys, [songKey]);
    expect(rig.originals, [(songRow, 7)]);
    expect(rig.swaps, isEmpty);
  });

  testWidgets('picking the original again forgets the version', (tester) async {
    rig.store.chosen = (
      track: const TrackId(9),
      targetInstall: 'yt',
      targetItemId: 'yt-Hello',
    );
    rig.playing = const NowPlaying(trackId: songRow, entryId: 7);
    await rig.open(tester);
    await tapText(tester, RegExp('Audius · 3:20'));
    expect(rig.store.forgotten, [songKey]);
    expect(rig.originals, [(songRow, 7)]);
  });

  testWidgets('the song that plays only closes the sheet', (tester) async {
    rig.playing = const NowPlaying(trackId: songRow, entryId: 7);
    await rig.open(tester);
    await tapText(tester, RegExp('Audius · 3:20'));
    expect(rig.originals, isEmpty);
  });

  testWidgets('the song in use is tried again after it stopped on a failure', (
    tester,
  ) async {
    rig
      ..failure = PlayFailureKind.busy
      ..playing = const NowPlaying(trackId: songRow, entryId: 7);
    await rig.open(tester);
    await tapText(tester, RegExp('Audius · 3:20'));
    expect(rig.originals, [(songRow, 7)]);
  });

  testWidgets('a slow check holds the menu 500 ms in all', (tester) async {
    final read = Completer<void>();
    rig
      ..sourcesLoading = true
      ..store.gate = read;
    final container = ProviderContainer(overrides: rig.menuOverrides);
    addTearDown(container.dispose);
    var done = false;
    final offer = const OtherSourceEntryImpl()
        .offer(container, AppLocalizationsVi(), songInfo)
        .whenComplete(() => done = true);
    // The remembered version takes 300 ms, then the sources never arrive.
    await tester.pump(const Duration(milliseconds: 300));
    read.complete();
    await tester.pump(const Duration(milliseconds: 200));
    expect(done, isTrue);
    expect(await offer, isNull);
    // The wait for the sources, started at 300 ms, ends on its own.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('A then B: only B plays', (tester) async {
    rig
      ..failure = PlayFailureKind.gone
      ..matcher.chooseGate = Completer<void>();
    await rig.open(tester, entryId: 7);
    await tapText(tester, 'YouTube · 3:20');
    await rig.press(tester);
    await tapText(tester, 'YouTube · 4:10');
    rig.matcher.chooseGate!.complete();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(rig.matcher.chosen, hasLength(2));
    expect(rig.originals, [(songRow, 7)]);
  });

  test('a blocked card with a row keeps the row of the menu without a length; '
      'cloud and local songs have none', () async {
    rig.failure = PlayFailureKind.restricted;
    final container = ProviderContainer(overrides: rig.menuOverrides);
    addTearDown(container.dispose);
    const card = OnlineCard(
      kind: OnlineCardKind.track,
      id: 'a1',
      title: 'Hello',
    );
    final l10n = AppLocalizationsVi();
    expect(
      await otherSourceOffer(container, l10n, (
        installId: 'audius',
        card: card,
        track: songRow,
        entryId: null,
      )),
      isNotNull,
    );
    // The same card with no mark reads as a live station.
    expect(
      await otherSourceOffer(container, l10n, (
        installId: 'audius',
        card: card,
        track: null,
        entryId: null,
      )),
      isNull,
    );
    expect(
      await const OtherSourceEntryImpl().offer(
        container,
        l10n,
        const TrackInfo(
          id: songRow,
          title: 'Hello',
          status: TrackAvailability.remote,
          relPath: 'x',
        ),
      ),
      isNull,
    );
  });

  for (final failure in [null, PlayFailureKind.gone]) {
    test(
      'a Library copy alone is no other source (${failure?.name ?? 'plays'})',
      () async {
        rig
          ..failure = failure
          ..onlyOwnSource = true
          ..matcher.library = [saved(version('yt', 'Hello'))];
        final container = ProviderContainer(overrides: rig.menuOverrides);
        addTearDown(container.dispose);
        Future<Object?> offer() => const OtherSourceEntryImpl().offer(
          container,
          AppLocalizationsVi(),
          songInfo,
        );
        expect(await offer(), isNull);
        rig.onlyOwnSource = false;
        container.updateOverrides(rig.menuOverrides);
        expect(await offer(), isNotNull);
      },
    );
  }

  test('only a chosen version counts, and forgetting removes it', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final yt = await addSource(db, kind: SourceKind.plugin, root: 'yt');
    final id = await addTrack(
      db,
      yt,
      locator: 'y1',
      status: TrackStatus.remote,
    );
    Future<void> insert(int chosen) => db.customStatement(
      'INSERT OR REPLACE INTO play_matches (from_install, item_id, '
      'track_uid, target_install, chosen, updated_at) '
      "SELECT 'audius', 'a1', uid, 'yt', $chosen, 1 FROM tracks "
      'WHERE id = $id',
    );
    final store = PlayMatchStore(
      db,
      rig.writer,
      PluginRows(db),
      loadRows: (_) async => const [],
      remoteSources: () => throw StateError('unused'),
    );
    await insert(0);
    expect(await store.chosenOf(songKey), isNull);
    await insert(1);
    expect((await store.chosenOf(songKey))?.track, TrackId(id));
    await store.forget(songKey);
    expect(await store.matchedOf(songKey), isNull);
  });
}
