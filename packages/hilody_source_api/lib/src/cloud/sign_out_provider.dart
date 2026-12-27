import '../cancel_token.dart';
import '../result.dart';
import 'source_error.dart';

/// Optional: a provider whose login is a session that the server can end.
abstract interface class SignOutProvider {
  /// Ends the session of this opening at the server. The app removes the
  /// account whatever the answer is, and cancels when it has waited enough.
  /// The source may still call `StoredLogin.write` while this runs.
  Future<Result<void, SourceError>> signOut({required CancelToken cancel});
}
