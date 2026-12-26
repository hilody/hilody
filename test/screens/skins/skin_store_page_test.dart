import 'dart:async';
import 'dart:ui' show Size, Tristate;

import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/plugins/data/install/update_downloads.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/skins/catalog_skin_entry.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';
import 'package:hilody/src/plugins/state/update_downloads_provider.dart';
import 'package:hilody/src/screens/plugins/repos/repo_suggestions.dart';
import 'package:hilody/src/screens/plugins/repos/repositories_page.dart';
import 'package:hilody/src/screens/plugins/updates/update_failures.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_page.dart';
import 'package:hilody/src/screens/skins/skin_paths.dart';
import 'package:hilody/src/screens/skins/store/skin_store_card.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, SnackBar, TextButton, TextField;

import '../../plugins/fixtures/lyrics_parts.dart';
import '../../support/fake_document_picker.dart';
import '../../support/icon_button_finders.dart';
import '../../support/memory_settings_store.dart';
import '../settings/support/settings_host.dart';
import 'support/skin_store_fixtures.dart';

const _hilodyRepo = RepoView(
  id: 1,
  name: 'Hilody',
  url: hilodySkinsRepoUrl,
  pluginCount: 0,
  skinCount: 3,
);

const _communityRepo = RepoView(
  id: 2,
  name: 'Community Skins',
  url: 'https://skins.example.org/skins.json',
  pluginCount: 0,
  skinCount: 1,
);

List<SkinStoreItem> _sampleItems() => [
  skinStoreItemOf(
    1,
    id: 'vinyl',
    name: 'Vinyl',
    state: SkinStoreItemState.updateAvailable,
    author: 'hilody',
    version: 2,
    installedVersion: 1,
    size: 4096,
  ),
  skinStoreItemOf(
    2,
    id: 'neon',
    name: 'Neon',
    state: SkinStoreItemState.installed,
    author: 'hilody',
    size: 2048,
  ),
  skinStoreItemOf(
    3,
    id: 'aurora',
    name: 'Aurora',
    state: SkinStoreItemState.notInstalled,
    author: 'maya',
    size: 10240,
    sourceRepoId: 2,
    sourceRepoName: 'Community Skins',
    sourceRepoUrl: 'https://skins.example.org/skins.json',
  ),
];

class _Downloads extends UpdateDownloads {
  final cancelled = <String>[];

  @override
  void cancel(String id) => cancelled.add(id);
}

class _Failures extends UpdateFailures {
  _Failures(this.lines);

  final Map<String, String> lines;

  @override
  Map<String, String> build() => lines;
}

void main() {
  group('normal store & layout', () {
    for (final (label, size, expectedCols) in [
      ('mobile', const Size(412, 915), 2),
      ('desktop', const Size(1400, 900), 4),
    ]) {
      testWidgets(
        '$label: sections, card lines, Hilody vs external attribution, in-use badge, footer',
        (tester) async {
          final store = MemorySettingsStore();
          await store.write(
            seekStyleChoiceSetting.key,
            SkinSeekStyle(skinInstallIdOf(2)).wire,
          );
          final fixture = SkinStoreFixture(
            repos: const [_hilodyRepo, _communityRepo],
            items: _sampleItems(),
          );
          await pumpSkinStore(tester, fixture, size: size, store: store);

          expect(find.text('Skin store'), findsOneWidget);
          expect(find.text('Updates (1)'), findsOneWidget);
          expect(find.text('Update all (1)'), findsOneWidget);
          expect(find.text('Installed (1)'), findsOneWidget);
          expect(find.text('Available (1)'), findsOneWidget);

          // In-use card shows "In use" and check badge.
          expect(find.text('Neon'), findsOneWidget);
          expect(find.text('In use'), findsOneWidget);
          expect(find.byIcon(KIcons.check), findsOneWidget);

          // Hilody skin omits "From Hilody", external repo shows "From Community Skins".
          expect(find.textContaining('From Hilody'), findsNothing);
          expect(find.text('maya · From Community Skins'), findsOneWidget);
          expect(find.text('10 KB'), findsOneWidget);

          // Grid column count matches shell.
          final columns = KStoreGrid.columnsFor(
            label == 'desktop' ? FormFactor.desktop : FormFactor.mobile,
            largeText: false,
          );
          expect(columns, expectedCols);

          // Data-only footer text is present (scroll down on tall layouts).
          final footer = find.textContaining(
            'Skins are data only (skin.json and images)',
          );
          if (footer.evaluate().isEmpty) {
            await tester.drag(find.byType(KPage), const Offset(0, -600));
            await tester.pumpAndSettle();
          }
          expect(footer, findsOneWidget);
        },
      );
    }

    for (final (label, size) in [
      ('mobile', const Size(412, 915)),
      ('desktop', const Size(1400, 900)),
    ]) {
      testWidgets('$label: 200 % text scale lays out cards without overflow', (
        tester,
      ) async {
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo, _communityRepo],
          items: _sampleItems(),
        );
        await pumpSkinStore(tester, fixture, size: size, textScale: 2.0);
        expect(tester.takeException(), isNull);
        expect(find.text('Vinyl'), findsOneWidget);
      });
    }
  });

  group('updates', () {
    testWidgets('in-place update button updates skin and shows SnackBar', (
      tester,
    ) async {
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: _sampleItems(),
      );
      await pumpSkinStore(tester, fixture);

      await tester.tap(byIconButton('Update Vinyl'));
      await tester.pumpAndSettle();

      expect(fixture.skinOps.updatedIds, [skinInstallIdOf(1)]);
      expect(find.text('Updated Vinyl.'), findsOneWidget);
    });

    testWidgets(
      'Update all button updates all eligible skins and reports count',
      (tester) async {
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: _sampleItems(),
        );
        fixture.skinOps.onUpdateAll = () async => SkinUpdateAllState(
          done: 1,
          total: 1,
          outcomes: [
            SkinUpdateOutcome(
              skinInstallIdOf(1),
              'Vinyl',
              SkinInstalled(skinInstallIdOf(1), InstallOutcome.updated),
            ),
          ],
        );
        await pumpSkinStore(tester, fixture);

        await tester.tap(find.widgetWithText(TextButton, 'Update all (1)'));
        await tester.pumpAndSettle();

        expect(fixture.skinOps.updateAllCalls, 1);
        expect(find.text('Updated 1 skin.'), findsOneWidget);
      },
    );
  });

  group('in-place update state', () {
    final vinyl = skinInstallIdOf(1);
    const line = 'Couldn’t update: network error';
    const failed = SkinInstallPrepareFailed(
      DownloadFailed(FetchFailure(FetchFailureKind.network)),
    );
    const cancelled = SkinInstallPrepareFailed(PrepareCancelled());

    SkinStoreFixture store([List<SkinStoreItem>? items]) => SkinStoreFixture(
      repos: const [_hilodyRepo],
      items: items ?? _sampleItems(),
    );

    testWidgets('a downloading card shows the share and cancels its id', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final downloads = _Downloads();
      addTearDown(downloads.dispose);
      await pumpSkinStore(
        tester,
        store(),
        extraOverrides: [
          updateDownloadsProvider.overrideWithValue(downloads),
          updateProgressProvider.overrideWith(
            (_) => Stream.value({
              vinyl: const DownloadProgress.downloading(512, 1024),
            }),
          ),
        ],
      );
      await tester.pump();
      // Read out on its own, not swallowed by the card.
      expect(find.bySemanticsLabel(RegExp('^Downloading 50')), findsOneWidget);
      await tester.tap(byIconButton('Cancel download of Vinyl'));
      expect(downloads.cancelled, [vinyl]);
      handle.dispose();
    });

    testWidgets('a failed update shows the red line and retry', (tester) async {
      final fixture = store();
      fixture.skinOps.onUpdate = (_) async => failed;
      await pumpSkinStore(tester, fixture);

      await tester.tap(byIconButton('Update Vinyl'));
      await tester.pumpAndSettle();
      expect(find.text(line), findsOneWidget);
      await tester.tap(byIconButton('Try again: Vinyl'));
      await tester.pumpAndSettle();
      expect(fixture.skinOps.updatedIds, [vinyl, vinyl]);
    });

    testWidgets('a kept error never turns the remove button into retry', (
      tester,
    ) async {
      final items = [
        skinStoreItemOf(
          1,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        ),
      ];
      await pumpSkinStore(
        tester,
        store(items),
        extraOverrides: [
          updateFailuresProvider.overrideWith(() => _Failures({vinyl: line})),
        ],
      );
      expect(find.text(line), findsNothing);
      expect(byIconButton('Remove Vinyl'), findsOneWidget);
    });

    testWidgets('a cancelled update says nothing', (tester) async {
      final fixture = store();
      fixture.skinOps.onUpdate = (_) async => cancelled;
      await pumpSkinStore(tester, fixture);

      await tester.tap(byIconButton('Update Vinyl'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(byIconButton('Update Vinyl'), findsOneWidget);
    });

    testWidgets('Update all writes each card as its item ends', (tester) async {
      final run = Completer<SkinUpdateAllState>();
      final fixture = store();
      fixture.skinOps
        ..onUpdate = ((_) async => failed)
        ..onUpdateAll = (() => run.future);
      await pumpSkinStore(tester, fixture);
      await tester.tap(byIconButton('Update Vinyl'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(find.widgetWithText(TextButton, 'Update all (1)'));
      await tester.pump();

      fixture.skinOps.onItemStart!(vinyl);
      await tester.pumpAndSettle();
      expect(find.text(line), findsNothing);
      fixture.skinOps.onItemDone!(vinyl, failed);
      await tester.pumpAndSettle();
      expect(find.text(line), findsOneWidget);
      expect(byIconButton('Try again: Vinyl'), findsOneWidget);
      fixture.skinOps.onItemStart!(vinyl);
      fixture.skinOps.onItemDone!(vinyl, cancelled);
      await tester.pumpAndSettle();
      expect(find.text(line), findsNothing);
      run.complete(
        SkinUpdateAllState(
          done: 1,
          total: 1,
          outcomes: [SkinUpdateOutcome(vinyl, 'Vinyl', cancelled)],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('Update all skips a skin already on the newest version', (
      tester,
    ) async {
      const newest = SkinInstallRefused(InstallFailure.noNewerVersion);
      final run = Completer<SkinUpdateAllState>();
      final fixture = store();
      fixture.skinOps.onUpdateAll = () => run.future;
      await pumpSkinStore(tester, fixture);
      await tester.tap(find.widgetWithText(TextButton, 'Update all (1)'));
      await tester.pump();

      fixture.skinOps.onItemDone!(vinyl, newest);
      await tester.pumpAndSettle();
      expect(find.textContaining('Couldn’t update'), findsNothing);
      run.complete(
        SkinUpdateAllState(
          done: 1,
          total: 1,
          outcomes: [SkinUpdateOutcome(vinyl, 'Vinyl', newest)],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a card only marked as updating says it is installing', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSkinStore(
        tester,
        SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: _sampleItems(),
          activity: SkinActivitySnapshot(updating: {vinyl}),
        ),
        // The ring spins for as long as the card is marked.
        reduceMotion: true,
      );
      await tester.pump();
      expect(find.text('Installing…'), findsOneWidget);
      expect(byIconButton('Update Vinyl'), findsNothing);
      handle.dispose();
    });

    for (final (shell, size) in [
      ('mobile', const Size(412, 915)),
      ('desktop', const Size(1400, 900)),
    ]) {
      for (final running in [true, false]) {
        testWidgets(
          '$shell: 200 % text, ${running ? 'running' : 'failed'} card fits',
          (tester) async {
            await pumpSkinStore(
              tester,
              store(),
              size: size,
              textScale: 2,
              extraOverrides: [
                updateProgressProvider.overrideWith(
                  (_) => Stream.value({
                    if (running)
                      vinyl: const DownloadProgress.downloading(
                        5242880,
                        10485760,
                      ),
                  }),
                ),
                updateFailuresProvider.overrideWith(
                  () => _Failures({vinyl: '$line, and a much longer reason'}),
                ),
              ],
            );
            await tester.pump(const Duration(milliseconds: 500));
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('offline & loading', () {
    testWidgets('offline shows only installed skins + Retry notice', (
      tester,
    ) async {
      final fixture = SkinStoreFixture(
        repos: const [
          RepoView(
            id: 1,
            name: 'Hilody',
            url: hilodySkinsRepoUrl,
            pluginCount: 0,
            skinCount: 3,
            errorKind: 'network',
          ),
        ],
        items: _sampleItems(),
      );
      await pumpSkinStore(tester, fixture);

      expect(
        find.text('No network connection. Showing installed skins only.'),
        findsOneWidget,
      );
      // Installed skins stay visible; uninstalled Aurora is hidden.
      expect(find.text('Neon'), findsOneWidget);
      expect(find.text('Aurora'), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(fixture.storeOps.refreshAlls, 1);
    });

    testWidgets('loading shows placeholder cards', (tester) async {
      final fixture = SkinStoreFixture(loading: true);
      await pumpSkinStore(tester, fixture);
      expect(find.byType(SkinStorePlaceholderCard), findsWidgets);
    });
  });

  group('empty store with Hilody suggestion', () {
    testWidgets(
      'empty store shows Add repository button, only the skin suggestion below '
      'it, and adds via normal path',
      (tester) async {
        final fixture = SkinStoreFixture(suggestions: builtInSuggestedRepos);
        await pumpSkinStore(tester, fixture);

        expect(find.text('No repository yet'), findsOneWidget);
        final addBtn = find.widgetWithText(FilledButton, 'Add repository');
        final suggestion = find.byType(RepoSuggestionRow);
        expect(addBtn, findsOneWidget);
        expect(suggestion, findsOneWidget);
        expect(find.text('Hilody skin'), findsOneWidget);
        expect(find.textContaining('add the suggestion'), findsOneWidget);

        // Suggestion row sits strictly BELOW [Add repository].
        expect(
          tester.getTopLeft(suggestion).dy,
          greaterThan(tester.getBottomLeft(addBtn).dy),
        );

        // Opening Add repository dialog shows NO suggestion inside it.
        await tester.tap(addBtn);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        // Only the background store's suggestion exists; dialog has none.
        expect(
          find.descendant(
            of: find.byType(TextField),
            matching: find.text('Hilody skin'),
          ),
          findsNothing,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        await tester.tap(suggestion);
        await tester.pumpAndSettle();
        expect(fixture.storeOps.added, [hilodySkinsRepoUrl]);
      },
    );

    testWidgets('no suggestion: the body does not point below', (tester) async {
      await pumpSkinStore(tester, SkinStoreFixture());
      expect(
        find.text(
          'Skins come from repositories: lists published by skin makers. '
          'Add a repository you trust.',
        ),
        findsOneWidget,
      );
      expect(find.text('Suggested'), findsNothing);
    });

    testWidgets('a plugins-only repository: no repository with skins', (
      tester,
    ) async {
      await pumpSkinStore(
        tester,
        SkinStoreFixture(
          repos: const [
            RepoView(id: 1, name: 'Plugins', url: 'a', pluginCount: 3),
          ],
        ),
      );
      expect(find.text('No repository with skins yet'), findsOneWidget);
    });

    testWidgets('empty repositories still lists installed skins below', (
      tester,
    ) async {
      final fixture = SkinStoreFixture(
        suggestions: builtInSuggestedRepos,
        items: [
          skinStoreItemOf(
            2,
            id: 'neon',
            name: 'Neon',
            state: SkinStoreItemState.installed,
            sourceRepoId: null,
            sourceRepoName: null,
            sourceRepoUrl: null,
          ),
        ],
      );
      await pumpSkinStore(tester, fixture);

      expect(find.text('No repository yet'), findsOneWidget);
      expect(find.byType(RepoSuggestionRow), findsOneWidget);
      expect(find.text('Installed (1)'), findsOneWidget);
      expect(find.text('Neon'), findsOneWidget);
    });
  });

  group('filter & dot', () {
    testWidgets('filter sheet shows Seek bar only, activates dot, and resets', (
      tester,
    ) async {
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo, _communityRepo],
        items: _sampleItems(),
      );
      await pumpSkinStore(tester, fixture);

      // Initially no active filter dot.
      final filterBtn = find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Filter',
      );
      expect(tester.widget<KIconButton>(filterBtn).badgeDot, isFalse);

      await tester.tap(filterBtn);
      await tester.pumpAndSettle();

      // Only Seek bar under Skin type (no Cover / App).
      expect(find.text('Skin type'), findsOneWidget);
      expect(find.text('Seek bar'), findsOneWidget);
      expect(find.text('Cover'), findsNothing);
      expect(find.text('App'), findsNothing);
      expect(find.text('Showing 3 skins'), findsOneWidget);

      // Filter by author "maya".
      await tester.tap(find.text('maya'));
      await tester.pumpAndSettle();
      expect(find.text('Showing 1 skin'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await tester.pumpAndSettle();

      // Filter dot is now active; only Aurora shows.
      expect(tester.widget<KIconButton>(filterBtn).badgeDot, isTrue);
      expect(find.text('Aurora'), findsOneWidget);
      expect(find.text('Neon'), findsNothing);

      // Re-open and Reset clears dot.
      await tester.tap(filterBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Reset'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await tester.pumpAndSettle();

      expect(tester.widget<KIconButton>(filterBtn).badgeDot, isFalse);
      expect(find.text('Neon'), findsOneWidget);
    });
  });

  group('broken preview & card actions', () {
    testWidgets(
      'missing preview shows empty tile with icon and still opens Preview',
      (tester) async {
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [
            skinStoreItemOf(
              2,
              id: 'neon',
              name: 'Neon',
              state: SkinStoreItemState.installed,
              includePreviewUrl: false,
            ),
          ],
          previewBytes: const {},
        );
        await pumpSkinStore(tester, fixture);

        expect(find.byIcon(KIcons.imageOff), findsOneWidget);
        await tester.tap(find.text('Neon'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(SkinPreviewPage), findsOneWidget);
      },
    );

    testWidgets(
      'trash icon asks confirmation before removing and resets active style',
      (tester) async {
        final store = MemorySettingsStore();
        await store.write(
          seekStyleChoiceSetting.key,
          SkinSeekStyle(skinInstallIdOf(2)).wire,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: _sampleItems(),
        );
        final harness = await pumpSkinStore(tester, fixture, store: store);

        await tester.tap(byIconButton('Remove Neon'));
        await tester.pumpAndSettle();
        expect(find.text('Remove Neon?'), findsOneWidget);

        // Cancel does not remove.
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(fixture.skinOps.removedIds, isEmpty);

        // Confirm removes and resets style to Bars.
        await tester.tap(byIconButton('Remove Neon'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
        await tester.pumpAndSettle();
        expect(fixture.skinOps.removedIds, [skinInstallIdOf(2)]);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.bars),
        );
      },
    );
  });

  group('menu: file install & repositories', () {
    testWidgets('Install from .zip file picks file and opens Preview', (
      tester,
    ) async {
      final picker = FakeDocumentPicker()
        ..onOpen = (_) async =>
            const PickedDocument(handle: 'h1', name: 'custom.zip');
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: _sampleItems(),
        picker: picker,
      );
      await pumpSkinStore(tester, fixture);

      await tester.tap(byIconButton('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Install from .zip file…'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(picker.opens, 1);
      expect(fixture.skinOps.preparedFiles.single.name, 'custom.zip');
      expect(find.byType(SkinPreviewPage), findsOneWidget);
    });

    testWidgets(
      'Repositories menu item opens shared RepositoriesPage from skins',
      (tester) async {
        final fixture = SkinStoreFixture(
          suggestions: builtInSuggestedRepos,
          repos: const [],
          items: [
            skinStoreItemOf(
              2,
              id: 'neon',
              name: 'Neon',
              state: SkinStoreItemState.installed,
              sourceRepoId: null,
              sourceRepoName: null,
              sourceRepoUrl: null,
            ),
          ],
        );
        await pumpSkinStore(tester, fixture);

        await tester.tap(byIconButton('More options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Repositories (0)'));
        await tester.pumpAndSettle();

        expect(find.byType(RepositoriesPage), findsOneWidget);
        expect(find.byKey(const ValueKey(hilodySkinsRepoUrl)), findsOneWidget);
        expect(find.byType(RepoSuggestionRow), findsNWidgets(3));
      },
    );
  });

  group('a11y', () {
    testWidgets(
      'cards expose name, state, selected semantics and action tooltips',
      (tester) async {
        final handle = tester.ensureSemantics();
        final store = MemorySettingsStore();
        await store.write(
          seekStyleChoiceSetting.key,
          SkinSeekStyle(skinInstallIdOf(2)).wire,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo, _communityRepo],
          items: _sampleItems(),
        );
        await pumpSkinStore(tester, fixture, store: store);

        final neonSemantics = find.bySemanticsLabel('Neon, In use. Preview');
        expect(neonSemantics, findsOneWidget);
        expect(
          tester.getSemantics(neonSemantics).flagsCollection.isSelected,
          Tristate.isTrue,
        );
        expect(find.bySemanticsLabel('Remove Neon'), findsOneWidget);
        expect(find.bySemanticsLabel('Update Vinyl'), findsOneWidget);
        expect(find.bySemanticsLabel('Install Aurora'), findsOneWidget);
        handle.dispose();
      },
    );

    testWidgets(
      'mobile card action buttons meet 48x48 touch target on 412x915 screen',
      (tester) async {
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo, _communityRepo],
          items: _sampleItems(),
        );
        await pumpSkinStore(tester, fixture, size: const Size(412, 915));

        for (final tooltip in [
          'Remove Neon',
          'Update Vinyl',
          'Install Aurora',
        ]) {
          final size = tester.getSize(byIconButton(tooltip));
          expect(size.width, greaterThanOrEqualTo(KLayout.minTarget));
          expect(size.height, greaterThanOrEqualTo(KLayout.minTarget));
        }
      },
    );

    testWidgets('desktop card action button is one desktop target', (
      tester,
    ) async {
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo, _communityRepo],
        items: _sampleItems(),
      );
      await pumpSkinStore(tester, fixture, size: const Size(1400, 900));

      final desktopSize = tester.getSize(byIconButton('Remove Neon'));
      expect(desktopSize, const Size.square(KLayout.minTargetDesktop));
    });

    testWidgets(
      'catalog preview request passes catalog size and sha256 to bust cache on updates',
      (tester) async {
        const expectedSha =
            'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
        final previewUrl = Uri.parse('https://skins.example/aurora-light.png');
        final entry = CatalogSkinEntry(
          id: 'aurora',
          name: 'Aurora',
          version: 2,
          schema: 1,
          parts: const ['seekbar'],
          path: Uri.parse('https://skins.example/aurora.zip'),
          size: 9876,
          sha256: expectedSha,
          preview: {'seekbar': CatalogSkinPreview(light: previewUrl)},
        );
        final item = SkinStoreItem(
          installId: skinInstallIdOf(3),
          id: 'aurora',
          name: 'Aurora',
          author: 'maya',
          description: 'Desc',
          version: 2,
          parts: const ['seekbar'],
          state: SkinStoreItemState.notInstalled,
          size: 9876,
          sourceRepoId: 2,
          sourceRepoName: 'Community Skins',
          sourceRepoUrl: 'https://skins.example.org/skins.json',
          catalogEntry: entry,
          preview: CatalogSkinPreview(light: previewUrl),
        );
        final keys = <({int repoId, Uri url, String? sha256, int? size})>[];
        final fixture = SkinStoreFixture(
          repos: const [_communityRepo],
          items: [item],
          onCatalogPreviewKey: keys.add,
        );
        await pumpSkinStore(tester, fixture);

        expect(keys, hasLength(1));
        expect(keys.single.size, 9876);
        expect(keys.single.sha256, expectedSha);
      },
    );
  });

  group('lyrics part', () {
    SkinStoreItem skin(int n, String name, List<String> parts) => SkinStoreItem(
      installId: skinInstallIdOf(n),
      id: name,
      name: name,
      author: '',
      description: '',
      version: 1,
      parts: parts,
      state: SkinStoreItemState.notInstalled,
    );
    SkinStoreFixture store() => SkinStoreFixture(
      repos: const [_communityRepo],
      items: [
        skin(1, 'Bar', const ['seekbar']),
        skin(2, 'Letters', const ['lyrics']),
        skin(3, 'Garden', const ['lyrics', 'seekbar']),
      ],
    );

    // A new page each time, as a push from a settings page makes one.
    Future<void> open(
      WidgetTester tester,
      SettingsHarness h,
      String part,
    ) async {
      h.router.go(SettingsPaths.root);
      await tester.pumpAndSettle();
      h.router.go(SkinPaths.storeFor(part));
      await tester.pumpAndSettle();
    }

    testWidgets('opened for lyrics it shows the lyrics skins, a pair with '
        'both parts named', (tester) async {
      final h = await pumpSkinStore(tester, store());
      await open(tester, h, 'lyrics');

      expect(find.text('Letters'), findsOneWidget);
      expect(find.text('Garden'), findsOneWidget);
      expect(find.text('Bar'), findsNothing);
      expect(find.textContaining('Lyrics + seek bar'), findsOneWidget);

      await open(tester, h, 'seekbar');
      expect(find.text('Letters'), findsNothing);
      expect(find.text('Bar'), findsOneWidget);
    });

    testWidgets('while the app cannot draw it there is no lyrics filter', (
      tester,
    ) async {
      hideLyricsPart();
      final h = await pumpSkinStore(tester, store());
      await open(tester, h, 'lyrics');
      expect(find.text('Bar'), findsOneWidget);
      expect(find.text('Letters'), findsNothing);
      expect(find.textContaining('Lyrics + seek bar'), findsNothing);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is KIconButton && w.tooltip == 'Filter',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Seek bar'), findsOneWidget);
      expect(find.text('Lyrics'), findsNothing);
    });
  });
}
