import 'dart:convert';

import '../../../foundation/result.dart';
import '../config/config_schema_parser.dart';
import 'chat_spec.dart';
import 'json_read.dart';
import 'manifest_rules.dart';
import 'old_script_names.dart';
import 'package_limits.dart';
import 'package_problem.dart';
import 'plugin_kind.dart';
import 'plugin_languages.dart';
import 'plugin_manifest.dart';
import 'translate_spec.dart';

/// The newest `metadata.apiVersion` this app understands.
const supportedApiVersion = 1;

/// Parses and checks the text of a `plugin.json`. Reads only: it never
/// re-encodes, so the caller stores [text] itself and unknown fields survive.
/// A leading BOM is dropped; unknown fields are ignored.
///
/// Stops at the first problem and returns it as the single list item. Whether
/// the script files exist is checked by the caller against the unpacked
/// package.
Result<PluginManifest, List<PackageProblem>> parseManifest(String text) {
  try {
    return Ok(_read(text));
  } on PackageProblemError catch (e) {
    return Err([e.problem]);
  }
}

PluginManifest _read(String text) {
  final Object? json;
  try {
    json = jsonDecode(text.startsWith('\uFEFF') ? text.substring(1) : text);
  } on FormatException {
    invalid('plugin.json');
  }
  final root = asObject(json);
  if (root == null) invalid('plugin.json');
  final metadata = asObject(root['metadata']);
  if (metadata == null) invalid('metadata');

  final apiVersion = metadata['apiVersion'];
  if (apiVersion is! int || apiVersion < 1) invalid('metadata.apiVersion');
  if (apiVersion > supportedApiVersion) {
    throw PackageProblemError(NeedsNewerApp('$apiVersion'));
  }
  // Before every other field: a package for a newer app may hold anything.
  checkFeatures(metadata['features']);
  final name = readText(metadata['name'], 'metadata.name', min: 1, max: 80);
  final version = metadata['version'];
  if (version is! int || version < 1 || version > maxPackageVersion) {
    invalid('metadata.version');
  }
  final author = readText(
    metadata['author'],
    'metadata.author',
    max: 80,
    optional: true,
  );
  final description = readText(
    metadata['description'],
    'metadata.description',
    max: 500,
    optional: true,
    keepNewlines: true,
  );
  final regexp = readRegexp(metadata['regexp']);
  final webPage = readWebPage(metadata['webPage']);
  final written = readScripts(root['script']);
  final type = metadata['type'];
  final old = readOldForm(type, written);
  final scripts = old?.scripts ?? written;
  // An old form never read `usesAi`.
  final declaredAi = old?.usesAi ?? readBool(metadata, 'usesAi', 'metadata');
  if (!scripts.keys.any((key) => key.contains('.'))) invalid('script');
  final kind = pluginKindOf(scripts.keys, usesAi: declaredAi);
  if (kind == null) {
    throw PackageProblemError(UnsupportedKind(type is String ? type : ''));
  }
  for (final key in kind.requiredScripts) {
    if (!scripts.containsKey(key)) invalid('script.$key');
  }
  final aiAccess = readBool(metadata, 'aiAccess', 'metadata', fallback: true);
  // A chat always sends to an AI, declared or not.
  final usesAi = declaredAi || kind == PluginKind.aiChat;
  final allowsLyricsSpec =
      scripts.containsKey('lyrics.get') || scripts.containsKey('music.lyrics');
  if (!allowsLyricsSpec && root['lyrics'] != null) invalid('lyrics');
  final lyrics = allowsLyricsSpec ? _readLyricsSpec(root['lyrics']) : null;
  final translate = kind.isTranslation
      ? readTranslateSpec(root['translate']).spec
      : null;
  final romanize = _readRomanizeSpec(root['romanize'], kind, scripts);
  final isChat = kind == PluginKind.aiChat;
  if (!isChat && root['chat'] != null) invalid('chat');
  final chat = isChat ? readChatSpec(root['chat']) : null;
  final config = readConfigSchema(root['config']);
  if (kind == PluginKind.aiTranslate) requireTuneFields(config);
  if (chat != null) requireChatFields(config, chat);
  return PluginManifest(
    apiVersion: apiVersion,
    kind: kind,
    name: name,
    version: version,
    author: author,
    description: description,
    languages: parsePluginLanguages(metadata['languages']),
    scripts: scripts,
    regexp: regexp,
    webPage: webPage,
    usesAi: usesAi,
    aiAccess: aiAccess,
    oldForm: old != null,
    lyrics: lyrics,
    translate: translate,
    romanize: romanize,
    chat: chat,
    config: config,
  );
}

TranslateSpec? _readRomanizeSpec(
  Object? value,
  PluginKind kind,
  Map<String, String> scripts,
) {
  if (value == null) return null;
  if (kind != PluginKind.aiTranslate) invalid('romanize');
  final block = asObject(value);
  if (block == null) invalid('romanize');
  if (!scripts.containsKey('romanize.lines')) {
    invalid('script.romanize.lines');
  }
  // Descriptive only (like `lyrics.romanized`): checked, not kept.
  readBool(block, 'ruby', 'romanize');
  return readTranslateSpec(
    block,
    block: 'romanize',
    allowed: romanizeLanguageCodes,
  ).spec;
}

LyricsSpec? _readLyricsSpec(Object? value) {
  if (value == null) return null;
  final block = asObject(value);
  if (block == null) invalid('lyrics');
  return LyricsSpec(
    romanized: readBool(block, 'romanized', 'lyrics'),
    synced: readBool(block, 'synced', 'lyrics'),
    wordTimed: readBool(block, 'wordTimed', 'lyrics'),
  );
}
