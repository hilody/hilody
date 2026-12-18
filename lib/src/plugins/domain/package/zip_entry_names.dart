import 'package:archive/archive.dart';

import 'package_problem.dart';

final _driveLetter = RegExp(r'^[A-Za-z]:');

/// Throws `UnsafeEntry` when [name] could escape the package folder if some
/// code ever joined it to a path. Names are checked even for entries that
/// are ignored.
void checkEntryName(String name) {
  final bad = PackageProblemError(UnsafeEntry(name));
  if (name.isEmpty) throw bad;
  if (name.contains('\u0000') || name.contains(r'\')) throw bad;
  if (name.startsWith('/') || _driveLetter.hasMatch(name)) throw bad;
  if (name.split('/').contains('..')) throw bad;
}

/// Throws `UnsafeEntry` for a symlink entry: Unix file type bits (the high
/// 16 bits of the external attributes) equal to the symlink type. Checked on
/// every entry whatever the host system byte says.
void checkNotSymlink(ZipFileHeader header) {
  final fileType = (header.externalFileAttributes >> 16) & 0xf000;
  if (fileType == 0xa000) {
    throw PackageProblemError(UnsafeEntry(header.filename));
  }
}

/// Throws `UnsafeEntry` when two entries have the same name, ignoring case
/// and a trailing slash. Ignored entries count too.
void checkNoDuplicateNames(Iterable<String> names) {
  final seen = <String>{};
  for (final name in names) {
    final key = (name.endsWith('/') ? name.substring(0, name.length - 1) : name)
        .toLowerCase();
    if (!seen.add(key)) throw PackageProblemError(UnsafeEntry(name));
  }
}

/// The single top-level folder to strip, or null. Zipping a folder instead
/// of its contents is the common mistake: [manifestName] is then not at the
/// root but at `<dir>/<manifestName>`, and every entry sits under `<dir>/`.
///
/// Finder metadata (`__MACOSX/` entries, `.DS_Store` files) is left out of
/// the test; [isFinderMetadata] says which entries those are.
String? topFolder(List<String> names, {String manifestName = 'plugin.json'}) {
  if (names.contains(manifestName)) return null;
  final suffix = '/$manifestName';
  for (final name in names) {
    if (!name.endsWith(suffix)) continue;
    final dir = name.substring(0, name.length - suffix.length);
    if (dir.isEmpty || dir.contains('/')) continue;
    if (names.every((n) => isFinderMetadata(n) || n.startsWith('$dir/'))) {
      return dir;
    }
  }
  return null;
}

/// True for the entries macOS Finder adds when it zips a folder: anything
/// under `__MACOSX/` and files named `.DS_Store`. They are never read.
bool isFinderMetadata(String name) =>
    name.startsWith('__MACOSX/') ||
    name == '.DS_Store' ||
    name.endsWith('/.DS_Store');
