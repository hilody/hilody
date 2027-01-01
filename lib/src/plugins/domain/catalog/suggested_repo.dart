import 'dart:convert';
import 'dart:typed_data';

import '../net/address_rules.dart';
import '../net/net_policy.dart';
import '../package/json_read.dart';
import '../package/package_problem.dart';
import 'repo_url.dart';

/// Most bytes, entries and characters read from the list.
const maxSuggestedReposBytes = 64 * 1024;
const maxSuggestedRepos = 20;
const maxSuggestedRepoUrlLength = 300;

/// What a suggested repository holds, as far as this app can show it.
enum SuggestedRepoKind { plugin, skin, skill }

/// Whether the repository at [url] is one of Hilody's own.
bool isHilodyRepoUrl(String url) =>
    url.startsWith('https://raw.githubusercontent.com/hilody/');

/// A repository the app may suggest. Suggesting never adds it.
class SuggestedRepo {
  const SuggestedRepo({
    required this.name,
    required this.url,
    required this.kinds,
    this.description = const {},
    this.coveredBy = const {},
  });

  final String name;

  /// The `canonicalRepoUrl` form.
  final String url;
  final Set<SuggestedRepoKind> kinds;

  /// Language code → text.
  final Map<String, String> description;

  /// Canonical addresses that already hold the same content.
  final Set<String> coveredBy;

  /// The same suggestion under another address that holds the same content.
  SuggestedRepo at(String address) => SuggestedRepo(
    name: name,
    url: address,
    kinds: kinds,
    description: description,
    coveredBy: coveredBy,
  );

  /// Decided by the address alone: the name is whatever the list says.
  bool get isByHilody => isHilodyRepoUrl(url);

  /// The text for [language], else the English one, else any; '' without one.
  String descriptionFor(String language) =>
      description[language] ??
      description['en'] ??
      description.values.firstOrNull ??
      '';
}

/// The usable entries of the list in [bytes], in its order; null when it is
/// not a list this app reads.
List<SuggestedRepo>? parseSuggestedRepos(Uint8List bytes) {
  if (bytes.length > maxSuggestedReposBytes) return null;
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return null;
  }
  final root = asObject(json);
  final repos = root?['repos'];
  if (root?['version'] != 1 || repos is! List) return null;
  final found = <String, SuggestedRepo>{};
  for (final raw in repos) {
    if (found.length == maxSuggestedRepos) break;
    final entry = _entry(asObject(raw));
    if (entry != null) found.putIfAbsent(entry.url, () => entry);
  }
  return [...found.values];
}

SuggestedRepo? _entry(JsonObject? json) {
  if (json == null) return null;
  final name = _text(json['name'], max: 80);
  final address = json['url'];
  if (name == null ||
      address is! String ||
      address.length > maxSuggestedRepoUrlLength) {
    return null;
  }
  final url = canonicalRepoUrl(address);
  if (url == null ||
      !isCatalogReferenceAllowed(AddressKind.public)(Uri.parse(url)) ||
      !_isDomainName(Uri.parse(url).host)) {
    return null;
  }
  final contains = json['contains'];
  final kinds = {
    if (contains is List)
      for (final kind in SuggestedRepoKind.values)
        if (contains.contains(kind.name)) kind,
  };
  if (kinds.isEmpty) return null;
  final description = asObject(json['description']) ?? const {};
  final coveredBy = json['coveredBy'];
  return SuggestedRepo(
    name: name,
    url: url,
    kinds: kinds,
    description: {
      for (final MapEntry(:key, :value) in description.entries)
        key: ?_text(value, max: 200),
    },
    coveredBy: {
      if (coveredBy is List)
        for (final other in coveredBy.whereType<String>())
          ?canonicalRepoUrl(other),
    },
  );
}

/// False for a single label, a short or numeric way to write an IP address
/// (`127.1`, `0x7f.0x1`) and `.home`: those may lead into the home network.
bool _isDomainName(String host) =>
    host.contains('.') &&
    !RegExp(r'^([0-9]+|0x[0-9a-f]*|home)$').hasMatch(host.split('.').last);

/// [value] cleaned, or null unless it is then 1 to [max] characters.
String? _text(Object? value, {required int max}) {
  try {
    return readText(value, 'suggestedRepos', min: 1, max: max);
  } on PackageProblemError {
    return null;
  }
}
