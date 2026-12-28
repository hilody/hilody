import 'package:flutter_riverpod/flutter_riverpod.dart';

enum MinimisedStatus {
  idle,

  /// What it held is gone; opening it loads it again.
  gone,
}

/// Something open behind the app that can be brought back.
typedef MinimisedItem = ({
  String id,
  String name,
  String? detail,
  MinimisedStatus status,
  bool minimised,
});

/// The open things, newest last.
class MinimisedItems extends Notifier<List<MinimisedItem>> {
  @override
  List<MinimisedItem> build() => const [];

  /// Replaces the one web page; null when there is none.
  void setWebPage(MinimisedItem? item) => state = [?item];
}

final minimisedItemsProvider =
    NotifierProvider<MinimisedItems, List<MinimisedItem>>(MinimisedItems.new);
