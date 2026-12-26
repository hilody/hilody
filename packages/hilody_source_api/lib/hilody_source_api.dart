/// The pure door of the package: it exports no `dart:io` type, so `domain/` may
/// import it. It does load `dart:io`, through `cloud_source.dart`; `net.dart`
/// is the door of the HTTP client.
library;

export 'src/cancel_token.dart';
export 'src/cloud/browse/browse_page.dart';
export 'src/cloud/browse/cloud_cards.dart';
export 'src/cloud/browse/folder_cloud_browse.dart';
export 'src/cloud/browse/library_cloud_browse.dart';
export 'src/cloud/cloud_folder.dart';
export 'src/cloud/cloud_source.dart';
export 'src/cloud/connection_result.dart';
export 'src/cloud/keep_policy_provider.dart';
export 'src/cloud/lyrics_certainty.dart';
export 'src/cloud/range_read_provider.dart';
export 'src/cloud/remote_entry.dart';
export 'src/cloud/remote_revision.dart';
export 'src/cloud/remote_scan_provider.dart';
export 'src/cloud/scan_batch.dart';
export 'src/cloud/scan_capabilities.dart';
export 'src/cloud/scan_cursor.dart';
export 'src/cloud/scan_probe.dart';
export 'src/cloud/scan_scope.dart';
export 'src/cloud/scan_state_reader.dart';
export 'src/cloud/sign_out_provider.dart';
export 'src/cloud/song_refresh_provider.dart';
export 'src/cloud/source_error.dart';
export 'src/cloud/storage_provider.dart';
export 'src/cloud/stored_login.dart';
export 'src/cloud/sidecar_match.dart';
export 'src/local_audio_rules.dart';
export 'src/net/source_address.dart';
export 'src/net/source_http_types.dart';
export 'src/net/source_net_error.dart';
export 'src/net/source_priority.dart';
export 'src/network_cost.dart';
export 'src/posix_path.dart';
export 'src/replay_gain.dart';
export 'src/result.dart';
