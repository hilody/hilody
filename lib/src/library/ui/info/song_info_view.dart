import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../media/domain/track_info.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../platform/state/file_manager_provider.dart';
import '../../../platform/state/link_opener_provider.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../domain/info/song_details.dart';
import '../../state/info/song_details_providers.dart';
import '../edit/tag_editor.dart';
import '../menus/link_rows.dart' show folderLocation;
import '../menus/menu_action_runner.dart';
import '../menus/menu_actions.dart';
import '../../state/menus/online_song_entry.dart';
import 'song_info_group_aligner.dart';
import 'song_info_groups.dart';
import 'song_info_hero.dart';
import 'song_info_notice.dart';
import 'song_info_row_actions.dart';
import 'song_info_rows.dart';
import 'song_info_skeleton.dart';
import 'song_info_source_specs.dart';
import 'song_info_web_actions.dart';

/// Body of the song info route: loading bars, "gone", a read error or the
/// groups. The head of a box (cover, name) is [SongInfoHero] drawn by the
/// frame; on a page the hero is the first item here.
class SongInfoView extends ConsumerWidget {
  const SongInfoView({
    super.key,
    required this.info,
    required this.onOpen,
    this.onSaved,
    this.group,
  });

  final TrackInfo info;

  /// A link or "go to folder" was chosen: the opener closes the route and
  /// opens the page at this location.
  final SongInfoOpenCallback onOpen;

  /// An edit opened from a pencil was saved.
  final VoidCallback? onSaved;

  /// Id of the group the page stands at once the details are shown; null or
  /// unknown: the top.
  final String? group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final page = KOverlayPageScope.maybeKindOf(context) == KOverlayKind.page;
    final async = ref.watch(songDetailsProvider(info.id));
    final Widget child;
    if (async.hasError && !async.hasValue) {
      child = _Message(
        icon: KIcons.warning,
        message: l10n.libraryInfoLoadFailed,
        page: page,
        back: false,
      );
    } else if (!async.hasValue) {
      child = const SongInfoSkeleton();
    } else if (async.value == null) {
      child = _Message(
        icon: KIcons.help,
        message: l10n.libraryNotFoundMessage,
        page: page,
        back: true,
      );
    } else {
      child = _Loaded(
        info: info,
        details: async.value!,
        page: page,
        onOpen: onOpen,
        onSaved: onSaved,
        group: group,
      );
    }
    return child;
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.message,
    required this.page,
    required this.back,
  });

  final IconData icon;
  final String message;
  final bool page;
  final bool back;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final empty = KEmpty(
      icon: icon,
      message: message,
      action: back
          ? KModalButton(
              label: l10n.libraryMenuBack,
              emphasis: KModalEmphasis.secondary,
              onPressed: () => Navigator.of(context).maybePop(),
            )
          : null,
    );
    return page ? empty : SizedBox(height: 280, child: empty);
  }
}

/// What an online song's source says right now. Watched, never read once:
/// the plugin can be removed, locked, updated or reinstalled and the stored
/// ids can change while the page is open. A local song knows nothing.
SongInfoOnline _watchOnline(WidgetRef ref, SongDetails details) {
  final remote = details.remote;
  if (remote == null) return const SongInfoOnline();
  final sources = ref.watch(remoteSourcesProvider);
  final links = ref.watch(
    onlineSongLinksProvider(
      OnlineSongKey(
        id: details.id,
        remote: remote,
        artistText: details.artistText,
        albumName: details.album,
      ),
    ),
  );
  return SongInfoOnline(
    links: links,
    state: sources.stateOf(remote),
    sourceName: sources.nameOf(remote.installId),
    returnsOnReinstall: sources.returnsOnReinstall(remote),
    known: sources != RemoteSources.unknown,
  );
}

/// How far the list builds ahead while it looks for the group to stand at.
const double _groupCacheExtent = 4000;

class _Loaded extends ConsumerStatefulWidget {
  const _Loaded({
    required this.info,
    required this.details,
    required this.page,
    required this.onOpen,
    required this.onSaved,
    required this.group,
  });

  final TrackInfo info;
  final SongDetails details;
  final bool page;
  final SongInfoOpenCallback onOpen;
  final VoidCallback? onSaved;
  final String? group;

  @override
  ConsumerState<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends ConsumerState<_Loaded> {
  final _groupKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final details = widget.details;
    final page = widget.page;
    final onOpen = widget.onOpen;
    final group = widget.group;
    final l10n = AppLocalizations.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final showEmpty = ref.watch(songInfoShowEmptyProvider);
    final canReveal = ref.watch(fileManagerProvider).canReveal;
    final sections = ref.watch(extensionRegistryProvider).songDetailSections;
    final online = _watchOnline(ref, details);
    final cloudSource = switch (details.cloudKind) {
      final kind? =>
        ref
            .watch(extensionRegistryProvider)
            .cloudSource(kind)
            ?.shortName(context),
      null => null,
    };
    final groups = buildSongInfoGroups(
      l10n,
      details,
      DateTime.now(),
      showEmpty: showEmpty,
      canReveal: canReveal,
      desktop: desktop,
      online: online,
      cloudSource: cloudSource,
    );
    final runner = MenuActionRunner(
      ProviderScope.containerOf(context, listen: false),
      context,
    );
    final path = details.path;
    final actions = SongInfoRowActions(
      openLink: (link) => onOpen(link.location, extra: link.extra),
      copyLink: (url) => unawaited(copySongInfoLink(context, url)),
      openWeb: (url) => unawaited(
        openSongInfoLink(context, ref.read(linkOpenerProvider), url),
      ),
      copied: (text) => showAppSnackBar(context, l10n.libraryInfoCopied(text)),
      copyFailed: () => showAppSnackBar(context, l10n.libraryMenuCopyFailed),
      copyPath: () {
        if (path == null) return;
        unawaited(
          copyText(
            context,
            path,
            done: l10n.tagEditCopied,
            failed: l10n.libraryMenuCopyFailed,
          ),
        );
      },
      goFolder: () {
        if (details.folder case final folder?) {
          onOpen(folderLocation(folder));
        }
      },
      reveal: () {
        if (path != null) runner.run(MenuAction.reveal(path));
      },
      toggleFavorite: (on) =>
          runner.run(MenuAction.favorite([details.id], on: on)),
      edit: (field) async {
        final saved = await openTagEditor(
          context,
          trackIds: [details.id],
          focus: field,
        );
        if (saved) widget.onSaved?.call();
      },
    );
    final side = page ? KSpace.x4 : KSpace.x6;
    // A full page runs under the system navigation bar (its frame leaves the
    // bottom alone), so its last row clears it; other frames already do.
    final tail = KSpace.x6 + (page ? MediaQuery.paddingOf(context).bottom : 0);
    final list = ListView(
      // The group may sit far down a lazy list: build far enough to find it.
      scrollCacheExtent: group == null
          ? null
          : const ScrollCacheExtent.pixels(_groupCacheExtent),
      padding: EdgeInsets.fromLTRB(side, KSpace.x2, side, tail),
      children: [
        if (page) ...[
          SongInfoHero(info: info, details: details),
          const KGap(KSpace.x2),
        ],
        if (details.cloudTagsPending &&
            details.status != SongFileStatus.missing)
          KInlineNotice(
            icon: KIcons.tag,
            title: l10n.cloudTags,
            message: l10n.cloudTagsHint(
              details.sourceName ?? cloudSource ?? '',
            ),
          )
        else
          SongInfoNotice(details: details, online: online),
        for (final g in groups) ...[
          KInfoGroup(
            key: g.id == group && g.rows.isNotEmpty ? _groupKey : null,
            title: g.title,
            icon: g.icon,
            children: [
              for (final r in g.rows)
                SongInfoRow(
                  key: ValueKey(r.id),
                  spec: r,
                  editField: editedFieldOf(r.id, details.editedFields),
                  canEdit:
                      details.status != SongFileStatus.missing &&
                      details.inLibrary,
                  trackId: details.id,
                  actions: actions,
                ),
            ],
          ),
          if (g.id == 'tags')
            for (final s in sections) s.build(context, details.id.value),
        ],
      ],
    );
    return group == null
        ? list
        : SongInfoGroupAligner(groupKey: _groupKey, child: list);
  }
}
