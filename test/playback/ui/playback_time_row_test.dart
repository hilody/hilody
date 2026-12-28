import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/ui/play_mark_for.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/state/playback_scrub_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/playback_time_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show Size, Theme, VoidCallback;

import '../../support/async_settle.dart';
import '../support/ui_host.dart';

PlaybackPosition _at(int seconds) => PlaybackPosition(
  entryId: 1,
  position: Duration(seconds: seconds),
  duration: const Duration(hours: 1, minutes: 2, seconds: 33),
);

void main() {
  late StreamController<PlaybackPosition> positions;

  setUp(() => positions = StreamController<PlaybackPosition>.broadcast());
  tearDown(() => positions.close());

  Future<UiHost> pump(
    WidgetTester tester, {
    int? sampleRate,
    bool noFormat = false,
    bool loading = false,
    PlaybackPosition? first,
    int? trackMs,
    VoidCallback? onFormat,
    double tail = 0,
  }) async {
    final host = await pumpWithPlayer(
      tester,
      PlaybackTimeRow(onFormat: onFormat, tail: tail),
      size: const Size(1000, 800),
      overrides: [
        if (loading) loadingShownProvider.overrideWithValue(true),
        playbackPositionProvider.overrideWith((ref) async* {
          yield first ?? _at(10);
          yield* positions.stream;
        }),
        trackInfoProvider.overrideWith(
          (ref, id) => Stream.value(
            TrackInfo(
              id: id,
              title: 'Shape of You',
              status: TrackAvailability.present,
              relPath: 'a.flac',
              format: noFormat ? null : 'FLAC',
              bitDepth: noFormat ? null : 16,
              sampleRate: noFormat ? null : sampleRate ?? 44100,
              bitrate: noFormat ? null : 1114,
              durationMs: trackMs,
            ),
          ),
        ),
      ],
    );
    // Past the least time the loading text is held.
    if (loading) await tester.pump(KMotion.loadingShape);
    return host;
  }

  Future<void> emit(WidgetTester tester, int seconds) async {
    positions.add(_at(seconds));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('shows elapsed, the format and the total', (tester) async {
    await pump(tester);
    await settleIo(tester);
    expect(find.text('0:10'), findsOneWidget);
    expect(find.text('1:02:33'), findsOneWidget);
    expect(find.text('FLAC · 16-bit · 44.1 kHz · 1114 kbps'), findsOneWidget);
    expect(tester.getSize(find.byType(KTimeRow)).height, 16);
  });

  testWidgets('a position tick leaves the format part alone', (tester) async {
    await pump(tester);
    await settleIo(tester);
    final before = tester.widget<KTimeRow>(find.byType(KTimeRow)).details;
    await emit(tester, 11);
    expect(find.text('0:11'), findsOneWidget);
    final after = tester.widget<KTimeRow>(find.byType(KTimeRow)).details;
    expect(identical(before, after), isTrue);
  });

  testWidgets('a drag shows the time under the finger', (tester) async {
    final host = await pump(tester);
    await settleIo(tester);
    host.container
        .read(playbackScrubProvider.notifier)
        .report(1, const Duration(seconds: 90));
    await tester.pump();
    expect(find.text('1:30'), findsOneWidget);
    expect(find.text('0:10'), findsNothing);
  });

  const unknown = PlaybackPosition(entryId: 1, position: Duration(seconds: 10));

  testWidgets('no published length: the track\'s own length shows', (
    tester,
  ) async {
    await pump(tester, first: unknown, trackMs: 200000);
    await settleIo(tester);
    expect(find.text('3:20'), findsOneWidget);
    expect(find.text('–:––'), findsNothing);
  });

  testWidgets('a length nobody knows reads –:––, not 0:00', (tester) async {
    await pump(tester, first: unknown);
    await settleIo(tester);
    expect(find.text('–:––'), findsOneWidget);
    expect(find.text('0:10'), findsOneWidget);
  });

  testWidgets(
    'with onFormat the format line is a button with a spoken action',
    (tester) async {
      var taps = 0;
      await pump(tester, onFormat: () => taps++, tail: 8);
      await settleIo(tester);
      final handle = tester.ensureSemantics();
      final line = find.text('FLAC · 16-bit · 44.1 kHz · 1114 kbps');
      final row = tester.getRect(find.byType(KTimeRow));
      expect(row.height, 24, reason: 'the row plus the tail under it');
      expect(
        find.bySemanticsLabel(
          'FLAC · 16-bit · 44.1 kHz · 1114 kbps Open song info',
        ),
        findsOneWidget,
      );
      await tester.tap(line);
      // The tail under the row is part of the button.
      await tester.tapAt(Offset(row.center.dx, row.bottom - 2));
      expect(taps, 2);
      // The times do nothing.
      await tester.tap(find.text('0:10'));
      await tester.tap(find.text('1:02:33'));
      expect(taps, 2);
      handle.dispose();
    },
  );

  testWidgets('without onFormat the format line does not react', (
    tester,
  ) async {
    await pump(tester);
    await settleIo(tester);
    expect(tester.widget<KTimeRow>(find.byType(KTimeRow)).onDetails, isNull);
  });

  testWidgets('an empty format line has nothing to tap', (tester) async {
    var taps = 0;
    await pump(tester, onFormat: () => taps++, tail: 8, noFormat: true);
    await settleIo(tester);
    final row = tester.getRect(find.byType(KTimeRow));
    expect(tester.widget<KTimeRow>(find.byType(KTimeRow)).details, isEmpty);
    await tester.tapAt(row.center);
    await tester.tapAt(Offset(row.center.dx, row.bottom - 2));
    expect(taps, 0);
  });

  testWidgets('the loading text has nothing to tap', (tester) async {
    var taps = 0;
    await pump(tester, onFormat: () => taps++, tail: 8, loading: true);
    await settleIo(tester);
    final row = tester.getRect(find.byType(KTimeRow));
    expect(find.text('Loading…'), findsOneWidget);
    await tester.tapAt(row.center);
    expect(taps, 0);
  });
  testWidgets('a failure takes the format place and is not a button', (
    tester,
  ) async {
    var taps = 0;
    await pumpWithPlayer(
      tester,
      PlaybackTimeRow(onFormat: () => taps++),
      size: const Size(360, 800),
      overrides: [
        currentFailureProvider.overrideWithValue(
          const PlayFailure(PlayFailureKind.fileUnreadable),
        ),
      ],
    );
    await settleIo(tester);
    final row = tester.widget<KTimeRow>(find.byType(KTimeRow));
    expect(row.details, ['Couldn’t read the file']);
    expect(row.onDetails, isNull);
    final scheme = Theme.of(tester.element(find.byType(KTimeRow))).colorScheme;
    expect(row.detailsColor, scheme.error);
    expect(taps, 0);
  });

  testWidgets('loading wins over the failure', (tester) async {
    await pumpWithPlayer(
      tester,
      const PlaybackTimeRow(),
      size: const Size(360, 800),
      overrides: [
        loadingShownProvider.overrideWithValue(true),
        currentFailureProvider.overrideWithValue(
          const PlayFailure(PlayFailureKind.fileUnreadable),
        ),
      ],
    );
    await settleIo(tester);
    await tester.pump(KMotion.loadingShape);
    final row = tester.widget<KTimeRow>(find.byType(KTimeRow));
    expect(row.details, ['Loading…']);
    expect(row.detailsColor, isNull, reason: 'not the colour of the failure');
  });
}
