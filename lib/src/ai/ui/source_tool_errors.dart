import '../../../l10n/gen/app_localizations.dart';
import '../domain/conversation/parts.dart';
import '../domain/loop/card_results.dart'
    show defaultToolTimeout, stoppedByUserText, toolTimedOutText;
import '../domain/tools/source_port.dart' show sourcePortDeadline;

/// Whether a failed source card summary should be painted in the error colour.
/// Refusals (`SentState.nothing`) and user Stop stay in normal text colour.
bool isSourceErrorColour({
  required String resultText,
  required SentPart? sent,
  required bool isError,
}) {
  if (!isError) return false;
  if (sent != null && sent.state == SentState.nothing) return false;
  final trimmed = resultText.trim();
  if (trimmed == 'cancelled' || trimmed == stoppedByUserText) return false;
  return true;
}

/// Whether [resultText] indicates a timeout or user Stop, where even a
/// `finished` sent record uses "Có thể đã gửi" wording (keeping any hosts).
bool isSourceMaybeOutcome(String resultText) {
  final trimmed = resultText.trim();
  return trimmed == 'source timed out' ||
      trimmed == toolTimedOutText ||
      trimmed == 'cancelled' ||
      trimmed == stoppedByUserText;
}

final _retryAfterSec = RegExp(r'retry after (\d+) s');
final _turnCapRe = RegExp(r'source call limit \((\d+)\)');
final _sourceCapRe = RegExp(r'per-source call limit \((\d+)\)');

/// Maps backend English source refusal/error text to the localized card
/// summary line. Never returns a raw backend English line.
String sourceErrorSummary(
  AppLocalizations l10n, {
  required String text,
  String? source,
  String? page,
}) {
  final src = source != null && source.isNotEmpty
      ? source
      : l10n.aiChatSourceFallbackName;
  if (text.startsWith('source is locked or unavailable') ||
      text.startsWith('source list not ready')) {
    return l10n.aiChatSourceErrNotReady;
  }
  if (text.startsWith('source is locked (')) {
    return l10n.aiChatSourceErrLocked(src);
  }
  if (text.startsWith('unknown source')) {
    return l10n.aiChatSourceErrUnknown;
  }
  if (text.startsWith('no source available')) {
    return l10n.aiChatSourceErrNoSource;
  }
  if (text.startsWith('ambiguous source name')) {
    return l10n.aiChatSourceErrAmbiguous;
  }
  if (text.startsWith('source changed')) {
    return l10n.aiChatSourceErrChanged;
  }
  if (text.startsWith('could not start source run')) {
    return l10n.aiChatSourceErrStartFailed;
  }
  if (text.startsWith('source is paused') ||
      text.startsWith('source is rate-limited') ||
      text.startsWith('source was rate-limited')) {
    final m = _retryAfterSec.firstMatch(text);
    final secs = m == null ? null : int.tryParse(m.group(1)!);
    return secs != null && secs > 0
        ? l10n.aiChatSourceErrPausedSeconds(src, secs)
        : l10n.aiChatSourceErrPaused(src);
  }
  if (text.startsWith('source needs setup')) {
    return l10n.aiChatSourceErrNeedsSetup(src);
  }
  if (text.startsWith('source is broken')) {
    return l10n.aiChatSourceErrBroken(src);
  }
  if (text.startsWith('ref not from a result')) {
    return switch (page) {
      'album' => l10n.aiChatSourceErrRefAlbumInvalid,
      'artist' => l10n.aiChatSourceErrRefArtistInvalid,
      'playlist' => l10n.aiChatSourceErrRefPlaylistInvalid,
      'genre' => l10n.aiChatSourceErrRefGenreInvalid,
      'tab' => l10n.aiChatSourceErrRefTabInvalid,
      _ => l10n.aiChatSourceErrRefInvalid,
    };
  }
  final turnCap = _turnCapRe.firstMatch(text);
  if (turnCap != null) {
    return l10n.aiChatSourceErrTurnLimit(int.parse(turnCap.group(1)!));
  }
  final sourceCap = _sourceCapRe.firstMatch(text);
  if (sourceCap != null) {
    return l10n.aiChatSourceErrSourceLimit(int.parse(sourceCap.group(1)!), src);
  }
  if (text == 'network unavailable') {
    return l10n.aiChatSourceErrNetwork(src);
  }
  if (text == 'source timed out') {
    return l10n.aiChatSourceErrTimeout(src, sourcePortDeadline.inSeconds);
  }
  if (text == toolTimedOutText) {
    return l10n.aiChatToolErrTimeout(defaultToolTimeout.inSeconds);
  }
  if (text == 'cancelled' || text == stoppedByUserText) {
    return l10n.aiChatSourceErrStopped;
  }
  if (text.startsWith('source is busy')) {
    return l10n.aiChatSourceErrBusy(src);
  }
  if (text.startsWith('source server error') ||
      text.startsWith('source returned invalid output')) {
    return l10n.aiChatSourceErrServer(src);
  }
  if (text.startsWith('not found (')) {
    return l10n.aiChatSourceErrNotFound;
  }
  if (text.startsWith('page ') && text.contains('not supported')) {
    return l10n.aiChatSourceErrUnsupported(src);
  }
  return l10n.aiChatSourceErrGeneric;
}
