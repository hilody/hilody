import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

/// A window the online rows self-check runs in. [size] (logical pixels) null
/// is the device's own window (the phone), which is the mobile shell.
/// [pixelRatio] only applies to a given [size]: a widget run that stands in
/// for the phone sets its density here.
class RowsView {
  const RowsView(this.name, this.size, {this.pixelRatio = 1});

  /// `mobile` or `desktop`: part of every screenshot name.
  final String name;
  final Size? size;
  final double pixelRatio;
}

const rowsMobile = RowsView('mobile', Size(412, 915));
const rowsDesktop = RowsView('desktop', Size(1280, 800));
const rowsPhone = RowsView('mobile', null);

/// `android` or `linux`.
String get rowsPlatform => Platform.isAndroid ? 'android' : 'linux';

/// The phone runs its own window once; Linux runs both shells.
List<RowsView> get rowsViews =>
    Platform.isAndroid ? const [rowsPhone] : const [rowsMobile, rowsDesktop];

String rowsThemeName(Brightness b) => b == Brightness.light ? 'light' : 'dark';

/// Puts the test window at [view] or, for the phone, back to
/// the device's own size (a harness may have set another one). The window is
/// restored when the test ends.
Future<void> applyRowsView(WidgetTester tester, RowsView view) async {
  addTearDown(tester.view.reset);
  final size = view.size;
  if (size == null) {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  } else {
    tester.view.devicePixelRatio = view.pixelRatio;
    tester.view.physicalSize = size * view.pixelRatio;
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Pumps real time in 100 ms frames. Never `pumpAndSettle`: the playing bars
/// animate for ever.
Future<void> settleFor(WidgetTester tester, [int ms = 500]) async {
  for (var spent = 0; spent < ms; spent += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pumps until [done] is true; a timeout fails the test and says what it
/// waited for.
Future<void> waitUntil(
  WidgetTester tester,
  bool Function() done,
  String what, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final stop = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(stop)) {
      throw TestFailure('timed out after $timeout waiting for $what');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Fails when a frame threw (a render overflow is one).
void expectNoErrors(WidgetTester tester, String where) =>
    expect(tester.takeException(), isNull, reason: 'no error at $where');

/// Saves the window as
/// `rowsonline-<linux|android>-<light|dark>-<mobile|desktop>-<state>.png`:
/// in `$SHOT_DIR` on Linux, in `rowsonline-shots/` of the app's external
/// files dir on Android. A capture or write that fails fails the test.
class RowsShots {
  RowsShots(
    this.tester,
    this.view,
    this.brightness, {
    this.prefix = 'rowsonline',
  });

  final WidgetTester tester;
  final RowsView view;
  final Brightness brightness;

  /// Start of every file name.
  final String prefix;

  /// Added to every state name (`-200` for the large-text pass).
  String suffix = '';

  String get tag => '${view.name} ${rowsThemeName(brightness)}';

  Future<void> call(String state) async {
    final name =
        '$prefix-$rowsPlatform-${rowsThemeName(brightness)}-'
        '${view.name}-$state$suffix';
    // Past the page transition and the number / mark switches.
    await settleFor(tester, 600);
    expectNoErrors(tester, 'screenshot $name');
    final render = tester.binding.renderViews.first;
    final layer = render.debugLayer;
    if (layer is! OffsetLayer) {
      throw TestFailure('screenshot $name: the window has no root layer');
    }
    final png = await tester.runAsync(() async {
      final image = await layer.toImage(render.paintBounds);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    });
    if (png == null || png.isEmpty) {
      throw TestFailure('screenshot $name: the engine gave no PNG data');
    }
    final dir = await _directory();
    final file = File('${dir.path}/$name.png')..writeAsBytesSync(png);
    if (file.lengthSync() != png.length) {
      throw TestFailure('screenshot $name: ${file.path} was not written');
    }
    debugPrint('ROWS-ONLINE shot ${file.path}');
  }

  Future<Directory> _directory() async {
    if (Platform.isAndroid) {
      final base = await tester.runAsync(getExternalStorageDirectory);
      if (base == null) {
        throw TestFailure('screenshots: the app has no external files dir');
      }
      return Directory('${base.path}/rowsonline-shots')
        ..createSync(recursive: true);
    }
    final root = Platform.environment['SHOT_DIR'];
    return Directory(
      root == null || root.isEmpty ? '/tmp/kanaru-it-shots' : root,
    )..createSync(recursive: true);
  }
}
