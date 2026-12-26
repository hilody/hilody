import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/ai_skill_providers.dart';
import '../../state/chat_session.dart';
import '../../state/chat_view/composer_skill.dart';
import '../ai_settings_link.dart';
import '../chat_host.dart';
import 'skill_slash.dart';

/// No skill: the store's ids are never empty.
const _none = '';

/// Picks the skill of the next message among all the skills, the ones
/// hidden from "/" included.
Future<void> showSkillPicker(
  BuildContext context,
  WidgetRef ref, {
  GlobalKey? anchor,
}) async {
  final l10n = AppLocalizations.of(context);
  final id = ref.read(chatSessionProvider).conversationId;
  if (id == null) return;
  final choices = ref.read(composerSkillOverridesProvider.notifier);
  final host = ref.read(chatHostProvider);
  final skills = ref.read(chatSkillsProvider).value ?? const [];
  final broken = ref.read(brokenSkillIdsProvider);
  final lines = ref.read(skillLinesProvider);
  var manage = false;
  Widget line(String text) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis);
  final chosen = await showSelectionPicker<String>(
    context,
    anchor: anchor,
    selected: ref.read(composerSkillProvider).value?.id ?? _none,
    title: Text(l10n.aiChatSkillButton),
    header: Text(l10n.aiChatSkillPickerCaption),
    footerAction: SelectionPickerAction(
      label: l10n.aiChatSkillManageMore,
      icon: KIcons.settings,
      onPressed: (_) async {
        manage = true;
        return const SelectionActionResult.close();
      },
    ),
    options: [
      SelectionOption<String>(
        value: _none,
        title: line(l10n.aiChatSkillNone),
        leading: const Icon(KIcons.skillNone),
      ),
      for (final skill in skills)
        SelectionOption<String>(
          value: skill.id,
          title: line(skill.name),
          subtitle: line(
            broken.contains(skill.id)
                ? l10n.aiChatSkillBroken
                : lines[skill.id]!,
          ),
          leading: const _SkillTile(),
          enabled: !broken.contains(skill.id),
        ),
    ],
  );
  if (manage) return host.openSettings(aiSettingsSkillsLocation);
  if (chosen == null) return;
  choices.choose(
    id,
    chosen == _none ? SkillChoice.none : SkillChoice.skill(chosen),
  );
}

class _SkillTile extends StatelessWidget {
  const _SkillTile();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: KRadius.xs,
      ),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.x1 / 2),
        child: Icon(
          KIcons.skill,
          size: KIconSize.sm,
          color: scheme.onTertiaryContainer,
        ),
      ),
    );
  }
}
