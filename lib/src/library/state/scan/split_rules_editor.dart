import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/scan_status.dart';
import '../scan_providers.dart';
import 'read_rules_rescan.dart';
import 'read_rules_settings.dart';

/// A partial update to the artist / genre split rule lists. Null fields are
/// left untouched.
class SplitRulesPatch {
  const SplitRulesPatch({
    this.artistSeparators,
    this.artistKeepWhole,
    this.genreSeparators,
    this.genreKeepWhole,
  });

  final List<String>? artistSeparators;
  final List<String>? artistKeepWhole;
  final List<String>? genreSeparators;
  final List<String>? genreKeepWhole;

  bool get isEmpty =>
      artistSeparators == null &&
      artistKeepWhole == null &&
      genreSeparators == null &&
      genreKeepWhole == null;
}

/// Applies, undoes, and rescans artist/genre split rule changes from one
/// place so Settings pages and future AI tools share the same write/undo path.
class SplitRulesEditor {
  SplitRulesEditor(this._ref);

  final Ref _ref;
  SplitRulesPatch? _lastUndo;

  LibraryScanCommands get _commands => _ref.read(libraryScanCommandsProvider);

  /// Applies [patch], saving the previous values for [undo]. Triggers at most
  /// one rescan when [rescan] is true and [patch] is non-empty.
  Future<void> apply(SplitRulesPatch patch, {bool rescan = true}) async {
    if (patch.isEmpty) return;
    _lastUndo = SplitRulesPatch(
      artistSeparators: patch.artistSeparators == null
          ? null
          : [..._ref.read(artistSeparatorsProvider)],
      artistKeepWhole: patch.artistKeepWhole == null
          ? null
          : [..._ref.read(artistKeepWholeProvider)],
      genreSeparators: patch.genreSeparators == null
          ? null
          : [..._ref.read(genreSeparatorsProvider)],
      genreKeepWhole: patch.genreKeepWhole == null
          ? null
          : [..._ref.read(genreKeepWholeProvider)],
    );
    await _write(patch);
    if (rescan) triggerRescan();
  }

  /// Restores the values saved by the last [apply]. Returns false when there
  /// is nothing to undo.
  Future<bool> undo({bool rescan = true}) async {
    final previous = _lastUndo;
    if (previous == null) return false;
    _lastUndo = null;
    await _write(previous);
    if (rescan) triggerRescan();
    return true;
  }

  /// Triggers a single background rescan for read-rule changes.
  void triggerRescan() => rescanForReadRules(_commands);

  Future<void> _write(SplitRulesPatch patch) async {
    if (patch.artistSeparators case final v?) {
      await _ref.read(artistSeparatorsProvider.notifier).set(v);
    }
    if (patch.artistKeepWhole case final v?) {
      await _ref.read(artistKeepWholeProvider.notifier).set(v);
    }
    if (patch.genreSeparators case final v?) {
      await _ref.read(genreSeparatorsProvider.notifier).set(v);
    }
    if (patch.genreKeepWhole case final v?) {
      await _ref.read(genreKeepWholeProvider.notifier).set(v);
    }
  }
}

final splitRulesEditorProvider = Provider<SplitRulesEditor>(
  SplitRulesEditor.new,
);
