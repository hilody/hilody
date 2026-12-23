import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../database/database.dart' show PluginRow;
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/song_lookup/song_candidate.dart';
import '../../domain/song_lookup/song_fill.dart';
import '../../domain/song_lookup/song_match.dart';
import '../../domain/tags/tag_editor.dart';
import '../../domain/tags/track_edits.dart';
import '../../state/scan/read_rules_settings.dart';
import '../../state/song_lookup/song_lookup_providers.dart';
import 'song_lookup_compare.dart';
import 'tag_field.dart';

final _log = Logger('library.song_lookup');

const _maxQueryLength = 300;

/// After this long a running lookup says why it takes so long.
const songLookupSlowAfter = Duration(seconds: 5);

enum _Step { find, compare, pick }

/// Looks the one song of [draft] up and lets the user choose what to fill in.
/// The chosen rows, or null when closed. [draft] is only read.
Future<List<SongFillRow>?> showSongLookup(
  BuildContext context, {
  required TagDraft draft,
}) => showKSheet<List<SongFillRow>>(
  context,
  maxWidth: 460,
  desktopMaxHeight: 720,
  fixedHeight: true,
  // Dragging down would skip the step back.
  draggable: false,
  builder: (context) => _SongLookupSheet(draft: draft),
);

class _SongLookupSheet extends ConsumerStatefulWidget {
  const _SongLookupSheet({required this.draft});

  final TagDraft draft;

  @override
  ConsumerState<_SongLookupSheet> createState() => _SongLookupSheetState();
}

class _SongLookupSheetState extends ConsumerState<_SongLookupSheet> {
  final _title = TextEditingController();
  final _artist = TextEditingController();
  final _focus = FocusNode(debugLabel: 'song lookup', skipTraversal: true);
  _Step _step = _Step.find;

  /// The plugin of the last search, and the one the texts name.
  PluginRow? _asked;
  PluginRow? _row;

  RunCancel? _cancel;
  bool _running = false;
  bool _slow = false;
  Timer? _slowTimer;
  SongLookupResult? _result;
  List<SongMatch> _matches = const [];
  Timer? _countdown;

  /// The seconds a busy server was first said to need.
  int _busySeconds = 0;

  SongMatch? _match;
  SongQuery _query = const SongQuery(title: '');
  SongRelease? _release;
  SongFill? _fill;
  final _ticked = <TrackEditField>{};
  bool _group = true;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    final query = songLookupQuery(
      draft.shown(.title) ?? '',
      draft.shown(.artist) ?? '',
      rules: ref.read(currentReadRulesProvider).artistSplit,
    );
    _title.text = _limit(query.title);
    _artist.text = _limit(query.artist);
  }

  static String _limit(String text) =>
      text.characters.take(_maxQueryLength).toString();

  @override
  void dispose() {
    _stop();
    _title.dispose();
    _artist.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _stop() {
    _cancel?.cancel();
    _cancel = null;
    _slowTimer?.cancel();
    _countdown?.cancel();
    _running = false;
    _slow = false;
  }

  DateTime _now() => ref.read(songLookupPacerProvider).now();

  Duration get _busyLeft {
    final result = _result;
    if (result is! SongLookupServerBusy) return Duration.zero;
    final left = result.until.difference(_now());
    return left.isNegative ? Duration.zero : left;
  }

  static int _ceilSeconds(Duration d) => (d.inMilliseconds / 1000).ceil();

  bool get _canSearch =>
      !_running && _busyLeft == Duration.zero && _title.text.trim().isNotEmpty;

  /// The main button: turns the setting on first when it is off.
  Future<void> _go() async {
    if (!_canSearch) return;
    if (!ref.read(songLookupEnabledProvider)) {
      final messenger = ScaffoldMessenger.of(context);
      final failed = AppLocalizations.of(context).settingsSaveFailed;
      try {
        await ref.read(songLookupEnabledProvider.notifier).set(true);
      } on Object catch (e, st) {
        // The user agreed: search anyway.
        _log.warning('saving the lookup setting failed', e, st);
        showAppSnackBarOn(messenger, failed);
      }
      if (!mounted) return;
    }
    await _search();
  }

  Future<void> _search() async {
    if (!_canSearch) return;
    _stop();
    final cancel = _cancel = RunCancel();
    // The pressed button gets disabled: keep Esc in this sheet.
    _focus.requestFocus();
    setState(() {
      _asked = ref.read(songLookupPluginProvider);
      _running = true;
      _result = null;
    });
    _slowTimer = Timer(songLookupSlowAfter, () {
      if (mounted) setState(() => _slow = true);
    });
    final query = SongQuery(
      title: _title.text.trim(),
      artist: _artist.text.trim(),
    );
    final result = await ref
        .read(songLookupClientProvider)
        .search(query, cancel: cancel);
    if (!mounted || _cancel != cancel || result is SongLookupCancelled) return;
    _slowTimer?.cancel();
    setState(() {
      _running = false;
      _slow = false;
      _result = result;
      if (result is SongLookupFound) {
        _query = result.query;
        _matches = rankSongMatches(
          query: result.query,
          candidates: result.candidates,
          albums: songAlbums(widget.draft),
          durationMs: widget.draft.songs.single.durationMs,
          rules: ref.read(currentReadRulesProvider).artistSplit,
        );
      }
    });
    if (result is SongLookupServerBusy) {
      _busySeconds = _ceilSeconds(_busyLeft);
      _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted || _busyLeft == Duration.zero) timer.cancel();
        if (mounted) setState(() {});
      });
    }
  }

  /// The setting was turned off: nothing found stays.
  void _reset() => setState(() {
    _stop();
    _result = null;
    _step = _Step.find;
  });

  void _buildFill() {
    _fill = buildSongFill(
      widget.draft,
      match: _match!,
      query: _query,
      release: _release,
      rules: ref.read(currentReadRulesProvider).artistSplit,
    );
  }

  void _compare(SongMatch match) {
    _focus.requestFocus();
    setState(() {
      _match = match;
      _release = null;
      _buildFill();
      _ticked
        ..clear()
        ..addAll([
          for (final r in [..._fill!.rows, ..._fill!.albumRows])
            if (r.ticked) r.cells.first.field,
        ]);
      _group = true;
      _step = _Step.compare;
    });
  }

  void _pick(SongRelease release) {
    _focus.requestFocus();
    setState(() {
      _release = release;
      _buildFill();
      // The title and artist keep their ticks; the album starts over.
      _ticked.removeWhere((f) => f != .title && f != .artist);
      _group = true;
      _step = _Step.compare;
    });
  }

  void _back() {
    _focus.requestFocus();
    setState(() => _step = _step == _Step.pick ? _Step.compare : _Step.find);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(songLookupEnabledProvider, (_, on) {
      if (!on) _reset();
    });
    final l10n = AppLocalizations.of(context);
    final enabled = ref.watch(songLookupEnabledProvider);
    final plugin = ref.watch(songLookupPluginProvider);
    _row = plugin ?? _row;
    final name = _row?.name ?? '';
    // Like Back and Esc: one step, then the sheet.
    final close = TextButton(
      onPressed: () => unawaited(Navigator.of(context).maybePop()),
      child: Text(
        _step == _Step.find ? l10n.tagEditLookupClose : l10n.tagEditCancel,
      ),
    );
    final Widget frame;
    switch (_step) {
      case _Step.find:
        frame = _find(l10n, enabled: enabled, plugin: plugin, close: close);
      case _Step.compare:
        final fill = _fill!;
        final selected = songSelectedRows(fill, _ticked, group: _group);
        frame = SongLookupFrame(
          scrollKey: _match!.candidate.id,
          title: l10n.tagEditFillTitle,
          subtitle: _candidateLine(_match!.candidate),
          onBack: _back,
          body: SongCompareBody(
            draft: widget.draft,
            match: _match!,
            fill: fill,
            source: name,
            ticked: _ticked,
            group: _group,
            onTick: (f) => setState(
              () => _ticked.contains(f) ? _ticked.remove(f) : _ticked.add(f),
            ),
            onGroup: () => setState(() => _group = !_group),
            onPickAlbum: () {
              _focus.requestFocus();
              setState(() => _step = _Step.pick);
            },
          ),
          actions: [
            close,
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(selected),
              child: Text(
                selected.isEmpty
                    ? l10n.tagEditFillApplyNone
                    : l10n.tagEditFillApply(selected.length),
              ),
            ),
          ],
        );
      case _Step.pick:
        frame = SongLookupFrame(
          scrollKey: 'pick',
          title: l10n.tagEditFillPickTitle,
          subtitle: _candidateLine(_match!.candidate),
          onBack: _back,
          body: SongReleaseList(
            releases: _fill!.releases,
            selected: _release,
            onPick: _pick,
          ),
          actions: [close],
        );
    }
    return PopScope(
      canPop: _step == _Step.find,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Focus(focusNode: _focus, child: frame),
    );
  }

  static String _candidateLine(SongCandidate c) =>
      '${c.title} · ${c.artists.join(', ')}';

  Widget _find(
    AppLocalizations l10n, {
    required bool enabled,
    required PluginRow? plugin,
    required Widget close,
  }) {
    final name = _row?.name ?? '';
    final row = _row;
    final hosts = row == null
        ? ''
        : ref.read(pluginRowsProvider).manifestOf(row)?.hosts.join(', ') ?? '';
    if (plugin == null) {
      return SongLookupFrame(
        scrollKey: 'gone',
        title: l10n.tagEditLookupTitle,
        body: SongLookupNotice(
          child: KInlineNotice(
            icon: KIcons.info,
            message: l10n.tagEditLookupRemoved(name),
          ),
        ),
        actions: [close],
      );
    }
    final empty = _title.text.trim().isEmpty;
    final asked = _asked;
    final updated =
        asked != null &&
        (asked.installId != plugin.installId ||
            asked.updatedAt != plugin.updatedAt);
    final fields = Column(
      spacing: KSpace.x2,
      children: [
        _field(l10n.tagEditFieldTitle, _title, enabled: enabled),
        _field(l10n.tagEditFieldArtist, _artist, enabled: enabled),
      ],
    );
    final Widget? state;
    if (empty) {
      state = Semantics(
        liveRegion: true,
        child: SongLookupNote(l10n.tagEditLookupNeedTitle),
      );
    } else if (!enabled) {
      state = null;
    } else if (_running) {
      state = _spinner(l10n, name);
    } else if (updated) {
      state = _retry(l10n, l10n.tagEditLookupUpdated(name));
    } else {
      state = switch (_result) {
        null =>
          songTitleIsFileName(widget.draft)
              ? SongLookupNote(l10n.tagEditLookupFromFileName)
              : null,
        SongLookupFound() => SongResultList(
          matches: _matches,
          source: name,
          durationMs: widget.draft.songs.single.durationMs,
          onPick: _compare,
        ),
        SongLookupNotFound() => _notFound(l10n, name),
        SongLookupNoConnection() => _retry(
          l10n,
          l10n.tagEditLookupNetwork(name),
          icon: KIcons.offlineNetwork,
        ),
        SongLookupServerBusy(:final until) => _busy(l10n, name, until),
        SongLookupAppBusy() => _retry(l10n, l10n.tagEditLookupAppBusy),
        SongLookupPluginRemoved() || SongLookupPluginUpdated() => _retry(
          l10n,
          l10n.tagEditLookupUpdated(name),
        ),
        SongLookupPluginFailed() => _retry(
          l10n,
          l10n.tagEditLookupPluginError(name),
          icon: KIcons.errorCircle,
        ),
        // The plugin is there again: an earlier answer says nothing.
        SongLookupNoPlugin() ||
        SongLookupOff() ||
        SongLookupCancelled() => null,
      };
    }
    return SongLookupFrame(
      scrollKey: '${_result.runtimeType} $_running $enabled',
      title: l10n.tagEditLookupTitle,
      top: enabled ? fields : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Off: the explanation and the fields scroll together, so the button
          // stays on screen at large text.
          if (!enabled) ...[
            SongLookupNote(
              l10n.tagEditLookupConsent(name, hosts),
              strong: true,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
              child: fields,
            ),
          ] else
            SongLookupNote(l10n.tagEditLookupReady(name, hosts)),
          ?state,
        ],
      ),
      actions: [
        close,
        FilledButton(
          onPressed: _canSearch ? () => unawaited(_go()) : null,
          child: Text(
            enabled ? l10n.tagEditLookupSearch : l10n.tagEditLookupEnableSearch,
          ),
        ),
      ],
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    required bool enabled,
  }) => TextField(
    controller: controller,
    textInputAction: TextInputAction.search,
    inputFormatters: [LengthLimitingTextInputFormatter(_maxQueryLength)],
    onChanged: (_) => setState(() {}),
    // Off: Enter never stands for "turn on and search".
    onSubmitted: (_) {
      if (enabled) unawaited(_search());
      _focus.requestFocus();
    },
    decoration: tagFieldDecoration(context, label: Text(label)),
  );

  Widget _spinner(AppLocalizations l10n, String name) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: KSpace.x3,
          children: [
            SizedBox.square(
              dimension: KIconSize.sm,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: MediaQuery.disableAnimationsOf(context) ? 0.3 : null,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: KSpace.x1,
                children: [
                  Text(
                    l10n.tagEditLookupRunning(name),
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (_slow)
                    Text(
                      l10n.tagEditLookupSlow,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _retry(
    AppLocalizations l10n,
    String message, {
    IconData icon = KIcons.info,
  }) => SongLookupNotice(
    child: KInlineNotice(
      icon: icon,
      message: message,
      actionLabel: l10n.tagEditLookupRetry,
      onAction: () => unawaited(_search()),
    ),
  );

  Widget _busy(AppLocalizations l10n, String name, DateTime until) {
    final left = _busyLeft;
    if (left == Duration.zero) {
      return _retry(l10n, l10n.tagEditLookupBusyDone(name));
    }
    return SongLookupNotice(
      child: KInlineNotice(
        icon: KIcons.info,
        message: l10n.tagEditLookupBusyCount(name, _ceilSeconds(left)),
        // The seconds are not read out one by one.
        messageSemanticsLabel: l10n.tagEditLookupBusyCount(name, _busySeconds),
        actionLabel: l10n.tagEditLookupRetry,
        onAction: () => unawaited(_search()),
        retryAt: until,
        retryLabelOf: (_) => l10n.tagEditLookupRetry,
        readyAnnouncement: l10n.tagEditLookupBusyDone(name),
        retryNow: _now,
      ),
    );
  }

  Widget _notFound(AppLocalizations l10n, String name) {
    final artist = _artist.text.trim();
    final first = splitForCompare(
      artist,
      ref.read(currentReadRulesProvider).artistSplit,
    ).firstOrNull;
    final shorter = first != null && first != artist;
    return SongLookupNotice(
      child: KInlineNotice(
        icon: KIcons.info,
        message: l10n.tagEditLookupNone(name),
        actionLabel: shorter ? l10n.tagEditLookupOnlyArtist(first) : null,
        // Only changes the field: nothing is sent.
        onAction: shorter ? () => setState(() => _artist.text = first) : null,
      ),
    );
  }
}
