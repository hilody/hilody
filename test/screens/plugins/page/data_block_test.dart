import 'dart:async';

import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_values.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/state/plugin_run_info_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart'
    show PluginConfigStatus, pluginConfigStatusProvider;
import 'package:hilody/src/screens/plugins/page/soon_blocks.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIconButton, SetupRowFrame;
import 'package:logging/logging.dart';

import '../../settings/support/settings_host.dart' show SettingsHarness;
import '../support/install_fixtures.dart';
import '../support/page_fixtures.dart';
import '../support/plugin_fixtures.dart';
import '../support/run_fixtures.dart';

Future<SettingsHarness> _pump(
  WidgetTester tester, {
  required RunState run,
  String kind = 'lyrics',
  Size size = narrowWindow,
  bool lyricsScript = false,
  bool statusLoading = false,
  String? manifestJson,
}) async {
  tester.view.devicePixelRatio = 1;
  final fixture = StoreFixture();
  return pumpPlugins(
    tester,
    fixture,
    location: pagePath,
    size: Size(size.width, 2400),
    overrides: [
      ...pageOverrides(
        AsyncData(
          pageData(
            row: pageRow(kind: kind).copyWith(manifestJson: manifestJson),
          ),
        ),
        ops: FakeInstallOps(),
      ),
      ...run.overrides,
      // The manifest decides whether a music source has lyrics of its own.
      pluginConfigStatusProvider.overrideWith((ref, id) {
        if (statusLoading) return const AsyncLoading();
        final base = pageManifest();
        return AsyncData(
          PluginConfigStatus(
            row: pageRow(kind: kind),
            manifest: PluginManifest(
              apiVersion: base.apiVersion,
              kind: base.kind,
              name: base.name,
              version: base.version,
              hosts: base.hosts,
              scripts: {
                for (final e in base.scripts.entries)
                  if (e.key != 'lyrics') e.key: e.value,
                if (lyricsScript) 'lyrics': 'l.js',
              },
            ),
            data: const PluginConfigData(),
            missingRequired: const [],
          ),
        );
      }),
    ],
  );
}

Finder _trash(String tooltip) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);

final _clearStorage = _trash('Clear the plugin’s own storage');
final _clearLyrics = _trash('Clear the lyrics saved from this source');

/// Whether the trash button [finder] can be pressed.
bool _clearEnabled(WidgetTester tester, Finder finder) =>
    tester.widget<KIconButton>(finder).onPressed != null;

void main() {
  for (final (name, size) in [('narrow', narrowWindow), ('wide', wideWindow)]) {
    group(name, () {
      testWidgets('Connection stays a dimmed "Coming soon" block', (
        tester,
      ) async {
        await _pump(tester, run: RunState(), size: size);
        expect(find.text('Connection'), findsOneWidget);
        final soon = find.descendant(
          of: find.byType(ConnectionBlock),
          matching: find.text('Coming soon'),
        );
        expect(soon, findsOneWidget);
      });

      testWidgets('empty storage: value shown, Clear dimmed', (tester) async {
        await _pump(tester, run: RunState(), size: size);
        expect(find.text('0 KB / 64 KB'), findsOneWidget);
        expect(_clearEnabled(tester, _clearStorage), isFalse);
      });

      testWidgets('a size that cannot be read can still be cleared', (
        tester,
      ) async {
        await _pump(tester, run: RunState(sizesFail: true), size: size);
        expect(_clearEnabled(tester, _clearStorage), isTrue);
        expect(_clearEnabled(tester, _clearLyrics), isTrue);
      });

      testWidgets('Clear asks, clears the storage and says so', (tester) async {
        final run = RunState(storageBytes: 38 * 1024);
        await _pump(tester, run: run, size: size);
        expect(find.text('38 KB / 64 KB'), findsOneWidget);
        expect(_clearEnabled(tester, _clearStorage), isTrue);
        await tester.tap(_clearStorage);
        await tester.pumpAndSettle();
        expect(find.text('Clear the plugin’s own storage?'), findsOneWidget);
        expect(
          find.text('The plugin may need to sign in or be set up again.'),
          findsOneWidget,
        );
        expect(run.ops.storageCleared, isEmpty, reason: 'nothing before OK');
        await tester.tap(find.text('Clear').last);
        await tester.pumpAndSettle();
        expect(run.ops.storageCleared, ['id-demo']);
        expect(find.text('Own storage cleared'), findsOneWidget);
      });

      testWidgets('leaving the page while the dialog is open still clears', (
        tester,
      ) async {
        final run = RunState(storageBytes: 2048);
        final h = await _pump(tester, run: run, size: size);
        await tester.tap(_clearStorage);
        await tester.pumpAndSettle();
        // The plugin disappears: the page goes while the dialog stays.
        h.container.read(pageHolder.notifier).set(const AsyncData(null));
        await tester.pump();
        await tester.tap(find.text('Clear').last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(run.ops.storageCleared, ['id-demo']);
        expect(find.text('Couldn’t clear the data'), findsNothing);
      });

      testWidgets('Cancel clears nothing', (tester) async {
        final run = RunState(storageBytes: 2048);
        await _pump(tester, run: run, size: size);
        await tester.tap(_clearStorage);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(run.ops.storageCleared, isEmpty);
        expect(find.text('Own storage cleared'), findsNothing);
      });

      testWidgets('a failing clear says so', (tester) async {
        final records = <LogRecord>[];
        final sub = Logger.root.onRecord.listen(records.add);
        addTearDown(sub.cancel);
        final run = RunState(storageBytes: 2048);
        run.ops.fail = true;
        await _pump(tester, run: run, size: size);
        await tester.tap(_clearStorage);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Clear').last);
        await tester.pumpAndSettle();
        expect(find.text('Couldn’t clear the data'), findsOneWidget);
        expect(find.text('Own storage cleared'), findsNothing);
        expect(
          records.where((r) => r.loggerName == 'plugins.page').single.message,
          // The type only: the message could carry what the plugin stored.
          'clearing plugin data failed: StateError',
        );
      });

      for (final fails in [false, true]) {
        final end = fails ? 'fails' : 'ends';
        testWidgets('the trash is off until the delete $end', (tester) async {
          final run = RunState(storageBytes: 2048);
          final gate = run.ops.gate = Completer<void>();
          run.ops.fail = fails;
          await _pump(tester, run: run, size: size);
          await tester.tap(_clearStorage);
          await tester.pumpAndSettle();
          expect(_clearEnabled(tester, _clearStorage), isTrue);
          await tester.tap(find.text('Clear').last);
          await tester.pumpAndSettle();
          expect(_clearEnabled(tester, _clearStorage), isFalse);
          await tester.tap(_clearStorage);
          await tester.pumpAndSettle();
          expect(find.text('Clear the plugin’s own storage?'), findsNothing);
          gate.complete();
          await tester.pumpAndSettle();
          expect(_clearEnabled(tester, _clearStorage), isTrue);
          expect(run.ops.storageCleared, fails ? isEmpty : ['id-demo']);
        });
      }

      testWidgets('a view-only source has no track cache row', (tester) async {
        await _pump(
          tester,
          run: RunState(),
          size: size,
          kind: 'streaming',
          manifestJson: '{"script":{"search":"s.js"}}',
        );
        expect(find.text('Track and cover cache'), findsNothing);
      });

      testWidgets('no saved lyrics: "None yet", Clear dimmed', (tester) async {
        await _pump(tester, run: RunState(), size: size);
        expect(find.text('None yet'), findsOneWidget);
        expect(_clearEnabled(tester, _clearLyrics), isFalse);
      });

      testWidgets('saved lyrics: count and size, Clear keeps pins', (
        tester,
      ) async {
        final run = RunState(
          savedLyrics: const SavedLyricsStats(count: 86, bytes: 1300000),
        );
        await _pump(tester, run: run, size: size);
        expect(find.text('86 songs · 1.2 MB'), findsOneWidget);
        expect(_clearEnabled(tester, _clearLyrics), isTrue);
        await tester.tap(_clearLyrics);
        await tester.pumpAndSettle();
        expect(
          find.text('Clear the lyrics saved from this source?'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Lyrics saved from this source will be deleted. Pinned lyrics '
            'and .lrc files are kept.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Clear').last);
        await tester.pumpAndSettle();
        expect(run.ops.lyricsCleared, ['id-demo']);
        expect(run.ops.storageCleared, isEmpty);
        expect(find.text('Saved lyrics cleared'), findsOneWidget);
      });

      testWidgets('a source with a few bytes shows KB, not 0', (tester) async {
        final run = RunState(
          savedLyrics: const SavedLyricsStats(count: 1, bytes: 300),
        );
        await _pump(tester, run: run, size: size);
        expect(find.text('1 song · 1 KB'), findsOneWidget);
      });

      testWidgets('only "no lyrics" answers saved: says so, Clear works', (
        tester,
      ) async {
        final run = RunState(
          savedLyrics: const SavedLyricsStats(count: 0, bytes: 0, misses: 3),
        );
        await _pump(tester, run: run, size: size);
        expect(find.text('None yet · 3 songs without lyrics'), findsOneWidget);
        expect(_clearEnabled(tester, _clearLyrics), isTrue);
        await tester.tap(_clearLyrics);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Clear').last);
        await tester.pumpAndSettle();
        expect(run.ops.lyricsCleared, ['id-demo']);
      });

      testWidgets('lyrics found: the value is as before, misses unnamed', (
        tester,
      ) async {
        final run = RunState(
          savedLyrics: const SavedLyricsStats(count: 2, bytes: 2048, misses: 5),
        );
        await _pump(tester, run: run, size: size);
        expect(find.text('2 songs · 2 KB'), findsOneWidget);
        expect(find.textContaining('without lyrics'), findsNothing);
      });

      testWidgets('a music source with a lyrics script has the same row', (
        tester,
      ) async {
        final run = RunState(
          savedLyrics: const SavedLyricsStats(count: 4, bytes: 4096),
        );
        await _pump(
          tester,
          run: run,
          kind: 'streaming',
          lyricsScript: true,
          size: size,
        );
        expect(find.text('4 songs · 4 KB'), findsOneWidget);
        expect(_clearEnabled(tester, _clearLyrics), isTrue);
        // Between its own storage and the cache row, as the mockup draws it.
        double y(String t) => tester.getTopLeft(find.text(t)).dy;
        expect(
          y('Plugin’s own storage'),
          lessThan(y('Lyrics saved from this source')),
        );
        expect(
          y('Lyrics saved from this source'),
          lessThan(y('Track and cover cache')),
        );
        await tester.tap(_clearLyrics);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Clear').last);
        await tester.pumpAndSettle();
        expect(run.ops.lyricsCleared, ['id-demo']);
        expect(find.text('Saved lyrics cleared'), findsOneWidget);
      });

      testWidgets('a music source whose manifest is not read yet: no row', (
        tester,
      ) async {
        await _pump(
          tester,
          run: RunState(
            savedLyrics: const SavedLyricsStats(count: 4, bytes: 4096),
          ),
          kind: 'streaming',
          statusLoading: true,
          size: size,
        );
        expect(find.text('Lyrics saved from this source'), findsNothing);
        expect(find.text('Track and cover cache'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a music source with a lyrics script and nothing saved', (
        tester,
      ) async {
        await _pump(
          tester,
          run: RunState(),
          kind: 'streaming',
          lyricsScript: true,
          size: size,
        );
        expect(find.text('None yet'), findsOneWidget);
        expect(_clearEnabled(tester, _clearLyrics), isFalse);
      });

      testWidgets('a music source has the cache row, no saved lyrics', (
        tester,
      ) async {
        await _pump(tester, run: RunState(), kind: 'streaming', size: size);
        expect(find.text('Lyrics saved from this source'), findsNothing);
        final row = find.ancestor(
          of: find.text('Track and cover cache'),
          matching: find.byType(SetupRowFrame),
        );
        expect(
          find.descendant(of: row.first, matching: find.text('Coming soon')),
          findsOneWidget,
        );
      });

      testWidgets('the log row says the errors of today and opens the log', (
        tester,
      ) async {
        final run = RunState(
          errorsToday: 2,
          entries: [
            for (var i = 0; i < 6; i++)
              logEvent(
                ago: Duration(minutes: i),
                kind: i < 2 ? 'server' : 'ok',
              ),
          ],
        );
        await _pump(tester, run: run, size: size);
        expect(find.text('2 errors today · 6 entries'), findsOneWidget);
        await tester.ensureVisible(find.text('2 errors today · 6 entries'));
        await tester.tap(find.text('2 errors today · 6 entries'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Every time the plugin fails'),
          findsOneWidget,
        );
      });

      testWidgets('no failure today says "No errors"', (tester) async {
        await _pump(tester, run: RunState(), size: size);
        expect(find.text('No errors'), findsOneWidget);
      });
    });
  }
}
