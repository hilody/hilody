import 'posix_path.dart';

/// Lower-case extensions the library scans.
const Set<String> audioExtensions = {
  'mp3', 'flac', 'm4a', 'aac', 'alac', 'ogg', 'oga', 'opus', //
  'wav', 'aif', 'aiff', 'ape', 'wv', 'dsf', 'dff',
};

/// Whether [path] ends in one of [audioExtensions] (any case).
bool isAudioPath(String path) =>
    audioExtensions.contains(fileExtensionOf(path));

const Set<String> _junkFolderNames = {
  'lost+found',
  '@eadir',
  '#recycle',
  '@recycle',
  '#snapshot',
  '__macosx',
  'system volume information',
  r'$recycle.bin',
};

/// Whether a scan never enters a folder with this [name] below a root: trash
/// bins, snapshot and old-version folders, NAS thumbnail and recycle folders,
/// and every dot-folder (which also covers the home trash under `.local`,
/// `.Trashes`, `.snapshot`, `.snapshots`, `.zfs`, `.stversions`, `.@__thumb`,
/// and `.AppleDouble`). A root that is itself a dot-folder is still scanned:
/// only names below it are tested.
bool isSkippedFolderName(String name) =>
    name.startsWith('.') || _junkFolderNames.contains(name.toLowerCase());
