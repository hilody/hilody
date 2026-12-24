import 'package:hilody_source_api/hilody_source_api.dart';

/// Keep both move signals even if a later probe changes capabilities.
String remoteRevision(RemoteEntry e) => encodeRemoteRevision(e);
