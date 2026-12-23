import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/skills/ai_skill.dart';
import '../../state/chat_session.dart';
import '../../state/chat_view/composer_skill.dart';

/// The chip of the skill the next message takes; × takes it off, also while a
/// reply runs. Struck while a note says it cannot be sent.
class SkillChip extends ConsumerWidget {
  const SkillChip({super.key, required this.skill, required this.struck});

  final AiSkill skill;
  final bool struck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return KContextChip(
      label: skill.name,
      icon: KIcons.skillSlash,
      tone: KContextChipTone.skill,
      state: struck ? KContextChipState.struck : KContextChipState.attached,
      // Only the × does something.
      onTap: () {},
      onRemove: () => dropSkill(ref),
      removeLabel: l10n.aiChatSkillRemove(skill.name),
      struckHint: l10n.aiChatSkillStruckHint,
    );
  }
}

/// No skill for the next message of the open chat.
void dropSkill(WidgetRef ref) {
  final id = ref.read(chatSessionProvider).conversationId;
  if (id == null) return;
  ref
      .read(composerSkillOverridesProvider.notifier)
      .choose(id, SkillChoice.none);
}
