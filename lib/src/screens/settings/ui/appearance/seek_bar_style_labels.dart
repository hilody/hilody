import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_resolver.dart';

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

/// The name of the style that is drawn: a plugin's own name, else the
/// built-in one. A stored plugin that is missing or unreadable is drawn as
/// Vạch, so that is its name here (the stored value stays). Empty while the
/// installed plugins load and a plugin is stored.
String seekBarDrawnTitle(AppLocalizations l10n, DrawnSeekStyle? drawn) =>
    switch (drawn) {
      null => '',
      DrawnBuiltin(:final style) => seekBarStyleTitle(l10n, style),
      DrawnPlugin(:final plugin) => plugin.name,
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
