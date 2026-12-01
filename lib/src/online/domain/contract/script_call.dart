/// A script of one install to run with an input, as a reader found it in a
/// plugin's output. [installId] is the install the output came from.
class ScriptCall {
  const ScriptCall({
    required this.installId,
    required this.script,
    required this.input,
  });

  final String installId;

  /// The manifest key of the script.
  final String script;
  final String input;

  @override
  bool operator ==(Object other) =>
      other is ScriptCall &&
      other.installId == installId &&
      other.script == script &&
      other.input == input;

  @override
  int get hashCode => Object.hash(installId, script, input);

  /// No input: it is plugin text and may hold a token.
  @override
  String toString() => 'ScriptCall($installId, $script)';
}
