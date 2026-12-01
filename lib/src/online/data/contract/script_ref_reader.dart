import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/read_notes.dart';
import '../../domain/contract/script_call.dart';
import 'output_json.dart';

/// The call `{script, input?}` of [raw] for the install of [scripts], or
/// null (with a note at [where]) when the script is not one a plugin output
/// may name or the input is not a string of at most [maxTokenBytes] bytes.
ScriptCall? readScriptCall(
  Map<Object?, Object?> raw,
  DeclaredScripts scripts,
  ReadNotes notes,
  String where,
) {
  final name = raw['script'];
  final input = raw['input'] ?? '';
  final key = name is String ? scripts.resolve(name) : null;
  if (key == null || input is! String || tokenBytes(input) > maxTokenBytes) {
    notes.add('$where: script or input is not valid');
    return null;
  }
  return ScriptCall(installId: scripts.installId, script: key, input: input);
}
