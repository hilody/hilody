import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/repos/suggested_repo_list.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';

import 'services_test_support.dart';

final _url = Uri.parse('https://list.example.com/suggested-repos.json');

final _good = utf8.encode(
  jsonEncode({
    'version': 1,
    'repos': [
      {
        'name': 'One',
        'url': 'https://one.example.com/plugins.json',
        'contains': ['plugin'],
      },
    ],
  }),
);

void main() {
  late Directory dir;
  late File cache;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('suggested_repos');
    cache = File('${dir.path}/suggested-repos.json');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  SuggestedRepoList listOf(FakeFetcher fetcher, [File? file]) =>
      SuggestedRepoList(fetcher: fetcher, cache: file ?? cache);

  test('a good answer is returned and kept for the next start', () async {
    final fetcher = FakeFetcher((_) async => served(_good));
    final fresh = await listOf(fetcher).fetch(_url);
    expect(fresh!.single.name, 'One');
    expect(fetcher.calls.single.uri, _url);
    expect(fetcher.calls.single.policy, NetPolicy.repo);
    final kept = await listOf(fetcher).cached();
    expect(kept!.single.name, 'One');
  });

  test(
    'a failed download or a page that is not the list keeps the old one',
    () async {
      final fetcher = FakeFetcher((_) async => served(_good));
      await listOf(fetcher).fetch(_url);
      for (final answer in <FetchAnswer>[
        (_) async => const Err(FetchFailure(FetchFailureKind.network)),
        (_) async => served(utf8.encode('<!DOCTYPE html><p>Sign in</p>')),
      ]) {
        fetcher.answer = answer;
        expect(await listOf(fetcher).fetch(_url), isNull);
        expect((await listOf(fetcher).cached())!.single.name, 'One');
      }
    },
  );

  test('no kept list, or a broken one: null', () async {
    final list = listOf(FakeFetcher((_) async => served(_good)));
    expect(await list.cached(), isNull);
    cache.writeAsStringSync('{');
    expect(await list.cached(), isNull);
  });

  test('a list that cannot be kept is still returned', () async {
    final fetcher = FakeFetcher((_) async => served(_good));
    final file = File('${dir.path}/missing/suggested-repos.json');
    final fresh = await listOf(fetcher, file).fetch(_url);
    expect(fresh!.single.name, 'One');
    expect(file.existsSync(), isFalse);
  });
}
