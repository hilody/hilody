import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../media/domain/track_id.dart';
import '../data/spectrum_native.dart';
import '../data/waveform_cache.dart' show statForKey, waveformCacheKey;
import '../domain/playable.dart';
import '../domain/spectrum.dart';
import 'playback_data_providers.dart';
import 'queue_view_provider.dart';

final _log = Logger('spectrum');

/// Tracks whose spectrum stays in memory (about 216 KB for four minutes).
const _remembered = 2;

/// The native side gives no spectrum past this length, after decoding up to it
/// (`MAX_SECONDS` in `hilody_media::spectrum`).
const _longestMs = 60 * 60 * 1000;

final spectrumStarterProvider = Provider<SpectrumStarter>(
  (ref) => startNativeSpectrum,
);

/// The most recently used spectra, by file version (path, size, mtime).
final _memoryProvider = Provider<Map<String, Spectrum>>((ref) => {});

/// The native job that has not ended yet. A new one starts only after it: a job
/// stuck on a slow file holds one native thread, never more.
class _Slot {
  Future<void>? busy;
}

final _slotProvider = Provider<_Slot>((ref) => _Slot());

final _trackSpectrumProvider = FutureProvider.autoDispose
    .family<Spectrum?, TrackId>((ref, id) async {
      var disposed = false;
      void Function()? cancel;
      ref.onDispose(() {
        disposed = true;
        cancel?.call();
      });
      final resolver = ref.watch(playableResolverProvider);
      final memory = ref.watch(_memoryProvider);
      final start = ref.watch(spectrumStarterProvider);
      final slot = ref.watch(_slotProvider);
      // The bars are decoration: any failure means none, and nothing is told.
      try {
        final playable = (await resolver.resolve([id]))[id];
        if (disposed || playable is! LocalFile) return null;
        if ((playable.durationMs ?? 0) > _longestMs) return null;
        final stat = await statForKey(playable.path);
        if (disposed || stat == null) return null;
        final key = waveformCacheKey(playable.path, stat.$1, stat.$2);
        // Cancelling only asks: wait until the job before has really ended.
        while (!memory.containsKey(key) && slot.busy != null) {
          await slot.busy;
          if (disposed) return null;
        }
        var spectrum = memory.remove(key);
        if (spectrum == null) {
          final run = start(playable.path);
          cancel = run.cancel;
          slot.busy = run.result
              .then<void>((_) {}, onError: (_) {})
              .whenComplete(() => slot.busy = null);
          spectrum = await run.result;
        }
        memory[key] = spectrum;
        while (memory.length > _remembered) {
          memory.remove(memory.keys.first);
        }
        return spectrum;
      } on Object catch (e) {
        // Only the type: the message may name a path.
        _log.fine('no spectrum: ${e.runtimeType}');
        return null;
      }
    });

/// The spectrum of the playing track; null while it is computed and when there
/// is none (nothing playing, a remote stream, a file that gives none).
///
/// It is computed only while something watches this; a track change or the
/// last watcher going away cancels the job.
final spectrumProvider = Provider.autoDispose<Spectrum?>((ref) {
  final id = ref.watch(
    queueViewProvider.select((queue) {
      final view = queue.value;
      final current = view?.current;
      return view == null || current == null || current >= view.items.length
          ? null
          : view.items[current].trackId;
    }),
  );
  // One provider per track: a new track never shows the last one's bars.
  return id == null ? null : ref.watch(_trackSpectrumProvider(id)).value;
});
