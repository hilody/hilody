import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A window size the online search self-check captures.
class ShotShell {
  const ShotShell(this.name, this.size);

  /// Sub-folder of the shot directory (`mobile`, `desktop`).
  final String name;
  final Size size;
}

const mobileShell = ShotShell('mobile', Size(412, 915));
const desktopShell = ShotShell('desktop', Size(1280, 800));

const _shotDirDefine = String.fromEnvironment('SHOT_DIR');
const _liveDefine = String.fromEnvironment('LIVE');

/// Linux passes the environment of `flutter test` to the app; other
/// platforms get `--dart-define=NAME=value`.
String? _flag(String name, String define) {
  if (define.isNotEmpty) return define;
  final env = Platform.environment[name];
  return env == null || env.isEmpty ? null : env;
}

/// Where screenshots go: `SHOT_DIR` (environment or `--dart-define`). Null
/// on a platform without a writable shared folder: the PNGs are then printed
/// as `KSHOT` lines.
String? get shotDir => _flag('SHOT_DIR', _shotDirDefine);

/// `LIVE=1` turns on the parts that need the network and the served plugins
/// clone.
bool get liveEnabled => _flag('LIVE', _liveDefine) == '1';

String modeName(Brightness b) => b == Brightness.light ? 'light' : 'dark';

/// Sets the window to [shell] (device pixel ratio 1) and lets the page lay
/// out again. Pumps a fixed time, not until settled: a retry countdown ticks
/// forever.
Future<void> fitWindow(WidgetTester tester, ShotShell shell) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = shell.size;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Writes the current frame as `<shotDir>/<shell>/<name>-<light|dark>.png`.
/// [chunk] is the length of one `KSHOT` line when there is no `SHOT_DIR`: logcat
/// cuts a line near 1000 characters, so the phone run passes 900.
/// A failed capture is logged and never fails the check: shots are for
/// comparing with the mockup by eye.
Future<void> saveShot(
  WidgetTester tester,
  ShotShell shell,
  Brightness brightness,
  String name, {
  int chunk = 2000,
}) async {
  final file = '$name-${modeName(brightness)}';
  await tester.pump(const Duration(milliseconds: 400));
  try {
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final data = await tester.runAsync(() async {
      final image = await layer.toImage(Offset.zero & view.size);
      return image.toByteData(format: ui.ImageByteFormat.png);
    });
    final png = data!.buffer.asUint8List();
    final root = shotDir;
    if (root != null) {
      final dir = Directory('$root/${shell.name}')..createSync(recursive: true);
      File('${dir.path}/$file.png').writeAsBytesSync(png);
      return;
    }
    final b64 = base64Encode(png);
    for (var i = 0; i * chunk < b64.length; i++) {
      final end = (i + 1) * chunk;
      // ignore: avoid_print
      print(
        'KSHOT ${shell.name}-$file $i '
        '${b64.substring(i * chunk, end > b64.length ? b64.length : end)}',
      );
    }
    // ignore: avoid_print
    print('KSHOT ${shell.name}-$file END');
  } on Object catch (e) {
    debugPrint('screenshot ${shell.name}/$file failed: ${e.runtimeType}');
  }
}
