import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';

import '../fixtures/catalog_support.dart';

/// An entry as the store writes it now: script names, no `type`.
Map<String, Object?> _entry(
  List<Object?> scripts, [
  Map<String, Object?> over = const {},
]) => entryJson({'scripts': scripts, ...over})..remove('type');

CatalogEntry _read(Map<String, Object?> json) =>
    okCatalog(catalogJson([json])).entries.single;

void main() {
  test('the kind comes from the script names', () {
    final source = _read(_entry(['music.search', 'music.stream', 'tab']));
    expect(source.kind, PluginKind.streaming);
    expect(source.playsMusic, isTrue);
    expect(_read(_entry(['music.search'])).playsMusic, isFalse);
    final ai = _read(_entry(['translate.lines'], {'usesAi': true}));
    expect(ai.kind, PluginKind.aiTranslate);
    expect(ai.usesAi, isTrue);
    expect(_read(_entry(['chat.reply'])).usesAi, isTrue);
  });

  test('a known role beside an unknown one can be installed', () {
    final entry = _read(_entry(['music.search', 'tool.x']));
    expect(entry.needsNewerApp, isFalse);
  });

  test('a role-named entry with any feature needs a newer app', () {
    final entry = _read(
      _entry(
        ['music.search'],
        {
          'features': [browseOnlyFeature],
        },
      ),
    );
    expect(entry.needsNewerApp, isTrue);
  });

  test('only unknown roles stay listed as needing a newer app', () {
    final entry = _read(_entry(['tool.x']));
    expect(entry.kind, isNull);
    expect(entry.needsNewerApp, isTrue);
  });

  test('an older entry is read by its type and browse-only flag', () {
    final viewOnly = _read(
      entryJson({
        'type': 'streaming',
        'features': [browseOnlyFeature],
      }),
    );
    expect(viewOnly.needsNewerApp, isFalse);
    expect(viewOnly.playsMusic, isFalse);
    expect(_read(entryJson({'type': 'streaming'})).playsMusic, isTrue);
    expect(_read(entryJson({'type': 'ai-translate'})).usesAi, isTrue);
    expect(_read(entryJson({'type': 'translate'})).usesAi, isFalse);
  });

  test('scripts or usesAi of the wrong shape drop the entry', () {
    for (final bad in [
      _entry([1]),
      _entry(List.filled(51, 'tab')),
      _entry(['music.search'], {'usesAi': 'yes'}),
    ]) {
      final catalog = okCatalog(
        catalogJson([bad, entryJson()..['slug'] = 'b']),
      );
      expect(catalog.dropped, 1, reason: '$bad');
    }
  });

  test('the stored catalog keeps every script name and usesAi', () {
    final catalog = okCatalog(
      catalogJson([
        _entry(['tool.x', 'tool.y'], {'usesAi': true}),
      ]),
    );
    final stored = encodeCatalog(catalog);
    final read = switch (decodeCatalog(
      stored,
      catalogUrl,
      AddressKind.public,
    )) {
      Ok(:final value) => value.entries.single,
      Err(:final error) => fail('refused: $error'),
    };
    expect(read.scripts, ['tool.x', 'tool.y']);
    expect(read.usesAi, isTrue);
    expect(read.needsNewerApp, isTrue);
  });
}
