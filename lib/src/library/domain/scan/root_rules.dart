import '../../../foundation/path/posix_path.dart';

/// Result of [checkNewRoot].
sealed class RootCheck {
  const RootCheck();
}

final class RootOk extends RootCheck {
  const RootOk();
}

/// The candidate is `/` (or empty): it would walk the whole system.
final class RootTooBroad extends RootCheck {
  const RootTooBroad();
}

/// The candidate is the same as, or inside, [root]; [root] already covers it.
final class RootInsideExisting extends RootCheck {
  const RootInsideExisting(this.root);
  final String root;
}

/// The candidate contains [root]; adding it would list [root] twice.
final class RootContainsExisting extends RootCheck {
  const RootContainsExisting(this.root);
  final String root;
}

/// Whether the absolute path [candidate] may become a music folder next to
/// [existingRoots]. Paths must already be canonical (links resolved); a
/// trailing slash is ignored.
RootCheck checkNewRoot(String candidate, Iterable<String> existingRoots) {
  final path = normalizeRootPath(candidate.trim());
  if (path.isEmpty || path == '/') return const RootTooBroad();
  for (final existing in existingRoots) {
    final root = normalizeRootPath(existing);
    if (isPathInside(path, root)) return RootInsideExisting(existing);
  }
  for (final existing in existingRoots) {
    final root = normalizeRootPath(existing);
    if (isPathInside(root, path)) return RootContainsExisting(existing);
  }
  return const RootOk();
}
