import 'dart:convert';

import '../../../foundation/result.dart';
import '../config/config_schema_parser.dart';
import 'chat_spec.dart';
import 'json_read.dart';
import 'manifest_rules.dart';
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
///
/// [stored] is for a manifest already installed: a bad `metadata.webPage` is
/// then dropped instead of refused, so the plugin keeps working.
Result<PluginManifest, List<PackageProblem>> parseManifest(
  String text, {
  bool stored = false,
}) {
  try {
    return Ok(_read(text, stored: stored));
  } on PackageProblemError catch (e) {
    return Err([e.problem]);
  }
}

PluginManifest _read(String text, {required bool stored}) {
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
  final type = metadata['type'];
  final kind = PluginKind.fromWire(type);
  if (kind == null) {
    throw PackageProblemError(UnsupportedKind(type is String ? type : ''));
  }
  final name = readText(metadata['name'], 'metadata.name', min: 1, max: 80);
  final version = metadata['version'];
  if (version is! int || version < 1 || version > maxPackageVersion) {
    invalid('metadata.version');
  }
  final hosts = readHosts(metadata['hosts'], kind: kind);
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
  Uri? webPage;
  try {
    webPage = readWebPage(metadata['webPage'], hosts);
  } on PackageProblemError {
    if (!stored) rethrow;
  }
  final scripts = readScripts(root['script'], kind: kind);
  final allowsLyricsSpec =
      kind == PluginKind.lyrics ||
      (kind == PluginKind.streaming && scripts.containsKey('lyrics'));
  if (!allowsLyricsSpec && root['lyrics'] != null) invalid('lyrics');
  final lyrics = allowsLyricsSpec ? _readLyricsSpec(root['lyrics']) : null;
  final translate = kind.isTranslation
      ? readTranslateSpec(root['translate']).spec
      : null;
  final romanize = _readRomanizeSpec(root['romanize'], kind, scripts);
  final isChat = kind == PluginKind.aiChat;
  if (!isChat && root['chat'] != null) invalid('chat');
  final chat = isChat ? readChatSpec(root['chat']) : null;
  // A `format: url` field opens addresses outside `hosts`, and `hosts` is the
  // whole list a metadata plugin may send the title and artist to.
  if (kind == PluginKind.metadata && root['config'] != null) invalid('config');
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
    hosts: hosts,
    languages: parsePluginLanguages(metadata['languages']),
    scripts: scripts,
    regexp: regexp,
    webPage: webPage,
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
  if (!scripts.containsKey('romanize')) invalid('script.romanize');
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
    wordTimed: readBool(block, 'wordTimed', 'lyrics'),
  );
}
