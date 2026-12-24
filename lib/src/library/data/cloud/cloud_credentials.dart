import 'dart:convert';

import 'package:hilody_source_api/hilody_source_api.dart';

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

Map<String, Object?> cloudAuth(String json) {
  final auth = _decode(json)['auth'];
  if (auth is Map<String, Object?> && auth.isNotEmpty) return auth;
  throw const SourceError(SourceErrorKind.authFailed);
}

String? webDavPrefillPassword(Map<String, Object?> auth) =>
    auth['password'] as String?;

String cloudConfig(String json, Map<String, Object?>? auth) =>
    jsonEncode({...cloudOptions(json), 'auth': ?auth});
