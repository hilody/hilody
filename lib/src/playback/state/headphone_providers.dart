import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../plugins/domain/net/fetch_failure.dart';
import '../../plugins/state/plugin_services_provider.dart';
import '../data/autoeq_source.dart';
import '../domain/equalizer.dart';
import '../domain/headphones.dart';
import 'equalizer_editor.dart';

final _log = Logger('headphones');

final autoEqSourceProvider = Provider<AutoEqSource>(
  (ref) => AutoEqSource(ref.watch(pluginFetcherProvider)),
);

/// The AutoEq list, fetched once and kept until the app closes. A failure is
/// not retried on its own: the page offers it.
final headphoneListProvider = FutureProvider<List<Headphone>>(
  (ref) async {
    try {
      return await ref.watch(autoEqSourceProvider).headphones();
    } on Exception catch (e) {
      // The page only asks for a connection, whatever failed.
      final why = e is FetchFailure ? e.kind.name : '${e.runtimeType}';
      _log.info('Headphone list not read: $why');
      rethrow;
    }
  },
  retry: (_, _) => null,
);

/// The id of the preset made from [headphone]: it names the measurement, so
/// the same model from another source is not taken for it.
String headphonePresetId(Headphone headphone) =>
    '$equalizerHeadphoneIdPrefix${headphone.path.join('/')}';

/// The preset id of the headphone being fetched, or of the one that failed.
typedef HeadphonePick = ({String? loading, String? failed});

/// Fetches the numbers of a chosen headphone and makes them the preset in use.
/// Disposed with the page, so a fetch that outlives it changes nothing.
class HeadphonePicker extends Notifier<HeadphonePick> {
  int _latest = 0;

  @override
  HeadphonePick build() => (loading: null, failed: null);

  /// Drops the pick being fetched: it is neither applied nor closes the page.
  void cancel() {
    if (state.loading == null) return;
    _latest++;
    state = (loading: null, failed: null);
  }

  /// True when [headphone] was applied: not when a later pick replaced this
  /// one, [stillOpen] says the page is gone, or the fetch failed.
  Future<bool> pick(
    Headphone headphone, {
    required bool Function() stillOpen,
  }) async {
    final turn = ++_latest;
    final id = headphonePresetId(headphone);
    state = (loading: id, failed: null);
    final List<double> levels;
    try {
      levels = await ref.read(autoEqSourceProvider).levels(headphone);
    } on Exception catch (e) {
      _log.info('Headphone numbers not read: $e');
      if (ref.mounted && turn == _latest) state = (loading: null, failed: id);
      return false;
    }
    if (!ref.mounted || turn != _latest || !stillOpen()) return false;
    state = (loading: null, failed: null);
    _apply(id, headphone.name, levels);
    return true;
  }

  /// There is one headphone preset, first in the list.
  void _apply(String id, String name, List<double> levels) {
    final presets = ref.read(equalizerPresetsProvider);
    unawaited(
      ref.read(equalizerPresetsProvider.notifier).set([
        EqualizerUserPreset(id: id, name: name, gains: levels),
        for (final p in presets)
          if (!isHeadphonePreset(p.id)) p,
      ]),
    );
    ref
        .read(equalizerEditorProvider.notifier)
        .write(
          equalizerWith(ref.read(equalizerProvider), preset: id, gains: levels),
        );
  }
}

final headphonePickerProvider =
    NotifierProvider.autoDispose<HeadphonePicker, HeadphonePick>(
      HeadphonePicker.new,
    );
