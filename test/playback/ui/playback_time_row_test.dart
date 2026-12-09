import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/playback/state/playback_position_provider.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/state/playback_scrub_provider.dart';
import 'package:kanaru/src/playback/state/track_info_providers.dart';
import 'package:kanaru/src/playback/ui/playback_time_row.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' show Size;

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
    PlaybackPosition? first,
    int? trackMs,
  }) => pumpWithPlayer(
    tester,
    const PlaybackTimeRow(),
    size: const Size(1000, 800),
    overrides: [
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
            format: 'FLAC',
            bitDepth: 16,
            sampleRate: sampleRate ?? 44100,
            bitrate: 1114,
            durationMs: trackMs,
          ),
        ),
      ),
    ],
  );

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
}
