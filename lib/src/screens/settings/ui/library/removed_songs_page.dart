import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/domain/membership/library_membership.dart';
import '../../../../library/state/membership/membership_providers.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_lines.dart';
import '../../../../media/domain/track_info.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';

final _log = Logger('settings.removed_songs');

/// Settings › Library › Removed from library: lists local songs excluded from
/// the library and lets the user restore them individually or all at once.
class RemovedSongsPage extends ConsumerWidget {
  const RemovedSongsPage({super.key});

  Future<void> _restoreOne(
    BuildContext context,
    WidgetRef ref,
    ExcludedSong song,
  ) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final membership = ref.read(libraryMembershipProvider);
    final doneMessage = l10n.settingsLibraryRemovedRestored(song.title);
    final failedMessage = l10n.settingsLibraryRemovedRestoreFailed;
    try {
      await membership.restore([song.id]);
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, doneMessage);
      }
    } on Object catch (e, s) {
      _log.warning('restoring track ${song.id} failed', e, s);
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, failedMessage);
      }
    }
  }

  Future<void> _restoreAll(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final membership = ref.read(libraryMembershipProvider);
    final doneMessage = l10n.settingsLibraryRemovedRestoredAll;
    final failedMessage = l10n.settingsLibraryRemovedRestoreFailed;
    try {
      await membership.restoreAll();
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, doneMessage);
      }
    } on Object catch (e, s) {
      _log.warning('restoring all excluded tracks failed', e, s);
      if (messenger != null && messenger.mounted) {
        showAppSnackBarOn(messenger, failedMessage);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final asyncSongs = ref.watch(excludedSongsProvider);
    final infos = ref.watch(excludedTrackInfosProvider).value ?? const {};

    return asyncSongs.when(
      loading: () => SettingsScaffold(
        title: l10n.settingsLibraryRemoved,
        parentPath: SettingsPaths.library,
        children: const [KMediaCardSkeletonList(rowCount: 3)],
      ),
      error: (_, _) => SettingsScaffold(
        title: l10n.settingsLibraryRemoved,
        parentPath: SettingsPaths.library,
        children: [
          KEmpty(
            icon: KIcons.permissionMissing,
            message: l10n.libraryLoadFailed,
            announce: true,
            actions: [
              KErrorAction(
                label: l10n.libraryRetry,
                onPressed: () => ref.invalidate(excludedSongsProvider),
              ),
            ],
          ),
        ],
      ),
      data: (songs) {
        if (songs.isEmpty) {
          return SettingsScaffold(
            title: l10n.settingsLibraryRemoved,
            parentPath: SettingsPaths.library,
            children: [
              KEmpty(
                icon: KIcons.hideFromLibrary,
                message: l10n.settingsLibraryRemovedEmpty,
              ),
            ],
          );
        }
        return SettingsScaffold(
          title: l10n.settingsLibraryRemoved,
          parentPath: SettingsPaths.library,
          spaced: false,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KSpace.x1,
                0,
                KSpace.x1,
                KSpace.x3,
              ),
              child: Text(
                l10n.settingsLibraryRemovedIntro,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            for (final (i, song) in songs.indexed)
              _RemovedSongRow(
                key: ValueKey(song.id),
                song: song,
                info: infos[song.id],
                first: i == 0,
                last: i == songs.length - 1,
                onRestore: () => unawaited(_restoreOne(context, ref, song)),
              ),
            const KGap(SettingsScaffold.blockGap - KMediaCard.gap),
            SetupCard(
              children: [
                MergeSemantics(
                  child: Semantics(
                    button: true,
                    enabled: true,
                    child: SetupRowFrame(
                      leading: const Icon(KIcons.reset),
                      title: Text(l10n.settingsLibraryRemovedRestoreAll),
                      subtitle: Text(
                        l10n.settingsLibraryRemovedRestoreAllNote(songs.length),
                      ),
                      onTap: () => unawaited(_restoreAll(context, ref)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _RemovedSongRow extends StatelessWidget {
  const _RemovedSongRow({
    super.key,
    required this.song,
    required this.info,
    required this.first,
    required this.last,
    required this.onRestore,
  });

  final ExcludedSong song;

  /// Null until the batch read lands; the row shows [song]'s own text then.
  final TrackInfo? info;

  /// Ends of the list: the rows read as one rounded settings block.
  final bool first;
  final bool last;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final info = this.info;
    final art = info != null
        ? TrackArt.of(info)
        : TrackArt.local(
            coverKey: null,
            seed: song.album?.isNotEmpty == true ? song.album! : song.title,
          );
    final artistLine = info != null
        ? trackArtistLine(info, unknown: l10n.libraryInfoUnknownArtist)
        : (song.artist == null || song.artist!.isEmpty
              ? l10n.libraryInfoUnknownArtist
              : song.artist!);
    final albumLine = info != null
        ? trackAlbumLine(info)
        : (song.album == null || song.album!.isEmpty ? null : song.album);
    final card = KMediaCard(
      title: song.title,
      line2: artistLine,
      line3: albumLine,
      leading: TrackCover(
        art: art,
        size: CoverSize.thumb,
        dimension: KMediaCard.coverSize,
        radius: KMediaCard.coverRadius,
      ),
      trailing: Semantics(
        container: true,
        button: true,
        label: l10n.settingsLibraryRemovedRestoreLabel(song.title),
        excludeSemantics: true,
        // The wrapper hides the button's own node, so it carries the action.
        onTap: onRestore,
        child: TextButton(
          onPressed: onRestore,
          child: Text(l10n.settingsLibraryRemovedRestore),
        ),
      ),
    );
    // Desktop rows are separate rounded cards already (KMediaCard auto).
    if ((!first && !last) || FormFactor.of(context) != FormFactor.mobile) {
      return card;
    }
    final corner = KRadius.lg.topLeft; // the settings block corner
    return ClipRRect(
      clipper: _BlockEndClipper(
        top: first ? corner : Radius.zero,
        bottom: last ? corner : Radius.zero,
      ),
      child: card,
    );
  }
}

/// Rounds the outer corners of the first / last row. The bottom edge sits
/// above the card's own gap, so the last row's visible fill gets the corner.
class _BlockEndClipper extends CustomClipper<RRect> {
  const _BlockEndClipper({required this.top, required this.bottom});

  final Radius top;
  final Radius bottom;

  @override
  RRect getClip(Size size) => RRect.fromLTRBAndCorners(
    0,
    0,
    size.width,
    size.height - KMediaCard.gap,
    topLeft: top,
    topRight: top,
    bottomLeft: bottom,
    bottomRight: bottom,
  );

  @override
  bool shouldReclip(_BlockEndClipper old) =>
      old.top != top || old.bottom != bottom;
}
