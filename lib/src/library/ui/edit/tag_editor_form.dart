import 'dart:async';
import 'dart:ui' show SemanticsValidationResult;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../foundation/format/size_text.dart';
import '../../../media/domain/cover_files.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/ui/track_cover.dart';
import '../../domain/scan/artist_split.dart';
import '../../domain/tags/tag_editor.dart';
import '../../domain/tags/track_edits.dart';
import '../../state/edit/track_edits_providers.dart';
import '../../state/scan/read_rules_settings.dart';
import 'tag_editor_texts.dart';
import 'tag_field.dart';

/// The settings page of the artist or genre separators, drawn over the form.
/// The app supplies it: this module cannot import the screens.
final tagSplitPageProvider =
    Provider<Widget Function(BuildContext context, {required bool genre})?>(
      (ref) => null,
    );

/// The fields of the screen, group by group.
class TagForm extends ConsumerWidget {
  const TagForm({
    super.key,
    required this.draft,
    required this.errors,
    required this.controllers,
    required this.enabled,
    required this.albumFirst,
    required this.onType,
    required this.onUndo,
    required this.dock,
    this.focus,
    required this.desktop,
  });

  final bool desktop;
  final TagDraft draft;
  final Map<TrackEditField, FieldError> errors;
  final Map<TrackEditField, TextEditingController> controllers;
  final bool enabled;
  final bool albumFirst;
  final void Function(TrackEditField field, String text, {bool picked}) onType;
  final void Function(TrackEditField field) onUndo;
  final ValueNotifier<DockedSuggestions?>? dock;
  final TrackEditField? focus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // Plugin cards have no track or disc numbers, unless an edit of several
    // songs gave them one: it has to stay reachable.
    const numberFields = <TrackEditField>[
      .trackNo,
      .trackTotal,
      .discNo,
      .discTotal,
    ];
    final numbers = draft.songs.any(
      (s) => s.type != .plugin || numberFields.any(s.saved.containsKey),
    );
    Widget text(TrackEditField f, String label, {int lines = 1}) =>
        _field(context, ref, f, label, lines: lines);
    Widget names(TrackEditField f, String label, NameField source) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(context, ref, f, label, source: source),
        _preview(context, ref, f),
      ],
    );

    final song = _group(context, l10n.tagEditGroupSong, [
      if (!draft.multi) text(.title, l10n.tagEditFieldTitle),
      names(.artist, l10n.tagEditFieldArtist, .artist),
      names(.composer, l10n.tagEditFieldComposer, .composer),
    ]);
    final year = _field(
      context,
      ref,
      .releaseDate,
      l10n.tagEditFieldYear,
      numeric: true,
    );
    final track = _pair(
      context,
      .trackNo,
      .trackTotal,
      l10n.tagEditFieldTrack,
      l10n.tagEditFieldTrackTotal,
      totalOnly: draft.multi,
    );
    final disc = _pair(
      context,
      .discNo,
      .discTotal,
      l10n.tagEditFieldDisc,
      l10n.tagEditFieldDiscTotal,
    );
    final album = _group(context, l10n.tagEditGroupAlbum, [
      _field(context, ref, .album, l10n.tagEditFieldAlbum, source: .album),
      names(.albumArtist, l10n.tagEditFieldAlbumArtist, .albumArtist),
      if (!numbers)
        year
      else if (desktop)
        _side(context, [year, track, disc])
      else ...[
        year,
        _side(context, [track, disc]),
      ],
    ]);
    final genre = names(.genre, l10n.tagEditFieldGenre, .genre);
    final language = _language(context);
    final classification = _group(context, l10n.tagEditGroupClass, [
      if (desktop) _side(context, [genre, language]) else ...[genre, language],
      text(.comment, l10n.tagEditFieldComment, lines: 2),
      text(.description, l10n.tagEditFieldDescription, lines: 2),
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (albumFirst) ...[album, song] else ...[song, album],
        classification,
      ],
    );
  }

  Widget _group(BuildContext context, String title, List<Widget> children) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x3,
        children: [TagGroupTitle(title), ...children],
      );

  /// Side by side; stacked once large text leaves no room.
  Widget _side(BuildContext context, List<Widget> children) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.3
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: KSpace.x3,
          children: children,
        )
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: KSpace.x3,
          children: [for (final c in children) Expanded(child: c)],
        );

  String? _error(AppLocalizations l10n, TrackEditField f, FieldError? e) {
    String below(TrackEditField no, TrackEditField total) =>
        '${draft.totalBelow(no, total)}';
    return switch (e) {
      null => null,
      .date => l10n.tagEditErrorDate,
      .number => l10n.tagEditErrorNumber,
      .overTrackTotal => l10n.tagEditErrorOverTrack(
        below(.trackNo, .trackTotal),
      ),
      .overDiscTotal => l10n.tagEditErrorOverDisc(below(.discNo, .discTotal)),
      .tooLong => l10n.tagEditErrorTooLong,
    };
  }

  /// A change that empties the field, as a save would store it.
  bool _clears(TrackEditField f) => cleanTagText(draft.shown(f)) == null;

  String? _originLine(AppLocalizations l10n, TrackEditField f) {
    final origin = draft.origin(f);
    if (origin == null) return null;
    final raw = origin.value;
    final value = raw == null
        ? l10n.tagEditOriginMany
        : raw.isEmpty
        ? l10n.tagEditOriginEmpty
        : (f == .language ? tagLanguageName(l10n, raw) : raw);
    final song = origin.song;
    return switch (song?.type) {
      null => l10n.tagEditOriginMixed(value),
      .file => l10n.tagEditOriginFile(value),
      .cloud => l10n.tagEditOriginCloud(song!.sourceName, value),
      .plugin => l10n.tagEditOriginPlugin(song!.sourceName, value),
    };
  }

  /// The line under a field: what a change does, a hint, the original. A
  /// number pair has one line for its [fields].
  String? _support(AppLocalizations l10n, List<TrackEditField> fields) {
    final count = draft.songs.length;
    final f = fields.first;
    final typed = fields.where(draft.isTyped).toList();
    final parts = [
      if (draft.multi && typed.isNotEmpty)
        typed.every(_clears)
            ? l10n.tagEditClearIn(count)
            : l10n.tagEditWriteTo(count)
      else if (draft.multi && fields.any((f) => draft.shown(f) == null))
        l10n.tagEditKeepEach
      else if (!draft.multi &&
          f == .title &&
          _clears(f) &&
          draft.songs.first.hasFileName)
        l10n.tagEditTitleHint
      else if (f == .albumArtist)
        l10n.tagEditAlbumArtistHint,
      ?fields.map((f) => _originLine(l10n, f)).nonNulls.firstOrNull,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  (String?, IconData?) _undo(AppLocalizations l10n, TrackEditField f) {
    if (draft.locked(f)) return (l10n.tagEditUndoSource, KIcons.undo);
    if (draft.isReverted(f)) return (l10n.tagEditUndoKeep, KIcons.undo);
    if (!draft.isTyped(f)) return (null, null);
    return draft.multi
        ? (l10n.tagEditUndoEach, KIcons.reset)
        : (l10n.tagEditUndo, KIcons.undo);
  }

  Widget _field(
    BuildContext context,
    WidgetRef ref,
    TrackEditField f,
    String label, {
    NameField? source,
    bool numeric = false,
    int lines = 1,
  }) {
    final l10n = AppLocalizations.of(context);
    final (undoLabel, undoIcon) = _undo(l10n, f);
    return TagField(
      key: ValueKey(f),
      controller: controllers[f]!,
      label: label,
      changedMark: draft.changed(f) ? l10n.tagEditChanged : null,
      hint: draft.shown(f) == null ? l10n.tagEditMultiple : null,
      support: _support(l10n, [f]),
      error: _error(l10n, f, errors[f]),
      undoLabel: undoLabel,
      undoIcon: undoIcon,
      onUndo: () => onUndo(f),
      onChanged: (text) => onType(f, text),
      enabled: enabled,
      numeric: numeric,
      lines: lines,
      autofocus: focus == f,
      desktop: desktop,
      dock: dock,
      suggestions: source == null ? null : _suggestions(context, ref, source),
    );
  }

  TagSuggestions _suggestions(
    BuildContext context,
    WidgetRef ref,
    NameField field,
  ) {
    final l10n = AppLocalizations.of(context);
    ArtistSplitRules rules() {
      final current = ref.read(currentReadRulesProvider);
      return field == .genre ? current.genreSplit : current.artistSplit;
    }

    final (inLibrary, top, icon) = switch (field) {
      .artist => (
        l10n.tagEditInLibraryArtist,
        l10n.tagEditTopArtist,
        KIcons.artists,
      ),
      .albumArtist => (
        l10n.tagEditInLibraryAlbumArtist,
        l10n.tagEditTopAlbumArtist,
        KIcons.albumArtist,
      ),
      .composer => (
        l10n.tagEditInLibraryComposer,
        l10n.tagEditTopComposer,
        KIcons.artists,
      ),
      .album => (
        l10n.tagEditInLibraryAlbum,
        l10n.tagEditTopAlbum,
        KIcons.albums,
      ),
      .genre => (
        l10n.tagEditInLibraryGenre,
        l10n.tagEditTopGenre,
        KIcons.genres,
      ),
    };
    final store = ref.read(tagEditorStoreProvider);
    return (
      names: () => store.names(field),
      split: (text) {
        // An album name is one value.
        if (field == .album) return ('', text);
        final segments = rules().segments(text);
        final last = segments.lastIndexWhere((s) => s.separator);
        var at = 0;
        for (var i = 0; i <= last; i++) {
          at += segments[i].text.length;
        }
        while (at < text.length && text[at] == ' ') {
          at++;
        }
        return (text.substring(0, at), text.substring(at));
      },
      taken: (prefix) => [
        if (prefix.isNotEmpty)
          for (final n in artistsForRow([prefix], rules: rules())) n.name,
      ],
      inLibrary: inLibrary,
      top: top,
      icon: icon,
      detail: (name) =>
          [?name.detail, l10n.tagEditSongs(name.songs)].join(' · '),
    );
  }

  /// How the app will split the names, with the running rules.
  Widget _preview(BuildContext context, WidgetRef ref, TrackEditField f) {
    final raw = draft.shown(f)?.trim() ?? '';
    final rules = ref.watch(currentReadRulesProvider);
    if (raw.isEmpty) return const SizedBox.shrink();
    final genre = f == .genre;
    final split = genre ? rules.genreSplit : rules.artistSplit;
    final names = [
      for (final n in artistsForRow([raw], rules: split)) n.name,
    ];
    // Only the marks the running rules really leave alone are explained.
    // A longer separator ("&&") can use a mark that splits nothing alone.
    final used = split.segments(raw).where((s) => s.separator).toList();
    final kept = [
      if (!genre)
        for (final mark in [',', '&'])
          if (raw.contains(mark) &&
              !split.segments('a $mark b').any((s) => s.separator) &&
              !used.any((s) => s.text.contains(mark)))
            mark,
    ];
    final odd = kept.isNotEmpty;
    if (names.length < 2 && !odd) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final title = switch (f) {
      .artist => l10n.tagEditSplitArtists(names.length),
      .albumArtist => l10n.tagEditSplitAlbumArtists(names.length),
      .composer => l10n.tagEditSplitComposers(names.length),
      _ => l10n.tagEditSplitGenres(names.length),
    };
    final page = ref.watch(tagSplitPageProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: theme.textTheme.bodySmall)),
              TextButton(
                onPressed: !enabled || page == null
                    ? null
                    : () => unawaited(
                        showKFullPage<void>(
                          context,
                          builder: (c) => page(c, genre: genre),
                        ),
                      ),
                child: Text(l10n.tagEditSeparators),
              ),
            ],
          ),
          Wrap(
            spacing: KSpace.x2,
            runSpacing: KSpace.x1,
            children: [
              for (final name in names)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: KRadius.xs,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: KSpace.x2,
                      vertical: KSpace.x1,
                    ),
                    child: Text(name, style: theme.textTheme.labelMedium),
                  ),
                ),
            ],
          ),
          if (odd)
            Padding(
              padding: const EdgeInsets.only(top: KSpace.x1),
              child: Text(
                l10n.tagEditSplitNote(switch (kept) {
                  [','] => 'comma',
                  ['&'] => 'amp',
                  _ => 'both',
                }),
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  /// "Track 3 / 12": number and total in one field. With [totalOnly] the
  /// number is hidden, and nothing here reads or changes it.
  Widget _pair(
    BuildContext context,
    TrackEditField no,
    TrackEditField total,
    String label,
    String totalLabel, {
    bool totalOnly = false,
  }) {
    final l10n = AppLocalizations.of(context);
    final fields = [if (!totalOnly) no, total];
    final error = errors[no];
    Widget input(TrackEditField f, String name) => Expanded(
      child: Semantics(
        label: '$name${draft.changed(f) ? ' ${l10n.tagEditChanged}' : ''}',
        validationResult: error == null
            ? SemanticsValidationResult.none
            : SemanticsValidationResult.invalid,
        // reuse-ok: raw-text-field: a bare number inside a shared box
        child: TextField(
          key: ValueKey(f),
          controller: controllers[f],
          enabled: enabled,
          autofocus: focus == f,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (text) => onType(f, text),
          style: Theme.of(context).textTheme.bodyLarge,
          decoration: InputDecoration(
            isCollapsed: true,
            filled: false,
            border: InputBorder.none,
            focusedBorder: InputBorder.none,
            enabledBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            hintText: draft.shown(f) == null ? '…' : '–',
          ),
        ),
      ),
    );
    // The ring goes round the whole pair, as round any other field.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: Builder(
        builder: (context) => InputDecorator(
          isEmpty: false,
          isFocused: Focus.of(context).hasFocus,
          decoration: tagFieldDecoration(
            context,
            desktop: desktop,
            label: tagFieldLabel(
              label,
              fields.any(draft.changed) ? l10n.tagEditChanged : null,
            ),
            error: _error(l10n, no, error),
            helper: _support(l10n, fields),
            suffix: fields.any((f) => draft.changed(f) || draft.locked(f))
                ? _pairUndo(l10n, fields)
                : null,
          ),
          child: Row(
            spacing: KSpace.x2,
            children: [
              if (totalOnly)
                Text(l10n.tagEditTotal)
              else ...[
                input(no, label),
                const Text('/'),
              ],
              input(total, totalLabel),
            ],
          ),
        ),
      ),
    );
  }

  /// One button for the numbers of a pair.
  Widget _pairUndo(AppLocalizations l10n, List<TrackEditField> fields) {
    final changed = fields.where(draft.changed).toList();
    final (label, icon) = _undo(
      l10n,
      changed.firstOrNull ??
          fields.firstWhere(draft.locked, orElse: () => fields.first),
    );
    return KIconButton(
      icon: icon ?? KIcons.undo,
      tooltip: label ?? l10n.tagEditUndo,
      onPressed: !enabled
          ? null
          : () {
              for (final f
                  in changed.isEmpty ? fields.where(draft.locked) : changed) {
                onUndo(f);
              }
            },
    );
  }

  Widget _language(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    const f = TrackEditField.language;
    final value = draft.shown(f);
    final (undoLabel, undoIcon) = _undo(l10n, f);
    final guess = draft.multi ? null : draft.songs.first.detectedLanguage;
    final shown = switch (value) {
      null => l10n.tagEditMultiple,
      '' => [
        l10n.tagEditLangUnset,
        if (guess != null) l10n.tagEditLangGuess(tagLanguageName(l10n, guess)),
      ].join(' · '),
      final code => '${tagLanguageName(l10n, code)} · $code',
    };
    // Its own context, so the scroll below centers this box, not the form.
    return Builder(
      builder: (context) => Semantics(
        button: true,
        child: InkWell(
          borderRadius: KRadius.md,
          onTap: enabled ? () => unawaited(_pickLanguage(context)) : null,
          autofocus: focus == f,
          // A text field scrolls itself into view; this box does not.
          onFocusChange: (has) {
            if (has && focus == f) {
              unawaited(Scrollable.ensureVisible(context, alignment: 0.5));
            }
          },
          child: InputDecorator(
            decoration: tagFieldDecoration(
              context,
              desktop: desktop,
              label: tagFieldLabel(
                l10n.tagEditFieldLanguage,
                draft.changed(f) ? l10n.tagEditChanged : null,
              ),
              helper: _support(l10n, [f]),
              suffix: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (undoIcon != null)
                    KIconButton(
                      icon: undoIcon,
                      tooltip: undoLabel!,
                      onPressed: enabled ? () => onUndo(f) : null,
                    ),
                  const Padding(
                    padding: EdgeInsets.only(right: KSpace.x3),
                    child: Icon(KIcons.collapse),
                  ),
                ],
              ),
            ),
            child: Text(
              shown,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontStyle: value == null || value.isEmpty
                    ? FontStyle.italic
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _languages = ['vie', 'eng', 'jpn', 'kor', 'zho', 'fra', 'zxx'];

  static const _keep = '__keep';

  Future<void> _pickLanguage(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    const f = TrackEditField.language;
    final value = draft.shown(f);
    final guess = draft.multi ? null : draft.songs.first.detectedLanguage;
    final several = draft.songs.map((s) => s.value(f)).toSet().length > 1;
    final picked = await showSelectionPicker<String>(
      context,
      title: Text(l10n.tagEditFieldLanguage),
      closeTooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      selected: value ?? _keep,
      options: [
        if (several)
          SelectionOption(value: _keep, title: Text(l10n.tagEditLangKeep)),
        SelectionOption(
          value: '',
          title: Text(l10n.tagEditLangUnset),
          subtitle: Text(
            guess == null
                ? l10n.tagEditLangUnsetSub
                : l10n.tagEditLangUnsetGuessSub(tagLanguageName(l10n, guess)),
          ),
        ),
        for (final code in [
          ..._languages,
          // A tag outside the list stays choosable.
          if (value != null && value.isNotEmpty && !_languages.contains(value))
            value,
        ])
          SelectionOption(
            value: code,
            title: Text(tagLanguageName(l10n, code)),
            subtitle: Text(code == 'zxx' ? l10n.tagEditLangNoneSub : code),
          ),
      ],
    );
    if (picked == null) return;
    if (picked == _keep) {
      if (draft.changed(f)) onUndo(f);
    } else {
      onType(f, picked, picked: true);
    }
  }
}

/// A group heading of the screen.
class TagGroupTitle extends StatelessWidget {
  const TagGroupTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.only(top: KSpace.x4),
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// The picture of the song, or the three stacked ones of several songs.
class TagCovers extends StatelessWidget {
  const TagCovers({
    super.key,
    required this.songs,
    required this.size,
    required this.desktop,
  });

  final List<EditorSong> songs;
  final double size;
  final bool desktop;

  Widget _cover(BuildContext context, TrackInfo info, double side) {
    if (info.coverKey == null && info.remote == null && songs.length == 1) {
      final theme = Theme.of(context);
      return Container(
        width: side,
        height: side,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: KRadius.sm,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(KIcons.imageOff),
            Flexible(
              child: Text(
                AppLocalizations.of(context).tagEditNoCover,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall,
                overflow: TextOverflow.fade,
              ),
            ),
          ],
        ),
      );
    }
    return TrackCover(
      art: TrackArt.of(info),
      size: CoverSize.thumb,
      dimension: side,
      radius: KRadius.sm,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (songs.length == 1) return _cover(context, songs.first.info, size);
    final scheme = Theme.of(context).colorScheme;
    // Mockup: the first song at the back, top right.
    final side = size * (desktop ? 104 / 200 : 76 / 104);
    final dx = desktop ? size * 48 / 200 : (size - side) / 2;
    final dy = desktop ? size * 14 / 200 : (size - side) / 2;
    final shown = songs.take(3).toList();
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: side + 2 * dy,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = 0; i < shown.length; i++)
              Positioned(
                left: (2 - i) * dx,
                top: i * dy,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: KRadius.sm,
                    border: Border.all(
                      color: desktop
                          ? scheme.surfaceContainerHigh
                          : scheme.surface,
                      width: 2,
                      strokeAlign: BorderSide.strokeAlignOutside,
                    ),
                  ),
                  child: _cover(context, shown[i].info, side),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The read-only group of one song: its file, or its plugin.
class TagFileRows extends StatelessWidget {
  const TagFileRows({super.key, required this.song});

  final EditorSong song;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final format = formatFromLocator(song.locator);
    final rows = switch (song.type) {
      .plugin => [
        (KIcons.extension, l10n.tagEditRowPlugin, song.sourceName),
        (KIcons.info, l10n.tagEditRowSongCode, song.locator),
      ],
      .cloud => [
        (
          KIcons.online,
          l10n.tagEditRowSource,
          '${song.sourceName} · ${tagSourceKindName(context, song.sourceKind)}',
        ),
        // A Subsonic song has no path.
        if (song.relPath.isNotEmpty)
          (KIcons.folders, l10n.tagEditRowPath, song.relPath),
      ],
      .file => [
        (
          KIcons.musicFile,
          l10n.tagEditRowFormat,
          format?.toUpperCase() ?? l10n.tagEditUnknown,
        ),
        (
          KIcons.info,
          l10n.tagEditRowBitrate,
          song.bitrate == null ? l10n.tagEditUnknown : '${song.bitrate} kbps',
        ),
        (
          KIcons.info,
          l10n.tagEditRowSampleRate,
          song.sampleRate == null
              ? l10n.tagEditUnknown
              : l10n.libraryInfoSampleRateValue(
                  formatKhz(song.sampleRate!, l10n.localeName),
                ),
        ),
        (
          KIcons.info,
          l10n.tagEditRowBitDepth,
          song.bitDepth == null ? l10n.tagEditUnknown : '${song.bitDepth}-bit',
        ),
        (
          KIcons.info,
          l10n.tagEditRowSize,
          song.sizeBytes == null
              ? l10n.tagEditUnknown
              : formatBytes(song.sizeBytes!, l10n.localeName),
        ),
        (KIcons.folders, l10n.tagEditRowFile, song.filePath ?? song.relPath),
      ],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TagGroupTitle(
          song.type == .plugin
              ? l10n.tagEditGroupSource
              : l10n.tagEditGroupFile,
        ),
        for (final (icon, title, value) in rows)
          TagInfoRow(
            icon: icon,
            title: title,
            value: value,
            action: song.type == .file && title == l10n.tagEditRowFile
                ? KIconButton(
                    icon: KIcons.copy,
                    tooltip: l10n.tagEditCopyPath,
                    onPressed: () async {
                      final copied = await copyText(context, value);
                      if (!context.mounted) return;
                      // The desktop dialog has a toast host of its own.
                      KSheetToastHost.show(
                        context,
                        copied
                            ? l10n.tagEditCopied
                            : l10n.libraryMenuCopyFailed,
                      );
                    },
                  )
                : null,
          ),
      ],
    );
  }
}

/// A row that only shows: an icon, two lines, an optional button.
class TagInfoRow extends StatelessWidget {
  const TagInfoRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    this.action,
  });

  final IconData icon;
  final String title;
  final String value;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.x2),
      child: Row(
        spacing: KSpace.x3,
        children: [
          Icon(icon, size: KIconSize.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyMedium),
                Text(value, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// "3:20", or nothing while the duration is unknown.
String? tagDuration(EditorSong song) => song.durationMs == null
    ? null
    : formatClock(Duration(milliseconds: song.durationMs!));
