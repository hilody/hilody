import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/covers/panned_cover_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('hilody_panned_'));
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('the first picture shows at once with animations off', (
    tester,
  ) async {
    final file = File('${dir.path}/a.png')..writeAsBytesSync(_png);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: PannedCoverImage(
            file: file,
            dimension: 100,
            errorBuilder: (_, _, _) => const SizedBox(),
          ),
        ),
      ),
    );
    final picture = find.byType(RawImage);
    await pumpUntil(
      tester,
      () => tester.widget<RawImage>(picture).image != null,
      what: 'first frame',
    );
    final fade = tester.widget<FadeTransition>(
      find.ancestor(of: picture, matching: find.byType(FadeTransition)).first,
    );
    expect(fade.opacity.value, 1);
  });
}
