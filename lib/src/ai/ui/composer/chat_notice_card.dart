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
import '../../state/chat_send.dart';
import '../../state/chat_view/composer_inputs.dart';
import '../../state/chat_view/composer_view.dart';
import '../ai_settings_link.dart';
import '../chat_host.dart';
import 'chip_labels.dart';
import 'plugin_picker.dart';

/// Opens the lyrics search for the playing song ("Tìm lời"). A provider so a
/// test can stand in for the modal.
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

/// The card's one button. [label] is what it shows, [name] what a screen
/// reader says (with the object).
typedef _Action = ({String label, String name, VoidCallback onPressed});

typedef _Content = ({
  IconData icon,
  String message,
  _Action? action,
  bool dismissible,
});

/// The one card floating above the composer: why nothing can be sent, or what
/// a refused send lacks. It takes no room when there is nothing to say.
///
/// A card with no × goes only when its reason does.
class ChatNoticeCard extends ConsumerWidget {
  const ChatNoticeCard({super.key, this.scroll});

  /// Scrolls the card when it is cut short; the composer reads it.
  final ScrollController? scroll;

  static const double _iconSize = 32;
  static const double _buttonPad = 14;

  /// Share of the card's width a swipe must cover to close it.
  static const double _swipeShare = 0.25;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notice = ref.watch(composerViewProvider.select((v) => v.notice));
    if (notice == null) return const SizedBox.shrink();
    final content = _content(context, ref, notice);
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final action = content.action;
    final button = action == null
        ? null
        : Semantics(
            container: true,
            button: true,
            label: action.name,
            onTap: action.onPressed,
            excludeSemantics: true,
            child: FilledButton.tonal(
              onPressed: action.onPressed,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: _buttonPad),
              ),
              child: Text(action.label),
            ),
          );
    final close = content.dismissible
        ? KIconButton(
            icon: KIcons.close,
            size: KIconSize.sm,
            tooltip: l10n.aiChatNoticeDismiss,
            color: scheme.onSurfaceVariant,
            padding: const EdgeInsets.all(KSpace.x2),
            onPressed: ref.read(composerSendNoticeProvider.notifier).clear,
          )
        : null;
    final icon = Container(
      width: _iconSize,
      height: _iconSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: scheme.tertiaryContainer,
      ),
      child: Icon(
        content.icon,
        size: KIconSize.sm,
        color: scheme.onTertiaryContainer,
      ),
    );
    final text = Text(
      content.message,
      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
    );
    final card = KMinTextRow(
      leading: icon,
      text: text,
      actions: [?button, ?close],
    );

    final shell = Material(
      elevation: 3,
      color: scheme.surfaceContainerHighest,
      borderRadius: KRadius.lg,
      // In a short window the card scrolls inside the room it has.
      child: SingleChildScrollView(
        controller: scroll,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x3,
              KSpace.x2,
              KSpace.x2,
              KSpace.x2,
            ),
            child: Center(heightFactor: 1, child: card),
          ),
        ),
      ),
    );

    // A tap on the card is not one outside the field: the keyboard stays.
    return TextFieldTapRegion(
      child: TweenAnimationBuilder<double>(
        // A new reason slides in again.
        key: ValueKey(notice.runtimeType),
        tween: Tween(begin: 0, end: 1),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : KMotion.fast,
        curve: KMotion.emphasizedDecelerate,
        builder: (context, t, child) => Opacity(
          opacity: t,
          // Said from the first frame, while still fading in.
          alwaysIncludeSemantics: true,
          child: Transform.translate(
            offset: Offset(0, KSpace.x2 * (1 - t)),
            child: child,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x3,
            KSpace.x2,
            KSpace.x3,
            KSpace.x1,
          ),
          child: Semantics(
            container: true,
            liveRegion: true,
            // A swipe does what × does; a card without one does not move.
            child: content.dismissible
                ? KSwipeActions.remove(
                    label: l10n.aiChatNoticeDismiss,
                    removeShare: _swipeShare,
                    flingRemoves: true,
                    onRemove: () => _swipedAway(context, ref, notice),
                    child: shell,
                  )
                : shell,
          ),
        ),
      ),
    );
  }

  /// Lets the card slide out, then closes it. A newer reason that came
  /// meanwhile stays, and the card springs back to show it.
  Future<bool> _swipedAway(
    BuildContext context,
    WidgetRef ref,
    ComposerNotice notice,
  ) async {
    if (!MediaQuery.disableAnimationsOf(context)) {
      await Future<void>.delayed(KMotion.fast);
    }
    if (!context.mounted) return true;
    final showing = ref.read(composerViewProvider).notice;
    if (!identical(showing, notice)) return showing == null;
    ref.read(composerSendNoticeProvider.notifier).clear();
    return true;
  }

  _Content _content(
    BuildContext context,
    WidgetRef ref,
    ComposerNotice notice,
  ) {
    final l10n = AppLocalizations.of(context);
    _Action openPlugin(String label, String name, String installId) => (
      label: label,
      name: name,
      onPressed: () => ref
          .read(chatHostProvider)
          .openSettings(
            pluginPageLocation(installId, section: pluginPageConfigSection),
          ),
    );
    _Action aiTools() => (
      label: l10n.aiChatActionOpenSettings,
      name: l10n.aiChatActionOpenToolSettings,
      onPressed: () =>
          ref.read(chatHostProvider).openSettings(aiSettingsToolsLocation),
    );
    _Action pickPlugin() => (
      label: l10n.aiChatActionPickPlugin,
      name: l10n.aiChatActionPickOtherPlugin,
      onPressed: () => showPluginPicker(context, ref),
    );
    void send({required bool short}) => ref
        .read(composerSendRequestProvider.notifier)
        .request(shortVersion: short);
    _Content blocked(IconData icon, String message, [_Action? action]) =>
        (icon: icon, message: message, action: action, dismissible: false);
    _Content refused(IconData icon, String message, [_Action? action]) =>
        (icon: icon, message: message, action: action, dismissible: true);

    switch (notice) {
      case NoticeNeedsKey(:final plugin, :final installId):
        return blocked(
          KIcons.lockClosed,
          l10n.aiChatNoticeNeedsKey(plugin),
          openPlugin(
            l10n.aiChatActionEnterKey,
            l10n.aiChatActionEnterKeyFor(plugin),
            installId,
          ),
        );
      case NoticeNeedsModel(:final plugin):
        return blocked(KIcons.ai, l10n.aiChatNoticeNeedsModel, (
          label: l10n.aiChatActionPickModel,
          name: l10n.aiChatActionPickModelFor(plugin),
          // Taken by the composer's request listener.
          onPressed: () =>
              ref.read(modelPickerRequestProvider.notifier).request(),
        ));
      case NoticeNeedsConfig(:final plugin, :final installId, :final titles):
        return blocked(
          KIcons.settings,
          l10n.aiChatNoticeNeedsConfig(titles.join(', ')),
          openPlugin(
            l10n.aiChatActionOpenSettings,
            l10n.aiChatActionOpenSettingsOf(plugin),
            installId,
          ),
        );
      case NoticeRemoved():
        return blocked(
          KIcons.extension,
          l10n.aiChatNoticeRemoved,
          pickPlugin(),
        );
      case NoticeReinstalled():
        return blocked(
          KIcons.extension,
          l10n.aiChatNoticeReinstalled,
          pickPlugin(),
        );
      // No ×: the card comes from the chip and goes with it.
      case NoticeStruckChip(:final chip):
        return blocked(
          KIcons.advanced,
          l10n.aiChatNoticeGroupOff(chipGroupName(l10n, chip.kind)),
          aiTools(),
        );
      case NoticeMissingData(:final issues):
        switch (issues.first) {
          case VariableIssue(
            issue: FillMissing(:final variable, :final reason),
          ):
            final tag = '{{${variable.name}}}';
            return switch (_lack(variable, reason)) {
              _Lack.lyrics => refused(
                KIcons.lyrics,
                l10n.aiChatNoticeMissingLyrics,
                (
                  label: l10n.aiChatActionFindLyricsShort,
                  name: l10n.aiChatActionFindLyrics,
                  onPressed: () => ref.read(chatFindLyricsProvider)(context),
                ),
              ),
              _Lack.queue => refused(
                KIcons.queue,
                l10n.aiChatNoticeMissingQueue,
              ),
              _Lack.nothingPlaying => refused(
                KIcons.musicFile,
                l10n.aiChatNoticeMissingPlaying,
              ),
              _Lack.unavailable => refused(
                KIcons.musicFile,
                l10n.aiChatNoticeMissingUnavailable,
              ),
              _Lack.value => refused(
                KIcons.musicFile,
                l10n.aiChatNoticeMissingValue(tag),
              ),
            };
          case VariableIssue(issue: FillGroupOff(:final variable)):
            return refused(
              KIcons.advanced,
              l10n.aiChatNoticeGroupOff(
                toolGroupName(l10n, variable.group ?? AiToolGroup.nowPlaying),
              ),
              aiTools(),
            );
          // The blank is in the skill's own text, not in the field.
          case VariableIssue(issue: FillLeftoverInput(), skillName: _?):
            return refused(KIcons.variable, l10n.aiChatNoticeSkillNeedsFix, (
              label: l10n.aiChatActionOpenSettings,
              name: l10n.aiChatActionOpenSkillSettings,
              onPressed: () => ref
                  .read(chatHostProvider)
                  .openSettings(aiSettingsSkillsLocation),
            ));
          case VariableIssue(issue: FillLeftoverInput()):
            return refused(
              KIcons.variable,
              l10n.aiChatNoticeLeftoverInput('{{${AiVariable.input.name}}}'),
            );
          case ChipUnavailable(:final chip, :final notForAi):
            return refused(
              KIcons.advanced,
              notForAi
                  ? l10n.aiChatNoticeChipNotForAi
                  : l10n.aiChatNoticeChipUnavailable(chipLabel(l10n, chip)),
            );
          case ChipGroupOff(:final chip):
            return refused(
              KIcons.advanced,
              l10n.aiChatNoticeGroupOff(chipGroupName(l10n, chip.kind)),
              aiTools(),
            );
        }
      case NoticeOversize(:final variables):
        final queue = variables.contains(AiVariable.queue);
        return refused(
          queue ? KIcons.queue : KIcons.lyrics,
          queue ? l10n.aiChatNoticeOversizeQueue : l10n.aiChatNoticeOversize,
          (
            label: queue
                ? l10n.aiChatActionSendCount(queueShortEntries)
                : l10n.aiChatActionSendTrimmed,
            name: queue
                ? l10n.aiChatActionSendShortQueue(queueShortEntries)
                : l10n.aiChatActionSendShort,
            onPressed: () => send(short: true),
          ),
        );
      case NoticeSkillTooLarge():
        return refused(KIcons.skill, l10n.aiChatNoticeSkillTooLarge);
      case NoticeSendFailed():
        return refused(KIcons.warning, l10n.aiChatNoticeSendFailed, (
          label: l10n.aiChatActionResend,
          name: l10n.aiChatActionResendMessage,
          onPressed: () => send(short: false),
        ));
    }
  }
}
