import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/skin_style_origin.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart' as spec;

import '../../support/memory_settings_store.dart';

final _empty = SeekStyleTuning.empty;

void main() {
  group('sparse writes', () {
    test(
      'a value equal to the origin removes the key, an empty style goes',
      () {
        final t = _empty.withValue('bars', 'density', 'loose');
        expect(t.toJson(), {
          'bars': {'density': 'loose'},
        });
        final back = t.withValue('bars', 'density', 'mid');
        expect(back, _empty);
        expect(back.toJson(), isEmpty);
      },
    );

    test('per-key reset and style reset go back to the origin', () {
      final t = _empty
          .withValue('flat', 'stroke', 'dots')
          .withValue('flat', 'effect', 'comet');
      expect(
        t.withoutKey('flat', 'stroke').flatOptions('flat'),
        const FlatSeekOptions(effect: FlatEffect.comet),
      );
      expect(t.withoutStyle('flat'), _empty);
      expect(t.withoutStyle('bars'), t);
    });

    test('styles are independent: a change in bars leaves dots alone', () {
      final t = _empty
          .withValue('dots', 'rest', 'outline')
          .withValue('bars', 'density', 'dense');
      expect(t.waveOptions('bars').rest, WaveRest.dim);
      expect(t.waveOptions('bars').density, WaveDensity.dense);
      expect(t.waveOptions('dots').density, WaveDensity.mid);
      expect(t.waveOptions('dots').rest, WaveRest.outline);
      expect(t.withoutStyle('bars').waveOptions('dots').rest, WaveRest.outline);
    });

    test('unknown id, key or value is never stored', () {
      expect(_empty.withValue('plugin:x', 'density', 'loose'), _empty);
      expect(_empty.withValue('bars', 'amplitude', 'low'), _empty);
      expect(_empty.withValue('bars', 'density', 'huge'), _empty);
      expect(_empty.withValue('bars', 'stroke', 'dots'), _empty);
    });

    test('a reader overlays only its own group: no thumb leak', () {
      final t = _empty
          .withValue('flat', 'thumb', 'none')
          .withValue('squiggle', 'thumb', 'dot');
      expect(t.squiggleOptions('flat'), SquiggleSeekOptions.defaults);
      expect(t.flatOptions('squiggle'), FlatSeekOptions.defaults);
      expect(t.flatOptions('flat').thumb, SeekThumb.none);
      expect(t.squiggleOptions('squiggle').thumb, SeekThumb.dot);
      expect(t.waveOptions('flat'), WaveSeekOptions.defaults);
    });

    test('the flat group has stroke, the wave group does not', () {
      final t = _empty.withValue('flat', 'stroke', 'dashes');
      expect(t.flatOptions('flat').stroke, FlatStroke.dashes);
      expect(t.changedKeys('flat', seekOriginOf('flat')!), ['stroke']);
    });
  });

  group('normalising against a moved origin', () {
    final moved = {...seekOriginOf('bars')!, 'density': 'dense'};

    test('a stored value equal to the new origin is no change', () {
      final t = SeekStyleTuning.fromJson({
        'bars': {'density': 'dense', 'rest': 'outline'},
      });
      expect(t.changedKeys('bars', moved), ['rest']);
      expect(t.changedKeys('bars', seekOriginOf('bars')!), ['density', 'rest']);
      // Moved origin: the dense value is the origin, so no reset is offered.
      expect(
        SeekStyleTuning.fromJson({
          'bars': {'density': 'dense'},
        }).changedKeys('bars', moved),
        isEmpty,
      );
    });

    test('the next write of any key drops the value equal to the origin', () {
      final t = SeekStyleTuning.fromJson({
        'bars': {'density': 'dense'},
      }).withValue('bars', 'rest', 'hidden', origin: moved);
      expect(t.toJson(), {
        'bars': {'rest': 'hidden'},
      });
    });

    test('withoutKey also normalises the rest of the entry', () {
      final t = SeekStyleTuning.fromJson({
        'bars': {'density': 'dense', 'rest': 'hidden'},
      }).withoutKey('bars', 'rest', origin: moved);
      expect(t, _empty);
    });
  });

  group('codec', () {
    test('non-map gives empty', () {
      for (final bad in <Object?>[
        null,
        'x',
        3,
        [1],
      ]) {
        expect(SeekStyleTuning.fromJson(bad), _empty);
      }
    });

    test('bad entries are skipped, the others kept', () {
      final t = SeekStyleTuning.fromJson({
        'bars': {
          'density': 'loose',
          'rest': 7,
          'bogus': 'x',
          'feedback': 'zzz',
        },
        'dots': 'nope',
        'ghost': {'density': 'loose'},
        'plugin:abc': {'density': 'loose'},
        'flat': {'stroke': 'dots'},
      });
      expect(t.toJson(), {
        'bars': {'density': 'loose'},
        'flat': {'stroke': 'dots'},
      });
    });

    test('equal content is equal whatever the order, hash included', () {
      final a = SeekStyleTuning.fromJson({
        'bars': {'density': 'loose', 'rest': 'hidden'},
        'flat': {'stroke': 'dots'},
      });
      final b = SeekStyleTuning.fromJson({
        'flat': {'stroke': 'dots'},
        'bars': {'rest': 'hidden', 'density': 'loose'},
      });
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(_empty));
    });

    test('re-decoding what a write produced yields an equal object', () {
      final t = _empty
          .withValue('flat', 'stroke', 'dashes')
          .withValue('bars', 'density', 'loose');
      final again = seekStyleTuningSetting.decode(
        seekStyleTuningSetting.encode(t),
      );
      expect(again, t);
      expect(seekStyleTuningSetting.key, 'playback.seek_bar_tuning');
    });
  });

  group('provider', () {
    late ProviderContainer container;
    late MemorySettingsStore store;

    setUp(() {
      store = MemorySettingsStore();
      container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
    });

    test('interleaved updates to different styles both survive', () async {
      final notifier = container.read(seekStyleTuningProvider.notifier);
      final first = notifier.update(
        (t) => t.withValue('bars', 'density', 'loose'),
      );
      final second = notifier.update(
        (t) => t.withValue('flat', 'stroke', 'dots'),
      );
      await Future.wait([first, second]);
      final t = container.read(seekStyleTuningProvider);
      expect(waveOptionsOf(t, SeekBarStyle.bars).density, WaveDensity.loose);
      expect(flatOptionsOf(t, SeekBarStyle.flat).stroke, FlatStroke.dots);
      expect(store.read('playback.seek_bar_tuning'), {
        'bars': {'density': 'loose'},
        'flat': {'stroke': 'dots'},
      });
    });

    test(
      'the store change event after a write does not notify twice',
      () async {
        var notified = 0;
        container.listen(seekStyleTuningProvider, (_, _) => notified++);
        await container
            .read(seekStyleTuningProvider.notifier)
            .update((t) => t.withValue('flat', 'stroke', 'dots'));
        await Future<void>.delayed(Duration.zero);
        expect(notified, 1);
      },
    );

    test('a select on one style ignores a change of another', () async {
      final seen = <WaveSeekOptions>[];
      container.listen(
        seekStyleTuningProvider.select(
          (t) => waveOptionsOf(t, SeekBarStyle.bars),
        ),
        (_, next) => seen.add(next),
      );
      final notifier = container.read(seekStyleTuningProvider.notifier);
      await notifier.update((t) => t.withValue('flat', 'stroke', 'dots'));
      await notifier.update((t) => t.withValue('dots', 'density', 'dense'));
      expect(seen, isEmpty);
      await notifier.update((t) => t.withValue('bars', 'density', 'dense'));
      expect(seen.single.density, WaveDensity.dense);
    });
    test('retired plugin:<id> tuning entries are ignored on read and dropped on first write', () async {
      const retiredPlugin = 'plugin:plugin-0123456789abcdef0123456789abcdef';
      await store.write('playback.seek_bar_tuning', {
        retiredPlugin: {'stroke': 'dots', 'colour': 'mine'},
        'bars': {'density': 'loose'},
      });

      final read = container.read(seekStyleTuningProvider);
      expect(read.toJson(), {
        'bars': {'density': 'loose'},
      });
      expect(read.entryOf(retiredPlugin), isNull);
      expect(read.flatOptions(retiredPlugin), FlatSeekOptions.defaults);
      // Reading does not rewrite the store yet.
      expect(
        (store.read('playback.seek_bar_tuning')! as Map).containsKey(
          retiredPlugin,
        ),
        isTrue,
      );

      // First write cleans up the stale plugin:<id> tuning entry.
      await container
          .read(seekStyleTuningProvider.notifier)
          .update((t) => t.withValue('flat', 'stroke', 'dots'));
      expect(store.read('playback.seek_bar_tuning'), {
        'bars': {'density': 'loose'},
        'flat': {'stroke': 'dots'},
      });
    });
  });

  group('skin styles tuning rules', () {
    const id = 'skin:skin-0123456789abcdef0123456789abcdef';
    const retiredPluginId = 'plugin:plugin-0123456789abcdef0123456789abcdef';
    const flatOrigin = {
      'thickness': 'thin',
      'stroke': 'solid',
      'thumb': 'bar',
      'effect': 'off',
      'colour': 'plugin',
    };
    const waveOrigin = {'density': 'mid', 'rest': 'dim', 'feedback': 'off'};

    test(
      'ids are shape checked on load and retired plugin:<id> is ignored',
      () {
        final t = SeekStyleTuning.fromJson({
          id: {'density': 'dense'},
          retiredPluginId: {'density': 'dense'},
          'skin:x': {'density': 'dense'},
          'skin:skin-zz': {'density': 'dense'},
          'skin:': {'density': 'dense'},
        });
        expect(t.toJson().keys, [id]);
      },
    );

    test('the entry may hold any group key and colour; bad values go', () {
      final t = SeekStyleTuning.fromJson({
        id: {
          'density': 'dense',
          'stroke': 'dots',
          'colour': 'mine',
          'amplitude': 'huge',
          'unknown': 'x',
        },
      });
      expect(t.toJson()[id], {
        'density': 'dense',
        'stroke': 'dots',
        'colour': 'mine',
      });
    });

    test('a write stores only the keys of the base of the origin', () {
      final t = _empty
          .withValue(id, 'stroke', 'dots', origin: flatOrigin)
          .withValue(id, 'density', 'dense', origin: flatOrigin);
      expect(t.toJson()[id], {'stroke': 'dots'});
    });

    test('a base change: keys of the old base are ignored, then dropped', () {
      final flatTuned = _empty
          .withValue(id, 'thickness', 'thick', origin: flatOrigin)
          .withValue(id, 'stroke', 'dots', origin: flatOrigin);
      // The plugin updated to a wave base.
      final wave = flatTuned.waveOptions(id);
      expect(wave, WaveSeekOptions.defaults);
      expect(
        flatTuned.waveOptions(
          id,
          origin: const WaveSeekOptions(density: WaveDensity.dense),
        ),
        const WaveSeekOptions(density: WaveDensity.dense),
      );
      expect(flatTuned.changedKeys(id, waveOrigin), isEmpty);
      final next = flatTuned.withValue(
        id,
        'density',
        'loose',
        origin: waveOrigin,
      );
      expect(next.toJson()[id], {'density': 'loose'});
    });

    test('locked keys are never applied, whatever is stored', () {
      final t = SeekStyleTuning.fromJson({
        id: {'feedback': 'jelly', 'density': 'dense'},
      });
      final o = t.waveOptions(
        id,
        origin: WaveSeekOptions.fromJson({...waveOrigin, 'feedback': 'off'}),
        locked: const {'feedback'},
      );
      expect(o.feedback, WaveFeedback.off);
      expect(o.density, WaveDensity.dense);
      final flat =
          SeekStyleTuning.fromJson({
            id: {'effect': 'comet', 'thumb': 'dot', 'thickness': 'thick'},
          }).flatOptions(
            id,
            origin: const FlatSeekOptions(thumb: SeekThumb.none),
            locked: const {'effect', 'thumb'},
          );
      expect(flat.effect, FlatEffect.off);
      expect(flat.thumb, SeekThumb.none);
      expect(flat.thickness, FlatThickness.thick);
    });

    test('writes never store a locked key', () {
      final t = _empty.withValue(
        id,
        'effect',
        'comet',
        origin: flatOrigin,
        locked: const {'effect'},
      );
      expect(t, _empty);
    });

    test('the squiggle and flat groups share thumb without crossing', () {
      final t = _empty.withValue(
        id,
        'thumb',
        'dot',
        origin: {...flatOrigin, 'thumb': 'none'},
      );
      expect(t.flatOptions(id).thumb, SeekThumb.dot);
      expect(t.squiggleOptions(id).thumb, SeekThumb.dot);
      expect(t.waveOptions(id), WaveSeekOptions.defaults);
    });

    test('colour is valid only for a plugin with own colours', () {
      final own = _empty.withValue(id, 'colour', 'mine', origin: flatOrigin);
      expect(own.colourOf(id, ownColours: true), 'mine');
      // The plugin lost its colours: the stored value is ignored, and the
      // next write drops it (its origin has no colour key).
      expect(own.colourOf(id, ownColours: false), isNull);
      final noColour = {...flatOrigin}..remove('colour');
      final next = own.withValue(id, 'stroke', 'dots', origin: noColour);
      expect(next.toJson()[id], {'stroke': 'dots'});
      // Back to the origin value removes the key.
      expect(own.withValue(id, 'colour', 'plugin', origin: flatOrigin), _empty);
      expect(_empty.colourOf(id, ownColours: true), isNull);
      expect(own.colourOf('bars', ownColours: true), isNull);
    });

    test('a plugin id without an origin changes nothing', () {
      expect(_empty.withValue(id, 'stroke', 'dots'), _empty);
      expect(seekOriginOf(id), isNull);
    });

    test('built-in ids never accept colour', () {
      expect(_empty.withValue('flat', 'colour', 'mine'), _empty);
      expect(
        SeekStyleTuning.fromJson({
          'flat': {'colour': 'mine'},
        }),
        _empty,
      );
    });

    test('reset to the origin removes the entry', () {
      final t = _empty.withValue(id, 'stroke', 'dots', origin: flatOrigin);
      expect(t.withoutStyle(id), _empty);
      expect(t.withoutKey(id, 'stroke', origin: flatOrigin), _empty);
    });
  });

  group('entryOf / withEntry (undo of a reset)', () {
    test('entryOf is null without changes, else a copy of them', () {
      final t = _empty.withValue('bars', 'density', 'dense');
      expect(_empty.entryOf('bars'), isNull);
      expect(t.entryOf('bars'), {'density': 'dense'});
      expect(() => t.entryOf('bars')!['x'] = 'y', throwsUnsupportedError);
    });

    test('withEntry puts the exact values back after withoutStyle', () {
      final t = _empty
          .withValue('bars', 'density', 'dense')
          .withValue('bars', 'rest', 'outline')
          .withValue('dots', 'density', 'loose');
      final entry = t.entryOf('bars');
      final reset = t.withoutStyle('bars');
      expect(reset.entryOf('bars'), isNull);
      expect(reset.withEntry('bars', entry), t);
    });

    test('a null entry removes the style', () {
      final t = _empty.withValue('bars', 'density', 'dense');
      expect(t.withEntry('bars', null), _empty);
    });
  });

  group('skin styles', () {
    const installId = 'skin-0123456789abcdef0123456789abcdef';
    const id = 'skin:$installId';
    const pluginId = 'plugin:plugin-0123456789abcdef0123456789abcdef';

    test('recognises valid skin ids and rejects malformed ones', () {
      expect(isSkinTuningId(id), isTrue);
      expect(isSkinTuningId(pluginId), isFalse);
      expect(
        isSkinTuningId('skin:plugin-0123456789abcdef0123456789abcdef'),
        isFalse,
      );
      expect(isSkinTuningId('skin:x'), isFalse);
      expect(isSkinTuningId('bars'), isFalse);
      expect(seekOriginOf(id), isNull);
    });

    test('codec keeps valid keys of skin entries and drops garbage', () {
      final t = SeekStyleTuning.fromJson({
        id: {
          'density': 'dense',
          'stroke': 'dots',
          'colour': 'mine',
          'amplitude': 'huge',
          'unknown': 'x',
        },
        'skin:bad': {'stroke': 'dots'},
      });
      expect(t.toJson(), {
        id: {'density': 'dense', 'stroke': 'dots', 'colour': 'mine'},
      });
    });

    test('writes, overlays, locks and colour work through SkinStyleOrigin', () {
      final origin = skinOrigin(
        const spec.SeekbarSpec(
          track: spec.FlatTrack(),
          primary: spec.SkinRgbColor(0x112233),
        ),
      );
      expect(SkinStyleOrigin.tuningId(installId), id);
      final tuned = origin
          .withValue(_empty, installId, 'stroke', 'dots')
          .withValue(
            id,
            'effect',
            'comet',
            origin: origin.values,
            locked: origin.locked,
          );
      final withColour = origin.withValue(tuned, installId, 'colour', 'mine');
      expect(withColour.toJson(), {
        id: {'stroke': 'dots', 'colour': 'mine'},
      });
      expect(
        origin.flatOptions(withColour, installId),
        const FlatSeekOptions(stroke: FlatStroke.dots, effect: FlatEffect.off),
      );
      expect(origin.usesMyColour(withColour, installId), isTrue);
      expect(origin.changedKeys(withColour, installId), ['colour', 'stroke']);
      // Retired plugin key with same hex suffix is ignored.
      expect(withColour.flatOptions(pluginId), FlatSeekOptions.defaults);
      expect(origin.withoutKey(withColour, installId, 'colour').toJson(), {
        id: {'stroke': 'dots'},
      });
      expect(withColour.colourOf(id, ownColours: false), isNull);
    });
  });
}
