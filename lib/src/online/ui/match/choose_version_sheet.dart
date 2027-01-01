import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../library/domain/song_lookup/song_match.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/match/play_candidate.dart';
import '../../domain/match/play_result.dart';
import '../../domain/source/source_list.dart';
import '../../state/match/match_states.dart';
import '../../state/match/version_search.dart';
import '../../state/source/playing_sources_provider.dart';
import '../states/failure_style.dart';
import '../states/online_plugin_links.dart';
import '../states/rate_length.dart';
import 'version_row.dart';

const _width = 460.0;

/// "Chọn bản" / "Đổi bản" ([change]) for [wanted]. Writes and plays nothing:
/// the picked version, or null when closed.
///
/// [change] and [search] ask the Library and every source on opening;
/// otherwise the sheet shows what the lookup already found ([versions], [failed]). [leading] rows
/// stand above the list; [isCurrent] marks the version in use.
///
/// [pinned] versions stand first at once, whatever the search says, and a
/// caller tells them apart by identity. The installs of [exclude] are neither
/// asked nor listed. With [noneText] (looking elsewhere for a song) it says
/// that when nothing is found, under the caller's own [caption].
Future<PlayVersion?> showChooseVersionSheet(
  BuildContext context, {
  required WantedSong wanted,
  String? caption,
  bool change = false,
  bool search = false,
  List<PlayMatch<PlayVersion>> versions = const [],
  Map<String, OnlineFailure> failed = const {},
  List<Widget> leading = const [],
  bool Function(PlayVersion version)? isCurrent,
  List<PlayVersion> pinned = const [],
  Set<String> exclude = const {},
  String? noneText,
}) => showKSheet<PlayVersion>(
  context,
  maxWidth: _width,
  builder: (_) => _ChooseVersion(
    wanted: wanted,
    caption: caption,
    change: change,
    search: search,
    versions: versions,
    failed: failed,
    leading: leading,
    isCurrent: isCurrent,
    pinned: pinned,
    exclude: exclude,
    noneText: noneText,
  ),
);

/// Words of another take that are said as "Bản live".
final _liveWords = RegExp(
  '^(?:live|concert|ao vivo|en vivo|ライブ|라이브)',
  caseSensitive: false,
);

/// Why a version is another take: the word its listing was told by; null for
/// one that is not.
String? _takeName(AppLocalizations l10n, String word) => word.isEmpty
    ? null
    : _liveWords.hasMatch(word)
    ? l10n.onlineMatchTakeLive
    : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}';

/// Sure, or the same song where only a length is missing.
bool _isMain(PlayMatch<PlayVersion> m) =>
    m.sure ||
    m.sameSong &&
        m.match.reasons.length == 1 &&
        m.match.reasons.single == SongMatchReason.durationUnknown;

class _ChooseVersion extends ConsumerStatefulWidget {
  const _ChooseVersion({
    required this.wanted,
    required this.caption,
    required this.change,
    required this.search,
    required this.versions,
    required this.failed,
    required this.leading,
    required this.isCurrent,
    required this.pinned,
    required this.exclude,
    required this.noneText,
  });

  final WantedSong wanted;
  final String? caption;
  final bool change;
  final bool search;
  final List<PlayMatch<PlayVersion>> versions;
  final Map<String, OnlineFailure> failed;
  final List<Widget> leading;
  final bool Function(PlayVersion version)? isCurrent;
  final List<PlayVersion> pinned;
  final Set<String> exclude;
  final String? noneText;

  @override
  ConsumerState<_ChooseVersion> createState() => _ChooseVersionState();
}

class _ChooseVersionState extends ConsumerState<_ChooseVersion> {
  late final _words = '${widget.wanted.title} ${widget.wanted.artist}'.trim();
  late final _field = TextEditingController(text: _words);
  VersionSearch? _search;
  final _fieldFocus = FocusNode();

  /// Holds the first version row, where ↓ from the field lands.
  final _firstRow = FocusNode(canRequestFocus: false, skipTraversal: true);

  /// The user's own words of the last search; null while the app's own.
  String? _query;

  @override
  void initState() {
    super.initState();
    ref.listenManual(playingSourcesProvider, (_, next) {
      final rows = next.value;
      if (_search != null || (rows == null && !next.hasError)) return;
      final search = _search = VersionSearch(
        ref.read(playMatcherProvider),
        widget.wanted,
        sources: [
          for (final row in rows ?? const <SourceRowData>[])
            if (!widget.exclude.contains(row.installId)) row.installId,
        ],
        seed: widget.versions,
        failed: widget.failed,
      )..addListener(() => setState(() {}));
      if (widget.change || widget.search) search.askAll();
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _search?.dispose();
    _field.dispose();
    _fieldFocus.dispose();
    _firstRow.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _field.text.trim();
    _query = text.isEmpty || text == _words ? null : text;
    _search?.askAll(_query);
  }

  KeyEventResult _onFieldKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowDown ||
        !_field.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final row = _firstRow.descendants
        .where((n) => n.canRequestFocus)
        .firstOrNull;
    if (row == null) return KeyEventResult.ignored;
    row.requestFocus();
    return KeyEventResult.handled;
  }

  KeyEventResult _onFirstRowKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    _fieldFocus.requestFocus();
    return KeyEventResult.handled;
  }

  void _addSource() {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push<void>(onlineStreamingStoreLocation);
  }

  /// Not a row already pinned, nor a Library copy of an excluded source.
  bool _listed(PlayMatch<PlayVersion> m) => switch (m.item) {
    LibraryVersion(:final info) =>
      !widget.exclude.contains(info.remote?.installId) &&
          !widget.pinned.any(
            (p) => p is LibraryVersion && p.info.id == info.id,
          ),
    SourceVersion(:final installId, :final card) => !widget.pinned.any(
      (p) =>
          p is SourceVersion &&
          p.installId == installId &&
          p.card.id == card.id,
    ),
  };

  String _name(String installId) =>
      ref.read(remoteSourcesProvider).nameOf(installId) ?? '';

  String _failure(AppLocalizations l10n, String name, OnlineFailure failure) {
    final until = failure.until;
    return switch (failureStyleOf(failure.kind)) {
      OnlineFailureStyle.needsConfig =>
        failure.fieldTitles.isEmpty
            ? l10n.pluginsPageNeedsConfigTitle(name)
            : '$name · '
                  '${l10n.onlineNeedsConfigTitle(failure.fieldTitles.join(', '))}',
      OnlineFailureStyle.rateLimited =>
        '$name · ${failure.retryAfter != null && until != null ? l10n.onlineRateLimitedTitle(rateLengthText(l10n, failure.retryAfter!)) : l10n.onlineRateLimitedNoTime}',
      _ => l10n.onlineMatchNoAnswer(name),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final soft = theme.colorScheme.onSurfaceVariant;
    final wanted = widget.wanted;
    final search = _search;
    final versions = [
      for (final m in search?.versions ?? widget.versions)
        if (_listed(m)) m,
    ];
    final failed = search?.failed ?? widget.failed;
    final busy = search == null || search.busy;
    final main = versions.where(_isMain);
    final other = versions.where((m) => !_isMain(m));
    final empty = !busy && versions.isEmpty && failed.isEmpty;
    final ms = wanted.durationMs;
    // "Pick one" needs one to pick: with only failed sources there is none.
    final caption = widget.noneText != null
        ? widget.caption
        : empty
        ? l10n.onlineMatchCaptionNone
        : widget.caption ??
              (widget.change
                  ? l10n.onlineMatchCaptionChange
                  : busy || versions.isNotEmpty
                  ? l10n.onlineMatchCaptionPick
                  : null);
    final first =
        widget.pinned.firstOrNull ??
        (main.firstOrNull ?? other.firstOrNull)?.item;
    Widget row(PlayVersion version, {String? take, int? wantedMs}) => Focus(
      focusNode: identical(version, first) ? _firstRow : null,
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: identical(version, first) ? _onFirstRowKey : null,
      child: VersionRow(
        version: version,
        take: take,
        wantedMs: wantedMs,
        current: widget.isCurrent?.call(version) ?? false,
        onTap: () => Navigator.of(context).pop(version),
      ),
    );
    Widget found(PlayMatch<PlayVersion> m) => row(
      m.item,
      take: _takeName(l10n, m.match.candidate.version),
      wantedMs: ms,
    );
    Widget inset(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.x4,
        vertical: KSpace.x2,
      ),
      child: child,
    );
    // One scroll for all of it: large text must not overflow the sheet.
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(top: KSpace.x2, bottom: KSpace.x4),
      children: [
        inset(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: KSpace.x1,
            children: [
              Semantics(
                header: true,
                child: Text(
                  widget.change
                      ? l10n.onlineMatchChange
                      : l10n.onlineMatchChoose,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              Text(
                [
                  '“${wanted.title}”',
                  if (wanted.artist.isNotEmpty) wanted.artist,
                  if (ms != null) formatClock(Duration(milliseconds: ms)),
                ].join(' · '),
                style: theme.textTheme.bodyMedium?.copyWith(color: soft),
              ),
              if (caption != null)
                Text(
                  caption,
                  style: theme.textTheme.bodyMedium?.copyWith(color: soft),
                ),
            ],
          ),
        ),
        inset(
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onFieldKey,
            child: KFilterField(
              controller: _field,
              focusNode: _fieldFocus,
              hint: l10n.onlineMatchSearchHint,
              persistent: true,
              autofocus: FormFactor.of(context) == FormFactor.desktop,
              onSubmitted: (_) => _submit(),
              onSearch: _submit,
              searchTooltip: l10n.onlineMatchSearchHint,
              onClose: () {},
            ),
          ),
        ),
        ...widget.leading,
        for (final version in widget.pinned) row(version),
        for (final m in main) found(m),
        if (other.isNotEmpty) ...[
          inset(
            Text(
              l10n.onlineMatchOtherVersions,
              style: theme.textTheme.titleSmall?.copyWith(
                color: soft,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final m in other) found(m),
        ],
        if (busy)
          inset(
            Semantics(
              liveRegion: true,
              child: Row(
                spacing: KSpace.x3,
                children: [
                  const KSpinner(),
                  Expanded(
                    child: Text(
                      search == null || search.pending.isEmpty
                          ? l10n.onlineMatchFinding
                          : l10n.onlineMatchSearching(
                              search.pending.map(_name).join(', '),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (empty) ...[
          inset(
            Semantics(
              liveRegion: true,
              child: Text(widget.noneText ?? l10n.onlineMatchNoneBody),
            ),
          ),
          inset(
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonalIcon(
                onPressed: _addSource,
                icon: const Icon(KIcons.add, size: KIconSize.sm),
                label: Text(l10n.onlineAddSource),
              ),
            ),
          ),
        ],
        for (final e in failed.entries)
          inset(
            Row(
              spacing: KSpace.x2,
              children: [
                Expanded(
                  child: Text(
                    _failure(l10n, _name(e.key), e.value),
                    style: theme.textTheme.bodyMedium?.copyWith(color: soft),
                  ),
                ),
                TextButton(
                  onPressed: search == null
                      ? null
                      : () => search.retry(e.key, _query),
                  child: Text(l10n.onlineRetry),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
