import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/online/state/link/link_pattern_provider.dart';
import 'package:kanaru/src/plugins/data/store/plugin_rows.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/store_test_support.dart';
import '../tracks/tracks_test_support.dart';

void main() {
  late AppDatabase db;
  late PluginRows rows;

  setUp(() {
    db = openTestDb();
    rows = PluginRows(db);
  });
  tearDown(() => db.close());

  Future<String?> patternOf(String id) async {
    final live = await rows.live();
    final c = ProviderContainer(
      overrides: [
        pluginRowsProvider.overrideWithValue(rows),
        installedPluginsProvider.overrideWith((ref) => Stream.value(live)),
      ],
    );
    addTearDown(c.dispose);
    c.listen(installedPluginsProvider, (_, _) {});
    await pumpEventQueue();
    return c.read(linkPatternProvider(id));
  }

  Map<String, Object?> withRegexp(String? regexp) {
    final json = streamingWith();
    if (regexp != null) {
      (json['metadata']! as Map<String, Object?>)['regexp'] = regexp;
    }
    return json;
  }

  test('a streaming plugin gives its regexp', () async {
    await installStreaming(rows, manifest: withRegexp(r'^https://a\.com/'));
    expect(await patternOf(testInstallId()), r'^https://a\.com/');
  });

  test('a streaming plugin without a regexp gives null', () async {
    await installStreaming(rows, manifest: withRegexp(null));
    expect(await patternOf(testInstallId()), isNull);
  });

  test('a missing install gives null', () async {
    expect(await patternOf(testInstallId(7)), isNull);
  });

  test('a plugin that is not streaming gives null', () async {
    await rows.installOrRevive(
      testInstallId(),
      draftOf(packageOf()),
      repoSource,
    );
    expect(await patternOf(testInstallId()), isNull);
  });
}
