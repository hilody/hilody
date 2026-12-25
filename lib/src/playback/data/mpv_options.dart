import 'package:logging/logging.dart';

final _log = Logger('mpv');

/// Options set before the first open. The queue lives in Dart; mpv only holds
/// the current and the next entry.
const Map<String, String> mpvOptions = {
  // The .lrc next to a song must not load as subtitles.
  'sub-auto': 'no',
  'gapless-audio': 'weak',
  // `eof-reached` comes when the last data is queued, not heard: mpv's own
  // pause then would flush the tail. The pause comes with `EngineEnded`.
  'keep-open-pause': 'no',
  'cache-on-disk': 'no',
  'demuxer': 'lavf',
  // Local files only.
  'demuxer-lavf-o': 'protocol_whitelist=file',
  'ytdl': 'no',
  'vid': 'no',
  // Covers only the GET after `on_load`, which the proxy serves from the
  // chunk it already sniffed; media_kit's 5 s fails a slow first byte.
  'network-timeout': '45',
  // Prefetch would open the next URL before `on_load` could pin it: the
  // per-file pins are the barrier, so it stays off.
  'prefetch-playlist': 'no',
  // Speed keeps the pitch (scaletempo2). On by default; set so another
  // libmpv with other defaults shows in the log.
  'audio-pitch-correction': 'yes',
};

/// Demuxer cache of a remote entry on a phone (Android, iOS). media_kit 1.2.6 sets
/// `demuxer-max-bytes` and `demuxer-max-back-bytes` to 32 MiB each, globally.
/// A typical track still fits in 16 MiB, so pauses and network drops behave
/// as before; a long mix is bounded instead of growing the process.
const int androidRemoteCacheForwardBytes = 16 * 1024 * 1024;
const int androidRemoteCacheBackBytes = 4 * 1024 * 1024;

/// The per-file caps for remote entries on a phone (option name to bytes).
const Map<String, int> androidRemoteCache = {
  'demuxer-max-bytes': androidRemoteCacheForwardBytes,
  'demuxer-max-back-bytes': androidRemoteCacheBackBytes,
};

/// Options read back after setting, with the value that must come back.
/// `keep-open` is media_kit's own setting: its end-of-file handling relies
/// on `yes`.
const Map<String, String> mpvExpected = {
  'gapless-audio': 'weak',
  'demuxer': 'lavf',
  'prefetch-playlist': 'no',
  'demuxer-lavf-o': 'protocol_whitelist=file',
  'keep-open': 'yes',
  'keep-open-pause': 'no',
  'audio-pitch-correction': 'yes',
};

/// Audio output on Android, over media_kit's `ao=opensles`: OpenSL ES does not
/// report the delay after its queue, so the position ran ahead of the sound.
/// AudioTrack reports it. It takes float only when asked and fed float: without
/// both, 24 bit files (`s32`) and the equalizer (`doublep`) drop to 16 bit.
const Map<String, String> androidAudioOutput = {
  'ao': 'audiotrack,opensles',
  'audio-format': 'float',
  'audiotrack-pcm-float': 'yes',
  // AudioTrack runs at the phone's own rate for every song, so one output
  // serves them all: reopening it between two rates left gaps. Stereo keeps a
  // mono first song from making the rest mono.
  'gapless-audio': 'yes',
  'audio-channels': 'stereo',
  // On start AudioTrack takes two blocks of up to 150 ms at once; from mpv's
  // default 200 ms queue the second one came out padded with silence. Written
  // the way mpv prints it back.
  'audio-buffer': '0.300000',
  // For the fall back to OpenSL ES, which would keep the first song's rate for
  // all; AudioTrack takes the phone's own.
  'audio-samplerate': '48000',
};

/// Reads/writes mpv properties; the media_kit player in production.
abstract interface class MpvProperties {
  Future<void> set(String name, String value);
  Future<String> get(String name);
}

/// Reads that return null instead of throwing: mpv refuses a property while
/// nothing is loaded.
extension MpvPropertyRead on MpvProperties {
  /// [name], or null while it cannot be read (nothing loaded).
  Future<String?> tryGet(String name) async {
    try {
      return await get(name);
    } on Object {
      return null;
    }
  }

  /// [name] as an int, or null when unreadable or not a number.
  Future<int?> tryInt(String name) async =>
      int.tryParse(await tryGet(name) ?? '');

  /// [name] as a double, or null when unreadable or not a number.
  Future<double?> tryDouble(String name) async =>
      double.tryParse(await tryGet(name) ?? '');
}

/// [MpvProperties] plus raw commands; the media_kit player in production.
abstract interface class MpvConsole implements MpvProperties {
  Future<void> command(List<String> args);
}

/// Applies [mpvOptions] and [output] ([androidAudioOutput] or nothing) and
/// warns about every [mpvExpected] or [output] value that did not stick.
/// Returns the properties that differ (for tests and the smoke test).
Future<Map<String, String>> applyMpvOptions(
  MpvProperties mpv, {
  Map<String, String> output = const {},
}) async {
  for (final e in {...mpvOptions, ...output}.entries) {
    try {
      await mpv.set(e.key, e.value);
    } on Object catch (err) {
      _log.warning('could not set ${e.key}: $err');
    }
  }
  final wrong = <String, String>{};
  for (final e in {...mpvExpected, ...output}.entries) {
    String actual;
    try {
      actual = await mpv.get(e.key);
    } on Object catch (err) {
      actual = '<unreadable: $err>';
    }
    if (actual != e.value) {
      wrong[e.key] = actual;
      _log.warning('mpv ${e.key} is "$actual", expected "${e.value}"');
    }
  }
  return wrong;
}
