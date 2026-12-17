import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/data/cloud/cloud_accounts_query.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../source/refresh_keys.dart';
import '../cloud_kinds.dart';
import 'library_card_grid.dart';

/// Four-tab browse surface for a structured music library cloud account:
/// Mới thêm · Album · Nghệ sĩ · Playlist.
class LibraryCloudTabs extends ConsumerStatefulWidget {
  const LibraryCloudTabs({
    super.key,
    required this.kind,
    required this.account,
  });

  final CloudKind kind;
  final CloudAccountView account;

  @override
  ConsumerState<LibraryCloudTabs> createState() => _LibraryCloudTabsState();
}

class _LibraryCloudTabsState extends ConsumerState<LibraryCloudTabs> {
  final _pages = PageController();
  final _position = ValueNotifier<double>(0);
  int _selected = 0;
  int _move = 0;
  bool _moving = false;

  @override
  void initState() {
    super.initState();
    _pages.addListener(_publishPosition);
  }

  void _publishPosition() {
    if (!_pages.hasClients || !_pages.position.haveDimensions) return;
    _position.value = _pages.page ?? _position.value;
  }

  @override
  void dispose() {
    _pages.removeListener(_publishPosition);
    _pages.dispose();
    _position.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    if (index == _selected) return;
    setState(() => _selected = index);
    unawaited(_goTo(index));
  }

  Future<void> _goTo(int index) async {
    if (!_pages.hasClients || _pages.page?.round() == index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
      return;
    }
    final mine = ++_move;
    _moving = true;
    try {
      await _pages.animateToPage(
        index,
        duration: KMotion.normal,
        curve: KMotion.slide,
      );
    } finally {
      if (mine == _move) _moving = false;
    }
  }

  bool _onScrollEnd(ScrollEndNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.horizontal || _moving) {
      return false;
    }
    final page = _pages.page?.round();
    if (page != null && page != _selected) {
      setState(() => _selected = page);
    }
    return false;
  }

  void _refreshActiveTab() {
    final kindName = widget.kind.name;
    switch (_selected) {
      case 0:
        unawaited(
          ref.read(cloudNewestAlbumsProvider(kindName).notifier).refresh(),
        );
      case 1:
        unawaited(ref.read(cloudAlbumsProvider(kindName).notifier).refresh());
      case 2:
        unawaited(ref.read(cloudArtistsProvider(kindName).notifier).refresh());
      case 3:
        unawaited(
          ref.read(cloudPlaylistsProvider(kindName).notifier).refresh(),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return RefreshKeys(
      onRefresh: _refreshActiveTab,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KSecondaryTabBar(
            labels: [
              l10n.cloudTabNewest,
              l10n.onlineKindAlbum,
              l10n.onlineKindArtist,
              l10n.onlineKindPlaylist,
            ],
            selectedIndex: _selected,
            position: _position,
            onSelected: _selectTab,
            backTooltip: l10n.onlineTabsBackTooltip,
            backLabel: l10n.onlineTabsScrollBack,
            forwardTooltip: l10n.onlineTabsForwardTooltip,
            forwardLabel: l10n.onlineTabsScrollForward,
          ),
          Expanded(
            child: NotificationListener<ScrollEndNotification>(
              onNotification: _onScrollEnd,
              child: PageView.builder(
                controller: _pages,
                itemCount: 4,
                physics: desktop ? const NeverScrollableScrollPhysics() : null,
                itemBuilder: (_, index) => _KeptLibraryTab(
                  kind: widget.kind,
                  account: widget.account,
                  index: index,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _KeptLibraryTab extends ConsumerStatefulWidget {
  const _KeptLibraryTab({
    required this.kind,
    required this.account,
    required this.index,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final int index;

  @override
  ConsumerState<_KeptLibraryTab> createState() => _KeptLibraryTabState();
}

class _KeptLibraryTabState extends ConsumerState<_KeptLibraryTab>
    with AutomaticKeepAliveClientMixin {
  bool _loaded = false;

  @override
  bool get wantKeepAlive => _loaded;

  void _markLoaded(bool hasItems) {
    if (hasItems && !_loaded) {
      _loaded = true;
      updateKeepAlive();
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = AppLocalizations.of(context);
    final account = widget.account;
    return switch (widget.index) {
      0 => _buildAlbums(
        context,
        newest: true,
        emptyMessage: l10n.cloudEmptyAlbums(account.name),
      ),
      1 => _buildAlbums(
        context,
        newest: false,
        emptyMessage: l10n.cloudEmptyAlbums(account.name),
      ),
      2 => _buildArtists(context, l10n.cloudEmptyArtists(account.name)),
      _ => _buildPlaylists(context, l10n.cloudEmptyPlaylists(account.name)),
    };
  }

  Widget _buildAlbums(
    BuildContext context, {
    required bool newest,
    required String emptyMessage,
  }) {
    final kind = widget.kind;
    final account = widget.account;
    final albumProvider = newest
        ? cloudNewestAlbumsProvider(kind.name)
        : cloudAlbumsProvider(kind.name);
    final state = ref.watch(albumProvider);
    _markLoaded(state.items.isNotEmpty);
    return CloudPagedCardGrid(
      kind: kind,
      account: account,
      state: state,
      filledCards: true,
      emptyIcon: KIcons.album,
      emptyMessage: emptyMessage,
      itemBuilder: (_, album) =>
          CloudAlbumTile(kind: kind, account: account, album: album),
      onRefresh: () => ref.read(albumProvider.notifier).refresh(),
      onLoadMore: () => unawaited(ref.read(albumProvider.notifier).loadMore()),
    );
  }

  Widget _buildArtists(BuildContext context, String emptyMessage) {
    final kind = widget.kind;
    final account = widget.account;
    final provider = cloudArtistsProvider(kind.name);
    final state = ref.watch(provider);
    _markLoaded(state.items.isNotEmpty);
    return CloudPagedCardGrid(
      kind: kind,
      account: account,
      state: state,
      filledCards: false,
      emptyIcon: KIcons.artists,
      emptyMessage: emptyMessage,
      itemBuilder: (_, artist) =>
          CloudArtistTile(kind: kind, account: account, artist: artist),
      onRefresh: () => ref.read(provider.notifier).refresh(),
      onLoadMore: () => unawaited(ref.read(provider.notifier).loadMore()),
    );
  }

  Widget _buildPlaylists(BuildContext context, String emptyMessage) {
    final kind = widget.kind;
    final account = widget.account;
    final provider = cloudPlaylistsProvider(kind.name);
    final state = ref.watch(provider);
    _markLoaded(state.items.isNotEmpty);
    return CloudPagedCardGrid(
      kind: kind,
      account: account,
      state: state,
      filledCards: false,
      emptyIcon: KIcons.playlists,
      emptyMessage: emptyMessage,
      itemBuilder: (_, playlist) =>
          CloudPlaylistTile(kind: kind, account: account, playlist: playlist),
      onRefresh: () => ref.read(provider.notifier).refresh(),
      onLoadMore: () => unawaited(ref.read(provider.notifier).loadMore()),
    );
  }
}
