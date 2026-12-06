import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/browse/detail_expand_providers.dart';
import '../../../plugins/state/store_ops.dart' show pluginIconProvider;
import '../../domain/contract/online_card.dart';
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_state.dart';
import '../rows/online_card_cover.dart';
import '../search/online_locations.dart';
import 'detail_lines.dart';

/// Top of an album, playlist or artist page: cover (round for an artist), the
/// page's name, the artist link of an album or the owner of a playlist, the
/// source line, the buttons ([actions]) and the plugin's description with its
/// source line.
class DetailHero extends ConsumerWidget {
  const DetailHero({
    super.key,
    required this.detailKey,
    required this.loaded,
    required this.sourceName,
    required this.actions,
    required this.canOpenArtist,
    this.ownerHint,
  });

  final DetailKey detailKey;
  final DetailLoaded loaded;
  final String sourceName;
  final Widget actions;

  /// The plugin declares `artist`: an album's artist name links to its page.
  final bool canOpenArtist;

  /// The tapped card's owner: a playlist's second line when the answer's
  /// `artists` is empty.
  final String? ownerHint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final header = loaded.header;
    final artist = detailKey.kind == OnlineCardKind.artist;
    final installId = detailKey.browse.installId;
    final pageKey = 'online:${detailKey.kind.name}:$installId:${detailKey.id}';
    final expanded = ref.watch(
      detailDescriptionExpandedProvider.select((s) => s.contains(pageKey)),
    );
    final description = header.description?.trim();
    return KDetailHero(
      circle: artist,
      coverBuilder: (context, side, radius) => OnlineCardCover.item(
        installId: installId,
        kind: detailKey.kind,
        itemId: detailKey.id,
        artworkUrl: header.artworkUrl,
        dimension: side,
        radius: radius,
      ),
      title: header.title,
      line2: switch (detailKey.kind) {
        OnlineCardKind.artist => _plain(header.subtitle),
        OnlineCardKind.playlist => _plain(_ownerNames(header.artists)),
        _ => _albumArtistLine(context, header.artists, header.subtitle),
      },
      line3: switch (detailKey.kind) {
        OnlineCardKind.artist => artistLine3(l10n, sourceName: sourceName),
        OnlineCardKind.playlist => playlistLine3(
          l10n,
          sourceName: sourceName,
          header: header,
          rows: loaded.rows,
          hasNext: loaded.next != null,
        ),
        _ => albumLine3(
          l10n,
          sourceName: sourceName,
          header: header,
          rows: loaded.rows,
          hasNext: loaded.next != null,
        ),
      },
      line3Leading: KSourceAvatar(
        label: sourceName,
        size: KDetailHero.line3LeadingSize,
        imageBytes: ref.watch(pluginIconProvider(installId)).value,
      ),
      actions: actions,
      description: description == null || description.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: KSpace.x2,
              children: [
                KDetailDescription(
                  text: description,
                  expanded: expanded,
                  onExpandedChanged: (v) => ref
                      .read(detailDescriptionExpandedProvider.notifier)
                      .set(pageKey, v),
                  moreLabel: l10n.libraryShowMore,
                  lessLabel: l10n.libraryShowLess,
                ),
                KDetailSourceLine(text: l10n.onlineSourceLine(sourceName)),
              ],
            ),
    );
  }

  /// A playlist's owner: the answer's artists, else the tapped card's owner.
  /// Never the plugin's subtitle (it often holds the track count).
  String? _ownerNames(List<CardRef> artists) => artists.isEmpty
      ? ownerHint
      : artists.map((a) => a.name).join(', ');

  KDetailLine? _plain(String? text) =>
      text == null || text.trim().isEmpty ? null : KDetailLine(text: text);

  /// The artists of the album as one line. Its first artist that has an id is
  /// the link (with a round placeholder avatar) when the plugin has `artist`;
  /// otherwise the names are plain text. No artists: the plugin's subtitle.
  KDetailLine? _albumArtistLine(
    BuildContext context,
    List<CardRef> artists,
    String? subtitle,
  ) {
    if (artists.isEmpty) return _plain(subtitle);
    final text = artists.map((a) => a.name).join(', ');
    final linked = canOpenArtist
        ? artists.where((a) => a.id != null).firstOrNull
        : null;
    if (linked == null) return KDetailLine(text: text);
    return KDetailLine(
      text: text,
      leading: KCover(
        image: null,
        size: 20,
        placeholderSeed: linked.id!,
        circle: true,
      ),
      onTap: () => context.push<void>(
        OnlineLocations.artist(detailKey.browse.installId, linked.id!),
        extra: linked.name,
      ),
    );
  }
}
