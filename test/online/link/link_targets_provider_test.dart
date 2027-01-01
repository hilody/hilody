import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/online/data/link/link_pattern_match.dart';
import 'package:hilody/src/online/state/link/link_pattern_provider.dart';
import 'package:hilody/src/online/state/link/link_targets_provider.dart';
import 'package:hilody/src/online/state/source/online_sources_provider.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../plugins/domain/plugin_test_support.dart';
import '../../screens/plugins/support/page_fixtures.dart';

const _url = 'https://music.example.com/song/1';
const _match = r'example\.com|youtube\.com';

/// One installed plugin and the manifest it parses to.
typedef _Plugin = ({
  String id,
  String kind,
  String? regexp,
  bool resolve,
  String? webPage,
});

_Plugin _plugin(
  String id, {
  String kind = 'streaming',
  String? regexp = _match,
  bool resolve = true,
  String? webPage = 'https://music.example.com/',
}) => (id: id, kind: kind, regexp: regexp, resolve: resolve, webPage: webPage);

class _Rows extends Fake implements PluginRows {
  _Rows(this.plugins);

  final List<_Plugin> plugins;

  @override
  PluginManifest? manifestOf(PluginRow row) {
    final p = plugins.firstWhere((p) => p.id == row.installId);
    final json = streamingManifest(
      script: {
        'music.search': 's.js',
        'music.stream': 't.js',
        if (p.resolve) 'music.link': 'r.js',
      },
    );
    if (p.webPage != null) {
      (json['metadata']! as Map<String, Object?>)['webPage'] = p.webPage;
    }
    if (p.regexp != null) {
      (json['metadata']! as Map<String, Object?>)['regexp'] = p.regexp;
    }
    return parseOk(json);
  }
}

Future<bool> _syncMatch(String p, String i, {LinkMatchHandle? handle}) async =>
    RegExp(p).hasMatch(i);

List<Override> _overrides(
  List<_Plugin> plugins, {
  LinkMatcher matcher = _syncMatch,
  Set<String> locked = const {},
}) => [
  installedPluginsProvider.overrideWith(
    (ref) => Stream.value([
      for (final p in plugins)
        pageRow(name: 'Name ${p.id}', kind: p.kind).copyWith(installId: p.id),
    ]),
  ),
  pluginRowsProvider.overrideWithValue(_Rows(plugins)),
  linkMatcherProvider.overrideWithValue(matcher),
  onlineSourceLockedProvider.overrideWith((ref, id) => locked.contains(id)),
];

Future<List<LinkTarget>> _targets(
  List<_Plugin> plugins, {
  String url = _url,
  String opener = 'a',
  LinkMatcher matcher = _syncMatch,
  Set<String> locked = const {},
}) {
  final container = ProviderContainer(
    overrides: _overrides(plugins, matcher: matcher, locked: locked),
  );
  addTearDown(container.dispose);
  final provider = linkTargetsProvider((url: url, openerId: opener));
  container.listen(provider, (_, _) {});
  return container.read(provider.future);
}

List<String> _ids(List<LinkTarget> targets) => [
  for (final t in targets) t.installId,
];

void main() {
  test('no plugin, or none whose pattern matches, gives nothing', () async {
    expect(await _targets([]), isEmpty);
    expect(await _targets([_plugin('a', regexp: 'nowhere')]), isEmpty);
    expect(await _targets([_plugin('a', regexp: null)]), isEmpty);
  });

  test('one match carries its name, its site and no lock', () async {
    expect(await _targets([_plugin('a')]), [
      (installId: 'a', name: 'Name a', ownSite: true, locked: false),
    ]);
  });

  test('the opener comes first, then install order', () async {
    final plugins = [_plugin('a'), _plugin('b'), _plugin('c')];
    expect(_ids(await _targets(plugins, opener: 'b')), ['b', 'a', 'c']);
    expect(_ids(await _targets(plugins, opener: 'gone')), ['a', 'b', 'c']);
  });

  test('a plugin without resolve or of another kind is left out', () async {
    final found = await _targets([
      _plugin('a', resolve: false),
      _plugin('b', kind: 'lyrics'),
      _plugin('c'),
    ]);
    expect(_ids(found), ['c']);
  });

  test('a locked plugin is listed as locked', () async {
    final found = await _targets([_plugin('a'), _plugin('b')], locked: {'b'});
    expect([for (final t in found) t.locked], [false, true]);
  });

  Future<bool> own(String url, String? webPage) async => (await _targets([
    _plugin('a', regexp: '.', webPage: webPage),
  ], url: url)).single.ownSite;

  test('the site of the web page and names under it are its own', () async {
    const page = 'https://www.youtube.com/';
    expect(await own('https://youtube.com/watch', page), isTrue);
    expect(await own('https://m.youtube.com/watch', page), isTrue);
    expect(await own('https://music.youtube.com/watch', page), isTrue);
    expect(
      await own('https://youtube.com/x', 'https://m.youtube.com/'),
      isTrue,
    );
    expect(await own('https://notyoutube.com/x', page), isFalse);
    expect(await own('https://youtube.com.evil.com/x', page), isFalse);
  });

  test('without a web page every link is asked about', () async {
    expect(await own('https://music.example.com/x', null), isFalse);
  });

  test('a dropped prefix never leaves a suffix others share', () async {
    expect(await own('https://x.co/a', 'https://m.co/'), isFalse);
    expect(await own('https://abc.com.vn/a', 'https://www.com.vn/'), isFalse);
  });

  test('a link that is not a public web one runs no pattern', () async {
    var runs = 0;
    final found = await _targets(
      [_plugin('a', regexp: '.')],
      url: 'https://127.0.0.1/x',
      matcher: (p, i, {handle}) async {
        runs++;
        return true;
      },
    );
    expect(found, isEmpty);
    expect(runs, 0);
  });

  test('a pattern that runs out of time drops only its plugin', () async {
    final found = await _targets(
      [_plugin('a', regexp: r'(a+)+$'), _plugin('b')],
      url: 'https://music.example.com/${'a' * 40}!',
      matcher: matchLinkPattern,
    );
    expect(_ids(found), ['b']);
  });

  testWidgets('another address cuts the running match and drops its result', (
    tester,
  ) async {
    const next = 'https://music.example.com/song/2';
    final asked = <String>[];
    final gate = Completer<bool>();
    LinkMatchHandle? first;
    final container = ProviderContainer(
      overrides: _overrides(
        [_plugin('a', regexp: 'one'), _plugin('b', regexp: 'two')],
        matcher: (pattern, input, {handle}) {
          asked.add('$pattern $input');
          if (input != _url) return Future.value(true);
          first = handle;
          return gate.future;
        },
      ),
    );
    addTearDown(container.dispose);
    final url = ValueNotifier(_url);
    addTearDown(url.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: ValueListenableBuilder(
          valueListenable: url,
          builder: (_, value, _) => Consumer(
            builder: (_, ref, _) {
              final targets = ref.watch(
                linkTargetsProvider((url: value, openerId: 'a')),
              );
              return Text(
                '${targets.value == null ? '-' : _ids(targets.value!)}',
                textDirection: TextDirection.ltr,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('-'), findsOneWidget);

    url.value = next;
    await tester.pumpAndSettle();
    expect(first!.cancelled, isTrue);
    gate.complete(true);
    await tester.pumpAndSettle();

    expect(find.text('[a, b]'), findsOneWidget);
    // The dropped address never reached the second plugin.
    expect(asked, ['one $_url', 'one $next', 'two $next']);
  });
}
