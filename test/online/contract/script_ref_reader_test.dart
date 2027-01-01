import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/contract/script_ref_reader.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/read_notes.dart';

final scripts = DeclaredScripts('inst', {
  'music.stream': 'stream.js',
  'new': 'n.js',
});

void main() {
  test('reads a key or file name, carries the install id', () {
    final n = ReadNotes();
    final c = readScriptCall({'script': 'n.js', 'input': 'x'}, scripts, n, 'w');
    expect(c!.installId, 'inst');
    expect(c.script, 'new');
    expect(c.input, 'x');
    expect(readScriptCall({'script': 'new'}, scripts, n, 'w')!.input, '');
    expect(n.texts, isEmpty);
  });

  test('drops bad script or input with a fixed note', () {
    final n = ReadNotes();
    expect(readScriptCall({'script': 'music.stream'}, scripts, n, 'w'), isNull);
    expect(
      readScriptCall({'script': 'new', 'input': 5}, scripts, n, 'w'),
      isNull,
    );
    expect(
      readScriptCall({'script': 'new', 'input': 'a' * 9000}, scripts, n, 'w'),
      isNull,
    );
    expect(readScriptCall({}, scripts, n, 'w'), isNull);
    expect(n.texts, everyElement('w: script or input is not valid'));
    expect(n.texts, hasLength(4));
  });
}
