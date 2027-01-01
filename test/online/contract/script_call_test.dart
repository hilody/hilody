import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/script_call.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';

void main() {
  ScriptCall call([String id = 'i', String input = 'secret']) =>
      ScriptCall(installId: id, script: 's', input: input);

  test('ScriptCall equality, hash and toString', () {
    expect(call(), call());
    expect(call().hashCode, call().hashCode);
    expect(call('j') == call(), isFalse);
    expect(call('i', 'x') == call(), isFalse);
    expect(call().toString(), isNot(contains('secret')));
  });

  test('SourceReady is equal by scripts', () {
    final a = SourceReady(DeclaredScripts('i', {'music.search': 'a.js'}));
    final b = SourceReady(DeclaredScripts('i', {'music.search': 'a.js'}));
    final c = SourceReady(DeclaredScripts('i', {'music.search': 'b.js'}));
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a == c, isFalse);
  });

  test('state markers are equal without const', () {
    expect(SourceLocked(), SourceLocked());
    expect(SourceScriptsLoading().hashCode, SourceScriptsLoading().hashCode);
    expect(SourceLocked() == SourceUnreadable(), isFalse);
    expect(SourceNotInstalled(), SourceNotInstalled());
  });
  test('lyrics is an app script name: no tab or section may call it', () {
    expect(isAppScript('music.lyrics'), isTrue);
    final scripts = DeclaredScripts('i', {
      'music.lyrics': 'lyrics.js',
      'tab': 'tab.js',
      'other': 'lyrics.js',
    });
    expect(scripts.resolve('music.lyrics'), isNull);
    expect(scripts.resolve('lyrics.js'), isNull);
    expect(scripts.resolve('other'), isNull);
    expect(scripts.resolve('tab'), 'tab');
  });
}
