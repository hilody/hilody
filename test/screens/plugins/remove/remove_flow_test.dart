import 'dart:async';

import 'package:flutter/widgets.dart' show BuildContext, Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/plugins/data/store/plugin_config_values.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart' show PluginRows;
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/plugins/state/plugin_store_providers.dart'
    show
        PluginConfigStatus,
        installedPluginsProvider,
        pluginConfigProvider,
        pluginConfigStatusProvider,
        pluginRowsProvider;
import 'package:hilody/src/plugins/state/chat_plugins_usable_provider.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_run_info_provider.dart';
import 'package:hilody/src/screens/plugins/remove/remove_flow.dart';
import 'package:material_ui/material_ui.dart' show FilledButton, SnackBar;

import '../support/install_fixtures.dart';
import '../support/page_fixtures.dart' show pageManifest, pageRow;
import '../support/run_fixtures.dart';

const _lyricsPreview = RemovePreview(
  installId: 'id-demo',
  name: 'Demo',
  author: 'someone',
  version: 3,
  kind: PluginKind.lyrics,
);

/// The manifest of the plugin as the remove flow reads it: with or without a
/// `lyrics` script.
Override _manifest({required bool lyricsScript}) =>
    pluginConfigStatusProvider.overrideWith((ref, id) {
      final base = pageManifest();
      return AsyncData(
        PluginConfigStatus(
          row: pageRow(kind: 'streaming'),
          manifest: PluginManifest(
            apiVersion: base.apiVersion,
            kind: base.kind,
            name: base.name,
            version: base.version,
            scripts: {
              for (final e in base.scripts.entries)
                if (e.key != 'lyrics') e.key: e.value,
              if (lyricsScript) 'music.lyrics': 'l.js',
            },
          ),
          data: const PluginConfigData(),
          missingRequired: const [],
        ),
      );
    });

/// The real status provider on a cold start, as when the removal is started
/// from the store list and nothing watches the plugin: the plugin list and
/// the stored config arrive a turn later, not at once.
class _Rows implements PluginRows {
  _Rows(this.manifest);

  final PluginManifest manifest;

  @override
  PluginManifest? manifestOf(PluginRow row) => manifest;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<Override> _coldStatus({required bool lyricsScript, Future<void>? gate}) {
  final base = pageManifest();
  final manifest = PluginManifest(
    apiVersion: base.apiVersion,
    kind: base.kind,
    name: base.name,
    version: base.version,
    scripts: {
      for (final e in base.scripts.entries)
        if (e.key != 'lyrics') e.key: e.value,
      if (lyricsScript) 'music.lyrics': 'l.js',
    },
  );
  return [
    installedPluginsProvider.overrideWith(
      (ref) => Stream.fromFuture(
        Future.delayed(Duration.zero, () => [pageRow(kind: 'streaming')]),
      ),
    ),
    pluginConfigProvider.overrideWith(
      (ref, id) => Stream.fromFuture(
        (gate ?? Future<void>.delayed(Duration.zero)).then(
          (_) => const PluginConfigData(),
        ),
      ),
    ),
    pluginRowsProvider.overrideWithValue(_Rows(manifest)),
  ];
}

const _sourcePreview = RemovePreview(
  installId: 'id-demo',
  name: 'Demo',
  author: 'someone',
  version: 3,
  kind: PluginKind.streaming,
);

void main() {
  for (final (name, size) in [('narrow', narrowWindow), ('wide', wideWindow)]) {
    group(name, () {
      testWidgets('asks first, naming the plugin and what goes', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Remove Demo?'), findsOneWidget);
        expect(find.text('someone · version 3'), findsOneWidget);
        expect(find.text('Will be removed'), findsOneWidget);
        expect(find.text('The plugin’s code'), findsOneWidget);
        expect(find.text('The plugin’s settings'), findsOneWidget);
        expect(find.text('The plugin’s log'), findsOneWidget);
        expect(find.text('Own storage (0 KB)'), findsOneWidget);
        expect(find.text('Kept'), findsNothing, reason: 'not a lyrics plugin');
        expect(ops.removed, isEmpty, reason: 'nothing before Remove');
      });

      testWidgets('names the size of the own storage that goes', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          overrides: RunState(storageBytes: 38 * 1024).overrides,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Own storage (38 KB)'), findsOneWidget);
      });

      testWidgets('a translate plugin lists the saved translations it leaves', (
        tester,
      ) async {
        for (final kind in [PluginKind.translate, PluginKind.aiTranslate]) {
          final ops = FakeInstallOps()
            ..preview = RemovePreview(
              installId: 'id-demo',
              name: 'Demo',
              author: 'someone',
              version: 3,
              kind: kind,
            );
          await pumpFlowHost(
            tester,
            ops: ops,
            size: size,
            onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
          );
          expect(find.text('Kept'), findsOneWidget);
          expect(
            find.text(
              'Saved translations, until you choose “Delete saved translations”',
            ),
            findsOneWidget,
          );
          expect(find.textContaining('lyrics'), findsNothing);
        }
      });

      testWidgets('a music source from a repository says its songs stay and '
          'play again after a reinstall', (tester) async {
        final ops = FakeInstallOps()
          ..preview = const RemovePreview(
            installId: 'id-demo',
            name: 'Demo',
            author: 'someone',
            version: 3,
            kind: PluginKind.streaming,
            fromRepository: true,
          );
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Kept'), findsOneWidget);
        expect(
          find.text(
            'Songs of this source in playlists, Favorites and history '
            '(they cannot play until it is installed again)',
          ),
          findsOneWidget,
        );
        expect(
          find.text('Covers already downloaded for those songs'),
          findsOneWidget,
        );
      });

      testWidgets('a view-only source has no song to keep', (tester) async {
        final ops = FakeInstallOps()
          ..preview = const RemovePreview(
            installId: 'id-demo',
            name: 'Demo',
            author: 'someone',
            version: 3,
            kind: PluginKind.streaming,
            viewOnly: true,
          );
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          overrides: [_manifest(lyricsScript: false)],
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Remove Demo?'), findsOneWidget);
        expect(find.text('Kept'), findsNothing);
      });

      testWidgets('a music source from a file or a link promises no replay', (
        tester,
      ) async {
        final ops = FakeInstallOps()
          ..preview = const RemovePreview(
            installId: 'id-demo',
            name: 'Demo',
            author: 'someone',
            version: 3,
            kind: PluginKind.streaming,
          );
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(
          find.text(
            'Songs of this source in playlists, Favorites and history '
            '(they no longer play, even after installing from a file again)',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('installed again'), findsNothing);
        expect(
          find.text('Covers already downloaded for those songs'),
          findsOneWidget,
        );
      });

      testWidgets('the Vietnamese lines are the drawn ones', (tester) async {
        final l10n = await AppLocalizations.delegate.load(const Locale('vi'));
        expect(
          l10n.pluginsRemoveKeepSongsAgain,
          'Bài của nguồn này trong playlist, Yêu thích và lịch sử '
          '(không phát được tới khi cài lại)',
        );
        expect(
          l10n.pluginsRemoveKeepSongs,
          'Bài của nguồn này trong playlist, Yêu thích và lịch sử '
          '(không phát được nữa, kể cả khi cài lại từ file)',
        );
        expect(l10n.pluginsRemoveKeepCovers, 'Ảnh bìa đã tải của các bài đó');
        expect(l10n.pluginsRemoveKeep, 'Vẫn giữ');
      });

      testWidgets('a metadata plugin leaves the saved song information', (
        tester,
      ) async {
        final ops = FakeInstallOps()
          ..preview = const RemovePreview(
            installId: 'id-demo',
            name: 'Demo',
            author: 'someone',
            version: 3,
            kind: PluginKind.metadata,
          );
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Kept'), findsOneWidget);
        expect(
          find.textContaining('Information filled in and saved to songs'),
          findsOneWidget,
        );
      });

      testWidgets('ai-chat removal lists conversations under Kept', (
        tester,
      ) async {
        final ops = FakeInstallOps()
          ..preview = const RemovePreview(
            installId: 'id-demo',
            name: 'Demo',
            author: 'someone',
            version: 3,
            kind: PluginKind.aiChat,
          );
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Kept'), findsOneWidget);
        expect(
          find.text(
            'Chats that used this plugin (readable; pick another plugin to continue)',
          ),
          findsOneWidget,
        );
      });

      testWidgets('ai-chat removal promises no chats without an engine', (
        tester,
      ) async {
        final ops = FakeInstallOps()
          ..preview = const RemovePreview(
            installId: 'id-demo',
            name: 'Demo',
            author: 'someone',
            version: 3,
            kind: PluginKind.aiChat,
          );
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          overrides: [chatPluginsUsableProvider.overrideWithValue(false)],
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Will be removed'), findsOneWidget);
        expect(find.text('Kept'), findsNothing);
      });

      testWidgets('a lyrics plugin lists the saved lyrics it leaves', (
        tester,
      ) async {
        final ops = FakeInstallOps()..preview = _lyricsPreview;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          overrides: RunState(
            savedLyrics: const SavedLyricsStats(count: 86, bytes: 5000),
          ).overrides,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Kept'), findsOneWidget);
        expect(
          find.text(
            'Saved lyrics of 86 songs and pinned lyrics from this source',
          ),
          findsOneWidget,
        );
        expect(
          find.text('The .lrc files written next to songs'),
          findsOneWidget,
        );
      });

      testWidgets(
        'a music source with a lyrics script adds one line at the end',
        (tester) async {
          final ops = FakeInstallOps()..preview = _sourcePreview;
          await pumpFlowHost(
            tester,
            ops: ops,
            size: size,
            overrides: [
              ...RunState(
                savedLyrics: const SavedLyricsStats(count: 12, bytes: 900),
              ).overrides,
              _manifest(lyricsScript: true),
            ],
            onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
          );
          final lines = [
            'Songs of this source in playlists, Favorites and history '
                '(they no longer play, even after installing from a file again)',
            'Covers already downloaded for those songs',
            'Saved lyrics of 12 songs and pinned lyrics from this source',
          ];
          for (final line in lines) {
            expect(find.text(line), findsOneWidget, reason: line);
          }
          // In this order, the new line last; never the .lrc line.
          final ys = [
            for (final l in lines) tester.getTopLeft(find.text(l)).dy,
          ];
          expect(ys, [...ys]..sort());
          expect(find.textContaining('.lrc'), findsNothing);
        },
      );

      testWidgets('removed from the store list (status not read yet)', (
        tester,
      ) async {
        final ops = FakeInstallOps()..preview = _sourcePreview;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          overrides: [
            ...RunState(
              savedLyrics: const SavedLyricsStats(count: 12, bytes: 900),
            ).overrides,
            ..._coldStatus(lyricsScript: true),
          ],
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(
          find.text(
            'Saved lyrics of 12 songs and pinned lyrics from this source',
          ),
          findsOneWidget,
        );
      });

      testWidgets('a second tap while the flow reads opens no second dialog', (
        tester,
      ) async {
        final ops = FakeInstallOps()..preview = _sourcePreview;
        final gate = Completer<void>();
        late BuildContext ctx;
        final results = <Future<bool>>[];
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          settle: false,
          overrides: [
            ...RunState().overrides,
            ..._coldStatus(lyricsScript: true, gate: gate.future),
          ],
          onTap: (c) {
            ctx = c;
            results.add(removePluginFlow(c, ops, 'id-demo'));
            results.add(removePluginFlow(c, ops, 'id-demo'));
          },
        );
        await tester.pump();
        expect(
          find.text('Remove Demo?'),
          findsNothing,
          reason: 'still reading',
        );
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Remove Demo?'), findsOneWidget);
        expect(
          await results[1],
          isFalse,
          reason: 'the second call did nothing',
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(await results[0], isFalse);
        // Released on the way out: it can be opened again.
        unawaited(removePluginFlow(ctx, ops, 'id-demo'));
        await tester.pumpAndSettle();
        expect(find.text('Remove Demo?'), findsOneWidget);
      });

      testWidgets('cold, a source without the script gets no line', (
        tester,
      ) async {
        final ops = FakeInstallOps()..preview = _sourcePreview;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          overrides: [
            ...RunState().overrides,
            ..._coldStatus(lyricsScript: false),
          ],
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.textContaining('lyrics'), findsNothing);
        expect(find.text('Remove Demo?'), findsOneWidget);
      });

      testWidgets('a music source with a lyrics script and nothing saved', (
        tester,
      ) async {
        final ops = FakeInstallOps()..preview = _sourcePreview;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          overrides: [...RunState().overrides, _manifest(lyricsScript: true)],

          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(
          find.text('Pinned lyrics from this source (if any)'),
          findsOneWidget,
        );
        expect(find.textContaining('Saved lyrics of'), findsNothing);
      });

      testWidgets('a music source without a lyrics script is unchanged', (
        tester,
      ) async {
        final ops = FakeInstallOps()..preview = _sourcePreview;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          overrides: [
            ...RunState(
              savedLyrics: const SavedLyricsStats(count: 12, bytes: 900),
            ).overrides,
            _manifest(lyricsScript: false),
          ],
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.textContaining('lyrics'), findsNothing);
      });

      testWidgets('a lyrics plugin with nothing saved still keeps pins', (
        tester,
      ) async {
        final ops = FakeInstallOps()..preview = _lyricsPreview;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          overrides: RunState().overrides,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(
          find.text('Pinned lyrics from this source (if any)'),
          findsOneWidget,
        );
        expect(find.textContaining('Saved lyrics of'), findsNothing);
      });

      testWidgets('Cancel removes nothing', (tester) async {
        final ops = FakeInstallOps();
        var before = 0;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => removePluginFlow(
            c,
            ops,
            'id-demo',
            onBeforeRemove: () => before++,
          ),
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(ops.removed, isEmpty);
        expect(before, 0);
        expect(find.text('Remove Demo?'), findsNothing);
      });

      testWidgets('Remove deletes, hooks the page first, and says so', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        final order = <String>[];
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) async {
            final done = await removePluginFlow(
              c,
              ops,
              'id-demo',
              onBeforeRemove: () => order.add('before:${ops.removed.length}'),
            );
            order.add('done:$done');
          },
        );
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
        expect(ops.removed, ['id-demo']);
        expect(order, ['before:0', 'done:true']);
        expect(find.text('Removed Demo'), findsOneWidget);
      });

      testWidgets('a failed delete says it could not remove', (tester) async {
        final ops = FakeInstallOps()..removeResult = RemoveResult.failed;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
        expect(find.text('Couldn’t remove Demo'), findsOneWidget);
      });

      testWidgets('a plugin that is gone opens no dialog', (tester) async {
        final ops = FakeInstallOps()..preview = null;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Remove Demo?'), findsNothing);
        expect(ops.removed, isEmpty);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('a failed read says so and opens no dialog', (tester) async {
        final ops = FakeInstallOps()..previewThrows = true;
        bool? gone;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) async => gone = await removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text("Couldn't complete the action"), findsOneWidget);
        expect(find.text('Remove Demo?'), findsNothing);
        expect(ops.removed, isEmpty);
        expect(gone, isFalse);
      });

      testWidgets('a plugin with no author says so at 200 % text', (
        tester,
      ) async {
        final ops = FakeInstallOps()
          ..preview = const RemovePreview(
            installId: 'id-demo',
            name: 'Demo',
            author: '',
            version: 3,
            kind: null,
          );
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
        );
        expect(find.text('Unknown author · version 3'), findsOneWidget);
      });
    });
  }
  testWidgets('Vietnamese says Gỡ for removing a plugin, Xoá for its data', (
    tester,
  ) async {
    final ops = FakeInstallOps();
    await pumpFlowHost(
      tester,
      ops: ops,
      locale: const Locale('vi'),
      onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
    );
    expect(find.text('Gỡ “Demo”?'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Gỡ'), findsOneWidget);
    // The box lists files that are deleted: still "xoá".
    expect(find.text('Sẽ bị xoá'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Gỡ'));
    await tester.pumpAndSettle();
    expect(ops.removed, ['id-demo']);
    expect(find.text('Đã gỡ “Demo”'), findsOneWidget);
  });

  testWidgets('Vietnamese failure and tooltip say gỡ', (tester) async {
    final ops = FakeInstallOps()..removeResult = RemoveResult.failed;
    await pumpFlowHost(
      tester,
      ops: ops,
      locale: const Locale('vi'),
      onTap: (c) => removePluginFlow(c, ops, 'id-demo'),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Gỡ'));
    await tester.pumpAndSettle();
    expect(find.text('Không gỡ được Demo'), findsOneWidget);
    final vi = await AppLocalizations.delegate.load(const Locale('vi'));
    expect(vi.pluginsRemoveTooltip('Demo'), 'Gỡ Demo');
    expect(vi.pluginsReasonKindChange, contains('Hãy gỡ plugin'));
    expect(vi.pluginsPageBrokenBodyFile, contains('hãy gỡ rồi cài file mới'));
    expect(vi.pluginsReasonOtherOrigin('x'), contains('hãy gỡ plugin đã cài'));
  });
}
