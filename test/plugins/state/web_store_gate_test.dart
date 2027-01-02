import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_items_provider.dart';

import '../fixtures/catalog_support.dart';
import 'state_test_support.dart';

const _url = 'https://repo.example.com/plugins.json';

class _WebSearchTool extends AiTool {
  const _WebSearchTool();

  @override
  String get name => 'web_search';

  @override
  String get description => 'search';

  @override
  AiToolGroup get group => AiToolGroup.librarySearch;

  @override
  Map<String, Object?> get parameters => const {'type': 'object'};

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async =>
      const ToolOutcome.ok('');
}

Future<Set<String>> _listed(List<AiTool> tools) async {
  final h = StateHarness(
    more: [
      aiToolRegistryProvider.overrideWithValue(
        AiToolRegistry([BuiltinToolProvider(tools)]),
      ),
      webPluginsUsableOverride,
    ],
  );
  addTearDown(h.dispose);
  final catalog = okCatalog(
    catalogJson([
      entryJson({
        'slug': 'tavily',
        'name': 'Tavily',
        'scripts': ['web.search'],
      }),
      entryJson(),
    ]),
    url: Uri.parse(_url),
  );
  await h.container
      .read(pluginRepoRowsProvider)
      .add(
        url: _url,
        name: 'Kho',
        catalogJson: encodeCatalog(catalog),
        addressKind: AddressKind.public,
        now: 1,
      );
  await h.started();
  final items = (await h.settled(storeItemsProvider)).requireValue;
  return {for (final i in items) i.entry.slug};
}

void main() {
  test('without a web search tool the store lists no web plugin', () async {
    expect(await _listed(const []), {'netease'});
  });

  test('with the tool the web plugin is listed', () async {
    expect(await _listed(const [_WebSearchTool()]), {'netease', 'tavily'});
  });
}
