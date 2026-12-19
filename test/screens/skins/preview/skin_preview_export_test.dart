import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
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
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_target.dart';
import 'package:material_ui/material_ui.dart' show FilledButton, OutlinedButton;

import '../../../support/async_settle.dart';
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

class _FakeExportPicker implements DocumentPicker {
  _FakeExportPicker({
    this.iosMode = false,
    this.iosReturnName,
    this.createTarget,
    this.createError,
    this.writeResult = const Ok(null),
  });

  final bool iosMode;
  final String? iosReturnName;
  final SaveTarget? createTarget;
  final Object? createError;
  final Result<void, DocumentError> writeResult;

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
    if (writeResult is Ok) {
      _markSettled();
    }
    return writeResult;
  }

  @override
  Future<void> discard(SaveTarget target) async {
    discardCalls++;
    discardedTarget = target;
    _markSettled();
  }

  @override
  Future<PickedDocument?> openDocument(DocumentFilter filter) async => null;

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
  _FakeExportPicker? picker,
}) async {
  final pkg = _loadFixturePackage('firefly.zip');
  final installId = skinInstallIdOf(7);
  final item = skinStoreItemOf(
    7,
    id: pkg.manifest.id,
    name: pkg.manifest.name,
    state: SkinStoreItemState.installed,
    track: pkg.manifest.seekbar.track,
  );
  final style = InstalledSkinSeekStyle(
    installId: installId,
    name: pkg.manifest.name,
    version: pkg.manifest.version,
    sha256: pkg.sha256,
    revision: 1,
    author: pkg.manifest.author,
    description: pkg.manifest.description,
    spec: pkg.manifest.seekbar,
    readAsset: (name) async => dropEmitterAsset ? null : pkg.assets[name],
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

        // Export a second time -> identical zip bytes.
        picker.settled = Completer<void>();
        await _waitExportButtonEnabled(tester);
        await _tapExportAndWait(tester, picker, what: 'second export settles');
        expect(picker.writtenBytes, equals(firstZip));

        // Xem thử live preview clock keeps advancing after export.
        // Pump multiple 50 ms frames (clock caps per-frame dt) to advance 2 s.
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

        expect(
          find.text("Couldn't export the preview images."),
          expectError ? findsOneWidget : findsNothing,
        );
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
          seekbarPreview: pkg.seekbarPreview,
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
          track: pkg.manifest.seekbar.track,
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
        await pumpUntil(
          tester,
          () => find
              .textContaining('This skin has a broken file (')
              .evaluate()
              .isNotEmpty,
          what: 'broken asset snackbar shown',
        );

        expect(picker.createCalls, 0);
        expect(
          find.textContaining('This skin has a broken file ('),
          findsOneWidget,
        );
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
    });
  });
}
