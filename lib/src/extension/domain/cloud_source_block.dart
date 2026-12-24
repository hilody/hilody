/// Why this build cannot use a kind of cloud source right now.
enum CloudSourceBlock {
  /// No registered source has this kind.
  notRegistered,

  /// Its Pro feature is locked.
  locked,
}

/// Null = usable. Data code receives this function; it never reads a provider.
typedef CloudSourceCheck = CloudSourceBlock? Function(String kind);

final class CloudSourceBlocked implements Exception {
  const CloudSourceBlocked(this.kind, this.reason);
  final String kind;
  final CloudSourceBlock reason;
  @override
  String toString() => 'CloudSourceBlocked($kind, ${reason.name})';
}
