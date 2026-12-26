import 'package:hilody/src/playback/data/mpv_options.dart';

/// An mpv that keeps a playlist like the real one does, as far as the engine
/// reads it; a test sets where it stands.
class ScriptedMpv implements MpvConsole {
  final commands = <List<String>>[];
  final props = <String, String>{'keep-open': 'yes'};
  final ids = <int>[];
  int playingPos = -1;
  bool idle = true;
  bool eofReached = false;
  double? durationSeconds = 180.0;

  /// Where `time-pos` stands at the end; null is unreadable.
  double? endSeconds;

  bool dropAppends = false;
  bool unreadableAppendId = false;
  bool goIdleOnAppend = false;
  bool advanceOnAppend = false;
  bool eofOnAppend = false;

  int _nextId = 10;

  @override
  Future<void> command(List<String> args) async {
    commands.add(args);
    switch (args) {
      case ['loadfile', _, 'replace']:
        ids
          ..clear()
          ..add(_nextId++);
        playingPos = 0;
        idle = false;
        eofReached = false;
      case ['loadfile', _, 'append']:
        if (goIdleOnAppend) {
          ids.add(_nextId++);
          playingPos = -1;
          idle = true;
          return;
        }
        if (dropAppends) return;
        ids.add(_nextId++);
        if (eofOnAppend) eofReached = true;
        if (advanceOnAppend && playingPos >= 0) {
          playingPos++;
          eofReached = false;
        }
      case ['playlist-remove', final idxStr]:
        final idx = int.parse(idxStr);
        ids.removeAt(idx);
        if (idx < playingPos) playingPos--;
      case ['playlist-clear']:
        ids.clear();
        playingPos = -1;
      case ['playlist-next']:
        if (playingPos + 1 < ids.length) {
          playingPos++;
          eofReached = false;
        }
      case ['stop']:
        ids.clear();
        playingPos = -1;
        idle = true;
        eofReached = false;
    }
  }

  @override
  Future<String> get(String name) async {
    switch (name) {
      case 'playlist-playing-pos':
        return '$playingPos';
      case 'playlist-count':
        return '${ids.length}';
      case 'idle-active':
        return idle ? 'yes' : 'no';
      case 'eof-reached':
        return eofReached ? 'yes' : 'no';
      case 'time-pos':
        final t = endSeconds;
        if (t == null) throw StateError('time-pos unavailable');
        return '$t';
      case 'duration':
        final d = durationSeconds;
        if (d == null) throw StateError('duration unavailable');
        return '$d';
    }
    final m = RegExp(r'^playlist/(\d+)/id$').firstMatch(name);
    if (m != null) {
      final i = int.parse(m.group(1)!);
      if (unreadableAppendId && i > playingPos) {
        throw StateError('unreadable id at $i');
      }
      if (i < 0 || i >= ids.length) throw StateError('index out of range: $i');
      return '${ids[i]}';
    }
    final v = props[name];
    if (v == null) throw StateError('property unavailable: $name');
    return v;
  }

  @override
  Future<void> set(String name, String value) async {
    props[name] = value;
  }
}
