import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'chat_place.dart';

enum MinimisedKind { web, chat }

enum MinimisedStatus {
  idle,

  /// What it held is gone; opening it loads it again.
  gone,
  answering,
  needsUser,
  answered,
  failed,
}

/// Something open behind the app that can be brought back. A null [name] is
/// the chat, which the widget names.
typedef MinimisedItem = ({
  MinimisedKind kind,
  String id,
  String? name,
  String? detail,
  MinimisedStatus status,
  bool minimised,
});

/// The open things, one of each kind at most, newest last. A thing moves to
/// the end when it is new, when it is minimised or brought back, or while it
/// needs the user; else it keeps its place.
class MinimisedItems extends Notifier<List<MinimisedItem>> {
  MinimisedItem? _web;
  var _items = const <MinimisedItem>[];

  @override
  List<MinimisedItem> build() => _compose(ref.watch(minimisedChatProvider));

  /// Replaces the one web page; null when there is none.
  void setWebPage(MinimisedItem? item) {
    _web = item;
    state = _compose(ref.read(minimisedChatProvider));
  }

  List<MinimisedItem> _compose(MinimisedItem? chat) {
    final now = [?_web, ?chat];
    final moved = now.where(_moves).toList();
    return _items = [
      for (final old in _items)
        for (final item in now)
          if (item.kind == old.kind && !moved.contains(item)) item,
      ...moved,
    ];
  }

  bool _moves(MinimisedItem next) {
    final old = _items.where((i) => i.kind == next.kind).firstOrNull;
    return old == null ||
        old.id != next.id ||
        old.minimised != next.minimised ||
        // Composed after the web page: a waiting chat stays in front of one
        // that is new or minimised later.
        next.status == MinimisedStatus.needsUser &&
            old.status != MinimisedStatus.needsUser;
  }
}

final minimisedItemsProvider =
    NotifierProvider<MinimisedItems, List<MinimisedItem>>(MinimisedItems.new);
