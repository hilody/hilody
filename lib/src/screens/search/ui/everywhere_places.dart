import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../../online/domain/results/search_place.dart';
import '../../../online/state/results/everywhere_provider.dart';
import '../../../online/state/results/search_place_setting.dart';
import '../../../online/ui/states/failure_style.dart';
import '../../../online/ui/states/online_failure_band.dart';

/// Lines of the card before "Xem thêm".
const _shownPlaces = 3;

const _markSize = 32.0;

/// One line the ↑ ↓ keys stop at, above the results of every place.
class EverywhereLine extends StatelessWidget {
  const EverywhereLine({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// "Có kết quả" and, while it is off, one card for the sources that failed or
/// found nothing. The library is never in the card.
class EverywherePlaces extends ConsumerStatefulWidget {
  const EverywherePlaces({
    super.key,
    required this.places,
    required this.names,
    required this.onRetry,
  });

  /// The sources, in their order.
  final List<PlaceStatus> places;
  final Map<String, String> names;
  final void Function(SearchPlace place) onRetry;

  @override
  ConsumerState<EverywherePlaces> createState() => _EverywherePlacesState();
}

class _EverywherePlacesState extends ConsumerState<EverywherePlaces> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final only = ref.watch(searchOnlyResultsProvider);
    final theme = Theme.of(context);
    final listed = [
      for (final p in widget.places)
        if (p.state == PlaceState.failed || p.state == PlaceState.empty) p,
    ];
    final shown = _all ? listed : listed.take(_shownPlaces).toList();
    final more = listed.length - shown.length;
    final gutter = libraryGutter(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: EverywhereLine(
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
                              state: only ? KCheckState.on : KCheckState.off,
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
          ),
        ),
        if (!only && listed.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x3),
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: KRadius.lg,
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final p in shown)
                    if (p.place case PluginPlace(:final installId))
                      EverywhereLine(
                        key: ValueKey(installId),
                        child: _line(context, p, installId),
                      ),
                  if (more > 0)
                    EverywhereLine(
                      child: KPressable(
                        radius: KRadius.lg,
                        onTap: () => setState(() => _all = true),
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
  }

  /// A source that needs a setting or is paused says so in the words and with
  /// the action of its own page; another failure only that it did not answer.
  Widget _line(BuildContext context, PlaceStatus p, String installId) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = widget.names[installId] ?? '';
    final failure = p.failure;
    final failed = p.state == PlaceState.failed;
    final style = failure == null ? null : failureStyleOf(failure.kind);
    final strip =
        style == OnlineFailureStyle.needsConfig ||
        style == OnlineFailureStyle.rateLimited;
    final row = ConstrainedBox(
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
                SourceMark.plugin(installId, name, size: _markSize),
                if (failed)
                  PositionedDirectional(
                    end: -KSpace.x1,
                    bottom: -KSpace.x1,
                    child: Icon(
                      KIcons.errorCircle,
                      size: KIconSize.xs,
                      color: scheme.error,
                    ),
                  ),
              ],
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: theme.textTheme.titleSmall),
                  if (!strip)
                    Text(
                      failed
                          ? l10n.searchPlaceNoAnswer
                          : l10n.searchPlaceNothing,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: failed ? scheme.error : scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (failed && !strip)
              KIconButton(
                icon: KIcons.refresh,
                tooltip: l10n.searchPlaceRetry(name),
                onPressed: () => widget.onRetry(p.place),
              ),
          ],
        ),
      ),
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
}
