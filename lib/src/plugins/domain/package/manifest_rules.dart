import '../config/config_field.dart';
import '../net/link_port.dart';
import '../net/plugin_fetch_rules.dart';
import 'chat_spec.dart';
import 'host_rules.dart';
import 'json_read.dart';
import 'package_problem.dart';
import 'plugin_kind.dart';

const maxHosts = 20;
const maxScripts = 50;
const maxRegexpLength = 500;
const maxWebPageLength = 2000;

final _scriptKey = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');
final _scriptFile = RegExp(r'^[A-Za-z0-9_.-]{1,100}\.js$');

/// `metadata.hosts`: 1 to 20 strings, trimmed, lower-cased and deduplicated,
/// then checked by [hostListProblem].
List<String> readHosts(Object? value, {required PluginKind kind}) {
  if (value is! List || value.isEmpty || value.length > maxHosts) {
    invalid('metadata.hosts');
  }
  final hosts = <String>{};
  for (final item in value) {
    if (item is! String) invalid('metadata.hosts');
    hosts.add(item.trim().toLowerCase());
  }
  final problem = hostListProblem(
    hosts.toList(),
    wildcardsAllowed: kind.allowsWildcardHosts,
  );
  if (problem != null) {
    final entry = problem.entry;
    throw PackageProblemError(switch (problem.reason) {
      HostRefusal.notPublic => InvalidHost(entry),
      HostRefusal.badWildcard => InvalidWildcardHost(entry),
      HostRefusal.wildcardNotAllowed => WildcardHostNotAllowed(entry),
      HostRefusal.sharedHostingWildcard => SharedHostingWildcard(entry),
      HostRefusal.tooManyWildcards => TooManyWildcardHosts(entry),
    });
  }
  return List.unmodifiable(hosts);
}

/// The `script` object: every key (`[A-Za-z0-9_.-]+`) maps to a file name
/// (`[A-Za-z0-9_.-]+.js`); at most 50 entries; the keys [kind] requires must
/// be there. Whether the files exist is checked against the unpacked package.
Map<String, String> readScripts(Object? value, {required PluginKind kind}) {
  final object = asObject(value);
  if (object == null || object.length > maxScripts) invalid('script');
  final scripts = <String, String>{};
  for (final entry in object.entries) {
    final file = entry.value;
    if (!_scriptKey.hasMatch(entry.key) ||
        file is! String ||
        !_scriptFile.hasMatch(file)) {
      invalid('script.${entry.key}');
    }
    scripts[entry.key] = file;
  }
  for (final key in kind.requiredScripts) {
    if (!scripts.containsKey(key)) invalid('script.$key');
  }
  return Map.unmodifiable(scripts);
}

/// `metadata.regexp`: optional text of at most 500 code points that compiles
/// as a Dart `RegExp`.
String? readRegexp(Object? value) {
  if (value == null) return null;
  if (value is! String || value.runes.length > maxRegexpLength) {
    invalid('metadata.regexp');
  }
  try {
    RegExp(value);
  } on FormatException {
    invalid('metadata.regexp');
  }
  return value;
}

/// `metadata.webPage`: optional `https` address that passes [judgePluginUrl],
/// writes no port and no `@`, and whose host is a plain entry of [hosts] (a
/// wildcard entry does not count).
Uri? readWebPage(Object? value, List<String> hosts) {
  if (value == null) return null;
  // `Uri` reads `\` as `/`; the checks below read the text.
  if (value is! String ||
      value.length > maxWebPageLength ||
      value.contains(r'\')) {
    invalid('metadata.webPage');
  }
  final allowed = hosts.toSet();
  final uri = judgePluginUrl(
    value,
    manifestHosts: allowed,
    consentedHosts: allowed,
    userEndpoints: const {},
  ).uri;
  // `Uri` drops an empty user info and the default port: read the text.
  if (uri == null ||
      !allowed.contains(uri.host) ||
      writesPort(value) ||
      value.contains(_atInAuthority)) {
    invalid('metadata.webPage');
  }
  // Not the judged [uri], which lost the fragment a page may route by.
  return Uri.parse(value);
}

final _atInAuthority = RegExp('^[^/?#]*//[^/?#]*@');

/// Key of the host-defined free-text note of an `ai-translate` plugin (the
/// user's own instruction). It is a `text` input that holds prose.
const instructionFieldKey = 'customInstruction';

/// Whether [field] is that instruction note. The settings form types prose
/// into it normally, unlike the other single-line `text` inputs (keys, ids,
/// addresses), which are Latin-only. The field model does not know the plugin
/// type, so the key decides.
bool isInstructionField(ConfigField field) =>
    field is InputField &&
    field.key == instructionFieldKey &&
    field.format == InputFormat.text;

/// An `ai-translate` plugin must declare the fields its settings screen is
/// built around: `model` and `style` (single selects with options, or `custom`
/// for the model) and `customInstruction` (a plain text input). A custom
/// `model` must be required, so an empty list reads as needing setup.
void requireTuneFields(List<ConfigField> config) {
  ConfigField? find(String key) {
    for (final field in config) {
      if (field.key == key) return field;
    }
    return null;
  }

  for (final key in const ['model', 'style']) {
    final field = find(key);
    if (field is! SelectField ||
        field.format != SelectFormat.single ||
        (field.options.isEmpty && !field.custom)) {
      invalid('config.$key');
    }
  }
  final model = find('model') as SelectField;
  if (model.custom && !model.required) invalid('config.model.required');
  final instruction = find(instructionFieldKey);
  if (instruction is! InputField || instruction.format != InputFormat.text) {
    invalid('config.$instructionFieldKey');
  }
}

/// An `ai-chat` plugin must declare `model` as a single select with options
/// and/or `custom: true`. It need not be `required`: the composer always
/// passes the conversation's model, the stored value only seeds new
/// conversations. `chat.keyField`, when set, must name a `required` input or
/// list field.
void requireChatFields(List<ConfigField> config, ChatSpec chat) {
  ConfigField? find(String key) {
    for (final field in config) {
      if (field.key == key) return field;
    }
    return null;
  }

  final model = find('model');
  if (model is! SelectField ||
      model.format != SelectFormat.single ||
      (model.options.isEmpty && !model.custom)) {
    invalid('config.model');
  }
  final keyField = chat.keyField;
  if (keyField == null) return;
  final key = find(keyField);
  if (key == null ||
      !key.required ||
      !(key is InputField || key is ListField)) {
    invalid('chat.keyField');
  }
}
