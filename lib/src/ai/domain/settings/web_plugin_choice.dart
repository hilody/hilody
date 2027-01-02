/// The web search plugin in use: [stored] (the one the user picked) when it is
/// still installed, else the only one installed. Null when none is installed,
/// or several are and none of them is picked.
String? resolveWebPlugin({
  required String? stored,
  required List<String> installedIds,
}) {
  if (stored != null && installedIds.contains(stored)) return stored;
  return installedIds.length == 1 ? installedIds.single : null;
}
