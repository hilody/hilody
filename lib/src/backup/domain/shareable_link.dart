import '../../online/domain/contract/item_ref.dart';

/// [value] as it goes into a file without a password. A plugin chooses its
/// ids: one that is a link with a query, a fragment or a login keeps the host
/// only, since any of those may be a token. Every other value is unchanged.
String shareableLink(String value) {
  if (!isUrlShapedId(value) || !value.contains(RegExp('[?#@]'))) return value;
  final uri = Uri.tryParse(value);
  // One that cannot be read cannot be judged either.
  if (uri == null) return '';
  return uri.hasQuery || uri.hasFragment || uri.userInfo.isNotEmpty
      ? uri.host
      : value;
}
