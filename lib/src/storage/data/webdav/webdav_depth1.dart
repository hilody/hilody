import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/path/posix_path.dart';
import '../../../platform/domain/local_audio_catalog.dart';
import '../../domain/cloud/scan_capabilities.dart';
import '../../domain/net/source_priority.dart';
import 'propfind_parser.dart';
import 'webdav_client.dart';

const maxDavChildren = 20000;
bool audioKey(String key) => isAudioPath(key);
bool scanKey(String key) => !key.split('/').any(isSkippedFolderName);

typedef DavPage = ({DavItem self, List<DavItem> children, bool complete});

Future<DavPage> webDavDepth1(
  WebDavClient client,
  String key,
  ScanCapabilities? caps,
  CancelToken cancel, {
  SourcePriority priority = SourcePriority.scan,
  Duration? deadline,
  void Function(bool)? onGzip,
}) async {
  DavItem? self;
  final children = <DavItem>[];
  await for (final item in client.propfind(
    key,
    '1',
    cancel,
    caps: caps,
    priority: priority,
    deadline: deadline,
    onGzip: onGzip,
  )) {
    if (item.key == key) {
      self = item;
    } else if (item.key.isNotEmpty && folderKeyOf(item.key) == key) {
      children.add(item);
      if (children.length >= maxDavChildren) break;
    }
  }
  if (self == null || !self.folder) throw invalidDav;
  return (
    self: self,
    children: children,
    complete: children.length < maxDavChildren,
  );
}
