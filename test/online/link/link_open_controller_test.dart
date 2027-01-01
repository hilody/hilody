import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/web_session_provider.dart';
import 'package:hilody/src/online/data/link/link_pattern_match.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/link/pasted_link.dart';
import 'package:hilody/src/online/state/link/link_open_controller.dart';
import 'package:hilody/src/online/state/link/link_open_state.dart';
import 'package:hilody/src/online/state/link/link_pattern_provider.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
import '../search/search_test_support.dart' show captureLogs, flat;

const _id = 'inst';

/// A matcher that answers at once, so most tests do not depend on isolates.
Future<bool> _syncMatch(String p, String i, {LinkMatchHandle? handle}) async =>
    RegExp(p).hasMatch(i);

const _good = 'https://music.example.com/watch?v=abc';

/// A value the test can change, to stand for a plugin update or removal.
class _Box<T> extends Notifier<T> {
  _Box(this._initial);
  final T _initial;
  @override
  T build() => _initial;
  void set(T v) => state = v;
}

NotifierProvider<_Box<T>, T> _box<T>(T v) => NotifierProvider(() => _Box(v));

class _FakeBrowse implements OnlineBrowseClient {
  final calls = <String>[];
  final cancels = <RunCancel>[];
  final results = <OnlineResult<OnlineCard>>[];
  Completer<void>? gate;

  @override
  Future<OnlineResult<OnlineCard>> resolve(
    DeclaredScripts scripts,
    CheckedLink link, {
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) async {
    calls.add(link.normalized);
    cancels.add(cancel);
    if (gate != null) await gate!.future;
    return results.isEmpty
        ? const OnlineOk(
            OnlineCard(
              kind: OnlineCardKind.track,
              id: 't1',
              title: 'Blinding Lights',
            ),
          )
        : results.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Rig {
  _Rig({
    bool resolve = true,
    String? pattern = r'^https://music\.example\.com/',
    bool ready = true,
    LinkMatcher? matcher,
  }) : caps = _box<OnlineCapabilities?>(
         OnlineCapabilities.fromScripts([
           'music.search',
           if (resolve) 'music.link',
         ]),
       ),
       patternBox = _box<String?>(pattern),
       source = _box<SourceScripts>(
         ready ? _ready() : const SourceScriptsLoading(),
       ) {
    container = ProviderContainer(
      overrides: <Override>[
        onlineBrowseClientProvider.overrideWithValue(browse),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        deviceIdProvider.overrideWithValue('test-device'),
        linkMatcherProvider.overrideWithValue(matcher ?? _syncMatch),
        onlineCapabilitiesProvider(_id).overrideWith((r) => r.watch(caps)),
        linkPatternProvider(_id).overrideWith((r) => r.watch(patternBox)),
        onlineSourceScriptsProvider(_id).overrideWith((r) => r.watch(source)),
      ],
    );
    addTearDown(container.dispose);
  }

  static SourceReady _ready() => SourceReady(
    DeclaredScripts(_id, {'music.search': 's.js', 'music.link': 'r.js'}),
  );

  final browse = _FakeBrowse();
  final NotifierProvider<_Box<OnlineCapabilities?>, OnlineCapabilities?> caps;
  final NotifierProvider<_Box<String?>, String?> patternBox;
  final NotifierProvider<_Box<SourceScripts>, SourceScripts> source;
  late final ProviderContainer container;
  late ProviderSubscription<LinkOpenState> sub;

  LinkOpenState open(String text) {
    sub = container.listen(
      linkOpenProvider((installId: _id, text: text)),
      (_, _) {},
    );
    return sub.read();
  }

  LinkOpenState get state => sub.read();

  Future<LinkOpenState> settled(String text) async {
    open(text);
    await until(() => state is! LinkChecking);
    return state;
  }
}

void main() {
  test('a matching link resolves and shows the link without https', () async {
    final rig = _Rig();
    final s = await rig.settled(_good);
    expect(s, isA<LinkResolved>());
    expect((s as LinkResolved).displayLink, 'music.example.com/watch?v=abc');
    expect(s.card.id, 't1');
    expect(rig.browse.calls, [_good]);
  });

  test('signing in or out resolves the link again', () async {
    final rig = _Rig();
    await rig.settled(_good);
    final grants = rig.container.read(webSessionProvider.notifier);

    await grants.allow('another', (installedAt: 1, host: 'x.example.com'));
    await pumpEventQueue();
    expect(rig.browse.calls, hasLength(1));

    await grants.allow(_id, (installedAt: 1, host: 'x.example.com'));
    await pumpEventQueue();
    expect(rig.browse.calls, hasLength(2));

    await grants.revoke(_id);
    await pumpEventQueue();
    expect(rig.browse.calls, hasLength(3));
  });

  test('http is sent as https (the normalized link)', () async {
    final rig = _Rig();
    await rig.settled('http://music.example.com/watch?v=abc');
    expect(rig.browse.calls, [_good]);
  });

  for (final bad in [
    'javascript:alert(1)',
    'https://user@music.example.com/x',
    'https://127.0.0.1/x',
    'https://a.com:8443/x',
    'https://music.example.com/'.padRight(2049, 'a'),
    'https://music.example.com/\u0007x',
    '',
  ]) {
    test('bad shape runs nothing: ${bad.length > 30 ? 'long' : bad}', () async {
      final rig = _Rig(matcher: (p, i, {handle}) async => true);
      expect(await rig.settled(bad), isA<LinkNoMatch>());
      expect(rig.browse.calls, isEmpty);
    });
  }

  test('no resolve script: no match, no run', () async {
    final rig = _Rig(resolve: false);
    expect(await rig.settled(_good), isA<LinkNoMatch>());
    expect(rig.browse.calls, isEmpty);
  });

  test('no pattern: no match, no run', () async {
    final rig = _Rig(pattern: null);
    expect(await rig.settled(_good), isA<LinkNoMatch>());
    expect(rig.browse.calls, isEmpty);
  });

  test('source not installed / unreadable / locked: no match', () async {
    for (final s in [
      const SourceNotInstalled(),
      const SourceUnreadable(),
      const SourceLocked(),
    ]) {
      final rig = _Rig();
      rig.container.read(rig.source.notifier).set(s);
      expect(await rig.settled(_good), isA<LinkNoMatch>());
      expect(rig.browse.calls, isEmpty);
    }
  });

  test('scripts loading: stays checking, then runs when ready', () async {
    final rig = _Rig(ready: false);
    expect(rig.open(_good), isA<LinkChecking>());
    await pumpEventQueue(times: 50);
    expect(rig.state, isA<LinkChecking>());
    expect(rig.browse.calls, isEmpty);
    rig.container.read(rig.source.notifier).set(_Rig._ready());
    await until(() => rig.state is LinkResolved);
    expect(rig.browse.calls, hasLength(1));
  });

  test('the pattern does not match: no run', () async {
    final rig = _Rig(pattern: r'^https://other\.com/');
    expect(await rig.settled(_good), isA<LinkNoMatch>());
    expect(rig.browse.calls, isEmpty);
  });

  test(
    'a host outside the fetch hosts that the pattern accepts is sent',
    () async {
      final rig = _Rig(pattern: r'^https://elsewhere\.org/');
      await rig.settled('https://elsewhere.org/track/1');
      expect(rig.browse.calls, ['https://elsewhere.org/track/1']);
    },
  );

  test('a match-everything pattern is sent', () async {
    final rig = _Rig(pattern: '.*');
    await rig.settled(_good);
    expect(rig.browse.calls, [_good]);
  });

  test('a ReDoS pattern is no match and runs nothing', () async {
    final rig = _Rig(pattern: r'^(a+)+$', matcher: matchLinkPattern);
    rig.open('https://a.com/${'a' * 40}!');
    await until(() => rig.state is! LinkChecking);
    expect(rig.state, isA<LinkNoMatch>());
    expect(rig.browse.calls, isEmpty);
  });

  test('a real isolate match resolves end to end', () async {
    final rig = _Rig(matcher: matchLinkPattern);
    expect(await rig.settled(_good), isA<LinkResolved>());
    expect(rig.browse.calls, [_good]);
  });

  group('failure mapping', () {
    for (final kind in [
      OnlineFailureKind.unsupported,
      OnlineFailureKind.noScript,
      OnlineFailureKind.blockedHost,
    ]) {
      test('${kind.name} is no match', () async {
        final rig = _Rig();
        rig.browse.results.add(OnlineFailed(OnlineFailure(kind)));
        expect(await rig.settled(_good), isA<LinkNoMatch>());
      });
    }

    for (final kind in [
      OnlineFailureKind.gone,
      OnlineFailureKind.restricted,
      OnlineFailureKind.live,
      OnlineFailureKind.invalidOutput,
    ]) {
      test('${kind.name} is a failure the page can retry', () async {
        final rig = _Rig();
        rig.browse.results.add(OnlineFailed(OnlineFailure(kind)));
        final state = await rig.settled(_good);
        expect(state, isA<LinkFailed>());
        expect((state as LinkFailed).failure.kind, kind);
      });
    }

    test('network is a failure; retry asks again', () async {
      final rig = _Rig();
      rig.browse.results.add(
        const OnlineFailed(OnlineFailure(OnlineFailureKind.network)),
      );
      final s = await rig.settled(_good);
      expect(s, isA<LinkFailed>());
      expect((s as LinkFailed).retryAt, isNull);
      rig.container
          .read(linkOpenProvider((installId: _id, text: _good)).notifier)
          .retry();
      await until(() => rig.state is LinkResolved);
      expect(rig.browse.calls, hasLength(2));
    });

    test('rate limit keeps retryAt and span; retry waits for it', () async {
      final rig = _Rig();
      rig.browse.results.add(
        const OnlineFailed(
          OnlineFailure(
            OnlineFailureKind.rateLimited,
            retryAfter: Duration(minutes: 1),
          ),
        ),
      );
      final s = await rig.settled(_good) as LinkFailed;
      expect(s.retryAt, isNotNull);
      expect(s.span, isNotNull);
      rig.container
          .read(linkOpenProvider((installId: _id, text: _good)).notifier)
          .retry();
      await pumpEventQueue(times: 50);
      expect(rig.state, isA<LinkFailed>());
      expect(rig.browse.calls, hasLength(1));
    });

    test('pluginChanged reruns once, a second one is a failure', () async {
      final rig = _Rig();
      const changed = OnlineFailed<OnlineCard>(
        OnlineFailure(OnlineFailureKind.pluginChanged),
      );
      rig.browse.results.addAll([changed]);
      expect(await rig.settled(_good), isA<LinkResolved>());
      expect(rig.browse.calls, hasLength(2));

      final twice = _Rig();
      twice.browse.results.addAll([changed, changed]);
      expect(await twice.settled(_good), isA<LinkFailed>());
      expect(twice.browse.calls, hasLength(2));
    });

    test(
      'a thrown error is an internal failure, logged by type only',
      () async {
        final logs = captureLogs();
        final rig = _Rig(matcher: (p, i, {handle}) => throw StateError(i));
        final s = await rig.settled(_good);
        expect((s as LinkFailed).failure.kind, OnlineFailureKind.internal);
        expect(flat(logs), isNot(contains('example.com')));
      },
    );
  });

  test('plugin removed while matching: no match, no run', () async {
    final gate = Completer<bool>();
    final rig = _Rig(matcher: (p, i, {handle}) => gate.future);
    rig.open(_good);
    await pumpEventQueue();
    rig.container.read(rig.source.notifier).set(const SourceNotInstalled());
    gate.complete(true);
    await until(() => rig.state is LinkNoMatch);
    await pumpEventQueue(times: 50);
    expect(rig.browse.calls, isEmpty);
  });

  test(
    'a pattern changed during the match restarts without a no-match',
    () async {
      final gate = Completer<bool>();
      var calls = 0;
      final rig = _Rig(
        matcher: (p, i, {handle}) {
          calls++;
          return calls == 1 ? gate.future : _syncMatch(p, i);
        },
      );
      final seen = <LinkOpenState>[];
      rig.sub = rig.container.listen(
        linkOpenProvider((installId: _id, text: _good)),
        (_, n) => seen.add(n),
      );
      await pumpEventQueue(times: 20);
      rig.container.read(rig.patternBox.notifier).set('.*');
      gate.complete(true);
      await until(() => rig.state is LinkResolved);
      expect(seen.whereType<LinkNoMatch>(), isEmpty);
      expect(rig.browse.calls, hasLength(1));
    },
  );

  test('a changed pattern restarts the pipeline', () async {
    final rig = _Rig(pattern: r'^https://other\.com/');
    expect(await rig.settled(_good), isA<LinkNoMatch>());
    rig.container.read(rig.patternBox.notifier).set('.*');
    await until(() => rig.state is LinkResolved);
  });

  test('dispose during the match kills it: no run, no state write', () async {
    final gate = Completer<bool>();
    LinkMatchHandle? seen;
    final rig = _Rig(
      matcher: (p, i, {handle}) {
        seen = handle;
        return gate.future;
      },
    );
    rig.open(_good);
    await pumpEventQueue();
    expect(seen, isNotNull);
    rig.sub.close();
    await pumpEventQueue(times: 50);
    expect(seen!.cancelled, isTrue);
    gate.complete(true);
    await pumpEventQueue(times: 100);
    expect(rig.browse.calls, isEmpty);
  });

  test('dispose during resolve drops the answer', () async {
    final rig = _Rig();
    rig.browse.gate = Completer<void>();
    rig.open(_good);
    await until(() => rig.browse.calls.isNotEmpty);
    final cancel = rig.browse.cancels.single;
    expect(cancel.isCancelled, isFalse);
    rig.sub.close();
    await pumpEventQueue(times: 50);
    expect(cancel.isCancelled, isTrue);
    // A state write after dispose would throw in the zone and fail the test.
    rig.browse.gate!.complete();
    await pumpEventQueue(times: 100);
    expect(rig.browse.calls, hasLength(1));
  });

  test(
    'leaving the page during the match cancels it; returning reruns',
    () async {
      final gate = Completer<bool>();
      final handles = <LinkMatchHandle?>[];
      final rig = _Rig(
        matcher: (p, i, {handle}) {
          handles.add(handle);
          return handles.length == 1 ? gate.future : _syncMatch(p, i);
        },
      );
      rig.open(_good);
      await until(() => handles.isNotEmpty);
      rig.sub.pause();
      await pumpEventQueue(times: 20);
      expect(handles.first!.cancelled, isTrue);
      rig.sub.resume();
      await until(() => rig.state is LinkResolved);
      expect(handles, hasLength(2));
      expect(rig.browse.calls, hasLength(1));
      gate.complete(true);
    },
  );

  test('logs never hold the link or the pattern', () async {
    final logs = captureLogs();
    final rig = _Rig();
    await rig.settled(_good);
    expect(flat(logs), isNot(contains('example.com')));
  });
}
