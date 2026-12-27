import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// True while a cover flies between the floating player and a Now Playing
/// page: the player is not drawn then, so that there is never a second cover.
final nowPlayingCoverAwayProvider = Provider((ref) => ValueNotifier(false));
