import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/browse/offline_tracks_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show cloudAvailabilityOf;
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:path/path.dart' as p;

import '../../database/support/test_db.dart';
import '../../online/proxy/support/scripted_network_cost.dart';
import '../../support/async_settle.dart';
import '../../support/blocked_source_support.dart';
import '../../support/fake_cloud_source.dart';
import '../../support/test_app_paths.dart';
import '../support/fake_local_copies.dart';

const _feature = ProFeature('test.cloud');
const _kind = 'fake-cloud';

/// The Pro states of an account and what its license answers in each.
enum _Pro {
  active(LicenseStatus.granted, lapsed: false),
  graceExpired(LicenseStatus.locked, lapsed: true),
  revoked(LicenseStatus.locked, lapsed: false),
  none(LicenseStatus.locked, lapsed: false),
  signedOut(LicenseStatus.locked, lapsed: false);

  const _Pro(this.status, {required this.lapsed});

  final LicenseStatus status;
  final bool lapsed;
}

class _Plain implements LicenseService {
  _Plain(this.pro);

  _Pro pro;
  final _changes = StreamController<void>.broadcast();

  void become(_Pro next) {
    pro = next;
    _changes.add(null);
  }

  @override
  LicenseStatus statusOf(ProFeature feature) => pro.status;

  @override
  Stream<void> get changes => _changes.stream;
}

class _Lapsing extends _Plain implements LicenseLapse {
  _Lapsing(super.pro);

  @override
  bool lapsed(ProFeature feature) => pro.lapsed;
}

typedef _World = ({
  ProviderContainer container,
  int id,
  Map<int, TrackBlock?> rows,
});

/// One cloud song, kept when [kept], with its row on screen.
Future<_World> _world(
  WidgetTester tester,
  LicenseService license, {
  required bool kept,
}) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final data = Directory.systemTemp.createTempSync('lapsed');
  addTearDown(() => data.deleteSync(recursive: true));
  final db = openTestDb();
  addTearDown(db.close);
  final source = await addSource(db, kind: _kind, name: 'Box');
  final id = await addTrack(
    db,
    source,
    locator: 'x',
    status: TrackStatus.remote,
  );
  final copies = FakeLocalCopies();
  if (kept) {
    File(p.join(data.path, localCopiesDirName, '$id.flac'))
      ..createSync(recursive: true)
      ..writeAsBytesSync('fLaC'.codeUnits);
    copies.ready = {id: LocalCopyFile(fileName: '$id.flac', format: 'flac')};
  }
  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(
        ExtensionRegistry()
          ..addCloudSource(
            fakeCloudEntry(FakeCloudServer(), requiredFeature: _feature),
          )
          ..setLicenseService(license),
      ),
      appDatabaseProvider.overrideWithValue(db),
      appPathsProvider.overrideWithValue(TestAppPaths.single(data)),
      localCopiesProvider.overrideWithValue(copies),
      // The account mapping of the app, without its database streams.
      cloudAccountResolverProvider.overrideWithValue((ref, track) {
        final block = ref.watch(cloudSourceBlockProvider(_kind));
        return (
          uid: 'u',
          kind: _kind,
          name: 'Box',
          availability: cloudAvailabilityOf(
            removed: false,
            block: block,
            gone: false,
            status: null,
          ),
          block: block,
          refreshesSongs: false,
        );
      }),
    ],
  );
  addTearDown(container.dispose);
  final info = TrackInfo(
    id: TrackId(id),
    title: 'Shape of You',
    status: TrackAvailability.remote,
    relPath: 'x',
    cloudSourceUid: 'u',
    cloudSourceKind: _kind,
  );
  final rows = <int, TrackBlock?>{};
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          rows[id] = watchTrackBlock(ref, AppLocalizationsVi(), info, null);
          return const SizedBox();
        },
      ),
    ),
  );
  return (container: container, id: id, rows: rows);
}

/// What the player gets for the song.
Future<Playable> _play(WidgetTester tester, _World w) async =>
    (await tester.runAsync(
      () => w.container.read(playableResolverProvider).resolve([TrackId(w.id)]),
    ))![TrackId(w.id)]!;

/// The row is lit exactly when the player has something to play.
Future<void> _expect(
  WidgetTester tester,
  _World w, {
  required bool copy,
  required bool usable,
}) async {
  expect(w.rows[w.id] == null, copy || usable, reason: 'the row');
  final got = await _play(tester, w);
  if (copy) {
    expect(got, isA<LocalCopy>());
  } else {
    expect(got, isA<Unplayable>());
    expect(
      (got as Unplayable).reason,
      usable ? UnplayableReason.remote : UnplayableReason.sourceLocked,
    );
  }
}

void main() {
  for (final pro in _Pro.values) {
    for (final kept in [true, false]) {
      testWidgets('${pro.name}, ${kept ? 'kept' : 'not kept'}: the row and the '
          'player agree', (tester) async {
        final usable = pro.status == LicenseStatus.granted;
        final w = await _world(tester, _Lapsing(pro), kept: kept);
        // A granted song with a copy plays it too, as before.
        await _expect(
          tester,
          w,
          copy: kept && (usable || pro.lapsed),
          usable: usable,
        );
      });
    }
  }

  testWidgets('a license without the lapse answer keeps the copy locked', (
    tester,
  ) async {
    final w = await _world(tester, _Plain(_Pro.graceExpired), kept: true);
    await _expect(tester, w, copy: false, usable: false);
  });

  testWidgets('a row on screen follows a lapse, a revocation and a renewal', (
    tester,
  ) async {
    final license = _Lapsing(_Pro.graceExpired);
    final w = await _world(tester, license, kept: true);
    Future<void> become(_Pro pro) async {
      license.become(pro);
      await tester.pumpAndSettle();
    }

    await _expect(tester, w, copy: true, usable: false);
    await become(_Pro.revoked);
    await _expect(tester, w, copy: false, usable: false);
    await become(_Pro.graceExpired);
    await _expect(tester, w, copy: true, usable: false);
    await become(_Pro.revoked);
    await become(_Pro.active);
    await _expect(tester, w, copy: true, usable: true);
  });

  testWidgets('a locked plugin song with a copy is lit only after a lapse', (
    tester,
  ) async {
    final license = _Lapsing(_Pro.graceExpired);
    final container = ProviderContainer(
      overrides: [
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()..setLicenseService(license),
        ),
        localCopiesReadyProvider.overrideWithValue({
          1: const LocalCopyFile(fileName: '1.mp3', format: 'mp3'),
        }),
      ],
    );
    addTearDown(container.dispose);
    final blocked = <int, bool>{};
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            for (final id in [1, 2]) {
              final info = TrackInfo(
                id: TrackId(id),
                title: 'Happier',
                status: TrackAvailability.remote,
                relPath: 'x',
                remote: const RemoteTrackInfo(
                  sourceId: 1,
                  installId: 'p',
                  locator: 'x',
                ),
              );
              blocked[id] =
                  watchTrackBlock(ref, AppLocalizationsVi(), info, (
                    state: TrackSourceState.locked,
                    name: 'Audius',
                  )) !=
                  null;
            }
            return const SizedBox();
          },
        ),
      ),
    );
    expect(blocked, {1: false, 2: true});

    license.become(_Pro.revoked);
    await tester.pumpAndSettle();
    expect(blocked, {1: true, 2: true});
  });

  test('offline, a lapsed source lists its copies as kept', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final source = await addSource(db, kind: _kind, name: 'Box');
    final copied = await addTrack(db, source, locator: 'a');
    await addTrack(db, source, locator: 'b');
    final license = _Lapsing(_Pro.graceExpired);
    final cost = ScriptedCost(sync: true)..current = NetworkCostLevel.offline;
    final container = ProviderContainer(
      overrides: [
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()
            ..addCloudSource(
              fakeCloudEntry(FakeCloudServer(), requiredFeature: _feature),
            )
            ..setLicenseService(license),
        ),
        appDatabaseProvider.overrideWithValue(db),
        networkCostProvider.overrideWithValue(cost),
        ...blockedSourceOverrides(),
        cloudAccountResolverProvider.overrideWithValue((_, _) => null),
        isPlayingProvider.overrideWithValue(false),
        localCopiesReadyProvider.overrideWithValue({
          copied: const LocalCopyFile(fileName: 'f', format: 'mp3'),
        }),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(offlineTracksProvider, (_, _) {});
    await until(() => sub.read() != null, what: 'the offline songs');

    expect(sub.read()?.kept, {TrackId(copied)});
    expect(sub.read()?.waiting, isEmpty);

    license.become(_Pro.revoked);
    await pumpEventQueue();
    expect(sub.read()?.kept, isEmpty);
  });
}
