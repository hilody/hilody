import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart' show Offset, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/state/history/history_providers.dart';
import 'package:kanaru/src/library/ui/songs/song_grid_card.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/state/playback_data_providers.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'support/harness.dart';

/// Plays this test writes, found again by their device id and removed at the
/// end (the fixtures are not the user's music).
const _deviceId = 'home-selfcheck';

/// Home on the real app: the first-run library (fixtures) with no plays shows
/// Mới thêm and the hint card; after plays, today and a year ago, the five
/// shelves show, a mouse drag scrolls a shelf and a tap plays it. Screenshots
/// are for comparing with `mockups/05a-home` by eye and never fail the test:
/// on Linux the app's own root layer to `/tmp/kanaru-it/shots/`, on Android
/// the line `HILODY_SHOT <name>` and a pause, for the runner to `adb screencap`.
///
/// Not walked here (the widget tests fake them): the streaming-only user, an
/// empty library, a failed scan, the missing-permission card.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home shelves', (tester) async {
    final desktop = Platform.isLinux;
    if (desktop) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
    }
    final app = await startKanaru(tester);
    final container = app.container;
    final shell = desktop ? 'desktop' : 'phone';

    Future<void> settle([int ms = 600]) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    }

    Future<void> shot(String name) async {
      await settle();
      try {
        if (desktop) {
          final view = tester.binding.renderViews.first;
          final layer = view.debugLayer! as OffsetLayer;
          final image = await layer.toImage(Offset.zero & view.size);
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          final dir = Directory('/tmp/kanaru-it/shots')
            ..createSync(recursive: true);
          File('${dir.path}/linux-home-$shell-$name.png')
              .writeAsBytesSync(bytes.buffer.asUint8List());
        } else {
          debugPrint('HILODY_SHOT $shell-$name');
          await settle(3000);
        }
      } on Object catch (e) {
        debugPrint('screenshot $name failed: $e');
      }
    }

    Future<void> clearPlays() async {
      final db = container.read(appDatabaseProvider);
      final rows = await db
          .customSelect(
            'SELECT uid FROM play_log WHERE deleted_at IS NULL '
            'AND device_id = ?',
            variables: [Variable.withString(_deviceId)],
          )
          .get();
      if (rows.isEmpty) return;
      final store = container.read(historyStoreProvider);
      final batch = await store.removePlays([
        for (final row in rows) row.read<String>('uid'),
      ]);
      if (batch != null) await store.commitBatches([batch]);
    }

    try {
      final router = container.read(routerProvider);
      router.go('/');
      await tester.pump();

      // Before any play of this test. On a fresh data folder this is the
      // no-plays layout (Mới thêm and the hint card); an older history
      // decides otherwise.
      await app.pumpUntil(
        () => find.byType(KShelf).evaluate().isNotEmpty,
        what: 'a Home shelf (Recently added at least)',
      );
      await shot('first-read');

      final ids = (await app.trackIdsByTitle()).values.toList();
      final writer = container.read(playLogWriterProvider);
      final now = DateTime.now().millisecondsSinceEpoch;
      const day = 24 * 60 * 60 * 1000;
      for (var i = 0; i < ids.length; i++) {
        await writer.insertListen(
          trackId: TrackId(ids[i]),
          playedAt: now - i * 60000,
          listenedMs: 60000,
          deviceId: _deviceId,
          now: now,
        );
        // The same song a year ago: a Memories shelf row.
        await writer.insertListen(
          trackId: TrackId(ids[i]),
          playedAt: now - 365 * day + i * 60000,
          listenedMs: 60000,
          deviceId: _deviceId,
          now: now,
        );
      }
      await app.pumpUntil(
        () => find.byType(KShelf).evaluate().length == 5,
        what: 'the five shelves after the plays',
      );
      await shot('five-shelves');

      // A mouse drag moves a shelf sideways; a tap on a card plays the shelf.
      final firstRow = find
          .descendant(
            of: find.byType(KShelf).first,
            matching: find.byType(SongGridCard),
          )
          .first;
      await tester.dragFrom(
        tester.getCenter(firstRow),
        const Offset(-200, 0),
        kind: PointerDeviceKind.mouse,
      );
      await settle();
      await shot('drag-scrolled');

      await tester.tap(find.byType(SongGridCard).first);
      await settle(1500);
      await shot('playing');
    } finally {
      await clearPlays();
    }
  });
}
