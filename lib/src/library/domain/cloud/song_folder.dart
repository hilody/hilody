import '../../../foundation/path/posix_path.dart';

/// Where the song at [locator] sits: its folder, and the path the folder tree
/// is built from. With [directly] (`CloudSourceTraits.songsDirectlyInFolder`)
/// the folder is the first part, and the parts between it and the file name
/// are ids of the source.
({String folder, String path}) songFolderOf(
  String locator, {
  required bool directly,
}) {
  if (!directly || !locator.contains('/')) {
    return (folder: folderKeyOf(locator), path: locator);
  }
  final folder = firstPartOf(locator);
  return (folder: folder, path: '$folder/${_fileName(locator)}');
}

/// The part before the first `/`, all of [path] without one.
String firstPartOf(String path) {
  final slash = path.indexOf('/');
  return slash < 0 ? path : path.substring(0, slash);
}

/// The path shown for a song of a source with `songsDirectlyInFolder`: the
/// folder by [folderName], only the file name while the folder has no name.
String songPathText(String locator, String? folderName) => folderName == null
    ? _fileName(locator)
    : '$folderName/${_fileName(locator)}';

String _fileName(String path) => path.substring(path.lastIndexOf('/') + 1);
