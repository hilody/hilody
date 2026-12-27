import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../lyrics/ui/lyrics_for_track_modal.dart';
import '../../../plugins/domain/plugin_page_location.dart';
import '../../domain/settings/tool_groups.dart';
import '../../domain/variables/variable_catalog.dart';
import '../../domain/variables/variable_values.dart'
    show nothingPlaying, playingSongUnavailable, queueShortEntries;
import '../../domain/variables/variable_filler.dart';
import '../../state/chat_attachments.dart';
import '../../state/chat_send.dart';
import '../../state/chat_view/composer_inputs.dart';
import '../../state/chat_view/composer_view.dart';
import '../chat_host.dart';
import '../ai_settings_link.dart';
import 'chip_labels.dart';
import 'skill_chip.dart';

/// Opens the lyrics search for the playing song ("Tìm lời bài này"). A
/// provider so a test can stand in for the modal.
final chatFindLyricsProvider = Provider<void Function(BuildContext context)>(
  (ref) => (context) {
    final id = ref.read(playingLyricsProvider).trackId;
    if (id != null) showLyricsForTrack(context, id);
  },
);

/// What a variable that could not be filled lacks.
enum _Lack { queue, nothingPlaying, unavailable, lyrics, value }

_Lack _lack(AiVariable variable, String reason) => variable == AiVariable.queue
    ? _Lack.queue
    : reason == nothingPlaying
    ? _Lack.nothingPlaying
    : reason == playingSongUnavailable
    ? _Lack.unavailable
    : variable == AiVariable.lyrics
    ? _Lack.lyrics
    : _Lack.value;

/// Names of the variables a refused send could not fill, so the field can
/// paint them as warnings.
Set<String> missingVariableNames(ComposerNotice? notice) => {
  if (notice is NoticeMissingData)
    // The skill's own are not in the field, even when the names match.
    for (final i in notice.issues)
      if (i is VariableIssue && i.skillName == null)
        switch (i.issue) {
          FillMissing(:final variable) => variable.name,
          FillGroupOff(:final variable) => variable.name,
          FillLeftoverInput() => AiVariable.input.name,
        },
};

/// The one note above the composer: why nothing can be sent, what a refused
/// send left, or a gentle remark about the model. The caller removes it when
/// the state it describes changes.
class ComposerNoticeView extends ConsumerWidget {
  const ComposerNoticeView({
    super.key,
    required this.notice,
    required this.model,
    required this.onPickPlugin,
    required this.onPickModel,
    required this.onSendShort,
  });

  final ComposerNotice notice;
  final String? model;
  final VoidCallback onPickPlugin;
  final VoidCallback onPickModel;
  final VoidCallback onSendShort;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final host = ref.read(chatHostProvider);
    final sendNotice = ref.read(composerSendNoticeProvider.notifier);
    void openPlugin(String id) => host.openSettings(
      pluginPageLocation(id, section: pluginPageConfigSection),
    );
    void dismiss() => sendNotice.clear();

    KInlineNotice warn(
      String message, {
      String? action,
      VoidCallback? onAction,
      String? second,
      VoidCallback? onSecond,
      bool dismissible = false,
      IconData icon = KIcons.warning,
      String? emphasis,
    }) => _warn(
      l10n,
      dismiss,
      message,
      emphasis: emphasis,
      action: action,
      onAction: onAction,
      second: second,
      onSecond: onSecond,
      dismissible: dismissible,
      icon: icon,
    );

    return switch (notice) {
      NoticeNeedsKey(:final plugin, :final installId) => warn(
        l10n.aiChatNoticeNeedsKey(plugin),
        action: l10n.aiChatActionOpenPluginSettings,
        onAction: () => openPlugin(installId),
      ),
      NoticeNeedsModel(:final plugin) => warn(
        l10n.aiChatNoticeNeedsModel(plugin),
        action: l10n.aiChatActionPickModel,
        onAction: onPickModel,
      ),
      NoticeNeedsConfig(:final plugin, :final installId, :final titles) => warn(
        l10n.aiChatNoticeNeedsConfig(plugin, titles.join(', ')),
        action: l10n.aiChatActionOpenPluginSettings,
        onAction: () => openPlugin(installId),
      ),
      NoticeRemoved(:final plugin) => warn(
        plugin == null
            ? l10n.aiChatNoticeRemoved
            : l10n.aiChatNoticeRemovedNamed(plugin),
        action: l10n.aiChatActionPickPlugin,
        onAction: onPickPlugin,
        icon: KIcons.extension,
      ),
      NoticeReinstalled(:final plugin) => warn(
        plugin == null
            ? l10n.aiChatNoticeRemoved
            : l10n.aiChatNoticeReinstalled(plugin),
        action: l10n.aiChatActionPickPlugin,
        onAction: onPickPlugin,
        icon: KIcons.extension,
      ),
      NoticeStruckChip(:final chip) => warn(
        l10n.aiChatNoticeStruckChip(chipGroupName(l10n, chip.kind)),
        action: l10n.aiChatActionDropChip,
        onAction: () => ref.read(chatAttachmentsProvider.notifier).detach(chip),
        second: l10n.aiChatActionAiSettings,
        onSecond: () => host.openSettings(aiSettingsToolsLocation),
        icon: KIcons.advanced,
      ),
      NoticeMissingData(:final issues, :final skill) =>
        skill != null && issues.first is VariableIssue
            ? _skillMissing(
                context,
                ref,
                l10n,
                skill,
                (issues.first as VariableIssue).issue,
              )
            : _missing(context, ref, l10n, issues.first, dismiss),
      NoticeOversize(:final variables, :final skill) => _oversize(
        l10n,
        ref,
        variables,
        onSendShort,
        dismiss,
        skill,
      ),
      // No ×: the note goes with the skill it is about.
      NoticeSkillTooLarge(:final skill) => warn(
        l10n.aiChatSkillNoticeTooLarge(skill.name, model ?? ''),
        emphasis: skill.name,
        action: l10n.aiChatSkillDrop,
        onAction: () => dropSkill(ref),
      ),
      NoticeSendFailed() => warn(
        l10n.aiChatNoticeSendFailed,
        dismissible: true,
      ),
      NoticeNoTools(:final model) => KInlineNotice(
        icon: KIcons.info,
        tone: KInlineNoticeTone.quiet,
        message: l10n.aiChatNoticeNoTools(model),
      ),
    };
  }

  /// A variable of the skill's instructions that could not be filled: [Bỏ
  /// skill] first, then what the field's own note offers for that variable.
  Widget _skillMissing(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    SkillOwner skill,
    FillIssue issue,
  ) {
    String tag(AiVariable v) => '{{${v.name}}}';
    final (message, action, onAction) = switch (issue) {
      FillMissing(:final variable, :final reason) => switch (_lack(
        variable,
        reason,
      )) {
        _Lack.lyrics => (
          l10n.aiChatSkillNoticeLyrics(skill.name, tag(variable)),
          l10n.aiChatActionFindLyrics,
          () => ref.read(chatFindLyricsProvider)(context),
        ),
        _Lack.queue => (
          l10n.aiChatSkillNoticeQueue(skill.name, tag(variable)),
          null,
          null,
        ),
        _Lack.nothingPlaying => (
          l10n.aiChatSkillNoticePlaying(skill.name, tag(variable)),
          null,
          null,
        ),
        _Lack.unavailable => (
          l10n.aiChatSkillNoticeUnavailable(skill.name, tag(variable)),
          null,
          null,
        ),
        _Lack.value => (
          l10n.aiChatSkillNoticeValue(skill.name, tag(variable)),
          null,
          null,
        ),
      },
      FillGroupOff(:final variable) => (
        l10n.aiChatSkillNoticeGroupOff(
          skill.name,
          tag(variable),
          toolGroupName(l10n, variable.group ?? AiToolGroup.nowPlaying),
        ),
        l10n.aiChatActionAiSettings,
        () => ref.read(chatHostProvider).openSettings(aiSettingsToolsLocation),
      ),
      FillLeftoverInput() => (
        l10n.aiChatSkillNoticeInput(skill.name, tag(AiVariable.input)),
        null,
        null,
      ),
    };
    return KInlineNotice(
      icon: KIcons.variable,
      tone: KInlineNoticeTone.warning,
      message: message,
      emphasis: skill.name,
      actionLabel: l10n.aiChatSkillDrop,
      onAction: () => dropSkill(ref),
      secondaryActionLabel: action,
      onSecondaryAction: onAction,
    );
  }

  /// "{{queue}} có 412 bài, quá giới hạn…" with the short version as the
  /// main action and Cancel next to it. When the value is in the skill's
  /// instructions the note names the skill and offers [Bỏ skill] instead.
  Widget _oversize(
    AppLocalizations l10n,
    WidgetRef ref,
    List<AiVariable> variables,
    VoidCallback onSendShort,
    VoidCallback dismiss,
    SkillOwner? skill,
  ) {
    final queue = variables.contains(AiVariable.queue);
    final count = queue ? ref.watch(chatQueueLengthProvider) : null;
    final tags = variables.map((v) => '{{${v.name}}}').join(', ');
    final modelName = model ?? '';
    final short = queue
        ? l10n.aiChatActionSendShortQueue(queueShortEntries)
        : l10n.aiChatActionSendShort;
    if (skill != null) {
      return KInlineNotice(
        icon: KIcons.warning,
        tone: KInlineNoticeTone.warning,
        message: variables.length == 1 && count != null
            ? l10n.aiChatSkillNoticeOversizeQueue(
                tags,
                skill.name,
                count,
                modelName,
              )
            : l10n.aiChatSkillNoticeOversize(tags, skill.name, modelName),
        emphasis: skill.name,
        actionLabel: l10n.aiChatSkillDrop,
        onAction: () => dropSkill(ref),
        secondaryActionLabel: short,
        onSecondaryAction: onSendShort,
      );
    }
    return _warn(
      l10n,
      dismiss,
      variables.length == 1 && count != null
          ? l10n.aiChatNoticeOversizeQueue(tags, count, modelName)
          : l10n.aiChatNoticeOversize(tags, modelName),
      action: short,
      onAction: onSendShort,
      second: l10n.aiChatActionCancel,
      onSecond: dismiss,
      prominent: true,
    );
  }

  Widget _missing(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    SendIssue issue,
    VoidCallback dismiss,
  ) {
    KInlineNotice warn(
      String message, {
      String? action,
      VoidCallback? onAction,
      String? second,
      VoidCallback? onSecond,
      IconData icon = KIcons.warning,
    }) => _warn(
      l10n,
      dismiss,
      message,
      action: action,
      onAction: onAction,
      second: second,
      onSecond: onSecond,
      dismissible: true,
      icon: icon,
    );

    String tag(AiVariable v) => '{{${v.name}}}';
    final host = ref.read(chatHostProvider);
    switch (issue) {
      case VariableIssue(issue: FillMissing(:final variable, :final reason)):
        final lack = _lack(variable, reason);
        final lyrics = lack == _Lack.lyrics;
        return warn(
          switch (lack) {
            _Lack.lyrics => l10n.aiChatNoticeMissingLyrics(tag(variable)),
            _Lack.queue => l10n.aiChatNoticeMissingQueue(tag(variable)),
            _Lack.nothingPlaying => l10n.aiChatNoticeMissingPlaying(
              tag(variable),
            ),
            _Lack.unavailable => l10n.aiChatNoticeMissingUnavailable(
              tag(variable),
            ),
            _Lack.value => l10n.aiChatNoticeMissingValue(tag(variable)),
          },
          action: lyrics ? l10n.aiChatActionFindLyrics : null,
          onAction: lyrics
              ? () => ref.read(chatFindLyricsProvider)(context)
              : null,
        );
      case VariableIssue(issue: FillGroupOff(:final variable)):
        return warn(
          l10n.aiChatNoticeGroupOff(
            toolGroupName(l10n, variable.group ?? AiToolGroup.nowPlaying),
            tag(variable),
          ),
          action: l10n.aiChatActionAiSettings,
          onAction: () => host.openSettings(aiSettingsToolsLocation),
          icon: KIcons.advanced,
        );
      case VariableIssue(issue: FillLeftoverInput()):
        return warn(l10n.aiChatNoticeLeftoverInput(tag(AiVariable.input)));
      case ChipUnavailable(:final chip, :final notForAi):
        return warn(
          notForAi
              ? l10n.aiChatNoticeChipNotForAi(chipLabel(l10n, chip))
              : l10n.aiChatNoticeChipUnavailable(chipLabel(l10n, chip)),
          action: l10n.aiChatActionDropChip,
          onAction: () =>
              ref.read(chatAttachmentsProvider.notifier).detach(chip),
          icon: KIcons.advanced,
        );
      case ChipGroupOff(:final chip):
        return warn(
          l10n.aiChatNoticeStruckChip(chipGroupName(l10n, chip.kind)),
          action: l10n.aiChatActionDropChip,
          onAction: () =>
              ref.read(chatAttachmentsProvider.notifier).detach(chip),
          icon: KIcons.advanced,
        );
    }
  }
}

KInlineNotice _warn(
  AppLocalizations l10n,
  VoidCallback dismiss,
  String message, {
  String? action,
  VoidCallback? onAction,
  String? second,
  VoidCallback? onSecond,
  bool dismissible = false,
  IconData icon = KIcons.warning,
  String? emphasis,
  bool prominent = false,
}) => KInlineNotice(
  icon: icon,
  tone: KInlineNoticeTone.warning,
  message: message,
  emphasis: emphasis,
  actionLabel: action,
  onAction: onAction,
  prominentAction: prominent,
  secondaryActionLabel: second,
  onSecondaryAction: onSecond,
  onDismiss: dismissible ? dismiss : null,
  dismissLabel: dismissible ? l10n.aiChatNoticeDismiss : null,
);
