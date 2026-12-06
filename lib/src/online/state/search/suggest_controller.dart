import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../data/run/streaming_run_client.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/link/link_text.dart';
import '../online_data_providers.dart';

const suggestDebounce = Duration(milliseconds: 250);

/// Most suggestions shown (the contract allows more).
const maxShownSuggestions = 6;

final _log = Logger('online.suggest');

/// Autocomplete of one install's search field. Text is never logged.
class SuggestController extends Notifier<List<String>> {
  SuggestController(this.installId);

  final String installId;
  late StreamingRunClient _client;
  late bool _supported;
  int _gen = 0;
  Timer? _timer;

  @override
  List<String> build() {
    _client = ref.read(streamingRunClientProvider);
    _supported =
        ref.watch(onlineCapabilitiesProvider(installId))?.autocomplete ?? false;
    ref.onDispose(_stop);
    return const [];
  }

  /// The field's text changed.
  void typed(String text) {
    _stop();
    final query = text.trim();
    // A pasted link is opened, not completed: nothing goes to the plugin.
    if (query.isEmpty || !_supported || isPastedLinkText(query)) {
      state = const [];
      return;
    }
    final gen = _gen;
    _timer = Timer(suggestDebounce, () => _run(query, gen));
  }

  /// The user submitted: a late answer must not reopen the list.
  void submitted() => _stop();

  /// Invalidates what is pending: a timer, a run, an answer on its way.
  void _stop() {
    _gen++;
    _timer?.cancel();
    _timer = null;
    _client.cancelAutocomplete(installId);
  }

  Future<void> _run(String query, int gen) async {
    List<String> shown = const [];
    try {
      final r = await _client.autocomplete(installId, query);
      if (r case OnlineOk(:final value)) {
        shown = value.take(maxShownSuggestions).toList(growable: false);
      }
    } on Object catch (e) {
      _log.warning('autocomplete failed: ${e.runtimeType}');
    }
    if (gen != _gen || !ref.mounted) return;
    state = shown;
  }
}

final suggestControllerProvider = NotifierProvider.autoDispose
    .family<SuggestController, List<String>, String>(SuggestController.new);
