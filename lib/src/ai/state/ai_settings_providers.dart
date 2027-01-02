import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/state/settings_providers.dart';
import '../../plugins/domain/package/plugin_kind.dart';
import '../../plugins/state/plugin_page_provider.dart';
import '../data/ai_settings_store.dart';
import '../domain/settings/builtin_templates.dart';
import '../domain/settings/chat_plugin_choice.dart';
import '../domain/settings/tool_groups.dart';
import '../domain/variables/template_analysis.dart';
import 'chat_providers.dart';

final aiDefaultPermissionProvider = settingNotifierProvider(
  aiDefaultPermissionSetting,
);
final aiInstructionsProvider = settingNotifierProvider(aiInstructionsSetting);
final aiVarBypassProvider = settingNotifierProvider(aiVarBypassSetting);
final aiAutoAskProvider = settingNotifierProvider(aiAutoAskSetting);
final aiLastPluginProvider = settingNotifierProvider(aiLastPluginSetting);
final aiPromptsProvider = settingNotifierProvider(aiPromptsSetting);
final aiWebPluginProvider = settingNotifierProvider(aiWebPluginSetting);

// One provider per key, built once: `settingNotifierProvider` makes a new
// provider on each call.
final Map<AiToolGroup, NotifierProvider<SettingNotifier<bool>, bool>>
_toolGroupProviders = {
  for (final g in AiToolGroup.values)
    g: settingNotifierProvider(aiToolGroupSettings[g]!),
};

/// Whether the tools of [group] are on (`ai.tools.<group>`).
NotifierProvider<SettingNotifier<bool>, bool> aiToolGroupProvider(
  AiToolGroup group,
) => _toolGroupProviders[group]!;

/// The groups with a switch to show, in the order of [AiToolGroup]: those the
/// engine has a tool in.
final aiShownToolGroupsProvider = Provider<List<AiToolGroup>>((ref) {
  final used = {for (final t in ref.watch(aiToolRegistryProvider).all) t.group};
  return [
    for (final g in AiToolGroup.values)
      if (used.contains(g)) g,
  ];
});

/// How many of the shown tool groups are on.
final aiToolsOnCountProvider = Provider<int>(
  (ref) => ref
      .watch(aiShownToolGroupsProvider)
      .where((g) => ref.watch(aiToolGroupProvider(g)))
      .length,
);

/// The prompts the list shows (not one this version cannot read or has no
/// text for), and how many of them hold a variable that does not exist.
final aiPromptsSummaryProvider = Provider<({int count, int toFix})>((ref) {
  var count = 0;
  var toFix = 0;
  for (final t in ref.watch(aiPromptsProvider)) {
    final shown =
        !t.isUnknown &&
        (BuiltinTemplateKeys.all.contains(t.key) ||
            (t.label != null && t.body != null));
    if (!shown) continue;
    count++;
    // A built-in text left as shipped has only known variables.
    final body = t.body;
    if (body != null && analyzeTemplate(body, (_) => true).unknown.isNotEmpty) {
      toFix++;
    }
  }
  return (count: count, toFix: toFix);
});

/// The chat plugin a new conversation uses: the last one used while it is
/// still installed, else the first installed chat plugin, else null. Loading
/// or failing while the installed list does (never data(null) for "unknown").
final aiChatPluginProvider = Provider<AsyncValue<String?>>((ref) {
  final stored = ref.watch(aiLastPluginProvider);
  return ref.watch(installedByKindProvider).whenData((installed) {
    return resolveChatPlugin(
      stored: stored,
      installedIds: [
        for (final e in installed.of(PluginKind.aiChat))
          if (e.row.removedAt == null) e.row.installId,
      ],
    );
  });
});
