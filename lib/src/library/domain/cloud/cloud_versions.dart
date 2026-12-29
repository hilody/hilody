/// Version of the cloud tag pass written to `tracks.tags_version`. Kept
/// separate from local `tagsPassVersion` so a local tag pass bump does not
/// trigger a full remote re-read across cloud sources.
///
/// 6: an MP3 without a Xing/VBRI header is read with its last frame; before,
/// its length came from the fetched head. Only the rows that show it are read
/// again (see [cloudTagsStale]).
const cloudTagsVersion = 6;

/// Whether the tags of a row have to be read again. A version 5 row is current
/// unless it is an MP3 whose overall bitrate no MP3 can have (size over a too
/// short length). One huge cover may match too: that file is read once more.
bool cloudTagsStale(int tagsVersion, int? bitrate, String locator) =>
    tagsVersion < 5 ||
    (tagsVersion == 5 &&
        (bitrate ?? 0) > 640 &&
        locator.toLowerCase().endsWith('.mp3'));

/// [cloudTagsStale] over the columns of `tracks`.
const cloudTagsStaleSql =
    "(tags_version<5 OR (tags_version=5 AND ifnull(bitrate,0)>640 "
    "AND lower(locator) LIKE '%.mp3'))";

/// Version of the cloud cover pass written to `tracks.cover_scan_version`.
///
/// 1: initial WebDAV folder cover pass.
/// 2: embedded art precedes sidecars, unfetched gaps are never extracted, and
/// compilation folders resolve distinct per-track embedded covers; bumping
/// forces rows extracted by older builds to re-extract once.
const cloudCoverVersion = 2;

/// `cover_scan_version` of a row whose source was asked for its small picture
/// (`ThumbnailProvider`) and whose file has had no cover pass yet. Below
/// [cloudCoverVersion], so the pass still runs and a picture in the file wins.
const cloudThumbnailBeforePass = -1;

/// The same after the cover pass: not asked again for this version of the file.
const cloudThumbnailAsked = cloudCoverVersion + 1;

/// The cover pass is done, and the picture inside the file waits until the song
/// is played: the row holds the source's small one, or none yet. The next bump
/// of [cloudCoverVersion] must skip this and [cloudThumbnailAsked].
const cloudCoverDeferred = cloudCoverVersion + 2;
