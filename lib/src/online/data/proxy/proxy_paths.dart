import '../../../plugins/domain/package/install_id.dart';
import '../../domain/contract/item_ref.dart';

const _kind = 'source-plugin';
final _digits = RegExp(r'^\d{1,19}$');

/// The URL mpv is given for one item: `/token/source-plugin/install/gen/item`. [gen] is the install's `installed_at`: it changes when a
/// plugin is removed and installed again, not on an update.
String buildProxyUrl(
  int port,
  String token,
  String installId,
  int gen,
  String itemId,
) {
  // `.` and `..` are dot segments: a client would resolve them away.
  if (itemId == '.' || itemId == '..') {
    throw ArgumentError.value(itemId, 'itemId', 'not a path segment');
  }
  return Uri.parse(
    'http://127.0.0.1:$port/$token/$_kind/${encodeItemId(installId)}/$gen/'
    '${encodeItemId(itemId)}',
  ).toString();
}

/// What a proxy path names.
typedef ProxyTarget = ({String installId, int gen, String itemId});

/// Reads the target of a request path. [decodedSegments] are the decoded
/// `uri.pathSegments`, [normalisedPath] is `uri.path` as dart:io hands it.
///
/// A path must equal its own re-encoding built with [token], so every id has
/// one spelling and a differently escaped path names nothing. That equality
/// also covers the token segment; the caller still checks the token with
/// `ProxyToken.matches` first. Null when the path is not a proxy path.
ProxyTarget? matchProxyPath(
  List<String> decodedSegments,
  String normalisedPath, {
  required String token,
}) {
  if (decodedSegments.length != 5) return null;
  if (decodedSegments[1] != _kind) return null;
  final installId = decodedSegments[2];
  if (!isInstallIdShape(installId)) return null;
  final genText = decodedSegments[3];
  if (!_digits.hasMatch(genText)) return null;
  final gen = int.tryParse(genText);
  if (gen == null) return null;
  final itemId = decodedSegments[4];
  if (itemId.isEmpty) return null;
  final again =
      '/${[token, _kind, encodeItemId(installId), '$gen', encodeItemId(itemId)].join('/')}';
  if (again != normalisedPath) return null;
  return (installId: installId, gen: gen, itemId: itemId);
}

/// [url] in the spelling [buildProxyUrl] writes, or null when it is not a
/// URL. Failure records are keyed by this form.
String? canonicalProxyUrl(String url) {
  try {
    return Uri.parse(url).toString();
  } on FormatException {
    return null;
  }
}
