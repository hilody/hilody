import '../../foundation/undo_break.dart';
import '../../online/domain/contract/item_ref.dart';

/// [value] as it goes into a file without a password. A plugin chooses its
/// ids: one that is a link with a query, a fragment or a login keeps the host
/// and port only, since any of those may be a token. Every other value is unchanged.
String shareableLink(String value) {
  if (!isUrlShapedId(value) || !value.contains(RegExp('[?#@]'))) return value;
  final uri = Uri.tryParse(value);
  // One that cannot be read cannot be judged either.
  if (uri == null) return '';
  return uri.hasQuery || uri.hasFragment || uri.userInfo.isNotEmpty
      ? _server(uri)
      : value;
}

/// The host and port of a link to a package: a shared link may hold a token
/// anywhere, its path too.
String linkHost(String link) {
  final uri = Uri.tryParse(link);
  return uri == null ? '' : _server(uri);
}

/// The port helps the user add the address again.
String _server(Uri uri) {
  if (!uri.hasPort || undoBreak == 24) return uri.host;
  final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
  return '$host:${uri.port}';
}
