import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/scheduler.dart' show FrameTiming, SchedulerBinding;
import 'package:flutter/services.dart'
    show DeviceOrientation, LogicalKeyboardKey, SystemChrome;
import 'package:flutter/widgets.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/plugin_style_origin.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/queue_view_provider.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/waveform_loader.dart';
import 'package:hilody/src/playback/state/waveform_providers.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_lyrics_strip.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen_header.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/fixtures.dart';
import 'support/harness.dart';
import 'support/open_lyrics_screen.dart';
import 'support/seek_bleed_bounds.dart';

const _p = 'SEEKPLUGINS-CHECK';

/// Every sample of `hilody-plugins/src/seekbar` (28). Every sample, including
/// `vinyl` (Lottie thumb), must install cleanly.
const _slugs = [
  'aurora',
  'aurora-strands',
  'autumn',
  'bubble',
  'car',
  'cassette',
  'cat',
  'coffee',
  'firefly',
  'firefly-strands',
  'fish',
  'flame',
  'ghost',
  'heartbeat',
  'matrix',
  'nebula-strands',
  'neon',
  'notes',
  'ocean',
  'rainbow',
  'rocket',
  'runner',
  'sakura',
  'sakura-strands',
  'snail',
  'starfall',
  'sunset',
  'vinyl',
];

/// The nine flat / squiggle samples with a `baseline` (P1b).
const _baseline9 = [
  'car',
  'cat',
  'coffee',
  'cassette',
  'fish',
  'snail',
  'ghost',
  'rocket',
  'runner',
];

/// Declared `baseline` of the nine (manifests), for the position check.
const _baselineOf = {
  'car': 0.82,
  'cat': 0.82,
  'coffee': 0.82,
  'cassette': 0.78,
  'fish': 0.65,
  'snail': 0.72,
  'ghost': 0.78,
  'rocket': 0.65,
  'runner': 0.8,
};

/// Flat / squiggle samples with a glow (C2F-1).
const _glowFlat = ['autumn', 'fish', 'ghost', 'heartbeat', 'rocket', 'sakura'];

/// Samples that drop particles.
const _emitters = [
  'autumn',
  'bubble',
  'coffee',
  'firefly',
  'flame',
  'heartbeat',
  'matrix',
  'notes',
  'ocean',
  'rocket',
  'sakura',
  'starfall',
  'sunset',
];

/// Reads a package from a plain file path: stands in for the system dialog,
/// which the test never opens. Install goes through the real prepare / install
/// path from there.
class _FilePicker implements DocumentPicker {
  @override
  DocumentExport? get exportDocument => null;

  @override
  Future<PickedDocument?> openDocument(DocumentFilter filter) async => null;

  @override
  Future<SaveTarget?> createDocument({
    required String suggestedName,
    DocumentFilter? filter,
  }) async => null;

  @override
  Future<Result<Uint8List, DocumentError>> read(
    PickedDocument doc, {
    required int maxBytes,
  }) async {
    try {
      final bytes = await File(doc.handle).readAsBytes();
      if (bytes.length > maxBytes) return const Err(DocumentError.tooLarge);
      return Ok(bytes);
    } on Object {
      return const Err(DocumentError.unreadable);
    }
  }

  @override
  Future<void> discard(SaveTarget target) async {}

  @override
  Future<Result<void, DocumentError>> write(
    SaveTarget target,
    Uint8List bytes,
  ) async => const Err(DocumentError.unsupported);
}

String _profileConflictMessage(Iterable<String> ids) =>
    'profile đã có ${ids.join(', ')}: chạy trên profile sạch '
    '(phone: `pm clear io.github.hilody.hilody`; '
    'Linux: thư mục dữ liệu `hilody` mới)';

/// Fails before any mutation when the profile already holds any test sample.
Future<void> _ensureCleanProfile(
  ProviderContainer container,
  Set<String> existing,
  String zipDir,
  Iterable<String> slugs,
) async {
  if (existing.isEmpty) return;
  final held = container.read(pluginServicesProvider).held;
  final conflicts = <String>[];
  for (final slug in slugs) {
    final path = '$zipDir/$slug.zip';
    if (!File(path).existsSync()) continue;
    final prepared = await held
        .prepareFromFile(
          PickedDocument(name: '$slug.zip', handle: path, localPath: path),
        )
        .result;
    if (prepared case Ok(:final value)) {
      final id = value.installId;
      held.discard(value.token);
      if (existing.contains(id)) conflicts.add(id);
    }
  }
  if (conflicts.isNotEmpty) {
    fail(_profileConflictMessage(conflicts));
  }
}

/// Self-check of PR C2a: plugin seek styles drawn on Now Playing (desktop
/// panel, mobile page), on the lyrics screen and as the ★ track.
///
/// Zips of the 28 samples come from `$SEEKPLUG_ZIPS` (Linux) or the app's
/// external files dir `seekzips/` (Android, pushed with adb). Every sample is
/// installed through the app's prepare / install path, chosen by writing
/// `playback.seek_bar_style` (`plugin:<installId>`), looked at, and the test
/// plugins are removed at the end together with every setting it changed.
/// Screenshots: `$SHOT_DIR/seekplugins-<platform>-<state>.png` (Android: the
/// app's external files dir, `seekplugins-shots/`); log prefix
/// `SEEKPLUGINS-CHECK`.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_plugins_selfcheck_test.dart
/// SEEKPLUG_ZIPS=<dir> SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('plugin seek styles: NP, lyrics, ★, colours, broken, removed', (
    tester,
  ) async {
    final platform = Platform.isAndroid ? 'android' : 'linux';
    if (!Platform.isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
    }
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });

    // Tracks that have no waveform (the loader finds no file for them): the
    // ★ track shows there.
    final noWave = <int>{};
    final app = await startHilody(
      tester,
      overrides: [
        documentPickerProvider.overrideWithValue(_FilePicker()),
        waveformLoaderProvider.overrideWith(
          (ref) => WaveformLoader(
            repository: ref.watch(waveformRepositoryProvider),
            pathOf: (id) async {
              if (noWave.contains(id.value)) return null;
              final playable = (await ref
                  .read(playableResolverProvider)
                  .resolve([id]))[id];
              return playable is LocalFile ? playable.path : null;
            },
          ),
        ),
      ],
    );
    final container = app.container;
    final player = container.read(playerControllerProvider);

    // Keeps the style list alive like the Now Playing bar does.
    final resolvedSub = container.listen(resolvedSeekStyleProvider, (_, _) {});
    addTearDown(resolvedSub.close);

    // ---- what to put back ------------------------------------------------
    final style0 = container.read(seekStyleChoiceProvider);
    final fallback0 = container.read(seekFallbackChoiceProvider);
    final tuning0 = container.read(seekStyleTuningProvider);
    final paint0 = container.read(seekPaintProvider);
    final theme0 = container.read(themeChoiceProvider);
    final textScale0 = container.read(appTextScaleProvider);
    final repeat0 = container.read(queueViewProvider).value?.repeat;
    // The plugins already in the database (not the provider, which may not have
    // loaded yet).
    final liveRows = await container.read(pluginRowsProvider).live();
    final existing = {for (final row in liveRows) row.installId};
    final seekPlugins0 = {
      for (final row in liveRows)
        if (row.pluginKind == PluginKind.seekbar) row.installId,
    };
    debugPrint(
      '$_p view: ${tester.view.physicalSize} dpr ${tester.view.devicePixelRatio}'
      ' logical ${tester.view.physicalSize / tester.view.devicePixelRatio}',
    );
    debugPrint(
      '$_p before: style=${style0.wire} fallback=${fallback0.wire} '
      'tuning=${tuning0.toJson()} paint=$paint0 theme=$theme0 '
      'text=$textScale0 repeat=$repeat0 seekPlugins=$seekPlugins0',
    );

    String zipDir = Platform.environment['SEEKPLUG_ZIPS'] ?? '';
    if (Platform.isAndroid) {
      final base = await tester.runAsync(getExternalStorageDirectory);
      zipDir = '${base!.path}/seekzips';
    }
    debugPrint('$_p zips from $zipDir');
    await _ensureCleanProfile(container, existing, zipDir, _slugs);

    final problems = <String>[];
    void check(bool ok, String what) {
      if (!ok) {
        problems.add(what);
        debugPrint('$_p PROBLEM $what');
      }
    }

    // Observations for the report that are not pass / fail.
    void finding(String what) => debugPrint('$_p FINDING $what');

    // The phone must be upright: a sideways phone gives another layout.
    if (Platform.isAndroid) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while (tester.view.physicalSize.height <=
              tester.view.physicalSize.width &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await tester.pump();
      }
      final size = tester.view.physicalSize;
      check(size.height > size.width, 'the phone is still sideways: $size');
      debugPrint('$_p view after orientation lock: $size');
      if (size.height <= size.width) {
        await SystemChrome.setPreferredOrientations(const []);
        expect(problems, isEmpty, reason: problems.join('\n'));
        return;
      }
    }

    final shotRoot = Platform.environment['SHOT_DIR'];
    OffsetLayer layer() =>
        tester.binding.renderViews.first.debugLayer! as OffsetLayer;

    Future<void> writePng(String name, Uint8List png) async {
      try {
        if (Platform.isAndroid) {
          final base = await tester.runAsync(getExternalStorageDirectory);
          if (base == null) {
            debugPrint('$_p screenshot $name FAILED: no files dir');
            return;
          }
          final dir = Directory('${base.path}/seekplugins-shots')
            ..createSync(recursive: true);
          File('${dir.path}/$name.png').writeAsBytesSync(png);
          return;
        }
        final dir = Directory(
          shotRoot == null || shotRoot.isEmpty
              ? '/tmp/hilody-it-shots'
              : shotRoot,
        )..createSync(recursive: true);
        File('${dir.path}/$name.png').writeAsBytesSync(png);
      } on Object catch (e) {
        // A screenshot is for the eye only: never fail the test for it.
        debugPrint('$_p screenshot $name FAILED: $e');
      }
    }

    Future<void> shot(String state) async {
      final name = 'seekplugins-$platform-$state';
      try {
        final view = tester.binding.renderViews.first;
        final data = await tester.runAsync(() async {
          final image = await layer().toImage(
            Offset.zero & (view.size * tester.view.devicePixelRatio),
          );
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        await writePng(name, data!.buffer.asUint8List());
      } on Object catch (e) {
        debugPrint('$_p screenshot $name FAILED: $e');
      }
    }

    /// The window area [rect] (logical), [zoom] times larger, nearest-neighbour.
    Future<void> cropShot(String state, Rect rect, {int zoom = 3}) async {
      final name = 'seekplugins-$platform-$state';
      try {
        final dpr = tester.view.devicePixelRatio;
        final data = await tester.runAsync(() async {
          final image = await layer().toImage(
            Rect.fromLTRB(
              rect.left * dpr,
              rect.top * dpr,
              rect.right * dpr,
              rect.bottom * dpr,
            ),
          );
          final w = image.width * zoom;
          final h = image.height * zoom;
          final recorder = ui.PictureRecorder();
          ui.Canvas(recorder).drawImageRect(
            image,
            Rect.fromLTWH(
              0,
              0,
              image.width.toDouble(),
              image.height.toDouble(),
            ),
            Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
            ui.Paint()..filterQuality = ui.FilterQuality.none,
          );
          final big = await recorder.endRecording().toImage(w, h);
          return big.toByteData(format: ui.ImageByteFormat.png);
        });
        await writePng(name, data!.buffer.asUint8List());
      } on Object catch (e) {
        debugPrint('$_p screenshot $name FAILED: $e');
      }
    }

    /// Raw RGBA pixels and exact pixel dimensions of a logical [rect].
    Future<({Uint8List bytes, int width, int height})> captureRect(
      Rect rect,
    ) async {
      final dpr = tester.view.devicePixelRatio;
      final out = await tester.runAsync(() async {
        final image = await layer().toImage(
          Rect.fromLTRB(
            rect.left * dpr,
            rect.top * dpr,
            rect.right * dpr,
            rect.bottom * dpr,
          ),
        );
        try {
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          return (
            bytes: data!.buffer.asUint8List(),
            width: image.width,
            height: image.height,
          );
        } finally {
          image.dispose();
        }
      });
      return out!;
    }

    /// Raw RGBA pixels of a logical [rect] of the window.
    Future<Uint8List> pixelsOf(Rect rect) async =>
        (await captureRect(rect)).bytes;

    int differing(List<int> a, List<int> b) {
      if (a.length != b.length) return -1;
      var n = 0;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) n++;
      }
      return n;
    }

    ({
      int bytes,
      int pixels,
      int firstX,
      int firstY,
      int lastX,
      int lastY,
      int width,
      int height,
    })
    stripDiff(
      ({Uint8List bytes, int width, int height}) a,
      ({Uint8List bytes, int width, int height}) b,
    ) {
      if (a.bytes.length != b.bytes.length ||
          a.width != b.width ||
          a.height != b.height) {
        return (
          bytes: -1,
          pixels: -1,
          firstX: -1,
          firstY: -1,
          lastX: -1,
          lastY: -1,
          width: b.width,
          height: b.height,
        );
      }
      var diffBytes = 0;
      var diffPixels = 0;
      var firstX = -1;
      var firstY = -1;
      var lastX = -1;
      var lastY = -1;
      final w = a.width;
      final totalPixels = a.bytes.length ~/ 4;
      for (var p = 0; p < totalPixels; p++) {
        final i = p * 4;
        var pxDiff = false;
        for (var c = 0; c < 4; c++) {
          if (a.bytes[i + c] != b.bytes[i + c]) {
            diffBytes++;
            pxDiff = true;
          }
        }
        if (pxDiff) {
          diffPixels++;
          final x = p % w;
          final y = p ~/ w;
          if (firstX == -1) {
            firstX = x;
            firstY = y;
          }
          lastX = x;
          lastY = y;
        }
      }
      return (
        bytes: diffBytes,
        pixels: diffPixels,
        firstX: firstX,
        firstY: firstY,
        lastX: lastX,
        lastY: lastY,
        width: a.width,
        height: a.height,
      );
    }

    String describeLeak(
      String side,
      ({
        int bytes,
        int pixels,
        int firstX,
        int firstY,
        int lastX,
        int lastY,
        int width,
        int height,
      })
      d,
    ) {
      if (d.bytes == 0) return '$side=0';
      if (d.bytes < 0) return '$side=size-mismatch(${d.width}x${d.height})';
      return '$side=${d.bytes}B/${d.pixels}px'
          '@(${d.firstX},${d.firstY})..(${d.lastX},${d.lastY})'
          '/${d.width}x${d.height}';
    }

    String f1(double v) => v.toStringAsFixed(1);

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// Real time with frames: animations, decodes and particles run.
    Future<void> live(int ms) async {
      final end = DateTime.now().add(Duration(milliseconds: ms));
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        await tester.pump();
      }
    }

    void drainErrors(String label) {
      Object? e;
      while ((e = tester.takeException()) != null) {
        check(
          false,
          '$label: framework error: ${e.toString().split('\n').first}',
        );
      }
    }

    /// 200 % needs the system factor and the app setting together.
    Future<void> setView(Size? size, double scale) async {
      if (size != null) tester.view.physicalSize = size;
      final big = scale > 1.5;
      tester.platformDispatcher.textScaleFactorTestValue = big ? 1.4 : scale;
      await container
          .read(appTextScaleProvider.notifier)
          .set(big ? 150 : textScale0);
      await settle();
      final nav = find.byType(Navigator).first;
      await app.pumpUntil(
        () {
          final px = MediaQuery.textScalerOf(tester.element(nav)).scale(14);
          return big ? px >= 27.9 : px <= 14 * 1.5 + 0.1;
        },
        what: 'the text scaler to reach ${big ? '200 %' : 'the base scale'}',
        timeout: const Duration(seconds: 10),
      );
      await settle();
    }

    // ---- install the samples through the app's own path -------------------
    final installIds = <String, String>{}; // slug -> install id
    final installedHere = <String>[]; // install ids this run added
    String? original;
    int? originalUpdated;
    final db = container.read(appDatabaseProvider);
    try {
      Future<String?> install(String slug) async {
        final path = '$zipDir/$slug.zip';
        final heldService = container.read(pluginServicesProvider).held;
        final prepared = await heldService
            .prepareFromFile(
              PickedDocument(name: '$slug.zip', handle: path, localPath: path),
            )
            .result;
        final HeldPackage held;
        switch (prepared) {
          case Ok(:final value):
            held = value;
          case Err(:final error):
            check(false, 'install $slug: not prepared: $error');
            return null;
        }
        final installId = held.installId;
        if (existing.contains(installId)) {
          heldService.discard(held.token);
          fail(_profileConflictMessage([installId]));
        }
        final result = await container
            .read(installOpsProvider)
            .install(held.token);
        switch (result) {
          case Installed(:final outcome):
            installedHere.add(installId);
            debugPrint('$_p install $slug: ${outcome.name} $installId');
            return installId;
          case InstallRefused(:final failure):
            debugPrint('$_p install $slug: refused ${failure.name}');
            check(false, 'install $slug: refused ${failure.name}');
            return null;
          default:
            check(false, 'install $slug: $result');
            return null;
        }
      }

      final missingZips = [
        for (final slug in _slugs)
          if (!File('$zipDir/$slug.zip').existsSync()) slug,
      ];
      if (missingZips.isNotEmpty) {
        final where = zipDir.isEmpty ? '<SEEKPLUG_ZIPS unset>' : zipDir;
        final hint = Platform.isAndroid
            ? 'push sample zips to $where (seekzips/<slug>.zip)'
            : 'set SEEKPLUG_ZIPS to a directory containing <slug>.zip '
                  '(Android: external files dir seekzips/<slug>.zip)';
        final msg =
            'missing ${missingZips.length} of ${_slugs.length} sample zips '
            'in $where ($hint): $missingZips';
        check(false, msg);
        fail(msg);
      }

      for (final slug in _slugs) {
        final id = await install(slug);
        if (id != null) installIds[slug] = id;
      }
      // The list as the app sees it: a listener keeps the chain alive, like the
      // Now Playing bar does. Counts how long the list takes to catch up.
      final listWatch = Stopwatch()..start();
      var lastLogged = -1;
      final others = seekPlugins0.difference(installIds.values.toSet()).length;
      final want = installIds.length + others;
      while (listWatch.elapsed < const Duration(seconds: 90)) {
        final v = container.read(installedSeekStylesProvider);
        final n = v.value?.list.length;
        if (n == want) break;
        if (listWatch.elapsed.inSeconds != lastLogged) {
          lastLogged = listWatch.elapsed.inSeconds;
          if (lastLogged % 5 == 0) {
            debugPrint(
              '$_p waiting for the plugin list: ${v.isLoading ? 'loading ' : ''}'
              '${v.hasError ? 'error ' : ''}count=$n want=$want',
            );
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
      final listed = container.read(installedSeekStylesProvider).value?.list;
      debugPrint(
        '$_p plugin list caught up after ${listWatch.elapsedMilliseconds} ms: '
        '${listed?.length} of $want',
      );
      check(
        listed?.length == want,
        'the installed seek bar plugin list shows ${listed?.length} of $want '
        'after ${listWatch.elapsedMilliseconds} ms',
      );
      final missing = [
        for (final slug in _slugs)
          if (!installIds.containsKey(slug)) slug,
      ];
      debugPrint(
        '$_p installed ${installIds.length} of ${_slugs.length}: '
        '${installIds.keys.toList()}',
      );
      check(
        missing.isEmpty && installIds.length == _slugs.length,
        'install: expected all ${_slugs.length} samples installed from $zipDir '
        '(seekzips/<slug>.zip), missing $missing (installed ${installIds.length})',
      );
      if (missing.isNotEmpty) {
        fail(problems.join('\n'));
      }

      InstalledSeekStyle? installed(String slug) {
        final id = installIds[slug];
        return id == null
            ? null
            : container.read(installedSeekStylesProvider).value?.byId[id];
      }

      // ---- selection helpers -------------------------------------------------
      String idOf(String slug) => installIds[slug]!;

      Future<void> skinReady(String slug) async {
        final style = installed(slug);
        if (style == null) return;
        final key = (style: style, dpr: tester.view.devicePixelRatio);
        await app.pumpUntil(
          () {
            final s = container.read(seekSkinProvider(key));
            return s.hasValue && !s.isLoading;
          },
          what: 'the skin of $slug to decode',
          timeout: const Duration(seconds: 20),
        );
      }

      /// null = Vạch (built-in bars), the reference without a skin.
      Future<void> useMain(String? slug, {bool waitSkin = true}) async {
        await container
            .read(seekStyleChoiceProvider.notifier)
            .set(
              slug == null
                  ? const BuiltinSeekStyle(SeekBarStyle.bars)
                  : PluginSeekStyle(idOf(slug)),
            );
        await settle();
        if (slug != null && waitSkin) await skinReady(slug);
        await live(150);
      }

      Future<void> useStar(String? slug) async {
        await container
            .read(seekFallbackChoiceProvider.notifier)
            .set(
              slug == null
                  ? const BuiltinFallback(SeekBarFallback.flat)
                  : PluginFallback(idOf(slug)),
            );
        await settle();
        await live(500);
      }

      Future<void> setColour(String slug, String value) async {
        final style = installed(slug)!;
        final origin = pluginOrigin(style.spec!);
        await container
            .read(seekStyleTuningProvider.notifier)
            .update((t) => origin.withValue(t, idOf(slug), 'colour', value));
        await settle();
        await live(150);
      }

      String shownOf(DrawnSeekStyle? d) => switch (d) {
        null => 'pending',
        DrawnBuiltin(:final style) => 'builtin:${style.name}',
        DrawnPlugin(:final plugin) => 'plugin:${plugin.installId}',
        DrawnSkin(:final skin) => 'skin:${skin.installId}',
      };

      // ---- geometry, pixels --------------------------------------------------
      Finder slotIn(Finder scope) =>
          find.descendant(of: scope, matching: find.byType(NowPlayingSeekSlot));

      Rect slotRect(Finder scope) => tester.getRect(slotIn(scope).first);

      Finder gestureIn(Finder scope) => find.descendant(
        of: slotIn(scope).first,
        matching: find.byType(KSeekGestureArea),
      );

      SeekBleedHost bleedHostFor(Finder scope) =>
          find
              .descendant(of: scope, matching: find.byType(DesktopLyricsStrip))
              .evaluate()
              .isNotEmpty
          ? SeekBleedHost.strip
          : SeekBleedHost.page;

      /// Band and skin layer sizes; the layer must sit inside the host's
      /// widened bleed frame (inner gesture area + allowed horizontal bleed).
      void geo(String label, Finder scope) {
        final band = slotRect(scope);
        final host = bleedHostFor(scope);
        final gesture = gestureIn(scope);
        // No touch area means the frame cannot be measured: fail, never
        // fall back to the slot box (wider on the phone, so it would pass).
        check(gesture.evaluate().isNotEmpty, '$label: no KSeekGestureArea');
        if (gesture.evaluate().isEmpty) return;
        final inner = tester.getRect(gesture.first);
        final frame = seekBleedFrameFor(inner, host);
        final layers = find.descendant(
          of: slotIn(scope),
          matching: find.byType(KSeekSkinLayer),
        );
        final sb = StringBuffer(
          '$_p geo $label: band=${f1(band.width)}x'
          '${f1(band.height)}@(${f1(band.left)},${f1(band.top)})'
          ' frame=${f1(frame.width)}x${f1(frame.height)}'
          '@(${f1(frame.left)},${f1(frame.top)})'
          ' bleed=${f1(host.bleed)}',
        );
        final scale =
            MediaQuery.textScalerOf(
                  tester.element(find.byType(Navigator).first),
                ).scale(14) >
                27
            ? 2.0
            : 1.0;
        if (layers.evaluate().isEmpty) {
          sb.write(' layers=0');
        } else {
          sb.write(' layers=${layers.evaluate().length}');
          for (var i = 0; i < layers.evaluate().length; i++) {
            final r = tester.getRect(layers.at(i));
            final inside = skinLayerFitsBleedFrame(
              layer: r,
              inner: inner,
              host: host,
            );
            sb.write(
              ' layer$i=${f1(r.width)}x${f1(r.height)}@(${f1(r.left)},'
              '${f1(r.top)}) inside=$inside',
            );
            check(
              inside,
              '$label: skin layer $i leaves the bleed frame: $r vs $frame',
            );
          }
        }
        final want = seekBandHeight;
        // The band scales with text on Now Playing; log, check only at 100 %.
        if (scale == 1.0) {
          check(
            (band.height - want).abs() < 0.6,
            '$label: band height ${f1(band.height)} != $want',
          );
        }
        debugPrint(sb.toString());
      }

      /// Strips of [pad] dp above and below the band.
      Future<List<({Uint8List bytes, int width, int height})>> strips(
        Rect band, {
        double pad = 6,
      }) async => [
        await captureRect(
          Rect.fromLTRB(band.left, band.top - pad, band.right, band.top),
        ),
        await captureRect(
          Rect.fromLTRB(band.left, band.bottom, band.right, band.bottom + pad),
        ),
      ];

      /// Row profile of a band: excess over the background per row, averaged
      /// over the columns [from]..[to] (fractions of the width).
      Future<List<double>> rowProfile(
        Rect band, {
        double from = 0.62,
        double to = 0.92,
      }) async {
        final dpr = tester.view.devicePixelRatio;
        final px = await pixelsOf(band);
        final w = (band.width * dpr).round();
        final h = (band.height * dpr).round();
        final x0 = (w * from).round();
        final x1 = (w * to).round();
        final out = List<double>.filled(h, 0);
        for (var y = 0; y < h; y++) {
          var sum = 0.0;
          for (var x = x0; x < x1; x++) {
            final i = (y * w + x) * 4;
            final b = (0 * w + x) * 4; // background: first row of the column
            var d = 0;
            for (var c = 0; c < 3; c++) {
              d = math.max(d, (px[i + c] - px[b + c]).abs());
            }
            sum += d;
          }
          out[y] = sum / math.max(1, x1 - x0);
        }
        return out;
      }

      /// Where the track core sits: (centre row in dp from the band top, rows of
      /// the core, peak excess). Null when nothing is drawn there.
      (double, int, double)? core(List<double> prof) {
        final peak = prof.fold<double>(0, math.max);
        if (peak < 4) return null;
        final dpr = tester.view.devicePixelRatio;
        var sum = 0.0;
        var n = 0;
        for (var y = 0; y < prof.length; y++) {
          if (prof[y] >= 0.6 * peak) {
            sum += y;
            n++;
          }
        }
        return ((sum / n + 0.5) / dpr, n, peak);
      }

      // ---- a fixture track to play ------------------------------------------
      final ids = await app.trackIdsByTitle();
      final trackA = TrackId(ids[fixtureTracks.first.title]!); // has waveform
      final trackB = TrackId(ids[fixtureTracks[1].title]!); // none (override)
      noWave.add(trackB.value);
      final frames = <FrameTiming>[];
      void onTimings(List<FrameTiming> t) => frames.addAll(t);
      var timingsOn = false;
      void stopTimings() {
        if (!timingsOn) return;
        timingsOn = false;
        SchedulerBinding.instance.removeTimingsCallback(onTimings);
      }

      Future<void> playTrack(TrackId id, {bool play = false}) async {
        await player.playTracks([
          id,
        ], context: const PlayContext(PlayContextKind.songs));
        await app.pumpUntil(
          () => container.read(nowPlayingProvider).value?.trackId == id,
          what: 'the fixture track to be playing',
        );
        if (!play) await player.pause();
        await app.pumpUntil(
          () =>
              container.read(playbackPositionProvider).value?.duration != null,
          what: 'the duration of the fixture track',
        );
        await player.seek(
          container.read(playbackPositionProvider).value!.duration! ~/ 4,
        );
        await settle();
      }

      // ---- states ------------------------------------------------------------

      /// Every installed sample in the slot under [scope]: shot, geometry, leak
      /// into the strips around the band, pixels differ from Vạch; the nine
      /// baseline samples also get a zoomed crop and the track row measured.
      Future<void> sweep(
        String prefix,
        Finder scope, {
        List<String>? only,
        bool particles = false,
        bool measure = true,
      }) async {
        if (particles) {
          await player.setRepeat(RepeatMode.one);
        }
        try {
          await useMain(null);
          final pos0 = container.read(playbackPositionProvider).value?.position;
          final band0 = slotRect(scope);
          final plainBand = await pixelsOf(band0);
          final plainStrips = await strips(band0);
          geo('$prefix-vach', scope);
          await shot('$prefix-vach');
          drainErrors('$prefix vach');
          for (final slug in only ?? installIds.keys.toList()) {
            await useMain(slug);
            final band = slotRect(scope);
            geo('$prefix-$slug', scope);
            final now = await pixelsOf(band);
            final around = await strips(band);
            final leakAbove = stripDiff(plainStrips[0], around[0]);
            final leakBelow = stripDiff(plainStrips[1], around[1]);
            final onBand = differing(plainBand, now);
            final leakSummary =
                '${describeLeak('above', leakAbove)} '
                '${describeLeak('below', leakBelow)}';
            debugPrint(
              '$_p draw $prefix-$slug: band bytes differing from Vạch=$onBand '
              'leak $leakSummary',
            );
            check(onBand != 0, '$prefix-$slug: band identical to Vạch');
            check(
              leakAbove.bytes == 0 && leakBelow.bytes == 0,
              '$prefix-$slug: skin draws outside the band ($leakSummary)',
            );
            await shot('$prefix-$slug');
            if (_baseline9.contains(slug) || _glowFlat.contains(slug)) {
              await cropShot('$prefix-$slug-band', band, zoom: 3);
            }
            if (measure && _baseline9.contains(slug)) {
              final c = core(await rowProfile(band));
              final want = (_baselineOf[slug]! - 0.5) * band.height;
              if (c == null) {
                check(false, '$prefix-$slug: no track found in the band');
              } else {
                final centre = c.$1 - band.height / 2;
                debugPrint(
                  '$_p baseline $prefix-$slug: track centre ${f1(centre)} dp '
                  'from the band middle, expected ${f1(want)} '
                  '(baseline ${_baselineOf[slug]}, band ${f1(band.height)}), '
                  'core ${c.$2} rows, peak ${f1(c.$3)}',
                );
                check(
                  (centre - want).abs() <= 3,
                  '$prefix-$slug: track ${f1(centre)} dp off the middle, '
                  'expected ${f1(want)}',
                );
              }
            }
            if (particles && _emitters.contains(slug)) {
              await player.play();
              await live(1400);
              await shot('$prefix-$slug-playing');
              await player.pause();
              // Playback advances the elapsed time label directly under the
              // band (KTimeRow sits at band.bottom with zero gap), which sits
              // inside the 6 dp below-band leak strip. Return to pos0 so every
              // subsequent skin is compared against plainStrips at the same
              // displayed second.
              if (pos0 != null) {
                await player.seek(pos0);
                await app.pumpUntil(
                  () =>
                      !container.read(isPlayingProvider) &&
                      (container
                                  .read(playbackPositionProvider)
                                  .value
                                  ?.position
                                  .inSeconds ??
                              -1) ==
                          pos0.inSeconds,
                  what: 'position to return to ${pos0.inSeconds}s after $slug',
                  timeout: const Duration(seconds: 10),
                );
              }
              await settle();
            }
            drainErrors('$prefix $slug');
          }
        } finally {
          if (particles) {
            await player.setRepeat(repeat0 ?? RepeatMode.off);
          }
        }
        await useMain(null);
      }

      /// C2F-1: the glow halo of the flat / squiggle skins, per row.
      Future<void> glowEdge(String prefix, Finder scope) async {
        for (final slug in _glowFlat) {
          if (installed(slug) == null) continue;
          await useMain(slug);
          final band = slotRect(scope);
          final prof = await rowProfile(band);
          final c = core(prof);
          if (c == null) {
            finding('glow $prefix-$slug: nothing drawn at the probe columns');
            continue;
          }
          final dpr = tester.view.devicePixelRatio;
          final peak = c.$3;
          // Rows outside the core, moving away from it, each side.
          final centre = (c.$1 * dpr - 0.5).round();
          var first = centre;
          var last = centre;
          for (var y = 0; y < prof.length; y++) {
            if (prof[y] >= 0.6 * peak) {
              first = math.min(first == centre ? y : first, y);
              last = math.max(last, y);
            }
          }
          double maxDrop = 0;
          var extent = 0;
          var touchesEdge = false;
          for (final dir in [-1, 1]) {
            var y = (dir < 0 ? first : last) + dir;
            var prev = peak;
            while (y >= 0 && y < prof.length) {
              final e = prof[y];
              if (e >= 3) extent++;
              maxDrop = math.max(maxDrop, prev - e);
              prev = e;
              y += dir;
            }
            final edgeRow = dir < 0 ? 0 : prof.length - 1;
            if (prof[edgeRow] >= 3) touchesEdge = true;
          }
          final hard = maxDrop > 0.45 * peak;
          debugPrint(
            '$_p glow $prefix-$slug: core rows $first..$last peak ${f1(peak)} '
            'halo rows(>=3)=$extent max single-row drop outside core '
            '${f1(maxDrop)} (${f1(100 * maxDrop / peak)} % of peak) '
            'reaches band edge=$touchesEdge '
            'profile=${prof.map((v) => v.round()).join(',')}',
          );
          if (hard) {
            finding(
              'glow $prefix-$slug: hard edge suspected, one row drops '
              '${f1(maxDrop)} of peak ${f1(peak)}',
            );
          }
          if (touchesEdge) {
            finding('glow $prefix-$slug: halo reaches the band edge (clipped)');
          }
          await cropShot('$prefix-glow-$slug', band, zoom: 4);
        }
        await useMain(null);
      }

      /// Own colours against "Màu của tôi".
      Future<void> colours(String prefix, Finder scope) async {
        for (final slug in ['neon', 'firefly', 'fish', 'snail', 'runner']) {
          final style = installed(slug);
          if (style == null) continue;
          final own = hasOwnColours(style.spec!);
          await useMain(slug);
          await setColour(slug, 'plugin');
          final band = slotRect(scope);
          final ownPx = await pixelsOf(band);
          await shot('$prefix-colour-$slug-plugin');
          await setColour(slug, 'mine');
          final minePx = await pixelsOf(band);
          await shot('$prefix-colour-$slug-mine');
          final d = differing(ownPx, minePx);
          debugPrint(
            '$_p colour $prefix-$slug: ownColours=$own own vs mine bytes '
            'differing=$d',
          );
          if (own) {
            check(d > 0, '$prefix-$slug: colour mine looks like own colours');
          } else {
            check(
              d == 0,
              '$prefix-$slug: no own colours but "mine" changed pixels ($d)',
            );
          }
          await container.read(seekStyleTuningProvider.notifier).set(tuning0);
          await settle();
        }
        await useMain(null);
      }

      /// ★ plugin on a track without waveform, wave plugin overlay over ★.
      Future<void> starStates(String prefix, Finder scope) async {
        noWave.add(trackB.value);
        await playTrack(trackB);
        await settle();
        for (final (main, star) in [
          ('neon', null),
          ('neon', 'runner'),
          ('firefly', 'runner'),
          ('flame', 'ghost'),
          ('matrix', 'heartbeat'),
          (null, 'ghost'),
          (null, 'snail'),
        ]) {
          if (main != null && installed(main) == null) continue;
          if (star != null && installed(star) == null) continue;
          await useMain(main, waitSkin: true);
          await useStar(star);
          if (star != null) await skinReady(star);
          await live(400);
          final tag = '$prefix-star-${main ?? 'vach'}-${star ?? 'flat'}';
          geo(tag, scope);
          final shown = container.read(resolvedSeekStyleProvider);
          debugPrint(
            '$_p star $tag: shownMain=${shownOf(shown.shownMain)} '
            'shownFallback=${shownOf(shown.shownFallback)}',
          );
          await shot(tag);
          await cropShot('$tag-band', slotRect(scope), zoom: 3);
          drainErrors(tag);
        }
        // Same plugin on a track with a waveform: the wave shows, not the ★.
        await useMain('neon');
        await useStar('runner');
        await playTrack(trackA);
        await live(600);
        await shot('$prefix-star-neon-runner-on-waveform-track');
        await useStar(null);
        await useMain(null);
      }

      /// Keyboard focus line of a flat bar at baseline != 0.5 (Linux only).
      Future<void> focusLine(String prefix, Finder scope) async {
        for (final slug in ['runner', 'snail', 'car', 'autumn']) {
          if (installed(slug) == null) continue;
          await useMain(slug);
          final slot = slotIn(scope);
          var found = false;
          for (var i = 0; i < 60 && !found; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump(const Duration(milliseconds: 30));
            final ctx = FocusManager.instance.primaryFocus?.context;
            found =
                ctx?.findAncestorWidgetOfExactType<NowPlayingSeekSlot>() !=
                null;
          }
          if (!found) {
            check(false, '$prefix-$slug: Tab never reached the seek bar');
            continue;
          }
          await settle();
          final band = tester.getRect(slot.first);
          final prof = await rowProfile(band, from: 0.05, to: 0.95);
          debugPrint(
            '$_p focus $prefix-$slug: focused, baseline '
            '${_baselineOf[slug]}, row excess profile '
            '${prof.map((v) => v.round()).join(',')}',
          );
          await shot('$prefix-focus-$slug');
          await cropShot('$prefix-focus-$slug-band', band, zoom: 3);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await settle();
          await shot('$prefix-focus-$slug-after-arrow');
          for (var i = 0; i < 60; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump(const Duration(milliseconds: 10));
          }
          FocusManager.instance.primaryFocus?.unfocus();
          await settle();
        }
        await useMain(null);
      }

      /// Particles stop under reduced motion; they move otherwise.
      Future<void> reduceMotion(String prefix, Finder scope) async {
        if (installed('firefly') == null) return;
        await useMain('firefly');
        await player.play();
        await live(1200);
        final band = slotRect(scope);
        final a = await pixelsOf(band);
        await live(500);
        final b = await pixelsOf(band);
        final moving = differing(a, b);
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        await settle();
        await live(600);
        final c = await pixelsOf(band);
        await live(500);
        final d = await pixelsOf(band);
        final still = differing(c, d);
        debugPrint(
          '$_p reduce-motion $prefix-firefly: playing frames differ by '
          '$moving bytes; with reduced motion by $still bytes',
        );
        check(
          moving > 0,
          '$prefix: firefly particles do not move while playing',
        );
        check(
          still == 0,
          '$prefix: firefly moves under reduced motion ($still)',
        );
        await shot('$prefix-reduce-motion-firefly');
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await settle();
        await player.pause();
        await useMain(null);
      }

      /// Frame timings of Đom đóm playing for [seconds], against Vạch.
      Future<void> perf(String prefix, {int seconds = 60}) async {
        if (installed('firefly') == null) return;
        await container
            .read(playerControllerProvider)
            .setRepeat(RepeatMode.one);
        await playTrack(trackA, play: true);
        Future<void> run(String label, int secs) async {
          frames.clear();
          binding.framePolicy =
              LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
          timingsOn = true;
          SchedulerBinding.instance.addTimingsCallback(onTimings);
          await Future<void>.delayed(Duration(seconds: secs));
          // Timings arrive a little after the frame.
          await Future<void>.delayed(const Duration(milliseconds: 500));
          stopTimings();
          binding.framePolicy =
              LiveTestWidgetsFlutterBindingFramePolicy.fadePointers;
          double pct(List<double> v, double q) {
            if (v.isEmpty) return double.nan;
            final s = [...v]..sort();
            return s[math.min(s.length - 1, (q * s.length).floor())];
          }

          double ms(Duration d) => d.inMicroseconds / 1000;
          final build = [for (final t in frames) ms(t.buildDuration)];
          final raster = [for (final t in frames) ms(t.rasterDuration)];
          final total = [for (final t in frames) ms(t.totalSpan)];
          debugPrint(
            '$_p perf $prefix-$label: ${frames.length} frames in ${secs}s '
            '(${f1(frames.length / secs)} fps) build p50/p90/p99 '
            '${f1(pct(build, .5))}/${f1(pct(build, .9))}/${f1(pct(build, .99))} '
            'ms raster ${f1(pct(raster, .5))}/${f1(pct(raster, .9))}/'
            '${f1(pct(raster, .99))} ms total span ${f1(pct(total, .5))}/'
            '${f1(pct(total, .9))}/${f1(pct(total, .99))} ms',
          );
        }

        await useMain(null);
        await run('vach', 15);
        await useMain('firefly');
        await shot('$prefix-perf-firefly-start');
        await run('firefly', seconds);
        await shot('$prefix-perf-firefly-end');
        await player.pause();
        await container
            .read(playerControllerProvider)
            .setRepeat(repeat0 ?? RepeatMode.off);
        await useMain(null);
      }

      Future<void> closeMobileNowPlaying() async {
        final page = find.byType(MobileNowPlaying);
        if (page.evaluate().isEmpty &&
            !container.read(nowPlayingPanelProvider).open) {
          return;
        }
        container.read(nowPlayingPanelProvider.notifier).close();
        await app.pumpUntil(
          () => page.evaluate().isEmpty,
          what: 'the mobile Now Playing page to close',
          timeout: const Duration(seconds: 20),
        );
        await settle();
      }

      Future<Finder> openMobileNowPlaying() async {
        await closeMobileNowPlaying();
        container.read(routerProvider).go('/library/songs');
        await settle();
        final mini = find.byType(MiniPlayer).hitTestable();
        await app.pumpUntil(
          () => mini.evaluate().isNotEmpty,
          what: 'the mini player',
        );
        await tester.tap(mini.first);
        final page = find.byType(MobileNowPlaying);
        await app.pumpUntil(
          () => page.evaluate().isNotEmpty,
          what: 'the mobile Now Playing page',
        );
        await settle();
        return page;
      }

      /// Opens the mobile page, runs the per-page states.
      Future<void> mobilePhase(String prefix) async {
        final page = await openMobileNowPlaying();
        await playTrack(trackA);
        await sweep(prefix, page, particles: Platform.isAndroid);
        await glowEdge(prefix, page);
        await colours(prefix, page);
        await reduceMotion(prefix, page);

        // Lyrics screen.
        await openLyricsScreen(tester, app);
        final lyrics = find.byType(LyricsScreen);
        await settle();
        await sweep(
          '$prefix-lyrics',
          lyrics,
          only: [
            'neon',
            'firefly',
            'runner',
            'snail',
            'ghost',
            'fish',
            'flame',
          ],
          measure: false,
        );
        await starStates('$prefix-lyrics', lyrics);
        await tester.tap(
          find
              .descendant(
                of: find.byType(LyricsScreenHeader),
                matching: find.byType(KIconButton),
              )
              .first,
        );
        await app.pumpUntil(
          () => lyrics.evaluate().isEmpty,
          what: 'the lyrics screen to close',
        );
        await settle();

        await starStates(prefix, page);

        // 200 % text.
        await playTrack(trackA);
        await setView(null, 2);
        for (final slug in ['neon', 'runner', 'firefly', 'snail']) {
          if (installed(slug) == null) continue;
          await useMain(slug);
          geo('$prefix-200-$slug', page);
          await shot('$prefix-200-$slug');
          drainErrors('$prefix 200 $slug');
        }
        await useMain(null);
        await setView(null, 1);
        await closeMobileNowPlaying();
      }

      try {
        noWave.add(trackB.value);
        await playTrack(trackA);

        if (!Platform.isAndroid) {
          // Desktop shell: panel.
          container.read(routerProvider).go('/library/songs');
          await settle();
          container.read(nowPlayingPanelProvider.notifier).open();
          final panel = find.byType(DesktopNowPlaying);
          await app.pumpUntil(
            () => panel.evaluate().isNotEmpty,
            what: 'the desktop Now Playing panel',
          );
          await settle();
          await sweep('desktop', panel, particles: true);
          await glowEdge('desktop', panel);
          await colours('desktop', panel);
          await reduceMotion('desktop', panel);
          await focusLine('desktop', panel);
          await starStates('desktop', panel);
          await playTrack(trackA);
          await perf('desktop');
          container.read(nowPlayingPanelProvider.notifier).close();
          await settle();
          await setView(const Size(412, 915), 1);
          await mobilePhase('mobile412');
        } else {
          await mobilePhase('android');
          await openMobileNowPlaying();
          await perf('android');
          await closeMobileNowPlaying();
        }
      } finally {
        // Put every changed setting back, also when an assertion failed.
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        stopTimings();
        binding.framePolicy =
            LiveTestWidgetsFlutterBindingFramePolicy.fadePointers;
        container.read(nowPlayingPanelProvider.notifier).close();
        await container.read(appTextScaleProvider.notifier).set(textScale0);
        await container.read(themeChoiceProvider.notifier).set(theme0);
        await container.read(seekStyleTuningProvider.notifier).set(tuning0);
        await container.read(seekPaintProvider.notifier).set(paint0);
        await container
            .read(seekFallbackChoiceProvider.notifier)
            .set(fallback0);
        await container.read(seekStyleChoiceProvider.notifier).set(style0);
        await player.setRepeat(repeat0 ?? RepeatMode.off);
        if (container.read(isPlayingProvider)) await player.pause();
        await settle();
      }

      // ---- destructive states last: broken and removed plugins ---------------
      Future<void> brokenState(String prefix, Finder scope) async {
        if (installed('neon') == null) return;
        final id = idOf('neon');
        if (!installedHere.contains(id)) return;
        final row = await (db.select(
          db.plugins,
        )..where((t) => t.installId.equals(id))).getSingle();
        original = row.manifestJson;
        originalUpdated = row.updatedAt;
        await useMain('neon');
        await shot('$prefix-broken-0-readable');
        // Damage the stored manifest (the manifest lives in the database).
        await (db.update(
          db.plugins,
        )..where((t) => t.installId.equals(id))).write(
          PluginsCompanion(
            manifestJson: const Value('{ not json'),
            updatedAt: Value(row.updatedAt + 1),
          ),
        );
        await app.pumpUntil(
          () =>
              shownOf(container.read(resolvedSeekStyleProvider).shownMain) ==
              'builtin:bars',
          what: 'the damaged plugin to draw as Vạch',
          timeout: const Duration(seconds: 20),
        );
        await live(300);
        geo('$prefix-broken', scope);
        check(
          container.read(seekStyleChoiceProvider).wire == 'plugin:$id',
          '$prefix-broken: stored choice changed to '
          '${container.read(seekStyleChoiceProvider).wire}',
        );
        check(
          container.read(resolvedSeekStyleProvider).unreadableMain != null,
          '$prefix-broken: resolver reports no unreadable main plugin',
        );
        await shot('$prefix-broken-1-damaged');
        // Put it back: the bar returns to the plugin by itself.
        await (db.update(
          db.plugins,
        )..where((t) => t.installId.equals(id))).write(
          PluginsCompanion(
            manifestJson: Value(original!),
            updatedAt: Value(originalUpdated! + 2),
          ),
        );
        await app.pumpUntil(
          () =>
              shownOf(container.read(resolvedSeekStyleProvider).shownMain) ==
              'plugin:$id',
          what: 'the repaired plugin to draw again',
          timeout: const Duration(seconds: 20),
        );
        await skinReady('neon');
        await live(300);
        await shot('$prefix-broken-2-repaired');
      }

      Future<void> removedState(String prefix, Finder scope) async {
        if (installed('notes') == null || installed('ghost') == null) return;
        final main = idOf('notes');
        final star = idOf('ghost');
        if (!installedHere.contains(main) || !installedHere.contains(star)) {
          return;
        }
        await useMain('notes');
        await useStar('ghost');
        await shot('$prefix-removed-0-both');
        // Package folder deleted behind the app's back (no manifest change).
        final files = container.read(pluginFilesProvider);
        final row = await container.read(pluginRowsProvider).liveById(main);
        final dir = Directory('${files.root.path}/$main/${row?.packageDir}');
        final had = dir.existsSync();
        if (had) await tester.runAsync(() => dir.delete(recursive: true));
        await live(1500);
        debugPrint(
          '$_p folder $prefix: package folder existed=$had, now '
          '${dir.existsSync()}; shownMain=${shownOf(container.read(resolvedSeekStyleProvider).shownMain)}',
        );
        await shot('$prefix-removed-1-folder-gone');
        // Removal while the bar is on screen.
        final result = await container.read(installOpsProvider).remove(main);
        await live(600);
        final r = container.read(resolvedSeekStyleProvider);
        debugPrint(
          '$_p removed $prefix: remove(main)=${result.name} '
          'shownMain=${shownOf(r.shownMain)} stored='
          '${container.read(seekStyleChoiceProvider).wire}',
        );
        check(
          container.read(seekStyleChoiceProvider).wire == 'plugin:$main',
          '$prefix-removed: stored choice rewritten on removal',
        );
        check(
          shownOf(r.shownMain) == 'builtin:bars',
          '$prefix-removed: removed plugin still drawn (${shownOf(r.shownMain)})',
        );
        geo('$prefix-removed', scope);
        await shot('$prefix-removed-2-main-removed');
        await container.read(installOpsProvider).remove(star);
        await live(600);
        final r2 = container.read(resolvedSeekStyleProvider);
        debugPrint(
          '$_p removed $prefix: remove(star)=ok shownFallback='
          '${shownOf(r2.shownFallback)} stored='
          '${container.read(seekFallbackChoiceProvider).wire}',
        );
        await shot('$prefix-removed-3-star-removed');
        installedHere.remove(main);
        installedHere.remove(star);
        installIds.remove('notes');
        installIds.remove('ghost');
        await useStar(null);
        await useMain(null);
      }

      if (!Platform.isAndroid) {
        container.read(routerProvider).go('/library/songs');
        await settle();
        await setView(const Size(1400, 900), 1);
        container.read(nowPlayingPanelProvider.notifier).open();
        final panel = find.byType(DesktopNowPlaying);
        await app.pumpUntil(
          () => panel.evaluate().isNotEmpty,
          what: 'the desktop Now Playing panel',
        );
        await settle();
        await playTrack(trackA);
        await brokenState('desktop', panel);
        await removedState('desktop', panel);
        container.read(nowPlayingPanelProvider.notifier).close();
      } else {
        await playTrack(trackA);
        final page = await openMobileNowPlaying();
        await brokenState('android', page);
        await removedState('android', page);
        await closeMobileNowPlaying();
      }
    } finally {
      if (Platform.isAndroid) {
        await SystemChrome.setPreferredOrientations(const []);
      }
      // The manifest back, whatever happened; then every plugin this run added
      // goes, and the choices return to what they were.
      final neonId = installIds['neon'];
      if (original != null &&
          neonId != null &&
          installedHere.contains(neonId)) {
        await (db.update(
          db.plugins,
        )..where((t) => t.installId.equals(neonId))).write(
          PluginsCompanion(
            manifestJson: Value(original!),
            updatedAt: Value((originalUpdated ?? 0) + 3),
          ),
        );
      }
      await container.read(seekFallbackChoiceProvider.notifier).set(fallback0);
      await container.read(seekStyleChoiceProvider.notifier).set(style0);
      await container.read(seekStyleTuningProvider.notifier).set(tuning0);
      for (final id in installedHere.toList()) {
        final r = await container.read(installOpsProvider).remove(id);
        debugPrint('$_p cleanup: remove $id -> ${r.name}');
      }
      if (container.read(isPlayingProvider)) await player.pause();
      await settle();
      debugPrint(
        '$_p restored: style=${style0.wire} fallback=${fallback0.wire} '
        'tuning=${tuning0.toJson()} paint=$paint0 theme=$theme0 '
        'text=$textScale0 repeat=$repeat0; plugins removed: '
        '${installedHere.length}',
      );
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 60)));
}
