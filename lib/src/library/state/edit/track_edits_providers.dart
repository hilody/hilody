import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/database.dart';
import '../../../database/state/database_providers.dart';
import '../../../extension/state/extension_providers.dart';
import '../../data/edits/tag_editor_loader.dart';
import '../../data/edits/track_edits_service.dart';
import '../../data/edits/track_rebuilder.dart';
import '../../domain/tags/tag_editor.dart';
import '../browse/selection_providers.dart';
import '../browse/song_list_providers.dart';
import '../scan/album_grouping_settings.dart';
import '../scan/read_rules_settings.dart';

/// Rebuilds plugin songs. The online module knows how their rows are made;
/// the app hands its rebuilder over here.
final pluginTrackRebuilderProvider = Provider<TrackRebuilder>(
  (ref) => throw UnimplementedError(
    'pluginTrackRebuilderProvider must be overridden',
  ),
);

/// The one way to save tag edits.
final trackEditsServiceProvider = Provider<TrackEditsService>((ref) {
  final tags = TagTrackRebuilder(() => ref.read(currentReadRulesProvider));
  final passes = ref.watch(albumGroupingRunnerProvider);
  return TrackEditsService(
    db: ref.watch(appDatabaseProvider),
    rebuilderOf: (kind) => kind == SourceKind.plugin
        ? ref.read(pluginTrackRebuilderProvider)
        : tags,
    grouping: () => ref.read(currentAlbumGroupingProvider),
    runLibraryPasses: (titles) => passes.run(baseTitleKeys: titles),
    traitsOf: (kind) => cloudSourceTraitsOf(ref, kind),
  );
});

/// Whether the edit screen has anything to open for the selected songs.
final selectionEditableProvider = FutureProvider.autoDispose<bool>((ref) {
  final ids = ref.watch(librarySelectionProvider.select((s) => s.ids));
  // A song can go missing while it stays selected.
  ref.watch(songRowsRevisionProvider);
  return ref.watch(tagEditorStoreProvider).anyEditable(ids);
});

/// What the edit screen reads.
final tagEditorStoreProvider = Provider<TagEditorStore>(
  (ref) => DriftTagEditorStore(
    ref.watch(appDatabaseProvider),
    traitsOf: (kind) => cloudSourceTraitsOf(ref, kind),
  ),
);
