import 'dart:convert';

import '../../../storage/domain/cloud/source_error.dart';

/// Never return the raw configuration to callers that only need capabilities.
Map<String, dynamic> cloudOptions(String json) => _decode(json)..remove('auth');

Map<String, dynamic> _decode(String json) {
  try {
    final data = jsonDecode(json);
    if (data is Map<String, dynamic>) return data;
  } on FormatException {
    // Treat malformed settings like absent credentials.
  }
  return {};
}

String cloudPassword(String json) {
  final auth = _decode(json)['auth'];
  if (auth is Map && auth['password'] is String) {
    return auth['password'] as String;
  }
  throw const SourceError(SourceErrorKind.authFailed);
}

String cloudConfig(String json, String? password) => jsonEncode({
  ...cloudOptions(json),
  if (password != null) 'auth': {'password': password},
});
