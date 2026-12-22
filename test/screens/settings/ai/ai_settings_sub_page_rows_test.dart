import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/settings/prompt_template.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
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

void main() {
  final total = AiToolGroup.values.length;

  for (final (name, off) in [
    ('all on', const <AiToolGroup>[]),
    ('some off', [AiToolGroup.lyrics]),
    ('all off', AiToolGroup.values),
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
          PromptTemplate.unknown(<String, Object?>{'x': 1}),
        ],
      ),
    );
    final line = find.text('2 prompts · 1 to fix');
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

  for (final (row, page, path) in [
    ('Tools', AiToolsPage, SettingsPaths.aiTools),
    ('Prompt templates', AiPromptsPage, SettingsPaths.aiPrompts),
  ]) {
    testWidgets('$row opens its page and Back returns', (tester) async {
      final h = await openAiSettings(tester);
      await tester.tap(find.text(row));
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget);
      expect(_top(h), path);
      await tester.tap(byIconButton('Back'));
      await tester.pumpAndSettle();
      expect(_top(h), SettingsPaths.ai);
    });
  }

  for (final (shell, size) in const [
    ('phone', Size(360, 800)),
    ('desktop', Size(1400, 900)),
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
      });
    }
  }
}
