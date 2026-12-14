import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/sound/sound_density.dart';
import 'package:kanaru/src/playback/domain/silence_resume_limits.dart';
import 'package:kanaru/src/playback/state/playback_settings_providers.dart';
import 'package:kanaru/src/playback/state/silence_pause.dart';
import 'package:kanaru/src/platform/domain/system_audio.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_system_audio.dart';
import '../../../support/kanaru_ui_finders.dart';
import '../../support/ui_host.dart';

/// UiHost supplies the controller directly, bypassing the production
/// provider that normally attaches this listener. Use the same pause and
/// resume settings for tests of the desktop app level.
/// Subscribe in the controller's real zone so its command chain sees each
/// transport event before the test checks the resulting intent.
Future<void> watchDesktopSilence(WidgetTester tester, UiHost host) =>
    host.run(tester, () async {
      final pause = SilencePause(
        controller: host.h.c,
        systemAudio: null,
        enabled: () => host.container.read(pauseAtSilenceProvider),
        limit: () => silenceResumeLimit(
          host.container.read(resumeAfterSilenceMinProvider),
        ),
        ownCounts: () => true,
      );
      addTearDown(pause.dispose);
    });

/// A phone that also counts what the sound sheet asks of the system.
class RecordingSystemAudio extends FakeSystemAudio {
  RecordingSystemAudio({
    super.available,
    super.index,
    super.min,
    super.max,
    super.silent,
    super.muted,
    super.fixed,
    super.output,
    this.switcherOpens = true,
  });

  /// What the output picker answers.
  bool switcherOpens;
  int switcherCalls = 0;
  int panelCalls = 0;

  @override
  Future<bool> openOutputSwitcher() async {
    switcherCalls++;
    return switcherOpens;
  }

  @override
  Future<void> showVolumePanel() async => panelCalls++;
}

SystemAudioOutput output(SystemAudioOutputKind kind, [String? name]) =>
    SystemAudioOutput(kind: kind, name: name);

/// Pumps [child] the way the sheet holds it: sheet density, scrolling.
/// [locale] switches the app language ('vi').
Future<UiHost> pumpSound(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(412, 900),
  double textScale = 1,
  List<Override> overrides = const [],
  String? locale,
  bool play = true,
}) {
  Widget body = SoundDensityScope(
    density: SoundDensity.sheet,
    child: SingleChildScrollView(child: child),
  );
  if (locale != null) {
    final inner = body;
    body = Builder(
      builder: (context) => Localizations.override(
        context: context,
        locale: Locale(locale),
        child: inner,
      ),
    );
  }
  return pumpWithPlayer(
    tester,
    body,
    size: size,
    textScale: textScale,
    overrides: overrides,
    play: play,
  );
}

KSlider sliderOf(WidgetTester tester, [int index = 0]) =>
    tester.widget<KSlider>(find.byType(KSlider).at(index));

/// Pumps [child] in a themed, localized app with sheet density and no
/// player: for sections that read nothing from providers.
Future<void> pumpPlain(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(412, 900),
  double textScale = 1,
  Locale? locale,
  bool disableAnimations = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildKanaruTheme(brightness: Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: app!,
      ),
      home: Scaffold(
        body: _withLocale(
          locale,
          SoundDensityScope(
            density: SoundDensity.sheet,
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// [child] in [locale] when given (the app's own language otherwise).
Widget _withLocale(Locale? locale, Widget child) => locale == null
    ? child
    : Builder(
        builder: (context) => Localizations.override(
          context: context,
          locale: locale,
          child: child,
        ),
      );

/// Exercise the same switch inside the actual sheet and panel.
Future<void> checkSongSpeedRow(
  WidgetTester tester,
  UiHost host, {
  required double height,
}) async {
  const label = 'Only for this song';
  final row = find.byType(KSwitchRow);
  expect(byToggledState(label, on: false), findsOneWidget);
  expect(find.textContaining('Other songs'), findsNothing);
  expect(
    tester.getTopLeft(row).dy,
    greaterThanOrEqualTo(tester.getBottomLeft(find.byType(KChip).last).dy),
  );
  expect(tester.getSize(row).height, height);
  await host.tap(tester, find.text(label));
  expect(byToggledState(label), findsOneWidget);
  expect(byToggledState('Other songs: 1.00×'), findsOneWidget);
  expect(tester.getSize(row).height, height);
  await host.run(tester, host.h.c.next);
  expect(byToggledState(label, on: false), findsOneWidget);
  expect(find.textContaining('Other songs'), findsNothing);
  await host.run(tester, host.h.c.previous);
  expect(byToggledState('Other songs: 1.00×'), findsOneWidget);
  await host.tap(tester, find.text(label));
  expect(byToggledState(label, on: false), findsOneWidget);
  expect(find.textContaining('Other songs'), findsNothing);
}
