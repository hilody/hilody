import '../../../foundation/async/cancel_token.dart';
import '../../domain/cloud/scan_capabilities.dart';
import '../../domain/net/source_priority.dart';
import 'propfind_parser.dart';
import 'webdav_client.dart';

const maxDavChildren = 20000;
final _audio = RegExp(
  r'\.(mp3|flac|m4a|mp4|alac|aac|ogg|oga|opus|wav|aif|aiff|ape|wv|dsf)$',
  caseSensitive: false,
);
bool audioKey(String key) => _audio.hasMatch(key);
bool scanKey(String key) => !key
    .split('/')
    .any(
      (p) =>
          p.startsWith('.') ||
          const {
            r'$recycle.bin',
            'system volume information',
            '__macosx',
            'lost+found',
            '@eadir',
            '#recycle',
          }.contains(p.toLowerCase()),
    );

String parentKey(String key) {
  final slash = key.lastIndexOf('/');
  return slash < 0 ? '' : key.substring(0, slash);
}

typedef DavPage = ({DavItem self, List<DavItem> children, bool complete});

Future<DavPage> webDavDepth1(
  WebDavClient client,
  String key,
  ScanCapabilities? caps,
  CancelToken cancel, {
  SourcePriority priority = SourcePriority.scan,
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
    onGzip: onGzip,
  )) {
    if (item.key == key) {
      self = item;
    } else if (item.key.isNotEmpty && parentKey(item.key) == key) {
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
