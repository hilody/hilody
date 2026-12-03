/// Why a flattened-HLS check said no. For logs and routing only: carries no
/// bytes, URLs or paths.
enum FlatRefusalKind {
  invalid,
  unsupportedCodec,
  tooLarge,
  playlistMarker,
  timeline,
}

/// Thrown by the fMP4 checks and the layout when a stream or segment cannot
/// be served as part of the flat body.
class FlatRefusal implements Exception {
  const FlatRefusal(this.kind);

  final FlatRefusalKind kind;

  @override
  String toString() => 'FlatRefusal(${kind.name})';
}
