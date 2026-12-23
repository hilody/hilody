import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../foundation/format/time_of_day_text.dart';
import '../../../l10n/gen/app_localizations.dart';
import '../domain/lyrics_status.dart';
import '../domain/online/lookup_outcome.dart';
import 'lyrics_searching_view.dart';
import 'now_playing_lyric_state.dart';
import 'online/online_labels.dart';

/// The longer sentence under the title of a state without lyrics; empty for a
/// state that has none.
String? lyricStateMessage(
  BuildContext context,
  TrackLyrics lyrics, {
  bool desktop = false,
}) {
  final l10n = AppLocalizations.of(context);
  return switch (lyrics) {
    LyricsLoading() || LyricsShown() => '',
    LyricsSearching(:final sourceCount) => l10n.lyricsSearchingMessage(
      sourceCount,
    ),
    LyricsNone(reason: LyricsNoneReason.autoOff) =>
      l10n.lyricsNoneAutoOffMessage,
    LyricsNone() || LyricsUnavailable() => l10n.lyricsNoneMessage,
    // `asked == 0` means every installed plugin is off: with none installed
    // the resolution answers `LyricsNoSource` first, so `(0, 0)` never
    // reaches here (`online_resolution.dart`: `sources.isEmpty`).
    LyricsNotFound(:final asked, :final off) => switch ((asked, off)) {
      (0, _) => l10n.lyricsNotFoundAllOff,
      (_, 0) => l10n.lyricsNotFoundAsked(asked),
      _ => '${l10n.lyricsNotFoundAsked(asked)} ${l10n.lyricsNotFoundOff(off)}',
    },
    LyricsNoSource(:final missedAt) =>
      missedAt == null
          ? l10n.lyricsNoSourceMessage
          : l10n.lyricsNoSourceMissedMessage(missedAt),
    LyricsInstrumental() => l10n.lyricsInstrumentalMessage,
    LyricsLookupFailed(:final reason, :final asked, :final retryAt) =>
      failedAreaMessage(context, reason, asked, retryAt),
    LyricsLookupPaused(:final until) => l10n.lyricsPausedMessage(
      timeOfDayText(until),
    ),
    LyricsOff() =>
      desktop ? l10n.lyricsOffMessageDesktop : l10n.lyricsOffMessageMobile,
  };
}

/// The lyrics area of a track that shows no lyrics: an icon (a spinner while
/// searching), a title ([lyricStateTitle], the words of Now Playing), an optional
/// sentence and, where there is something to do, a button. [lyrics] is the
/// track's state; [desktop] picks the sentence of the desktop tab
/// (right-click) or of the mobile screen for "off".
///
/// A button shows only when the owner gives its callback: [onOpenChoice]
/// ("Lời cho bài này", off state), [onFindOnline] ("Tìm lời trực tuyến…",
/// "Tìm thủ công…"), [onOpenSettings] ("Mở cài đặt") and [onAddSource]
/// ("Thêm nguồn lời trực tuyến"). Loading
/// stays blank; lyrics to show are not this widget's business.
class LyricsStateView extends StatelessWidget {
  const LyricsStateView({
    super.key,
    required this.lyrics,
    required this.desktop,
    this.onOpenChoice,
    this.onFindOnline,
    this.onOpenSettings,
    this.onAddSource,
  });

  final TrackLyrics lyrics;
  final bool desktop;
  final VoidCallback? onOpenChoice;
  final VoidCallback? onFindOnline;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onAddSource;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final title = lyricStateTitle(l10n, lyrics);
    final message = lyricStateMessage(context, lyrics, desktop: desktop);
    return switch (lyrics) {
      LyricsLoading() || LyricsShown() => const SizedBox.expand(),
      LyricsSearching() => LyricsSearchingView(title: title, message: message!),
      // The file has none and the automatic search is off: a manual search.
      LyricsNone(reason: LyricsNoneReason.autoOff) => KEmpty(
        icon: KIcons.lyrics,
        title: title,
        message: message,
        action: _button(
          onFindOnline,
          l10n.lyricsFindManually,
          icon: KIcons.online,
        ),
      ),
      // A song without enough tags to search by, or not the playing one, and
      // a track without a file: nothing to offer.
      LyricsNone() || LyricsUnavailable() => KEmpty(
        icon: KIcons.lyrics,
        title: title,
        message: message,
      ),
      LyricsNotFound() => KEmpty(
        icon: KIcons.search,
        title: title,
        message: message,
        action: _button(
          onFindOnline,
          l10n.lyricsFindOnline,
          icon: KIcons.online,
        ),
      ),
      // The playing source answered "no lyrics" and there is no lyrics
      // plugin to ask next: say who missed, and offer to install one.
      LyricsNoSource(:final missedAt) => KEmpty(
        icon: KIcons.lyrics,
        title: title,
        message: message,
        action: _button(
          onAddSource,
          missedAt == null
              ? l10n.lyricsAddSource
              : l10n.lyricsInstallLyricsPlugin,
          icon: KIcons.extension,
        ),
      ),
      LyricsInstrumental() => KEmpty(
        icon: KIcons.songs,
        title: title,
        message: message,
        action: onFindOnline == null
            ? null
            : KErrorAction(
                label: l10n.lyricsInstrumentalFindOnline,
                onPressed: onFindOnline,
              ),
      ),
      // The glyph names the error; KIcons has no error / clock names of its
      // own for these two states yet (`offline` is the error circle,
      // `comingSoon` the clock).
      LyricsLookupFailed(:final reason) => KEmpty(
        icon: KIcons.offline,
        title: title,
        message: message,
        action: reason == LookupFailReason.needsConfig
            ? _button(
                onOpenSettings,
                l10n.lyricsStateOpenSettings,
                icon: KIcons.settings,
              )
            : _button(onFindOnline, l10n.lyricsFindOnline, icon: KIcons.online),
      ),
      LyricsLookupPaused() => KEmpty(
        icon: KIcons.comingSoon,
        title: title,
        message: message,
        action: _button(
          onFindOnline,
          l10n.lyricsFindOnline,
          icon: KIcons.online,
        ),
      ),
      LyricsOff() => KEmpty(
        icon: KIcons.lyricsOff,
        title: title,
        message: message,
        action: onOpenChoice == null
            ? null
            : KErrorAction(
                label: l10n.lyricsOffOpenChoice,
                onPressed: onOpenChoice,
              ),
      ),
    };
  }

  /// The tonal button with an icon, or nothing without a callback.
  Widget? _button(VoidCallback? onPressed, String label, {IconData? icon}) =>
      onPressed == null
      ? null
      : KErrorAction(label: label, icon: icon, onPressed: onPressed);
}
