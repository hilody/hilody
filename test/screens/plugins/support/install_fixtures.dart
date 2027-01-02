import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/install/update_diff.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/data/store_test_support.dart';
import '../../../plugins/domain/plugin_test_support.dart';
import '../../../support/fake_document_picker.dart';
import '../../../support/memory_settings_store.dart';
import 'plugin_fixtures.dart';

typedef Prepared = Result<HeldPackage, PrepareFailure>;

/// A held package read from a real zip of [manifest], with the review and
/// source a test needs.
HeldPackage heldOf({
  Map<String, Object?>? manifest,
  Map<String, Object> extra = const {},
  PackageReview review = const InstallReview(),
  HeldSource source = const RepoHeldSource(
    repoId: 1,
    repoUrl: 'https://repo1.example.com/plugins.json',
    slug: 'demo',
  ),
  String token = 'token-1',
}) => HeldPackage(
  token: token,
  package: packageOf(manifest, extra),
  installId: 'id-demo',
  source: source,
  review: review,
  snapshot: null,
);

UpdateReview updateReview({
  VersionOrder order = VersionOrder.newer,
  KindChange kind = KindChange.none,
}) => UpdateReview(UpdateDiff(versionOrder: order, kindChange: kind));

/// Records what the screens ask of the install services and answers from
/// fields a test sets.
class FakeInstallOps implements InstallOps {
  /// Answers every prepare call; replace per test.
  Future<Prepared> Function() onPrepare = () async => Ok(heldOf());
  final prepared = <String>[];

  /// Set to drive the progress of the next prepare calls and to see whether
  /// they were cancelled.
  Stream<PrepareProgress> progress = const Stream.empty();
  final cancels = <CancelToken>[];
  final discarded = <String>[];
  final installed = <String>[];
  final removed = <String>[];
  var updateCalls = <String>[];
  var updateAllCalls = 0;
  void Function(String installId)? onItemStart;
  void Function(String installId, InstallResult result)? onItemDone;
  final repairCalls = <String>[];
  Future<InstallResult> Function(String id) onRepair = (_) async =>
      const Installed('id-demo', InstallOutcome.repaired);
  FreeSlot? fullSlot;

  /// Replaces the answer of [freeSlotFull] (to make it throw).
  Future<FreeSlot?> Function(HeldPackage held)? onFreeSlotFull;
  Future<InstallResult> Function(String token) onInstall = (token) async =>
      const Installed('id-demo', InstallOutcome.installed);
  Future<UpdateRun> Function(String id) onUpdate = (_) async =>
      const UpdateRun(Installed('id-demo', InstallOutcome.updated), version: 4);
  Future<UpdateAllState> Function() onUpdateAll = () async =>
      const UpdateAllState();
  bool previewThrows = false;
  RemovePreview? preview = const RemovePreview(
    installId: 'id-demo',
    name: 'Demo',
    author: 'someone',
    version: 3,
    kind: null,
  );
  RemoveResult removeResult = RemoveResult.removed;

  PrepareOperation _op(String what) {
    prepared.add(what);
    cancels.add(CancelToken());
    return PrepareOperation(cancels.last, progress, onPrepare());
  }

  @override
  PrepareOperation prepareInstall(String installId) => _op('repo:$installId');
  @override
  PrepareOperation prepareUpdate(String installId) => _op('update:$installId');
  @override
  PrepareOperation prepareFile(PickedDocument doc) => _op('file:${doc.name}');
  @override
  PrepareOperation prepareLink(String link) => _op('link:$link');
  @override
  PrepareOperation prepareAfterRefresh(HeldPackage held) =>
      _op('refresh:${held.token}');
  final kept = <String>[];
  @override
  bool keep(String token) {
    kept.add(token);
    return true;
  }

  @override
  void discard(String token) => discarded.add(token);
  @override
  Future<FreeSlot?> freeSlotFull(HeldPackage held) async =>
      onFreeSlotFull != null ? onFreeSlotFull!(held) : fullSlot;
  @override
  Future<InstallResult> install(String token) {
    installed.add(token);
    return onInstall(token);
  }

  @override
  Future<UpdateRun> update(String installId) {
    updateCalls.add(installId);
    return onUpdate(installId);
  }

  @override
  Future<InstallResult> repair(String installId) {
    repairCalls.add(installId);
    return onRepair(installId);
  }

  @override
  Future<UpdateAllState> updateAll({
    void Function(String installId)? onStart,
    void Function(String installId, InstallResult result)? onDone,
  }) {
    updateAllCalls++;
    onItemStart = onStart;
    onItemDone = onDone;
    return onUpdateAll();
  }

  @override
  Future<RemovePreview?> removePreview(String installId) async =>
      previewThrows ? throw StateError('no database') : preview;
  @override
  Future<RemoveResult> remove(String installId) async {
    removed.add(installId);
    return removeResult;
  }
}

/// A picker that returns [doc] (or throws when [fails]) and reads nothing.
FakeDocumentPicker fakeZipPicker(PickedDocument? doc, {bool fails = false}) =>
    FakeDocumentPicker()
      ..onOpen = (_) async {
        if (fails) {
          throw const DocumentPickerException(DocumentPickerFailure.failed);
        }
        return doc;
      };

const narrowWindow = Size(400, 900);
const wideWindow = Size(1400, 1000);

/// A page with one button, [label], that runs [onTap] with its context, over
/// the install fakes. Snack bars land on its Scaffold.
Future<void> pumpFlowHost(
  WidgetTester tester, {
  required FakeInstallOps ops,
  required void Function(BuildContext context) onTap,
  Size size = narrowWindow,
  List<Override> overrides = const [],
  String label = 'go',
  Locale locale = const Locale('en'),

  /// False while something spins on purpose (a package that is still loading).
  bool settle = true,

  /// Reduced motion: a screen with a running clock (a seek bar preview) can
  /// then settle.
  bool reduceMotion = false,

  /// The settings the screens read and write (an empty store when null).
  MemorySettingsStore? settings,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        installOpsProvider.overrideWithValue(ops),
        repoViewsProvider.overrideWithValue(
          const AsyncData([
            RepoView(
              id: 1,
              name: 'Hilody Plugins',
              url: 'https://repo1.example.com/plugins.json',
              pluginCount: 3,
            ),
          ]),
        ),
        storeOpsProvider.overrideWithValue(FakeStoreOps()),
        deviceIdProvider.overrideWithValue('test-device'),
        settingsStoreProvider.overrideWithValue(
          settings ?? MemorySettingsStore(),
        ),
        ...overrides,
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: locale,
        localizationsDelegates: locale.languageCode == 'en'
            ? AppLocalizations.localizationsDelegates
            : [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => onTap(context),
                child: Text(label),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (locale.languageCode != 'en') {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
  await tester.tap(find.text(label));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// A lyrics manifest whose `plugin.json` has [change] applied to its
/// `metadata`.
Map<String, Object?> lyricsManifest({
  int version = 3,
  List<String> hosts = const ['music.example.com'],
  String author = 'someone',
}) => withMeta((m) {
  m['version'] = version;
  m['hosts'] = hosts;
  m['author'] = author;
});
