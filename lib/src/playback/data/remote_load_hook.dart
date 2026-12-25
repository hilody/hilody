import 'package:logging/logging.dart';

import '../domain/audio_engine.dart';
import 'handed_out_urls.dart';
import 'mpv_log_filter.dart';
import 'mpv_options.dart';

final _log = Logger('RemoteLoadHook');

/// Demuxer formats allowed for plugin streams.
const pluginRemoteFormats = {'mp3', 'mov', 'matroska', 'flac', 'ogg'};

/// Demuxer formats allowed for cloud streams.
const cloudRemoteFormats = {
  'mp3',
  'mov',
  'flac',
  'ogg',
  'wav',
  'aiff',
  'ape',
  'wv',
  'dsf',
  'aac',
};

/// Demuxer formats the port may ask for on [path] (the engine adds `[none]`).
/// Only the `source-cloud` route gets the extended library set; every other
/// route keeps the minimal plugin allowlist.
Set<String> remoteFormats(String path) {
  final segments = Uri.tryParse(path)?.pathSegments;
  if (segments != null &&
      segments.length >= 2 &&
      segments[1] == 'source-cloud') {
    return cloudRemoteFormats;
  }
  return pluginRemoteFormats;
}

/// mpv opens nothing for this name: the entry fails without a request.
const refusedStreamUrl = 'hilody-refused://';

const codeOptionsNotApplied = 'options-not-applied';
const codeOptionsTimeout = 'options-timeout';

enum HookOutcome { local, pinned, refused }

const _pinFormat = 'file-local-options/demuxer-lavf-format';
const _pinOptions = 'file-local-options/demuxer-lavf-o';
const _pinStart = 'file-local-options/start';

const _capPrefix = 'file-local-options/';

const _pinWhitelist = 'protocol_whitelist=none';
const _pinTableOfContents = 'usetoc=1';

/// The per-file `demuxer-lavf-o` list for [format] (mpv key-value list).
/// ffmpeg's mp3 demuxer uses a Xing/Info TOC to seek only with `usetoc=1`;
/// without it a seek in a remote file reads every byte up to the target. A
/// file without a TOC falls back to the normal seek.
String _lavfOptions(String format) => format == 'mp3'
    ? 'protocol_whitelist=[none],$_pinTableOfContents'
    : 'protocol_whitelist=[none]';

/// Checks mpv's read-back (bracket-free) of the options list. The whitelist
/// pin is security and must be there; nothing but `usetoc=1` may sit beside it.
/// Returns null when the pin is wrong, else whether `usetoc=1` stuck.
bool? _readBackOptions(String got) {
  final items = got.split(',');
  if (items.where((i) => i == _pinWhitelist).length != 1) return null;
  final rest = items.where((i) => i != _pinWhitelist).toList();
  if (rest.any((i) => i != _pinTableOfContents)) return null;
  return rest.isNotEmpty;
}

/// Sets the per-file demuxer cache caps ([remoteCache]: option name to bytes)
/// and reads them back. Only a warning on failure: a cap is memory
/// hygiene, never a reason to refuse a load that is already pinned.
Future<void> _applyRemoteCache(
  MpvProperties mpv,
  Map<String, int> remoteCache,
  bool quiet,
) async {
  for (final MapEntry(key: name, value: bytes) in remoteCache.entries) {
    final key = '$_capPrefix$name';
    try {
      await mpv.set(key, bytes.toString());
      // mpv may print plain bytes or a float ("16777216.000000").
      final got = double.tryParse(await mpv.get(key));
      if (got == bytes.toDouble()) continue;
      if (!quiet) _log.warning('$name cap did not stick');
    } on Object catch (e) {
      if (!quiet) _log.warning('$name cap failed: ${e.runtimeType}');
    }
  }
}

/// What mpv hands out for a local path: absolute path (no scheme) or file URI.
bool _isLocalPath(String path) {
  if (path.isEmpty) return false;
  if (path.startsWith('file://')) return true;
  return path.startsWith('/') && Uri.tryParse(path)?.scheme == '';
}

/// Writes the per-file pins for [format] (and the start offset, if any) and
/// reads them back. Null = they did not stick, else whether `usetoc=1` did.
Future<bool?> _pin(
  MpvProperties mpv,
  String format,
  String options, {
  Duration start = Duration.zero,
}) async {
  await mpv.set(_pinFormat, format);
  await mpv.set(_pinOptions, options);
  if (start > Duration.zero) {
    final s = (start.inMicroseconds / 1e6).toStringAsFixed(3);
    await mpv.set(_pinStart, s);
  }
  final gotFormat = await mpv.get(_pinFormat);
  // mpv returns its own bracket-free form of the list.
  final gotOptions = (await mpv.get(_pinOptions))
      .replaceAll('[', '')
      .replaceAll(']', '');
  return gotFormat == format ? _readBackOptions(gotOptions) : null;
}

/// A local path with a known [format] (the app's own copy of a remote track):
/// same pins as a cloud stream, so its bytes cannot pick the demuxer or make
/// it open anything else.
Future<HookOutcome> _pinLocal(
  MpvProperties mpv,
  String format,
  bool quiet,
) async {
  if (!cloudRemoteFormats.contains(format)) {
    await _refuse(mpv, null, quiet, 'format "$format" is not allowed');
    return HookOutcome.refused;
  }
  try {
    if (await _pin(mpv, format, 'protocol_whitelist=[none]') != null) {
      return HookOutcome.local;
    }
    await _refuse(mpv, null, quiet, 'pins did not stick');
  } on Object catch (e) {
    await _refuse(mpv, null, quiet, 'pinning failed: ${e.runtimeType}');
  }
  return HookOutcome.refused;
}

/// One `on_load`. Only property reads and writes: never a command, never the
/// port (media_kit awaits hooks inside its event handler, so a wait or a
/// command here freezes the player). The options were resolved before
/// `loadfile` and wait in [slots].
///
/// A local path is left alone, unless [formatOf] names its format: then it is
/// pinned or refused. A URL handed out gets its per-file pins, read
/// back, and (when [remoteCache] is given) a capped demuxer cache. Anything
/// else (no slot, unreadable path, another scheme, a pin that did not stick)
/// is refused: mpv opens `hilody-refused://` and moves on.
Future<HookOutcome> runRemoteLoadHook({
  required MpvProperties mpv,
  required HandedOutSlots slots,
  required void Function(EngineToken token, String code) onCode,
  void Function(String path, EngineToken? token)? onAccepted,
  String? Function(String path)? formatOf,
  Map<String, int> remoteCache = const {},
  bool quiet = false,
}) async {
  var path = '';
  try {
    path = await mpv.get('path');
  } on Object {
    // an unreadable path is refused below
  }
  if (_isLocalPath(path)) {
    final format = formatOf?.call(path);
    final outcome = format == null
        ? HookOutcome.local
        : await _pinLocal(mpv, format, quiet);
    if (outcome == HookOutcome.local) onAccepted?.call(path, null);
    return outcome;
  }

  final slot = slots.take(path);
  if (slot == null) {
    await _refuse(
      mpv,
      null,
      quiet,
      'no load handed out for ${scrubPaths(path)}',
    );
    return HookOutcome.refused;
  }
  final format = slot.options.format;
  if (!remoteFormats(path).contains(format)) {
    onCode(slot.token, codeOptionsNotApplied);
    await _refuse(mpv, slot, quiet, 'format "$format" is not allowed');
    return HookOutcome.refused;
  }
  try {
    final toc = await _pin(
      mpv,
      format,
      _lavfOptions(format),
      start: slot.start,
    );
    if (toc != null) {
      // A missing `usetoc` only makes seeks slow, so it never refuses.
      if (format == 'mp3' && !toc && !quiet) {
        _log.warning('mp3 seek TOC option did not stick; seeks read forward');
      }
      await _applyRemoteCache(mpv, remoteCache, quiet);
      onAccepted?.call(path, slot.token);
      return HookOutcome.pinned;
    }
    onCode(slot.token, codeOptionsNotApplied);
    await _refuse(mpv, slot, quiet, 'pins did not stick');
  } on Object catch (e) {
    onCode(slot.token, codeOptionsNotApplied);
    await _refuse(mpv, slot, quiet, 'pinning failed: ${e.runtimeType}');
  }
  return HookOutcome.refused;
}

/// Refuses through the plain `stream-open-filename` property. When it cannot
/// be read back the slot is abandoned, so the proxy refuses the GET.
Future<void> _refuse(
  MpvProperties mpv,
  LoadSlot? slot,
  bool quiet,
  String reason,
) async {
  if (!quiet) _log.warning('load refused: $reason');
  var applied = false;
  try {
    await mpv.set('stream-open-filename', refusedStreamUrl);
    applied = await mpv.get('stream-open-filename') == refusedStreamUrl;
  } on Object {
    // handled below
  }
  if (!applied) {
    if (!quiet) _log.warning('refusal did not stick; abandoning the load');
    slot?.abandon();
  }
}
