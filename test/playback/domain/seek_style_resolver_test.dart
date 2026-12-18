import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_draw.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart' as spec;

String _id(int n) => 'plugin-${n.toRadixString(16).padLeft(32, '0')}';
String _skinId(int n) => 'skin-${n.toRadixString(16).padLeft(32, '0')}';

InstalledSkinSeekStyle _skin(
  int n,
  spec.SeekbarTrack track, {
  int version = 1,
  String sha256 = 'sha1',
  int revision = 1,
  UnreadableReason? unreadable,
  bool noSpec = false,
  spec.SkinColor? primary,
  SkinAssetReader? readAsset,
}) => InstalledSkinSeekStyle(
  installId: _skinId(n),
  name: 'S$n',
  version: version,
  sha256: sha256,
  revision: revision,
  spec: noSpec ? null : spec.SeekbarSpec(track: track, primary: primary),
  readAsset: readAsset,
  unreadable: unreadable,
);

Map<String, InstalledSkinSeekStyle> _skinMap(List<InstalledSkinSeekStyle> l) =>
    {for (final s in l) s.installId: s};

InstalledSeekStyle _plugin(
  int n,
  spec.SeekbarTrack track, {
  UnreadableReason? unreadable,
  bool noSpec = false,
}) => InstalledSeekStyle(
  installId: _id(n),
  packageDir: 'v1-$n',
  name: 'P$n',
  revision: n,
  spec: noSpec ? null : spec.SeekbarSpec(track: track),
  unreadable: unreadable,
);

const _wave = spec.WaveTrack(kind: spec.WaveKind.dots);
const _squig = spec.SquigTrack();
const _strands = spec.StrandsTrack();
const _flat = spec.FlatTrack();

Map<String, InstalledSeekStyle> _map(List<InstalledSeekStyle> l) => {
  for (final p in l) p.installId: p,
};

ResolvedSeekStyles _resolve(
  SeekStyleChoice main,
  SeekFallbackChoice fallback,
  Map<String, InstalledSeekStyle>? installed,
) => resolveSeekStyle(main, fallback, installed);

const _bars = DrawnBuiltin(SeekBarStyle.bars);
const _thanhPhang = DrawnBuiltin(SeekBarStyle.flat);

void main() {
  const builtinFlat = BuiltinFallback(SeekBarFallback.flat);

  group('main style', () {
    test('built-in values resolve at once, even while loading', () {
      for (final installed in <Map<String, InstalledSeekStyle>?>[null, {}]) {
        final r = _resolve(
          const BuiltinSeekStyle(SeekBarStyle.mirror),
          builtinFlat,
          installed,
        );
        expect(r.shownMain, const DrawnBuiltin(SeekBarStyle.mirror));
        expect(r.mainPending, isFalse);
        expect(r.unreadableMain, isNull);
      }
    });

    test('a readable plugin is drawn', () {
      final p = _plugin(1, _wave);
      final r = _resolve(PluginSeekStyle(p.installId), builtinFlat, _map([p]));
      expect(r.shownMain, DrawnPlugin(p));
      expect(r.main, PluginSeekStyle(p.installId));
      expect(r.unreadableMain, isNull);
    });

    test('a missing plugin is Vạch, kept stored, nothing unreadable', () {
      final r = _resolve(PluginSeekStyle(_id(9)), builtinFlat, {});
      expect(r.shownMain, _bars);
      expect(r.main, PluginSeekStyle(_id(9)));
      expect(r.unreadableMain, isNull);
    });

    test('an unreadable plugin is Vạch and reported, kept stored', () {
      for (final reason in UnreadableReason.values) {
        final p = _plugin(1, _wave, unreadable: reason);
        final r = _resolve(
          PluginSeekStyle(p.installId),
          builtinFlat,
          _map([p]),
        );
        expect(r.shownMain, _bars, reason: '$reason');
        expect(r.unreadableMain, p);
        expect(r.main, PluginSeekStyle(p.installId));
      }
    });

    test('a plugin without a spec is unreadable', () {
      final p = _plugin(1, _wave, noSpec: true);
      expect(p.isReadable, isFalse);
      final r = _resolve(PluginSeekStyle(p.installId), builtinFlat, _map([p]));
      expect(r.shownMain, _bars);
      expect(r.unreadableMain, p);
    });

    test('while loading a stored plugin is pending: nothing drawn', () {
      final r = _resolve(PluginSeekStyle(_id(1)), builtinFlat, null);
      expect(r.shownMain, isNull);
      expect(r.mainPending, isTrue);
      expect(r.mainPending, isTrue);
      expect(r.unreadableMain, isNull);
      expect(
        drawnNeedsWaveform(
          r.shownMain,
          SquiggleSeekOptions.defaults,
          StrandsSeekOptions.defaults,
        ),
        isFalse,
      );
    });
  });

  group('fallback star', () {
    test('built-in star', () {
      expect(
        _resolve(
          const BuiltinSeekStyle(SeekBarStyle.bars),
          const BuiltinFallback(SeekBarFallback.squiggle),
          {},
        ).shownFallback,
        const DrawnBuiltin(SeekBarStyle.squiggle),
      );
      expect(
        _resolve(
          const BuiltinSeekStyle(SeekBarStyle.bars),
          builtinFlat,
          {},
        ).shownFallback,
        _thanhPhang,
      );
    });

    test('a flat or squiggle plugin can be the star', () {
      for (final track in <spec.SeekbarTrack>[_flat, _squig]) {
        final p = _plugin(1, track);
        final r = _resolve(
          const BuiltinSeekStyle(SeekBarStyle.bars),
          PluginFallback(p.installId),
          _map([p]),
        );
        expect(r.shownFallback, DrawnPlugin(p));
        expect(r.unreadableFallback, isNull);
      }
    });

    test(
      'a wave-based plugin is not eligible: Thanh phẳng, not unreadable',
      () {
        final p = _plugin(1, _wave);
        final r = _resolve(
          const BuiltinSeekStyle(SeekBarStyle.bars),
          PluginFallback(p.installId),
          _map([p]),
        );
        expect(r.shownFallback, _thanhPhang);
        expect(r.unreadableFallback, isNull);
        expect(r.fallback, PluginFallback(p.installId));
      },
    );

    test('missing star plugin: Thanh phẳng, stored value kept', () {
      final r = _resolve(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        PluginFallback(_id(7)),
        {},
      );
      expect(r.shownFallback, _thanhPhang);
      expect(r.unreadableFallback, isNull);
      expect(r.fallback, PluginFallback(_id(7)));
    });

    test('unreadable star plugin: Thanh phẳng and reported', () {
      final p = _plugin(1, _flat, unreadable: UnreadableReason.packageMissing);
      final r = _resolve(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        PluginFallback(p.installId),
        _map([p]),
      );
      expect(r.shownFallback, _thanhPhang);
      expect(r.unreadableFallback, p);
    });

    test('pending while loading keeps the stored star', () {
      final r = _resolve(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        PluginFallback(_id(1)),
        null,
      );
      expect(r.shownFallback, isNull);
      expect(r.fallbackPending, isTrue);
      expect(r.shownMain, isNotNull);
      expect(r.fallback, PluginFallback(_id(1)));
    });

    test('the main and the star resolve independently', () {
      final main = _plugin(1, _wave, unreadable: UnreadableReason.broken);
      final star = _plugin(2, _flat);
      final r = _resolve(
        PluginSeekStyle(main.installId),
        PluginFallback(star.installId),
        _map([main, star]),
      );
      expect(r.shownMain, _bars);
      expect(r.shownFallback, DrawnPlugin(star));
      expect(r.unreadableMain, main);
      expect(r.unreadableFallback, isNull);
    });
  });

  group('needs the waveform', () {
    const music = SquiggleSeekOptions(motion: SquiggleMotion.music);
    const drift = SquiggleSeekOptions.defaults;
    const strandsMusic = StrandsSeekOptions();
    const strandsDrift = StrandsSeekOptions(motion: SquiggleMotion.drift);

    test('built-in styles', () {
      for (final s in SeekBarStyle.values) {
        expect(
          drawnNeedsWaveform(DrawnBuiltin(s), music, strandsMusic),
          needsWaveform(s, music, strandsMusic),
        );
        expect(
          drawnNeedsWaveform(DrawnBuiltin(s), drift, strandsDrift),
          needsWaveform(s, drift, strandsDrift),
        );
      }
    });

    test('plugin by base', () {
      expect(
        drawnNeedsWaveform(DrawnPlugin(_plugin(1, _wave)), drift, strandsDrift),
        isTrue,
      );
      expect(
        drawnNeedsWaveform(DrawnPlugin(_plugin(1, _flat)), music, strandsMusic),
        isFalse,
      );
      expect(
        drawnNeedsWaveform(
          DrawnPlugin(_plugin(1, _squig)),
          music,
          strandsDrift,
        ),
        isTrue,
      );
      expect(
        drawnNeedsWaveform(
          DrawnPlugin(_plugin(1, _squig)),
          drift,
          strandsMusic,
        ),
        isFalse,
      );
    });
  });

  group('value equality', () {
    test('the same inputs resolve to equal values', () {
      final p = _plugin(1, _flat);
      ResolvedSeekStyles make() => _resolve(
        PluginSeekStyle(p.installId),
        PluginFallback(p.installId),
        _map([_plugin(1, _flat)]),
      );
      expect(make(), make());
      expect(make().hashCode, make().hashCode);
    });

    test('a changed plugin is a different value', () {
      final a = _plugin(1, _flat);
      final b = InstalledSeekStyle(
        installId: a.installId,
        packageDir: 'v2-1',
        name: a.name,
        revision: 2,
        spec: a.spec,
      );
      expect(
        _resolve(PluginSeekStyle(a.installId), builtinFlat, _map([a])),
        isNot(_resolve(PluginSeekStyle(a.installId), builtinFlat, _map([b]))),
      );
    });

    test('InstalledSeekStyles sorts by name then id and compares by value', () {
      final list = InstalledSeekStyles([
        _named(3, 'beta'),
        _named(2, 'Alpha'),
        _named(1, 'alpha'),
      ]);
      expect(list.list.map((s) => s.installId), [_id(1), _id(2), _id(3)]);
      expect(
        list,
        InstalledSeekStyles([
          _named(1, 'alpha'),
          _named(2, 'Alpha'),
          _named(3, 'beta'),
        ]),
      );
      expect(list, isNot(InstalledSeekStyles([_named(1, 'alpha')])));
    });
  });

  test('canBeFallback by base', () {
    expect(_plugin(1, _flat).canBeFallback, isTrue);
    expect(_plugin(1, _squig).canBeFallback, isTrue);
    expect(_plugin(1, _strands).canBeFallback, isTrue);
    expect(_plugin(1, _wave).canBeFallback, isFalse);
    expect(_plugin(1, _flat, noSpec: true).canBeFallback, isFalse);
  });

  group('skins', () {
    test(
      'readable skin main is drawn; missing and unreadable fall back to bars',
      () {
        final s = _skin(1, _wave);
        final ok = resolveSeekStyle(
          SkinSeekStyle(s.installId),
          builtinFlat,
          const {},
          installedSkins: _skinMap([s]),
        );
        expect(ok.shownMain, DrawnSkin(s));
        expect(ok.main, SkinSeekStyle(s.installId));
        expect(ok.unreadableSkinMain, isNull);

        final missing = resolveSeekStyle(
          SkinSeekStyle(_skinId(9)),
          builtinFlat,
          const {},
          installedSkins: const {},
        );
        expect(missing.shownMain, _bars);
        expect(missing.main, SkinSeekStyle(_skinId(9)));
        expect(missing.unreadableSkinMain, isNull);

        for (final reason in UnreadableReason.values) {
          final bad = _skin(2, _wave, unreadable: reason);
          final r = resolveSeekStyle(
            SkinSeekStyle(bad.installId),
            builtinFlat,
            const {},
            installedSkins: _skinMap([bad]),
          );
          expect(r.shownMain, _bars, reason: '$reason');
          expect(r.unreadableSkinMain, bad);
          expect(r.main, SkinSeekStyle(bad.installId));
        }

        final noSpec = _skin(3, _wave, noSpec: true);
        expect(noSpec.isReadable, isFalse);
        final rNoSpec = resolveSeekStyle(
          SkinSeekStyle(noSpec.installId),
          builtinFlat,
          const {},
          installedSkins: _skinMap([noSpec]),
        );
        expect(rNoSpec.shownMain, _bars);
        expect(rNoSpec.unreadableSkinMain, noSpec);
      },
    );

    test('pending while installedSkins is loading does not block built-in or plugin', () {
      final pendingSkin = resolveSeekStyle(
        SkinSeekStyle(_skinId(1)),
        builtinFlat,
        const {},
        installedSkins: null,
      );
      expect(pendingSkin.shownMain, isNull);
      expect(pendingSkin.mainPending, isTrue);
      expect(pendingSkin.unreadableSkinMain, isNull);
      expect(
        drawnNeedsWaveform(
          pendingSkin.shownMain,
          SquiggleSeekOptions.defaults,
          StrandsSeekOptions.defaults,
        ),
        isFalse,
      );

      final p = _plugin(1, _wave);
      final loadedPlugin = resolveSeekStyle(
        PluginSeekStyle(p.installId),
        builtinFlat,
        _map([p]),
        installedSkins: null,
      );
      expect(loadedPlugin.shownMain, DrawnPlugin(p));
      expect(loadedPlugin.mainPending, isFalse);

      final pendingStar = resolveSeekStyle(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        SkinFallback(_skinId(1)),
        const {},
        installedSkins: null,
      );
      expect(pendingStar.shownFallback, isNull);
      expect(pendingStar.fallbackPending, isTrue);
      expect(pendingStar.shownMain, _bars);
      expect(pendingStar.fallback, SkinFallback(_skinId(1)));
    });

    test('skin fallback allows flat, squiggle and strands; rejects wave and unreadable', () {
      for (final track in <spec.SeekbarTrack>[_flat, _squig, _strands]) {
        final s = _skin(1, track);
        expect(s.canBeFallback, isTrue);
        final r = resolveSeekStyle(
          const BuiltinSeekStyle(SeekBarStyle.bars),
          SkinFallback(s.installId),
          const {},
          installedSkins: _skinMap([s]),
        );
        expect(r.shownFallback, DrawnSkin(s));
        expect(r.unreadableSkinFallback, isNull);
      }

      final waveSkin = _skin(1, _wave);
      expect(waveSkin.canBeFallback, isFalse);
      final rWave = resolveSeekStyle(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        SkinFallback(waveSkin.installId),
        const {},
        installedSkins: _skinMap([waveSkin]),
      );
      expect(rWave.shownFallback, _thanhPhang);
      expect(rWave.unreadableSkinFallback, isNull);
      expect(rWave.fallback, SkinFallback(waveSkin.installId));

      final missing = resolveSeekStyle(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        SkinFallback(_skinId(8)),
        const {},
        installedSkins: const {},
      );
      expect(missing.shownFallback, _thanhPhang);
      expect(missing.unreadableSkinFallback, isNull);
      expect(missing.fallback, SkinFallback(_skinId(8)));

      final bad = _skin(2, _flat, unreadable: UnreadableReason.packageMissing);
      final rBad = resolveSeekStyle(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        SkinFallback(bad.installId),
        const {},
        installedSkins: _skinMap([bad]),
      );
      expect(rBad.shownFallback, _thanhPhang);
      expect(rBad.unreadableSkinFallback, bad);
    });

    test('runtime decode failure falls back and reports broken until version or sha changes', () {
      final v1 = _skin(1, _flat, version: 1, sha256: 'aaa');
      final failures = SkinDecodeFailures.empty.withFailure(v1);
      expect(failures.isFailed(v1), isTrue);
      expect(v1.effectiveUnreadable(failures), UnreadableReason.broken);

      final rMain = resolveSeekStyle(
        SkinSeekStyle(v1.installId),
        SkinFallback(v1.installId),
        const {},
        installedSkins: _skinMap([v1]),
        skinDecodeFailures: failures,
      );
      expect(rMain.shownMain, _bars);
      expect(rMain.unreadableSkinMain?.installId, v1.installId);
      expect(rMain.unreadableSkinMain?.unreadable, UnreadableReason.broken);
      expect(rMain.shownFallback, _thanhPhang);
      expect(rMain.unreadableSkinFallback?.installId, v1.installId);
      expect(rMain.unreadableSkinFallback?.unreadable, UnreadableReason.broken);

      // New version clears the match immediately.
      final v2 = _skin(1, _flat, version: 2, sha256: 'aaa');
      expect(failures.isFailed(v2), isFalse);
      final rV2 = resolveSeekStyle(
        SkinSeekStyle(v2.installId),
        SkinFallback(v2.installId),
        const {},
        installedSkins: _skinMap([v2]),
        skinDecodeFailures: failures,
      );
      expect(rV2.shownMain, DrawnSkin(v2));
      expect(rV2.shownFallback, DrawnSkin(v2));
      expect(rV2.unreadableSkinMain, isNull);

      // Same version with new sha also clears the match.
      final newSha = _skin(1, _flat, version: 1, sha256: 'bbb');
      expect(failures.isFailed(newSha), isFalse);
      expect(
        resolveSeekStyle(
          SkinSeekStyle(newSha.installId),
          builtinFlat,
          const {},
          installedSkins: _skinMap([newSha]),
          skinDecodeFailures: failures,
        ).shownMain,
        DrawnSkin(newSha),
      );
    });

    test('drawnNeedsWaveform and seekStyleDrawOf handle DrawnSkin', () {
      const music = SquiggleSeekOptions(motion: SquiggleMotion.music);
      const drift = SquiggleSeekOptions.defaults;
      const strandsMusic = StrandsSeekOptions();
      const strandsDrift = StrandsSeekOptions(motion: SquiggleMotion.drift);
      expect(
        drawnNeedsWaveform(DrawnSkin(_skin(1, _wave)), drift, strandsDrift),
        isTrue,
      );
      expect(
        drawnNeedsWaveform(DrawnSkin(_skin(1, _flat)), music, strandsMusic),
        isFalse,
      );
      expect(
        drawnNeedsWaveform(DrawnSkin(_skin(1, _squig)), music, strandsDrift),
        isTrue,
      );
      expect(
        drawnNeedsWaveform(DrawnSkin(_skin(1, _strands)), drift, strandsMusic),
        isTrue,
      );
      expect(
        drawnNeedsWaveform(DrawnSkin(_skin(1, _strands)), drift, strandsDrift),
        isFalse,
      );

      final coloured = _skin(
        4,
        _flat,
        primary: const spec.SkinRgbColor(0x112233),
      );
      final tuning = SeekStyleTuning.fromJson({
        'skin:${coloured.installId}': {'stroke': 'dots', 'colour': 'mine'},
      });
      final draw = seekStyleDrawOf(DrawnSkin(coloured), tuning);
      expect(draw.skin, coloured);
      expect(draw.plugin, isNull);
      expect(draw.base, SeekBarStyle.flat);
      expect(draw.flat.stroke, FlatStroke.dots);
      expect(draw.source, SeekColourSource.mine);
    });

    test(
      'InstalledSkinSeekStyle equality ignores readAsset closure identity',
      () {
        final a = _skin(1, _flat, readAsset: (_) async => null);
        final b = _skin(1, _flat, readAsset: (_) async => null);
        expect(identical(a, b), isFalse);
        expect(a, b);
        expect(a.hashCode, b.hashCode);
        expect(a, isNot(_skin(1, _flat, version: 2)));
        expect(a, isNot(_skin(1, _flat, sha256: 'other')));
        expect(a, isNot(_skin(1, _flat, revision: 2)));
      },
    );

    test(
      'InstalledSkinSeekStyles sorts by name then id and compares by value',
      () {
        InstalledSkinSeekStyle named(int n, String name) =>
            InstalledSkinSeekStyle(
              installId: _skinId(n),
              name: name,
              version: 1,
              sha256: 'sha-$n',
              revision: 1,
              spec: const spec.SeekbarSpec(track: _flat),
            );
        final list = InstalledSkinSeekStyles([
          named(3, 'beta'),
          named(2, 'Alpha'),
          named(1, 'alpha'),
        ]);
        expect(list.list.map((s) => s.installId), [
          _skinId(1),
          _skinId(2),
          _skinId(3),
        ]);
        expect(
          list,
          InstalledSkinSeekStyles([
            named(1, 'alpha'),
            named(2, 'Alpha'),
            named(3, 'beta'),
          ]),
        );
        expect(list, isNot(InstalledSkinSeekStyles([named(1, 'alpha')])));
      },
    );
  });
}

InstalledSeekStyle _named(int n, String name) => InstalledSeekStyle(
  installId: _id(n),
  packageDir: 'v1-$n',
  name: name,
  revision: 1,
  spec: const spec.SeekbarSpec(track: _flat),
);
