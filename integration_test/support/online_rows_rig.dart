import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/ui/detail/online_detail_routes.dart';
import 'package:hilody/src/online/ui/online_root/online_source_root.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/search/online_search_routes.dart';
import 'package:hilody/src/router/ui/hilody_app.dart' show AppNumberStyleScope;
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/online/ui/online_ui_support.dart';
import '../../test/support/memory_settings_store.dart';
import 'online_rig_favorites.dart';
import 'online_rows_expect.dart' show viL10n;
import 'online_rows_overrides.dart';
import 'online_rows_script.dart';
import 'online_rows_shots.dart';

/// One run of the online rows self-check: the scripted source of
/// `online_rows_data.dart` on the real source root and detail routes, the
/// fakes the actions write to, and two knobs that rebuild the tree in
/// place: the number style (a [KRowNumberStyleScope] above the app sets it,
/// or the stored setting when the rig is opened with `styleFromSetting`) and
/// the text scale.
class RowsRig {
  RowsRig(
    this.tester,
    this.view,
    this.router,
    this.script,
    this.play,
    this.favourites,
    this.style,
    this.textScale, {
    this.container,
  });

  final WidgetTester tester;
  final RowsView view;
  final GoRouter router;
  final RowsScript script;
  final RowsPlayer play;
  final OnlineRigFavorites favourites;
  final ValueNotifier<KRowNumberStyle> style;
  final ValueNotifier<double> textScale;

  /// Set when the style comes from the app's setting (the scope is then the
  /// app root's own widget): the style is changed through the setting and
  /// [style] only records what was chosen. Null: [style] is the scope's
  /// source.
  final ProviderContainer? container;

  AppLocalizations get l10n => viL10n;

  /// Switches the number style and lets the rows rebuild.
  Future<void> setStyle(KRowNumberStyle value) async {
    await _write(value);
    await settleFor(tester, 400);
  }

  /// Puts the default style back without waiting (end of a step, also after
  /// a failure).
  Future<void> resetStyle() => _write(KRowNumberStyle.onCover);

  Future<void> _write(KRowNumberStyle value) async {
    style.value = value;
    await container?.read(numberStyleProvider.notifier).set(value);
  }

  Future<void> setTextScale(double value) async {
    textScale.value = value;
    await settleFor(tester, 400);
  }

  /// Pushes the page of [kind] `id` the way a card tap does; returns at once
  /// (a held page stays a skeleton).
  Future<void> pushPage(OnlineCardKind kind, String id, String name) async {
    final location = switch (kind) {
      OnlineCardKind.album => OnlineLocations.album(sourceId, id),
      OnlineCardKind.playlist => OnlineLocations.playlist(sourceId, id),
      OnlineCardKind.artist => OnlineLocations.artist(sourceId, id),
      OnlineCardKind.track => throw ArgumentError('a track has no page'),
    };
    unawaited(router.push(location, extra: name));
    await tester.pump();
  }

  Future<void> popPage() async {
    router.pop();
    await settleFor(tester, 600);
  }
}

/// Opens the rig in [view] and runs [body] on it. The semantics tree is on
/// for the run (the playing state is also asserted through it) and is
/// released before the test ends: the framework checks for a handle left
/// open before the tear-downs run, so a tear-down would be too late.
Future<void> withRowsRig(
  WidgetTester tester,
  RowsView view,
  Brightness brightness,
  Future<void> Function(RowsRig rig) body, {
  bool styleFromSetting = false,
}) async {
  final semantics = tester.ensureSemantics();
  try {
    await body(
      await openRowsRig(
        tester,
        view,
        brightness,
        styleFromSetting: styleFromSetting,
      ),
    );
  } finally {
    semantics.dispose();
  }
}

Widget _root(BuildContext _) => const PageHeaderScope(
  trailing: [],
  rootTrailing: [],
  child: OnlineSourceRoot(),
);

/// Opens the source root of the scripted source in [view]. A tear-down
/// closes everything the rig made. Run it through [withRowsRig]: the
/// semantics tree must be on.
Future<RowsRig> openRowsRig(
  WidgetTester tester,
  RowsView view,
  Brightness brightness, {
  KRowNumberStyle style = KRowNumberStyle.onCover,
  double textScale = 1,
  bool styleFromSetting = false,
}) async {
  await tester.pumpWidget(const SizedBox());
  await applyRowsView(tester, view);
  final script = RowsScript();
  final play = RowsPlayer();
  final favourites = OnlineRigFavorites();
  addTearDown(play.close);
  addTearDown(favourites.close);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (c) async => null,
  );
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  final settings = MemorySettingsStore();
  await settings.write('plugins.streamingSlot', [sourceId]);
  final container = ProviderContainer(
    // No automatic retry of a failed read: its timer outlives the test.
    retry: (_, _) => null,
    overrides: rowsOverrides(script, play, favourites, settings),
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (context, _) => _root(context),
        routes: [...onlineSearchRoutes(), ...onlineDetailRoutes()],
      ),
    ],
  );
  addTearDown(router.dispose);
  final styleKnob = ValueNotifier(style);
  final scaleKnob = ValueNotifier(textScale);
  addTearDown(styleKnob.dispose);
  addTearDown(scaleKnob.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: brightness),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => ValueListenableBuilder<double>(
          valueListenable: scaleKnob,
          builder: (_, scale, _) {
            final page = MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: Scaffold(body: child),
            );
            // The setting's path mounts the app root's own widget, so the
            // lists are tested against the real scope and the real setting.
            // This rig builds the app itself: a HilodyApp root that forgot
            // the scope is caught by the real-app steps and the widget test.
            if (styleFromSetting) return AppNumberStyleScope(child: page);
            return ValueListenableBuilder<KRowNumberStyle>(
              valueListenable: styleKnob,
              builder: (_, current, _) =>
                  KRowNumberStyleScope(style: current, child: page),
            );
          },
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return RowsRig(
    tester,
    view,
    router,
    script,
    play,
    favourites,
    styleKnob,
    scaleKnob,
    container: styleFromSetting ? container : null,
  );
}
