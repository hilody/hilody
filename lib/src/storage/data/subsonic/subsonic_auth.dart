import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// The serialized auth object is a credential. Store only under config_json.auth.
final class SubsonicAuth {
  SubsonicAuth._(this.parameters);
  final Map<String, String> parameters;

  factory SubsonicAuth.token(String password) {
    final random = Random.secure();
    final salt = _hex(List.generate(16, (_) => random.nextInt(256)));
    return SubsonicAuth._(
      Map.unmodifiable({
        's': salt,
        't': md5.convert(utf8.encode(password + salt)).toString(),
      }),
    );
  }

  factory SubsonicAuth.ldap(String password) => SubsonicAuth._(
    Map.unmodifiable({'p': 'enc:${_hex(utf8.encode(password))}'}),
  );

  factory SubsonicAuth.fromJson(Map<String, dynamic> auth) => switch (auth) {
    {'mode': 'token', 's': String s, 't': String t}
        when s.isNotEmpty && t.isNotEmpty =>
      SubsonicAuth._(Map.unmodifiable({'s': s, 't': t})),
    {'mode': 'password', 'p': String p} when p.startsWith('enc:') =>
      SubsonicAuth._(Map.unmodifiable({'p': p})),
    _ => throw const FormatException('Invalid Subsonic credential'),
  };

  Map<String, String> toJson() => {
    'mode': parameters.containsKey('p') ? 'password' : 'token',
    ...parameters,
  };
}
