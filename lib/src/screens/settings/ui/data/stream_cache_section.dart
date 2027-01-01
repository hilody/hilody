import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../foundation/format/size_text.dart';
import '../../../../playback/domain/playback_settings.dart';
import '../../../../playback/state/playback_settings_providers.dart';
import '../../../../playback/state/stream_store_provider.dart';
import '../lyrics/lyrics_choice_row.dart';
import 'stored_data_row.dart';

final _log = Logger('settings.storage');

/// The music kept from streaming: what it takes, a way to clear it and its
/// size limit.
class StreamCacheSection extends ConsumerStatefulWidget {
  const StreamCacheSection({super.key, required this.onMeasured});

  /// Each finished measurement; null when the size cannot be read.
  final ValueChanged<int?> onMeasured;

  @override
  ConsumerState<StreamCacheSection> createState() => _StreamCacheSectionState();
}

class _StreamCacheSectionState extends ConsumerState<StreamCacheSection> {
  late final StreamCacheStorage _data = ref.read(streamCacheStorageProvider);
  late final StreamSubscription<void> _changes;
  late final AppLifecycleListener _lifecycle;

  /// Grows to make the row measure again.
  var _revision = 0;

  /// Turning off could not delete everything: the row stays to say so.
  var _offFailed = false;

  /// A new limit could not be weighed, so the old one stayed.
  var _unmeasured = false;

  /// The caption promises free space only when it can be measured.
  var _keepsReserve = false;

  bool get _rowShown => ref.read(streamCacheMbProvider) > 0 || _offFailed;

  @override
  void initState() {
    super.initState();
    _changes = _data.changes.listen((_) => _again());
    // The system's "clear cache" sends no change.
    _lifecycle = AppLifecycleListener(onResume: _again);
    // Whether the rows are locked is known only now.
    unawaited(
      _data.ready.then((_) {
        if (mounted) setState(() {});
      }),
    );
    unawaited(
      _data.keepsReserve().then((keeps) {
        if (mounted) setState(() => _keepsReserve = keeps);
      }),
    );
    if (!_rowShown) unawaited(_measureHidden());
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    _lifecycle.dispose();
    super.dispose();
  }

  void _again() {
    if (!mounted) return;
    setState(() => _revision++);
    if (!_rowShown) unawaited(_measureHidden());
  }

  /// The page's total still needs a number while there is no row.
  Future<void> _measureHidden() async {
    int? bytes;
    try {
      bytes = await _data.sizeBytes();
    } on Object catch (error, stack) {
      _log.warning('Measure ${_data.id}', error, stack);
    }
    if (mounted && !_rowShown) widget.onMeasured(bytes);
  }

  /// The store already empties itself; this waits for it and keeps a failure
  /// in sight.
  Future<void> _finishOff() async {
    var failed = false;
    try {
      await _data.clear();
    } on Object catch (error, stack) {
      // A window without the folder has nothing of its own to delete.
      failed = !_data.locked;
      _log.warning('Clear ${_data.id}', error, stack);
    }
    if (!mounted || ref.read(streamCacheMbProvider) != 0) return;
    setState(() => _offFailed = failed);
    _again();
  }

  // reuse-ok: byte-size: the limits on offer are whole, without decimals
  static String _size(int mb) => mb < 1024 ? '$mb MB' : '${mb ~/ 1024} GB';

  /// Asks before a smaller limit, or off, deletes anything.
  Future<bool> _confirm(int mb) async {
    if (_unmeasured) setState(() => _unmeasured = false);
    final current = ref.read(streamCacheMbProvider);
    if (mb == current || current == 0 || mb > current) return true;
    final off = mb == 0;
    final int bytes;
    try {
      bytes = off ? await _data.sizeBytes() : await _data.wouldDrop(mb);
    } on Object catch (error, stack) {
      // Unknown what would go: the limit stays.
      _log.warning('Measure ${_data.id}', error, stack);
      if (mounted) setState(() => _unmeasured = true);
      return false;
    }
    if (!mounted) return false;
    if (bytes == 0) return true;
    final l = AppLocalizations.of(context);
    final size = formatBytes(bytes, l.localeName);
    return confirmAction(
      context,
      title: off
          ? l.settingsStreamOffTitle
          : l.settingsStreamLowerTitle(_size(mb)),
      message: off
          ? l.settingsStreamOffMessage(size)
          : l.settingsStreamLowerMessage(size),
      confirmLabel: off ? l.settingsStreamTurnOff : l.settingsStreamLower,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final on = ref.watch(streamCacheMbProvider) > 0;
    ref.listen(streamCacheMbProvider, (_, next) {
      if (next == 0) {
        unawaited(_finishOff());
      } else {
        setState(() => _offFailed = false);
      }
    });
    return SetupSection(
      title: Text(l.settingsStreamSection),
      children: [
        KDependentRows(
          visible: on || _offFailed,
          child: StoredDataRow(
            data: _data,
            leading: KIcons.songs,
            title: l.settingsStreamListened,
            description: l.settingsStreamListenedDesc,
            clearLabel: l.settingsStreamClear,
            confirmTitle: l.settingsStreamClearTitle,
            confirmMessage: l.settingsStreamClearMessage,
            sizeInMessage: true,
            locked: _data.locked,
            warning: _offFailed
                ? l.settingsDataError
                : _unmeasured
                ? l.settingsDataUnknown
                : _data.outOfSpace
                ? l.settingsStreamFull
                : null,
            revision: _revision,
            onMeasured: (bytes) {
              // A retry may have emptied it: nothing is left to report then.
              // The measurement may also have changed the states above.
              setState(() {
                if (bytes == 0) _offFailed = false;
                _unmeasured = false;
              });
              widget.onMeasured(bytes);
            },
          ),
        ),
        LyricsChoiceRow<int>(
          icon: KIcons.speed,
          title: l.settingsStreamMax,
          caption: _keepsReserve
              ? l.settingsStreamMaxCaption
              : l.settingsStreamMaxCaptionNoReserve,
          provider: streamCacheMbProvider,
          enabled: !_data.locked,
          confirm: _confirm,
          choices: [
            for (final mb in streamCacheSizesMb)
              LyricsChoice(
                mb,
                mb == 0 ? l.settingsStreamOff : _size(mb),
                subtitle: mb == 0 ? l.settingsStreamOffDesc : null,
              ),
          ],
        ),
        KDependentRows(
          visible: on,
          child: KSwitchRow(
            leading: const Icon(KIcons.fastForward),
            title: Text(l.settingsStreamPreload),
            subtitle: Text(l.settingsStreamPreloadDesc),
            value: ref.watch(preloadNextProvider),
            onChanged: ref.read(preloadNextProvider.notifier).set,
          ),
        ),
      ],
    );
  }
}
