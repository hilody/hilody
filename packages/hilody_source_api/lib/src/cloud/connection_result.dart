/// Server details available after a successful connection.
final class ConnectionResult {
  const ConnectionResult({
    required this.auth,
    this.serverName,
    this.serverVersion,
    this.account,
    this.root,
  });

  /// Opaque adapter credential, stored as config_json.auth, or in the device
  /// keyring for a `loginInKeyring` source. Secret, never log.
  final Map<String, Object?> auth;
  final String? serverName;
  final String? serverVersion;

  /// The identity known only after sign-in.
  final String? account;

  /// The root to store instead of the typed one, already through
  /// `CloudSource.normalizeRoot` (account uids are hashed from it). Null = keep
  /// what the user typed.
  final String? root;
}
