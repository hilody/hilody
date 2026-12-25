part of 'player_controller.dart';

/// What happens to a song that could not play.
extension _Failure on PlayerController {
  /// Why the local file of [token] did not open: it asks the disk only after
  /// a failure, never before an open.
  Future<PlayFailure> _fileFailureOf(EngineToken token) async {
    final path = _localPath[token];
    final gone =
        path != null && await _fileCheck(path) == LocalFileState.missing;
    return PlayFailure(
      gone ? PlayFailureKind.fileMissing : PlayFailureKind.fileUnreadable,
    );
  }
}
