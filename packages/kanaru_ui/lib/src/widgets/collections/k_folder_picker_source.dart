import 'dart:async';

import 'k_folder_header.dart';

/// Where a [KFolderPickerBody] gets its folders. The picker knows only ids,
/// names, counts and intents; a source wraps MediaStore, a server or a fake.
abstract interface class KFolderPickerSource {
  /// The level with [id]; null asks for the level to start at. An unknown id gives the nearest
  /// level that exists. A source that has the answer at hand returns it
  /// directly (no loading frame); otherwise a future.
  ///
  /// [cancelled] turns true when a newer request replaced this one or the
  /// picker closed: stop work and drop the result (the picker ignores it).
  FutureOr<KFolderLevel> level(
    String? id, {
    required bool Function() cancelled,
  });
}

/// One ancestor of a level, for the breadcrumb.
class KFolderCrumb {
  const KFolderCrumb({required this.id, required this.label});

  /// Level to open when the crumb is tapped; null is the top.
  final String? id;
  final String label;
}

/// One level: the open folder and its sub-folders.
class KFolderLevel {
  const KFolderLevel({
    required this.id,
    required this.title,
    this.parentPath,
    this.kind = KFolderKind.folder,
    this.parentId,
    this.trail = const [],
    this.fullPath,
    this.entries = const [],
  });

  /// Null for the top.
  final String? id;
  final String title;

  /// Ancestors joined with " › "; the small line of the header.
  final String? parentPath;

  /// Icon of the header when there is no level up.
  final KFolderKind kind;

  /// Level one up; null = nothing above (no up, Back closes). A top level
  /// that can be reached from below (a list of drives) has an id of its own.
  final String? parentId;

  /// Ancestors, nearest last, for the breadcrumb (without the open level).
  final List<KFolderCrumb> trail;

  /// Full path of the open folder, shown beside the buttons on wide windows.
  final String? fullPath;
  final List<KFolderEntry> entries;
}

/// One row of a level.
class KFolderEntry {
  const KFolderEntry({
    required this.id,
    required this.name,
    this.detail,
    this.kind = KFolderKind.folder,
    this.blocked,
  });

  final String id;
  final String name;

  /// Count line; null = none (a source that cannot count).
  final String? detail;
  final KFolderKind kind;

  /// Why the row cannot be opened ("Excluded"). It replaces [detail]; the row
  /// is dimmed, not focusable and not tappable.
  final String? blocked;
}

/// Every word the picker shows, given by the caller (kanaru_ui has no l10n).
class KFolderPickerTexts {
  const KFolderPickerTexts({
    required this.dismiss,
    required this.loading,
    required this.failed,
    required this.retry,
    required this.empty,
    required this.upHint,
    this.title,
    this.caption,
    this.failedDetail,
    this.levelLabel,
  });

  final String? title;

  /// Visible explanation under the title (pickers have no info icon).
  final String? caption;

  /// Left footer button: "Cancel" or "Skip".
  final String dismiss;
  final String loading;
  final String failed;
  final String? failedDetail;
  final String retry;

  /// Shown in place of the rows of a level without sub-folders.
  final String empty;

  /// Spoken hint of the header tap ("go to the parent folder").
  final String upHint;

  /// Spoken name of a level; defaults to the title and its trail joined by
  /// ", ".
  final String Function(KFolderLevel level)? levelLabel;
}

/// Cuts a folder name that goes into a button label at [max] characters with
/// "…". The full name stays in the header and the spoken label.
String kFolderPickerLabelName(String name, {int max = 20}) {
  final runes = name.runes.toList();
  if (runes.length <= max) return name;
  return '${String.fromCharCodes(runes.take(max))}…';
}
