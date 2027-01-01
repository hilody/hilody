import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/scan_status.dart';
import 'scan/scan_controller_provider.dart';

/// Scan progress and outcome.
final scanStatusProvider = StreamProvider<ScanStatus>(
  (ref) => ref.watch(scanControllerProvider).status,
);

/// What the last scan could not read, for as long as the app runs.
final scanProblemsProvider = Provider<ScanProblems>((ref) {
  final problems = ref.watch(scanControllerProvider).problems;
  problems.addListener(ref.invalidateSelf);
  ref.onDispose(() => problems.removeListener(ref.invalidateSelf));
  return problems.value;
});

/// Scan commands: the scan controller.
final libraryScanCommandsProvider = Provider<LibraryScanCommands>(
  (ref) => ref.watch(scanControllerProvider),
);
