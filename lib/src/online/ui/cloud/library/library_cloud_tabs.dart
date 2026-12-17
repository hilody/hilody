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
    if (!_pages.hasClients || (!_moving && _pages.page == index.toDouble())) {
      return;
    }
    final mine = ++_move;
    _moving = true;
    try {
      await KMotion.goToPage(context, _pages, index);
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
              l10n.libraryTabAlbums,
              l10n.libraryTabArtists,
              l10n.navPlaylists,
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

  bool _hasItems() {
    final kind = widget.kind.name;
    return switch (widget.index) {
      0 => ref.read(cloudNewestAlbumsProvider(kind)).items.isNotEmpty,
      1 => ref.read(cloudAlbumsProvider(kind)).items.isNotEmpty,
      2 => ref.read(cloudArtistsProvider(kind)).items.isNotEmpty,
      _ => ref.read(cloudPlaylistsProvider(kind)).items.isNotEmpty,
    };
  }

  void _listenKeepAlive() {
    final kind = widget.kind.name;
    void onChange(bool? _, bool now) {
      if (_loaded != now) {
        _loaded = now;
        updateKeepAlive();
      }
    }

    switch (widget.index) {
      case 0:
        ref.listen(
          cloudNewestAlbumsProvider(kind).select((s) => s.items.isNotEmpty),
          onChange,
        );
      case 1:
        ref.listen(
          cloudAlbumsProvider(kind).select((s) => s.items.isNotEmpty),
          onChange,
        );
      case 2:
        ref.listen(
          cloudArtistsProvider(kind).select((s) => s.items.isNotEmpty),
          onChange,
        );
      default:
        ref.listen(
          cloudPlaylistsProvider(kind).select((s) => s.items.isNotEmpty),
          onChange,
        );
    }
  }

  @override
  void initState() {
    super.initState();
    _loaded = _hasItems();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    _listenKeepAlive();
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
