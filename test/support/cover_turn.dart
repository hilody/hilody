import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Turns the pill's cover to [angle] without playing, which would never
/// settle.
void setCoverTurn(WidgetTester tester, Finder pill, double angle) {
  final cover = find.descendant(of: pill, matching: find.byType(TrackCover));
  (KRecordTurner.of(tester.element(cover)).angle as ValueNotifier<double>)
          .value =
      angle;
}

/// The angle of the nearest transform around [finder].
double drawnTurn(WidgetTester tester, Finder finder) {
  final matrix = tester
      .widget<Transform>(
        find.ancestor(of: finder, matching: find.byType(Transform)).first,
      )
      .transform;
  return math.atan2(matrix.entry(1, 0), matrix.entry(0, 0));
}
