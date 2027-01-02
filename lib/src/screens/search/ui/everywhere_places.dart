import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../../library/ui/source_status_card.dart';
import '../../../library/ui/steady_sliver.dart';
import '../../../online/domain/failure/online_failure.dart';
import '../../../online/domain/results/search_place.dart';
import '../../../plugins/state/source_problems_provider.dart';
import '../../../online/state/results/everywhere_provider.dart';
import '../../../online/state/results/search_place_setting.dart';
import '../../../online/ui/states/failure_style.dart';
import '../../../online/ui/states/online_failure_band.dart';
import '../../../online/ui/states/online_icons.dart';
import 'everywhere_slivers.dart' show SearchCloudAccount;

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

/// "Có kết quả" and, while it is off, one card for the sources and cloud
/// accounts that failed or found nothing. The library is never in the card. A
/// sliver: when an answer changes the card's height under a scrolled list, the
/// rows seen stay put.
class EverywherePlaces extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final only = !single && ref.watch(searchOnlyResultsProvider);
    final theme = Theme.of(context);
    final listed = [
      for (final p in places)
        if (p.state == PlaceState.failed ||
            p.state == PlaceState.empty ||
            p.nothingYet ||
            p.retrying)
          p,
    ];
    final gutter = libraryGutter(context);
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!single)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            // The check goes under the scope when one line cannot hold both.
            child: Wrap(
              alignment: scope == null
                  ? WrapAlignment.end
                  : WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: KSpace.x2,
              children: [
                ?scope,
                SourceStatusLine(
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
            child: SourceStatusCard(
              color: theme.colorScheme.surfaceContainerHigh,
              announce: announceFailure,
              lines: [for (final p in listed) ?_statusOf(context, ref, p)],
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

  SourceStatus? _statusOf(BuildContext context, WidgetRef ref, PlaceStatus p) =>
      switch (p.place) {
        PluginPlace(:final installId) => _line(context, ref, p, installId),
        CloudPlace(:final accountUid) => switch (clouds[accountUid]) {
          final cloud? => _cloudLine(
            context,
            p,
            accountUid,
            cloud.account.name,
          ),
          null => null,
        },
        AllPlaces() || LibraryPlace() => null,
      };

  /// An account that must sign in again says so and has no retry: that is
  /// done on the Cloud page. "Không trả lời" is only for no answer.
  SourceStatus _cloudLine(
    BuildContext context,
    PlaceStatus p,
    String uid,
    String name,
  ) {
    final l10n = AppLocalizations.of(context);
    final kind = p.failure?.kind;
    final needsLogin = kind == OnlineFailureKind.authFailed;
    final failed = p.state == PlaceState.failed || p.retrying;
    return _status(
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
  SourceStatus _line(
    BuildContext context,
    WidgetRef ref,
    PlaceStatus p,
    String installId,
  ) {
    final l10n = AppLocalizations.of(context);
    final name = names[installId] ?? '';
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
    final problemId = failed && failure != null
        ? problemInstallId(failure, installId)
        : null;
    final problem = problemId == null
        ? null
        : ref.watch(
            sourceProblemsProvider.select(
              (m) => m[(installId: problemId, songId: null)],
            ),
          );
    // A strip has a retry of its own.
    return _status(
      p,
      name: name,
      mark: SourceMark.plugin(installId, name, size: _markSize),
      line: problem != null
          ? problem.shortText(context)
          : refused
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
      below: problem != null
          ? Padding(
              padding: const EdgeInsets.fromLTRB(
                KSpace.x2,
                0,
                KSpace.x2,
                KSpace.x2,
              ),
              child: KInlineNotice(
                tone: KInlineNoticeTone.error,
                icon: onlineServerDownIcon,
                message: problem.text(context),
                actionLabel: problem.actionLabel?.call(context),
                onAction: problem.onAction == null
                    ? null
                    : () => unawaited(
                        problem.act(context, () => onRetry(p.place)),
                      ),
              ),
            )
          : !strip
          ? null
          : Padding(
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
                onRetry: () => onRetry(p.place),
              ),
            ),
    );
  }

  SourceStatus _status(
    PlaceStatus p, {
    required String name,
    required Widget mark,
    required String? line,
    required bool retry,
    Widget? below,
  }) {
    final failed = p.state == PlaceState.failed || p.retrying;
    return SourceStatus(
      key: p.place,
      mark: mark,
      name: name,
      line: line,
      failed: failed,
      lineIsError: failed,
      retrying: p.retrying,
      onRetry: retry ? () => onRetry(p.place) : null,
      below: below,
    );
  }
}
