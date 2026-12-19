import 'dart:convert';
import 'dart:typed_data';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../domain/cloud/scan_capabilities.dart';
import '../../domain/cloud/source_error.dart';
import '../../domain/net/source_address.dart';
import '../../domain/net/source_http_types.dart';
import '../../domain/net/source_net_error.dart';
import '../../domain/net/source_priority.dart';
import '../net/source_http_client.dart';
import 'propfind_parser.dart';

final class WebDavClient {
  WebDavClient(
    this._http,
    SourceAddress address,
    String username,
    String password, {
    this.idle = const Duration(seconds: 30),
  }) : root = address.uri,
       _auth = 'Basic ${base64.encode(utf8.encode('$username:$password'))}',
       _password = password;
  final SourceHttpClient _http;
  final Uri root;
  final String _auth, _password;
  final Duration idle;
  Map<String, Object?> get credentials => {'password': _password};

  Uri url(String key) =>
      root.replace(pathSegments: [...root.pathSegments, ...key.split('/')]);

  Future<SourceStreamResponse> _open(
    SourceRequest request,
    CancelToken cancel, {
    bool range = false,
    Duration? deadline,
  }) async {
    final token = CancelToken();
    final detach = cancel.listen(token.cancel);
    final result = await (range ? _http.openRange : _http.openStream)(
      request,
      cancel: token,
      deadline: deadline,
    );
    if (result case Err(:final error)) {
      detach();
      throw SourceError.fromNetwork(error);
    }
    final r = (result as Ok).value as SourceStreamResponse;
    void close() {
      detach();
      r.close();
    }

    if (request.method == 'PROPFIND'
        ? r.status != 207
        : r.status != 200 && r.status != 206) {
      close();
      final challenge = r.headers['www-authenticate']?.toLowerCase() ?? '';
      if (r.status == 401 &&
          challenge.startsWith('digest') &&
          !RegExp(r'(?:^|,)\s*basic\b').hasMatch(challenge)) {
        throw const SourceError(
          SourceErrorKind.authUnsupported,
          statusCode: 401,
        );
      }
      throw SourceError.fromStatus(r.status);
    }
    Stream<List<int>> watched() async* {
      try {
        await for (final chunk in r.body.timeout(
          idle,
          onTimeout: (sink) {
            sink.addError(const SourceError(SourceErrorKind.timeout));
            token.cancel();
          },
        )) {
          yield chunk;
        }
      } on SourceNetError catch (e) {
        throw SourceError.fromNetwork(e);
      } finally {
        close();
      }
    }

    return SourceStreamResponse(
      status: r.status,
      headers: r.headers,
      body: watched(),
      close: close,
    );
  }

  Stream<DavItem> propfind(
    String key,
    String depth,
    CancelToken cancel, {
    ScanCapabilities? caps,
    void Function(bool)? onGzip,
    SourcePriority priority = SourcePriority.scan,
    Duration? deadline,
  }) async* {
    final body =
        '<d:propfind xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns"><d:prop>'
        '<d:getetag/><d:getlastmodified/><d:getcontentlength/><d:resourcetype/>'
        '${caps == null || caps.moveKey == MoveKey.fileId ? '<oc:fileid/>' : ''}'
        '${caps == null || caps.childCounts ? '<nc:contained-folder-count/><nc:contained-file-count/>' : ''}'
        '</d:prop></d:propfind>';
    final r = await _open(
      SourceRequest(
        method: 'PROPFIND',
        url: url(key),
        priority: priority,
        headers: {
          'Authorization': _auth,
          'Depth': depth,
          'Content-Type': 'application/xml; charset=utf-8',
          'Accept-Encoding': 'gzip',
        },
        body: utf8.encode(body),
      ),
      cancel,
      deadline: deadline,
    );
    try {
      onGzip?.call(r.headers['content-encoding'] == 'gzip');
      await for (final item in parsePropfind(
        r.body,
        root,
        requested: key,
        infinity: depth == 'infinity',
      )) {
        yield item;
      }
    } on DavLimit {
      if (depth == 'infinity') rethrow;
      logDavLimit();
      throw invalidDav;
    } finally {
      r.close();
    }
  }

  Future<SourceStreamResponse> get(
    String key,
    CancelToken cancel, {
    String? range,
    SourcePriority priority = SourcePriority.scan,
  }) => _open(
    SourceRequest(
      url: url(key),
      priority: priority,
      headers: {
        'Authorization': _auth,
        if (range != null) ...{'Range': range, 'Accept-Encoding': 'identity'},
      },
    ),
    cancel,
    range: range != null,
  );

  Future<Uint8List> bytes(String key, int limit, CancelToken cancel) async {
    final response = await get(key, cancel);
    final out = BytesBuilder(copy: false);
    await for (final chunk in response.body) {
      if (out.length + chunk.length > limit) throw invalidDav;
      out.add(chunk);
    }
    return out.takeBytes();
  }
}
