// Spike draft: rewrites every rootUri in .dart_tool/package_config.json (or the
// path given as the first argument) to an absolute file:// URI resolved against
// the config file's own location. Idempotent.
//
// Why: flutter_tools 3.47.4 parses the config with base Uri.file(<project dir>)
// without a trailing slash (test/runner.dart:216-219), so relative rootUris such
// as "../" resolve one directory too high under --experimental-faster-testing.
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final path = args.isEmpty ? '.dart_tool/package_config.json' : args.first;
  final file = File(path).absolute;
  if (!file.existsSync()) {
    stderr.writeln('package_config_abs: $path not found (run flutter pub get)');
    exit(1);
  }
  final base = Uri.file(file.path);
  final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  var changed = 0;
  for (final p in (json['packages'] as List).cast<Map<String, dynamic>>()) {
    final root = Uri.parse(p['rootUri'] as String);
    if (root.hasScheme && root.scheme == 'file') continue;
    var abs = base.resolveUri(root).toString();
    if (!abs.endsWith('/')) abs = '$abs/';
    p['rootUri'] = abs;
    changed++;
  }
  if (changed > 0) {
    file.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(json)}\n');
  }
  stdout.writeln('package_config_abs: $changed rootUri rewritten in $path');
}
