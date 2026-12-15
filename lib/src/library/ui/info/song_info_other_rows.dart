import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/info/song_details.dart';
import 'song_info_formats.dart';
import 'song_info_row_helpers.dart';
import 'song_info_spec.dart';
import '../../../foundation/format/duration_clock.dart';

/// Rows of the Audio, File and Yours groups.
List<InfoRowSpec> audioRows(AppLocalizations l10n, SongDetails d) {
  final locale = l10n.localeName;
  final duration = d.durationMs;
  final bitrate = d.bitrate;
  final rate = d.sampleRate;
  final depth = d.bitDepth;
  final channels = d.channels;
  final online = d.remote != null;
  return [
    textRow(
      InfoRowId.duration,
      l10n.libraryInfoDuration,
      duration == null ? null : formatClock(Duration(milliseconds: duration)),
    ),
    textRow(InfoRowId.format, l10n.libraryInfoFormat, d.format),
    if (codecDiffersFromFormat(d.codec, d.format))
      textRow(InfoRowId.codec, l10n.libraryInfoCodec, d.codec),
    textRow(
      InfoRowId.bitrate,
      l10n.libraryInfoBitrate,
      bitrate == null ? null : l10n.libraryInfoBitrateAverage(bitrate),
    ),
    textRow(
      InfoRowId.sampleRate,
      l10n.libraryInfoSampleRate,
      rate == null
          ? null
          : l10n.libraryInfoSampleRateValue(formatKhz(rate, locale)),
    ),
    // A stream has no bit depth and no ReplayGain: no row, empty or not.
    if (!online)
      textRow(
        InfoRowId.bitDepth,
        l10n.libraryInfoBitDepth,
        depth == null ? null : l10n.libraryInfoBitDepthValue(depth),
      ),
    textRow(
      InfoRowId.channels,
      l10n.libraryInfoChannels,
      channels == null || channels <= 0 ? null : channelsText(l10n, channels),
    ),
    if (!online)
      InfoRowSpec(InfoRowId.replayGain, l10n.libraryInfoReplayGain, soon: true),
  ];
}

List<InfoRowSpec> fileRows(
  AppLocalizations l10n,
  SongDetails d,
  bool canReveal,
  bool desktop,
) {
  final locale = l10n.localeName;
  final path = infoText(d.path);
  final gone = d.status == SongFileStatus.missing;
  final source = infoText(d.sourceName);
  final root = infoText(d.sourceRoot);
  final size = d.sizeBytes;
  final mtime = d.mtimeMs;
  if (d.cloudKind case final kind?) {
    final dav = kind == 'webdav';
    final origin = [?source, dav ? 'WebDAV' : 'Subsonic'].join(' · ');
    return [
      textRow(
        InfoRowId.plugin,
        l10n.libraryInfoGroupSource,
        origin,
        copy: origin,
      ),
      if (dav)
        InfoRowSpec(
          InfoRowId.path,
          l10n.libraryInfoPath,
          kind: d.folder == null ? InfoRowKind.text : InfoRowKind.path,
          value: path,
          copyText: path,
          empty: path == null,
          missing: gone,
        )
      else
        textRow(
          InfoRowId.locator,
          l10n.cloudTrackId,
          d.cloudSongId,
          copy: d.cloudSongId,
        ),
      textRow(
        InfoRowId.size,
        l10n.libraryInfoSize,
        size == null ? null : formatBytes(size, locale),
      ),
      if (dav)
        textRow(
          InfoRowId.modified,
          l10n.libraryInfoModified,
          mtime == null ? null : formatInfoDate(mtime, locale),
        ),
      textRow(
        InfoRowId.added,
        l10n.libraryInfoAdded,
        formatInfoDate(d.addedAt, locale),
      ),
    ];
  }
  // An online song has no file: only the time it was added is known.
  if (d.status == SongFileStatus.remote) {
    return [
      textRow(
        InfoRowId.added,
        l10n.libraryInfoAdded,
        formatInfoDate(d.addedAt, locale),
      ),
    ];
  }
  return [
    InfoRowSpec(
      InfoRowId.path,
      l10n.libraryInfoPath,
      kind: InfoRowKind.path,
      value: path,
      empty: path == null,
      missing: gone && path != null,
      canGoFolder: true,
      canReveal: canReveal && path != null,
    ),
    textRow(
      InfoRowId.musicFolder,
      l10n.libraryInfoMusicFolder,
      desktop ? (root ?? source) : source,
    ),
    textRow(
      InfoRowId.size,
      l10n.libraryInfoSize,
      size == null ? null : formatBytes(size, locale),
    ),
    textRow(
      InfoRowId.modified,
      l10n.libraryInfoModified,
      mtime == null ? null : formatInfoDate(mtime, locale),
    ),
    textRow(
      InfoRowId.added,
      l10n.libraryInfoAdded,
      formatInfoDate(d.addedAt, locale),
    ),
  ];
}

List<InfoRowSpec> yourRows(AppLocalizations l10n, SongDetails d) {
  final locale = l10n.localeName;
  final first = d.firstPlayedAt;
  final last = d.lastPlayedAt;
  return [
    InfoRowSpec(
      InfoRowId.favorite,
      l10n.libraryInfoFavorite,
      kind: InfoRowKind.favorite,
    ),
    InfoRowSpec(InfoRowId.rating, l10n.libraryInfoRating, soon: true),
    textRow(
      InfoRowId.plays,
      l10n.libraryInfoPlayCount,
      l10n.libraryInfoTimes(d.playCount),
    ),
    textRow(
      InfoRowId.skips,
      l10n.libraryInfoSkips,
      l10n.libraryInfoTimes(d.skipCount),
    ),
    first == null
        ? InfoRowSpec(
            InfoRowId.firstPlayed,
            l10n.libraryInfoFirstPlayed,
            value: l10n.libraryInfoNeverPlayed,
            muted: true,
          )
        : textRow(
            InfoRowId.firstPlayed,
            l10n.libraryInfoFirstPlayed,
            formatInfoDate(first, locale),
          ),
    textRow(
      InfoRowId.lastPlayed,
      l10n.libraryInfoLastPlayed,
      last == null ? null : formatInfoDate(last, locale),
    ),
  ];
}
