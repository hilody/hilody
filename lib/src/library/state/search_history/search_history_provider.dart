import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../domain/search_history/search_history.dart';

/// Settings key `library.searchHistory`.
final Setting<SearchHistory> searchHistorySetting = Setting(
  'library.searchHistory',
  const SearchHistory(),
  decode: SearchHistory.decode,
  encode: (h) => h.encode(),
);

/// The recent searches shared by every search page. Queries are private:
/// nothing here logs one.
class SearchHistoryNotifier extends SettingNotifier<SearchHistory> {
  SearchHistoryNotifier() : super(searchHistorySetting);

  Future<void> record(String query) {
    final next = state.record(query);
    return identical(next, state) ? Future.value() : set(next);
  }

  /// Returns the index the entry had (-1 when absent) for [restore].
  Future<int> remove(String entry) async {
    final (next, index) = state.remove(entry);
    if (index >= 0) await set(next);
    return index;
  }

  Future<void> restore(String entry, int index) {
    final next = state.restore(entry, index);
    return identical(next, state) ? Future.value() : set(next);
  }

  Future<void> clear() =>
      state.entries.isEmpty ? Future.value() : set(state.clear());
}

final searchHistoryProvider =
    NotifierProvider<SearchHistoryNotifier, SearchHistory>(
      SearchHistoryNotifier.new,
    );
