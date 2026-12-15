/// Server details available after a successful connection.
final class ConnectionResult {
  const ConnectionResult({this.serverName, this.serverVersion});
  final String? serverName;
  final String? serverVersion;
}
