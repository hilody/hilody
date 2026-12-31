import 'dart:ui' show Size, Tristate;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show cloudAccountStatesAppOverride;
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_host.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/support/test_db.dart';
import '../../playback/support/ui_host.dart';
import '../../support/async_settle.dart';
import 'support/song_menu_pump.dart';

const _playThis = 'Play';
const _moveUpNext = 'Next';

/// The queue menu of the first row, an online song of install `inst-1`
/// ([sources] says whether its plugin is live), opened by a right click.
Future<void> _open(WidgetTester tester, RemoteSources sources) async {
  final h = await pumpWithPlayer(
    tester,
    const QueuePanel(host: QueueHost.panel),
    play: false,
    remoteTracks: 1,
    overrides: <Override>[
      extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
      remoteSourcesProvider.overrideWithValue(sources),
    ],
    size: const Size(900, 1800),
  );
  await h.run(tester, () async {
    await h.h.play();
    // Play a later track so the remote row at index 0 is neither current nor
    // already next, isolating source availability from position gating.
    await h.h.c.playEntry(h.h.c.queueState.items[2].entryId);
  });
  await tester.pump();
  await tester.tap(
    find.text('Shape of You').first,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await menuLoads(tester, until: find.text(_playThis));
}

bool _enabled(WidgetTester tester, String label) =>
    tester.getSemantics(find.text(label)).flagsCollection.isEnabled ==
    Tristate.isTrue;

RemoteSources _live({bool locked = false}) => RemoteSources({
  'inst-1': RemoteSourceEntry(
    name: 'Audius',
    live: true,
    account: null,
    locked: locked,
  ),
});

void main() {
  testWidgets('a playable online song can be played from its queue menu', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, _live());
    expect(_enabled(tester, _playThis), isTrue);
    expect(_enabled(tester, _moveUpNext), isTrue);
    semantics.dispose();
  });

  for (final (name, sources) in [
    ('removed', RemoteSources({})),
    ('locked', _live(locked: true)),
  ]) {
    testWidgets('a $name source: Play this and Play next are off', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _open(tester, sources);
      expect(_enabled(tester, _playThis), isFalse);
      expect(_enabled(tester, _moveUpNext), isFalse);
      if (name == 'removed') {
        expect(
          tester.getSemantics(find.text(_playThis)).label,
          'Play this track, Plugin was removed.',
        );
        expect(
          tester.getSemantics(find.text(_moveUpNext)).label,
          'Move up next, Plugin was removed.',
        );
      }
      // The rest of the menu still works.
      expect(_enabled(tester, 'Remove from queue'), isTrue);
      semantics.dispose();
    });
  }

  group('queue row menu remote/cloud header line 3 (D2 & D8)', () {
    Future<void> openCloudQueueMenu(
      WidgetTester tester, {
      required String kind,
      required String sourceName,
      required String status,
      bool cloudGone = false,
      bool sourceRemoved = false,
      CloudSyncStatus syncStatus = const CloudSyncStatus(SyncPhase.idle),
    }) async {
      final h = await pumpWithPlayer(
        tester,
        const QueuePanel(host: QueueHost.panel),
        play: false,
        overrides: <Override>[
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          cloudAccountStatesAppOverride,
          cloudStatusProvider.overrideWith((_, _) => Stream.value(syncStatus)),
        ],
        size: const Size(900, 1800),
      );
      await h.run(tester, () async {
        final sourceId = await addSource(
          h.h.db,
          kind: kind,
          uid: 'src:cloud-queue-1',
          name: sourceName,
        );
        if (sourceRemoved) {
          await (h.h.db.update(h.h.db.sources)
                ..where((s) => s.id.equals(sourceId)))
              .write(const SourcesCompanion(deletedAt: Value(1000)));
        }
        final trackId = TrackId(
          await addTrack(
            h.h.db,
            sourceId,
            locator: 'Music/moon.m4a',
            title: 'Moon (m4a)',
            status: status,
          ),
        );
        await (h.h.db.update(
          h.h.db.tracks,
        )..where((t) => t.id.equals(trackId.value))).write(
          TracksCompanion(
            artist: const Value('Fixture'),
            durationMs: const Value(378000),
            scanError: cloudGone
                ? const Value('cloud_gone')
                : const Value.absent(),
          ),
        );
        await h.h.c.playTracks([
          trackId,
          ...h.h.tracks,
        ], context: const PlayContext(PlayContextKind.queue));
      });
      await settleIo(tester);
      await tester.tap(
        find.text('Moon (m4a)').first,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await menuLoads(tester, until: find.text(_playThis));
    }

    testWidgets(
      'synced WebDAV (Rclone, status=present) row in queue shows "m:ss · Rclone"',
      (tester) async {
        await openCloudQueueMenu(
          tester,
          kind: SourceKind.webdav,
          sourceName: 'Rclone',
          status: TrackStatus.present,
        );
        final line3Finder = find.descendant(
          of: find.byType(MenuHeaderView),
          matching: find.text('6:18 · Rclone'),
        );
        expect(line3Finder, findsOneWidget);
        final scheme = Theme.of(tester.element(find.byType(MenuHeaderView)))
            .colorScheme;
        expect(
          tester.widget<Text>(line3Finder).style?.color,
          scheme.onSurfaceVariant,
        );
      },
    );

    testWidgets(
      'cloud gone (Navidrome) row in queue shows "6:18 · No longer on Navidrome" in error colour',
      (tester) async {
        await openCloudQueueMenu(
          tester,
          kind: SourceKind.subsonic,
          sourceName: 'Navidrome',
          status: TrackStatus.remote,
          cloudGone: true,
        );
        final line3Finder = find.descendant(
          of: find.byType(MenuHeaderView),
          matching: find.text('6:18 · No longer on Navidrome'),
        );
        expect(line3Finder, findsOneWidget);
        final scheme = Theme.of(tester.element(find.byType(MenuHeaderView)))
            .colorScheme;
        expect(tester.widget<Text>(line3Finder).style?.color, scheme.error);
      },
    );

    testWidgets(
      'unreachable Rclone row in queue shows "6:18 · Can’t connect · Rclone" in muted colour',
      (tester) async {
        await openCloudQueueMenu(
          tester,
          kind: SourceKind.webdav,
          sourceName: 'Rclone',
          status: TrackStatus.present,
          syncStatus: const CloudSyncStatus(
            SyncPhase.failed,
            error: SourceError(SourceErrorKind.unreachable),
          ),
        );
        final line3Finder = find.descendant(
          of: find.byType(MenuHeaderView),
          matching: find.text('6:18 · Can’t connect · Rclone'),
        );
        expect(line3Finder, findsOneWidget);
        final scheme = Theme.of(tester.element(find.byType(MenuHeaderView)))
            .colorScheme;
        expect(
          tester.widget<Text>(line3Finder).style?.color,
          scheme.onSurfaceVariant,
        );
      },
    );

    testWidgets(
      'Rclone row whose server has no route shows "6:18 · Can’t connect · Rclone" in muted colour',
      (tester) async {
        await openCloudQueueMenu(
          tester,
          kind: SourceKind.webdav,
          sourceName: 'Rclone',
          status: TrackStatus.present,
          syncStatus: const CloudSyncStatus(
            SyncPhase.failed,
            error: SourceError(SourceErrorKind.offline),
          ),
        );
        final line3Finder = find.descendant(
          of: find.byType(MenuHeaderView),
          matching: find.text('6:18 · Can’t connect · Rclone'),
        );
        expect(line3Finder, findsOneWidget);
        final scheme = Theme.of(tester.element(find.byType(MenuHeaderView)))
            .colorScheme;
        expect(
          tester.widget<Text>(line3Finder).style?.color,
          scheme.onSurfaceVariant,
        );
      },
    );

    testWidgets(
      'needsLogin Navidrome row in queue shows "6:18 · Sign in again · Navidrome" in error colour',
      (tester) async {
        await openCloudQueueMenu(
          tester,
          kind: SourceKind.subsonic,
          sourceName: 'Navidrome',
          status: TrackStatus.remote,
          syncStatus: const CloudSyncStatus(SyncPhase.needsLogin),
        );
        final line3Finder = find.descendant(
          of: find.byType(MenuHeaderView),
          matching: find.text('6:18 · Sign in again · Navidrome'),
        );
        expect(line3Finder, findsOneWidget);
        final scheme = Theme.of(tester.element(find.byType(MenuHeaderView)))
            .colorScheme;
        expect(tester.widget<Text>(line3Finder).style?.color, scheme.error);
      },
    );

    testWidgets(
      'removed plugin row in queue shows "Plugin removed" in error colour',
      (tester) async {
        await _open(tester, RemoteSources({}));
        final line3Finder = find.descendant(
          of: find.byType(MenuHeaderView),
          matching: find.textContaining('Plugin removed'),
        );
        expect(line3Finder, findsOneWidget);
        final scheme = Theme.of(tester.element(find.byType(MenuHeaderView)))
            .colorScheme;
        expect(tester.widget<Text>(line3Finder).style?.color, scheme.error);
      },
    );
  });
}
