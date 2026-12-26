import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_skin_seek_styles_provider.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart'
    show SceneTrack;
import 'package:hilody/src/plugins/domain/skins/skin_install_id.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';

import 'fake_skin_codec.dart';

const _skinZips = 'test/plugins/fixtures/skins/zips';

/// The hand-made scene skin lies beside the zips of the skins repository.
String _zipPath(String slug) => slug == 'scene'
    ? 'test/plugins/fixtures/skins/scene.zip'
    : '$_skinZips/$slug.zip';

/// Slugs of every sample seek bar skin of the skins repository.
List<String> sampleSlugs() =>
    Directory(_skinZips)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.zip'))
        .map((f) => f.uri.pathSegments.last.replaceAll('.zip', ''))
        .toList()
      ..sort();

/// The install id the sample skin [slug] gets in tests.
String sampleId(String slug) =>
    repoSkinInstallId('https://repo.example.com/skins.json', slug);

/// The sample skin [slug] as the app lists it, read from its fixture zip.
InstalledSkinSeekStyle sampleStyle(
  String slug, {
  UnreadableReason? unreadable,
  int revision = 1,
}) {
  final bytes = File(_zipPath(slug)).readAsBytesSync();
  final pkg = switch (readSkinPackage(bytes)) {
    Ok(:final value) => value,
    Err(:final error) => fail('sample skin $slug refused: $error'),
  };
  final manifest = pkg.manifest;
  return InstalledSkinSeekStyle(
    installId: sampleId(slug),
    name: manifest.name,
    version: manifest.version,
    sha256: pkg.sha256,
    revision: revision,
    author: manifest.author.isEmpty ? null : manifest.author,
    description: manifest.description,
    spec: manifest.seekbar!,
    readAsset: (name) async => pkg.assets[name],
    readPreview: (path) async => path == manifest.seekbarPreview.dark
        ? pkg.seekbarPreview.dark
        : pkg.seekbarPreview.light,
    unreadable: unreadable,
    previewLight: manifest.seekbarPreview.light,
    previewDark: manifest.seekbarPreview.dark,
  );
}

/// The installed skin list the test controls: call [emit] to simulate an
/// install, a removal or a list update.
class FakeInstalledSeekStyles extends InstalledSkinSeekStylesNotifier {
  FakeInstalledSeekStyles(Iterable<InstalledSkinSeekStyle>? styles)
    : _initial = styles == null
          ? const AsyncLoading()
          : AsyncData(InstalledSkinSeekStyles(styles));

  final AsyncValue<InstalledSkinSeekStyles> _initial;

  @override
  AsyncValue<InstalledSkinSeekStyles> build() => _initial;

  void emit(Iterable<InstalledSkinSeekStyle> styles) =>
      state = AsyncData(InstalledSkinSeekStyles(styles));

  Override get asOverride =>
      installedSkinSeekStylesProvider.overrideWith(() => this);
}

/// Replaces the skin decoder with images made once by the test; records which
/// keys were built and which were disposed (nobody listens to them any more).
class SkinSpy {
  SkinSpy(this.thumb, this.emitter);

  /// Makes the shared images; call inside `tester.runAsync`.
  static Future<SkinSpy> create() async =>
      SkinSpy(await makeTestImage(), await makeTestImage());

  final ui.Image thumb;
  final ui.Image emitter;
  final built = <SeekSkinStyleKey>[];
  final disposed = <SeekSkinStyleKey>[];

  /// Style install ids of the keys currently alive.
  List<String> get live => [
    for (final k in built)
      if (!disposed.contains(k)) k.style.installId,
  ];

  Override get override => seekSkinStyleProvider.overrideWith((ref, key) async {
    built.add(key);
    ref.onDispose(() => disposed.add(key));
    final spec = key.style.spec!;
    final scene = spec.track is SceneTrack;
    return DecodedSkin(
      thumb: spec.thumb == null ? null : thumb,
      emitter: spec.emitter == null ? null : emitter,
      sceneRest: scene ? thumb : null,
      scenePlayed: scene ? emitter : null,
    );
  });
}

/// A setting notifier that starts at [initial] instead of the stored value.
class _Starts<T> extends SettingNotifier<T> {
  _Starts(super.setting, this.initial);

  final T initial;

  @override
  T build() => initial;
}

/// Starts [provider] at [initial] without touching the store.
Override startsAt<T>(
  NotifierProvider<SettingNotifier<T>, T> provider,
  Setting<T> setting,
  T initial,
) => provider.overrideWith(() => _Starts<T>(setting, initial));

/// Starts the style choice at the skin [slug].
Override mainStyleIs(String slug) => startsAt(
  seekStyleChoiceProvider,
  seekStyleChoiceSetting,
  SkinSeekStyle(sampleId(slug)),
);

/// Starts the ★ choice at the skin [slug].
Override starIs(String slug) => startsAt(
  seekFallbackChoiceProvider,
  seekFallbackChoiceSetting,
  SkinFallback(sampleId(slug)),
);

class _StartsTuning extends SeekStyleTuningNotifier {
  _StartsTuning(this.initial);

  final SeekStyleTuning initial;

  @override
  SeekStyleTuning build() => initial;
}

/// Starts the tuning as if [values] of the style [id] were stored (the
/// lenient decode of the setting; the origin and the locks are the reader's
/// job, which is what is tested).
Override tuningOf(String id, Map<String, String> values) {
  final tuning = SeekStyleTuning.fromJson({id: values});
  return seekStyleTuningProvider.overrideWith(() => _StartsTuning(tuning));
}

/// A skin decode that never ends: the skin stays at its base.
final Override seekSkinNever = seekSkinStyleProvider.overrideWith(
  (ref, key) => Completer<DecodedSkin>().future,
);
