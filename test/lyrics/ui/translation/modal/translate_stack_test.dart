import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_tune_select.dart';
import 'package:hilody/src/plugins/domain/config/config_field.dart'
    show ConfigOption, SelectField;
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_frame.dart';
import 'package:hilody/src/lyrics/state/translation/translation_commands.dart';
import 'package:hilody/src/lyrics/state/translation/translation_services_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_tune_provider.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_store.dart'
    show ConfigWrite;
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../../ui/translation/translation_ui_host.dart'
    show translationOverrides;
import '../../../../screens/now_playing/support/song_menu_pump.dart';
import '../../../../shell/support/player_panel_harness.dart';
import '../../../../support/async_settle.dart';
import '../../../../support/icon_button_finders.dart';
import 'translate_modal_host.dart';

List<ModalBarrier> _dimBarriers(WidgetTester tester) => tester
    .widgetList<ModalBarrier>(find.byType(ModalBarrier))
    .where((b) => (b.color?.a ?? 0) > 0.01)
    .toList();

double _sheetOpacity(WidgetTester tester, Finder sheetFinder) {
  final opacities = tester.widgetList<Opacity>(
    find.ancestor(of: sheetFinder, matching: find.byType(Opacity)),
  );
  return opacities.fold<double>(1.0, (acc, o) => acc * o.opacity);
}

class _RecordingCommands extends TranslationCommands {
  _RecordingCommands(super.ref, this.calls);

  final List<String> calls;

  @override
  Future<ConfigWrite> setModel(String installId, String? value) async {
    calls.add('model:$value');
    return ConfigWrite.written;
  }
}

void main() {
  testWidgets('F3-12 closing tune select skips building picker state', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Text('host')),
      ),
    );
    final context = tester.element(find.text('host'));
    final control = TranslateModalControl(
      trackId: trackOne,
      followsPlaying: false,
      navigator: Navigator.of(context),
    )..closeAll();
    final option = _CountingOption();
    await showTuneSelect(
      context,
      title: 'Model',
      field: SelectField(key: 'model', title: 'Model', options: [option]),
      selected: null,
      onPick: (_) async => fail('closed'),
      control: control,
    );
    await tester.pumpAndSettle();
    expect(option.reads, 0);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(Dialog), findsNothing);
  });
  testWidgets(
    '1d mobile: Dịch lời sub-pages stack over parent with 0.9 recede, 1 scrim, and KSheetBackHeader',
    (tester) async {
      final host = TranslateHost(tune: tuneOf());
      host.setServices(
        const TranslateServices(all: [google, gemini], current: gemini),
      );
      await host.turnOn();
      await host.open(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final rootWidth = tester.getRect(sheets.first).width;

      // 1. Target language sub-page.
      await tester.tap(find.bySemanticsLabel('Translate into Vietnamese'));
      await host.settle(tester);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(rootWidth * KModal.sheetRecedeScale, 0.5),
      );
      expect(find.byType(KSheetBackHeader), findsOneWidget);
      expect(
        find.descendant(of: sheets.at(1), matching: find.byIcon(KIcons.close)),
        findsNothing,
      );

      // Tap KSheetBackHeader returns to Dịch lời.
      await tester.tap(find.byType(KSheetBackHeader));
      await host.settle(tester);
      expect(sheets, findsOneWidget);
      expect(tester.getRect(sheets.at(0)).width, closeTo(rootWidth, 0.5));

      // 2. Translation service sub-page: KSheetBackHeader + ⓘ help button.
      await tester.tap(find.text('Gemini Translate').first);
      await host.settle(tester);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(find.byType(KSheetBackHeader), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(KSheetBackHeader),
          matching: find.byType(KHelpIcon),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheets.at(1), matching: find.byIcon(KIcons.close)),
        findsNothing,
      );

      // Swipe down closes only the child sheet.
      final topCenter = tester.getRect(sheets.last).topCenter;
      await tester.flingFrom(
        topCenter + const Offset(0, 12),
        const Offset(0, 350),
        1000,
      );
      await host.settle(tester);
      expect(sheets, findsOneWidget);
    },
  );

  testWidgets(
    '4.2 4-level mobile chain: ⋮ Now Playing -> Dịch lời -> Tinh chỉnh AI -> Model',
    (tester) async {
      final calls = <String>[];
      final host = await pumpPlayerPanel(
        tester,
        shellBody: const Text('home'),
        size: const Size(390, 900),
        overrides: [
          ...translationOverrides(),
          trackLyricsProvider.overrideWith(
            (ref, id) => LyricsShown(syncedLyrics(3)),
          ),
          translateServicesProvider.overrideWith(
            (ref) => const AsyncData(
              TranslateServices(all: [google, gemini], current: gemini),
            ),
          ),
          translateTuneProvider.overrideWith((ref, id) => AsyncData(tuneOf())),
          translationCommandsProvider.overrideWith(
            (ref) => _RecordingCommands(ref, calls),
          ),
          pluginIconProvider.overrideWith((ref, id) async => null),
        ],
      );
      await host.container.read(translationOnProvider.notifier).set(true);
      await tester.pump();
      await settleIo(tester);
      await openNowPlaying(tester);

      // L0: ⋮ Now Playing menu.
      await tester.tap(byIconButton('More').first);
      await menuLoads(tester);
      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final fullWidth = tester.getRect(sheets.at(0)).width;

      // L1: Dịch lời.
      await tester.tap(find.text('Translate lyrics…'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(_sheetOpacity(tester, sheets.at(0)), closeTo(1.0, 0.01));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(fullWidth * KModal.sheetRecedeScale, 0.5),
      );

      // L2: Tinh chỉnh AI.
      await tester.ensureVisible(find.text('AI tuning'));
      await tester.pump();
      await tester.tap(find.text('AI tuning'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(3));
      expect(_dimBarriers(tester), hasLength(1));
      // L1 recedes, L0 fades to opacity 0.
      expect(_sheetOpacity(tester, sheets.at(0)), closeTo(0.0, 0.01));
      expect(_sheetOpacity(tester, sheets.at(1)), closeTo(1.0, 0.01));
      expect(
        tester.getRect(sheets.at(1)).width,
        closeTo(fullWidth * KModal.sheetRecedeScale, 0.5),
      );

      // L3: Model picker (4th level!).
      await tester.tap(find.text('Model 0'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(4));
      expect(_dimBarriers(tester), hasLength(1));

      // Only L2 (immediately behind L3) recedes and peeks 24 dp; L1 and L0 are opacity 0.
      expect(_sheetOpacity(tester, sheets.at(0)), closeTo(0.0, 0.01));
      expect(_sheetOpacity(tester, sheets.at(1)), closeTo(0.0, 0.01));
      expect(_sheetOpacity(tester, sheets.at(2)), closeTo(1.0, 0.01));
      expect(_sheetOpacity(tester, sheets.at(3)), closeTo(1.0, 0.01));

      final l2Rect = tester.getRect(sheets.at(2));
      final l3Rect = tester.getRect(sheets.at(3));
      expect(l2Rect.width, closeTo(fullWidth * KModal.sheetRecedeScale, 0.5));
      expect(l3Rect.top - l2Rect.top, closeTo(KModal.sheetPeekHeight, 1.0));

      // Back L3 -> L2: L2 returns to front, L1 reappears receding 24 dp, L0 stays opacity 0.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(3));
      expect(_sheetOpacity(tester, sheets.at(0)), closeTo(0.0, 0.01));
      expect(_sheetOpacity(tester, sheets.at(1)), closeTo(1.0, 0.01));
      expect(tester.getRect(sheets.at(2)).width, closeTo(fullWidth, 0.5));
      expect(
        tester.getRect(sheets.at(1)).width,
        closeTo(fullWidth * KModal.sheetRecedeScale, 0.5),
      );
      expect(
        tester.getRect(sheets.at(2)).top - tester.getRect(sheets.at(1)).top,
        closeTo(KModal.sheetPeekHeight, 1.0),
      );

      // Reopen Model picker and choose Model 1 -> saves once and returns to Tinh chỉnh AI.
      await tester.tap(find.text('Model 0'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(4));
      await tester.tap(find.text('Model 1'));
      await tester.pumpAndSettle();
      expect(calls, ['model:m1']);
      expect(sheets, findsNWidgets(3));
      expect(find.widgetWithText(KModalButton, 'Done'), findsOneWidget);

      // Back L2 -> L1: L1 returns to front, L0 reappears receding 24 dp.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      expect(_sheetOpacity(tester, sheets.at(0)), closeTo(1.0, 0.01));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(fullWidth * KModal.sheetRecedeScale, 0.5),
      );
      expect(
        tester.getRect(sheets.at(1)).top - tester.getRect(sheets.at(0)).top,
        closeTo(KModal.sheetPeekHeight, 1.0),
      );

      // Back L1 -> L0 -> close menu.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(tester.getRect(sheets.at(0)).width, closeTo(fullWidth, 0.5));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsNothing);
    },
  );

  testWidgets(
    '1d desktop Type B: Dịch lời -> Tinh chỉnh AI -> Model stacks with 1 dim scrim and 0.95 recede',
    (tester) async {
      final host = TranslateHost(tune: tuneOf());
      host.setServices(
        const TranslateServices(all: [google, gemini], current: gemini),
      );
      await host.turnOn();
      await host.open(tester, size: const Size(1400, 900));
      final scheme = Theme.of(tester.element(find.text('Translate lyrics')))
          .colorScheme;

      expect(find.byType(Dialog), findsOneWidget);
      final rootWidth = tester.getRect(find.byType(Dialog).first).width;

      await tester.tap(find.text('AI tuning'));
      await host.settle(tester);
      expect(find.byType(Dialog), findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(find.byType(Dialog).first).width,
        closeTo(rootWidth * KModal.dialogRecedeScale, 0.5),
      );
      expect(
        tester.widget<Dialog>(find.byType(Dialog).first).backgroundColor,
        equals(KModal.dialogRecedeSurface(scheme)),
      );

      await tester.tap(find.text('Model 0'));
      await host.settle(tester);
      expect(find.byType(Dialog), findsNWidgets(3));
      expect(_dimBarriers(tester), hasLength(1));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await host.settle(tester);
      expect(find.byType(Dialog), findsNWidgets(2));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await host.settle(tester);
      expect(find.byType(Dialog), findsOneWidget);
    },
  );

  testWidgets(
    '4.7 reduced motion: opening Dịch lời sub-page reaches final receded state after one pump()',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        () => tester.platformDispatcher.clearAccessibilityFeaturesTestValue(),
      );

      final host = TranslateHost(tune: tuneOf());
      await host.turnOn();
      await host.open(tester);
      final sheets = find.byType(BottomSheet);
      final rootWidth = tester.getRect(sheets.first).width;

      await tester.tap(find.text('Google Translate').first);
      await tester.pump();

      expect(sheets, findsNWidgets(2));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(rootWidth * KModal.sheetRecedeScale, 0.5),
      );
      expect(
        tester.getRect(sheets.at(1)).top - tester.getRect(sheets.at(0)).top,
        closeTo(KModal.sheetPeekHeight, 1.0),
      );
    },
  );

  testWidgets(
    'audit 08-13: playing track change closes the Model picker route together with Dịch lời',
    (tester) async {
      final host = TranslateHost(tune: tuneOf());
      host.setServices(
        const TranslateServices(all: [google, gemini], current: gemini),
      );
      await host.turnOn();
      await host.open(tester, followsPlaying: true);

      await tester.ensureVisible(find.text('AI tuning'));
      await tester.pump();
      await tester.tap(find.text('AI tuning'));
      await host.settle(tester);

      await tester.tap(find.text('Model 0'));
      await host.settle(tester);
      expect(find.byType(BottomSheet), findsNWidgets(3));
      expect(find.text('Model 1'), findsOneWidget);

      host.play(const TrackId(2));
      await host.settle(tester);

      expect(find.text('Model 1'), findsNothing);
      expect(find.text('Translate lyrics'), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
    },
  );

  testWidgets(
    'P1(a): track change right after tapping Model 0 (before first build) closes the Model picker too',
    (tester) async {
      final host = TranslateHost(tune: tuneOf());
      host.setServices(
        const TranslateServices(all: [google, gemini], current: gemini),
      );
      await host.turnOn();
      await host.open(tester, followsPlaying: true);

      await tester.ensureVisible(find.text('AI tuning'));
      await tester.pump();
      await tester.tap(find.text('AI tuning'));
      await host.settle(tester);

      await tester.tap(find.text('Model 0'));
      // Deliver track change immediately after push, before the picker builds.
      host.play(const TrackId(2));
      host.container.read(playingLyricsProvider);
      await host.settle(tester);

      expect(find.text('Model 1'), findsNothing);
      expect(find.text('Translate lyrics'), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
    },
  );

  testWidgets(
    'P1(b): opening Dịch lời with followsPlaying when provider already reports another track closes it immediately',
    (tester) async {
      final host = TranslateHost(tune: tuneOf());
      await host.turnOn();
      host.play(const TrackId(2));
      await host.open(tester, followsPlaying: true);

      expect(find.text('Translate lyrics'), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
    },
  );

  testWidgets(
    'P1(late): registering a route on an already-closing TranslateModalControl closes it immediately',
    (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          home: const Scaffold(body: Text('home')),
        ),
      );
      final nav = navKey.currentState!;
      final control = TranslateModalControl(
        trackId: trackOne,
        followsPlaying: true,
        navigator: nav,
      );
      control.closeAll(closeParent: true);

      final lateRoute = MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('late')),
      );
      nav.push(lateRoute);
      control.registerRoute(lateRoute);
      await tester.pumpAndSettle();

      expect(find.text('late'), findsNothing);
      expect(find.text('home'), findsOneWidget);
    },
  );
}

class _CountingOption extends ConfigOption {
  _CountingOption() : super(value: 'm0', title: 'Model 0');

  int reads = 0;

  @override
  String get value {
    reads++;
    return super.value;
  }
}
