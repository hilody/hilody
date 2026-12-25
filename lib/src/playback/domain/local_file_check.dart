/// Why the file of a song may have failed to open.
enum LocalFileState { found, missing, noPermission }

typedef LocalFileCheck = Future<LocalFileState> Function(String path);
