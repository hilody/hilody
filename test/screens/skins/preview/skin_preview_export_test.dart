import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/plugins/domain/skins/skin_limits.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';
import 'package:hilody/src/plugins/domain/skins/skin_preview_archive.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_export_flow.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_page.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_target.dart';
import 'package:hilody/src/screens/skins/skin_paths.dart';
import 'package:hilody/src/screens/skins/state/skin_preview_view_provider.dart';
import 'package:material_ui/material_ui.dart'
    show
        BuildContext,
        CustomPaint,
        CustomPainter,
        FilledButton,
        FlutterError,
        FlutterErrorDetails,
        OutlinedButton,
        RenderBox,
        RenderObject,
        SingleChildRenderObjectWidget,
        Size,
        SnackBar,
        StatelessWidget,
        Widget;

import '../../../support/async_settle.dart';
import '../../../support/suggested_repos.dart';
import '../support/skin_store_fixtures.dart';

const _hilodyRepo = RepoView(
  id: 1,
  name: 'Hilody',
  url: hilodySkinsRepoUrl,
  pluginCount: 0,
  skinCount: 1,
);

SkinPackage _loadFixturePackage(String name) {
  final bytes = File('test/plugins/fixtures/skins/zips/$name')
      .readAsBytesSync();
  return (readSkinPackage(bytes) as Ok<SkinPackage, Object>).value;
}

class _InstalledRuntimeStyles extends InstalledSkinSeekStylesNotifier {
  _InstalledRuntimeStyles(this._styles);
  final InstalledSkinSeekStyles _styles;

  @override
  AsyncValue<InstalledSkinSeekStyles> build() => AsyncData(_styles);
}

// reuse-ok: test-fake: scenario double: binary zip writes and the iOS exportDocument path (the shared fake decodes writes as UTF-8 text and has no export)
class _FakeExportPicker implements DocumentPicker {
  _FakeExportPicker({
    this.iosMode = false,
    this.iosReturnName,
    this.createTarget,
    this.createError,
    this.writeResult = const Ok(null),
    this.writeError,
  });

  final bool iosMode;
  final String? iosReturnName;
  final SaveTarget? createTarget;
  final Object? createError;
  final Result<void, DocumentError> writeResult;
  final Object? writeError;

  String? lastSuggestedName;
  DocumentFilter? lastFilter;
  Uint8List? writtenBytes;
  SaveTarget? writtenTarget;
  SaveTarget? discardedTarget;
  int createCalls = 0;
  int exportCalls = 0;
  int writeCalls = 0;
  int discardCalls = 0;
  Completer<void> settled = Completer<void>();

  void _markSettled() {
    if (!settled.isCompleted) settled.complete();
  }

  @override
  DocumentExport? get exportDocument => iosMode
      ? (name, bytes) async {
          exportCalls++;
          lastSuggestedName = name;
          writtenBytes = bytes;
          _markSettled();
          return iosReturnName;
        }
      : null;

  @override
  Future<SaveTarget?> createDocument({
    required String suggestedName,
    DocumentFilter? filter,
  }) async {
    createCalls++;
    lastSuggestedName = suggestedName;
    lastFilter = filter;
    if (createError != null) {
      _markSettled();
      throw createError!;
    }
    if (createTarget == null || createTarget!.exists) {
      _markSettled();
    }
    return createTarget;
  }

  @override
  Future<Result<void, DocumentError>> write(
    SaveTarget target,
    Uint8List bytes,
  ) async {
    writeCalls++;
    writtenTarget = target;
    writtenBytes = bytes;
    if (writeError != null) {
      throw writeError!;
    }
    if (writeResult is Ok) {
      _markSettled();
    }
    return writeResult;
  }

  @override
  Future<bool> discard(SaveTarget target) async {
    discardCalls++;
    discardedTarget = target;
    _markSettled();
    return true;
  }

  @override
  Future<Result<void, DocumentError>> writeFile(
    SaveTarget target,
    File source,
  ) async => const Err(DocumentError.unsupported);

  @override
  Future<PickedDocument?> openDocument(DocumentFilter filter) async => null;

  @override
  Future<Result<void, DocumentError>> readFile(
    PickedDocument doc,
    File target, {
    required int maxBytes,
  }) async => const Err(DocumentError.unsupported);

  @override
  Future<Result<Uint8List, DocumentError>> read(
    PickedDocument doc, {
    required int maxBytes,
  }) async => const Err(DocumentError.unsupported);
}

Future<
  ({
    SkinStoreFixture fixture,
    SkinStoreItem item,
    InstalledSkinSeekStyles styles,
  })
>
_installedFirefly({
  bool dropEmitterAsset = false,
  Future<Uint8List?> Function(String name, Map<String, Uint8List> assets)?
  readAsset,
  _FakeExportPicker? picker,
}) async {
  final pkg = _loadFixturePackage('firefly.zip');
  final installId = skinInstallIdOf(7);
  final item = skinStoreItemOf(
    7,
    id: pkg.manifest.id,
    name: pkg.manifest.name,
    state: SkinStoreItemState.installed,
    track: pkg.manifest.seekbar!.track,
  );
  final style = InstalledSkinSeekStyle(
    installId: installId,
    name: pkg.manifest.name,
    version: pkg.manifest.version,
    sha256: pkg.sha256,
    revision: 1,
    author: pkg.manifest.author,
    description: pkg.manifest.description,
    spec: pkg.manifest.seekbar!,
    readAsset: (name) async {
      if (readAsset != null) return readAsset(name, pkg.assets);
      return dropEmitterAsset ? null : pkg.assets[name];
    },
  );
  final fixture = SkinStoreFixture(
    repos: const [_hilodyRepo],
    items: [item],
    overrideRuntimeSkins: false,
    picker: picker,
  );
  return (
    fixture: fixture,
    item: item,
    styles: InstalledSkinSeekStyles([style]),
  );
}

Future<void> _waitExportButtonEnabled(WidgetTester tester) async {
  final btn = find.widgetWithText(OutlinedButton, 'Export preview images');
  await pumpUntil(
    tester,
    () =>
        btn.evaluate().isNotEmpty &&
        tester.widget<OutlinedButton>(btn).onPressed != null,
    what: 'export preview button enabled',
  );
  await tester.ensureVisible(btn);
  await tester.pump();
}

Future<void> _tapExportAndWait(
  WidgetTester tester,
  _FakeExportPicker picker, {
  String what = 'export flow settles',
}) async {
  final btn = find.widgetWithText(OutlinedButton, 'Export preview images');
  await tester.ensureVisible(btn);
  await tester.pump();
  await tester.tap(btn);
  await pumpUntil(tester, () => picker.settled.isCompleted, what: what);
  await tester.pump();
}

Future<({int width, int height})> _pngSize(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  try {
    return (width: image.width, height: image.height);
  } finally {
    image.dispose();
    codec.dispose();
  }
}

class _ThrowingBuildFrame extends StatelessWidget {
  const _ThrowingBuildFrame();

  @override
  Widget build(BuildContext context) => throw StateError('export build boom');
}

class _ThrowingLayoutFrame extends SingleChildRenderObjectWidget {
  const _ThrowingLayoutFrame();

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _ThrowingLayoutFrameBox();
}

class _ThrowingLayoutFrameBox extends RenderBox {
  @override
  void performLayout() => throw StateError('export layout boom');
}

class _ThrowingPaintFramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => throw StateError('export paint boom');

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

void main() {
  group('SkinPreviewPage export button', () {
    testWidgets(
      'non-iOS exports deterministic zip with 2 800x320 PNGs, uses real saved '
      'name in snackbar, and Xem thử keeps moving afterwards',
      (tester) async {
        final picker = _FakeExportPicker(
          createTarget: const SaveTarget(
            name: 'firefly-preview (1).zip',
            handle: 'content://mock/1',
          ),
        );
        final setup = await _installedFirefly(picker: picker);

        await pumpSkinPreview(
          tester,
          setup.fixture,
          target: InstalledSkinPreviewTarget(setup.item.installId),
          extraOverrides: [
            installedSkinSeekStylesProvider.overrideWith(
              () => _InstalledRuntimeStyles(setup.styles),
            ),
            documentPickerSupportedProvider.overrideWithValue(true),
          ],
        );
        await _waitExportButtonEnabled(tester);
        await _tapExportAndWait(tester, picker);

        expect(picker.createCalls, 1);
        expect(picker.lastSuggestedName, 'firefly-preview.zip');
        expect(picker.lastFilter?.extensions, ['zip']);
        expect(picker.lastFilter?.mimeTypes, ['application/zip']);
        expect(picker.writeCalls, 1);
        expect(find.text('Saved firefly-preview (1).zip'), findsOneWidget);

        final firstZip = picker.writtenBytes!;
        final archive = ZipDecoder().decodeBytes(firstZip);
        expect(archive.map((e) => e.name).toList(), [
          skinPreviewZipLightPath,
          skinPreviewZipDarkPath,
        ]);
        await tester.runAsync(() async {
          final lightSize = await _pngSize(archive[0].readBytes()!);
          final darkSize = await _pngSize(archive[1].readBytes()!);
          expect(lightSize.width, seekbarPreviewWidth);
          expect(lightSize.height, seekbarPreviewHeight);
          expect(darkSize.width, seekbarPreviewWidth);
          expect(darkSize.height, seekbarPreviewHeight);
        });

        // Export a second time -> require an actual second write with identical
        // zip bytes.
        picker.writtenBytes = null;
        picker.settled = Completer<void>();
        await _waitExportButtonEnabled(tester);
        await _tapExportAndWait(tester, picker, what: 'second export settles');
        expect(picker.createCalls, 2);
        expect(picker.writeCalls, 2);
        expect(picker.writtenBytes, equals(firstZip));

        // Xem thử live preview clock keeps advancing after export.
        // Pump multiple 50 ms frames (clock caps per-frame dt) to advance 2 s.
        expect(find.text('1:12'), findsOneWidget);
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.text('1:12'), findsNothing);
      },
    );

    testWidgets('iOS calls exportDocument and shows returned name', (
      tester,
    ) async {
      final picker = _FakeExportPicker(
        iosMode: true,
        iosReturnName: 'firefly-preview-copy.zip',
      );
      final setup = await _installedFirefly(picker: picker);

      await pumpSkinPreview(
        tester,
        setup.fixture,
        target: InstalledSkinPreviewTarget(setup.item.installId),
        extraOverrides: [
          installedSkinSeekStylesProvider.overrideWith(
            () => _InstalledRuntimeStyles(setup.styles),
          ),
          documentPickerSupportedProvider.overrideWithValue(true),
        ],
      );
      await _waitExportButtonEnabled(tester);
      await _tapExportAndWait(tester, picker);

      expect(picker.exportCalls, 1);
      expect(picker.createCalls, 0);
      expect(picker.lastSuggestedName, 'firefly-preview.zip');
      expect(find.text('Saved firefly-preview-copy.zip'), findsOneWidget);
    });

    testWidgets(
      'Linux overwrite prompt: cancelling skips write, confirming writes',
      (tester) async {
        final picker = _FakeExportPicker(
          createTarget: const SaveTarget(
            name: 'firefly-preview.zip',
            handle: '/tmp/firefly-preview.zip',
            localPath: '/tmp/firefly-preview.zip',
            exists: true,
          ),
        );
        final setup = await _installedFirefly(picker: picker);

        await pumpSkinPreview(
          tester,
          setup.fixture,
          target: InstalledSkinPreviewTarget(setup.item.installId),
          extraOverrides: [
            installedSkinSeekStylesProvider.overrideWith(
              () => _InstalledRuntimeStyles(setup.styles),
            ),
            documentPickerSupportedProvider.overrideWithValue(true),
          ],
        );
        await _waitExportButtonEnabled(tester);

        // First attempt: cancel replace dialog -> no write.
        await _tapExportAndWait(tester, picker);
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('Replace'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(picker.writeCalls, 0);

        // Second attempt: confirm Replace -> writes and shows snackbar.
        picker.settled = Completer<void>();
        await _waitExportButtonEnabled(tester);
        await _tapExportAndWait(tester, picker);
        await tester.pump(const Duration(milliseconds: 200));

        picker.settled = Completer<void>();
        await tester.tap(find.widgetWithText(FilledButton, 'Replace'));
        await pumpUntil(
          tester,
          () => picker.settled.isCompleted,
          what: 'replace write settles',
        );
        await tester.pump();

        expect(picker.writeCalls, 1);
        expect(find.text('Saved firefly-preview.zip'), findsOneWidget);
      },
    );

    testWidgets('write error calls discard and shows failure snackbar', (
      tester,
    ) async {
      final picker = _FakeExportPicker(
        createTarget: const SaveTarget(
          name: 'firefly-preview.zip',
          handle: 'content://mock/fail',
        ),
        writeResult: const Err(DocumentError.unwritable),
      );
      final setup = await _installedFirefly(picker: picker);

      await pumpSkinPreview(
        tester,
        setup.fixture,
        target: InstalledSkinPreviewTarget(setup.item.installId),
        extraOverrides: [
          installedSkinSeekStylesProvider.overrideWith(
            () => _InstalledRuntimeStyles(setup.styles),
          ),
          documentPickerSupportedProvider.overrideWithValue(true),
        ],
      );
      await _waitExportButtonEnabled(tester);
      await _tapExportAndWait(tester, picker);

      expect(picker.writeCalls, 1);
      expect(picker.discardCalls, 1);
      expect(picker.discardedTarget?.handle, 'content://mock/fail');
      expect(find.text("Couldn't export the preview images."), findsOneWidget);
    });

    testWidgets('thrown write calls discard and shows failure snackbar', (
      tester,
    ) async {
      final picker = _FakeExportPicker(
        createTarget: const SaveTarget(
          name: 'firefly-preview.zip',
          handle: 'content://mock/throw',
        ),
        writeError: StateError('disk vanished'),
      );
      final setup = await _installedFirefly(picker: picker);

      await pumpSkinPreview(
        tester,
        setup.fixture,
        target: InstalledSkinPreviewTarget(setup.item.installId),
        extraOverrides: [
          installedSkinSeekStylesProvider.overrideWith(
            () => _InstalledRuntimeStyles(setup.styles),
          ),
          documentPickerSupportedProvider.overrideWithValue(true),
        ],
      );
      await _waitExportButtonEnabled(tester);
      await _tapExportAndWait(tester, picker, what: 'thrown write discards');

      expect(picker.writeCalls, 1);
      expect(picker.discardCalls, 1);
      expect(picker.discardedTarget?.handle, 'content://mock/throw');
      expect(find.text("Couldn't export the preview images."), findsOneWidget);
    });

    testWidgets(
      'render errors in build, layout, or paint never open picker or write, '
      'report failure, and a subsequent export succeeds',
      (tester) async {
        final picker = _FakeExportPicker(
          createTarget: const SaveTarget(
            name: 'firefly-preview.zip',
            handle: 'content://mock/after-error',
          ),
        );
        final setup = await _installedFirefly(picker: picker);
        final target = InstalledSkinPreviewTarget(setup.item.installId);

        await pumpSkinPreview(
          tester,
          setup.fixture,
          target: target,
          extraOverrides: [
            installedSkinSeekStylesProvider.overrideWith(
              () => _InstalledRuntimeStyles(setup.styles),
            ),
            documentPickerSupportedProvider.overrideWithValue(true),
          ],
        );
        await _waitExportButtonEnabled(tester);

        final pageContext = tester.element(find.byType(SkinPreviewPage));
        final container = ProviderScope.containerOf(pageContext, listen: false);
        final dpr = tester.view.devicePixelRatio;
        final viewData = container.read(
          skinPreviewViewProvider(SkinPreviewInput(target: target, dpr: dpr)),
        );

        final badWrappers = <(String, Widget Function(Widget))>[
          ('build', (_) => const _ThrowingBuildFrame()),
          ('layout', (_) => const _ThrowingLayoutFrame()),
          (
            'paint',
            (_) => CustomPaint(
              size: const Size(400, 160),
              painter: _ThrowingPaintFramePainter(),
            ),
          ),
        ];

        for (final (label, wrapper) in badWrappers) {
          final forwarded = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = forwarded.add;
          try {
            await tester.runAsync(
              () => exportSkinPreviewZip(
                pageContext,
                data: viewData,
                view: tester.view,
                wrapFrame: wrapper,
              ),
            );
          } finally {
            FlutterError.onError = prevOnError;
          }
          await tester.pump();
          expect(
            forwarded,
            isNotEmpty,
            reason: '$label error should forward to FlutterError.onError',
          );
          expect(
            picker.createCalls,
            0,
            reason: '$label error must not open picker',
          );
          expect(
            picker.writeCalls,
            0,
            reason: '$label error must not write any file',
          );
          expect(
            find.text("Couldn't export the preview images."),
            findsOneWidget,
          );
        }

        // Subsequent normal export succeeds cleanly.
        await _tapExportAndWait(tester, picker, what: 'healthy export settles');
        expect(picker.createCalls, 1);
        expect(picker.writeCalls, 1);
        expect(picker.writtenBytes, isNotEmpty);
        expect(find.text('Saved firefly-preview.zip'), findsOneWidget);
      },
    );

    testWidgets(
      'popping page during slow export decode suppresses save picker, '
      'and a second export on a fresh preview page succeeds',
      (tester) async {
        final picker = _FakeExportPicker(
          createTarget: const SaveTarget(
            name: 'firefly-preview.zip',
            handle: 'content://mock/second-page',
          ),
        );
        Completer<void>? exportReadGate;
        final gateReached = Completer<void>();

        final setup = await _installedFirefly(
          picker: picker,
          readAsset: (name, assets) async {
            final gate = exportReadGate;
            if (gate != null) {
              if (!gateReached.isCompleted) gateReached.complete();
              await gate.future;
            }
            return assets[name];
          },
        );
        final target = InstalledSkinPreviewTarget(setup.item.installId);

        final harness = await pumpSkinPreview(
          tester,
          setup.fixture,
          target: target,
          extraOverrides: [
            installedSkinSeekStylesProvider.overrideWith(
              () => _InstalledRuntimeStyles(setup.styles),
            ),
            documentPickerSupportedProvider.overrideWithValue(true),
          ],
        );
        await _waitExportButtonEnabled(tester);

        // Hold DPR-2 export decode open, tap export, then pop the page before
        // decode finishes.
        exportReadGate = Completer<void>();
        await tester.tap(
          find.widgetWithText(OutlinedButton, 'Export preview images'),
        );
        await pumpUntil(
          tester,
          () => gateReached.isCompleted,
          what: 'slow export read started',
        );

        harness.router.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(SkinPreviewPage), findsNothing);

        // Now complete the stale decode -> must NOT open picker or show toast.
        exportReadGate.complete();
        exportReadGate = null;
        await settleIo(tester);
        expect(picker.createCalls, 0);
        expect(picker.writeCalls, 0);
        expect(find.byType(SnackBar), findsNothing);

        // Open a fresh preview page and export -> succeeds normally.
        unawaited(harness.router.push(SkinPaths.preview, extra: target));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await _waitExportButtonEnabled(tester);
        await _tapExportAndWait(tester, picker, what: 'second page export');

        expect(picker.createCalls, 1);
        expect(picker.writeCalls, 1);
        expect(find.text('Saved firefly-preview.zip'), findsOneWidget);
      },
    );

    for (final (label, makePicker, expectError) in [
      (
        'cancel fails silently',
        () => _FakeExportPicker(createTarget: null),
        false,
      ),
      (
        'busy fails silently',
        () => _FakeExportPicker(
          createError: const DocumentPickerException(
            DocumentPickerFailure.busy,
          ),
        ),
        false,
      ),
      (
        'unexpected error shows failure snackbar',
        () => _FakeExportPicker(createError: StateError('boom')),
        true,
      ),
    ]) {
      testWidgets(label, (tester) async {
        final picker = makePicker();
        final setup = await _installedFirefly(picker: picker);
        await pumpSkinPreview(
          tester,
          setup.fixture,
          target: InstalledSkinPreviewTarget(setup.item.installId),
          extraOverrides: [
            installedSkinSeekStylesProvider.overrideWith(
              () => _InstalledRuntimeStyles(setup.styles),
            ),
            documentPickerSupportedProvider.overrideWithValue(true),
          ],
        );
        await _waitExportButtonEnabled(tester);
        await _tapExportAndWait(tester, picker, what: '$label settles');

        if (expectError) {
          expect(find.byType(SnackBar), findsOneWidget);
          expect(
            find.text("Couldn't export the preview images."),
            findsOneWidget,
          );
        } else {
          expect(find.byType(SnackBar), findsNothing);
        }
      });
    }

    testWidgets(
      'refuses export and names broken asset when package asset is missing',
      (tester) async {
        final pkg = _loadFixturePackage('firefly.zip');
        final brokenPkg = SkinPackage(
          manifestBytes: pkg.manifestBytes,
          manifestText: pkg.manifestText,
          manifest: pkg.manifest,
          assets: const {},
          previews: pkg.previews,
          warnings: pkg.warnings,
          sha256: pkg.sha256,
          size: pkg.size,
        );
        final picker = _FakeExportPicker(
          createTarget: const SaveTarget(
            name: 'firefly-preview.zip',
            handle: 'content://mock/never',
          ),
        );
        final ops = FakeSkinOps();
        final held = sampleHeldSkin(
          installId: skinInstallIdOf(9),
          package: brokenPkg,
        );
        ops.onPrepareRepo = (_, _) async => Ok(held);
        final catalogItem = skinStoreItemOf(
          9,
          id: pkg.manifest.id,
          name: pkg.manifest.name,
          state: SkinStoreItemState.notInstalled,
          track: pkg.manifest.seekbar!.track,
        );
        final fixture = SkinStoreFixture(
          repos: const [_hilodyRepo],
          items: [catalogItem],
          skinOps: ops,
          picker: picker,
        );

        await pumpSkinPreview(
          tester,
          fixture,
          target: CatalogSkinPreviewTarget(catalogItem),
          extraOverrides: [
            documentPickerSupportedProvider.overrideWithValue(true),
          ],
        );
        await _waitExportButtonEnabled(tester);

        await tester.tap(
          find.widgetWithText(OutlinedButton, 'Export preview images'),
        );
        expect(pkg.manifest.seekbar!.emitter!.image, 'assets/firefly.png');
        const expectedMessage =
            "This skin has a broken file (firefly.png), so it can't be exported.";
        await pumpUntil(
          tester,
          () => find.text(expectedMessage).evaluate().isNotEmpty,
          what: 'broken asset snackbar shown',
        );

        expect(picker.createCalls, 0);
        expect(find.text(expectedMessage), findsOneWidget);
      },
    );

    testWidgets('hides button when documentPickerSupported is false', (
      tester,
    ) async {
      final setup = await _installedFirefly();
      await pumpSkinPreview(
        tester,
        setup.fixture,
        target: InstalledSkinPreviewTarget(setup.item.installId),
        extraOverrides: [
          installedSkinSeekStylesProvider.overrideWith(
            () => _InstalledRuntimeStyles(setup.styles),
          ),
          documentPickerSupportedProvider.overrideWithValue(false),
        ],
      );
      await settleIo(tester);
      expect(find.text('Export preview images'), findsNothing);
    });

    testWidgets('disables button while decoding is still in flight', (
      tester,
    ) async {
      final setup = await _installedFirefly();
      final decodeGate = Completer<DecodedSkin>();
      await pumpSkinPreview(
        tester,
        setup.fixture,
        target: InstalledSkinPreviewTarget(setup.item.installId),
        extraOverrides: [
          installedSkinSeekStylesProvider.overrideWith(
            () => _InstalledRuntimeStyles(setup.styles),
          ),
          seekSkinStyleProvider.overrideWith((ref, key) => decodeGate.future),
          documentPickerSupportedProvider.overrideWithValue(true),
        ],
      );
      final btn = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Export preview images'),
      );
      expect(btn.onPressed, isNull);
      decodeGate.complete(DecodedSkin());
      await tester.pump();
      await tester.pump();
      final enabledBtn = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Export preview images'),
      );
      expect(enabledBtn.onPressed, isNotNull);
    });
  });
}
