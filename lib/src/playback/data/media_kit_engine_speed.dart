part of 'media_kit_engine.dart';

/// [path] without a `file://` prefix or percent escapes, to compare what mpv
/// reports with what it was given.
String _plainPath(String path) {
  final raw = path.startsWith('file://') ? path.substring(7) : path;
  try {
    return Uri.decodeComponent(raw);
  } on ArgumentError {
    return raw;
  } on FormatException {
    return raw;
  }
}

/// The command chain can be busy opening the file when its hook runs. Keep
/// these two entries up to date at the call, before queuing any mpv work.
class _FileSpeeds {
  final _wanted = <EngineToken, double>{};
  EngineMedia? _current;
  EngineMedia? _next;

  void clear() {
    _current = _next = null;
    _wanted.clear();
  }

  double _initial(EngineMedia media, PendingOpen? pending) {
    final adopting = media.remote && pending?.url == canonicalUrl(media.uri);
    final inherited = adopting ? _wanted[pending?.token] : null;
    return PlaybackSpeed.snap(media.speed ?? inherited ?? 1);
  }

  void load(EngineMedia current, EngineMedia? next, PendingOpen? pending) {
    final speed = _initial(current, pending);
    final after = next == null ? null : _initial(next, pending);
    clear();
    _current = current;
    _wanted[current.token] = speed;
    _next = next;
    if (next != null) _wanted[next.token] = after!;
  }

  void replaceNext(EngineMedia? next, PendingOpen? pending) {
    final speed = next == null ? null : _initial(next, pending);
    _wanted.remove(_next?.token);
    _next = next;
    if (next != null) _wanted[next.token] = speed!;
  }

  void promote(EngineToken token) {
    if (_next?.token != token) return;
    _wanted.remove(_current?.token);
    _current = _next;
    _next = null;
  }

  void update(double speed, double? next) {
    if (_current case final media?) _wanted[media.token] = speed;
    if (next != null && _next != null) {
      _wanted[_next!.token] = PlaybackSpeed.snap(next);
    }
  }

  EngineToken? _localToken(String path) {
    final files = [
      _current,
      _next,
    ].whereType<EngineMedia>().where((m) => !m.remote);
    // Prefer an exact match: a literal "%20" can be part of a filename.
    for (final file in files) {
      if (path == file.path || path == file.uri) return file.token;
    }
    final plain = _plainPath(path);
    for (final file in files) {
      if (plain == _plainPath(file.path)) return file.token;
    }
    return null;
  }

  /// Speed is best effort, independent of the remote pins. No commands or
  /// waits for the engine chain inside media_kit's event handler.
  Future<void> apply(
    MpvProperties mpv,
    String? path,
    EngineToken? remote,
  ) async {
    const key = 'file-local-options/speed';
    try {
      final token = remote ?? _localToken(path!);
      final speed = _wanted[token];
      if (speed == null) return;
      await mpv.set(key, '$speed');
      if (await mpv.tryDouble(key) != speed) {
        _log.warning('file speed did not stick');
      }
    } on Object catch (e) {
      _log.warning('file speed failed: ${e.runtimeType}');
    }
  }
}
