/// The login of one account, kept in the device keyring instead of the
/// database. Both calls throw `SourceError` with `loginStoreUnavailable` when
/// the keyring does not answer.
abstract interface class StoredLogin {
  /// Null when nothing is stored: the account needs a new sign-in. Throws a
  /// `cancelled` `SourceError` once this login was revoked.
  Future<Map<String, Object?>?> read();

  /// Does nothing once this login was revoked (signed in again, or removed).
  /// No work of the source may wait for it: the app may be waiting for the
  /// source while it changes this login.
  Future<void> write(Map<String, Object?> auth);
}
