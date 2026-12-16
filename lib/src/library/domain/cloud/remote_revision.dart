import '../../../storage/domain/cloud/remote_entry.dart';
import '../../../storage/domain/cloud/remote_revision.dart';

/// Keep both move signals even if a later probe changes capabilities.
String remoteRevision(RemoteEntry e) => encodeRemoteRevision(e);
