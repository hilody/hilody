import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/settings/builtin_templates.dart';
import 'package:hilody/src/ai/domain/settings/prompt_template.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/state/ai_settings_providers.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/ai/ai_prompts_page.dart';
import 'package:hilody/src/screens/settings/ui/ai/ai_tools_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';
import '../support/settings_host.dart';
import 'ai_settings_host.dart';

const _good = PromptTemplate(label: 'Fine', body: 'Play {{now_playing}}');
const _bad = PromptTemplate(label: 'Weather', body: 'Is it {{weather}} now?');

MemorySettingsStore _store({
  List<PromptTemplate>? prompts,
  Iterable<AiToolGroup> off = const [],
}) {
  final store = MemorySettingsStore();
  if (prompts != null) {
    store.write('ai.prompts', [for (final t in prompts) t.toJson()]);
  }
  for (final g in off) {
    store.write(g.fullKey, false);
  }
  return store;
}

String _top(SettingsHarness h) =>
    h.router.routerDelegate.currentConfiguration.last.matchedLocation;

class _WebSearchTool extends AiTool {
  const _WebSearchTool();

  @override
  String get name => 'web_search';

  @override
  String get description => 'search';

  @override
  AiToolGroup get group => AiToolGroup.webSearch;

  @override
  Map<String, Object?> get parameters => const {'type': 'object'};

  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) async =>
      const ToolOutcome.ok('');
}

void main() {
  // The groups the engine has a tool in: every one but web search.
  final withTools = [
    for (final g in AiToolGroup.values)
      if (g != AiToolGroup.webSearch) g,
  ];
  final total = withTools.length;

  testWidgets('a group gets its switch once it has a tool', (tester) async {
    await openAiSettings(
      tester,
      location: SettingsPaths.aiTools,
      overrides: [
        aiToolRegistryProvider.overrideWithValue(
          AiToolRegistry(const [
            BuiltinToolProvider([_WebSearchTool()]),
          ]),
        ),
      ],
    );
    expect(find.text('Web search'), findsOneWidget);
    expect(find.text('Lyrics'), findsNothing);
  });

  for (final (name, off) in <(String, List<AiToolGroup>)>[
    ('all on', const <AiToolGroup>[]),
    ('some off', [AiToolGroup.lyrics]),
    ('all off', withTools),
  ]) {
    testWidgets('tools state line: $name', (tester) async {
      await openAiSettings(tester, store: _store(off: off));
      expect(find.text('${total - off.length} of $total on'), findsOneWidget);
      expect(find.byType(KAlertDot), findsNothing);
    });
  }

  testWidgets('no prompts', (tester) async {
    await openAiSettings(tester, store: _store(prompts: const []));
    expect(find.text('No prompts'), findsOneWidget);
    expect(find.byType(KAlertDot), findsNothing);
  });

  testWidgets('built-in prompts are counted', (tester) async {
    await openAiSettings(tester);
    expect(find.text('6 prompts'), findsOneWidget);
    expect(find.byType(KAlertDot), findsNothing);
  });

  testWidgets('a prompt to fix: red part, dot and its spoken label', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await openAiSettings(
      tester,
      store: _store(
        prompts: const [
          _good,
          _bad,
          PromptTemplate(
            key: BuiltinTemplateKeys.songStory,
            label: 'Edited',
            body: 'Tell {{weather}}',
            edited: true,
          ),
          // Not in the list: a built-in key and an item of a later version.
          PromptTemplate(key: 'from_the_future'),
          PromptTemplate.unknown(<String, Object?>{'x': 1}),
        ],
      ),
    );
    final line = find.text('3 prompts · 2 to fix');
    expect(line, findsOneWidget);
    final span = tester.widget<Text>(line).textSpan! as TextSpan;
    expect(
      (span.children!.last as TextSpan).style?.color,
      Theme.of(tester.element(line)).colorScheme.error,
    );
    expect(find.byType(KAlertDot), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('A prompt needs fixing')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('the state lines follow a change made on a sub-page', (
    tester,
  ) async {
    await openAiSettings(tester, store: _store(prompts: const [_good]));
    await tester.tap(find.text('Tools'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lyrics'));
    // The prompts change while their row is under the sub-page too.
    await ProviderScope.containerOf(tester.element(find.byType(AiToolsPage)))
        .read(aiPromptsProvider.notifier)
        .set(const [_good, _bad]);
    await tester.pumpAndSettle();
    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    expect(find.text('${total - 1} of $total on'), findsOneWidget);
    expect(find.text('2 prompts · 1 to fix'), findsOneWidget);
  });

  for (final (row, page, path, note) in [
    ('Tools', AiToolsPage, SettingsPaths.aiTools, 'The AI fetches data'),
    (
      'Prompt templates',
      AiPromptsPage,
      SettingsPaths.aiPrompts,
      'Shown as chips on the input',
    ),
  ]) {
    testWidgets('$row opens its page and Back returns', (tester) async {
      final h = await openAiSettings(tester);
      await tester.tap(find.text(row));
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget);
      expect(_top(h), path);
      expect(find.textContaining(note), findsOneWidget);
      await tester.tap(byIconButton('Back'));
      await tester.pumpAndSettle();
      expect(_top(h), SettingsPaths.ai);
    });
  }

  // Tall enough to paint every row: an overflow is only reported when painted.
  for (final (shell, size) in const [
    ('phone', Size(360, 6000)),
    ('desktop', Size(1400, 6000)),
  ]) {
    for (final location in [
      SettingsPaths.ai,
      SettingsPaths.aiTools,
      SettingsPaths.aiPrompts,
    ]) {
      testWidgets('200 % text on $shell: $location', (tester) async {
        await openAiSettings(
          tester,
          location: location,
          size: size,
          textScale: 2,
          locale: const Locale('vi'),
          store: _store(prompts: const [_good, _bad]),
        );
        expect(tester.takeException(), isNull);
        if (location == SettingsPaths.ai) {
          expect(find.byType(KAlertDot), findsOneWidget);
        }
      });
    }
  }
}
