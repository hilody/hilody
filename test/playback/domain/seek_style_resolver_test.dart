import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart' as spec;

String _id(int n) => 'plugin-${n.toRadixString(16).padLeft(32, '0')}';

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
    expect(_plugin(1, _wave).canBeFallback, isFalse);
    expect(_plugin(1, _flat, noSpec: true).canBeFallback, isFalse);
  });
}

InstalledSeekStyle _named(int n, String name) => InstalledSeekStyle(
  installId: _id(n),
  packageDir: 'v1-$n',
  name: name,
  revision: 1,
  spec: const spec.SeekbarSpec(track: _flat),
);
