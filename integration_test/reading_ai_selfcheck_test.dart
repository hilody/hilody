import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/ai_reading_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/lyrics_credit_line.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/run/rust_plugin_engine.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/screens/now_playing/state/desktop_view.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody_ui/hilody_ui.dart' show KRubyText;
import 'package:integration_test/integration_test.dart';

import 'support/harness.dart';
import 'support/open_lyrics_screen.dart';

/// AI transliteration on the real app and the real QuickJS runtime, with a
/// sample `ai-translate` plugin built here that never touches the network. Its
/// `romanize.js` is wired as in the real plugins: `load('translate.js')`, then
/// `execute` is assigned again. The lyrics are written here and laid over three
/// fixture tracks.
///
/// Run: `it-prepare.sh <ref> <linux|android> reading_ai_selfcheck_test.dart`,
/// then `it-run.sh <artifact dir>`. It plays (paused at once): on a phone set
/// the media volume to 0 first.

const _pluginName = 'IT Fake Reader';
const _hanLine = '夜空に星';
const _badLine = 'さくら';
const _longCount = 36;

/// `entry` of every run that reaches the real plugin runtime.
class _CountingEngine implements PluginEngine {
  final _inner = const RustPluginEngine();
  final entries = <String>[];

  int get romanizeRuns => entries.where((e) => e.contains('romanize')).length;

  @override
  void reset() => _inner.reset();

  @override
  int begin() => _inner.begin();

  @override
  void cancel(int job) => _inner.cancel(job);

  @override
  Future<EngineResult> run(EngineRequest request, EngineFetch fetch) {
    entries.add(request.entry);
    return _inner.run(request, fetch);
  }

  @override
  Future<EngineResult> runStreaming(
    EngineRequest request,
    EngineFetch fetch,
    EngineStream stream, {
    required Duration idle,
    required void Function(String json) onEvent,
  }) {
    entries.add(request.entry);
    return _inner.runStreaming(
      request,
      fetch,
      stream,
      idle: idle,
      onEvent: onEvent,
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a chosen AI plugin reads the open lyrics once', (tester) async {
    final desktop = Platform.isLinux;
    if (desktop) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
    }

    final engine = _CountingEngine();
    final own = <TrackId, TrackLyrics>{};
    final app = await startHilody(
      tester,
      overrides: [
        pluginEngineProvider.overrideWithValue(engine),
        trackLyricsProvider.overrideWith(
          (ref, id) => own[id] ?? resolveLyricsState(ref, id, lookup: true),
        ),
      ],
    );
    final container = app.container;

    // New lines on every run: a reading saved by an earlier run is not reused.
    final nonce = DateTime.now().millisecondsSinceEpoch;
    final ids = await app.trackIdsByTitle();
    TrackId track(String title, List<String> lines) {
      final id = TrackId(ids[title]!);
      own[id] = LyricsShown(
        Lyrics(
          lines: [for (final l in lines) LyricLine(Duration.zero, l)],
          synced: false,
          origin: LyricsOrigin.tag,
        ),
      );
      return id;
    }

    final songA = track('IT Sylt Tag', [_hanLine, _badLine, 'ばんごう $nonce']);
    final longLines = [for (var i = 0; i < _longCount; i++) 'そら $nonce $i'];
    final songB = track('IT Uslt Tag', longLines);
    final songC = track('IT No Lyrics', ['まだ $nonce']);

    // ===== install the sample plugin from a zip =============================
    final temp = Directory.systemTemp.createTempSync('hilody-reading-ai-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final zip = File('${temp.path}/it-reader.zip')
      ..writeAsBytesSync(_pluginZip());
    final prepared = await container
        .read(pluginServicesProvider)
        .held
        .prepareFromFile(
          PickedDocument(
            name: 'it-reader.zip',
            handle: zip.path,
            localPath: zip.path,
          ),
        )
        .result;
    final package = switch (prepared) {
      Ok(:final value) => value,
      Err(:final error) => throw TestFailure('prepare failed: $error'),
    };
    final installId = package.installId;
    final installOps = container.read(installOpsProvider);
    final installed = await installOps.install(package.token);
    expect(installed, isA<Installed>(), reason: '$installed');

    try {
      // ===== choose it ========================================================
      final listed = container.listen(readingPluginsProvider, (_, _) {});
      addTearDown(listed.close);
      await app.pumpUntil(
        () =>
            listed.read().value?.any((p) => p.installId == installId) ?? false,
        what: 'the sample plugin among the reading plugins',
      );
      final plugin = listed.read().value!.firstWhere(
        (p) => p.installId == installId,
      );
      await container.read(readingEnabledProvider.notifier).set(true);
      await container
          .read(readingJaStyleProvider.notifier)
          .set(JaReadingStyle.furiganaAndRomaji);
      await container.read(readingAiPluginProvider.notifier).set(plugin.choice);
      await container
          .read(readingSourceProvider.notifier)
          .set(ReadingSourceMode.aiPlugin);

      // ===== helpers ==========================================================
      final player = container.read(playerControllerProvider);
      Future<void> playPaused(TrackId id) async {
        await player.playTracks([
          id,
        ], context: const PlayContext(PlayContextKind.songs));
        await app.pumpUntil(
          () => container.read(nowPlayingProvider).value?.trackId == id,
          what: 'track $id to be playing',
          listen: [nowPlayingProvider],
        );
        await player.pause();
      }

      Future<void> settle() async {
        for (var i = 0; i < 30; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
      }

      LyricsReading? reading() =>
          container.read(playingLyricsReadingProvider).value;

      // ===== Now Playing without the lyrics: nothing is sent ==================
      await playPaused(songA);
      // The mobile page opens its lyrics on a tap only; the desktop split view
      // shows them at once.
      if (desktop) {
        container
            .read(nowPlayingViewModeProvider.notifier)
            .show(NowPlayingViewMode.coverOnly);
      }
      container.read(nowPlayingPanelProvider.notifier).open();
      final page = find.byType(desktop ? DesktopNowPlaying : MobileNowPlaying);
      await app.pumpUntil(
        () => page.evaluate().isNotEmpty,
        what: 'Now Playing',
      );
      final plan = container.listen(aiReadingPlanProvider(songA), (_, _) {});
      addTearDown(plan.close);
      // Everything a run needs is there, so "no run" is the closed lyrics.
      await app.pumpUntil(
        () =>
            (plan.read()?.settled ?? false) &&
            plan.read()?.service == installId,
        what: 'a settled plan for the chosen plugin',
      );
      await settle();
      expect(engine.romanizeRuns, 0, reason: 'the lyrics are not open');

      // ===== open the lyrics ==================================================
      if (desktop) {
        container
            .read(nowPlayingViewModeProvider.notifier)
            .show(NowPlayingViewMode.split);
      } else {
        await openLyricsScreen(tester, app);
      }
      final watching = container.listen(
        playingLyricsReadingProvider,
        (_, _) {},
      );
      addTearDown(watching.close);
      await app.pumpUntil(
        () =>
            reading()?.byText[_hanLine]?.text == 'ai yozora ni hoshi' &&
            reading()?.byText[_badLine]?.text == 'sakura',
        what: 'the plugin reading, with the engine for the bad line',
      );
      expect(
        [for (final r in reading()!.byText[_hanLine]!.ruby) r.text],
        ['よぞら', 'ほし'],
      );
      expect(engine.romanizeRuns, 1);
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.textContaining('ai yozora ni hoshi', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is KRubyText &&
              w.spans.map((s) => s.text).join(',') == 'よぞら,ほし',
        ),
        findsOneWidget,
      );
      final credit = find.descendant(
        of: find.byType(LyricsCreditLine),
        matching: find.textContaining(_pluginName),
      );
      expect(credit, findsOneWidget);

      // ===== a long song: several runs, every line ============================
      await playPaused(songB);
      await app.pumpUntil(
        () => longLines.every(
          (l) => reading()?.byText[l]?.text?.startsWith('ai ') ?? false,
        ),
        what: 'all $_longCount lines of the long song read by the plugin',
      );
      await settle();
      expect(engine.romanizeRuns, greaterThan(2), reason: '1 + at least 2');
      final afterLong = engine.romanizeRuns;

      // ===== the first song again: saved, no run ==============================
      await playPaused(songA);
      await app.pumpUntil(
        () => reading()?.byText[_hanLine]?.text == 'ai yozora ni hoshi',
        what: 'the saved reading of the first song',
      );
      await settle();
      expect(engine.romanizeRuns, afterLong);

      // ===== back to Tự động: no run, on a never-read song too ================
      await container
          .read(readingSourceProvider.notifier)
          .set(ReadingSourceMode.auto);
      await playPaused(songC);
      await app.pumpUntil(
        () => reading()?.byText['まだ $nonce'] != null,
        what: 'the on-device reading of the third song',
      );
      await settle();
      expect(engine.romanizeRuns, afterLong);
      expect(credit, findsNothing);
    } finally {
      // A phone keeps settings and plugins after the run. Not a tear-down: the
      // app and its container are gone by then.
      await container
          .read(readingSourceProvider.notifier)
          .set(ReadingSourceMode.auto);
      await container.read(readingAiPluginProvider.notifier).set(null);
      await installOps.remove(installId);
    }
  });
}

List<int> _pluginZip() {
  Map<String, Object?> select(String title) => {
    'title': title,
    'mode': 'select',
    'default': 'a',
    'options': [
      {'value': 'a', 'title': 'A'},
    ],
  };
  final manifest = {
    'metadata': {
      'apiVersion': 1,
      'usesAi': true,
      'name': _pluginName,
      'version': 1,
      'hosts': ['ai.example.com'],
      'author': 'hilody-it',
      'description': 'Self-check plugin',
    },
    'script': {
      'translate.lines': 'translate.js',
      'romanize.lines': 'romanize.js',
    },
    'translate': {
      'languages': ['vi'],
    },
    'romanize': {
      'languages': ['ja'],
      'ruby': true,
      'maxLines': 30,
      'maxChars': 1500,
    },
    'config': {
      'model': select('Model'),
      'style': select('Style'),
      'customInstruction': {'title': 'Note', 'mode': 'input', 'format': 'text'},
    },
  };
  final files = <String, String>{
    'plugin.json': jsonEncode(manifest),
    'src/table.js':
        "var TABLE = { '$_hanLine': { text: 'ai yozora ni hoshi', segments: ["
        "{ text: '夜空', ruby: 'よぞら' }, { text: 'に' }, "
        "{ text: '星', ruby: 'ほし' }] } };\n"
        // Kana is not a Latin reading: the app drops it for the engine's.
        "TABLE['$_badLine'] = { text: '$_badLine' };\n",
    'src/translate.js':
        "load('table.js');\n"
        "function fakeItem(line) {\n"
        "  return TABLE[line] ||\n"
        "    { text: 'ai ' + (line.match(/[0-9]+/g) || []).join(' ') };\n"
        "}\n"
        "function execute(input) {\n"
        "  return Response.error('romanize.js did not replace execute');\n"
        "}\n",
    'src/romanize.js':
        "load('translate.js');\n"
        "execute = function (input) {\n"
        "  return Response.success(input.lines.map(fakeItem));\n"
        "};\n",
  };
  final archive = Archive();
  for (final e in files.entries) {
    archive.add(ArchiveFile.bytes(e.key, utf8.encode(e.value)));
  }
  return ZipEncoder().encodeBytes(archive);
}
