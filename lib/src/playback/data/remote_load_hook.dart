import 'package:logging/logging.dart';

import '../domain/audio_engine.dart';
import 'handed_out_urls.dart';
import 'mpv_log_filter.dart';
import 'mpv_options.dart';

final _log = Logger('RemoteLoadHook');

/// Demuxer formats the port may ask for (the engine adds `[none]`).
const remoteFormats = {'mp3', 'mov', 'matroska'};

/// mpv opens nothing for this name: the entry fails without a request.
const refusedStreamUrl = 'kanaru-refused://';

const codeOptionsNotApplied = 'options-not-applied';
const codeOptionsTimeout = 'options-timeout';

enum HookOutcome { local, pinned, refused }

const _pinFormat = 'file-local-options/demuxer-lavf-format';
const _pinOptions = 'file-local-options/demuxer-lavf-o';
const _pinStart = 'file-local-options/start';

/// What mpv hands out for a local path: absolute path (no scheme) or file URI.
bool _isLocalPath(String path) {
  if (path.isEmpty) return false;
  if (path.startsWith('file://')) return true;
  return path.startsWith('/') && Uri.tryParse(path)?.scheme == '';
}

/// One `on_load`. Only property reads and writes: never a command, never the
/// port (media_kit awaits hooks inside its event handler, so a wait or a
/// command here freezes the player). The options were resolved before
/// `loadfile` and wait in [slots].
///
/// A local path is left alone. A URL handed out gets its per-file pins, read
/// back. Anything else (no slot, unreadable path, another scheme, a pin that
/// did not stick) is refused: mpv opens `kanaru-refused://` and moves on.
Future<HookOutcome> runRemoteLoadHook({
  required MpvProperties mpv,
  required HandedOutSlots slots,
  required void Function(EngineToken token, String code) onCode,
  bool quiet = false,
}) async {
  var path = '';
  try {
    path = await mpv.get('path');
  } on Object {
    // an unreadable path is refused below
  }
  if (_isLocalPath(path)) return HookOutcome.local;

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
  if (!remoteFormats.contains(format)) {
    onCode(slot.token, codeOptionsNotApplied);
    await _refuse(mpv, slot, quiet, 'format "$format" is not allowed');
    return HookOutcome.refused;
  }
  try {
    await mpv.set(_pinFormat, format);
    await mpv.set(_pinOptions, 'protocol_whitelist=[none]');
    if (slot.start > Duration.zero) {
      final s = (slot.start.inMicroseconds / 1e6).toStringAsFixed(3);
      await mpv.set(_pinStart, s);
    }
    final gotFormat = await mpv.get(_pinFormat);
    // mpv returns its own bracket-free form of the list.
    final gotOptions = (await mpv.get(_pinOptions))
        .replaceAll('[', '')
        .replaceAll(']', '');
    if (gotFormat == format && gotOptions == 'protocol_whitelist=none') {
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
