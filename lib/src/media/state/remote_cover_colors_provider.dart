import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/remote_cover_colors.dart';

/// Where the colours of a cached plugin cover come from. Today's default
/// gives none; the app overrides it with the online module's implementation.
/// App-lifetime: read, never watched.
final remoteCoverColorsSourceProvider = Provider<RemoteCoverColors>(
  (ref) => const NoRemoteCoverColors(),
);
