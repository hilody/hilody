import 'package:material_ui/material_ui.dart';

import '../../../foundation/format/duration_clock.dart';
import '../../../foundation/format/time_of_day_text.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/online/lookup_outcome.dart';
import '../../domain/online/lyrics_candidate.dart';
import '../../domain/online/online_lyrics_ref.dart';
import 'online_row_info.dart';

/// "Đồng bộ" / "Thường".
String onlineKindLabel(AppLocalizations l10n, {required bool synced}) =>
    synced ? l10n.lyricsKindSynced : l10n.lyricsKindPlain;

/// The kind of a search result whose lyrics are known: "Đồng bộ", "Thường" or
/// "Nhạc không lời".
String onlineBodyKindLabel(AppLocalizations l10n, LyricsBody body) =>
    body.instrumental && !body.hasLyrics
    ? l10n.lyricsOnlineInstrumental
    : onlineKindLabel(l10n, synced: body.syncedLrc != null);

/// "NetEase · Đồng bộ": the short name of online lyrics (tooltip, song menu).
/// An instrumental result has no kind to name. [nameOnly] gives the plugin's
/// name alone ("ZingMP3"): the song menu for the playing source's lyrics,
/// where the kind is not worth a line.
String onlineSourceLabel(
  AppLocalizations l10n, {
  required String plugin,
  required bool synced,
  bool instrumental = false,
  bool nameOnly = false,
}) => instrumental
    ? l10n.lyricsInstrumentalTitle
    : nameOnly
    ? plugin
    : l10n.lyricsOnlineLabel(plugin, onlineKindLabel(l10n, synced: synced));

/// The detail line of the "Bản trực tuyến" row: "NetEase · Đồng bộ · 4:12 ·
/// tự tìm" (a kept copy has no suffix), or "ZingMP3 · plugin đã gỡ · Đồng bộ · 4:12" when
/// the plugin is gone.
String onlineRowSubtitle(
  AppLocalizations l10n,
  OnlineRowInfo info, {
  required bool removed,
}) {
  final parts = <String>[
    info.providerName,
    if (removed) l10n.lyricsOnlineRemoved,
    info.instrumental
        ? l10n.lyricsOnlineInstrumental
        : onlineKindLabel(l10n, synced: info.synced),
    if (info.duration != null) formatClock(info.duration!),
    if (info.how == OnlineHow.auto) l10n.lyricsOnlineAuto,
  ];
  return parts.join(' · ');
}

/// The failure reason of the lyrics area: "Lỗi mạng khi tìm ở 2 nguồn đang
/// bật", "Các nguồn cần cấu hình", "Nguồn lời không trả lời".
String failReasonLong(
  AppLocalizations l10n,
  LookupFailReason reason,
  int asked,
) => switch (reason) {
  LookupFailReason.network => l10n.lyricsFailNetwork(asked),
  LookupFailReason.needsConfig => l10n.lyricsFailNeedsConfig,
  LookupFailReason.noAnswer => l10n.lyricsFailNoAnswer,
};

/// The short reason of the "Lời cho bài này" status line: "lỗi mạng".
String failReasonShort(AppLocalizations l10n, LookupFailReason reason) =>
    switch (reason) {
      LookupFailReason.network => l10n.lyricsFailShortNetwork,
      LookupFailReason.needsConfig => l10n.lyricsFailShortNeedsConfig,
      LookupFailReason.noAnswer => l10n.lyricsFailShortNoAnswer,
    };

/// A missing response is already explained by the title.
String? failedAreaMessage(
  BuildContext context,
  LookupFailReason reason,
  int asked,
  DateTime? retryAt,
) {
  final l10n = AppLocalizations.of(context);
  if (reason == LookupFailReason.noAnswer) {
    return retryAt == null
        ? null
        : l10n.lyricsFailedRetryAt(timeOfDayText(retryAt));
  }
  final why = failReasonLong(l10n, reason, asked);
  return retryAt == null
      ? l10n.lyricsFailedMessage(why)
      : l10n.lyricsFailedMessageRetry(why, timeOfDayText(retryAt));
}
