import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/plugins/domain/package/manifest_parser.dart';
import 'package:kanaru/src/plugins/domain/package/package_problem.dart';
import 'package:kanaru/src/plugins/domain/package/plugin_manifest.dart';
import 'package:kanaru/src/plugins/domain/package/seekbar_assets.dart';
import 'package:kanaru/src/plugins/domain/package/seekbar_spec.dart';

import 'seekbar_manifest_test.dart' show seekbarManifest;

// The manifest-level reading of a stored seekbar block: install is strict,
// a manifest that is already installed is read leniently.

String _text([void Function(Map<String, Object?> block)? edit]) {
  final json = seekbarManifest();
  final block = json['seekbar']! as Map<String, Object?>;
  edit?.call(block);
  return jsonEncode(json);
}

PluginManifest _lenient(String text) =>
    switch (parseManifest(text, lenientSeekbar: true)) {
      Ok(:final value) => value,
      Err(:final error) => fail('refused: $error'),
    };

void main() {
  group('the default call is strict', () {
    test('a baseline outside 0.2..0.9 is refused', () {
      final result = parseManifest(_text((b) => b['baseline'] = 5));
      expect(result, isA<Err<PluginManifest, List<PackageProblem>>>());
    });

    test('an unknown track value is refused', () {
      final result = parseManifest(
        _text((b) => b['track'] = {'kind': 'flat', 'thickness': 'huge'}),
      );
      expect(result, isA<Err<PluginManifest, List<PackageProblem>>>());
    });
  });

  group('lenientSeekbar', () {
    test('clamps numbers into their limits', () {
      final spec = _lenient(
        _text(
          (b) => b
            ..['baseline'] = 5
            ..['glow'] = 99,
        ),
      ).seekbar!;
      expect(spec.baseline, 0.9);
      expect(spec.glow, 16);
      final low = _lenient(_text((b) => b['baseline'] = -1)).seekbar!;
      expect(low.baseline, 0.2);
    });

    test('an unknown track value takes its default', () {
      final spec = _lenient(
        _text((b) => b['track'] = {'kind': 'flat', 'thickness': 'huge'}),
      ).seekbar!;
      expect((spec.track as FlatTrack).thickness, FlatThickness.mid);
    });

    test('a thumb whose asset path is bad is dropped, never kept', () {
      for (final path in [
        '../x.png',
        'assets/../x.png',
        '/etc/passwd',
        'assets/dir/x.png',
        'x.png',
      ]) {
        final spec = _lenient(
          _text(
            (b) => b['thumb'] = {
              'image': path,
              'size': [16, 16],
            },
          ),
        ).seekbar!;
        expect(spec.thumb, isNull, reason: path);
        expect(referencedAssets(spec), isEmpty, reason: path);
      }
    });

    test('an emitter whose asset path is bad is dropped', () {
      final spec = _lenient(
        _text(
          (b) => b['emitter'] = {
            'image': '../p.png',
            'size': [8, 8],
            'rate': 2,
            'life': [1, 2],
            'velocity': {
              'x': [0, 1],
              'y': [-5, 0],
            },
          },
        ),
      ).seekbar!;
      expect(spec.emitter, isNull);
    });

    test('a good asset path is kept', () {
      final spec = _lenient(
        _text(
          (b) => b['thumb'] = {
            'image': 'assets/t.png',
            'size': [16, 16],
          },
        ),
      ).seekbar!;
      expect(referencedAssets(spec), {'assets/t.png'});
    });

    test('a manifest that is not a seekbar still fails', () {
      final json = seekbarManifest();
      (json['metadata']! as Map<String, Object?>)['type'] = 'lyrics';
      final result = parseManifest(jsonEncode(json), lenientSeekbar: true);
      expect(result, isA<Err<PluginManifest, List<PackageProblem>>>());
    });

    test('a broken metadata block still fails', () {
      final json = seekbarManifest();
      (json['metadata']! as Map<String, Object?>).remove('license');
      final result = parseManifest(jsonEncode(json), lenientSeekbar: true);
      expect(result, isA<Err<PluginManifest, List<PackageProblem>>>());
      final noName = seekbarManifest();
      (noName['metadata']! as Map<String, Object?>)['name'] = 5;
      expect(
        parseManifest(jsonEncode(noName), lenientSeekbar: true),
        isA<Err<PluginManifest, List<PackageProblem>>>(),
      );
    });

    test('code and a config in a seekbar manifest are still refused', () {
      final withScript = seekbarManifest()..['script'] = {'x': 'x.js'};
      expect(
        parseManifest(jsonEncode(withScript), lenientSeekbar: true),
        isA<Err<PluginManifest, List<PackageProblem>>>(),
      );
    });
  });
}
