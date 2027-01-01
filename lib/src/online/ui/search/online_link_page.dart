import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/collections/album_tile.dart'
    show albumCardMaxWidth, albumCardSpacing;
import '../../../library/ui/selection/selection_inset.dart';
import '../../../playback/state/now_playing_panel.dart';
import '../../../plugins/state/store_ops.dart' show pluginIconProvider;
import '../../domain/contract/online_card.dart';
import '../../domain/failure/online_failure.dart';
import '../../state/browse/tab_results.dart' show isConfigFailure;
import '../../state/link/link_open_controller.dart';
import '../../state/link/link_open_state.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/online_play.dart'
    show SearchListKey, playedIdsProvider;
import '../rows/online_card_lines.dart' show onlineCardFooterExtent;
import '../rows/online_card_open.dart';
import '../rows/online_card_tile.dart';
import '../rows/online_section.dart' show sectionTitleSliver;
import '../rows/online_card_row.dart';
import '../states/failure_style.dart';
import '../states/first_page_states.dart';
import '../states/gone_view.dart';
import '../states/link_no_match_view.dart';
import '../states/results_skeleton.dart';
import 'config_watch.dart';
import 'online_leave.dart';
import 'online_source_gate.dart';
import 'play_feedback.dart';

/// Results route of a pasted link: header "Từ link" from the start, no
/// chips, no paging. Never reads a search provider. [link] is the text as
/// pasted; it lives in the route and on screen only.
class OnlineLinkPage extends StatelessWidget {
  const OnlineLinkPage({
    super.key,
    required this.installId,
    required this.link,
    this.open = false,
  });

  final String installId;
  final String link;

  /// Go on to what the link stands for instead of showing its card: the
  /// card's page takes this one's place, a track plays and the page leaves.
  /// A card with no page of its own stays.
  final bool open;

  /// The source's settings may have fixed a failed `resolve`: only a
  /// failure a setting can fix asks again.
  void _retry(WidgetRef ref) {
    final provider = linkOpenProvider((
      installId: installId,
      text: link.trim(),
    ));
    final state = ref.read(provider);
    if (state is LinkFailed && isConfigFailure(state.failure)) {
      ref.read(provider.notifier).retry();
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = AppLocalizations.of(context).onlineFromLinkTitle;
    return OnlineSourceGate(
      installId: installId,
      builder: (context, source) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: FormFactor.of(context) == FormFactor.desktop
                ? KLayout.readable
                : double.infinity,
          ),
          child: KDetailTitleHost(
            child: KPageFrame(
              header: PageHeader(
                title: title,
                titleInContent: false,
                shellActions: false,
                onBack: () => leaveOnlinePage(context),
              ),
              child: Consumer(
                builder: (context, ref, child) => ConfigWatch(
                  installId: installId,
                  identity: link.trim(),
                  onFixed: () => _retry(ref),
                  child: child!,
                ),
                child: _LinkBody(
                  linkKey: (installId: installId, text: link.trim()),
                  sourceName: source,
                  open: open,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LinkBody extends ConsumerStatefulWidget {
  const _LinkBody({
    required this.linkKey,
    required this.sourceName,
    required this.open,
  });

  final LinkKey linkKey;
  final String sourceName;
  final bool open;

  @override
  ConsumerState<_LinkBody> createState() => _LinkBodyState();
}

class _LinkBodyState extends ConsumerState<_LinkBody> {
  SearchListKey get _listKey => SearchListKey((
    installId: widget.linkKey.installId,
    query: widget.linkKey.text,
  ));

  Future<bool> _play(OnlineCard card) => playOnlineCard(
    context,
    ref,
    installId: widget.linkKey.installId,
    listKey: _listKey,
    sourceName: widget.sourceName,
    queue: [card],
    index: 0,
    mounted: () => mounted,
  );

  /// Where an opened link goes from here; null = the card is shown.
  void Function(BuildContext)? _goOn(LinkOpenState state) {
    if (!widget.open || state is! LinkResolved) return null;
    final card = state.card;
    final id = widget.linkKey.installId;
    if (card.kind == OnlineCardKind.track) {
      return (context) {
        // Taken now: this page is gone by the time the song plays.
        final panel = ref.read(nowPlayingPanelProvider.notifier);
        unawaited(
          _play(card).then((plays) {
            if (plays) panel.openForStarted();
          }),
        );
        leaveOnlinePage(context);
      };
    }
    final page = onlineCardPage(
      card,
      id,
      ref.watch(onlineCapabilitiesProvider(id)),
    );
    if (page == null) return null;
    return (context) =>
        context.pushReplacement(page, extra: onlineCardHint(card));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(linkOpenProvider(widget.linkKey));
    // A plugin that is gone leaves the page, once it is the one on screen.
    if (state is LinkFailed &&
        failureStyleOf(state.failure.kind) ==
            OnlineFailureStyle.pluginMissing) {
      return const OnlineLeaveAfterFrame();
    }
    // Keeps the "playing" mark alive for the one row.
    ref.watch(playedIdsProvider(_listKey));
    const skeleton = ResultsSkeleton(narrowColumn: true);
    final goOn = _goOn(state);
    return CustomScrollView(
      slivers: [
        if (goOn != null)
          SliverToBoxAdapter(
            child: OnlineLeaveAfterFrame(leave: goOn, child: skeleton),
          )
        else
          ...switch (state) {
            LinkChecking() => const [SliverToBoxAdapter(child: skeleton)],
            LinkNoMatch() => [fillSliver(context, const LinkNoMatchView())],
            LinkFailed(:final failure)
                when failure.kind == OnlineFailureKind.gone =>
              [
                fillSliver(
                  context,
                  GoneView(
                    title: AppLocalizations.of(context)
                        .onlineLinkGone(widget.sourceName),
                    onRetry: () => ref
                        .read(linkOpenProvider(widget.linkKey).notifier)
                        .retry(),
                  ),
                ),
              ],
            LinkFailed(:final failure)
                when failure.kind == OnlineFailureKind.restricted ||
                    failure.kind == OnlineFailureKind.live =>
              [
                fillSliver(
                  context,
                  refusedView(
                    AppLocalizations.of(context),
                    failure.kind,
                    sourceName: widget.sourceName,
                    name: null,
                    onRetry: () => ref
                        .read(linkOpenProvider(widget.linkKey).notifier)
                        .retry(),
                  )!,
                ),
              ],
            LinkFailed(:final failure, :final retryAt, :final span) =>
              failureSlivers(
                context,
                failure,
                installId: widget.linkKey.installId,
                sourceName: widget.sourceName,
                retryAt: retryAt,
                span: span,
                onRetry: () =>
                    ref.read(linkOpenProvider(widget.linkKey).notifier).retry(),
              ),
            LinkResolved(:final card, :final displayLink) => _resolved(
              context,
              card,
              displayLink,
            ),
          },
      ],
    );
  }

  List<Widget> _resolved(BuildContext context, OnlineCard card, String line) {
    final l10n = AppLocalizations.of(context);
    final gutter = libraryGutter(context);
    final id = widget.linkKey.installId;
    final text = l10n.onlineFromLinkLine(widget.sourceName, line);
    final scaler = MediaQuery.textScalerOf(context);
    final footer = onlineCardFooterExtent(scaler, [card]);
    return [
      sectionTitleSliver(l10n.onlineFromLinkTitle, gutter),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
        sliver: SliverToBoxAdapter(
          // Mockup `.ollink`: source icon 20, then one ellipsised line.
          child: Semantics(
            label: text,
            excludeSemantics: true,
            child: Row(
              spacing: KSpace.x2,
              children: [
                KSourceAvatar(
                  label: widget.sourceName,
                  size: 20,
                  imageBytes: ref.watch(pluginIconProvider(id)).value,
                ),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      if (card.kind == OnlineCardKind.track)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: libraryRowGutter(context)),
          sliver: SliverToBoxAdapter(
            child: SizedBox(
              height: KMediaCard.extentOf(scaler),
              child: OnlineCardRow(
                key: ValueKey(card.id),
                card: card,
                listKey: _listKey,
                onPlay: () => _play(card),
              ),
            ),
          ),
        )
      else
        KCollectionGrid(
          itemCount: 1,
          maxTileWidth: albumCardMaxWidth,
          spacing: albumCardSpacing,
          footerExtent: footer,
          padding: EdgeInsets.symmetric(horizontal: gutter),
          itemBuilder: (_, _) => OnlineCardTile(
            card: card,
            listKey: _listKey,
            onPlay: _play,
            cellFooterExtent: footer,
          ),
        ),
      const SelectionInsetSliver(),
    ];
  }
}
