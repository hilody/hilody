/// [path] without trailing slashes; `/` stays `/`, an empty path stays empty.
// reuse-ok: path-helper: the shared path helper definition
String normalizeRootPath(String path) {
  var end = path.length;
  while (end > 1 && path[end - 1] == '/') {
    end--;
  }
  return path.substring(0, end);
}

/// Whether [path] is [root] or below it, on whole path segments (`/sd2/a` is
/// not inside `/sd`).
///
/// Text only: no file system access and no `..`, `.` or `//` resolution, so
/// `isPathInside('/music/../etc/x', '/music')` is `true`. Both arguments must
/// already be canonical (links resolved) and normalised by the caller. This is
/// not a security boundary.
///
/// A [root] ending in `/` matches its children (`/a/b` is inside `/a/`) but
/// not itself (`/a` is not inside `/a/`); pass `normalizeRootPath(root)` when
/// that matters. Root `/` and root `''` both contain every absolute path.
// reuse-ok: path-helper: the shared path helper definition
bool isPathInside(String path, String root) {
  final prefix = root.endsWith('/') ? root : '$root/';
  return path == root || path.startsWith(prefix);
}

/// The folder key of [locator]: everything before the last `/`, `''` for a
/// file at the root.
// reuse-ok: path-helper: the shared path helper definition
String folderKeyOf(String locator) {
  final slash = locator.lastIndexOf('/');
  return slash < 0 ? '' : locator.substring(0, slash);
}

/// Lower-case extension of the last segment of [path], without the dot; `''`
/// when that segment has no `.`. A name that is only an extension (`.flac`)
/// gives `flac`; `song.` and `song.mp3/` give `''`.
// reuse-ok: path-helper: the shared path helper definition
String fileExtensionOf(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// The last segment of [path] without its last extension. A name whose only
/// `.` is its first character stays whole (`.hidden`).
// reuse-ok: path-helper: the shared path helper definition
String fileStemOf(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? name : name.substring(0, dot);
}
