import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';

/// Lines of the card before "Xem thêm".
const _shownLines = 3;

/// The lines of the sources still searched: one each while nothing is listed,
/// then one for all of them, so the results are not pushed down.
List<SourceStatus> searchingStatuses(
  AppLocalizations l10n,
  List<({Object key, String name, Widget mark})> sources, {
  required bool listed,
}) {
  if (sources.isEmpty) return const [];
  if (listed) {
    return [
      SourceStatus(
        key: #searching,
        mark: const SizedBox.square(dimension: 32, child: Icon(KIcons.search)),
        name: l10n.librarySourcesSearching(sources.length),
        line: [for (final s in sources) s.name].join(', '),
        oneLine: true,
        searching: true,
      ),
    ];
  }
  return [
    for (final s in sources)
      SourceStatus(
        key: s.key,
        mark: s.mark,
        name: s.name,
        line: l10n.searchEverywhereSearching,
        searching: true,
      ),
  ];
}

/// One line the ↑ ↓ keys stop at, above the results of every source.
class SourceStatusLine extends StatelessWidget {
  const SourceStatusLine({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// What a [SourceStatusCard] says about one source.
class SourceStatus {
  const SourceStatus({
    required this.key,
    required this.mark,
    required this.name,
    this.line,
    this.oneLine = false,
    this.failed = false,
    this.lineIsError = false,
    this.searching = false,
    this.onRetry,
    this.retrying = false,
    this.retryAt,
    this.action,
    this.below,
  });

  final Object key;

  /// The picture of the source, 32.
  final Widget mark;
  final String name;
  final String? line;

  /// [line] is cut with "…" instead of wrapping.
  final bool oneLine;

  /// Puts the "!" on the corner of [mark].
  final bool failed;
  final bool lineIsError;
  final bool searching;
  final VoidCallback? onRetry;

  /// The retry button spins and does nothing.
  final bool retrying;

  /// No retry button before this time.
  final DateTime? retryAt;

  /// Another button of the line.
  final Widget? action;

  /// Under the line.
  final Widget? below;
}

/// One card of source lines: every one of [waiting], then three of [lines] and
/// "Xem thêm" for the rest.
class SourceStatusCard extends StatefulWidget {
  const SourceStatusCard({
    super.key,
    this.waiting = const [],
    this.lines = const [],
    required this.color,
    this.announce = false,
    this.now = DateTime.now,
  });

  final List<SourceStatus> waiting;
  final List<SourceStatus> lines;
  final Color color;

  /// A screen reader is told of a failed line as it appears.
  final bool announce;
  final DateTime Function() now;

  /// Changes when what the sources say does, not on a tap of the user.
  String get content => [
    for (final s in [...waiting, ...lines]) '${s.key} ${s.line} ${s.retrying}',
  ].join('\n');

  @override
  State<SourceStatusCard> createState() => _SourceStatusCardState();
}

class _SourceStatusCardState extends State<SourceStatusCard> {
  bool _all = false;

  /// Fires when the next retry button is due.
  Timer? _due;

  /// Takes the focus of "Xem thêm", which leaves when it is used.
  final _revealed = FocusNode(
    debugLabel: 'first revealed search place',
    skipTraversal: true,
  );

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(SourceStatusCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _arm();
  }

  void _arm() {
    _due?.cancel();
    final now = widget.now();
    Duration? next;
    for (final s in [...widget.waiting, ...widget.lines]) {
      final wait = s.retryAt?.difference(now);
      if (wait == null || wait <= Duration.zero) continue;
      if (next == null || wait < next) next = wait;
    }
    _due = next == null ? null : Timer(next, () => setState(_arm));
  }

  void _showAll() {
    setState(() => _all = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealed.requestFocus();
    });
  }

  @override
  void dispose() {
    _due?.cancel();
    _revealed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final shown = _all ? widget.lines : widget.lines.take(_shownLines).toList();
    final more = widget.lines.length - shown.length;
    return Material(
      color: widget.color,
      borderRadius: KRadius.lg,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final s in widget.waiting)
            SourceStatusLine(key: ValueKey(s.key), child: _entry(context, s)),
          for (final (i, s) in shown.indexed)
            SourceStatusLine(
              key: ValueKey(s.key),
              child: i == _shownLines
                  ? Focus(focusNode: _revealed, child: _entry(context, s))
                  : _entry(context, s),
            ),
          if (more > 0)
            SourceStatusLine(
              child: KPressable(
                radius: KRadius.lg,
                onTap: _showAll,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: KLayout.minTarget,
                  ),
                  child: Center(
                    child: Text(
                      l10n.searchMorePlaces(more),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _entry(BuildContext context, SourceStatus s) {
    final row = _row(context, s);
    final below = s.below;
    if (below == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [row, below],
    );
  }

  Widget _row(BuildContext context, SourceStatus s) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final early = s.retryAt?.isAfter(widget.now()) ?? false;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          KSpace.x4,
          KSpace.x1,
          KSpace.x2,
          KSpace.x1,
        ),
        child: Row(
          spacing: KSpace.x4,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                s.mark,
                if (s.failed)
                  PositionedDirectional(
                    end: -KSpace.x1,
                    bottom: -KSpace.x1,
                    child: _FailedMark(ring: widget.color),
                  ),
              ],
            ),
            Expanded(
              child: MergeSemantics(
                child: Semantics(
                  liveRegion: widget.announce && s.failed,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, style: theme.textTheme.titleSmall),
                      if (s.line case final line?)
                        Text(
                          line,
                          maxLines: s.oneLine ? 1 : null,
                          overflow: s.oneLine ? TextOverflow.ellipsis : null,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: s.lineIsError
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (s.searching)
              const SizedBox.square(
                dimension: KLayout.minTargetDesktop,
                child: Center(child: KSpinner()),
              ),
            ?s.action,
            // The same button spins while the source is asked again, so it
            // keeps the focus.
            if (s.retrying || s.onRetry != null && !early)
              KIconButton(
                icon: s.retrying ? null : KIcons.refresh,
                tooltip: l10n.searchPlaceRetry(s.name),
                semanticLabel: s.retrying
                    ? '${s.name}, ${l10n.searchEverywhereSearching}'
                    : null,
                onPressed: s.retrying ? () {} : s.onRetry,
                child: s.retrying ? const KSpinner() : null,
              ),
          ],
        ),
      ),
    );
  }
}

/// A solid error circle with its "!", set off from the icon under it by a
/// ring of the card's colour.
class _FailedMark extends StatelessWidget {
  const _FailedMark({required this.ring});

  final Color ring;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: ring, shape: BoxShape.circle),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Behind the "!" cut out of the glyph.
          SizedBox.square(
            dimension: KIconSize.xs / 2,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.onError,
                shape: BoxShape.circle,
              ),
            ),
          ),
          Icon(
            KIcons.errorCircleFilled,
            size: KIconSize.xs,
            color: scheme.error,
          ),
        ],
      ),
    );
  }
}
