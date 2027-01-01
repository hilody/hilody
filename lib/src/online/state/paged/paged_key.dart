import '../../domain/contract/declared_scripts.dart';
import '../browse/browse_key.dart';

/// Which plugin script a paged page runs. Sealed so a script that only the
/// app may start (`music.genre`) can never be built from a route string.
sealed class PagedScript {
  const PagedScript();
}

/// The plugin's `music.genre` script. Built only by `genrePageKey`.
final class GenreScript extends PagedScript {
  const GenreScript();

  @override
  bool operator ==(Object other) => other is GenreScript;

  @override
  int get hashCode => (GenreScript).hashCode;
}

/// A script the plugin declared (a section's `more.script`), by its key.
/// Checked against the install's declared scripts before it runs.
final class DeclaredScript extends PagedScript {
  const DeclaredScript(this.key);

  final String key;

  @override
  bool operator ==(Object other) => other is DeclaredScript && other.key == key;

  @override
  int get hashCode => Object.hash(DeclaredScript, key);
}

/// One paged page of one install generation: the script it runs and the
/// input handed back to it as it came. Value equality (a record).
typedef PagedKey = ({BrowseKey browse, PagedScript script, String input});

/// The script name to run for [script], or null when it must not run: a
/// declared key that is not one of the install's own declared scripts (a
/// fixed script such as `music.stream` or `music.search`, an unknown or malformed name).
String? pagedScriptKey(DeclaredScripts scripts, PagedScript script) =>
    switch (script) {
      GenreScript() => 'music.genre',
      DeclaredScript(:final key) => scripts.resolve(key) == key ? key : null,
    };
