import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../../online/domain/failure/online_failure.dart';
import '../../../online/domain/results/search_place.dart';
import '../../../online/state/results/everywhere_provider.dart';
import '../../../online/state/results/search_place_setting.dart';
import '../../../online/ui/states/failure_style.dart';
import '../../../online/ui/states/online_failure_band.dart';
import 'everywhere_slivers.dart' show SearchCloudAccount;

/// Lines of the card before "Xem thêm".
const _shownPlaces = 3;

const _markSize = 32.0;

/// Why an account failed, in the words of its line; null when it only did not
/// answer.
String? cloudFailureReason(
  AppLocalizations l10n,
  OnlineFailureKind? kind,
  String name,
) => switch (kind) {
  OnlineFailureKind.authFailed => l10n.cloudLogin,
  OnlineFailureKind.rateLimited => l10n.onlineRateLimitedNoTime,
  OnlineFailureKind.invalidOutput => l10n.onlineInvalidDataTitle(name),
  _ => null,
};

/// One line the ↑ ↓ keys stop at, above the results of every place.
class EverywhereLine extends StatelessWidget {
  const EverywhereLine({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// "Có kết quả" and, while it is off, one card for the sources and cloud
/// accounts that failed or found nothing. The library is never in the card. A
/// sliver: when an answer changes the card's height under a scrolled list, the
/// rows seen stay put.
class EverywherePlaces extends ConsumerStatefulWidget {
  const EverywherePlaces({
    super.key,
    required this.places,
    required this.names,
    required this.clouds,
    required this.onRetry,
    this.scope,
    this.single = false,
    this.announceFailure = false,
  });

  /// The sources, then the cloud accounts; none before the answers are in.
  final List<PlaceStatus> places;
  final Map<String, String> names;
  final Map<String, SearchCloudAccount> clouds;
  final void Function(SearchPlace place) onRetry;

  /// The choice of the places asked, at the start of the line of "Có kết quả".
  final Widget? scope;

  /// Only one place is searched: no "Có kết quả", its line always shows.
  final bool single;

  /// A screen reader is told of a failed line as it appears; false where the
  /// owner announces the failures itself.
  final bool announceFailure;

  @override
  ConsumerState<EverywherePlaces> createState() => _EverywherePlacesState();
}

class _EverywherePlacesState extends ConsumerState<EverywherePlaces> {
  bool _all = false;

  /// Takes the focus of "Xem thêm", which leaves when it is used.
  final _revealed = FocusNode(
    debugLabel: 'first revealed search place',
    skipTraversal: true,
  );

  void _showAll() {
    setState(() => _all = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealed.requestFocus();
    });
  }

  @override
  void dispose() {
    _revealed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final only = !widget.single && ref.watch(searchOnlyResultsProvider);
    final theme = Theme.of(context);
    final listed = [
      for (final p in widget.places)
        if (p.state == PlaceState.failed ||
            p.state == PlaceState.empty ||
            p.nothingYet ||
            p.retrying)
          p,
    ];
    final shown = _all ? listed : listed.take(_shownPlaces).toList();
    final more = listed.length - shown.length;
    final gutter = libraryGutter(context);
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.single)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            // The check goes under the scope when one line cannot hold both.
            child: Wrap(
              alignment: widget.scope == null
                  ? WrapAlignment.end
                  : WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: KSpace.x2,
              children: [
                ?widget.scope,
                EverywhereLine(
                  child: MergeSemantics(
                    child: Semantics(
                      checked: only,
                      child: KPressable(
                        radius: KRadius.sm,
                        onTap: () => setSearchOnlyResults(ref, !only),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: KLayout.minTarget,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: KSpace.x2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: KSpace.x3,
                              children: [
                                Flexible(child: Text(l10n.searchOnlyResults)),
                                KCheckMark(
                                  state: only
                                      ? KCheckState.on
                                      : KCheckState.off,
                                  size: 22,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (!only && listed.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, KSpace.x2, gutter, KSpace.x3),
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: KRadius.lg,
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, p) in shown.indexed)
                    if (_lineOf(context, p) case final line?)
                      EverywhereLine(
                        key: ValueKey(p.place),
                        child: i == _shownPlaces
                            ? Focus(focusNode: _revealed, child: line)
                            : line,
                      ),
                  if (more > 0)
                    EverywhereLine(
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
            ),
          ),
      ],
    );
    return SteadySliver(
      // What the answers put in the card. A tap of the user is left out: what
      // it opens belongs where the eye is.
      content: [
        for (final p in listed)
          '${p.place.encode()} ${p.retrying} ${p.failure?.kind}',
      ].join('\n'),
      child: SliverToBoxAdapter(child: column),
    );
  }

  Widget? _lineOf(BuildContext context, PlaceStatus p) => switch (p.place) {
    PluginPlace(:final installId) => _line(context, p, installId),
    CloudPlace(:final accountUid) => switch (widget.clouds[accountUid]) {
      final cloud? => _cloudLine(context, p, accountUid, cloud.account.name),
      null => null,
    },
    AllPlaces() || LibraryPlace() => null,
  };

  /// An account that must sign in again says so and has no retry: that is
  /// done on the Cloud page. "Không trả lời" is only for no answer.
  Widget _cloudLine(
    BuildContext context,
    PlaceStatus p,
    String uid,
    String name,
  ) {
    final l10n = AppLocalizations.of(context);
    final kind = p.failure?.kind;
    final needsLogin = kind == OnlineFailureKind.authFailed;
    final failed = p.state == PlaceState.failed || p.retrying;
    return _row(
      context,
      p,
      name: name,
      mark: SourceMark.cloud(uid, size: _markSize),
      line: !failed
          ? l10n.searchPlaceNothing
          : cloudFailureReason(l10n, kind, name) ?? l10n.searchPlaceNoAnswer,
      retry: failed && !needsLogin || p.retrying,
    );
  }

  /// A source that needs a setting, is paused or sends unreadable data says so
  /// in the words and with the action of its own page. A busy, insecure or
  /// refusing one is named as that; the rest did not answer.
  Widget _line(BuildContext context, PlaceStatus p, String installId) {
    final l10n = AppLocalizations.of(context);
    final name = widget.names[installId] ?? '';
    final failure = p.failure;
    final failed = p.state == PlaceState.failed || p.retrying;
    final style = failure == null ? null : failureStyleOf(failure.kind);
    final strip =
        style == OnlineFailureStyle.needsConfig ||
        style == OnlineFailureStyle.rateLimited ||
        style == OnlineFailureStyle.invalid;
    // Refused credentials, not an empty field: the strip alone does not say.
    final refused =
        failure?.kind == OnlineFailureKind.authFailed ||
        failure?.kind == OnlineFailureKind.authRequired;
    // A strip has a retry of its own.
    final row = _row(
      context,
      p,
      name: name,
      mark: SourceMark.plugin(installId, name, size: _markSize),
      line: refused
          ? l10n.onlineAuthRefusedMessage(name)
          : strip
          ? null
          : !failed
          ? l10n.searchPlaceNothing
          : switch (style) {
              OnlineFailureStyle.busy => l10n.onlineBusyTitle(name),
              OnlineFailureStyle.insecure => l10n.onlineInsecureTitle(name),
              _ => l10n.searchPlaceNoAnswer,
            },
      retry: failed && !strip || p.retrying,
    );
    if (!strip) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x2,
            0,
            KSpace.x2,
            KSpace.x2,
          ),
          child: OnlineFailureBand(
            compact: true,
            failure: failure!,
            retryAt: p.retryAt,
            span: p.span,
            installId: installId,
            sourceName: name,
            onRetry: () => widget.onRetry(p.place),
          ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    PlaceStatus p, {
    required String name,
    required Widget mark,
    required String? line,
    required bool retry,
  }) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final failed = p.state == PlaceState.failed || p.retrying;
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
                mark,
                if (failed)
                  PositionedDirectional(
                    end: -KSpace.x1,
                    bottom: -KSpace.x1,
                    child: const _FailedMark(),
                  ),
              ],
            ),
            Expanded(
              child: MergeSemantics(
                child: Semantics(
                  liveRegion: widget.announceFailure && failed,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.titleSmall),
                      if (line != null)
                        Text(
                          line,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: failed
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            // The same button spins while the place is asked again, so it
            // keeps the focus.
            if (retry)
              KIconButton(
                icon: p.retrying ? null : KIcons.refresh,
                tooltip: l10n.searchPlaceRetry(name),
                semanticLabel: p.retrying
                    ? '$name, ${l10n.searchEverywhereSearching}'
                    : null,
                onPressed: p.retrying ? () {} : () => widget.onRetry(p.place),
                child: p.retrying ? const KSpinner() : null,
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
  const _FailedMark();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        shape: BoxShape.circle,
      ),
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

/// A sliver that keeps what is below it where it is when its length changes
/// together with [content] and the list is scrolled.
class SteadySliver extends SingleChildRenderObjectWidget {
  const SteadySliver({
    super.key,
    required this.content,
    this.growsAtEnd = false,
    super.child,
  });

  final String content;

  /// Rows only come and go at its end: while what stays of it still reaches
  /// the top of the view, nothing has to be made up for.
  final bool growsAtEnd;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSteadySliver(content, growsAtEnd);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSteadySliver).content = content;
}

class _RenderSteadySliver extends RenderProxySliver {
  _RenderSteadySliver(this._content, this._growsAtEnd);

  final bool _growsAtEnd;
  String _content;
  bool _changed = false;
  double? _extent;

  set content(String value) {
    if (value == _content) return;
    _content = value;
    _changed = true;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    final extent = geometry!.scrollExtent;
    final last = _extent;
    _extent = extent;
    final scrolled = constraints.scrollOffset;
    if (!_changed) return;
    _changed = false;
    if (last == null || last == extent || scrolled <= 0) return;
    if (_growsAtEnd && scrolled < math.min(last, extent)) return;
    geometry = SliverGeometry(
      scrollOffsetCorrection: math.max(extent - last, -scrolled),
    );
  }
}
