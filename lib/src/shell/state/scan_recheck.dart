import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../library/domain/scan_status.dart';
import '../../library/state/scan_providers.dart';
import '../../playback/state/player_controller.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/player_ready.dart';

final _log = Logger('ScanRecheck');

/// After any finished scan the player looks again for the files it could not
/// open. Here because `library` depends on `playback`, and only once the
/// player exists: a scan never creates it.
final scanRecheckProvider = Provider<void>((ref) {
  if (!ref.watch(playerCreatedProvider)) return;
  ref.listen(scanStatusProvider, (_, next) {
    if (next.value is! ScanFinished) return;
    unawaited(
      ref.read(playerControllerProvider).recheckFiles().catchError((Object e) {
        _log.fine('recheck did not run: ${e.runtimeType}');
      }),
    );
  });
});
