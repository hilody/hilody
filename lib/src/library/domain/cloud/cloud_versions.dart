/// Version of the cloud tag pass written to `tracks.tags_version`. Kept
/// separate from local `tagsPassVersion` so a local tag pass bump does not
/// trigger a full remote re-read across cloud sources.
const cloudTagsVersion = 5;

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
/// The next bump of [cloudCoverVersion] must skip it.
const cloudThumbnailAsked = cloudCoverVersion + 1;
