import 'dart:async';

import 'package:logging/logging.dart';

import '../../domain/scan_status.dart';

final _log = Logger('library.scan');

/// Asks for a scan after a read rule changed, without waiting for it (a pass
/// already running queues it). A plain scan is enough: the pipeline reads in
/// full every folder whose applied read rules differ.
void rescanForReadRules(LibraryScanCommands commands) {
  unawaited(
    commands.rescan().catchError((Object e, StackTrace st) {
      _log.warning('re-scan after a read rule change failed', e, st);
    }),
  );
}
