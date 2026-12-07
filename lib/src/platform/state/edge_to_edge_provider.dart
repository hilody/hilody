import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the app draws under the Android navigation bar (decided once at
/// startup by `resolveEdgeToEdge`). False everywhere else and in tests.
final edgeToEdgeProvider = Provider<bool>((ref) => false);
