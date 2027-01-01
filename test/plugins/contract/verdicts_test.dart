import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/online/data/contract/detail_reader.dart';
import 'package:hilody/src/online/data/contract/genre_reader.dart';
import 'package:hilody/src/online/data/contract/home_reader.dart';
import 'package:hilody/src/online/data/contract/page_reader.dart';
import 'package:hilody/src/online/data/contract/resolve_reader.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_output_exception.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';

/// The cases the plugin repository's checker runs too. Where the app takes what
/// the checker refuses (older manifests and answers), the case says so here.
List<Map<String, Object?>> _cases(String file) =>
    ((jsonDecode(File('test/plugins/contract/$file').readAsStringSync())
                as Map)['cases']
            as List)
        .cast();

final _scripts = DeclaredScripts('inst', const {
  'music.search': 's.js',
  'music.stream': 'st.js',
  'tab': 'tab.js',
});

/// What the reader of [reader] left out of [output]; throws when it refuses it.
List<String> _read(String reader, Map<Object?, Object?> input, String output) {
  final next = input['next'] as String?;
  switch (reader) {
    case 'music.search':
      return readSearchOutput(output, inputNext: next).notes;
    case 'tab':
      return readPageOutput(output, scripts: _scripts).notes;
    case 'music.home':
      return readHomeOutput(output, _scripts).notes;
    case 'music.genre':
      // The input says which of the two shapes was asked for.
      return input['input'] == null
          ? readGenreListOutput(output, _scripts).notes
          : readPageOutput(output, scripts: _scripts).notes;
    case 'music.album' || 'music.playlist' || 'music.artist':
      return readDetailOutput(
        output,
        scripts: _scripts,
        inputNext: next,
        albumId: reader == 'music.album' ? 'a' : null,
      ).notes;
    case 'music.link':
      readResolveOutput(output);
      return const [];
  }
  fail('no reader for $reader');
}

void main() {
  group('manifest', () {
    for (final c in _cases('manifest_verdicts.json')) {
      test('${c['name']}', () {
        final result = parseManifest(c['manifest']! as String);
        final kind = switch (result) {
          Ok(:final value) => value.kind.wire,
          Err() => null,
        };
        expect(kind != null, c['accept'], reason: '$result');
        expect(kind, c['kind']);
      });
    }
  });

  group('answer', () {
    for (final c in _cases('result_verdicts.json')) {
      test('${c['reader']}: ${c['name']}', () {
        List<String>? notes;
        try {
          notes = _read(
            c['reader']! as String,
            (c['input'] as Map?) ?? const {},
            jsonEncode(c['output']),
          );
        } on OnlineOutputException {
          notes = null;
        }
        expect(notes != null, c['accept']);
        if (notes != null) {
          expect(notes.isNotEmpty, c['drops'], reason: '$notes');
        }
      });
    }
  });
}
