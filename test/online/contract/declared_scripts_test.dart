import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';

DeclaredScripts scripts([String id = 'i1']) => DeclaredScripts(id, {
  'music.search': 'search.js',
  'music.stream': 'stream.js',
  'music.home': 'home.js',
  'music.genre': 'genre.js',
  'new': 'gen.js',
  'music.x': 'x.js',
  'tab': 'tab.js',
  'dup1': 'twice.js',
  'dup2': 'twice.js',
  'sneaky': 'stream.js',
});

void main() {
  final s = scripts();
  test('a key resolves to itself, a file name to its one key', () {
    expect(s.resolve('new'), 'new');
    expect(s.resolve('gen.js'), 'new');
    expect(s.resolve('tab'), 'tab');
    expect(s.resolve('tab.js'), 'tab');
  });

  test('refuses app names and their files, ambiguous or undeclared names', () {
    for (final name in [
      'music.stream',
      'music.x',
      'x.js',
      'stream.js',
      'music.home',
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
    expect(DeclaredScripts('i1', {'music.search': 'a'}) == scripts(), isFalse);
  });

  test('map is a private copy', () {
    final m = {'music.search': 'a'};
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

  test('isScriptName checks the shape only', () {
    for (final ok in ['more', 'tab.js', 'a-b_c', 'a' * 64]) {
      expect(isScriptName(ok), isTrue, reason: ok);
    }
    // App names are well-formed: declaring them is resolve's job.
    expect(isScriptName('music.stream'), isTrue);
    for (final bad in ['', '.', '..', '../x', 'a/b', 'a b', 'a' * 65]) {
      expect(isScriptName(bad), isFalse, reason: bad);
    }
  });
}
