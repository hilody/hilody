/// Whether the file of a song that failed to open is still there.
enum LocalFileState { found, missing }

typedef LocalFileCheck = Future<LocalFileState> Function(String path);
