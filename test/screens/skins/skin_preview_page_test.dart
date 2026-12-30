import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_rules.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_page.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_panel.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_stage_area.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_target.dart';
import 'package:hilody/src/screens/skins/skin_paths.dart';
import 'package:hilody/src/screens/skins/store/skin_store_card.dart';
import 'package:hilody/src/shell/state/nav_history.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, Navigator, TextButton, Tooltip;

import '../../support/async_settle.dart';
import '../../support/icon_button_finders.dart';
import '../../support/memory_settings_store.dart';
import '../../support/suggested_repos.dart';
import 'support/skin_store_fixtures.dart';

const _hilodyRepo = RepoView(
  id: 1,
  name: 'Hilody',
  url: hilodySkinsRepoUrl,
  pluginCount: 0,
  skinCount: 3,
);

SkinWarnings _manyWarnings(int count) {
  final collector = SkinWarningCollector();
  for (var i = 0; i < count; i++) {
    collector.add(
      SkinWarning(
        path: 'seekbar.field$i',
        problem: SkinWarningProblem.outOfRange,
        min: 0,
        max: 16,
        fallback: SkinWarningFallback.value,
        replacement: 16,
      ),
    );
  }
  return collector.build();
}

typedef _Prepared = Result<HeldSkinPackage, PrepareFailure>;

HeldSkinPackage _broken() => sampleHeldSkin(
  token: 'held-broken',
  problems: const [
    SkinDecodeFailed(
      SkinDecodeProblem(asset: 'assets/t.png', reason: 'decode'),
    ),
  ],
);

/// Preview of a catalog skin whose download the test drives.
Future<
  ({
    FakeSkinOps ops,
    GoRouter router,
    StreamController<PrepareProgress> events,
    Completer<_Prepared> gate,
  })
>
_pumpLoading(
  WidgetTester tester, {
  double textScale = 1,
  Size size = const Size(412, 915),
}) async {
  final aurora = skinStoreItemOf(
    3,
    id: 'aurora',
    name: 'Aurora',
    state: SkinStoreItemState.notInstalled,
  );
  final events = StreamController<PrepareProgress>.broadcast();
  addTearDown(events.close);
  final gate = Completer<_Prepared>();
  final fixture = SkinStoreFixture(repos: const [_hilodyRepo], items: [aurora]);
  fixture.skinOps
    ..progress = events.stream
    ..onPrepareRepo = (_, _) => gate.future;
  final harness = await pumpSkinPreview(
    tester,
    fixture,
    target: CatalogSkinPreviewTarget(aurora),
    textScale: textScale,
    size: size,
  );
  return (
    ops: fixture.skinOps,
    router: harness.router,
    events: events,
    gate: gate,
  );
}

void main() {
  testWidgets('a scene skin is tried with its pictures', (tester) async {
    final load = await _pumpLoading(tester);
    final package = (readSkinPackage(
      File('test/plugins/fixtures/skins/scene.zip').readAsBytesSync(),
    ) as Ok<SkinPackage, PackageProblem>).value;
    load.gate.complete(Ok(sampleHeldSkin(package: package)));
    final bar = find.byType(KFlatStyledSeekBar);
    await pumpUntil(
      tester,
      () =>
          bar.evaluate().isNotEmpty &&
          tester.widget<KFlatStyledSeekBar>(bar).skin?.skin.scene != null,
      what: 'the scene on the preview bar',
    );
  });

  group('button states & Use / Undo', () {
    testWidgets(
      'installed not in use: Use sets skin style and Undo restores previous',
      (tester) async {
        final neon = skinStoreItemOf(
          2,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon],
        );
        final harness = await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
        );

        // Sample Now Playing uses popular English sample song.
        expect(find.text('Shape of You'), findsOneWidget);
        expect(find.text('Ed Sheeran'), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Use'), findsOneWidget);
        expect(byIconButton('Remove skin'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Use'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(
          harness.container.read(seekStyleChoiceProvider),
          SkinSeekStyle(neon.installId),
        );
        expect(find.text('Using Neon.'), findsOneWidget);

        // Undo restores Bars.
        await tester.tap(find.text('Undo'));
        await tester.pump();
        expect(
          harness.container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.bars),
        );
      },
    );

    testWidgets('seeking on the preview bar moves the pretend clock', (
      tester,
    ) async {
      final neon = skinStoreItemOf(
        2,
        id: 'neon',
        name: 'Neon',
        state: SkinStoreItemState.installed,
      );
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: [neon],
      );
      await pumpSkinPreview(
        tester,
        fixture,
        target: InstalledSkinPreviewTarget(neon.installId),
        reduceMotion: true,
      );

      // Pretend track starts at 32 % of 3:45 = 1:12.
      expect(find.text('1:12'), findsOneWidget);
      expect(find.text('3:45'), findsOneWidget);

      // Tap near the right end of the waveform seek bar to seek forward.
      final bar = find.byType(KWaveformSeekBar);
      final rect = tester.getRect(bar);
      await tester.tapAt(rect.centerRight - const Offset(16, 0));
      await tester.pump();

      expect(find.text('1:12'), findsNothing);
    });

    testWidgets(
      'installed and in use: disabled In use button + header trash removes',
      (tester) async {
        final neon = skinStoreItemOf(
          2,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final store = MemorySettingsStore();
        await store.write(
          seekStyleChoiceSetting.key,
          SkinSeekStyle(neon.installId).wire,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon],
        );
        await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
          store: store,
        );

        final inUseBtn = find.widgetWithText(FilledButton, 'In use');
        expect(inUseBtn, findsOneWidget);
        expect(tester.widget<FilledButton>(inUseBtn).onPressed, isNull);

        await tester.tap(byIconButton('Remove skin'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        // The page leaves a frame after the dialog is gone.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(fixture.skinOps.removedIds, [neon.installId]);
        expect(find.byType(SkinPreviewPage), findsNothing);
      },
    );

    testWidgets('mobile header remove button meets 48x48 touch target', (
      tester,
    ) async {
      final neon = skinStoreItemOf(
        2,
        id: 'neon',
        name: 'Neon',
        state: SkinStoreItemState.installed,
      );
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: [neon],
      );
      await pumpSkinPreview(
        tester,
        fixture,
        target: InstalledSkinPreviewTarget(neon.installId),
        size: const Size(412, 915),
        reduceMotion: true,
      );

      final size = tester.getSize(byIconButton('Remove skin'));
      expect(size.width, greaterThanOrEqualTo(KLayout.minTarget));
      expect(size.height, greaterThanOrEqualTo(KLayout.minTarget));
    });

    testWidgets(
      'remove flow shows SnackBar on failure and safely finishes after preview closes (07-05 / 07-R06)',
      (tester) async {
        final neon = skinStoreItemOf(
          2,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final store = MemorySettingsStore();
        await store.write(
          seekStyleChoiceSetting.key,
          SkinSeekStyle(neon.installId).wire,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon],
        );

        // 1. Failed removal shows failure SnackBar and keeps Preview open.
        fixture.skinOps.onRemove = (_) async => RemoveResult.failed;
        final harness = await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
          store: store,
          reduceMotion: true,
        );

        await tester.tap(byIconButton('Remove skin'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
        await tester.pumpAndSettle();

        expect(find.text("Couldn't remove Neon."), findsOneWidget);
        expect(find.byType(SkinPreviewPage), findsOneWidget);

        // 2. Removal finishing after Preview closes does not throw and uses
        //    the captured ScaffoldMessenger.
        final pending = Completer<RemoveResult>();
        fixture.skinOps.onRemove = (_) => pending.future;

        await tester.tap(byIconButton('Remove skin'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
        await tester.pump();

        // Close Preview while ops.remove is still in flight.
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();
        expect(find.byType(SkinPreviewPage), findsNothing);

        pending.complete(RemoveResult.removed);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining('Removed Neon.'), findsOneWidget);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.bars),
        );
      },
    );

    testWidgets(
      'RemoveResult.missing is treated as removed without a failure SnackBar',
      (tester) async {
        final neon = skinStoreItemOf(
          2,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon],
        );
        fixture.skinOps.onRemove = (_) async => RemoveResult.missing;
        await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
          reduceMotion: true,
        );

        await tester.tap(byIconButton('Remove skin'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
        await tester.pumpAndSettle();

        expect(find.text("Couldn't remove Neon."), findsNothing);
        expect(find.text('Removed Neon.'), findsOneWidget);
        expect(find.byType(SkinPreviewPage), findsNothing);
      },
    );

    testWidgets('update available: Update button calls ops.update', (
      tester,
    ) async {
      final vinyl = skinStoreItemOf(
        1,
        id: 'vinyl',
        name: 'Vinyl',
        state: SkinStoreItemState.updateAvailable,
        version: 2,
        installedVersion: 1,
      );
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: [vinyl],
      );
      await pumpSkinPreview(
        tester,
        fixture,
        target: InstalledSkinPreviewTarget(vinyl.installId),
      );

      final updBtn = find.widgetWithText(FilledButton, 'Update to v2');
      expect(updBtn, findsOneWidget);
      await tester.tap(updBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(fixture.skinOps.updatedIds, [vinyl.installId]);
    });
  });

  group('not installed & file preview (in-memory held bytes)', () {
    testWidgets('installing keeps the size of the button and says so', (
      tester,
    ) async {
      final aurora = skinStoreItemOf(
        3,
        id: 'aurora',
        name: 'Aurora',
        state: SkinStoreItemState.notInstalled,
        sourceRepoId: 2,
      );
      final held = sampleHeldSkin(
        token: 'held-aurora',
        installId: aurora.installId,
        package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
      );
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: [aurora],
      );
      final gate = Completer<void>();
      fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held);
      fixture.skinOps.onInstall = (_) async {
        await gate.future;
        return SkinInstalled(aurora.installId, InstallOutcome.installed);
      };
      await pumpSkinPreview(
        tester,
        fixture,
        target: CatalogSkinPreviewTarget(aurora),
      );
      await tester.pump();
      final button = find.ancestor(
        of: find.text('Install and use'),
        matching: find.byType(FilledButton),
      );
      final size = tester.getSize(button);
      await tester.tap(button);
      await tester.pump();

      expect(tester.getSize(button), size);
      expect(find.bySemanticsLabel('Installing…'), findsOneWidget);
      gate.complete();
      await tester.pump();
    });

    testWidgets(
      'catalog skin downloads once, Install and use consumes held token without second download',
      (tester) async {
        final aurora = skinStoreItemOf(
          3,
          id: 'aurora',
          name: 'Aurora',
          state: SkinStoreItemState.notInstalled,
          author: 'maya',
          sourceRepoId: 2,
          sourceRepoName: 'Community Skins',
          sourceRepoUrl: 'https://skins.example.org/skins.json',
        );
        final held = sampleHeldSkin(
          token: 'held-aurora',
          installId: aurora.installId,
          package: sampleSkinPackage(
            id: 'aurora',
            name: 'Aurora',
            author: 'maya',
          ),
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [aurora],
        );
        fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held);
        fixture.skinOps.onInstall = (_) async =>
            SkinInstalled(aurora.installId, InstallOutcome.installed);

        final harness = await pumpSkinPreview(
          tester,
          fixture,
          target: CatalogSkinPreviewTarget(aurora),
        );
        await tester.pump();

        // External repo attribution shown in panel.
        expect(find.textContaining('From Community Skins'), findsOneWidget);
        expect(fixture.skinOps.preparedRepos.length, 1);

        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pump();

        // Exact held token installed; no second download.
        expect(fixture.skinOps.installedTokens, ['held-aurora']);
        expect(fixture.skinOps.preparedRepos.length, 1);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          SkinSeekStyle(aurora.installId),
        );
      },
    );

    testWidgets('leaving Preview without installing discards held token', (
      tester,
    ) async {
      final aurora = skinStoreItemOf(
        3,
        id: 'aurora',
        name: 'Aurora',
        state: SkinStoreItemState.notInstalled,
      );
      final held = sampleHeldSkin(
        token: 'drop-me',
        installId: aurora.installId,
      );
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: [aurora],
      );
      fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held);

      await pumpSkinPreview(
        tester,
        fixture,
        target: CatalogSkinPreviewTarget(aurora),
      );
      await tester.pump();

      await tester.tap(byIconButton('Back'));
      await tester.pumpAndSettle();

      expect(fixture.skinOps.discardedTokens, contains('drop-me'));
    });

    testWidgets(
      'file install shows From file metadata and installs held token',
      (tester) async {
        const doc = PickedDocument(handle: 'h-file', name: 'my-skin.zip');
        final held = sampleHeldSkin(
          token: 'file-tok',
          installId: skinInstallIdOf(9),
          package: sampleSkinPackage(id: 'custom', name: 'My Custom'),
          source: const FileSkinSource('my-skin.zip'),
        );
        final fixture = SkinStoreFixture(repos: const [_hilodyRepo]);
        fixture.skinOps.onPrepareFile = (_) async => Ok(held);
        fixture.skinOps.onInstall = (_) async =>
            SkinInstalled(held.installId, InstallOutcome.installed);

        await pumpSkinPreview(
          tester,
          fixture,
          target: const FileSkinPreviewTarget(doc),
        );
        await tester.pump();

        expect(find.text('My Custom'), findsOneWidget);
        expect(find.textContaining('From file my-skin.zip'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pump();
        expect(fixture.skinOps.installedTokens, ['file-tok']);
      },
    );

    testWidgets('offline for uninstalled skin shows error + Retry', (
      tester,
    ) async {
      final aurora = skinStoreItemOf(
        3,
        id: 'aurora',
        name: 'Aurora',
        state: SkinStoreItemState.notInstalled,
      );
      var attempts = 0;
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: [aurora],
      );
      fixture.skinOps.onPrepareRepo = (_, _) async {
        attempts++;
        if (attempts == 1) {
          return const Err(
            DownloadFailed(FetchFailure(FetchFailureKind.network)),
          );
        }
        return Ok(sampleHeldSkin(installId: aurora.installId));
      };

      await pumpSkinPreview(
        tester,
        fixture,
        target: CatalogSkinPreviewTarget(aurora),
      );
      await tester.pump();

      expect(find.text("Couldn't load the skin to preview."), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Install and use'),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump();

      expect(attempts, 2);
      expect(find.text('Shape of You'), findsOneWidget);
    });

    testWidgets(
      'after SkinInstallRefused, second Install and use prepares a fresh token instead of reusing spent token',
      (tester) async {
        final aurora = skinStoreItemOf(
          3,
          id: 'aurora',
          name: 'Aurora',
          state: SkinStoreItemState.notInstalled,
        );
        var prepares = 0;
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [aurora],
        );
        fixture.skinOps.onPrepareRepo = (_, _) async {
          prepares++;
          return Ok(
            sampleHeldSkin(
              token: 'tok-$prepares',
              installId: aurora.installId,
              package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
            ),
          );
        };
        final spent = <String>{};
        fixture.skinOps.onInstall = (token) async {
          if (!spent.add(token)) {
            return const SkinInstallRefused(InstallFailure.tokenExpired);
          }
          if (token == 'tok-1') {
            return const SkinInstallRefused(InstallFailure.otherOrigin);
          }
          return SkinInstalled(aurora.installId, InstallOutcome.installed);
        };

        final harness = await pumpSkinPreview(
          tester,
          fixture,
          target: CatalogSkinPreviewTarget(aurora),
          reduceMotion: true,
        );
        await tester.pump();

        // First tap: refused, dialog shown, spent token cleared.
        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pumpAndSettle();
        expect(find.text("Can't install skin"), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Close'));
        await tester.pumpAndSettle();

        // Preview stays visible and second tap prepares a fresh token and installs it.
        expect(find.text('Shape of You'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pumpAndSettle();

        expect(fixture.skinOps.preparedRepos.length, 2);
        expect(fixture.skinOps.installedTokens, ['tok-1', 'tok-2']);
        expect(find.text("Can't install skin"), findsNothing);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          SkinSeekStyle(aurora.installId),
        );
      },
    );
  });

  group('warnings sheet / panel (> 20 warnings)', () {
    for (final (label, size) in [
      ('mobile', const Size(412, 915)),
      ('desktop', const Size(1400, 900)),
    ]) {
      testWidgets(
        '$label: 25 warnings show 20 localized lines + "and 5 more", never echoing raw text',
        (tester) async {
          final warnings = _manyWarnings(25);
          const doc = PickedDocument(handle: 'h-w', name: 'warn.zip');
          final held = sampleHeldSkin(
            token: 'warn-tok',
            package: sampleSkinPackage(warnings: warnings),
            source: const FileSkinSource('warn.zip'),
          );
          final fixture = SkinStoreFixture(repos: const [_hilodyRepo]);
          fixture.skinOps.onPrepareFile = (_) async => Ok(held);

          await pumpSkinPreview(
            tester,
            fixture,
            target: const FileSkinPreviewTarget(doc),
            size: size,
          );
          await tester.pump();

          expect(
            find.textContaining('25 invalid values in skin.json'),
            findsOneWidget,
          );

          await tester.tap(
            find.textContaining('25 invalid values in skin.json'),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          expect(
            find.text(
              'The app uses a fallback for each line; the skin can still be previewed and installed.',
            ),
            findsOneWidget,
          );
          expect(
            find.text('seekbar.field0: out of range (0–16), using 16'),
            findsOneWidget,
          );
          expect(
            find.text('seekbar.field19: out of range (0–16), using 16'),
            findsOneWidget,
          );
          expect(find.textContaining('seekbar.field20'), findsNothing);
          expect(find.text('and 5 more'), findsOneWidget);
        },
      );
    }
  });

  group('loading a skin', () {
    const download = PrepareProgress(
      PrepareStage.downloading,
      done: 24 * 1024,
      total: 38 * 1024,
    );

    testWidgets('shows the per cent and the size', (tester) async {
      final run = await _pumpLoading(tester);
      expect(find.text('Waiting…'), findsOneWidget);
      run.events.add(download);
      await tester.pump();
      await tester.pump();
      expect(find.text('Downloading 63 %'), findsOneWidget);
      expect(find.text('24 / 38 KB'), findsOneWidget);
    });

    testWidgets('Cancel names the skin it stops', (tester) async {
      await _pumpLoading(tester);
      final tip = find.ancestor(
        of: find.widgetWithText(TextButton, 'Cancel'),
        matching: find.byType(Tooltip),
      );
      expect(tester.widget<Tooltip>(tip).message, 'Cancel download of Aurora');
      expect(
        tester.getSemantics(find.widgetWithText(TextButton, 'Cancel')).label,
        'Cancel download of Aurora',
      );
    });

    testWidgets('a picked file is never waiting or downloading', (
      tester,
    ) async {
      final gate = Completer<_Prepared>();
      final fixture = SkinStoreFixture(repos: const [_hilodyRepo]);
      fixture.skinOps.onPrepareFile = (_) => gate.future;
      await pumpSkinPreview(
        tester,
        fixture,
        target: const FileSkinPreviewTarget(
          PickedDocument(handle: 'h', name: 'my-skin.zip'),
        ),
      );
      expect(find.text('Checking the package…'), findsOneWidget);
      expect(find.text('Waiting…'), findsNothing);
      expect(find.textContaining('Downloading'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
    });

    testWidgets('Cancel leaves the page and cancels the download', (
      tester,
    ) async {
      final run = await _pumpLoading(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pump();
      expect(run.ops.cancels.single.isCancelled, isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(SkinPreviewPage), findsNothing);
    });

    for (final (name, leave) in [
      (
        'Cancel',
        (WidgetTester t) => t.tap(find.widgetWithText(TextButton, 'Cancel')),
      ),
      ('Back', (WidgetTester t) => t.tap(byIconButton('Back'))),
      ('the system back', (WidgetTester t) => t.binding.handlePopRoute()),
    ]) {
      testWidgets('after $name a bad package opens no dialog and is dropped', (
        tester,
      ) async {
        final run = await _pumpLoading(tester);
        await leave(tester);
        await tester.pump();
        // The page is still on screen: the close animation has not ended.
        expect(find.byType(SkinPreviewPage), findsOneWidget);
        run.gate.complete(Ok(_broken()));
        await tester.pumpAndSettle();
        expect(find.text("Can't install skin"), findsNothing);
        expect(run.ops.discardedTokens, ['held-broken']);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('leaving while the problem dialog is open drops the package', (
      tester,
    ) async {
      final run = await _pumpLoading(tester);
      run.gate.complete(Ok(_broken()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text("Can't install skin"), findsOneWidget);
      run.router.go(SkinPaths.store);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(SkinPreviewPage), findsNothing);
      if (find.text("Can't install skin").evaluate().isNotEmpty) {
        await tester.tap(find.widgetWithText(FilledButton, 'Close'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }
      expect(run.ops.discardedTokens, contains('held-broken'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a retry starts from Waiting, without the old per cent', (
      tester,
    ) async {
      final run = await _pumpLoading(tester);
      run.events.add(download);
      await tester.pump();
      run.ops.onPrepareRepo = (_, _) => Completer<_Prepared>().future;
      run.ops.progress = const Stream.empty();
      run.gate.complete(
        const Err(DownloadFailed(FetchFailure(FetchFailureKind.network))),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
      await tester.pump();
      expect(find.text('Waiting…'), findsOneWidget);
      expect(find.textContaining('63 %'), findsNothing);
      // The first operation still reports: it no longer reaches the page.
      run.events.add(download);
      await tester.pump();
      await tester.pump();
      expect(find.text('Waiting…'), findsOneWidget);
    });

    testWidgets('200 % text does not overflow', (tester) async {
      final run = await _pumpLoading(
        tester,
        textScale: 2,
        size: const Size(320, 640),
      );
      run.events.add(download);
      await tester.pump();
      await tester.pump();
      expect(find.text('Downloading 63 %'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('error dialogs', () {
    testWidgets(
      'missing skin.json opens invalid skin dialog and exits on Close',
      (tester) async {
        const doc = PickedDocument(handle: 'h-bad', name: 'nhac.zip');
        final fixture = SkinStoreFixture(repos: const [_hilodyRepo]);
        fixture.skinOps.onPrepareFile = (_) async =>
            const Err(PackageUnreadable(MissingManifest()));

        await pumpSkinPreview(
          tester,
          fixture,
          target: const FileSkinPreviewTarget(doc),
          reduceMotion: true,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text("Can't install skin"), findsOneWidget);
        expect(find.text('The package has no skin.json.'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Close'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(SkinPreviewPage), findsNothing);
      },
    );

    testWidgets('needs newer app opens Newer Hilody dialog', (tester) async {
      const doc = PickedDocument(handle: 'h-new', name: 'galaxy.zip');
      final fixture = SkinStoreFixture(repos: const [_hilodyRepo]);
      fixture.skinOps.onPrepareFile = (_) async =>
          const Err(PackageUnreadable(NeedsNewerApp('2')));

      await pumpSkinPreview(
        tester,
        fixture,
        target: const FileSkinPreviewTarget(doc),
        reduceMotion: true,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Needs a newer Hilody'), findsOneWidget);
      expect(
        find.text('galaxy.zip requires a newer version of Hilody.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'SKINDEC decode failure opens invalid skin dialog naming asset',
      (tester) async {
        const doc = PickedDocument(handle: 'h-dec', name: 'broken.zip');
        final fixture = SkinStoreFixture(repos: const [_hilodyRepo]);
        fixture.skinOps.onPrepareFile = (_) async => Ok(
          sampleHeldSkin(
            source: const FileSkinSource('broken.zip'),
            problems: const [
              SkinDecodeFailed(
                SkinDecodeProblem(asset: 'assets/t.png', reason: 'decode'),
              ),
            ],
          ),
        );

        await pumpSkinPreview(
          tester,
          fixture,
          target: const FileSkinPreviewTarget(doc),
          reduceMotion: true,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text("Can't install skin"), findsOneWidget);
        expect(
          find.text("Couldn't decode assets/t.png (decode)."),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'catalog mismatch opens mismatch dialog and Retry calls prepareAfterRefresh',
      (tester) async {
        final aurora = skinStoreItemOf(
          3,
          id: 'aurora',
          name: 'Aurora',
          state: SkinStoreItemState.notInstalled,
        );
        final badHeld = sampleHeldSkin(
          token: 'bad-hash',
          installId: aurora.installId,
          problems: const [
            SkinCatalogDiffers(['sha256']),
          ],
        );
        final goodHeld = sampleHeldSkin(
          token: 'good-hash',
          installId: aurora.installId,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [aurora],
        );
        fixture.skinOps.onPrepareRepo = (_, _) async => Ok(badHeld);
        fixture.skinOps.onPrepareAfterRefresh = (_) async => Ok(goodHeld);

        await pumpSkinPreview(
          tester,
          fixture,
          target: CatalogSkinPreviewTarget(aurora),
          reduceMotion: true,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('Package doesn’t match the list'), findsOneWidget);
        await tester.tap(
          find.widgetWithText(FilledButton, 'Refresh and try again'),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(fixture.skinOps.preparedAfterRefresh.length, 1);
        expect(find.text('Shape of You'), findsOneWidget);
      },
    );
  });

  group('reduced motion, desktop layout, and Esc', () {
    testWidgets('reduced motion starts preview paused (Play icon shown)', (
      tester,
    ) async {
      final neon = skinStoreItemOf(
        2,
        id: 'neon',
        name: 'Neon',
        state: SkinStoreItemState.installed,
      );
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: [neon],
      );
      await pumpSkinPreview(
        tester,
        fixture,
        target: InstalledSkinPreviewTarget(neon.installId),
        reduceMotion: true,
      );

      expect(find.byIcon(KIcons.play), findsOneWidget);
      expect(find.byIcon(KIcons.pause), findsNothing);
    });

    testWidgets(
      'desktop shows side-by-side 340 dp panel and Esc exits fullscreen then page',
      (tester) async {
        final neon = skinStoreItemOf(
          2,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon],
        );
        await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
          size: const Size(1400, 900),
          reduceMotion: true,
        );

        // Panel sits to the right of the sample Now Playing stage.
        final stageX = tester.getCenter(find.text('Shape of You')).dx;
        final panelX = tester.getCenter(find.text('Neon')).dx;
        expect(panelX, greaterThan(stageX));

        // Enter fullscreen, then Esc exits fullscreen first.
        await tester.tap(byIconButton('Full screen'));
        await tester.pump();
        expect(find.text('Neon'), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.text('Neon'), findsOneWidget);

        // Second Esc pops Xem thử.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(SkinPreviewPage), findsNothing);
      },
    );
  });

  group('random-off interactions and runtime-style source (phase 6a)', () {
    testWidgets(
      'Use turns random mode off with SnackBar + Undo that restores both style and random',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final store = MemorySettingsStore();
        await store.write(seekSkinRandomSetting.key, true);
        // Start with the previewed skin (`neon`) already stored as the manual
        // choice so dropping the `!randomActive` guard on `inUse` turns red.
        await store.write(
          seekStyleChoiceSetting.key,
          SkinSeekStyle(neon.installId).wire,
        );
        await store.write(
          seekSkinBeforeRandomSetting.key,
          SkinSeekStyle(neon.installId).wire,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl],
        );
        final harness = await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
          store: store,
          reduceMotion: true,
        );

        expect(harness.container.read(seekSkinRandomProvider), isTrue);
        final useBtn = find.widgetWithText(FilledButton, 'Use');
        expect(useBtn, findsOneWidget);

        await tester.tap(useBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(harness.container.read(seekSkinRandomProvider), isFalse);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          SkinSeekStyle(neon.installId),
        );
        expect(
          find.text('Using Neon. Random skin turned off.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(harness.container.read(seekSkinRandomProvider), isTrue);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          SkinSeekStyle(neon.installId),
        );
      },
    );

    testWidgets(
      'Install and use turns random mode off and Undo restores random',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final aurora = skinStoreItemOf(
          3,
          id: 'aurora',
          name: 'Aurora',
          state: SkinStoreItemState.notInstalled,
        );
        final held = sampleHeldSkin(
          token: 'held-aurora',
          installId: aurora.installId,
          package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
        );
        final store = MemorySettingsStore();
        await store.write(seekSkinRandomSetting.key, true);
        await store.write(
          seekStyleChoiceSetting.key,
          const BuiltinSeekStyle(SeekBarStyle.flat).wire,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl, aurora],
        );
        fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held);
        fixture.skinOps.onInstall = (_) async =>
            SkinInstalled(aurora.installId, InstallOutcome.installed);

        final harness = await pumpSkinPreview(
          tester,
          fixture,
          target: CatalogSkinPreviewTarget(aurora),
          store: store,
          reduceMotion: true,
        );
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(harness.container.read(seekSkinRandomProvider), isFalse);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          SkinSeekStyle(aurora.installId),
        );
        expect(
          find.text('Using Aurora. Random skin turned off.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(harness.container.read(seekSkinRandomProvider), isTrue);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.flat),
        );
      },
    );

    testWidgets(
      'installed skin preview reads installedSkinSeekStylesProvider only (no hand-built fallback from InstalledSkinView)',
      (tester) async {
        final neon = skinStoreItemOf(
          2,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon],
          overrideRuntimeSkins: false,
        );
        await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
          reduceMotion: true,
          extraOverrides: [
            // Override installedSkinSeekStylesProvider to empty while
            // installedSkinsProvider still has Neon -> must NOT hand-build.
            installedSkinSeekStylesProvider.overrideWith(
              _EmptyRuntimeSkins.new,
            ),
          ],
        );

        expect(find.text('The skin cannot be read.'), findsOneWidget);
        final useBtn = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Use'),
        );
        expect(useBtn.onPressed, isNull);
      },
    );

    testWidgets(
      'delayed Install and use lets Back pop immediately and still chooses skin (random off) on completion',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final aurora = skinStoreItemOf(
          3,
          id: 'aurora',
          name: 'Aurora',
          state: SkinStoreItemState.notInstalled,
        );
        final store = MemorySettingsStore();
        await store.write(seekSkinRandomSetting.key, true);
        await store.write(
          seekStyleChoiceSetting.key,
          const BuiltinSeekStyle(SeekBarStyle.flat).wire,
        );
        await store.write(
          seekSkinBeforeRandomSetting.key,
          const BuiltinSeekStyle(SeekBarStyle.flat).wire,
        );
        final held = sampleHeldSkin(
          token: 'tok-delayed-pop',
          installId: aurora.installId,
          package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
        );
        final installGate = Completer<SkinInstallResult>();
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl, aurora],
        );
        fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held);
        fixture.skinOps.onInstall = (_) => installGate.future;

        final harness = await pumpSkinPreview(
          tester,
          fixture,
          target: CatalogSkinPreviewTarget(aurora),
          store: store,
          reduceMotion: true,
        );
        await tester.pump();

        // Start delayed install.
        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pump();

        // Header Back stays enabled and leaves immediately while install is in flight.
        final backBtn = tester.widget<KIconButton>(byIconButton('Back'));
        expect(backBtn.onPressed, isNotNull);
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();
        expect(find.byType(SkinPreviewPage), findsNothing);
        expect(fixture.skinOps.discardedTokens, isNot(contains(held.token)));

        // Still not chosen before install finishes.
        expect(harness.container.read(seekSkinRandomProvider), isTrue);

        // Complete install after page is gone -> app-scoped commit applies skin & turns random off.
        installGate.complete(
          SkinInstalled(aurora.installId, InstallOutcome.installed),
        );
        await pumpUntil(
          tester,
          () =>
              !harness.container.read(seekSkinRandomProvider) &&
              harness.container.read(seekStyleChoiceProvider) ==
                  SkinSeekStyle(aurora.installId),
          what: 'app-scoped install-and-use chose skin after router pop',
        );
        expect(harness.container.read(seekSkinRandomProvider), isFalse);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          SkinSeekStyle(aurora.installId),
        );
      },
    );

    testWidgets(
      'delayed Install and use completes after desktop NavHistory.back() restores the store route',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final aurora = skinStoreItemOf(
          3,
          id: 'aurora',
          name: 'Aurora',
          state: SkinStoreItemState.notInstalled,
        );
        final store = MemorySettingsStore();
        await store.write(seekSkinRandomSetting.key, true);
        await store.write(
          seekStyleChoiceSetting.key,
          const BuiltinSeekStyle(SeekBarStyle.flat).wire,
        );
        final held = sampleHeldSkin(
          token: 'tok-nav-history',
          installId: aurora.installId,
          package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
        );
        final installGate = Completer<SkinInstallResult>();
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl, aurora],
        );
        fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held);
        fixture.skinOps.onInstall = (_) => installGate.future;

        final harness = await pumpSkinStore(
          tester,
          fixture,
          store: store,
          reduceMotion: true,
        );
        final history = NavHistory(harness.router);
        addTearDown(history.dispose);

        unawaited(
          harness.router.push(
            SkinPaths.preview,
            extra: CatalogSkinPreviewTarget(aurora),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(SkinPreviewPage), findsOneWidget);
        expect(history.canGoBack, isTrue);

        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pump();

        // Simulate desktop top-bar Back / Alt+Left (NavHistory.back -> router.restore).
        history.back();
        await tester.pumpAndSettle();
        expect(find.byType(SkinPreviewPage), findsNothing);

        installGate.complete(
          SkinInstalled(aurora.installId, InstallOutcome.installed),
        );
        await pumpUntil(
          tester,
          () =>
              !harness.container.read(seekSkinRandomProvider) &&
              harness.container.read(seekStyleChoiceProvider) ==
                  SkinSeekStyle(aurora.installId),
          what: 'app-scoped install-and-use chose skin after NavHistory.back()',
        );
        expect(harness.container.read(seekSkinRandomProvider), isFalse);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          SkinSeekStyle(aurora.installId),
        );
      },
    );

    testWidgets(
      'picking another style or toggling random during a delayed install prevents the late install from overriding that choice',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final aurora = skinStoreItemOf(
          3,
          id: 'aurora',
          name: 'Aurora',
          state: SkinStoreItemState.notInstalled,
        );
        final store = MemorySettingsStore();
        await store.write(seekSkinRandomSetting.key, false);
        await store.write(
          seekStyleChoiceSetting.key,
          const BuiltinSeekStyle(SeekBarStyle.bars).wire,
        );
        final held1 = sampleHeldSkin(
          token: 'tok-superseded-style',
          installId: aurora.installId,
          package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
        );
        final gate1 = Completer<SkinInstallResult>();
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl, aurora],
        );
        fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held1);
        fixture.skinOps.onInstall = (_) => gate1.future;

        final harness = await pumpSkinPreview(
          tester,
          fixture,
          target: CatalogSkinPreviewTarget(aurora),
          store: store,
          reduceMotion: true,
        );
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pump();
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();

        // User picks another style before install finishes.
        harness.container
            .read(seekRandomStateProvider.notifier)
            .chooseStyle(const BuiltinSeekStyle(SeekBarStyle.dots));
        await tester.pump();

        gate1.complete(
          SkinInstalled(aurora.installId, InstallOutcome.installed),
        );
        await tester.runAsync(pumpEventQueue);
        await tester.pump();

        expect(
          harness.container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.dots),
        );
        expect(harness.container.read(seekSkinRandomProvider), isFalse);

        // Second case: user toggles random ON during another delayed install ->
        // random stays ON when that install finishes.
        final held2 = sampleHeldSkin(
          token: 'tok-superseded-random',
          installId: aurora.installId,
          package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
        );
        final gate2 = Completer<SkinInstallResult>();
        fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held2);
        fixture.skinOps.onInstall = (_) => gate2.future;

        unawaited(
          harness.router.push(
            SkinPaths.preview,
            extra: CatalogSkinPreviewTarget(aurora),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pump();
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();

        await harness.container
            .read(seekRandomStateProvider.notifier)
            .setEnabled(true);
        await tester.pump();

        gate2.complete(
          SkinInstalled(aurora.installId, InstallOutcome.installed),
        );
        await tester.runAsync(pumpEventQueue);
        await tester.pump();

        expect(harness.container.read(seekSkinRandomProvider), isTrue);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.dots),
        );

        // Third case: random is ON with 2 skins, user starts Install and use,
        // then enables "Include built-in styles" before install completes ->
        // install completion must not turn random off or overwrite the choice.
        final held3 = sampleHeldSkin(
          token: 'tok-superseded-builtins',
          installId: aurora.installId,
          package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
        );
        final gate3 = Completer<SkinInstallResult>();
        fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held3);
        fixture.skinOps.onInstall = (_) => gate3.future;

        unawaited(
          harness.router.push(
            SkinPaths.preview,
            extra: CatalogSkinPreviewTarget(aurora),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pump();
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();

        await harness.container
            .read(seekRandomStateProvider.notifier)
            .setIncludeBuiltins(true)
            .persisted;
        await tester.pump();

        gate3.complete(
          SkinInstalled(aurora.installId, InstallOutcome.installed),
        );
        await tester.runAsync(pumpEventQueue);
        await tester.pump();

        expect(harness.container.read(seekSkinRandomBuiltinsProvider), isTrue);
        expect(harness.container.read(seekSkinRandomProvider), isTrue);
        expect(
          harness.container.read(seekStyleChoiceProvider),
          const BuiltinSeekStyle(SeekBarStyle.dots),
        );
      },
    );

    testWidgets('hung Install and use never blocks Back (Navigator.maybePop)', (
      tester,
    ) async {
      final aurora = skinStoreItemOf(
        3,
        id: 'aurora',
        name: 'Aurora',
        state: SkinStoreItemState.notInstalled,
      );
      final held = sampleHeldSkin(
        token: 'tok-hung',
        installId: aurora.installId,
        package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
      );
      final neverSettlingInstall = Completer<SkinInstallResult>();
      final fixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: [aurora],
      );
      fixture.skinOps.onPrepareRepo = (_, _) async => Ok(held);
      fixture.skinOps.onInstall = (_) => neverSettlingInstall.future;

      await pumpSkinPreview(
        tester,
        fixture,
        target: CatalogSkinPreviewTarget(aurora),
        reduceMotion: true,
      );
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
      await tester.pump();

      // Navigator.maybePop leaves immediately even while install hangs forever.
      expect(
        await Navigator.of(tester.element(find.byType(SkinPreviewPage)))
            .maybePop(),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(find.byType(SkinPreviewPage), findsNothing);
    });

    testWidgets('hung Update never blocks Back (Escape)', (tester) async {
      final updatable = skinStoreItemOf(
        4,
        id: 'neon',
        name: 'Neon',
        version: 2,
        installedVersion: 1,
        state: SkinStoreItemState.updateAvailable,
      );
      final neverSettlingUpdate = Completer<SkinInstallResult>();
      final updateFixture = SkinStoreFixture(
        repos: const [_hilodyRepo],
        items: [updatable],
      );
      updateFixture.skinOps.onUpdate = (_) => neverSettlingUpdate.future;

      await pumpSkinPreview(
        tester,
        updateFixture,
        target: InstalledSkinPreviewTarget(updatable.installId),
        reduceMotion: true,
      );
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Update to v2'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SkinPreviewPage), findsNothing);
    });

    testWidgets(
      'unexpected thrown error and refusal from Install and use both clear busy state cleanly',
      (tester) async {
        final aurora = skinStoreItemOf(
          3,
          id: 'aurora',
          name: 'Aurora',
          state: SkinStoreItemState.notInstalled,
        );
        var prepCount = 0;
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [aurora],
        );
        fixture.skinOps.onPrepareRepo = (_, _) async => Ok(
          sampleHeldSkin(
            token: 'tok-err-${++prepCount}',
            installId: aurora.installId,
            package: sampleSkinPackage(id: 'aurora', name: 'Aurora'),
          ),
        );
        final logs = <LogRecord>[];
        final logSub = Logger('skin_install_and_use').onRecord.listen((r) {
          if (r.loggerName == 'skin_install_and_use') logs.add(r);
        });
        addTearDown(logSub.cancel);

        // First tap: ops.install throws unexpectedly -> logged, problem dialog
        // shown, busy state cleared (button re-enabled after dismissing dialog).
        fixture.skinOps.onInstall = (_) =>
            Future.error(StateError('lock boom'));

        await pumpSkinPreview(
          tester,
          fixture,
          target: CatalogSkinPreviewTarget(aurora),
          reduceMotion: true,
        );
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pumpAndSettle();
        expect(
          logs.any((r) => r.message.contains('Installing a skin threw')),
          isTrue,
        );
        expect(find.text('Close'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        final btnAfterThrow = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Install and use'),
        );
        expect(btnAfterThrow.onPressed, isNotNull);

        // Second tap: re-prepares fresh token and returns a refusal -> clears busy cleanly.
        fixture.skinOps.onInstall = (_) async =>
            const SkinInstallRefused(InstallFailure.diskFailed);
        await tester.tap(find.widgetWithText(FilledButton, 'Install and use'));
        await tester.pumpAndSettle();
        expect(prepCount, 2);
        expect(find.text('Close'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        final btnAfterRefusal = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Install and use'),
        );
        expect(btnAfterRefusal.onPressed, isNotNull);
      },
    );

    testWidgets(
      'store and preview agree on In use when skin A is selected and random mode is on',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final store = MemorySettingsStore();
        await store.write(
          seekStyleChoiceSetting.key,
          SkinSeekStyle(neon.installId).wire,
        );
        await store.write(
          seekSkinBeforeRandomSetting.key,
          SkinSeekStyle(neon.installId).wire,
        );
        await store.write(seekSkinRandomSetting.key, true);

        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl],
        );
        await pumpSkinStore(tester, fixture, store: store, reduceMotion: true);
        await tester.pumpAndSettle();

        // Store: while random is active, neither A (stored) nor B shows In use.
        final neonStoreCard = tester.widget<SkinStoreCard>(
          find.byWidgetPredicate(
            (w) => w is SkinStoreCard && w.item.installId == neon.installId,
          ),
        );
        final vinylStoreCard = tester.widget<SkinStoreCard>(
          find.byWidgetPredicate(
            (w) => w is SkinStoreCard && w.item.installId == vinyl.installId,
          ),
        );
        expect(neonStoreCard.inUse, isFalse);
        expect(vinylStoreCard.inUse, isFalse);
        expect(find.text('In use'), findsNothing);

        // Preview of A agrees: offers Use button instead of In use.
        await tester.tap(find.text('Neon'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(SkinPreviewPage), findsOneWidget);
        expect(find.widgetWithText(FilledButton, 'Use'), findsOneWidget);
        expect(find.text('In use'), findsNothing);
      },
    );

    testWidgets(
      'removal confirmation warns that random mode will turn off when <2 readable skins remain (cancel and confirm)',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final store = MemorySettingsStore();
        await store.write(seekSkinRandomSetting.key, true);
        await store.write(
          seekStyleChoiceSetting.key,
          const BuiltinSeekStyle(SeekBarStyle.bars).wire,
        );
        await store.write(
          seekSkinBeforeRandomSetting.key,
          const BuiltinSeekStyle(SeekBarStyle.bars).wire,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl],
        );
        await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
          store: store,
          reduceMotion: true,
        );
        await tester.pump();

        // Tap remove -> dialog includes the random-off warning.
        await tester.tap(byIconButton('Remove skin'));
        await tester.pumpAndSettle();
        expect(find.text('Remove Neon?'), findsOneWidget);
        expect(
          find.textContaining(
            'Random skin will turn off with fewer than 2 readable skins left.',
          ),
          findsOneWidget,
        );

        // Cancel -> nothing removed, stays on preview.
        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
        expect(fixture.skinOps.removedIds, isEmpty);
        expect(find.byType(SkinPreviewPage), findsOneWidget);

        // Tap remove again and confirm -> skin is removed.
        await tester.tap(byIconButton('Remove skin'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            'Random skin will turn off with fewer than 2 readable skins left.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
        await tester.pumpAndSettle();
        expect(fixture.skinOps.removedIds, [neon.installId]);
      },
    );

    testWidgets(
      'removal confirmation omits random-off warning when at least 2 readable skins remain',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final aurora = skinStoreItemOf(
          3,
          id: 'aurora',
          name: 'Aurora',
          state: SkinStoreItemState.installed,
        );
        final store = MemorySettingsStore();
        await store.write(seekSkinRandomSetting.key, true);
        final fixture3 = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl, aurora],
        );
        await pumpSkinPreview(
          tester,
          fixture3,
          target: InstalledSkinPreviewTarget(neon.installId),
          store: store,
          reduceMotion: true,
        );
        await tester.pump();

        // 3 skins installed, random ON -> removing 1 leaves 2 readable skins,
        // so NO random-off warning appears.
        await tester.tap(byIconButton('Remove skin'));
        await tester.pumpAndSettle();
        expect(find.text('Remove Neon?'), findsOneWidget);
        expect(
          find.textContaining(
            'Random skin will turn off with fewer than 2 readable skins left.',
          ),
          findsNothing,
        );
        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'removal confirmation omits random-off warning when random is off',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final storeOff = MemorySettingsStore();
        await storeOff.write(seekSkinRandomSetting.key, false);
        final fixture2 = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl],
        );
        await pumpSkinPreview(
          tester,
          fixture2,
          target: InstalledSkinPreviewTarget(neon.installId),
          store: storeOff,
          reduceMotion: true,
        );
        await tester.pump();

        await tester.tap(byIconButton('Remove skin'));
        await tester.pumpAndSettle();
        expect(find.text('Remove Neon?'), findsOneWidget);
        expect(
          find.textContaining(
            'Random skin will turn off with fewer than 2 readable skins left.',
          ),
          findsNothing,
        );
        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'removal confirmation omits random-off warning when include built-in styles is on even with <2 readable skins left',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Neon',
          state: SkinStoreItemState.installed,
        );
        final vinyl = skinStoreItemOf(
          2,
          id: 'vinyl',
          name: 'Vinyl',
          state: SkinStoreItemState.installed,
        );
        final store = MemorySettingsStore();
        await store.write(seekSkinRandomSetting.key, true);
        await store.write(seekSkinRandomBuiltinsSetting.key, true);
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon, vinyl],
        );
        await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
          store: store,
          reduceMotion: true,
        );
        await tester.pump();

        // 2 skins installed, random ON, includeBuiltins ON -> removing 1 leaves
        // 1 skin, but random stays ON because built-in styles are included ->
        // NO random-off warning appears.
        await tester.tap(byIconButton('Remove skin'));
        await tester.pumpAndSettle();
        expect(find.text('Remove Neon?'), findsOneWidget);
        expect(
          find.textContaining(
            'Random skin will turn off with fewer than 2 readable skins left.',
          ),
          findsNothing,
        );
        await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
        await tester.pumpAndSettle();
      },
    );
  });

  group('landscape phone layout', () {
    testWidgets(
      '915x412 Xem thử splits side-by-side so seek bar stage, title, artist, and controls stay fully visible without panel overlap',
      (tester) async {
        final neon = skinStoreItemOf(
          1,
          id: 'neon',
          name: 'Aurora',
          state: SkinStoreItemState.installed,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [neon],
        );
        await pumpSkinPreview(
          tester,
          fixture,
          target: InstalledSkinPreviewTarget(neon.installId),
          size: const Size(915, 412),
          reduceMotion: true,
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        final stageFinder = find.byType(SkinPreviewStageArea);
        final panelFinder = find.byType(SkinPreviewPanel);
        final seekBarFinder = find.byType(KSeekBleedFrame);
        final titleFinder = find.text('Shape of You');
        final artistFinder = find.text('Ed Sheeran');
        final playFinder = find.byTooltip('Play');

        expect(stageFinder, findsOneWidget);
        expect(panelFinder, findsOneWidget);
        expect(seekBarFinder, findsOneWidget);
        expect(titleFinder, findsOneWidget);
        expect(artistFinder, findsOneWidget);
        expect(playFinder, findsOneWidget);

        final stageRect = tester.getRect(stageFinder);
        final panelRect = tester.getRect(panelFinder);
        final seekBarRect = tester.getRect(seekBarFinder);
        final titleRect = tester.getRect(titleFinder);
        final artistRect = tester.getRect(artistFinder);
        final playRect = tester.getRect(playFinder);

        // Side-by-side split: stage on left, panel on right, zero overlap.
        expect(stageRect.right, lessThanOrEqualTo(panelRect.left + 1));
        expect(stageRect.overlaps(panelRect), isFalse);
        expect(
          stageRect.height,
          greaterThanOrEqualTo(KPreviewSplitLayout.defaultMinStageHeight),
        );

        // Seek bar, track title, artist, and controls all sit completely inside
        // the stage bounds and never overlap the panel.
        for (final (label, rect) in [
          ('seek bar', seekBarRect),
          ('title', titleRect),
          ('artist', artistRect),
          ('play button', playRect),
        ]) {
          expect(
            rect.top,
            greaterThanOrEqualTo(stageRect.top - 0.5),
            reason: '$label top ($rect) must stay inside stage ($stageRect)',
          );
          expect(
            rect.bottom,
            lessThanOrEqualTo(stageRect.bottom + 0.5),
            reason: '$label bottom ($rect) must stay inside stage ($stageRect)',
          );
          expect(
            rect.overlaps(panelRect),
            isFalse,
            reason: '$label ($rect) must not overlap panel ($panelRect)',
          );
        }
        expect(seekBarRect.height, greaterThanOrEqualTo(seekBandHeight - 0.5));
      },
    );
  });
}

class _EmptyRuntimeSkins extends InstalledSkinSeekStylesNotifier {
  @override
  AsyncValue<InstalledSkinSeekStyles> build() =>
      AsyncData(InstalledSkinSeekStyles.empty);
}
