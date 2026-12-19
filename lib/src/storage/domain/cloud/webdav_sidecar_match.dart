import '../../../foundation/path/posix_path.dart';
import 'remote_entry.dart';

/// Maximum size for a WebDAV sidecar cover image (32 MiB).
const maxWebDavSidecarCoverBytes = 32 * 1024 * 1024;

/// Matches a WebDAV sidecar cover for [stem] (lowercased audio filename stem)
/// from [siblings] (lowercased sibling filename -> [RemoteEntry]), enforcing
/// [maxBytes]. Shared by Depth-1 folder browse and WebDAV library scans so both
/// paths produce identical `cover_src` values.
RemoteEntry? matchWebDavSidecarCover(
  Map<String, RemoteEntry> siblings,
  String stem, {
  int maxBytes = maxWebDavSidecarCoverBytes,
}) {
  for (final name in [stem, 'cover', 'folder', 'front']) {
    for (final ext in const ['jpg', 'jpeg', 'png']) {
      final entry = siblings['$name.$ext'];
      if (entry != null && (entry.size ?? 0) <= maxBytes) {
        return entry;
      }
    }
  }
  return null;
}

/// Derives the sibling `<stem>.lrc` locator for a WebDAV audio [locator], or
/// `null` when [locator] has no filename stem.
String? derivedWebDavLrcLocator(String locator) {
  final stem = fileStemOf(locator);
  if (stem.isEmpty) return null;
  final folder = folderKeyOf(locator);
  return folder.isEmpty ? '$stem.lrc' : '$folder/$stem.lrc';
}
