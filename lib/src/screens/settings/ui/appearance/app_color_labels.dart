import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../platform/domain/system_accent.dart';

/// What the wallpaper card says: why it is off, or where its colour is from.
String? appWallpaperCaption(
  AppLocalizations l10n,
  SystemAccentState accent, {
  required bool hasColour,
}) {
  if (accent case SystemAccentUnavailable(:final reason)) {
    return switch (reason) {
      SystemAccentUnavailableReason.needsAndroid12 =>
        l10n.settingsAppearanceColorWallpaperNeedsAndroid12,
      SystemAccentUnavailableReason.unsupported =>
        l10n.settingsAppearanceColorWallpaperUnsupported,
    };
  }
  // No answer and no stored colour: nothing true to say yet.
  if (!hasColour) return null;
  return defaultTargetPlatform == TargetPlatform.android
      ? l10n.settingsAppearanceColorWallpaperAndroid
      : l10n.settingsAppearanceColorWallpaperAccent;
}

/// The words of the colour source picker.
KColorSourceLabels appColourSourceLabels(AppLocalizations l10n) =>
    KColorSourceLabels(
      title: l10n.settingsAppearanceColor,
      caption: l10n.settingsAppearanceColorDesc,
      sourceGroup: l10n.settingsAppearanceColorSourceGroup,
      image: l10n.settingsAppearanceColorImage,
      custom: l10n.settingsAppearanceColorCustom,
      imageGroup: l10n.settingsAppearanceColorImageGroup,
      cover: l10n.settingsAppearanceColorCover,
      wallpaper: l10n.settingsAppearanceColorWallpaper,
      imageNote: l10n.settingsAppearanceColorImageNote,
      light: l10n.settingsAppearanceColorLight,
      dark: l10n.settingsAppearanceColorDark,
      followsLight: l10n.settingsAppearanceColorFollowsLight,
      separateDark: l10n.settingsAppearanceColorSeparateDark,
      customNote: l10n.settingsAppearanceColorToneNote,
    );
