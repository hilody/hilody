import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../domain/song_lookup/song_fill.dart';
import '../../domain/tags/tag_editor.dart';
import '../../domain/tags/track_edit_op.dart';
import '../../domain/tags/track_edits.dart';
import '../../state/browse/song_list_providers.dart';
import '../../state/edit/track_edits_providers.dart';
import '../../state/scan/read_rules_settings.dart';
import '../../state/song_lookup/song_sources_providers.dart';
import 'song_lookup_sheet.dart';
import 'tag_album_sheet.dart';
import 'tag_editor_form.dart';
import 'tag_editor_texts.dart';
import 'tag_field.dart';

export 'tag_editor_form.dart' show tagSplitPageProvider;

final _log = Logger('library.tag_editor');

bool _loading = false;

/// Opens the edit screen of [trackIds]: a full page on the mobile shell, a
/// 760 dialog on desktop. [albumTitle] makes it the screen of that album;
/// [focus] is the field to start in. Says in a snack bar why nothing opens,
/// and afterwards what was saved. True when a save ran and was reported.
Future<bool> openTagEditor(
  BuildContext context, {
  required List<TrackId> trackIds,
  String? albumTitle,
  TrackEditField? focus,
}) async {
  // Only while loading: after that the screen itself blocks a second tap.
  if (_loading) return false;
  _loading = true;
  final TagEditorData data;
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final desktop = FormFactor.of(context) == FormFactor.desktop;
  try {
    final store = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(tagEditorStoreProvider);
    data = await store.load(trackIds);
  } on Object catch (e, st) {
    _log.warning('loading the edit screen failed', e, st);
    showAppSnackBarOn(messenger, l10n.tagEditLoadFailed);
    return false;
  } finally {
    _loading = false;
  }
  if (data.songs.isEmpty) {
    showAppSnackBarOn(
      messenger,
      [
        l10n.tagEditNothing,
        ?tagSkippedLine(l10n, data.skipped.values),
      ].join(' '),
    );
    return false;
  }
  Widget view(BuildContext context) =>
      _TagEditor(data: data, albumTitle: albumTitle, focus: focus);
  final host = navigator.context;
  if (!host.mounted) return false;
  final message = desktop
      ? await showKDialog<String>(host, maxWidth: 760, builder: view)
      : await navigator.push<String>(
          MaterialPageRoute(fullscreenDialog: true, builder: view),
        );
  if (message != null) showAppSnackBarOn(messenger, message);
  return message != null;
}

class _TagEditor extends ConsumerStatefulWidget {
  const _TagEditor({required this.data, this.albumTitle, this.focus});

  final TagEditorData data;
  final String? albumTitle;
  final TrackEditField? focus;

  @override
  ConsumerState<_TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends ConsumerState<_TagEditor> {
  late final _draft = TagDraft(widget.data.songs);
  late final _controllers = {
    for (final f in TrackEditField.values)
      f: TextEditingController(text: _draft.shown(f) ?? ''),
  };
  final _dock = ValueNotifier<DockedSuggestions?>(null);
  bool _saving = false;
  bool _asking = false;
  bool _looking = false;

  /// The "filled in" bar with its Undo, while it is up on the mobile shell.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _filledBar;

  /// Under the toast host of the desktop dialog, which the bar shows over.
  final _bodyKey = GlobalKey();

  List<EditorSong> get _songs => widget.data.songs;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _dock.dispose();
    super.dispose();
  }

  void _type(TrackEditField f, String text, {bool picked = false}) {
    setState(() => _draft.type(f, text, picked: picked));
    // The language field and picker write here, not into a text box.
    if (_controllers[f]!.text != text) _controllers[f]!.text = text;
  }

  void _undo(TrackEditField f) {
    setState(() => _draft.undo(f));
    _controllers[f]!.text = _draft.shown(f) ?? '';
  }

  void _sync(Iterable<TrackEditField> fields) {
    for (final f in fields) {
      _controllers[f]!.text = _draft.shown(f) ?? '';
    }
  }

  /// The lookup sheet only returns what was tapped; it goes into the draft
  /// like typed text.
  Future<void> _lookUp() async {
    if (_saving || _looking) return;
    _looking = true;
    FocusManager.instance.primaryFocus?.unfocus();
    final pick = await showSongLookup(context, draft: _draft);
    _looking = false;
    if (!mounted || _saving || pick == null) return;
    final cells = songFillCells(
      _draft,
      match: pick.entry.match,
      release: pick.entry.release,
      rules: ref.read(currentReadRulesProvider).artistSplit,
    );
    if (cells.isEmpty) {
      _say(AppLocalizations.of(context).tagEditLookupSame);
      return;
    }
    late final SongFilled filled;
    setState(() => filled = fillSong(_draft, cells));
    final fields = {for (final cell in cells) cell.field};
    _sync(fields);
    final l10n = AppLocalizations.of(context);
    final cleared = {for (final f in filled.cleared) tagFillFieldName(l10n, f)};
    _say(
      cleared.isEmpty
          ? l10n.tagEditLookupFilled(pick.source)
          : l10n.tagEditLookupFilledCleared(pick.source, cleared.join(', ')),
      onUndo: () {
        if (!mounted || _saving) return;
        setState(filled.undo);
        _sync(fields);
      },
    );
  }

  /// A bar the user can see over this screen: the desktop dialog needs its
  /// own host, the snack bars of the app are under it.
  void _say(String message, {VoidCallback? onUndo}) {
    final undo = onUndo == null
        ? null
        : AppLocalizations.of(context).libraryMenuUndo;
    final body = _bodyKey.currentContext;
    if (body != null) {
      KSheetToastHost.show(body, message, actionLabel: undo, onAction: onUndo);
      return;
    }
    final bar = showAppSnackBarOn(
      ScaffoldMessenger.of(context),
      message,
      actionLabel: undo,
      onAction: onUndo,
    );
    if (bar == null) return;
    _filledBar = bar;
    unawaited(
      bar.closed.then((_) {
        if (identical(_filledBar, bar)) _filledBar = null;
      }),
    );
  }

  /// Only for one song, with a plugin that can look it up.
  Widget? _lookupButton(AppLocalizations l10n) {
    if (_draft.multi || (ref.watch(songSourcesProvider)?.isEmpty ?? true)) {
      return null;
    }
    return FilledButton.tonalIcon(
      onPressed: _saving ? null : () => unawaited(_lookUp()),
      icon: const Icon(KIcons.search),
      label: Text(l10n.tagEditLookupButton, textAlign: TextAlign.center),
    );
  }

  Future<void> _close() async {
    if (_saving || _asking) return;
    final l10n = AppLocalizations.of(context);
    _asking = true;
    final discard = await confirmAction(
      context,
      title: l10n.tagEditDiscardTitle,
      message: l10n.tagEditDiscardBody(_draft.changedCount),
      cancelLabel: l10n.tagEditDiscardKeep,
      confirmLabel: l10n.tagEditDiscardConfirm,
    );
    _asking = false;
    if (discard && mounted) Navigator.of(context).pop();
  }

  Future<void> _save() async {
    // Set before the first await: a second tap or Ctrl+S sends nothing.
    if (_saving || !_draft.canSave) return;
    final ops = _draft.ops();
    setState(() => _saving = true);
    _dock.value = null;
    String? message;
    try {
      message = await _write(ops);
    } finally {
      // Whatever went wrong, the form never stays locked.
      if (mounted && message == null) setState(() => _saving = false);
    }
    // Empty: there was nothing to change, so nothing to say.
    if (mounted && message != null) {
      Navigator.of(context).pop(message.isEmpty ? null : message);
    }
  }

  /// The message of a finished save; null when the form stays.
  Future<String?> _write(List<TrackEditOp> ops) async {
    final l10n = AppLocalizations.of(context);
    final service = ref.read(trackEditsServiceProvider);
    final albumName = _draft.shown(.album);
    final answers = <AlbumKey, String?>{};
    TrackEditsSaved? result;
    while (result == null) {
      // Only the write is in here: what fails after it must not say that
      // nothing changed.
      try {
        result = await service.save(ops, albums: {...answers});
      } on TrackEditNeedsAlbum catch (e) {
        if (!mounted) return null;
        for (final question in e.questions) {
          var covers = const <TrackInfo>[];
          try {
            covers = await ref.read(trackRowLoaderProvider)([
              for (final c in question.candidates) c.coverTrackId,
            ]);
          } on Object catch (e, st) {
            _log.warning('reading the album covers failed', e, st);
          }
          if (!mounted) return null;
          final answer = await askTagAlbum(
            context,
            question,
            album: question.candidates.firstOrNull?.title ?? albumName ?? '',
            covers: {for (final TrackInfo i in covers) i.id.value: i},
          );
          if (answer == null) return null;
          answers[question.target] = answer.albumId;
        }
      } on TrackEditRefused catch (e) {
        if (!mounted) return null;
        if (e.error == .descriptionTooLong) {
          setState(() => _draft.refused.add(.description));
          return null;
        }
        if (!await _retry(l10n)) return null;
      } on Object catch (e, st) {
        _log.warning('saving tag edits failed', e, st);
        if (!mounted || !await _retry(l10n)) return null;
      }
    }
    return _message(l10n, ops, result);
  }

  Future<bool> _retry(AppLocalizations l10n) => confirmAction(
    context,
    title: l10n.tagEditFailedTitle,
    message: _draft.multi
        ? l10n.tagEditFailedBodyMany(_songs.length)
        : l10n.tagEditFailedBody,
    cancelLabel: l10n.tagEditClose,
    confirmLabel: l10n.tagEditRetry,
  );

  /// What the save did: changed, unchanged and left out songs apart, so none
  /// counts as saved that was not. Empty when there is nothing to say.
  Future<String> _message(
    AppLocalizations l10n,
    List<TrackEditOp> ops,
    TrackEditsSaved result,
  ) async {
    final skipped = tagSkippedLine(l10n, result.skipped.values);
    final count = result.saved.length;
    final same = ops.length - count - result.skipped.length;
    final unchanged = same > 0 ? l10n.tagEditUnchanged(same) : null;
    if (count == 0) {
      return skipped == null
          ? ''
          : [l10n.tagEditSavedNone, ?unchanged, skipped].join('. ');
    }
    final plain = count > 1 ? l10n.tagEditSavedMany(count) : l10n.tagEditSaved;
    var message = plain;
    final merged = <({String title, int joined, int there})>[];
    // Past this a snack bar cannot name them all: one total, no reads.
    final many = result.mergedInto.length > 3;
    try {
      for (final MapEntry(:key, :value)
          in many
              ? const <MapEntry<AlbumKey, int>>[]
              : result.mergedInto.entries) {
        final album = await ref.read(tagEditorStoreProvider).album(key);
        // The number in brackets: the songs the album had before.
        if (album != null) {
          merged.add((
            title: album.title,
            joined: value,
            there: album.songs - value,
          ));
        }
      }
    } on Object catch (e, st) {
      _log.warning('reading the joined album failed', e, st);
      merged.clear();
    }
    if (many) {
      final songs = result.mergedInto.values.fold(0, (a, b) => a + b);
      message =
          '$plain · '
          '${l10n.tagEditMergedTotal(songs, result.mergedInto.length)}';
    } else if (merged case [final one] when one.joined == count) {
      message = one.joined > 1
          ? l10n.tagEditMergedMany(one.joined, one.title, one.there)
          : l10n.tagEditMerged(one.title, one.there);
    } else if (merged.isNotEmpty) {
      message = [
        plain,
        for (final m in merged)
          l10n.tagEditMergedPart(m.joined, m.title, m.there),
      ].join(' · ');
    } else if (result.albumCoversMoved.isNotEmpty) {
      message = l10n.tagEditCoverMoved(message);
    } else if (result.albumCoversKept.isNotEmpty) {
      message = l10n.tagEditCoverKept(message);
    }
    return [message, ?unchanged, ?skipped].join('. ');
  }

  String get _title {
    final l10n = AppLocalizations.of(context);
    if (widget.albumTitle != null) return l10n.tagEditTitleAlbum;
    return _draft.multi
        ? l10n.tagEditTitleMany(_songs.length)
        : l10n.tagEditTitle;
  }

  String get _subtitle {
    final l10n = AppLocalizations.of(context);
    if (widget.albumTitle case final album?) {
      return l10n.tagEditSubtitleAlbum(album, _songs.length);
    }
    if (_draft.multi) return l10n.tagEditSubtitleMany(_songs.length);
    final song = _songs.first;
    return FormFactor.of(context) == FormFactor.desktop
        ? tagSongName(song)
        : song.info.title;
  }

  Widget _saveButton(AppLocalizations l10n, {required bool valid}) {
    final canSave = !_saving && _draft.changedCount > 0 && valid;
    final button = FilledButton(
      onPressed: canSave ? () => unawaited(_save()) : null,
      child: _saving
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: KSpace.x2,
              children: [
                SizedBox.square(
                  dimension: KIconSize.sm,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: MediaQuery.disableAnimationsOf(context) ? 0.3 : null,
                  ),
                ),
                Flexible(child: Text(l10n.tagEditSaving)),
              ],
            )
          : Text(l10n.tagEditSave),
    );
    return FormFactor.of(context) == FormFactor.desktop
        ? Tooltip(message: l10n.tagEditSaveShortcut, child: button)
        : button;
  }

  /// Names, notes: what stands above the fields.
  List<Widget> _intro(AppLocalizations l10n, {required bool cover}) {
    final theme = Theme.of(context);
    final song = _songs.first;
    final skipped = tagSkippedLine(l10n, widget.data.skipped.values);
    Widget note(IconData icon, String? title, String body) => Container(
      margin: const EdgeInsets.only(top: KSpace.x2),
      padding: const EdgeInsets.all(KSpace.x3),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: KRadius.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: KSpace.x3,
        children: [
          Icon(icon, size: KIconSize.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Text(title, style: theme.textTheme.titleSmall),
                Text(body, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
    return [
      if (cover)
        Padding(
          padding: const EdgeInsets.only(top: KSpace.x2),
          child: Row(
            spacing: KSpace.x4,
            children: [
              TagCovers(songs: _songs, size: 104),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: KSpace.x2,
                  children: [_coverText(l10n), ?_lookupButton(l10n)],
                ),
              ),
            ],
          ),
        ),
      if (skipped != null)
        Padding(
          padding: const EdgeInsets.only(top: KSpace.x2),
          child: Text(
            skipped,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      if (_draft.multi)
        note(
          KIcons.info,
          null,
          widget.albumTitle == null
              ? l10n.tagEditNoteMany(_songs.length)
              : l10n.tagEditNoteAlbum(_songs.length),
        )
      else if (song.unread)
        note(
          KIcons.online,
          l10n.tagEditNoteUnread(song.sourceName),
          l10n.tagEditNoteUnreadBody,
        ),
    ];
  }

  Widget _coverText(AppLocalizations l10n) {
    final theme = Theme.of(context);
    final song = _songs.first;
    final String title, line;
    if (_draft.multi) {
      title = widget.albumTitle ?? l10n.tagEditSongs(_songs.length);
      final artist = song.value(.albumArtist).isNotEmpty
          ? song.value(.albumArtist)
          : song.value(.artist);
      line = widget.albumTitle == null
          ? [for (final s in _songs.take(10)) s.info.title].join(', ')
          : [
              if (artist.isNotEmpty) artist,
              l10n.tagEditSongs(_songs.length),
            ].join(' · ');
    } else {
      title = tagSongName(song);
      line = [
        ...switch (song.type) {
          .plugin => [song.sourceName],
          .cloud => [song.sourceName, tagSourceKindName(song.sourceKind)],
          .file => [
            ?formatFromLocator(song.locator)?.toUpperCase(),
            if (song.bitrate != null) '${song.bitrate} kbps',
          ],
        },
        ?tagDuration(song),
      ].join(' · ');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          line,
          style: theme.textTheme.bodySmall,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _scroll(
    AppLocalizations l10n,
    Map<TrackEditField, FieldError> errors, {
    required bool cover,
  }) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final theme = Theme.of(context);
    final plugins = _songs.every((s) => s.type == .plugin);
    const side = EdgeInsets.symmetric(horizontal: KSpace.x4);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: side,
          // One box: every field stays built while scrolled away.
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._intro(l10n, cover: cover),
                TagForm(
                  draft: _draft,
                  errors: errors,
                  controllers: _controllers,
                  enabled: !_saving,
                  albumFirst: widget.albumTitle != null,
                  onType: _type,
                  onUndo: _undo,
                  dock: desktop ? null : _dock,
                  focus: widget.focus,
                ),
                if (_draft.multi)
                  TagGroupTitle(l10n.tagEditGroupSongs(_songs.length))
                else
                  TagFileRows(song: _songs.first),
              ],
            ),
          ),
        ),
        if (_draft.multi)
          SliverPadding(
            padding: side,
            sliver: SliverList.builder(
              itemCount: _songs.length,
              itemBuilder: (context, i) {
                final song = _songs[i];
                final path = song.relPath.split('/')..removeLast();
                return TagInfoRow(
                  icon: switch (song.type) {
                    .plugin => KIcons.extension,
                    .cloud => KIcons.online,
                    .file => KIcons.musicFile,
                  },
                  title: tagSongName(song),
                  value: switch (song.type) {
                    .plugin => song.sourceName,
                    .cloud =>
                      '${song.sourceName} · '
                          '${tagSourceKindName(song.sourceKind)}',
                    .file => path.join('/'),
                  },
                );
              },
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.all(KSpace.x4),
          sliver: SliverToBoxAdapter(
            child: Row(
              spacing: KSpace.x2,
              children: [
                const Icon(KIcons.info, size: KIconSize.sm),
                Expanded(
                  child: Text(
                    plugins
                        ? l10n.tagEditFootPlugin(_songs.first.sourceName)
                        : l10n.tagEditFootFiles,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(AppLocalizations l10n, TextStyle? titleStyle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Semantics(
        header: true,
        child: Text(
          _title,
          textScaler: pageTitleScaler(context),
          style: titleStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      Text(
        _subtitle,
        style: Theme.of(context).textTheme.bodySmall,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ],
  );

  Widget _mobile(
    AppLocalizations l10n,
    Map<TrackEditField, FieldError> errors,
  ) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: MediaQuery.textScalerOf(context).scale(1) > 1.3
            ? 96
            : 64,
        leading: KIconButton(
          icon: KIcons.back,
          tooltip: l10n.tagEditBack,
          onPressed: _saving
              ? null
              : () => unawaited(Navigator.of(context).maybePop()),
        ),
        title: _header(l10n, theme.textTheme.titleLarge),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: KSpace.x3),
            child: _saveButton(l10n, valid: errors.isEmpty),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        // The list only takes what the field being typed in leaves.
        child: CustomMultiChildLayout(
          delegate: _AboveKeyboard(
            MediaQuery.textScalerOf(context).scale(40) + KSpace.x8,
          ),
          children: [
            LayoutId(id: 0, child: _scroll(l10n, errors, cover: true)),
            LayoutId(
              id: 1,
              child: ValueListenableBuilder(
                valueListenable: _dock,
                builder: (context, docked, _) =>
                    docked?.panel ?? const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _desktop(
    AppLocalizations l10n,
    Map<TrackEditField, FieldError> fieldErrors,
  ) {
    final theme = Theme.of(context);
    final errors = fieldErrors.length;
    final changed = _draft.changedCount;
    final status = _saving
        ? l10n.tagEditSavingStatus
        : errors > 0
        ? l10n.tagEditStatusErrors(errors)
        : changed == 0
        ? l10n.tagEditStatusClean
        : _draft.multi
        ? l10n.tagEditStatusDirtyMany(changed, _songs.length)
        : l10n.tagEditStatusDirty(changed);
    // Large text needs the whole width for the fields.
    final columns = MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 820),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KSpace.x6,
                KSpace.x6,
                KSpace.x6,
                KSpace.x2,
              ),
              child: _header(l10n, theme.textTheme.headlineSmall),
            ),
            Flexible(
              child: KSheetToastHost(
                overBottom: true,
                child: Row(
                  key: _bodyKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (columns)
                      SizedBox(
                        width: 224,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(
                            KSpace.x6,
                            KSpace.x2,
                            0,
                            KSpace.x4,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: KSpace.x3,
                            children: [
                              TagCovers(songs: _songs, size: 200),
                              if (_draft.multi) _coverText(l10n),
                              if (_lookupButton(l10n) case final button?)
                                SizedBox(width: 200, child: button),
                            ],
                          ),
                        ),
                      ),
                    Expanded(
                      child: _scroll(l10n, fieldErrors, cover: !columns),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(KSpace.x4),
              child: OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: KSpace.x3,
                overflowSpacing: KSpace.x2,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: !_saving && errors > 0
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: KSpace.x2,
                            children: [
                              Icon(
                                KIcons.errorCircle,
                                size: KIconSize.sm,
                                color: theme.colorScheme.error,
                              ),
                              Flexible(
                                child: Text(
                                  status,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.error,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Text(status, style: theme.textTheme.bodySmall),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: KSpace.x2,
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => unawaited(Navigator.of(context).maybePop()),
                        child: Text(l10n.tagEditCancel),
                      ),
                      _saveButton(l10n, valid: fieldErrors.isEmpty),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    // Once per build: it walks every song.
    final errors = _draft.errors;
    final body = desktop ? _desktop(l10n, errors) : _mobile(l10n, errors);
    return PopScope(
      canPop: !_saving && _draft.changedCount == 0,
      onPopInvokedWithResult: (didPop, _) {
        // Its Undo would do nothing once the screen is gone.
        if (didPop) _filledBar?.close();
        if (!didPop) unawaited(_close());
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
              unawaited(_save()),
        },
        child: KModalEscScope(
          child: Focus(
            autofocus: widget.focus == null,
            skipTraversal: true,
            child: body,
          ),
        ),
      ),
    );
  }
}

/// The form above the docked suggestions; the list is cut before the form has
/// less than [field] left.
class _AboveKeyboard extends MultiChildLayoutDelegate {
  _AboveKeyboard(this.field);

  final double field;

  @override
  void performLayout(Size size) {
    final list = layoutChild(
      1,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        maxHeight: math.max(0, size.height - field),
      ),
    );
    layoutChild(
      0,
      BoxConstraints.tightFor(
        width: size.width,
        height: size.height - list.height,
      ),
    );
    positionChild(0, Offset.zero);
    positionChild(1, Offset(0, size.height - list.height));
  }

  @override
  bool shouldRelayout(_AboveKeyboard old) => old.field != field;
}
