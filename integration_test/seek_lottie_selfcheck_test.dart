import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/scheduler.dart' show FrameTiming, SchedulerBinding;
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;
import 'package:flutter/widgets.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/queue_view_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/seek_bar_look.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/package/lottie_rules.dart';
import 'package:hilody/src/plugins/domain/package/package_limits.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_plugin_group.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_plugin_sheet.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_card.dart';
import 'package:hilody_ui/hilody_ui.dart';
// The overlay painter is the only place that holds what the layer paints (the
// clock time, the resolved recolour colours): the check reads it, never writes.
import 'package:hilody_ui/src/widgets/media/skin_overlay_painter.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme, Theme;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/fixtures.dart';
import 'support/harness.dart';

const _p = 'C3-CHECK';

/// Reads a package from a plain file path (stands in for the system dialog).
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

/// One sample of the thumb: what the painter holds and what is on screen.
class _Sample {
  _Sample(
    this.ms,
    this.clock,
    this.frame,
    this.hash,
    this.playing,
    this.motion,
  );
  final int ms;
  final double clock;
  final int frame;
  final int hash;
  final bool playing;
  final bool motion;
}

/// The overlay painter of the first skin layer under [scope].
class _Probe {
  _Probe(this.tester, this.scope);
  final WidgetTester tester;
  final Finder scope;

  Finder get _paints => find.descendant(
    of: scope,
    matching: find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is SkinOverlayPainter,
    ),
  );

  bool get present => _paints.evaluate().isNotEmpty;
  int get count => _paints.evaluate().length;

  SkinOverlayPainter get painter =>
      tester.widget<CustomPaint>(_paints.first).painter! as SkinOverlayPainter;

  KSkinThumb? get thumb => painter.skin.thumb;

  /// The thumb box in window coordinates.
  Rect? get rect {
    final size = tester.getSize(_paints.first);
    final r = painter.thumbRect(size);
    return r?.shift(tester.getTopLeft(_paints.first));
  }

  ColorScheme get scheme => Theme.of(tester.element(_paints.first)).colorScheme;
}

/// True when [notice] shows [name] in a bold span.
bool _boldName(WidgetTester tester, Finder notice, String name) {
  var found = false;
  for (final t in tester.widgetList<Text>(
    find.descendant(of: notice, matching: find.byType(Text)),
  )) {
    t.textSpan?.visitChildren((span) {
      if (span is TextSpan &&
          span.text == name &&
          (span.style?.fontWeight?.value ?? 0) >= 600) {
        found = true;
      }
      return true;
    });
  }
  return found;
}

Map<String, dynamic> _group(String name, int i) => {
  'ty': 'gr',
  'nm': name,
  'it': [
    {
      'ty': 'rc',
      'p': {
        'a': 0,
        'k': [i % 10, 0],
      },
      's': {
        'a': 0,
        'k': [9, 2.4],
      },
      'r': {'a': 0, 'k': 1.2},
      'd': 1,
      'nm': 'p',
    },
    {
      'ty': 'fl',
      'c': {
        'a': 0,
        'k': [0.2, 0.1, 0.05, 1],
      },
      'o': {'a': 0, 'k': 70},
      'r': 1,
      'nm': 'f',
    },
    {
      'ty': 'tr',
      'p': {
        'a': 0,
        'k': [0, 0],
      },
      'a': {
        'a': 0,
        'k': [0, 0],
      },
      's': {
        'a': 0,
        'k': [100, 100],
      },
      'r': {'a': 0, 'k': 0},
      'o': {'a': 0, 'k': 100},
      'sk': {'a': 0, 'k': 0},
      'sa': {'a': 0, 'k': 0},
      'nm': 't',
    },
  ],
};

/// A Lottie file with 20 layers (300 frames) and [perLayer] groups in each.
Uint8List _bigLottie(int perLayer) {
  final layers = [
    for (var l = 1; l <= 20; l++)
      {
        'ddd': 0,
        'ind': l,
        'ty': 4,
        'nm': 'l$l',
        'sr': 1,
        'ao': 0,
        'ip': 0,
        'op': 300,
        'st': 0,
        'bm': 0,
        'ks': {
          'o': {'a': 0, 'k': 100},
          'r': {
            'a': 1,
            'k': [
              {
                't': 0,
                's': [0],
                'i': {
                  'x': [1],
                  'y': [1],
                },
                'o': {
                  'x': [0],
                  'y': [0],
                },
              },
              {
                't': 300,
                's': [360],
              },
            ],
          },
          'p': {
            'a': 0,
            'k': [32, 32, 0],
          },
          'a': {
            'a': 0,
            'k': [0, 0, 0],
          },
          's': {
            'a': 0,
            'k': [100, 100, 100],
          },
        },
        'shapes': [
          for (var i = 0; i < perLayer; i++)
            _group(l == 1 && i == 0 ? 'label' : 'g$l-$i', i),
        ],
      },
  ];
  return Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'v': '5.7.4',
        'fr': 30,
        'ip': 0,
        'op': 300,
        'w': 64,
        'h': 64,
        'nm': 'max',
        'ddd': 0,
        'assets': <Object>[],
        'layers': layers,
      }),
    ),
  );
}

const _slugs = ['vinyl', 'runner', 'neon'];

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

/// Self-check of PR C3: the Lottie seek bar thumb of the sample plugin
/// "Đĩa than" (vinyl).
///
/// Zips (`vinyl`, `neon`, `runner`) come from `$SEEKPLUG_ZIPS` (Linux) or the
/// app's external files dir `seekzips/` (Android). Everything installed or
/// changed is put back at the end. Screens: `$SHOT_DIR/c3-<platform>-<state>.png`
/// (Android: the app's external files dir, `c3-shots/`). Log prefix
/// `C3-CHECK`.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_lottie_selfcheck_test.dart
/// SEEKPLUG_ZIPS=<dir> SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Lottie seek bar thumb: spin, freeze, reduce motion, colours', (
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

    final app = await startHilody(
      tester,
      overrides: [documentPickerProvider.overrideWithValue(_FilePicker())],
    );
    final container = app.container;
    final player = container.read(playerControllerProvider);
    final router = container.read(routerProvider);
    final subs = [
      container.listen(resolvedSeekStyleProvider, (_, _) {}),
      container.listen(installedSeekStylesProvider, (_, _) {}),
    ];
    addTearDown(() {
      for (final s in subs) {
        s.close();
      }
    });

    // ---- what to put back --------------------------------------------------
    final style0 = container.read(seekStyleChoiceProvider);
    final fallback0 = container.read(seekFallbackChoiceProvider);
    final tuning0 = container.read(seekStyleTuningProvider);
    final paint0 = container.read(seekPaintProvider);
    final theme0 = container.read(themeChoiceProvider);
    final textScale0 = container.read(appTextScaleProvider);
    final repeat0 = container.read(queueViewProvider).value?.repeat;
    final liveRows = await container.read(pluginRowsProvider).live();
    final existing = {for (final row in liveRows) row.installId};
    final others = {
      for (final row in liveRows)
        if (row.pluginKind == PluginKind.seekbar) row.installId,
    };
    debugPrint(
      '$_p before: style=${style0.wire} fallback=${fallback0.wire} '
      'tuning=${tuning0.toJson()} paint=${paint0.toJson()} theme=$theme0 '
      'text=$textScale0 repeat=$repeat0 seekPlugins=$others '
      'view=${tester.view.physicalSize} dpr=${tester.view.devicePixelRatio}',
    );

    final problems = <String>[];
    void check(bool ok, String what) {
      if (!ok) {
        problems.add(what);
        debugPrint('$_p PROBLEM $what');
      }
    }

    void finding(String what) => debugPrint('$_p FINDING $what');
    void note(String what) => debugPrint('$_p $what');

    String zipDir = Platform.environment['SEEKPLUG_ZIPS'] ?? '';
    if (Platform.isAndroid) {
      final base = await tester.runAsync(getExternalStorageDirectory);
      zipDir = '${base!.path}/seekzips';
    }
    note('zips from $zipDir');
    await _ensureCleanProfile(container, existing, zipDir, _slugs);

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
      check(
        tester.view.physicalSize.height > tester.view.physicalSize.width,
        'the phone is still sideways: ${tester.view.physicalSize}',
      );
    }

    // ---- shots and pixels ----------------------------------------------------
    final shotRoot = Platform.environment['SHOT_DIR'];
    OffsetLayer layer() =>
        tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    var shell = 'desktop';
    Future<void> shot(String state) async {
      final name = 'c3-$platform-$shell-$state';
      try {
        final view = tester.binding.renderViews.first;
        final data = await tester.runAsync(() async {
          final image = await layer().toImage(
            Offset.zero & (view.size * tester.view.devicePixelRatio),
          );
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final png = data!.buffer.asUint8List();
        final Directory dir;
        if (Platform.isAndroid) {
          final base = await tester.runAsync(getExternalStorageDirectory);
          dir = Directory('${base!.path}/c3-shots')
            ..createSync(recursive: true);
        } else {
          dir = Directory(
            shotRoot == null || shotRoot.isEmpty
                ? '/tmp/hilody-it-shots'
                : shotRoot,
          )..createSync(recursive: true);
        }
        File('${dir.path}/$name.png').writeAsBytesSync(png);
      } on Object catch (e) {
        debugPrint('$_p screenshot $name FAILED: $e');
      }
    }

    Future<Uint8List> pixelsOf(Rect rect) async {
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
        return image.toByteData(format: ui.ImageByteFormat.rawRgba);
      });
      return data!.buffer.asUint8List();
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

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

    AppLocalizations l10n() =>
        AppLocalizations.of(tester.element(find.byType(Navigator).first));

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

    // ---- install -------------------------------------------------------------
    final db = container.read(appDatabaseProvider);
    final ids = <String, String>{};
    final addedHere = <String>{};
    String? damagedId;
    String? goodManifest;
    int? goodAt;

    Future<void> install(String slug) async {
      final path = '$zipDir/$slug.zip';
      if (!File(path).existsSync()) {
        check(false, 'no zip for $slug in $zipDir');
        return;
      }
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
          return;
      }
      if (existing.contains(held.installId)) {
        heldService.discard(held.token);
        fail(_profileConflictMessage([held.installId]));
      }
      final result = await container
          .read(installOpsProvider)
          .install(held.token);
      switch (result) {
        case Installed(:final outcome):
          ids[slug] = held.installId;
          addedHere.add(held.installId);
          note('install $slug: ${outcome.name} ${held.installId}');
        case InstallRefused(:final failure):
          note('install $slug: refused ${failure.name}');
          check(false, 'install $slug refused: ${failure.name}');
        default:
          check(false, 'install $slug: $result');
      }
    }

    Future<void> restore() async {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      if (damagedId != null &&
          goodManifest != null &&
          addedHere.contains(damagedId)) {
        await (db.update(
          db.plugins,
        )..where((t) => t.installId.equals(damagedId!))).write(
          PluginsCompanion(
            manifestJson: Value(goodManifest!),
            updatedAt: Value((goodAt ?? 0) + 5),
          ),
        );
      }
      await container.read(appTextScaleProvider.notifier).set(textScale0);
      await container.read(themeChoiceProvider.notifier).set(theme0);
      await container.read(seekPaintProvider.notifier).set(paint0);
      await container.read(seekStyleTuningProvider.notifier).set(tuning0);
      await container.read(seekFallbackChoiceProvider.notifier).set(fallback0);
      await container.read(seekStyleChoiceProvider.notifier).set(style0);
      await player.setRepeat(repeat0 ?? RepeatMode.off);
      if (container.read(isPlayingProvider)) await player.pause();
      for (final id in addedHere.toList()) {
        final r = await container.read(installOpsProvider).remove(id);
        note('cleanup: remove $id -> ${r.name}');
      }
      addedHere.clear();
      await settle();
      note(
        'restored: style=${style0.wire} fallback=${fallback0.wire} '
        'tuning=${tuning0.toJson()} paint=${paint0.toJson()} theme=$theme0 '
        'text=$textScale0 repeat=$repeat0',
      );
    }

    try {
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
        await install(slug);
      }
      final want = ids.length + others.difference(ids.values.toSet()).length;
      await app.pumpUntil(
        () =>
            (container.read(installedSeekStylesProvider).value?.list.length ??
                -1) ==
            want,
        what: 'the plugin list to show $want',
        timeout: const Duration(seconds: 60),
      );
      final missing = [
        for (final slug in _slugs)
          if (!ids.containsKey(slug)) slug,
      ];
      check(
        missing.isEmpty,
        'install: expected all ${_slugs.length} samples installed from $zipDir '
        '(seekzips/<slug>.zip), missing $missing (installed ${ids.length})',
      );
      if (missing.isNotEmpty) {
        fail(problems.join('\n'));
      }
      InstalledSeekStyle? installed(String slug) =>
          container.read(installedSeekStylesProvider).value?.byId[ids[slug]];
      String nameOf(String slug) => installed(slug)?.name ?? slug;

      Future<void> skinReady(String slug) async {
        final style = installed(slug);
        if (style == null) return;
        final key = (style: style, dpr: tester.view.devicePixelRatio);
        // autoDispose: nothing else listens before Now Playing is open, so
        // the check holds the skin itself (until the end of the run).
        subs.add(container.listen(seekSkinProvider(key), (_, _) {}));
        await app.pumpUntil(
          () {
            final s = container.read(seekSkinProvider(key));
            return s.hasValue && !s.isLoading;
          },
          what: 'the skin of $slug to decode',
          timeout: const Duration(seconds: 20),
        );
      }

      Future<void> choose(String slug) async {
        await container
            .read(seekStyleChoiceProvider.notifier)
            .set(PluginSeekStyle(ids[slug]!));
        await settle();
        await skinReady(slug);
        await live(200);
      }

      // The stored value, not only what the page shows.
      await choose('vinyl');
      check(
        container.read(seekStyleChoiceProvider).wire ==
            'plugin:${ids['vinyl']}',
        'stored style is ${container.read(seekStyleChoiceProvider).wire}',
      );
      note(
        'vinyl chosen: stored ${container.read(seekStyleChoiceProvider).wire} '
        'name="${nameOf('vinyl')}"',
      );

      // ---- fixture track -----------------------------------------------------
      final trackIds = await app.trackIdsByTitle();
      final trackA = TrackId(trackIds[fixtureTracks.first.title]!);
      Future<void> playTrack({bool play = false}) async {
        await player.setRepeat(RepeatMode.one);
        await player.playTracks([
          trackA,
        ], context: const PlayContext(PlayContextKind.songs));
        await app.pumpUntil(
          () => container.read(nowPlayingProvider).value?.trackId == trackA,
          what: 'the fixture track to be playing',
        );
        if (!play) await player.pause();
        await app.pumpUntil(
          () =>
              container.read(playbackPositionProvider).value?.duration != null,
          what: 'the duration of the fixture track',
        );
        await settle();
      }

      // ---- thumb helpers -------------------------------------------------------
      final clockWatch = Stopwatch()..start();
      Future<_Sample?> sample(_Probe probe) async {
        final thumb = probe.thumb;
        final rect = probe.rect;
        if (thumb is! KLottieThumb || rect == null) return null;
        final p = probe.painter;
        final time = p.clock?.time ?? 0;
        final frame = thumb.frameAt(
          time: time,
          playing: p.playing,
          motion: p.motion,
        );
        final px = await pixelsOf(rect);
        return _Sample(
          clockWatch.elapsedMilliseconds,
          time,
          frame,
          Object.hashAll(px),
          p.playing,
          p.motion,
        );
      }

      /// Samples every ~[stepMs] for [ms]; logs each.
      Future<List<_Sample>> sampleFor(
        String tag,
        _Probe probe,
        int ms, {
        int stepMs = 90,
      }) async {
        final out = <_Sample>[];
        final end = DateTime.now().add(Duration(milliseconds: ms));
        while (DateTime.now().isBefore(end)) {
          await live(stepMs);
          final s = await sample(probe);
          if (s == null) {
            check(false, '$tag: no Lottie thumb to sample');
            break;
          }
          out.add(s);
        }
        note(
          'frames $tag: ${out.map((s) => '${s.ms}ms:f${s.frame}'
              '(t=${s.clock.toStringAsFixed(2)})').join(' ')}',
        );
        note(
          'hashes $tag: ${out.map((s) => s.hash.toRadixString(16)).join(' ')}',
        );
        return out;
      }

      /// Label colour: what the app resolved, what is on screen, the theme.
      Future<void> labelCheck(String tag, _Probe probe, {Color? expect}) async {
        final rect = probe.rect;
        if (rect == null) {
          check(false, '$tag: no thumb rect');
          return;
        }
        final resolved = probe.painter.thumbRecolor['label'];
        final primary = probe.scheme.primary;
        final px = await pixelsOf(rect);
        int near(Color c, int tol) {
          final r = (c.r * 255).round();
          final g = (c.g * 255).round();
          final b = (c.b * 255).round();
          var n = 0;
          for (var i = 0; i + 3 < px.length; i += 4) {
            if (px[i + 3] > 200 &&
                (px[i] - r).abs() <= tol &&
                (px[i + 1] - g).abs() <= tol &&
                (px[i + 2] - b).abs() <= tol) {
              n++;
            }
          }
          return n;
        }

        String hex(Color c) =>
            '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
        final dpr = tester.view.devicePixelRatio;
        final onScreen = resolved == null ? 0 : near(resolved, 14);
        final orange = near(const Color(0xFFD97333), 14);
        note(
          'colour $tag: resolved=${resolved == null ? null : hex(resolved)} '
          'scheme.primary=${hex(primary)} pixels within 14 of resolved='
          '$onScreen of ${px.length ~/ 4}, original orange=$orange',
        );
        check(resolved != null, '$tag: label has no resolved colour');
        check(
          onScreen >= 15 * dpr * dpr,
          '$tag: only $onScreen label pixels of the resolved colour',
        );
        check(orange <= 2, '$tag: $orange pixels of the file\'s own orange');
        if (expect != null && resolved != null) {
          check(
            resolved.toARGB32() == expect.toARGB32(),
            '$tag: resolved ${hex(resolved)} != expected ${hex(expect)}',
          );
        }
      }

      // ---- NP states -----------------------------------------------------------
      Future<void> npStates(String prefix, Finder scope) async {
        final probe = _Probe(tester, scope);
        await app.pumpUntil(
          () => probe.present,
          what: '$prefix: the skin overlay',
          timeout: const Duration(seconds: 10),
        );
        note(
          '$prefix thumb: ${probe.thumb.runtimeType} size=${probe.thumb?.size} '
          'anchor=${probe.thumb?.anchor} frames='
          '${(probe.thumb as KLottieThumb?)?.frameCount} '
          'overlays=${probe.count} rect=${probe.rect}',
        );
        check(
          probe.thumb is KLottieThumb,
          '$prefix: thumb is ${probe.thumb.runtimeType}, not KLottieThumb',
        );
        await playTrack();
        await live(400);

        // Paused: frame frozen, pixels equal.
        await shot('$prefix-paused');
        final p1 = await sampleFor('$prefix-paused', probe, 900, stepMs: 300);
        check(
          p1.length >= 2 &&
              p1.every((s) => s.frame == p1.first.frame) &&
              p1.every((s) => s.hash == p1.first.hash),
          '$prefix: paused thumb changed between samples',
        );

        // Playing: frames advance, pixels change.
        await player.play();
        await live(300);
        await shot('$prefix-playing');
        final pl = await sampleFor('$prefix-playing', probe, 2000);
        final frames = pl.map((s) => s.frame).toSet();
        final hashes = pl.map((s) => s.hash).toSet();
        note(
          '$prefix playing: ${pl.length} samples, ${frames.length} distinct '
          'frames, ${hashes.length} distinct pixel hashes',
        );
        check(frames.length >= 6, '$prefix: only ${frames.length} frames seen');
        check(
          hashes.length >= 6,
          '$prefix: only ${hashes.length} distinct images seen',
        );
        check(pl.every((s) => s.playing), '$prefix: painter not playing');
        drainErrors('$prefix playing');

        // Pause again: freezes on the frame it stopped on.
        await player.pause();
        await live(1500);
        final f0 = await sample(probe);
        await live(700);
        final f1 = await sample(probe);
        note(
          '$prefix paused after play: frame ${f0?.frame} then ${f1?.frame}; '
          'clock running=${probe.painter.clock?.running}',
        );
        check(
          f0 != null &&
              f1 != null &&
              f0.frame == f1.frame &&
              f0.hash == f1.hash,
          '$prefix: thumb moves after pause (${f0?.frame} -> ${f1?.frame})',
        );
        await shot('$prefix-frozen');

        // Reduced motion: frame 0, while playing too.
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        await settle();
        await live(300);
        final rp = await sampleFor(
          '$prefix-reduced-paused',
          probe,
          700,
          stepMs: 300,
        );
        check(
          rp.isNotEmpty &&
              rp.every((s) => s.frame == 0 && !s.motion) &&
              rp.every((s) => s.hash == rp.first.hash),
          '$prefix: reduced motion paused is not a still frame 0',
        );
        await shot('$prefix-reduced-paused');
        await player.play();
        await live(300);
        final rpl = await sampleFor(
          '$prefix-reduced-playing',
          probe,
          900,
          stepMs: 300,
        );
        check(
          rpl.isNotEmpty && rpl.every((s) => s.frame == 0),
          '$prefix: reduced motion playing shows frames '
          '${rpl.map((s) => s.frame).toSet()}',
        );
        await shot('$prefix-reduced-playing');
        await player.pause();
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await settle();

        // Label colour: dark, light, the page Màu.
        await player.play();
        for (final t in [ThemeChoice.dark, ThemeChoice.light]) {
          await container.read(themeChoiceProvider.notifier).set(t);
          await settle();
          await live(300);
          await labelCheck(
            '$prefix-${t.name}',
            probe,
            expect: probe.scheme.primary,
          );
          await shot('$prefix-${t.name}-playing');
        }
        await container
            .read(themeChoiceProvider.notifier)
            .set(ThemeChoice.dark);
        const purple = SeekBoxCustom(0xFF7B2CBF);
        await container
            .read(seekPaintProvider.notifier)
            .set(const SeekPaint(a: purple));
        await settle();
        await live(300);
        await labelCheck(
          '$prefix-colour-purple',
          probe,
          expect: seekBoxColourOf(
            const SeekPaint(a: purple),
            boxB: false,
            scheme: probe.scheme,
          ),
        );
        await shot('$prefix-colour-purple');
        await container.read(seekPaintProvider.notifier).set(paint0);
        await container.read(themeChoiceProvider.notifier).set(theme0);
        await settle();
        await player.pause();

        // A non-Lottie plugin for contrast.
        if (ids.containsKey('runner')) {
          await choose('runner');
          await live(300);
          note('$prefix contrast runner: thumb ${probe.thumb.runtimeType}');
          check(
            probe.present && probe.thumb is! KLottieThumb,
            '$prefix: runner thumb is ${probe.thumb.runtimeType}',
          );
          await shot('$prefix-runner');
          await choose('vinyl');
        }

        // 200 % text.
        await setView(null, 2);
        await live(300);
        note(
          '$prefix 200 %: thumb rect ${probe.rect} size=${probe.thumb?.size}',
        );
        await player.play();
        await live(500);
        await shot('$prefix-200');
        final s200 = await sampleFor('$prefix-200', probe, 600, stepMs: 150);
        check(
          s200.map((s) => s.frame).toSet().length >= 2,
          '$prefix: thumb does not spin at 200 % text',
        );
        await player.pause();
        await setView(null, 1);
        drainErrors('$prefix np');
      }

      // ---- settings ------------------------------------------------------------
      Finder pageScrollable() {
        Element? best;
        var bestWidth = -1.0;
        for (final e in find.byType(Scrollable).evaluate()) {
          final w = (e.renderObject! as RenderBox).size.width;
          if (w > bestWidth) {
            bestWidth = w;
            best = e;
          }
        }
        return find.byWidget(best!.widget);
      }

      Future<void> reveal(Finder finder) async {
        final scrollable = pageScrollable();
        if (finder.evaluate().isEmpty) {
          await tester.drag(scrollable, const Offset(0, 4000));
          await settle();
          if (finder.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              finder,
              300,
              scrollable: scrollable,
              maxScrolls: 80,
            );
          }
        }
        await tester.ensureVisible(finder.first);
        await settle();
      }

      Future<void> tapC(Finder finder) async {
        final target = finder.first;
        Scrollable.ensureVisible(
          tester.element(target),
          alignment: 0.5,
          duration: Duration.zero,
        );
        await tester.pump();
        await tester.tap(target);
        await tester.pump();
      }

      Future<void> openPage() async {
        router.go('/library/songs');
        await settle();
        router.go(SettingsPaths.seekBar);
        await settle();
        await app.pumpUntil(
          () => find.byType(KSeekStyleCard).evaluate().isNotEmpty,
          what: 'the style cards',
        );
        await settle();
        drainErrors('open page');
      }

      Finder cardTitled(String title) => find.descendant(
        of: find.byType(SeekBarPluginGroup),
        matching: find.byWidgetPredicate(
          (w) => w is KSeekStyleCard && w.title == title,
        ),
      );

      Future<void> settingsStates(String prefix) async {
        final t = l10n();
        await choose('vinyl');
        await openPage();
        await shot('$prefix-settings-vinyl');

        // Xem trước card with the spinning thumb.
        final preview = _Probe(tester, find.byType(SeekPreviewCard));
        note(
          '$prefix preview: overlay present=${preview.present} thumb='
          '${preview.thumb.runtimeType}',
        );
        if (preview.present && preview.thumb is KLottieThumb) {
          await player.pause();
          await live(300);
          final ps = await sampleFor(
            '$prefix-preview',
            preview,
            1200,
            stepMs: 300,
          );
          note(
            '$prefix preview frames: '
            '${ps.map((s) => s.frame).toSet().length} distinct',
          );
        } else {
          finding('$prefix: Xem trước shows no Lottie thumb (not required)');
        }

        // The Con trỏ row of the vinyl sheet.
        await reveal(cardTitled(nameOf('vinyl')));
        await tapC(cardTitled(nameOf('vinyl')));
        await app.pumpUntil(
          () => find.byType(SeekBarPluginSheet).evaluate().isNotEmpty,
          what: 'the vinyl sheet',
        );
        await settle();
        final row = find.byWidgetPredicate(
          (w) => w is KSegmentedRow && w.title == t.settingsSeekBarRowThumb,
        );
        if (row.evaluate().isEmpty) {
          try {
            await tester.scrollUntilVisible(
              row,
              200,
              scrollable: find
                  .descendant(
                    of: find.byType(KCustomiseSheetFrame),
                    matching: find.byType(Scrollable),
                  )
                  .first,
              maxScrolls: 30,
            );
          } on Object catch (e) {
            note('$prefix: Con trỏ row not found by scrolling: $e');
          }
        }
        check(row.evaluate().isNotEmpty, '$prefix: sheet has no Con trỏ row');
        if (row.evaluate().isNotEmpty) {
          final locked = (tester.widget(row.first) as KSegmentedRow).locked;
          note(
            '$prefix Con trỏ row: locked label="${locked?.label}" '
            'reason="${locked?.reason}"',
          );
          check(
            locked?.label == t.settingsSeekBarLockedLottie &&
                locked?.reason == t.settingsSeekBarLockedLottieReason,
            '$prefix: Con trỏ locked as ${locked?.label}',
          );
        }
        check(
          find.text(t.settingsSeekBarLockedLottie).evaluate().isNotEmpty,
          '$prefix: "${t.settingsSeekBarLockedLottie}" not on screen',
        );
        note(
          '$prefix reason text visible: '
          '${find.text(t.settingsSeekBarLockedLottieReason).evaluate().isNotEmpty}',
        );
        await shot('$prefix-sheet-vinyl');
        final close = find.byWidgetPredicate(
          (w) =>
              w is KIconButton && w.tooltip == t.settingsSeekBarCustomiseClose,
        );
        await tapC(close.last);
        await app.pumpUntil(
          () => find.byType(SeekBarPluginSheet).evaluate().isEmpty,
          what: 'the sheet to close',
        );
        await settle();

        // Neon has own colours; the Màu section shows no notice for it.
        if (ids.containsKey('neon') && addedHere.contains(ids['neon'])) {
          final neon = nameOf('neon');
          await choose('neon');
          await openPage();
          await shot('$prefix-colour-neon-no-notice');

          // Xem trước notice: Neon unreadable.
          final row = await (db.select(
            db.plugins,
          )..where((x) => x.installId.equals(ids['neon']!))).getSingle();
          damagedId = ids['neon'];
          goodManifest = row.manifestJson;
          goodAt = row.updatedAt;
          await (db.update(
            db.plugins,
          )..where((x) => x.installId.equals(ids['neon']!))).write(
            PluginsCompanion(
              manifestJson: const Value('{ not json'),
              updatedAt: Value(row.updatedAt + 1),
            ),
          );
          await app.pumpUntil(
            () =>
                container.read(resolvedSeekStyleProvider).unreadableMain !=
                null,
            what: 'the resolver to report Neon as unreadable',
            timeout: const Duration(seconds: 20),
          );
          await openPage();
          final pos = tester.state<ScrollableState>(pageScrollable()).position;
          pos.jumpTo(pos.minScrollExtent);
          await settle();
          final un = find.byWidgetPredicate(
            (w) => w is KInlineNotice && w.emphasis == neon,
          );
          check(un.evaluate().isNotEmpty, '$prefix: Xem trước notice missing');
          if (un.evaluate().isNotEmpty) {
            final bold = _boldName(tester, un.first, neon);
            note(
              '$prefix Xem trước notice: bold=$bold message='
              '"${tester.widget<KInlineNotice>(un.first).message}"',
            );
            check(bold, '$prefix: Xem trước notice name is not bold');
          }
          await shot('$prefix-preview-notice-unreadable');
          await (db.update(
            db.plugins,
          )..where((x) => x.installId.equals(ids['neon']!))).write(
            PluginsCompanion(
              manifestJson: Value(row.manifestJson),
              updatedAt: Value(row.updatedAt + 2),
            ),
          );
          damagedId = null;
          await app.pumpUntil(
            () =>
                container.read(resolvedSeekStyleProvider).unreadableMain ==
                null,
            what: 'Neon to be readable again',
            timeout: const Duration(seconds: 20),
          );
          await choose('vinyl');
        }

        // 200 % on the page.
        await setView(null, 2);
        await openPage();
        await shot('$prefix-settings-200');
        await setView(null, 1);
        drainErrors('$prefix settings');
      }

      // ---- NP on the shells ------------------------------------------------------
      Future<void> openDesktopNp() async {
        router.go('/library/songs');
        await settle();
        container.read(nowPlayingPanelProvider.notifier).open();
        await app.pumpUntil(
          () => find.byType(DesktopNowPlaying).evaluate().isNotEmpty,
          what: 'the desktop Now Playing panel',
        );
        await settle();
      }

      Future<void> openMobileNp() async {
        router.go('/library/songs');
        await settle();
        await playTrack();
        final mini = find.byType(MiniPlayer).hitTestable();
        await app.pumpUntil(
          () => mini.evaluate().isNotEmpty,
          what: 'the mini player',
        );
        await tester.tap(mini.first);
        await app.pumpUntil(
          () => find.byType(MobileNowPlaying).evaluate().isNotEmpty,
          what: 'the mobile Now Playing page',
        );
        await settle();
      }

      await playTrack();
      if (!Platform.isAndroid) {
        shell = 'desktop';
        await openDesktopNp();
        await npStates('np', find.byType(DesktopNowPlaying));
        container.read(nowPlayingPanelProvider.notifier).close();
        await settle();
        await settingsStates('desk');
        shell = 'mobile412';
        await setView(const Size(412, 915), 1);
        await openMobileNp();
        await npStates('np', find.byType(MobileNowPlaying));
        await settingsStates('mob');
      } else {
        shell = 'phone';
        await openMobileNp();
        await npStates('np', find.byType(MobileNowPlaying));
        await settingsStates('mob');
      }
      finding(
        'cover theme: this build has no cover-driven theme (no code derives a '
        'ColorScheme from the cover), so dark, light and the page Màu are the '
        'colour cases checked',
      );

      // ---- parse time of the largest allowed file ------------------------------
      var lo = 1;
      var hi = 200;
      while (lo < hi) {
        final mid = (lo + hi + 1) ~/ 2;
        if (checkLottie(_bigLottie(mid), recolor: const ['label']) == null) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      final big = _bigLottie(lo);
      final over = _bigLottie(lo + 1);
      note(
        'largest allowed file: $lo groups x 20 layers, ${big.length} bytes '
        '(limit $maxSeekbarJsonBytes); next size: ${over.length} bytes refused '
        'with "${checkLottie(over, recolor: const ['label'])}"',
      );
      check(
        checkLottie(big, recolor: const ['label']) == null,
        'the generated largest file is refused',
      );
      Future<List<int>> parseTimes(String tag, Uint8List bytes) async {
        final ms = <int>[];
        for (var i = 0; i < 7; i++) {
          final sw = Stopwatch()..start();
          final thumb = await tester.runAsync(() => KLottieThumb.decode(bytes));
          sw.stop();
          check(thumb != null, '$tag: decode returned null');
          ms.add(sw.elapsedMilliseconds);
        }
        final sorted = [...ms]..sort();
        note(
          'parse $tag (${bytes.length} bytes): runs ${ms.join(', ')} ms; '
          'first=${ms.first} median=${sorted[sorted.length ~/ 2]} '
          'max=${sorted.last}',
        );
        return ms;
      }

      final vinylPath = '$zipDir/vinyl.zip';
      var vinylJson = <int>[];
      try {
        if (File(vinylPath).existsSync()) {
          vinylJson = _vinylFromZip(vinylPath);
        }
      } on Object catch (e) {
        finding('vinyl json not read from its zip: $e');
      }
      if (vinylJson.isNotEmpty) {
        await parseTimes('vinyl', Uint8List.fromList(vinylJson));
      }
      final bigMs = await parseTimes('largest-allowed', big);
      final bigSorted = [...bigMs]..sort();
      check(
        bigSorted[bigSorted.length ~/ 2] < 50,
        'parse of the largest allowed file: median '
        '${bigSorted[bigSorted.length ~/ 2]} ms (limit 50)',
      );

      // Draw cost of that file: 20 shape layers, 60 frames recorded.
      final decoded = await tester.runAsync(() => KLottieThumb.decode(big));
      if (decoded != null) {
        final thumb = decoded.configured(size: const Size(30, 30));
        final us = <int>[];
        for (var i = 0; i < 90; i++) {
          final sw = Stopwatch()..start();
          final rec = ui.PictureRecorder();
          thumb.paint(
            Canvas(rec),
            const Rect.fromLTWH(0, 0, 30, 30),
            time: i / 30,
            playing: true,
            motion: true,
          );
          rec.endRecording().dispose();
          sw.stop();
          us.add(sw.elapsedMicroseconds);
        }
        final s = [...us]..sort();
        note(
          'draw record cost, largest-allowed: p50 '
          '${(s[s.length ~/ 2] / 1000).toStringAsFixed(2)} ms p90 '
          '${(s[(s.length * .9).floor()] / 1000).toStringAsFixed(2)} ms max '
          '${(s.last / 1000).toStringAsFixed(2)} ms (recording only, no raster)',
        );
      }

      // Frame timings of the real vinyl while playing on NP.
      await choose('vinyl');
      await setView(Platform.isAndroid ? null : const Size(412, 915), 1);
      await openMobileNp();
      await player.play();
      final timings = <FrameTiming>[];
      void onT(List<FrameTiming> t) => timings.addAll(t);
      SchedulerBinding.instance.addTimingsCallback(onT);
      await Future<void>.delayed(const Duration(seconds: 8));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      SchedulerBinding.instance.removeTimingsCallback(onT);
      double pct(List<double> v, double q) {
        if (v.isEmpty) return double.nan;
        final s = [...v]..sort();
        return s[math.min(s.length - 1, (q * s.length).floor())];
      }

      double ms(Duration d) => d.inMicroseconds / 1000;
      final build = [for (final t in timings) ms(t.buildDuration)];
      final raster = [for (final t in timings) ms(t.rasterDuration)];
      note(
        'perf vinyl 8 s (debug build): ${timings.length} frames, build '
        'p50/p90/p99 ${pct(build, .5).toStringAsFixed(1)}/'
        '${pct(build, .9).toStringAsFixed(1)}/${pct(build, .99).toStringAsFixed(1)}'
        ' ms, raster ${pct(raster, .5).toStringAsFixed(1)}/'
        '${pct(raster, .9).toStringAsFixed(1)}/${pct(raster, .99).toStringAsFixed(1)} ms',
      );
      await player.pause();
    } finally {
      if (Platform.isAndroid) {
        await SystemChrome.setPreferredOrientations(const []);
      }
      await restore();
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 30)));
}

/// The `assets/vinyl.json` bytes of the vinyl sample zip.
Uint8List _vinylFromZip(String path) {
  final bytes = File(path).readAsBytesSync();
  // A stored/deflated zip entry is read with dart:io's ZLibDecoder: find the
  // local header of the Lottie file and inflate it.
  const sig = [0x50, 0x4b, 0x03, 0x04];
  var i = 0;
  while (i + 30 < bytes.length) {
    if (bytes[i] == sig[0] &&
        bytes[i + 1] == sig[1] &&
        bytes[i + 2] == sig[2] &&
        bytes[i + 3] == sig[3]) {
      final view = ByteData.sublistView(bytes);
      final method = view.getUint16(i + 8, Endian.little);
      final csize = view.getUint32(i + 18, Endian.little);
      final nlen = view.getUint16(i + 26, Endian.little);
      final xlen = view.getUint16(i + 28, Endian.little);
      final name = utf8.decode(bytes.sublist(i + 30, i + 30 + nlen));
      final start = i + 30 + nlen + xlen;
      if (name.endsWith('.json') && name.startsWith('assets/')) {
        final data = bytes.sublist(start, start + csize);
        return method == 0
            ? Uint8List.fromList(data)
            : Uint8List.fromList(ZLibDecoder(raw: true).convert(data));
      }
      i = start + csize;
    } else {
      i++;
    }
  }
  return Uint8List(0);
}
