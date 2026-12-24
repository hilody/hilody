import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/now_playing_cover.dart';

String nowPlayingCoverName(AppLocalizations l10n, NowPlayingCoverKind kind) =>
    switch (kind) {
      NowPlayingCoverKind.square => l10n.settingsCoverSquare,
      NowPlayingCoverKind.bleed => l10n.settingsCoverBleed,
      NowPlayingCoverKind.arc => l10n.settingsCoverArc,
      NowPlayingCoverKind.disc => l10n.settingsCoverDisc,
      NowPlayingCoverKind.turntable => l10n.settingsCoverTurntable,
    };
