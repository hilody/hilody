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
