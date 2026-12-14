import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/track_id.dart';
import '../../state/playback_providers.dart';
import '../../state/playback_settings_providers.dart';
import '../../state/player_ready.dart';
import 'sound_speed_section.dart';

final _log = Logger('sound_speed');

/// Connects [SoundSpeedSection] to the active speed. It keeps the speed the
/// user asked for while a command is under way (a busy command chain must not
/// make the thumb jump back, and a key held down must not lose a step): every
/// change is sent as an absolute speed in order, and the last wanted one is
/// what the section shows meanwhile. When no command is left the active speed is
/// the truth again, whatever it says (a failed or overridden command never
/// leaves the number stuck).
class SoundSpeedBinding extends ConsumerWidget {
  const SoundSpeedBinding({super.key, this.lockedReason});

  final String? lockedReason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final created = ref.watch(playerCreatedProvider);
    final song = created
        ? ref.watch(
            nowPlayingProvider.select(
              (n) => (n.value?.entryId, n.value?.trackId),
            ),
          )
        : null;
    final entry = song?.$1;
    final track = song?.$2;
    final speeds = track == null || lockedReason != null
        ? null
        : ref.watch(
            transportViewProvider.select((t) {
              final view = t.value;
              return view == null
                  ? null
                  : (own: view.ownSpeed, general: view.generalSpeed);
            }),
          );
    return _EntrySpeed(
      key: ValueKey(entry),
      entry: entry,
      lockedReason: lockedReason,
      songSpeed: track == null || speeds == null
          ? null
          : (track: track, own: speeds.own, general: speeds.general),
    );
  }
}

/// An entry change discards the draft, pending commands' previews and focus
/// together, including when the same track occurs twice in the queue.
class _EntrySpeed extends ConsumerStatefulWidget {
  const _EntrySpeed({
    required super.key,
    required this.entry,
    required this.lockedReason,
    required this.songSpeed,
  });

  final int? entry;
  final String? lockedReason;
  final ({TrackId track, bool own, double general})? songSpeed;

  @override
  ConsumerState<_EntrySpeed> createState() => _EntrySpeedState();
}

class _EntrySpeedState extends ConsumerState<_EntrySpeed> {
  /// Taken now so a press that ends while the sheet closes can still send.
  late final ProviderContainer _container;
  late final double _openingGeneral;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    _openingGeneral = widget.songSpeed?.general ?? ref.read(speedProvider);
  }

  double? _wanted;
  int _inFlight = 0;

  Future<void> _send(double speed) async {
    // KHoldRepeat ends an active hold during disposal as well as on release.
    if (_container.read(playerCreatedProvider) &&
        _container.read(nowPlayingProvider).value?.entryId != widget.entry) {
      return;
    }
    setState(() => _wanted = speed);
    _inFlight++;
    try {
      await _container
          .read(playerControllerProvider)
          .setSpeed(speed, forEntry: widget.entry);
    } on Object catch (e, st) {
      _log.warning('speed command failed: ${e.runtimeType}', null, st);
    } finally {
      _inFlight--;
      _dropWantedWhenIdle();
    }
  }

  /// The speed is published by the command, so it has arrived by the time
  /// the command is done; one more frame lets the page see it before the
  /// wanted value goes (no flash of the old number).
  void _dropWantedWhenIdle() {
    if (!mounted || _inFlight > 0 || _wanted == null) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _inFlight == 0 && _wanted != null) {
          setState(() => _wanted = null);
        }
      })
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.songSpeed;
    return SoundSpeedSection(
      value: _wanted ?? ref.watch(activeSpeedProvider),
      onChanged: (v) => unawaited(_send(v)),
      lockedReason: widget.lockedReason,
      songSpeed: song == null
          ? null
          : (
              own: song.own,
              general: song.general,
              onChanged: (on) => unawaited(
                ref
                    .read(playerControllerProvider)
                    .setSongSpeed(
                      song.track,
                      on: on,
                      restoreGeneral: on ? _openingGeneral : null,
                    ),
              ),
            ),
    );
  }
}
