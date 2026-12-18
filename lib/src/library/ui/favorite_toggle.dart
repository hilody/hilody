import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../media/domain/track_id.dart';
import '../state/favorites_providers.dart';
import 'membership/favorite_flows.dart';

/// The write behind a ♥ button, shared by every one of them: routes favorite
/// additions and removals through [favoriteAndSay] and [unfavoriteAndSay],
/// ignores a press while a write of the same button runs, and reports errors.
mixin FavoriteToggle<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// Number of the write in flight; 0 when none. A write only clears the
  /// flag it set, so a write of the previous track cannot free the next one.
  int _writeNo = 0;
  int _lastNo = 0;

  /// Call from `didUpdateWidget` when the button now shows another track: a
  /// write in flight belongs to the previous one.
  void forgetFavoriteWrite() => _writeNo = 0;

  Future<void> toggleFavorite(TrackId id, {String? title}) async {
    if (_writeNo != 0) return;
    final wasFavorite = ref.read(isFavoriteProvider(id));
    final mine = _writeNo = ++_lastNo;
    try {
      if (wasFavorite) {
        await unfavoriteAndSay(context, [id], singleTitle: title);
      } else {
        await favoriteAndSay(context, [id]);
      }
    } finally {
      if (_writeNo == mine) _writeNo = 0;
    }
  }
}
