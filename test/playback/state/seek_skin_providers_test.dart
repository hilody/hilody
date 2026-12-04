import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/domain/install/install_id.dart';
import 'package:kanaru/src/plugins/domain/package/package_reader.dart';
import 'package:kanaru/src/plugins/domain/package/plugin_package.dart';
import 'package:kanaru/src/plugins/domain/package/seekbar_spec.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/playback/state/installed_seek_styles_provider.dart';
import 'package:kanaru/src/playback/state/seek_skin_providers.dart';

import '../../plugins/state/state_test_support.dart';
import '../support/fake_skin_codec.dart';

const _zips = 'test/plugins/fixtures/seekbar/zips';
const _url = 'https://repo.example.com/plugins.json';

class _Installed {
  _Installed(this.id, this.packageDir, this.package);

  final String id;
  final String packageDir;
  final PluginPackage package;

  SeekSkinKey key([double dpr = 2]) =>
      (installId: id, packageDir: packageDir, dpr: dpr);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late StateHarness h;
  late FakeCodecFactory codec;

  setUp(() {
    codec = FakeCodecFactory();
    h = StateHarness(
      more: [seekSkinLoaderProvider.overrideWithValue(codec.loader())],
    );
  });
  tearDown(() => h.dispose());

  /// Installs the sample [slug] with its assets written to disk.
  Future<_Installed> install(String slug, {bool writeFiles = true}) async {
    final package = switch (readPackage(
      File('$_zips/$slug.zip').readAsBytesSync(),
    )) {
      Ok(:final value) => value,
      Err(:final error) => fail('refused: $error'),
    };
    final id = repoInstallId(_url, slug);
    final dir = writeFiles
        ? await h.container.read(pluginFilesProvider).write(id, package)
        : 'v1-1';
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          id,
          PluginDraft.fromPackage(package, packageDir: dir),
          PluginSource.repo(_url, slug),
        );
    return _Installed(id, dir, package);
  }

  /// Waits for the plugin list the provider reads at build.
  Future<void> ready() async {
    await h.settled(installedSeekStylesProvider);
  }

  /// The skin of [p], held by a listener until the test ends (an auto
  /// dispose provider nobody listens to is disposed at its first await).
  Future<DecodedSkin> skinOf(_Installed p) {
    final provider = seekSkinProvider(p.key());
    h.addListener(h.container.listen(provider, (_, _) {}));
    return h.container.read(provider.future);
  }

  test('decodes the sprite and the emitter once, disposes them with the '
      'provider', () async {
    final p = await install('rocket');
    await ready();
    final sub = h.container.listen(seekSkinProvider(p.key()), (_, _) {});
    final skin = await h.container.read(seekSkinProvider(p.key()).future);
    expect(skin.thumb, isNotNull);
    expect(skin.emitter, isNotNull);
    expect(codec.calls, 2);
    expect(codec.live, 2);
    sub.close();
    await Future<void>.delayed(Duration.zero);
    expect(codec.live, 0, reason: 'each image disposed exactly once');
    expect(skin.isDisposed, isTrue);
    skin.dispose(); // a second dispose is a no-op
  });

  test('a rebuild of the plugin list does not touch a held skin', () async {
    final p = await install('rocket');
    await ready();
    final sub = h.container.listen(seekSkinProvider(p.key()), (_, _) {});
    final skin = await h.container.read(seekSkinProvider(p.key()).future);
    await install('neon');
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(skin.isDisposed, isFalse);
    expect(codec.live, 2);
    expect(h.container.read(seekSkinProvider(p.key())).value, same(skin));
    expect(codec.calls, 2, reason: 'never decoded again');
    sub.close();
  });

  test('dispose mid-decode: late images are disposed, none leak', () async {
    final p = await install('rocket');
    await ready();
    codec.hold = true;
    final sub = h.container.listen(seekSkinProvider(p.key()), (_, _) {});
    for (var i = 0; i < 20 && codec.heldCount == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(codec.heldCount, 1);
    sub.close();
    await Future<void>.delayed(Duration.zero);
    codec.release();
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(codec.live, 0);
    expect(codec.calls, 1, reason: 'the emitter was never decoded');
  });

  test(
    'at most two skins decode at once; a dropped job never starts',
    () async {
      final a = await install('rocket');
      final b = await install('snail');
      final c = await install('car');
      final d = await install('cat');
      await ready();
      codec.hold = true;
      final subs = [
        for (final p in [a, b, c])
          h.container.listen(seekSkinProvider(p.key()), (_, _) {}),
      ];
      for (var i = 0; i < 20 && codec.heldCount < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(codec.heldCount, 2);
      expect(codec.maxInFlight, 2);
      // A fourth waits too, then is dropped before a slot is free.
      final waiting = h.container.listen(seekSkinProvider(d.key()), (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      waiting.close();
      final dropped = subs.last;
      dropped.close();
      codec.release();
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(codec.maxInFlight, 2, reason: 'never more than two decodes');
      // Skins a and b are held; c and d were dropped without a decode or were
      // disposed: only a and b keep images.
      final heldImages = [
        for (final p in [a, b]) ...[
          if (h.container.read(seekSkinProvider(p.key())).value!.thumb != null)
            1,
          if (h.container.read(seekSkinProvider(p.key())).value!.emitter !=
              null)
            1,
        ],
      ].length;
      expect(codec.live, heldImages);
      for (final s in subs) {
        s.close();
      }
    },
  );

  test('an unreadable plugin or a stale package gives an empty skin, no '
      'decode', () async {
    final p = await install('rocket');
    await ready();
    final stale = await h.container.read(
      seekSkinProvider((installId: p.id, packageDir: 'v9-9', dpr: 2)).future,
    );
    expect(stale.thumb, isNull);
    final unknownProvider = seekSkinProvider((
      installId: repoInstallId(_url, 'nope'),
      packageDir: p.packageDir,
      dpr: 2,
    ));
    h.addListener(h.container.listen(unknownProvider, (_, _) {}));
    final unknown = await h.container.read(unknownProvider.future);
    expect(unknown.emitter, isNull);
    expect(codec.calls, 0);
  });

  test('an unreadable plugin has an empty skin, nothing decoded', () async {
    final p = await install('rocket');
    await h.db.customStatement(
      "UPDATE plugins SET manifest_json = 'not json' WHERE install_id = ?",
      [p.id],
    );
    await ready();
    final skin = await skinOf(p);
    expect(skin.thumb, isNull);
    expect(skin.emitter, isNull);
    expect(codec.calls, 0);
  });

  test('an asset that cannot be read leaves the skin without it', () async {
    final p = await install('rocket', writeFiles: false);
    await ready();
    final skin = await skinOf(p);
    expect(skin.thumb, isNull);
    expect(skin.emitter, isNull);
    expect(codec.calls, 0);
  });

  test('a refused decode is recorded by asset name, never thrown', () async {
    final p = await install('rocket');
    await ready();
    codec.frames = 3;
    final skin = await skinOf(p);
    expect(skin.thumb, isNull);
    expect(skin.problems.values.toSet(), {'frames'});
    expect(codec.live, 0);
  });

  group('decodeSkin', () {
    test('cancelling disposes what was decoded', () async {
      final p = await install('rocket');
      var cancelAfterFirst = false;
      final result = await decodeSkin(
        p.package.manifest.seekbar!,
        p.package.assets,
        2,
        loader: codec.loader(),
        isCancelled: () {
          final was = cancelAfterFirst;
          cancelAfterFirst = true;
          return was;
        },
      );
      expect(result, isNull);
      expect(codec.live, 0);
    });

    test('a skin without images decodes to an empty skin', () async {
      final p = await install('neon');
      final skin = (await decodeSkin(
        p.package.manifest.seekbar!,
        p.package.assets,
        2,
        loader: codec.loader(),
      ))!;
      expect(skin.thumb, isNull);
      expect(skin.emitter, isNull);
      expect(codec.calls, 0);
    });

    test('a missing asset is a problem by name', () async {
      final p = await install('rocket');
      final skin = (await decodeSkin(
        p.package.manifest.seekbar!,
        const {},
        2,
        loader: codec.loader(),
      ))!;
      expect(skin.problems.values, everyElement('missing'));
      expect(skin.problems, hasLength(2));
    });

    test('a Lottie thumb is left to the Lottie layer', () async {
      final spec = const SeekbarSpec(
        track: FlatTrack(),
        thumb: LottieThumb(
          lottie: 'assets/a.json',
          width: 16,
          height: 16,
          anchorX: 0.5,
          anchorY: 0.5,
        ),
      );
      final skin = (await decodeSkin(
        spec,
        const {},
        2,
        loader: codec.loader(),
      ))!;
      expect(skin.thumb, isNull);
      expect(skin.problems, isEmpty);
    });
  });

  test('packageSkinProvider decodes a held package and disposes it', () async {
    final p = await install('rocket');
    final held = HeldSkinPackage(
      spec: p.package.manifest.seekbar!,
      assets: p.package.assets,
      dpr: 2,
    );
    final sub = h.container.listen(packageSkinProvider(held), (_, _) {});
    final skin = await h.container.read(packageSkinProvider(held).future);
    expect(skin.thumb, isNotNull);
    expect(codec.live, 2);
    sub.close();
    await Future<void>.delayed(Duration.zero);
    expect(codec.live, 0);
  });
}
