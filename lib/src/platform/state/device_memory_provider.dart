import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/device_memory.dart';

/// Total RAM of this device in MiB; null when unknown.
final deviceMemoryMbProvider = Provider<int?>((ref) => readTotalMemoryMb());
