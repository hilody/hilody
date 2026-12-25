import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bumped when a shell opens Search (🔍, Ctrl+F, Ctrl+K): the search screen
/// takes the focus back to its field and selects the text.
class SearchFocusRequests extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final searchFocusProvider = NotifierProvider<SearchFocusRequests, int>(
  SearchFocusRequests.new,
);
