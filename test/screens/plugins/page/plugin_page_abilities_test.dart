import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/domain/package/translate_spec.dart';
import 'package:hilody/src/plugins/state/plugin_page_provider.dart';
import 'package:hilody/src/screens/plugins/page/abilities_block.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../plugins/domain/plugin_test_support.dart';
import '../support/page_fixtures.dart';
import '../support/plugin_fixtures.dart';

PluginManifest _manifest(
  PluginKind kind, {
  List<String> scripts = const [],
  String? regexp,
  LyricsSpec? lyrics,
  bool romanize = false,
}) {
  final base = pageManifest();
  return PluginManifest(
    apiVersion: base.apiVersion,
    kind: kind,
    name: base.name,
    version: base.version,
    scripts: {for (final s in scripts) s: '$s.js'},
    regexp: regexp,
    lyrics: lyrics,
    romanize: romanize ? const TranslateSpec(languages: ['en']) : null,
  );
}

/// The rows of the block as "role: abilities"; null when there is no block.
Future<List<String>?> _rows(
  WidgetTester tester,
  PluginPageData data, {
  double textScale = 1,
}) async {
  await pumpPlugins(
    tester,
    StoreFixture(),
    location: pagePath,
    size: const Size(400, 2400),
    textScale: textScale,
    overrides: pageOverrides(AsyncData(data)),
  );
  expect(tester.takeException(), isNull);
  if (find.byType(AbilitiesBlock).evaluate().isEmpty) return null;
  final rows = find.descendant(
    of: find.byType(AbilitiesBlock),
    matching: find.byType(SetupRowFrame),
  );
  return [
    for (final row in tester.widgetList<SetupRowFrame>(rows))
      '${(row.title as dynamic).data}: ${(row.subtitle! as dynamic).data}',
  ];
}

void main() {
  final cases = <String, (PluginManifest, List<String>)>{
    'a music source with only search and stream': (
      _manifest(
        PluginKind.streaming,
        scripts: ['music.search', 'music.stream'],
      ),
      ['Music source: Search music'],
    ),
    'a music source with everything': (
      _manifest(
        PluginKind.streaming,
        scripts: [
          'music.search',
          'music.stream',
          'music.home',
          'music.genre',
          'music.album',
          'music.playlist',
          'music.artist',
          'music.related',
          'music.link',
          'music.lyrics',
        ],
        regexp: 'example',
        lyrics: const LyricsSpec(wordTimed: true, romanized: true),
      ),
      [
        'Music source: Search music · Discover page · Genres · Album · '
            'Playlist · Artist · Radio · Open link',
        'Lyrics: Lyrics of songs from this source · Word by word (karaoke) · '
            'Transliteration',
      ],
    ),
    'resolve without a pattern opens no link': (
      _manifest(
        PluginKind.streaming,
        scripts: ['music.search', 'music.stream', 'music.link'],
      ),
      ['Music source: Search music'],
    ),
    'a view-only music source offers no radio': (
      _manifest(
        PluginKind.streaming,
        scripts: ['music.search', 'music.home', 'music.related'],
      ),
      ['Music source: View only · Discover page'],
    ),
    'lyrics': (_manifest(PluginKind.lyrics), ['Lyrics: Find lyrics']),
    'lyrics by word and transliterated': (
      _manifest(
        PluginKind.lyrics,
        lyrics: const LyricsSpec(wordTimed: true, romanized: true),
      ),
      ['Lyrics: Find lyrics · Word by word (karaoke) · Transliteration'],
    ),
    'lyrics by line, word and transliterated': (
      _manifest(
        PluginKind.lyrics,
        lyrics: const LyricsSpec(
          synced: true,
          wordTimed: true,
          romanized: true,
        ),
      ),
      [
        'Lyrics: Find lyrics · Line by line · Word by word (karaoke) · '
            'Transliteration',
      ],
    ),
    'translate': (
      _manifest(PluginKind.translate),
      ['Translation: Translate lyrics'],
    ),
    'ai-translate': (
      _manifest(PluginKind.aiTranslate),
      ['Translation: Translate lyrics with AI'],
    ),
    'ai-translate that transliterates': (
      _manifest(PluginKind.aiTranslate, romanize: true),
      [
        'Translation: Translate lyrics with AI',
        'Transliteration: Transliterate lyrics with AI',
      ],
    ),
    'metadata': (
      _manifest(PluginKind.metadata),
      ['Metadata: Finds song info to fill in tags'],
    ),
    'ai-chat': (
      _manifest(PluginKind.aiChat),
      ['AI chat: Connects an AI service you can chat with'],
    ),
  };
  for (final MapEntry(key: name, value: (manifest, rows)) in cases.entries) {
    testWidgets(name, (tester) async {
      expect(await _rows(tester, pageData(manifest: manifest)), rows);
    });
  }

  testWidgets('a long row is not cut off at twice the text size', (
    tester,
  ) async {
    final (manifest, rows) = cases['a music source with everything']!;
    final data = pageData(manifest: manifest);
    expect(await _rows(tester, data, textScale: 2), rows);
    final abilities = tester.renderObject<RenderParagraph>(
      find.textContaining('Search music'),
    );
    expect(abilities.didExceedMaxLines, isFalse);
  });

  testWidgets('a broken package has no block', (tester) async {
    final data = PluginPageData(
      row: pageRow(),
      manifest: null,
      alerts: const {},
      updating: false,
      missing: null,
    );
    expect(await _rows(tester, data), isNull);
  });

  testWidgets('the block sits between Details and the settings', (
    tester,
  ) async {
    final config = parseOk(
      withConfig({
        'token': {
          'title': 'Token',
          'mode': 'input',
          'format': 'text',
          'required': false,
        },
      }),
    );
    await _rows(tester, pageData(manifest: config), textScale: 2);
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(y('Details'), lessThan(y('What this plugin does')));
    expect(y('What this plugin does'), lessThan(y('The plugin’s settings')));
  });
}
