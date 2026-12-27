import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../support/ui_host.dart';

PlaybackPosition _at(
  int ms, {
  int entry = 1,
  Duration? length = const Duration(seconds: 250),
}) => PlaybackPosition(
  entryId: entry,
  position: Duration(milliseconds: ms),
  duration: length,
);

void main() {
  late StreamController<PlaybackPosition> reports;

  KWaveformSeekBar bar(WidgetTester tester) =>
      tester.widget<KWaveformSeekBar>(find.byType(KWaveformSeekBar));

  /// A 1080 pixel wide window (no bar is wider).
  Future<void> pump(WidgetTester tester) async {
    reports = StreamController<PlaybackPosition>.broadcast();
    addTearDown(reports.close);
    await pumpWithPlayer(
      tester,
      const Align(child: PlaybackWaveformSeekBar()),
      size: const Size(1080, 800),
      play: false,
      overrides: [
        playbackPositionProvider.overrideWith((ref) => reports.stream),
      ],
    );
    await settleIo(tester);
    reports.add(_at(10000));
    await tester.pumpAndSettle();
  }

  Future<void> report(WidgetTester tester, PlaybackPosition p) async {
    reports.add(p);
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a second of reports on a long song rebuilds the bar rarely', (
    tester,
  ) async {
    await pump(tester);
    // Frames are not counted: in debug Riverpod asks for one on every report
    // by itself. A new bar widget is a repaint of the bar.
    var rebuilds = 0;
    var last = bar(tester);
    for (var ms = 10020; ms <= 11000; ms += 20) {
      await report(tester, _at(ms));
      if (!identical(bar(tester), last)) rebuilds++;
      last = bar(tester);
    }
    expect(rebuilds, inInclusiveRange(1, 5));
    // The spoken value follows the whole second.
    expect(bar(tester).semanticValue, contains('0:11'));
  });

  testWidgets('a seek, another entry and a short song show at once', (
    tester,
  ) async {
    await pump(tester);
    await report(tester, _at(100000));
    expect(bar(tester).position, const Duration(seconds: 100));

    await report(tester, _at(100000, entry: 2));
    expect(bar(tester).track, 2);

    const short = Duration(seconds: 2);
    await report(tester, _at(0, length: short));
    await report(tester, _at(20, length: short));
    expect(bar(tester).position, const Duration(milliseconds: 20));

    // Without a length, the seconds still pass.
    await report(tester, _at(0, length: null));
    await report(tester, _at(3000, length: null));
    expect(bar(tester).position, const Duration(seconds: 3));
  });
}
