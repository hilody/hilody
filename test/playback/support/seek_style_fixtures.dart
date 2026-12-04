import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/plugins/domain/install/install_id.dart';
import 'package:kanaru/src/plugins/domain/package/manifest_parser.dart';
import 'package:kanaru/src/platform/domain/setting.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/playback/domain/plugin_seek_style.dart';
import 'package:kanaru/src/playback/domain/seek_style_choice.dart';
import 'package:kanaru/src/playback/domain/seek_style_tuning.dart';
import 'package:kanaru/src/playback/state/installed_seek_styles_provider.dart';
import 'package:kanaru/src/playback/state/seek_bar_style_provider.dart';
import 'package:kanaru/src/playback/state/seek_skin_providers.dart';

import 'fake_skin_codec.dart';

const _manifests = 'test/plugins/fixtures/seekbar/manifests';

/// Slugs of every sample seek bar plugin of the plugins repository.
List<String> sampleSlugs() =>
    Directory(_manifests)
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last.replaceAll('.json', ''))
        .toList()
      ..sort();

/// The install id the sample [slug] gets in tests.
String sampleId(String slug) =>
    repoInstallId('https://repo.example.com/plugins.json', slug);

/// The sample [slug] as the app lists it. Read leniently, like a stored
/// manifest (a sample may name a feature install refuses).
InstalledSeekStyle sampleStyle(
  String slug, {
  UnreadableReason? unreadable,
  int revision = 1,
}) {
  final text = File('$_manifests/$slug.json').readAsStringSync();
  final manifest = switch (parseManifest(text, lenientSeekbar: true)) {
    Ok(:final value) => value,
    Err(:final error) => fail('sample $slug refused: $error'),
  };
  return InstalledSeekStyle(
    installId: sampleId(slug),
    packageDir: 'v1-1',
    name: manifest.name,
    revision: revision,
    spec: manifest.seekbar,
    unreadable: unreadable,
  );
}

/// The installed plugin list the test controls: replace [emit] to simulate an
/// install, a removal or the list going back to loading.
class FakeInstalledSeekStyles extends InstalledSeekStylesNotifier {
  FakeInstalledSeekStyles(Iterable<InstalledSeekStyle>? styles)
    : _initial = styles == null
          ? const AsyncLoading()
          : AsyncData(InstalledSeekStyles(styles));

  final AsyncValue<InstalledSeekStyles> _initial;

  @override
  AsyncValue<InstalledSeekStyles> build() => _initial;

  void emit(Iterable<InstalledSeekStyle> styles) =>
      state = AsyncData(InstalledSeekStyles(styles));

  Override get asOverride =>
      installedSeekStylesProvider.overrideWith(() => this);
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
  final built = <SeekSkinKey>[];
  final disposed = <SeekSkinKey>[];

  /// Style install ids of the keys currently alive.
  List<String> get live => [
    for (final k in built)
      if (!disposed.contains(k)) k.style.installId,
  ];

  Override get override => seekSkinProvider.overrideWith((ref, key) async {
    built.add(key);
    ref.onDispose(() => disposed.add(key));
    final spec = key.style.spec!;
    return DecodedSkin(
      thumb: spec.thumb == null ? null : thumb,
      emitter: spec.emitter == null ? null : emitter,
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

/// Starts the style choice at the plugin [slug].
Override mainStyleIs(String slug) => startsAt(
  seekStyleChoiceProvider,
  seekStyleChoiceSetting,
  PluginSeekStyle(sampleId(slug)),
);

/// Starts the ★ choice at the plugin [slug].
Override starIs(String slug) => startsAt(
  seekFallbackChoiceProvider,
  seekFallbackChoiceSetting,
  PluginFallback(sampleId(slug)),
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

/// A skin decode that never ends: the plugin's skin stays at its base.
final Override seekSkinNever = seekSkinProvider.overrideWith(
  (ref, key) => Completer<DecodedSkin>().future,
);
