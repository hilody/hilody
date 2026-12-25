import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/domain/skin_seek_style.dart';

/// Style names, the same ones the Appearance row shows.
String seekBarStyleTitle(AppLocalizations l10n, SeekBarStyle style) =>
    switch (style) {
      SeekBarStyle.bars => l10n.settingsSeekBarStyleBars,
      SeekBarStyle.dots => l10n.settingsSeekBarStyleDots,
      SeekBarStyle.line => l10n.settingsSeekBarStyleLine,
      SeekBarStyle.mirror => l10n.settingsSeekBarStyleMirror,
      SeekBarStyle.squiggle => l10n.settingsSeekBarStyleSquiggle,
      SeekBarStyle.strands => l10n.settingsSeekBarStyleStrands,
      SeekBarStyle.flat => l10n.settingsSeekBarFlat,
    };

/// The name of the kind of style [skin] is drawn on.
String seekBarSkinBaseTitle(
  AppLocalizations l10n,
  InstalledSkinSeekStyle skin,
) => skin.isScene
    ? l10n.skinsSeekBarBaseScene
    : seekBarStyleTitle(l10n, skin.base);

/// The name of the style that is drawn: a plugin's own name, else the
/// built-in one. A stored plugin that is missing or unreadable is drawn as
/// Vạch, so that is its name here (the stored value stays). Empty while the
/// installed plugins load and a plugin is stored.
String seekBarDrawnTitle(AppLocalizations l10n, DrawnSeekStyle? drawn) =>
    switch (drawn) {
      null => '',
      DrawnBuiltin(:final style) => seekBarStyleTitle(l10n, style),
      DrawnSkin(:final skin) => skin.name,
    };

String seekBarStyleCaption(AppLocalizations l10n, SeekBarStyle style) =>
    switch (style) {
      SeekBarStyle.bars => l10n.settingsSeekBarStyleBarsCaption,
      SeekBarStyle.dots => l10n.settingsSeekBarStyleDotsCaption,
      SeekBarStyle.line => l10n.settingsSeekBarStyleLineCaption,
      SeekBarStyle.mirror => l10n.settingsSeekBarStyleMirrorCaption,
      SeekBarStyle.squiggle => l10n.settingsSeekBarStyleSquiggleCaption,
      SeekBarStyle.strands => l10n.settingsSeekBarStyleStrandsCaption,
      SeekBarStyle.flat => l10n.settingsSeekBarFlatCaption,
    };

/// Full one-sentence description of a built-in style, shown under the grid on
/// the skins settings page and in the style's customise sheet.
String seekBarStyleDescription(AppLocalizations l10n, SeekBarStyle style) =>
    switch (style) {
      SeekBarStyle.bars => l10n.settingsSeekBarDescBars,
      SeekBarStyle.dots => l10n.settingsSeekBarDescDots,
      SeekBarStyle.line => l10n.settingsSeekBarDescLine,
      SeekBarStyle.mirror => l10n.settingsSeekBarDescMirror,
      SeekBarStyle.squiggle => l10n.settingsSeekBarDescSquiggle,
      SeekBarStyle.strands => l10n.settingsSeekBarDescStrands,
      SeekBarStyle.flat => l10n.settingsSeekBarDescFlat,
    };
