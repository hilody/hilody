import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support_skin_images.dart';

const _red = Color(0xFFFF0000);
const _blue = Color(0xFF0000FF);
const _green = Color(0xFF00FF00);
const _white = Color(0xFFFFFFFF);

void main() {
  late ui.Image solid;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    solid = await skinTestImage(2, 2);
  });

  test('the rest picture is tinted for each colour source', () {
    const app = ColorScheme.light();
    const page = KSeekColors(a: _blue, b: _green);
    Color? rest(KSkinColor? tint, KSkinColourSource source) =>
        resolveSkinColours(
          KSeekSkin(
            primary: const KSkinFixedColor(_red),
            scene: KSeekScene(
              rest: solid,
              played: solid,
              tileWidth: 112,
              restTint: tint,
            ),
          ),
          app,
          page,
          source: source,
        ).sceneRest;
    const fixed = KSkinFixedColor(_white);
    const role = KSkinRoleColor(KSkinRole.primary);
    expect(rest(fixed, KSkinColourSource.plugin), _white);
    expect(rest(fixed, KSkinColourSource.mine), _blue);
    expect(rest(fixed, KSkinColourSource.page), _white);
    expect(rest(role, KSkinColourSource.plugin), _red);
    expect(rest(role, KSkinColourSource.page), _blue);
    for (final source in KSkinColourSource.values) {
      expect(rest(null, source), app.onSurfaceVariant);
    }
  });
}
