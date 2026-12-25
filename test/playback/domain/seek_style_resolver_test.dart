import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_draw.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart' as spec;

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

const _wave = spec.WaveTrack(kind: spec.WaveKind.dots);
const _squig = spec.SquigTrack();
const _strands = spec.StrandsTrack();
const _flat = spec.FlatTrack();

const _bars = DrawnBuiltin(SeekBarStyle.bars);
const _thanhPhang = DrawnBuiltin(SeekBarStyle.flat);

void main() {
  const builtinFlat = BuiltinFallback(SeekBarFallback.flat);

  group('built-in styles', () {
    test('built-in values resolve at once, even while loading', () {
      for (final skins in <Map<String, InstalledSkinSeekStyle>?>[null, {}]) {
        final r = resolveSeekStyle(
          const BuiltinSeekStyle(SeekBarStyle.mirror),
          builtinFlat,
          installedSkins: skins,
        );
        expect(r.shownMain, const DrawnBuiltin(SeekBarStyle.mirror));
        expect(r.mainPending, isFalse);
        expect(r.unreadableSkinMain, isNull);
      }
    });

    test('built-in star', () {
      expect(
        resolveSeekStyle(
          const BuiltinSeekStyle(SeekBarStyle.bars),
          const BuiltinFallback(SeekBarFallback.squiggle),
        ).shownFallback,
        const DrawnBuiltin(SeekBarStyle.squiggle),
      );
      expect(
        resolveSeekStyle(
          const BuiltinSeekStyle(SeekBarStyle.bars),
          builtinFlat,
        ).shownFallback,
        _thanhPhang,
      );
    });

    test('a skin that follows the music needs the waveform on any track', () {
      bool needs(spec.SeekbarSpec seekbar) => drawnNeedsWaveform(
        DrawnSkin(
          InstalledSkinSeekStyle(
            installId: _skinId(1),
            name: 'S',
            version: 1,
            sha256: 'sha',
            revision: 1,
            spec: seekbar,
          ),
        ),
        SquiggleSeekOptions.defaults,
        const StrandsSeekOptions(motion: SquiggleMotion.drift),
      );
      spec.SeekbarSpec thumb({spec.SeekbarMotion? bounce, double pulse = 0}) =>
          spec.SeekbarSpec(
            track: _flat,
            thumb: spec.SpriteThumb(
              image: 'assets/t.png',
              width: 16,
              height: 16,
              anchorX: 0.5,
              anchorY: 0.5,
              bob: (amount: 2, seconds: 2),
              bounce: bounce,
              pulse: pulse,
            ),
          );
      const scene = spec.SceneTrack(
        rest: 'assets/r.png',
        played: 'assets/p.png',
        tileWidth: 48,
      );
      expect(needs(thumb(bounce: (amount: 3, seconds: 0.5))), isTrue);
      expect(needs(thumb(pulse: 0.3)), isTrue);
      expect(
        needs(
          const spec.SeekbarSpec(
            track: scene,
            emitter: spec.SeekbarEmitter(
              image: 'assets/e.png',
              width: 4,
              height: 4,
              rate: 2,
              lifeMin: 1,
              lifeMax: 1,
              velocityXMin: 0,
              velocityXMax: 0,
              velocityYMin: 0,
              velocityYMax: 0,
              followMusic: true,
            ),
          ),
        ),
        isTrue,
      );
      expect(needs(thumb()), isFalse);
      expect(needs(thumb(bounce: (amount: 0, seconds: 0.5))), isFalse);
      expect(needs(const spec.SeekbarSpec(track: scene)), isFalse);
    });

    test('built-in drawnNeedsWaveform matches needsWaveform', () {
      const music = SquiggleSeekOptions(motion: SquiggleMotion.music);
      const drift = SquiggleSeekOptions.defaults;
      const strandsMusic = StrandsSeekOptions();
      const strandsDrift = StrandsSeekOptions(motion: SquiggleMotion.drift);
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
  });

  group('skins', () {
    test(
      'readable skin main is drawn; missing and unreadable fall back to bars',
      () {
        final s = _skin(1, _wave);
        final ok = resolveSeekStyle(
          SkinSeekStyle(s.installId),
          builtinFlat,
          installedSkins: _skinMap([s]),
        );
        expect(ok.shownMain, DrawnSkin(s));
        expect(ok.main, SkinSeekStyle(s.installId));
        expect(ok.unreadableSkinMain, isNull);

        final missing = resolveSeekStyle(
          SkinSeekStyle(_skinId(9)),
          builtinFlat,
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
          installedSkins: _skinMap([noSpec]),
        );
        expect(rNoSpec.shownMain, _bars);
        expect(rNoSpec.unreadableSkinMain, noSpec);
      },
    );

    test('pending while installedSkins is loading does not block built-in', () {
      final pendingSkin = resolveSeekStyle(
        SkinSeekStyle(_skinId(1)),
        builtinFlat,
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

      final pendingStar = resolveSeekStyle(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        SkinFallback(_skinId(1)),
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
        installedSkins: _skinMap([waveSkin]),
      );
      expect(rWave.shownFallback, _thanhPhang);
      expect(rWave.unreadableSkinFallback, isNull);
      expect(rWave.fallback, SkinFallback(waveSkin.installId));

      final missing = resolveSeekStyle(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        SkinFallback(_skinId(8)),
        installedSkins: const {},
      );
      expect(missing.shownFallback, _thanhPhang);
      expect(missing.unreadableSkinFallback, isNull);
      expect(missing.fallback, SkinFallback(_skinId(8)));

      final bad = _skin(2, _flat, unreadable: UnreadableReason.packageMissing);
      final rBad = resolveSeekStyle(
        const BuiltinSeekStyle(SeekBarStyle.bars),
        SkinFallback(bad.installId),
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
          installedSkins: _skinMap([newSha]),
          skinDecodeFailures: failures,
        ).shownMain,
        DrawnSkin(newSha),
      );
    });

    test('a scene whose decode failed gives way to the bars', () {
      final scene = _skin(
        3,
        const spec.SceneTrack(
          rest: 'assets/r.png',
          played: 'assets/p.png',
          tileWidth: 128,
        ),
      );
      final r = resolveSeekStyle(
        SkinSeekStyle(scene.installId),
        builtinFlat,
        installedSkins: _skinMap([scene]),
        skinDecodeFailures: SkinDecodeFailures.empty.withFailure(scene),
      );
      expect(r.shownMain, _bars);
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
