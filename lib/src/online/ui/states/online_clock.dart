import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The clock of the retry countdowns; a test replaces it.
final onlineClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);
