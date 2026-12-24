import 'package:hilody_source_api/hilody_source_api.dart';

/// True when two normalized addresses share scheme, host and effective port.
bool sameCloudOrigin(SourceAddress a, SourceAddress b) =>
    a.scheme == b.scheme && a.host == b.host && a.port == b.port;
