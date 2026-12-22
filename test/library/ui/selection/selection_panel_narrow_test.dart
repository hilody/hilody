import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/ui/selection/selection_bar.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'selection_support.dart';

/// The real faces: the test font is as wide as it is tall, so it cannot say
/// whether a count fits.
Future<void> _loadNunito() async {
  final loader = FontLoader('Nunito');
  for (final face in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('assets/fonts/Nunito-$face.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  setUpAll(_loadNunito);

  // (window, text scale, side padding, smallest part of its size the count is
  // drawn at)
  for (final (width, scale, side, drawn) in [
    (360.0, 1.0, 8.0, 1.0),
    (360.0, 2.0, 8.0, 0.85),
    (320.0, 1.0, 0.0, 0.7),
  ]) {
    testWidgets('${width.round()} dp, Vietnamese, ${(scale * 100).round()} %: '
        'seven buttons, a readable count, nothing overflows', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = await pumpLibrary(
        tester,
        initial: '/library/songs',
        width: width,
        locale: const Locale('vi'),
        selectionBar: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: LibrarySelectionBar(docked: true),
        ),
        // No such tracks in the database: keep them selected.
        overrides: [
          selectionDurationReaderProvider.overrideWithValue(
            (db, ids) async => (durationMs: 0, absent: <TrackId>[]),
          ),
        ],
      );
      h.selection.addRange([for (var i = 1; i <= 910; i++) TrackId(i)]);
      await h.settle(tester);
      expect(tester.takeException(), isNull);

      final panel = tester.getRect(find.byType(KSelectionPanel));
      final buttons = find.descendant(
        of: find.byType(KSelectionPanel),
        matching: find.byType(KIconButton),
      );
      expect(buttons, findsNWidgets(7));
      expect(tester.getRect(buttons.first).left, panel.left + side);
      expect(tester.getRect(buttons.last).right, panel.right - side);

      // Whole, between the first button and the second.
      final count = find.text('910 bài');
      expect(
        tester.renderObject<RenderParagraph>(count).didExceedMaxLines,
        isFalse,
      );
      final text = tester.getRect(count);
      expect(
        text.width / tester.getSize(count).width,
        greaterThanOrEqualTo(drawn),
      );
      expect(
        text.left,
        greaterThanOrEqualTo(tester.getRect(buttons.first).right),
      );
      expect(text.right, lessThanOrEqualTo(tester.getRect(buttons.at(1)).left));
      await unmountApp(tester);
    });
  }
}
