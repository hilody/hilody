import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/reading/ai_reading_providers.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_retranslate.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'translate_reading_host.dart';

const _unset = 'No plugin chosen · using on-device transliteration';
const _again = 'Transliterate again';
const _scope = 'Default for every song';

void main() {
  late ReadingRig rig;
  setUp(() async => rig = await ReadingRig.create());
  tearDown(() => rig.db.close());

  Future<TranslateHost> open(
    WidgetTester tester, {
    ReadingPlugin? plugin = gemini,
    TranslationStatus status = const TranslationStatus.ready(),
    Lyrics? lyrics,
  }) async {
    final h = rig.host(lyrics: lyrics);
    await rig.useAi(h, plugin);
    h.container.read(rig.view.notifier).set(TranslationView(status: status));
    await h.open(tester);
    await h.settle(tester);
    return h;
  }

  Finder refresh() => find.byIcon(KIcons.refresh);

  testWidgets('no plugin chosen: red row without ↻ that opens the source '
      'page', (tester) async {
    final h = await open(tester, plugin: null);
    final line = find.text(_unset);
    expect(
      tester.widget<Text>(line).style?.color,
      Theme.of(tester.element(line)).colorScheme.error,
    );
    expect(find.byIcon(KIcons.help), findsOneWidget);
    expect(refresh(), findsNothing);
    await rig.tap(tester, h, line);
    expect(find.text('Transliteration source'), findsOneWidget);
    expect(rig.calls, isEmpty);
    await rig.unmount(tester);
  });

  for (final failure in [
    const TranslationFailure.noService(),
    const TranslationFailure.pluginGone(),
  ]) {
    testWidgets('${failure.runtimeType} reads as not chosen', (tester) async {
      await open(tester, status: TranslationStatus.failed(failure));
      expect(find.text(_unset), findsOneWidget);
      expect(refresh(), findsNothing);
      await rig.unmount(tester);
    });
  }

  testWidgets('running: plugin, "Transliterating…" and a spinner', (
    tester,
  ) async {
    await open(tester, status: const TranslationStatus.loading(0, 1));
    expect(find.text('Gemini'), findsOneWidget);
    expect(find.text('AI'), findsOneWidget);
    expect(find.text('Transliterating…'), findsOneWidget);
    expect(refresh(), findsNothing);
    await rig.unmount(tester);
  });

  for (final (name, status, call) in [
    ('ready', const TranslationStatus.ready(), 'rerun'),
    (
      'failed',
      const TranslationStatus.failed(TranslationFailure.network()),
      'retry',
    ),
  ]) {
    testWidgets('$name: scope and ↻ that asks for a $call', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = await open(tester, status: status);
      expect(find.text(_scope), findsOneWidget);
      expect(
        tester.getSemantics(refresh()),
        isSemantics(label: _again, isButton: true),
      );
      await rig.tap(tester, h, refresh());
      expect(rig.calls, [call]);
      expect(find.text('Transliteration source'), findsNothing);
      // Nothing started: the wait for it ends.
      await tester.pump(retranslateStartWait);
      semantics.dispose();
      await rig.unmount(tester);
    });
  }

  // The rig's clock reads 4242.
  for (final (name, madeAt, toast) in [
    ('done, even with the same words', 4242, findsOneWidget),
    ('cancelled', 1, findsNothing),
    ('replaced by an older saved reading', 2, findsNothing),
  ]) {
    testWidgets('a re-run $name', (tester) async {
      TranslationView at(TranslationStatus status, int madeAt) =>
          TranslationView(status: status, madeAt: madeAt);
      final h = await open(tester);
      final view = h.container.read(rig.view.notifier);
      view.set(at(const TranslationStatus.ready(), 1));
      await h.settle(tester);
      await rig.tap(tester, h, refresh());
      view.set(at(const TranslationStatus.loading(0, 1, background: true), 1));
      await tester.pump();
      view.set(at(const TranslationStatus.ready(), madeAt));
      // Deliver the result, mount the strip, then build the snack bar.
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('Transliterated again · Gemini'), toast);
      await rig.unmount(tester);
    });
  }

  testWidgets('nothing to run: no ↻, no spinner', (tester) async {
    await open(tester, status: const TranslationStatus.idle());
    expect(find.text('Gemini'), findsOneWidget);
    expect(find.text(_scope), findsOneWidget);
    expect(refresh(), findsNothing);
    expect(rig.calls, isEmpty);
    await rig.unmount(tester);
  });

  testWidgets('Cantonese says the AI cannot read it yet', (tester) async {
    await rig.db.customStatement(
      "UPDATE tracks SET language = 'yue', language_detected = 0 WHERE id = 1",
    );
    await open(
      tester,
      status: const TranslationStatus.idle(),
      lyrics: Lyrics(
        lines: const [LyricLine(Duration.zero, '月亮照亮小路')],
        synced: true,
        origin: LyricsOrigin.online,
        online: OnlineLyricsRef(
          providerId: 'p',
          providerName: 'Plugin',
          remoteId: 'r',
          how: OnlineHow.auto,
          reading: LyricsReading(
            source: const PluginReadingSource(installId: 'p'),
            language: 'yue',
            byText: const {'月亮照亮小路': LineReading(text: 'jyut6 loeng6')},
          ),
        ),
      ),
    );
    expect(find.text("The AI plugin can't read Cantonese yet"), findsOneWidget);
    expect(find.text('Gemini'), findsOneWidget);
    expect(refresh(), findsNothing);
    expect(rig.calls, isEmpty);
    await rig.unmount(tester);
  });

  testWidgets('a plugin list still loading leaves the row blank', (
    tester,
  ) async {
    final h = rig.host();
    await rig.useAi(h, gemini);
    h.container.read(rig.plugins.notifier).set(const AsyncLoading());
    await h.open(tester);
    await h.settle(tester);
    expect(find.text('AI plugin'), findsOneWidget);
    expect(find.text(_unset), findsNothing);
    expect(find.text(_scope), findsNothing);
    expect(refresh(), findsNothing);
    await rig.tap(tester, h, find.text('AI plugin'));
    expect(find.text('Transliteration source'), findsNothing);
    await rig.unmount(tester);
  });

  testWidgets('a plugin list that failed still opens the source page', (
    tester,
  ) async {
    final h = rig.host();
    await rig.useAi(h, gemini);
    h.container
        .read(rig.plugins.notifier)
        .set(AsyncError(StateError('read failed'), StackTrace.empty));
    await h.open(tester);
    await h.settle(tester);
    await rig.tap(tester, h, find.text('AI plugin'));
    expect(find.text('Transliteration source'), findsOneWidget);
    await rig.unmount(tester);
  });

  testWidgets('a reinstalled plugin is not the chosen one until it is picked '
      'again', (tester) async {
    final h = rig.host();
    await rig.useAi(h, gemini);
    h.container
        .read(rig.plugins.notifier)
        .set(
          const AsyncData([
            ReadingPlugin(
              installId: 'gemini',
              name: 'Gemini',
              installedAt: 8,
              version: 1,
            ),
          ]),
        );
    await h.open(tester);
    await h.settle(tester);
    await rig.tap(tester, h, find.text(_unset));
    expect(isSelectedRow(tester, 'Gemini'), isFalse);
    // Picking it writes the new install, not only closes the page.
    await rig.tap(tester, h, find.text('Gemini'));
    expect(find.text(_unset), findsNothing);
    await rig.unmount(tester);
  });

  testWidgets('a song of its own names the plugin of every song', (
    tester,
  ) async {
    final h = await open(tester);
    await rig.tap(tester, h, find.text(_scope));
    await rig.tap(tester, h, find.text('Claude'));
    expect(find.text('This song only · default: Gemini'), findsOneWidget);
    await rig.unmount(tester);
  });
}
