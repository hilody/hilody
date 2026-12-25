import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/fade_lengths.dart';
import '../../../../playback/domain/playback_settings.dart';
import '../../../../playback/state/playback_settings_providers.dart';
import '../../../../playback/ui/playback_settings_link.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import '../soon_row.dart';
import 'listen_rule_sheet.dart';
import 'playback_audio_section.dart';
import 'silence_rows.dart';

/// Playback: `?section=sound` scrolls to the sound block and pulses it once,
/// `?section=silence` to the "pause at volume 0" row.
/// The fades, the previous button, the ReplayGain rows and the
/// listening history are live; gapless, crossfade and the output device are
/// "coming soon".
class PlaybackSettingsPage extends ConsumerStatefulWidget {
  const PlaybackSettingsPage({super.key});

  @override
  ConsumerState<PlaybackSettingsPage> createState() =>
      _PlaybackSettingsPageState();
}

class _PlaybackSettingsPageState extends ConsumerState<PlaybackSettingsPage> {
  final _previousKey = GlobalKey();
  final _fadeInKey = GlobalKey();
  final _fadeOutKey = GlobalKey();
  final _listenKey = GlobalKey();

  Future<void> _pickPrevious(
    AppLocalizations l10n,
    PreviousButtonPolicy current,
  ) async {
    final notifier = ref.read(previousButtonProvider.notifier);
    final chosen = await showSelectionPicker<PreviousButtonPolicy>(
      context,
      anchor: _previousKey,
      anchorAlign: KAnchorAlign.end,
      title: Text(l10n.settingsPlaybackPreviousButton),
      selected: current,
      options: [
        SelectionOption(
          value: PreviousButtonPolicy.alwaysPrevious,
          title: Text(l10n.settingsPlaybackPreviousAlways),
          subtitle: Text(l10n.settingsPlaybackPreviousAlwaysDesc),
        ),
        SelectionOption(
          value: PreviousButtonPolicy.restartAfter3s,
          title: Text(l10n.settingsPlaybackPreviousRestart),
          subtitle: Text(l10n.settingsPlaybackPreviousRestartDesc),
        ),
      ],
    );
    if (chosen != null) await notifier.set(chosen);
  }

  /// Off, 100 ms … 1 second.
  String _fadeLabel(AppLocalizations l10n, int ms) => switch (ms) {
    0 => l10n.settingsPlaybackOff,
    1000 => l10n.settingsPlaybackFadeSecond,
    _ => l10n.settingsPlaybackFadeMs(ms),
  };

  /// One slider over the fade lengths; letting go saves.
  Future<void> _openFade({
    required AppLocalizations l10n,
    required GlobalKey anchor,
    required String title,
    required int current,
    required Future<void> Function(int ms) save,
  }) {
    return showSliderSheet(
      context,
      anchor: anchor,
      anchorAlign: KAnchorAlign.end,
      title: Text(title),
      sliders: [
        KStopSliderSpec<int>(
          stops: fadeLengthPresets,
          value: current,
          liveLabel: (ms) => _fadeLabel(l10n, ms),
          minLabel: _fadeLabel(l10n, fadeLengthPresets.first),
          maxLabel: _fadeLabel(l10n, fadeLengthPresets.last),
          onCommitted: save,
        ),
      ],
    );
  }

  Future<void> _openListenRule(AppLocalizations l10n) {
    // Taken before the sheet opens: it may outlive this page.
    final container = ProviderScope.containerOf(context);
    final notifier = container.read(listenRuleProvider.notifier);
    return showListenRuleSheet(
      context,
      l10n: l10n,
      anchor: _listenKey,
      initial: container.read(listenRuleProvider),
      current: () => container.read(listenRuleProvider),
      save: notifier.set,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final previous = ref.watch(previousButtonProvider);
    final fadeIn = ref.watch(fadeInMsProvider);
    final fadeOut = ref.watch(fadeOutMsProvider);
    final history = ref.watch(historyEnabledProvider);
    final rule = ref.watch(listenRuleProvider);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return SettingsScaffold(
      title: l10n.settingsRootPlayback,
      parentPath: SettingsPaths.root,
      buildAll: true,
      revealable: true,
      children: [
        SetupSection(
          title: Text(l10n.settingsPlaybackBlockPlay),
          children: [
            SoonRow(
              icon: KIcons.gapless,
              title: Text(l10n.settingsPlaybackGapless),
              desc: l10n.settingsPlaybackGaplessDesc,
            ),
            SetupValueRow(
              anchorKey: _fadeInKey,
              icon: KIcons.fadeIn,
              title: Text(l10n.settingsPlaybackFadeIn),
              value: Text(_fadeLabel(l10n, fadeIn)),
              onTap: () => _openFade(
                l10n: l10n,
                anchor: _fadeInKey,
                title: l10n.settingsPlaybackFadeIn,
                current: fadeIn,
                save: ref.read(fadeInMsProvider.notifier).set,
              ),
            ),
            SetupValueRow(
              anchorKey: _fadeOutKey,
              icon: KIcons.fadeOut,
              title: Text(l10n.settingsPlaybackFadeOut),
              value: Text(_fadeLabel(l10n, fadeOut)),
              onTap: () => _openFade(
                l10n: l10n,
                anchor: _fadeOutKey,
                title: l10n.settingsPlaybackFadeOut,
                current: fadeOut,
                save: ref.read(fadeOutMsProvider.notifier).set,
              ),
            ),
            const SilenceRows(),
            SetupValueRow(
              anchorKey: _previousKey,
              icon: KIcons.previousButton,
              title: Text(l10n.settingsPlaybackPreviousButton),
              value: Text(switch (previous) {
                PreviousButtonPolicy.alwaysPrevious =>
                  l10n.settingsPlaybackPreviousAlways,
                PreviousButtonPolicy.restartAfter3s =>
                  l10n.settingsPlaybackPreviousRestart,
              }),
              onTap: () => _pickPrevious(l10n, previous),
            ),
            SoonRow(
              icon: KIcons.crossfade,
              title: Text(l10n.settingsPlaybackCrossfade),
              desc: l10n.settingsPlaybackCrossfadeDesc,
            ),
          ],
        ),
        KRevealTarget(
          id: playbackSettingsSoundSection,
          child: PlaybackAudioSection(desktop: desktop),
        ),
        SetupSection(
          title: Text(l10n.settingsPlaybackBlockHistory),
          children: [
            KSwitchRow(
              leading: const Icon(KIcons.history),
              title: Text(l10n.settingsPlaybackHistory),
              subtitle: Text(
                history
                    ? l10n.settingsPlaybackHistoryDesc
                    : '${l10n.settingsPlaybackHistoryDesc}\n'
                          '${l10n.settingsPlaybackHistoryOff}',
              ),
              switchLabel: l10n.settingsPlaybackHistory,
              value: history,
              onChanged: (v) =>
                  ref.read(historyEnabledProvider.notifier).set(v),
            ),
            KDependentRows(
              visible: history,
              child: SetupValueRow(
                anchorKey: _listenKey,
                icon: KIcons.count,
                title: Text(l10n.settingsPlaybackListenRule),
                value: Text(listenRuleValue(l10n, rule)),
                onTap: () => _openListenRule(l10n),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
