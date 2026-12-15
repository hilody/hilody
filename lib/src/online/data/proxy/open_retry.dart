import 'package:logging/logging.dart';

import '../../../playback/domain/remote_playback.dart';
import 'install_view.dart';
import 'plugin_playthrough.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';

final _log = Logger('online.proxy');

/// Whether [failure] is the origin refusing the answer the plugin gave (a
/// signed URL that no longer works): 403, or 410 for a link that was removed.
/// Only such an open is worth one more resolve with `fresh`. Never true for
/// a failed plugin run, a timeout or a refusal of ours.
bool isForbiddenAtOpen(RemoteFailure? failure) =>
    failure != null &&
    (failure.code == codeHttp(403) || failure.code == codeHttp(410));

/// Runs [once] (not fresh). When the origin refuses what the plugin answered
/// (a cached answer gone stale), runs it one more time with `fresh: true`,
/// inside the same [left] budget. At most one fresh run per open; its
/// outcome, good or bad, is the result. Logs the install id only.
Future<OpenOutcome> openWithFreshRetry(
  Playthrough p,
  InstallView view, {
  required Duration Function() left,
  required Future<OpenOutcome> Function({required bool fresh}) once,
}) async {
  final first = await once(fresh: false);
  if (first is! OpenFailed ||
      !isForbiddenAtOpen(first.failure) ||
      p.token.isCancelled ||
      left() <= Duration.zero) {
    return first;
  }
  _log.info('stream answer refused at open: fresh resolve (${view.installId})');
  return once(fresh: true);
}
