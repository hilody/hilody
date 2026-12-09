import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/detail/detail_header.dart';
import '../../../library/ui/detail/detail_tint.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_state.dart';
import '../../state/detail/online_detail_controller.dart';
import '../rows/online_card_cover.dart';
import '../rows/online_card_kind_label.dart';
import '../search/online_locations.dart';
import '../search/online_source_gate.dart';
import 'detail_body.dart';
import 'detail_failure_views.dart';
import 'detail_states.dart';

/// An album, playlist or artist page of one install: the library's detail
/// frame (back, title in the header once it scrolls out of the content) over
/// the state of [onlineDetailProvider]. The source gate sends the user to the
/// online root when the plugin is gone.
///
/// [nameHint] is the name of the card the user tapped: the only name a page
/// that cannot load has to show. [ownerHint] is that card's owner, the
/// playlist hero's second line when the plugin names none.
class OnlineDetailPage extends StatelessWidget {
  const OnlineDetailPage({
    super.key,
    required this.installId,
    required this.id,
    required this.kind,
    this.nameHint,
    this.ownerHint,
  }) : assert(
         kind == OnlineCardKind.album ||
             kind == OnlineCardKind.playlist ||
             kind == OnlineCardKind.artist,
       );

  final String installId;

  /// The plugin's id, as it came.
  final String id;
  final OnlineCardKind kind;
  final String? nameHint;
  final String? ownerHint;

  @override
  Widget build(BuildContext context) => OnlineSourceGate(
    installId: installId,
    builder: (context, sourceName) => _Loaded(
      installId: installId,
      id: id,
      kind: kind,
      nameHint: nameHint,
      ownerHint: ownerHint,
      sourceName: sourceName,
    ),
  );
}

class _Loaded extends ConsumerWidget {
  const _Loaded({
    required this.installId,
    required this.id,
    required this.kind,
    required this.nameHint,
    required this.ownerHint,
    required this.sourceName,
  });

  final String installId;
  final String id;
  final OnlineCardKind kind;
  final String? nameHint;
  final String? ownerHint;
  final String sourceName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The key comes from the install row as it is now, so an updated plugin
    // starts a new load and a removed one lets the gate leave.
    final row = ref.watch(installedPluginProvider(installId)).value;
    if (row == null) return const SizedBox.shrink();
    final DetailKey key = (
      browse: (
        installId: installId,
        installedAt: row.installedAt,
        packageSha256: row.packageSha256,
      ),
      kind: kind,
      id: id,
    );
    final state = ref.watch(onlineDetailProvider(key));
    final controller = ref.read(onlineDetailProvider(key).notifier);
    final name =
        nameHint ?? onlineCardKindLabel(AppLocalizations.of(context), kind);
    void retry() => unawaited(controller.retry());
    final loaded = state is DetailLoaded ? state : null;
    final empty =
        loaded != null && loaded.rows.isEmpty && loaded.sections.isEmpty;
    // The tint follows the cover the hero shows: only a loaded page with a
    // hero has one; the skeleton waits plain, failures and the empty view none.
    final tint = switch (state) {
      DetailLoading() => const DetailTint(loading: true),
      DetailLoaded(:final header) when !empty => watchRemoteCoverTint(
        ref,
        onlineItemCoverRef(installId, kind, id, header.artworkUrl),
      ),
      _ => DetailTint.none,
    };
    return DetailFrame(
      tint: tint,
      shellActions: false,
      title: loaded?.header.title ?? '',
      titleInContent: !empty,
      fallback: OnlineLocations.root,
      child: switch (state) {
        DetailLoading() => DetailSkeleton(
          circle: kind == OnlineCardKind.artist,
          numbered: kind != OnlineCardKind.artist,
        ),
        DetailNeedsConfig(:final fieldTitles) => DetailNeedsConfigView(
          installId: installId,
          sourceName: sourceName,
          fieldTitles: fieldTitles,
        ),
        DetailFailed(:final failure, :final retryAt, :final span) =>
          DetailFailedView(
            failure: failure,
            name: name,
            installId: installId,
            sourceName: sourceName,
            retryAt: retryAt,
            span: span,
            onRetry: retry,
          ),
        DetailLoaded() when empty => const DetailEmptyView(),
        DetailLoaded() => DetailBody(
          detailKey: key,
          loaded: state,
          sourceName: sourceName,
          ownerHint: ownerHint,
        ),
      },
    );
  }
}
