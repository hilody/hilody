import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/conversation/parts.dart';

/// Formats the user-visible "what was sent" line for a source tool call from
/// its stored [SentPart]. Never shows raw plugin ids, genre/tab blobs, or
/// next-page tokens (S13).
String sentLineText(
  AppLocalizations l10n,
  SentPart sent, {
  ToolCallPart? call,
  String? fallbackSource,
  bool running = false,
  bool maybeOverride = false,
}) {
  if (sent.state == SentState.nothing) {
    return l10n.aiChatSentNothing;
  }

  final source = _sourceName(l10n, sent.source, fallbackSource);
  final run = sent.runs.isNotEmpty ? sent.runs.first : null;
  final pageArg = call?.args?['page'] is String
      ? call!.args!['page'] as String
      : null;

  final isRunning = running && sent.state == SentState.started;
  final isMaybe =
      !isRunning &&
      (sent.state == SentState.started ||
          (maybeOverride && sent.hosts.isEmpty && !sent.hostsMore));

  final body = _sentBody(
    l10n,
    run: run,
    call: call,
    pageArg: pageArg,
    source: source,
    isRunning: isRunning,
    isMaybe: isMaybe,
  );

  if (isRunning || isMaybe) return body;
  final hostsText = _hostsSuffix(l10n, sent.hosts, sent.hostsMore);
  return hostsText.isEmpty ? body : '$body · $hostsText';
}

String _sourceName(AppLocalizations l10n, String? primary, String? fallback) {
  final a = primary?.trim();
  if (a != null && a.isNotEmpty) return a;
  final b = fallback?.trim();
  if (b != null && b.isNotEmpty) return b;
  return l10n.aiChatSentSourceFallback;
}

String _hostsSuffix(AppLocalizations l10n, List<String> hosts, bool hostsMore) {
  final list = [
    for (final h in hosts)
      if (h.trim().isNotEmpty) h.trim(),
  ];
  if (list.isEmpty && !hostsMore) return '';
  if (!hostsMore) return list.join(', ');
  if (list.isEmpty) return l10n.aiChatSentHostsMore;
  return '${list.join(', ')}, ${l10n.aiChatSentHostsMore}';
}

String _sentBody(
  AppLocalizations l10n, {
  required SentRun? run,
  required ToolCallPart? call,
  required String? pageArg,
  required String source,
  required bool isRunning,
  required bool isMaybe,
}) {
  String? field(String label) {
    if (run == null) return null;
    for (final f in run.fields) {
      if (f.label == label && f.value.trim().isNotEmpty) {
        return f.value.trim();
      }
    }
    return null;
  }

  bool hasField(String label) =>
      run != null && run.fields.any((f) => f.label == label);

  final pageField = field('page');
  final isHome =
      pageArg == 'home' || run?.script == 'home' || pageField == 'home';
  if (isHome) {
    return isRunning
        ? l10n.aiChatSentHomeRunning(source)
        : isMaybe
        ? l10n.aiChatSentHomeMaybe(source)
        : l10n.aiChatSentHomeDone(source);
  }

  final isGenres =
      pageArg == 'genres' || run?.script == 'genres' || pageField == 'genres';
  if (isGenres) {
    return isRunning
        ? l10n.aiChatSentGenresRunning(source)
        : isMaybe
        ? l10n.aiChatSentGenresMaybe(source)
        : l10n.aiChatSentGenresDone(source);
  }

  final title = field('title');
  final hasNext = hasField('next page') || call?.args?['next'] != null;
  final query =
      field('query') ??
      (call?.name == 'search_source' && call?.args?['query'] is String
          ? (call!.args!['query'] as String).trim()
          : null);

  String what;
  if (query != null && query.isNotEmpty) {
    what = l10n.aiChatSentQuery(query);
  } else if (pageArg == 'album' ||
      run?.script == 'album' ||
      hasField('album id')) {
    what = title != null
        ? l10n.aiChatSentAlbumNamed(title)
        : l10n.aiChatSentAlbum;
  } else if (pageArg == 'artist' ||
      run?.script == 'artist' ||
      hasField('artist id')) {
    what = title != null
        ? l10n.aiChatSentArtistNamed(title)
        : l10n.aiChatSentArtist;
  } else if (pageArg == 'playlist' ||
      run?.script == 'playlist' ||
      hasField('playlist id')) {
    what = title != null
        ? l10n.aiChatSentPlaylistNamed(title)
        : l10n.aiChatSentPlaylist;
  } else if (pageArg == 'related' ||
      run?.script == 'related' ||
      hasField('seed id')) {
    what = title != null
        ? l10n.aiChatSentTrackNamed(title)
        : l10n.aiChatSentTrack;
  } else if (pageArg == 'genre' || hasField('genre')) {
    what = title != null
        ? l10n.aiChatSentGenreNamed(title)
        : l10n.aiChatSentGenre;
  } else if (pageArg == 'tab' || (hasField('page') && title != null)) {
    what = title != null ? l10n.aiChatSentTabNamed(title) : l10n.aiChatSentTab;
  } else if (title != null) {
    what = l10n.aiChatSentItemNamed(title);
  } else {
    what = l10n.aiChatSentRequest;
  }

  if (hasNext) {
    what = l10n.aiChatSentNextPage(what);
  }

  return isRunning
      ? l10n.aiChatSentRunning(what, source)
      : isMaybe
      ? l10n.aiChatSentMaybe(what, source)
      : l10n.aiChatSentDone(what, source);
}

/// The always-visible line on a source tool card (or its unknown-result card)
/// stating what was sent to which source and hosts, or "Không gửi gì".
class SentLine extends StatelessWidget {
  const SentLine({
    super.key,
    required this.sent,
    this.call,
    this.fallbackSource,
    this.running = false,
    this.maybeOverride = false,
    this.inActionCard = false,
    this.cardOpen = false,
  });

  final SentPart sent;
  final ToolCallPart? call;
  final String? fallbackSource;
  final bool running;
  final bool maybeOverride;

  /// True when placed inside `KActionCard.body` (unknown-result card).
  final bool inActionCard;

  /// True when placed inside an expanded `ToolCard`.
  final bool cardOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: scheme.onSurfaceVariant);
    final text = sentLineText(
      l10n,
      sent,
      call: call,
      fallbackSource: fallbackSource,
      running: running,
      maybeOverride: maybeOverride,
    );
    final icon = sent.state == SentState.nothing
        ? KIcons.onlineNotSent
        : KIcons.onlineSent;

    final scaler = MediaQuery.textScalerOf(context);
    final lineHeight =
        scaler.scale(style?.fontSize ?? 12) * (style?.height ?? 1.33);
    final iconTop = ((lineHeight - KIconSize.xs) / 2).clamp(0.0, 12.0);

    final padding = inActionCard
        ? const EdgeInsetsDirectional.only(
            top: KSpace.x2,
            start: KIconSize.lg + KSpace.x3,
          )
        : EdgeInsetsDirectional.only(
            start: 48,
            end: KSpace.x3,
            bottom: cardOpen ? 2 : KSpace.x2,
          );

    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: iconTop),
            child: Icon(
              icon,
              size: KIconSize.xs,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: KSpace.x1 + 2),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }
}
