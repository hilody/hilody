import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/online/data/lookup/link_rule_inputs.dart';
import 'package:hilody/src/online/state/actions/online_copy_link.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/logs/log_redaction.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/store_test_support.dart';
import '../tracks/tracks_test_support.dart';

const _good = 'https://music.audius.co/the-weeknd/blinding-lights';

void main() {
  late AppDatabase db;
  late PluginRows rows;
  late ProviderContainer container;
  final id = testInstallId();

  setUp(() {
    db = openTestDb();
    rows = PluginRows(db, clock: () => 1000);
    container = ProviderContainer(
      overrides: [
        linkRuleInputsProvider.overrideWithValue(
          LinkRuleInputs(rows, configOf(db, rows), storageOf(db)),
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<bool> copyable(String url) => readLinkCopyable(container, id, url);

  Future<void> install({Map<String, Object?> config = const {}}) async {
    await installStreaming(rows, manifest: streamingWith(config: config));
  }

  group('the rule inputs', () {
    test('an install that is not there has none', () async {
      expect(
        await LinkRuleInputs(rows, configOf(db, rows), storageOf(db)).read(id),
        isNull,
      );
    });

    test('hosts of the manifest, typed settings and storage strings', () async {
      await install(
        config: {
          'key': {'title': 'Key', 'mode': 'input', 'format': 'text'},
        },
      );
      await configOf(db, rows).setValue(id, 'key', 'sk-123');
      await putStorage(db, id, '{"session":"abc","n":3}');
      final rule = (await LinkRuleInputs(
        rows,
        configOf(db, rows),
        storageOf(db),
      ).read(id))!;
      expect(rule.manifestHosts, contains('*.audius.co'));
      expect(rule.configValues, containsAll(['sk-123', 'abc']));
    });
  });

  test('storage secrets: nested keys only for the link rule', () {
    const json = '{"session":{"token-key":["abc"]}}';
    expect(storageStrings(json), ['abc']);
    expect(storageStrings(json, nestedKeys: true), ['token-key', 'abc']);
    expect(storageStrings('not json'), isEmpty);
  });

  group('copyableLinkProvider', () {
    test('a clean link of a manifest host is copyable', () async {
      await install();
      expect(await copyable(_good), isTrue);
    });

    test('a missing link is not', () async {
      await install();
      expect(await readLinkCopyable(container, id, null), isFalse);
    });

    test('a link with an API key in the query is not', () async {
      await install();
      expect(await copyable('$_good?api_key=abc'), isFalse);
    });

    test('a link holding a typed setting is not', () async {
      await install(
        config: {
          'key': {'title': 'Key', 'mode': 'input', 'format': 'text'},
        },
      );
      await configOf(db, rows).setValue(id, 'key', 'sk-123');
      expect(await copyable('https://music.audius.co/x?u=sk-123'), isFalse);
    });

    test('a storage value in the path is not', () async {
      await install();
      await putStorage(db, id, '{"session":"s3cr3t"}');
      expect(await copyable('https://music.audius.co/s3cr3t/track'), isFalse);
    });

    test('a host the manifest does not list is not', () async {
      await install();
      expect(await copyable('https://evil.example.com/track'), isFalse);
    });

    test('an install that is gone is not', () async {
      expect(await copyable(_good), isFalse);
    });

    test('a read that fails answers no (fail closed)', () async {
      await install();
      await db.close();
      expect(await copyable(_good), isFalse);
    });
  });
}
