import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/replay_gain.dart';

/// The words for a ReplayGain mode ("Theo album"), shared by the sound sheet
/// and Settings › Playback.
String replayGainModeLabel(AppLocalizations l10n, ReplayGainMode mode) =>
    switch (mode) {
      ReplayGainMode.off => l10n.settingsPlaybackOff,
      ReplayGainMode.track => l10n.settingsPlaybackReplayGainTrack,
      ReplayGainMode.album => l10n.settingsPlaybackReplayGainAlbum,
      ReplayGainMode.auto => l10n.settingsPlaybackReplayGainAuto,
    };
