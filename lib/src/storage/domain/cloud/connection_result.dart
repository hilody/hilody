/// Server details available after a successful connection.
final class ConnectionResult {
  const ConnectionResult({
    required this.auth,
    this.serverName,
    this.serverVersion,
  });

  /// Opaque adapter credential to store as config_json.auth. Secret, never log.
  final Map<String, Object?> auth;
  final String? serverName;
  final String? serverVersion;
}
