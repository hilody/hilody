import '../../../database/database.dart';
import '../../../foundation/result.dart';
import '../../../storage/domain/net/source_address.dart';

SourceAddress normalizeCloudAddress(String input) =>
    switch (SourceAddress.parse(input.trim())) {
      Ok(:final value) => value,
      Err(:final error) => throw ArgumentError(error.name),
    };

/// True when two normalized addresses share scheme, host and effective port.
bool sameCloudOrigin(SourceAddress a, SourceAddress b) =>
    a.scheme == b.scheme && a.host == b.host && a.port == b.port;

/// The synced root identifies the account at creation. Device-specific
/// connection overrides (for example a LAN route) belong here.
SourceAddress cloudAddressOf(Source source, SourceMount mount) {
  if (mount.sourceId != source.id || source.root == null) {
    throw StateError('Invalid cloud mount');
  }
  return normalizeCloudAddress(source.root!);
}
