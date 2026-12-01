import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/declared_scripts.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';

DeclaredScripts scripts([String id = 'i1']) => DeclaredScripts(id, {
  'search': 'search.js',
  'stream': 'stream.js',
  'home': 'home.js',
  'genre': 'genre.js',
  'new': 'gen.js',
  'dup1': 'twice.js',
  'dup2': 'twice.js',
  'sneaky': 'stream.js',
});

void main() {
  final s = scripts();
  test('a key resolves to itself, a file name to its one key', () {
    expect(s.resolve('new'), 'new');
    expect(s.resolve('gen.js'), 'new');
  });

  test('refuses fixed keys and files, ambiguous or undeclared names', () {
    for (final name in [
      'stream',
      'stream.js',
      'home',
      'genre.js',
      'twice.js',
      'nope',
      'sneaky',
      '../a.js',
      'a b',
      '..',
      '.',
      '',
      'a' * 65,
    ]) {
      expect(s.resolve(name), isNull, reason: name);
    }
  });

  test('equality follows install and content', () {
    expect(scripts(), scripts());
    expect(scripts().hashCode, scripts().hashCode);
    expect(scripts('i2') == scripts(), isFalse);
    expect(DeclaredScripts('i1', {'search': 'a'}) == scripts(), isFalse);
  });

  test('map is a private copy', () {
    final m = {'search': 'a'};
    final d = DeclaredScripts('i', m);
    m['x'] = 'b';
    expect(d.keyToFile, hasLength(1));
    expect(() => d.keyToFile['y'] = 'c', throwsUnsupportedError);
  });

  test('capabilities follow the keys', () {
    final c = s.capabilities;
    final ref = OnlineCapabilities.fromScripts(s.keyToFile.keys);
    expect(c.home, ref.home);
    expect(c.genre, isTrue);
    expect(c.album, isFalse);
  });
}
