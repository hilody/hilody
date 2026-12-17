import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/rendering.dart' show OffsetLayer, RenderParagraph;
import 'package:flutter/services.dart' show DeviceOrientation, SystemChrome;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/plugin_style_origin.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/plugins/common/seekbar_preview_block.dart';
import 'package:hilody/src/screens/plugins/install/package_flow.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/screens/plugins/store/store_page.dart';
import 'package:hilody/src/screens/plugins/store/store_row.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_all_plugins_sheet.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_plugin_group.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_plugin_sheet.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_style_labels.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show AlertDialog, MaterialLocalizations, Scaffold;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/harness.dart';

const _p = 'C2B-CHECK';

/// Samples used here (zips from `$SEEKPLUG_ZIPS`, Android: the app's external
/// `seekzips/`). `longa` / `longb` are Neon copies with a very long name.
/// Names sort as the app sorts them (name, then id); the last two end up
/// after the six cards the page shows.
const _many = [
  'neon',
  'firefly',
  'fish',
  'snail',
  'runner',
  'ghost',
  'flame',
  'matrix',
  'longa',
  'longb',
];

/// Reads the next queued package from a plain path; stands in for the system
/// file dialog, which the test never opens.
class _QueuePicker implements DocumentPicker {
  String? next;

  @override
  DocumentExport? get exportDocument => null;

  @override
  Future<PickedDocument?> openDocument(DocumentFilter filter) async {
    final path = next;
    if (path == null) return null;
    return PickedDocument(
      name: path.split('/').last,
      handle: path,
      localPath: path,
    );
  }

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

/// Self-check of PR C2b: plugin seek styles in Cài đặt › Giao diện › Thanh tua
/// and the plugin screens (store rows, plugin page, install screen, remove).
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_plugin_settings_selfcheck_test.dart
/// SEEKPLUG_ZIPS=<dir> SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
/// Screens: `$SHOT_DIR/c2b-<platform>-<shell>-<state>.png` (Android: the app's
/// external files dir, `c2b-shots/`). Log prefix `C2B-CHECK`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('plugin seek styles in settings and plugin screens', (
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
    });
    final picker = _QueuePicker();
    final app = await startHilody(
      tester,
      overrides: [documentPickerProvider.overrideWithValue(picker)],
    );
    final container = app.container;
    final router = container.read(routerProvider);
    final sub1 = container.listen(resolvedSeekStyleProvider, (_, _) {});
    final sub2 = container.listen(installedSeekStylesProvider, (_, _) {});
    addTearDown(() {
      sub1.close();
      sub2.close();
    });

    final style0 = container.read(seekStyleChoiceProvider);
    final fallback0 = container.read(seekFallbackChoiceProvider);
    final tuning0 = container.read(seekStyleTuningProvider);
    final textScale0 = container.read(appTextScaleProvider);
    final liveRows = await container.read(pluginRowsProvider).live();
    final existing = {for (final row in liveRows) row.installId};
    final others = {
      for (final row in liveRows)
        if (row.pluginKind == PluginKind.seekbar) row.installId,
    };
    debugPrint(
      '$_p before: style=${style0.wire} fallback=${fallback0.wire} '
      'tuning=${tuning0.toJson()} text=$textScale0 seekPlugins=$others '
      'view=${tester.view.physicalSize} dpr=${tester.view.devicePixelRatio}',
    );

    String zipDir = Platform.environment['SEEKPLUG_ZIPS'] ?? '';
    if (Platform.isAndroid) {
      final base = await tester.runAsync(getExternalStorageDirectory);
      zipDir = '${base!.path}/seekzips';
    }
    debugPrint('$_p zips from $zipDir');
    await _ensureCleanProfile(container, existing, zipDir, _many);

    final problems = <String>[];
    void check(bool ok, String what) {
      if (!ok) {
        problems.add(what);
        debugPrint('$_p PROBLEM $what');
      }
    }

    void finding(String what) => debugPrint('$_p FINDING $what');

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

    // ---- shots ------------------------------------------------------------
    final shotRoot = Platform.environment['SHOT_DIR'];
    OffsetLayer layer() =>
        tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    var shell = 'desktop';
    Future<void> shot(String state) async {
      final name = 'c2b-$platform-$shell-$state';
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
          dir = Directory('${base!.path}/c2b-shots')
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

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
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

    /// The page's own vertical scrollable: the widest one (on desktop the
    /// sidebar list comes first in the tree and is narrow).
    Finder pageScrollable() {
      final all = find.byType(Scrollable).evaluate().toList();
      Element? best;
      var bestWidth = -1.0;
      for (final e in all) {
        final w = (e.renderObject! as RenderBox).size.width;
        if (w > bestWidth) {
          bestWidth = w;
          best = e;
        }
      }
      return find.byWidget(best!.widget);
    }

    Future<void> reveal(Finder finder, {Finder? within}) async {
      final scrollable = within == null
          ? pageScrollable()
          : find
                .descendant(of: within, matching: find.byType(Scrollable))
                .first;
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

    Future<void> until(bool Function() cond, String what, {int secs = 20}) =>
        app.pumpUntil(
          () => cond(),
          what: what,
          timeout: Duration(seconds: secs),
        );

    /// Like [until], but a timeout is a recorded problem, not the end of the
    /// run: the caller skips what depends on it.
    Future<bool> soft(
      bool Function() cond,
      String what, {
      int secs = 20,
    }) async {
      try {
        await until(cond, what, secs: secs);
        return true;
      } on TestFailure catch (e) {
        check(false, '${e.message}');
        return false;
      }
    }

    Future<void> setScale(double scale) async {
      final big = scale > 1.5;
      tester.platformDispatcher.textScaleFactorTestValue = big ? 1.4 : scale;
      await container
          .read(appTextScaleProvider.notifier)
          .set(big ? 150 : textScale0);
      await settle();
      final nav = find.byType(Navigator).first;
      await until(() {
        final px = MediaQuery.textScalerOf(tester.element(nav)).scale(14);
        return big ? px >= 27.9 : px <= 14 * 1.5 + 0.1;
      }, 'the text scaler to reach ${big ? '200 %' : 'the base scale'}');
      await settle();
    }

    // ---- install helpers ---------------------------------------------------
    final db = container.read(appDatabaseProvider);
    final ids = <String, String>{}; // slug -> install id (this run's)
    final addedHere = <String>{};

    Future<void> installSlug(String slug) async {
      final path = '$zipDir/$slug.zip';
      if (!File(path).existsSync()) {
        final msg =
            'missing zip $slug in $zipDir (expected seekzips/<slug>.zip)';
        check(false, msg);
        fail(msg);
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
          fail(problems.join('\n'));
      }
      if (existing.contains(held.installId)) {
        heldService.discard(held.token);
        fail(_profileConflictMessage([held.installId]));
      }
      final result = await container
          .read(installOpsProvider)
          .install(held.token);
      switch (result) {
        case Installed():
          ids[slug] = held.installId;
          addedHere.add(held.installId);
        case InstallRefused(:final failure):
          debugPrint('$_p install $slug: refused ${failure.name}');
          check(false, 'install $slug: refused ${failure.name}');
          fail(problems.join('\n'));
        default:
          check(false, 'install $slug: $result');
          fail(problems.join('\n'));
      }
    }

    List<InstalledSeekStyle> list() =>
        container.read(installedSeekStylesProvider).value?.list ?? const [];

    Future<void> waitCount(int n) => until(
      () => list().length == n,
      'the plugin list to show $n (has ${list().length})',
      secs: 60,
    );

    Future<void> removeAllHere() async {
      for (final id in addedHere.toList()) {
        final r = await container.read(installOpsProvider).remove(id);
        debugPrint('$_p cleanup: remove $id -> ${r.name}');
        addedHere.remove(id);
      }
      ids.clear();
    }

    String nameOf(String slug) =>
        container
            .read(installedSeekStylesProvider)
            .value
            ?.byId[ids[slug]]
            ?.name ??
        slug;

    Future<void> setChoice(SeekStyleChoice c) async {
      await container.read(seekStyleChoiceProvider.notifier).set(c);
      await settle();
    }

    Future<void> setStar(SeekFallbackChoice c) async {
      await container.read(seekFallbackChoiceProvider.notifier).set(c);
      await settle();
    }

    Future<void> resetSettings() async {
      await container.read(seekStyleTuningProvider.notifier).set(tuning0);
      await setStar(fallback0);
      await setChoice(style0);
    }

    String shownId() {
      final s = container.read(resolvedSeekStyleProvider).shownMain;
      return s is DrawnPlugin ? s.plugin.installId : 'builtin';
    }

    // ---- page helpers -------------------------------------------------------
    Future<void> openPage() async {
      router.go('/library/songs');
      await settle();
      router.go(SettingsPaths.seekBar);
      await settle();
      await until(
        () => find.byType(KSeekStyleCard).evaluate().isNotEmpty,
        'the style cards',
      );
      await settle();
      drainErrors('open page');
    }

    Finder group() => find.byType(SeekBarPluginGroup);
    Finder pluginCards() =>
        find.descendant(of: group(), matching: find.byType(KSeekStyleCard));
    Finder cardTitled(String title, {Finder? within}) {
      final all = find.byWidgetPredicate(
        (w) => w is KSeekStyleCard && w.title == title,
      );
      return within == null ? all : find.descendant(of: within, matching: all);
    }

    Finder frame() => find.byType(KCustomiseSheetFrame);
    Future<void> closeSheet() async {
      final close = find.byWidgetPredicate(
        (w) =>
            w is KIconButton &&
            w.tooltip == l10n().settingsSeekBarCustomiseClose,
      );
      // Two sheets can be open (all plugins, then one plugin): the top one is
      // the last in the tree.
      final before = close.evaluate().length;
      await tapC(close.last);
      await until(
        () => close.evaluate().length == before - 1,
        'the sheet to close',
      );
      await settle();
    }

    Future<void> openPluginSheet(String slug) async {
      await setChoice(PluginSeekStyle(ids[slug]!));
      await until(() => shownId() == ids[slug], 'the skin of $slug to show');
      await reveal(group());
      await tapC(cardTitled(nameOf(slug), within: group()));
      await until(
        () => find.byType(SeekBarPluginSheet).evaluate().isNotEmpty,
        'the sheet of $slug',
      );
      await settle();
      drainErrors('sheet $slug');
    }

    Future<void> scrollSheet(double dy) async {
      final s = find
          .descendant(of: frame(), matching: find.byType(Scrollable))
          .first;
      await tester.drag(s, Offset(0, dy));
      await settle();
    }

    bool oneLine(Finder text) {
      final el = text.evaluate().first;
      final box = el.renderObject! as RenderParagraph;
      return box.size.height < 40;
    }

    bool ellipsised(Finder text) {
      final box = text.evaluate().first.renderObject! as RenderParagraph;
      return box.didExceedMaxLines;
    }

    // ---- the scenario, once per shell ---------------------------------------
    Future<void> scenario() async {
      final t = l10n();
      debugPrint('$_p ==== scenario $shell ${tester.view.physicalSize} ====');

      // -- 0 plugins -----------------------------------------------------
      if (others.isEmpty) {
        await openPage();
        await reveal(group());
        check(
          find.text(t.settingsSeekBarPluginEmpty).evaluate().isNotEmpty,
          '0 plugins: empty text missing',
        );
        check(
          find.text(t.settingsSeekBarOpenStore).evaluate().isNotEmpty,
          '0 plugins: "Mở Kho plugin" button missing',
        );
        check(pluginCards().evaluate().isEmpty, '0 plugins: cards shown');
        await shot('0-empty');
        await tapC(find.text(t.settingsSeekBarOpenStore));
        await settle();
        // `push` does not change the router's URI: look at the page itself.
        final store = find.byType(StorePage);
        debugPrint(
          '$_p empty state button: store page shown=${store.evaluate().isNotEmpty}'
          ' kind=${store.evaluate().isEmpty ? null : tester.widget<StorePage>(store).kind}',
        );
        check(
          store.evaluate().isNotEmpty &&
              tester.widget<StorePage>(store).kind == 'seekbar',
          '0 plugins: "Mở Kho plugin" did not open the store on kind=seekbar',
        );
        await shot('0-store-seekbar');
      } else {
        finding(
          '0 plugins state skipped: other seek bar plugins exist $others',
        );
      }

      // -- 1 plugin ---------------------------------------------------------
      await installSlug('neon');
      await waitCount(others.length + 1);
      await openPage();
      await reveal(group());
      check(
        pluginCards().evaluate().length == list().length,
        '1 plugin: ${pluginCards().evaluate().length} cards for '
        '${list().length} plugins',
      );
      check(
        find.text(t.settingsSeekBarGroupPlugin).evaluate().isNotEmpty,
        'the group label "Từ plugin" is missing',
      );
      check(
        find.text(t.settingsSeekBarGroupBuiltin).evaluate().isNotEmpty,
        'the group label "Có sẵn" is missing',
      );
      check(
        find.textContaining(t.settingsSeekBarAllPlugins(2)).evaluate().isEmpty,
        '1 plugin: the all-plugins row shows',
      );
      await shot('1-one-plugin');
      // Choose it.
      await tapC(cardTitled(nameOf('neon'), within: group()));
      await until(() => shownId() == ids['neon'], 'Neon to become the style');
      check(
        container.read(seekStyleChoiceProvider) ==
            PluginSeekStyle(ids['neon']!),
        'choose Neon: stored ${container.read(seekStyleChoiceProvider).wire}',
      );
      await settle();
      await shot('1-neon-chosen');

      // -- no Màu notice on the page for a plugin with own colours ----------
      final neon = nameOf('neon');
      check(
        find.textContaining('màu riêng của plugin').evaluate().isEmpty &&
            find.textContaining('màu dưới đây thay cho').evaluate().isEmpty,
        'page shows a Màu notice for Neon',
      );
      var spec = list().firstWhere((p) => p.installId == ids['neon']).spec!;
      var origin = pluginOrigin(spec);
      await shot('page-neon-no-notice');

      // -- plugin sheet: Neon ---------------------------------------------------
      await openPluginSheet('neon');
      check(
        find.text(t.settingsSeekBarSheetColourRow).evaluate().isNotEmpty,
        'sheet Neon: Màu row missing',
      );
      check(
        find.text(t.settingsSeekBarColourOwn).evaluate().isNotEmpty &&
            find.text(t.settingsSeekBarColourMine).evaluate().isNotEmpty,
        'sheet Neon: Của plugin | Màu của tôi segments missing',
      );
      await shot('sheet-neon-own');
      await tapC(find.text(t.settingsSeekBarColourMine));
      await settle();
      check(
        origin.usesMyColour(
          container.read(seekStyleTuningProvider),
          ids['neon']!,
        ),
        'sheet Neon: Màu của tôi did not write colour',
      );
      Finder headerReset() => find.byWidgetPredicate(
        (w) =>
            w is KIconButton &&
            w.tooltip == t.settingsSeekBarResetPluginTooltip(neon),
        description: 'header reset',
      );
      check(
        find.text('Về gốc plugin').evaluate().isEmpty,
        'sheet Neon: a text reset is still there',
      );
      check(
        tester.widget<KIconButton>(headerReset()).onPressed != null,
        'sheet Neon: header ↺ dim while colour is mine',
      );
      await shot('sheet-neon-mine');
      // "Của plugin" drops the colour by itself; the header ↺ dims again.
      await tapC(find.text(t.settingsSeekBarColourOwn));
      await settle();
      check(
        !origin.usesMyColour(
          container.read(seekStyleTuningProvider),
          ids['neon']!,
        ),
        'sheet Neon: "Của plugin" did not drop colour',
      );
      check(
        tester.widget<KIconButton>(headerReset()).onPressed == null,
        'sheet Neon: header ↺ lit at the origin',
      );
      // Change something so the header ↺ is live, then reset.
      await container
          .read(seekStyleTuningProvider.notifier)
          .update((x) => origin.withValue(x, ids['neon']!, 'colour', 'mine'));
      await settle();
      await scrollSheet(-3000);
      await shot('sheet-neon-bottom');
      await tapC(headerReset());
      await settle();
      check(
        find.text(t.settingsSeekBarResetPluginDone(neon)).evaluate().isNotEmpty,
        'sheet Neon: reset toast missing',
      );
      check(
        origin
            .changedKeys(container.read(seekStyleTuningProvider), ids['neon']!)
            .isEmpty,
        'sheet Neon: reset left changes',
      );
      await shot('sheet-neon-reset-toast');
      await closeSheet();

      // -- many plugins ---------------------------------------------------
      for (final s in _many.skip(1)) {
        await installSlug(s);
      }
      await waitCount(others.length + ids.length);
      final all = list();
      debugPrint('$_p plugins: ${all.map((p) => p.name).toList()}');
      await setChoice(PluginSeekStyle(ids['neon']!));
      await openPage();
      await reveal(group());
      final want = all.length > seekPluginCardCap
          ? seekPluginCardCap
          : all.length;
      check(
        pluginCards().evaluate().length == want,
        '${all.length} plugins: ${pluginCards().evaluate().length} cards, '
        'expected $want',
      );
      final allRow = find.text(t.settingsSeekBarAllPlugins(all.length));
      check(
        all.length <= seekPluginCardCap || allRow.evaluate().isNotEmpty,
        'all-plugins row "Tất cả kiểu từ plugin (${all.length}) ›" missing',
      );
      await shot('many-page');
      // Pinning: the last by name is not among the cards; choosing it from the
      // sheet moves it to the front of the group.
      final last = all.last;
      final hidden = cardTitled(last.name, within: group()).evaluate().isEmpty;
      check(hidden, 'the last plugin is already a card (nothing to pin)');
      await tapC(allRow);
      await until(
        () => find.byType(SeekBarAllPluginsSheet).evaluate().isNotEmpty,
        'the all-plugins sheet',
      );
      await settle();
      check(
        find
            .text(t.settingsSeekBarAllPluginsTitle(all.length))
            .evaluate()
            .isNotEmpty,
        'all-plugins sheet title missing',
      );
      check(
        find.text(t.settingsSeekBarAllPluginsCaption).evaluate().isNotEmpty,
        'all-plugins sheet caption missing',
      );
      await shot('all-sheet-top');
      final sheet = find.byType(SeekBarAllPluginsSheet);
      final lastCard = cardTitled(last.name, within: sheet);
      await reveal(lastCard, within: sheet);
      await shot('all-sheet-bottom');
      await tapC(lastCard);
      await until(
        () => shownId() == last.installId,
        'the last plugin to be used from the sheet',
      );
      check(
        find.byType(SeekBarAllPluginsSheet).evaluate().isNotEmpty,
        'all-plugins sheet closed after one tap (should stay open)',
      );
      await tapC(lastCard); // again: its own sheet
      await until(
        () => find.byType(SeekBarPluginSheet).evaluate().isNotEmpty,
        'the plugin sheet from the all-plugins sheet',
      );
      await settle();
      await shot('all-sheet-then-plugin-sheet');
      await closeSheet(); // plugin sheet
      if (find.byType(SeekBarAllPluginsSheet).evaluate().isNotEmpty) {
        await closeSheet();
      }
      await reveal(group());
      final first = tester.widget<KSeekStyleCard>(pluginCards().first);
      check(
        first.title == last.name,
        'pinning: first card is "${first.title}", expected "${last.name}"',
      );
      await shot('many-pinned');

      // -- locked rows / role-only colour ---------------------------------------
      await openPluginSheet('snail');
      await shot('sheet-snail-top');
      for (final s in [
        t.settingsSeekBarLockedImage,
        t.settingsSeekBarLockedImageReason,
      ]) {
        debugPrint(
          '$_p snail sheet has "$s": ${find.text(s).evaluate().isNotEmpty}',
        );
      }
      check(
        find.text(t.settingsSeekBarLockedImage).evaluate().isNotEmpty ||
            find.text(t.settingsSeekBarLockedOff).evaluate().isNotEmpty,
        'sheet Snail: no locked row value chip',
      );
      await scrollSheet(-3000);
      await shot('sheet-snail-bottom');
      await closeSheet();
      await openPluginSheet('runner');
      check(
        find.text(t.settingsSeekBarColourRoleOnly).evaluate().isNotEmpty,
        'sheet Runner: role-only colour sentence missing',
      );
      await shot('sheet-runner-roleonly');
      await closeSheet();
      await reveal(group());
      // ★ switch for a flat plugin.
      await openPluginSheet('ghost');
      await scrollSheet(-3000);
      check(
        find.text(t.settingsSeekBarFallbackSwitch).evaluate().isNotEmpty,
        'sheet Ghost (flat base): ★ switch missing',
      );
      await shot('sheet-ghost-star-switch');
      await closeSheet();

      // -- unreadable chosen --------------------------------------------------
      final neonId = ids['neon']!;
      expect(
        addedHere.contains(neonId),
        isTrue,
        reason: 'refusing to corrupt pre-existing plugin $neonId',
      );
      final row = await (db.select(
        db.plugins,
      )..where((x) => x.installId.equals(neonId))).getSingle();
      final good = row.manifestJson;
      final goodAt = row.updatedAt;
      var broken = false;
      try {
        await setChoice(PluginSeekStyle(neonId));
        await until(() => shownId() == neonId, 'Neon shown');
        await (db.update(
          db.plugins,
        )..where((x) => x.installId.equals(neonId))).write(
          PluginsCompanion(
            manifestJson: const Value('{ not json'),
            updatedAt: Value(goodAt + 1),
          ),
        );
        broken = true;
        await until(
          () =>
              container.read(resolvedSeekStyleProvider).unreadableMain != null,
          'the resolver to report Neon as unreadable',
        );
        await openPage();
        await reveal(cardTitled(nameOf('neon'), within: group()));
        final unreadableCard = tester.widget<KSeekStyleCard>(
          cardTitled(nameOf('neon'), within: group()),
        );
        check(unreadableCard.unreadable, 'unreadable Neon card is not marked');
        check(
          unreadableCard.caption == t.settingsSeekBarUnreadableWaiting,
          'unreadable chosen caption: "${unreadableCard.caption}"',
        );
        check(
          container.read(seekStyleChoiceProvider) == PluginSeekStyle(neonId),
          'unreadable: stored choice changed',
        );
        await shot('unreadable-chosen-group');
        // Xem trước notice (top of the page).
        final pos = tester.state<ScrollableState>(pageScrollable()).position;
        pos.jumpTo(pos.minScrollExtent);
        await settle();
        check(
          find
              .textContaining(
                t
                    .settingsSeekBarNoticeUnreadable(nameOf('neon'))
                    .split(',')
                    .first,
              )
              .evaluate()
              .isNotEmpty,
          'unreadable: Xem trước notice missing',
        );
        await shot('unreadable-chosen-notice-top');
        // Its sheet.
        await reveal(cardTitled(nameOf('neon'), within: group()));
        await tapC(cardTitled(nameOf('neon'), within: group()));
        await until(
          () => find.byType(SeekBarPluginSheet).evaluate().isNotEmpty,
          'the unreadable plugin sheet',
        );
        await settle();
        check(
          find.text(t.settingsSeekBarUnreadableTitle).evaluate().isNotEmpty,
          'unreadable sheet: title notice missing',
        );
        check(
          find
              .text(t.settingsSeekBarUnreadableHeld(nameOf('neon')))
              .evaluate()
              .isNotEmpty,
          'unreadable sheet: held sentence missing',
        );
        await shot('unreadable-chosen-sheet');
        await closeSheet();
        // The stand-in Vạch card: a tap writes bars (no sheet).
        final bars = t.settingsSeekBarGroupBuiltin;
        debugPrint('$_p stand-in: tapping the Bars card (group "$bars")');
        final barsTitle = seekBarStyleTitle(t, SeekBarStyle.bars);
        await reveal(cardTitled(barsTitle));
        await tapC(cardTitled(barsTitle));
        await settle();
        check(
          container.read(seekStyleChoiceProvider) ==
              const BuiltinSeekStyle(SeekBarStyle.bars),
          'stand-in Vạch tap did not write bars (stored '
          '${container.read(seekStyleChoiceProvider).wire})',
        );
        check(
          find.byType(SeekBarPluginSheet).evaluate().isEmpty,
          'stand-in Vạch tap opened a sheet',
        );
        await shot('unreadable-standin-tapped');
      } finally {
        if (broken) {
          await (db.update(
            db.plugins,
          )..where((x) => x.installId.equals(neonId))).write(
            PluginsCompanion(
              manifestJson: Value(good),
              updatedAt: Value(goodAt + 2),
            ),
          );
          await until(
            () =>
                container.read(resolvedSeekStyleProvider).unreadableMain ==
                null,
            'Neon to be readable again',
          );
        }
      }

      // -- unreadable ★ + ★ picker ----------------------------------------------
      final runnerId = ids['runner']!;
      expect(
        addedHere.contains(runnerId),
        isTrue,
        reason: 'refusing to corrupt pre-existing plugin $runnerId',
      );
      final rrow = await (db.select(
        db.plugins,
      )..where((x) => x.installId.equals(runnerId))).getSingle();
      var brokenStar = false;
      try {
        await setChoice(const BuiltinSeekStyle(SeekBarStyle.bars));
        await setStar(PluginFallback(runnerId));
        await openPage();
        await reveal(find.text(t.settingsSeekBarFallbackRowTitle));
        await tapC(find.text(t.settingsSeekBarFallbackRowTitle));
        await until(
          () => find
              .text(t.settingsSeekBarFallbackPickerTitle)
              .evaluate()
              .isNotEmpty,
          'the ★ picker',
        );
        await settle();
        check(
          find
                  .textContaining(
                    t.settingsSeekBarFallbackPluginSub('').split('{').first,
                  )
                  .evaluate()
                  .isNotEmpty ||
              find.textContaining('Plugin').evaluate().isNotEmpty,
          '★ picker: plugin rows (Plugin · nền …) missing',
        );
        await shot('star-picker-plugins');
        await closeSheet();
        // Break the ★ plugin.
        await (db.update(
          db.plugins,
        )..where((x) => x.installId.equals(runnerId))).write(
          PluginsCompanion(
            manifestJson: const Value('{ not json'),
            updatedAt: Value(rrow.updatedAt + 1),
          ),
        );
        brokenStar = true;
        await until(
          () =>
              container.read(resolvedSeekStyleProvider).unreadableFallback !=
              null,
          'the resolver to report the ★ plugin as unreadable',
        );
        await openPage();
        await reveal(find.text(t.settingsSeekBarFallbackRowTitle));
        check(
          find.textContaining(nameOf('runner')).evaluate().isNotEmpty,
          'unreadable ★: row value does not name ${nameOf('runner')}',
        );
        await shot('star-unreadable-row');
        await tapC(find.text(t.settingsSeekBarFallbackRowTitle));
        await until(
          () => find
              .text(t.settingsSeekBarFallbackPickerTitle)
              .evaluate()
              .isNotEmpty,
          'the ★ picker (unreadable ★)',
        );
        await settle();
        await shot('star-picker-unreadable');
        // F3: the shown-selected Thanh phẳng row writes flat.
        final flatTitle = seekBarStyleTitle(t, SeekBarStyle.flat);
        final flatRow = find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text(flatTitle),
        );
        if (flatRow.evaluate().isEmpty) {
          check(false, '★ picker: no "$flatTitle" row');
        } else {
          await tester.tap(flatRow.first);
          await settle();
          check(
            container.read(seekFallbackChoiceProvider) ==
                const BuiltinFallback(SeekBarFallback.flat),
            '★ picker: tap on the stand-in Thanh phẳng wrote '
            '${container.read(seekFallbackChoiceProvider).wire}',
          );
        }
      } finally {
        if (brokenStar) {
          await (db.update(
            db.plugins,
          )..where((x) => x.installId.equals(runnerId))).write(
            PluginsCompanion(
              manifestJson: Value(rrow.manifestJson),
              updatedAt: Value(rrow.updatedAt + 2),
            ),
          );
          await until(
            () =>
                container.read(resolvedSeekStyleProvider).unreadableFallback ==
                null,
            'the ★ plugin to be readable again',
          );
        }
      }

      // -- remove from the sheet 🗑: cancel, then confirm (both held) --------------
      final ghostId = ids['ghost']!;
      expect(
        addedHere.contains(ghostId),
        isTrue,
        reason: 'refusing to remove pre-existing plugin $ghostId',
      );
      final ghost = nameOf('ghost');
      await setStar(PluginFallback(ghostId));
      await openPluginSheet('ghost');
      Future<void> openRemoveDialog() async {
        final trash = find.byWidgetPredicate(
          (w) => w is KIconButton && w.tooltip == t.settingsSeekBarRemovePlugin,
        );
        await tapC(trash);
        await until(
          () => find.text(t.pluginsRemoveTitle(ghost)).evaluate().isNotEmpty,
          'the remove dialog',
        );
        await settle();
      }

      await openRemoveDialog();
      check(
        find.text(t.pluginsRemovePackage).evaluate().isNotEmpty,
        'remove dialog: package line missing',
      );
      final dlg = find.byType(AlertDialog);
      check(
        find
                .descendant(of: dlg, matching: find.byType(KSwitchRow))
                .evaluate()
                .isEmpty &&
            find
                .descendant(of: dlg, matching: find.byType(KCheckMark))
                .evaluate()
                .isEmpty,
        'remove dialog has a "don\'t ask again" control',
      );
      check(
        find
            .text('${t.pluginsRemoveSeekBars} ${t.pluginsRemoveSeekStar}')
            .evaluate()
            .isNotEmpty,
        'remove dialog: "Thanh tua về Vạch. ★ về Thanh phẳng." line missing',
      );
      await shot('remove-dialog-both');
      // Cancel changes nothing.
      await tester.tap(
        find.text(
          MaterialLocalizations.of(tester.element(find.byType(AlertDialog)))
              .cancelButtonLabel,
        ),
      );
      await settle();
      check(
        list().any((p) => p.installId == ghostId) &&
            container.read(seekFallbackChoiceProvider) ==
                PluginFallback(ghostId),
        'remove cancel changed something',
      );
      check(
        find.byType(SeekBarPluginSheet).evaluate().isEmpty &&
            router.routeInformationProvider.value.uri.path ==
                SettingsPaths.seekBar,
        'sheet still open or page left after remove cancel',
      );
      await openPluginSheet('ghost');
      await openRemoveDialog();
      await tapC(find.text(t.pluginsRemoveConfirm));
      await until(
        () => !list().any((p) => p.installId == ghostId),
        'Ghost to be removed',
      );
      await settle();
      addedHere.remove(ghostId);
      final at = router.routeInformationProvider.value.uri.path;
      check(
        at == SettingsPaths.seekBar,
        'remove from the sheet left the page: now at $at',
      );
      check(
        find.byType(SeekBarPluginSheet).evaluate().isEmpty,
        'the sheet is still open after removing its plugin',
      );
      check(
        container.read(seekFallbackChoiceProvider) ==
            const BuiltinFallback(SeekBarFallback.flat),
        'remove: ★ not back to flat (${container.read(seekFallbackChoiceProvider).wire})',
      );
      check(
        container
                .read(seekStyleTuningProvider)
                .toJson()
                .toString()
                .contains(ghostId) ==
            false,
        'remove: tuning entry of Ghost still stored',
      );
      final toast = find.textContaining(
        t.pluginsRemoved(ghost).replaceAll(ghost, '').trim(),
      );
      debugPrint(
        '$_p remove toast visible: ${find.textContaining(ghost).evaluate().isNotEmpty} '
        '(${toast.evaluate().length})',
      );
      check(
        find
            .text(
              t.pluginsRemovedNote(
                ghost,
                '${t.pluginsRemoveSeekBars} ${t.pluginsRemoveSeekStar}',
              ),
            )
            .evaluate()
            .isNotEmpty,
        'remove toast "Đã gỡ … ★ về Thanh phẳng." missing',
      );
      await shot('remove-from-sheet-toast');
      ids.remove('ghost');

      // -- Kho / Đã cài rows with long names ------------------------------------------
      router.go(PluginPaths.storeForKind('seekbar'));
      await settle();
      final rowsShown = await soft(
        () => find.byType(StoreRowFrame).evaluate().isNotEmpty,
        'the store rows (Đã cài) of the seekbar Kho',
      );
      await settle();
      for (final s in rowsShown ? ['longa', 'longb'] : <String>[]) {
        final n = nameOf(s);
        final text = find.descendant(
          of: find.byType(StoreRowFrame),
          matching: find.text(n),
        );
        if (text.evaluate().isEmpty) {
          await reveal(text);
        }
        check(text.evaluate().isNotEmpty, 'store row "$n" not found');
        if (text.evaluate().isNotEmpty) {
          check(oneLine(text), 'store row "$n" wraps');
          check(ellipsised(text), 'store row "$n" is not cut with an ellipsis');
        }
      }
      await shot('store-rows-long-names');

      // -- plugin page: Xem trước + facts + remove ---------------------------------------
      final fishId = ids['fish']!;
      expect(
        addedHere.contains(fishId),
        isTrue,
        reason: 'refusing to remove pre-existing plugin $fishId',
      );
      router.go(PluginPaths.plugin(fishId));
      await settle();
      final pageOk = await soft(
        () => find.byType(InstalledSeekbarPreview).evaluate().isNotEmpty,
        'the Xem trước block on the plugin page',
      );
      if (pageOk) {
        await settle();
        await shot('plugin-page-top');
        await reveal(find.text(t.pluginsPkgFacts));
        check(
          find.text(t.pluginsPkgFacts).evaluate().isNotEmpty,
          'plugin page: "Dữ kiện tĩnh ›" row missing',
        );
        await shot('plugin-page-facts-row');
        await tapC(find.text(t.pluginsPkgFacts));
        await settle();
        await shot('plugin-page-facts-dialog');
        final closeFacts = find.byWidgetPredicate(
          (w) => w is KIconButton && w.tooltip == t.pluginsPkgClose,
        );
        if (closeFacts.evaluate().isNotEmpty) {
          await tapC(closeFacts);
        } else {
          check(false, 'facts dialog has no close button');
        }
        await settle();
        final fish = nameOf('fish');
        await tapC(
          find.byWidgetPredicate(
            (w) =>
                w is KIconButton && w.tooltip == t.pluginsRemoveTooltip(fish),
          ),
        );
        await until(
          () => find.text(t.pluginsRemoveTitle(fish)).evaluate().isNotEmpty,
          'the remove dialog from the plugin page',
        );
        await settle();
        await shot('plugin-page-remove-dialog');
        await tapC(find.text(t.pluginsRemoveConfirm));
        await until(
          () => !list().any((p) => p.installId == fishId),
          'Fish to be removed',
        );
        await settle();
        addedHere.remove(fishId);
        ids.remove('fish');
        final back = router.routeInformationProvider.value.uri.path;
        check(
          back.startsWith(PluginPaths.store) && !back.contains('/p/'),
          'remove from the plugin page: now at $back (expected the Kho)',
        );
        check(
          find.text(t.pluginsRemoved(fish)).evaluate().isNotEmpty,
          'remove toast "Đã gỡ $fish" missing',
        );
        await shot('plugin-page-remove-toast');
      }

      // -- install screen: Xem trước, facts, snackbar Dùng ngay ----------------------------
      await setChoice(const BuiltinSeekStyle(SeekBarStyle.bars));
      // Take Matrix out so the install is a fresh install of a known package.
      final matrixId = ids['matrix']!;
      expect(
        addedHere.contains(matrixId),
        isTrue,
        reason: 'refusing to remove pre-existing plugin $matrixId',
      );
      await container.read(installOpsProvider).remove(matrixId);
      addedHere.remove(matrixId);
      ids.remove('matrix');
      await until(
        () => !list().any((p) => p.installId == matrixId),
        'Matrix to be removed before the install screen',
      );
      picker.next = '$zipDir/matrix.zip';
      final ctx = tester.element(find.byType(Scaffold).first);
      final done = installFromFile(
        ctx,
        container.read(installOpsProvider),
        picker,
      );
      final installOk = await soft(
        () => find.text(t.pluginsPkgInstall).evaluate().isNotEmpty,
        'the install screen',
        secs: 30,
      );
      if (installOk) {
        await settle();
        check(
          find.byType(PackageSeekbarPreview).evaluate().isNotEmpty,
          'install screen: Xem trước block missing',
        );
        check(
          find.text(t.pluginsPkgFacts).evaluate().isNotEmpty,
          'install screen: "Dữ kiện tĩnh" card missing',
        );
        await shot('install-screen');
        await tapC(find.text(t.pluginsPkgInstall));
        await until(
          () => find.text(t.pluginsPkgUseNow).evaluate().isNotEmpty,
          'the install snackbar with "Dùng ngay"',
          secs: 30,
        );
        await settle();
        await shot('install-snackbar-use-now');
        check(
          container.read(seekStyleChoiceProvider) ==
              const BuiltinSeekStyle(SeekBarStyle.bars),
          'install chose the style by itself',
        );
        await tapC(find.text(t.pluginsPkgUseNow));
        await settle();
        // The id comes from the package, so it is the one removed above.
        if (!existing.contains(matrixId) &&
            list().any((p) => p.installId == matrixId)) {
          addedHere.add(matrixId);
          ids['matrix'] = matrixId;
        }
        check(
          container.read(seekStyleChoiceProvider).wire.startsWith('plugin:'),
          '"Dùng ngay" did not store a plugin style '
          '(${container.read(seekStyleChoiceProvider).wire})',
        );
        await shot('install-use-now-done');
      }
      if (installOk) {
        await done;
      } else {
        unawaited(done);
      }

      // -- 200 % text -------------------------------------------------------------------
      await setScale(2);
      await openPage();
      await reveal(group());
      await shot('200-page-group');
      await openPluginSheet('neon');
      await shot('200-sheet-neon');
      await scrollSheet(-3000);
      await shot('200-sheet-neon-bottom');
      await closeSheet();
      router.go(PluginPaths.storeForKind('seekbar'));
      await settle();
      await shot('200-store-rows');
      await setScale(1);
      drainErrors('scenario $shell');
    }

    try {
      final missingZips = [
        for (final slug in _many)
          if (!File('$zipDir/$slug.zip').existsSync()) slug,
      ];
      if (missingZips.isNotEmpty) {
        final where = zipDir.isEmpty ? '<SEEKPLUG_ZIPS unset>' : zipDir;
        final hint = Platform.isAndroid
            ? 'push sample zips to $where (seekzips/<slug>.zip)'
            : 'set SEEKPLUG_ZIPS to a directory containing <slug>.zip '
                  '(Android: external files dir seekzips/<slug>.zip)';
        final msg =
            'missing ${missingZips.length} of ${_many.length} sample zips '
            'in $where ($hint): $missingZips';
        check(false, msg);
        fail(msg);
      }
      if (problems.isEmpty) {
        shell = Platform.isAndroid ? 'phone' : 'desktop';
        await scenario();
        await removeAllHere();
        await waitCount(others.length);
        if (!Platform.isAndroid) {
          // A plugin's id comes from its package, so the first pass leaves
          // `plugin:<neon>` stored and the second pass would reinstall Neon
          // already chosen (a re-tap of the chosen card opens its sheet over
          // the notice). Put the style, ★ and tuning back first.
          await resetSettings();
          tester.view.physicalSize = const Size(412, 915);
          await settle();
          shell = 'm412';
          await scenario();
          await removeAllHere();
        }
      }
    } finally {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      try {
        await container.read(appTextScaleProvider.notifier).set(textScale0);
        await resetSettings();
      } on Object catch (e) {
        debugPrint('$_p restore failed: $e');
      }
      await removeAllHere();
      if (Platform.isAndroid) {
        await SystemChrome.setPreferredOrientations(const []);
      }
      debugPrint(
        '$_p restored: style=${style0.wire} fallback=${fallback0.wire} '
        'tuning=${tuning0.toJson()} text=$textScale0',
      );
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 40)));
}
