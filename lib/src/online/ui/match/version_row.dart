import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../../media/domain/cover_files.dart' show CoverSize;
import '../../../media/domain/track_art.dart';
import '../../../playback/ui/track_cover.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../domain/match/play_result.dart';
import '../rows/online_card_cover.dart';

/// Seconds off after which a version is marked.
const _farMs = 3000;
const _cover = 56.0;

/// One version in the sheet: cover with its place in the corner, title,
/// artist, "place · length · ±n s". Flat on mobile, rounded and inset on
/// desktop.
class VersionRow extends ConsumerWidget {
  const VersionRow({
    super.key,
    required this.version,
    required this.wantedMs,
    required this.onTap,
    this.current = false,
    this.take,
  });

  final PlayVersion version;
  final int? wantedMs;
  final VoidCallback onTap;

  /// The version in use now.
  final bool current;

  /// "Bản live", "Karaoke"…: why it is another take; ends the last line.
  final String? take;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final listing = version.listing;
    final (String place, Widget cover) = switch (version) {
      LibraryVersion(:final info) => (
        l10n.navLibrary,
        Stack(
          clipBehavior: Clip.none,
          children: [
            TrackCover(
              art: TrackArt.of(info),
              size: CoverSize.thumb,
              dimension: _cover,
              radius: KMediaCard.coverRadius,
            ),
            SourceCornerBadge(
              builder: (size) => Container(
                width: size,
                height: size,
                color: scheme.primary,
                child: Icon(
                  KIcons.library,
                  size: size * 0.7,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
      SourceVersion(:final installId, :final card) => () {
        final name =
            ref.watch(
              remoteSourcesProvider.select((s) => s.nameOf(installId)),
            ) ??
            '';
        return (
          name,
          OnlineCardCover(
            installId: installId,
            card: card,
            dimension: _cover,
            radius: KMediaCard.coverRadius,
            mark: name,
          ),
        );
      }(),
    };
    final ms = listing.durationMs;
    final wanted = wantedMs;
    final off = ms == null || wanted == null ? null : ms - wanted;
    final seconds = off == null ? null : (off / 1000).round();
    final soft = current
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    final line = theme.textTheme.bodySmall?.copyWith(color: soft);
    final meta = [
      if (current) l10n.onlineSourcesInUse,
      place,
      if (ms != null) formatClock(Duration(milliseconds: ms)),
    ].join(' · ');
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: desktop ? KSpace.x2 : 0),
      child: Semantics(
        button: true,
        selected: current,
        child: Material(
          color: current ? scheme.secondaryContainer : Colors.transparent,
          borderRadius: desktop ? KRadius.md : BorderRadius.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: desktop ? KSpace.x2 : KSpace.x4,
                vertical: KSpace.x2,
              ),
              child: Row(
                spacing: KSpace.x4,
                children: [
                  cover,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          listing.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: current ? scheme.onSecondaryContainer : null,
                            fontWeight: current ? FontWeight.w700 : null,
                          ),
                        ),
                        Text(
                          listing.artists.join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: line,
                        ),
                        Text.rich(
                          TextSpan(
                            text: meta,
                            children: [
                              if (seconds != null)
                                TextSpan(
                                  text:
                                      ' · ${seconds < 0 ? '−' : '+'}'
                                      '${seconds.abs()} s',
                                  style: off!.abs() > _farMs
                                      ? TextStyle(
                                          color: scheme.error,
                                          fontWeight: FontWeight.w700,
                                        )
                                      : null,
                                ),
                              if (take != null) TextSpan(text: ' · $take'),
                            ],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: line,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
