import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/link_opener_linux.dart';
import 'package:hilody/src/platform/domain/link_opener.dart';

/// A process that only has an exit code. Never started for real.
class _FakeProcess implements Process {
  _FakeProcess(this._exit);

  /// Built when asked, so an error is never unhandled before it is read.
  final Future<int> Function() _exit;

  @override
  Future<int> get exitCode => _exit();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Call = (String, List<String>);

void main() {
  final link = Uri.parse('https://audius.co/ed-sheeran/shape-of-you');
  late List<_Call> calls;

  LinuxLinkOpener opener(
    Future<Process> Function(String, List<String>) start, {
    Duration timeout = const Duration(seconds: 2),
  }) => LinuxLinkOpener(
    start: (exe, args) {
      calls.add((exe, args));
      return start(exe, args);
    },
    timeout: timeout,
  );

  setUp(() => calls = []);

  group('isOpenableLink', () {
    test('only https with a host and no user info', () {
      for (final ok in ['https://audius.co/x', 'HTTPS://Audius.co/x?a=1#f']) {
        expect(isOpenableLink(Uri.parse(ok)), isTrue, reason: ok);
      }
      for (final bad in [
        'http://audius.co/x',
        'file:///etc/passwd',
        'intent://scan/#Intent;scheme=zxing;end',
        'javascript:alert(1)',
        'content://media/1',
        'https:///x',
        'https:x',
        '//audius.co/x',
        'audius.co/x',
        'https://user@audius.co/x',
        'https://user:pw@audius.co/x',
        '',
      ]) {
        expect(isOpenableLink(Uri.parse(bad)), isFalse, reason: bad);
      }
    });
  });

  test('isExternalLink adds http and tg, nothing else', () {
    for (final ok in [
      'https://audius.co/x',
      'http://audius.co/x',
      'HTTP://Audius.co/x',
      'tg://resolve?domain=example',
      'tg:resolve?domain=example',
      'TG://join?invite=abc',
    ]) {
      expect(isExternalLink(Uri.parse(ok)), isTrue, reason: ok);
    }
    for (final bad in [
      'file:///etc/passwd',
      'intent://scan/#Intent;scheme=zxing;end',
      'javascript:alert(1)',
      'content://media/1',
      'data:text/html,x',
      'mailto:a@audius.co',
      'ftp://audius.co/x',
      'http:///x',
      'http:x',
      '//audius.co/x',
      'audius.co/x',
      'http://user@audius.co/x',
      'https://user:pw@audius.co/x',
      '',
    ]) {
      expect(isExternalLink(Uri.parse(bad)), isFalse, reason: bad);
    }
  });

  group('startLinkProcess (real, harmless commands only)', () {
    Future<int> exit(String exe, List<String> args) async =>
        (await startLinkProcess(exe, args)).exitCode;

    test('exit codes pass through; a missing opener is 127', () async {
      expect(await exit('true', []), 0);
      expect(await exit('false', []), 1);
      expect(await exit('hilody-no-such-opener', ['https://a.example']), 127);
    });

    test('stdout and stderr of the opener go to /dev/null', () async {
      for (final fd in [1, 2]) {
        expect(
          await exit('sh', [
            '-c',
            'test "\$(readlink /proc/\$\$/fd/$fd)" = /dev/null',
          ]),
          0,
          reason: 'fd $fd',
        );
      }
    });

    test('an argument reaches the command literally', () async {
      const nasty = 'https://a.example/\$(echo hi)`echo hi`"q" \'s\' x;y|z';
      // `test A != B` is true only when the first argument is the text above,
      // not what a shell would make of it.
      expect(await exit('test', [nasty, '!=', 'https://a.example/hi']), 0);
      expect(await exit('test', [nasty, '=', nasty]), 0);
      expect(await exit('test', [nasty, '=', 'x']), 1);
    });
  });

  group('LinuxLinkOpener', () {
    test('refuses a bad link without starting anything', () async {
      final o = opener((_, _) async => fail('must not start'));
      for (final bad in [
        'http://audius.co/x',
        'tg://resolve?domain=example',
        'file:///etc/passwd',
        'intent://x#Intent;end',
        'https://u:p@audius.co/x',
      ]) {
        expect(await o.open(Uri.parse(bad)), isFalse, reason: bad);
      }
      expect(calls, isEmpty);
    });

    test('openExternal hands http and tg over as one argument', () async {
      final o = opener((_, _) async => _FakeProcess(() => Future.value(0)));
      for (final ok in [
        'http://audius.co/x?a=1&b=2',
        'tg://resolve?domain=example&post=1',
      ]) {
        calls.clear();
        expect(await o.openExternal(Uri.parse(ok)), isTrue, reason: ok);
        expect(calls.single.$2, ['open', ok]);
      }
    });

    test('openExternal refuses a bad link without starting', () async {
      final o = opener((_, _) async => fail('must not start'));
      expect(await o.openExternal(Uri.parse('file:///etc/passwd')), isFalse);
      expect(calls, isEmpty);
    });

    test('openExternal is false when nothing opens it', () async {
      final o = opener((_, _) async => _FakeProcess(() => Future.value(3)));
      expect(await o.openExternal(Uri.parse('tg://resolve')), isFalse);
      expect(calls, hasLength(2));
    });

    test('gio open first, link as the last plain argument', () async {
      final o = opener((_, _) async => _FakeProcess(() => Future.value(0)));
      expect(await o.open(link), isTrue);
      expect(calls, hasLength(1));
      expect(calls.single.$1, 'gio');
      expect(calls.single.$2, ['open', link.toString()]);
    });

    test('a missing first opener passes to xdg-open', () async {
      final o = opener((exe, args) async {
        if (exe == 'gio') {
          throw ProcessException(exe, args, 'no such file ${args.last}');
        }
        return _FakeProcess(() => Future.value(0));
      });
      expect(await o.open(link), isTrue);
      expect(calls.map((c) => c.$1), ['gio', 'xdg-open']);
      expect(calls.last.$2, [link.toString()]);
    });

    test('a non-zero exit passes on; both failing gives false', () async {
      final o = opener((_, _) async => _FakeProcess(() => Future.value(3)));
      expect(await o.open(link), isFalse);
      expect(calls.map((c) => c.$1), ['gio', 'xdg-open']);
    });

    test('both missing gives false and throws nothing', () async {
      final o = opener(
        (exe, args) async => throw ProcessException(exe, args, 'missing'),
      );
      expect(await o.open(link), isFalse);
      expect(calls, hasLength(2));
    });

    test('any other error also passes on', () async {
      final o = opener((_, _) async => throw StateError(link.toString()));
      expect(await o.open(link), isFalse);
      expect(calls, hasLength(2));
    });

    test(
      'an opener still running after the timeout counts as handed over',
      () async {
        final never = Completer<int>();
        final o = opener(
          (_, _) async => _FakeProcess(() => never.future),
          timeout: const Duration(milliseconds: 20),
        );
        expect(await o.open(link), isTrue);
        expect(calls, hasLength(1));
      },
    );

    test('a failing exit code future passes on', () async {
      final o = opener(
        (_, _) async => _FakeProcess(() => Future.error('boom')),
      );
      expect(await o.open(link), isFalse);
      expect(calls, hasLength(2));
    });
  });
}
