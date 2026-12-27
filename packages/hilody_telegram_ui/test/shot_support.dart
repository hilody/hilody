import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Where pictures are written; none are without it.
final shotsOut = Platform.environment['BOT_SHOTS'];
const shotKey = ValueKey('shot');

Future<void> _loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    loader.addFont(
      File(file).readAsBytes().then((b) => ByteData.sublistView(b)),
    );
  }
  await loader.load();
}

/// The fonts of the app, so that widths are the real ones.
Future<void> loadFonts() async {
  final config = jsonDecode(
    File('../../.dart_tool/package_config.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final icons = [
    for (final p in (config['packages']! as List).cast<Map<String, Object?>>())
      if (p['name'] == 'fluentui_system_icons') p['rootUri']! as String,
  ].single;
  await _loadFont('Nunito', [
    for (final w in ['Regular', 'Medium', 'Bold'])
      '../../assets/fonts/Nunito-$w.ttf',
  ]);
  await _loadFont('monospace', [
    '../../assets/fonts/JetBrainsMono-Regular.ttf',
  ]);
  await _loadFont('packages/fluentui_system_icons/FluentSystemIcons-Regular', [
    '${Uri.parse(icons).toFilePath()}/lib/fonts/FluentSystemIcons-Regular.ttf',
  ]);
}

Future<void> shot(WidgetTester tester, String name) async {
  final out = shotsOut;
  if (out == null) return;
  final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
  await tester.runAsync(() async {
    final image = await box.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}
