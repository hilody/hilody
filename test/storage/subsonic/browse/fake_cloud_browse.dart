import 'dart:typed_data';

import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/storage/domain/cloud/browse/browse_page.dart';
import 'package:hilody/src/storage/domain/cloud/browse/cloud_cards.dart';
import 'package:hilody/src/storage/domain/cloud/browse/folder_cloud_browse.dart';
import 'package:hilody/src/storage/domain/cloud/browse/library_cloud_browse.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';

/// Test double implementing both browse capabilities for capability checks.
final class FakeCloudBrowse implements FolderCloudBrowse, LibraryCloudBrowse {
  FakeCloudBrowse({
    this.supportsServerSearch = false,
    this.onLevel,
    this.onFolderSearch,
    this.onNewest,
    this.onAlbums,
    this.onArtists,
    this.onPlaylists,
    this.onAlbum,
    this.onArtist,
    this.onPlaylist,
    this.onLibrarySearch,
    this.onCover,
  });

  @override
  final bool supportsServerSearch;

  final Future<Result<FolderBrowsePage, SourceError>> Function(
    String? folderId,
    String? pageToken,
    CancelToken cancel,
  )?
  onLevel;
  final Future<Result<FolderBrowsePage, SourceError>> Function(
    String query,
    String? pageToken,
    CancelToken cancel,
  )?
  onFolderSearch;
  final Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> Function(
    String? pageToken,
    CancelToken cancel,
  )?
  onNewest;
  final Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> Function(
    String? pageToken,
    CancelToken cancel,
  )?
  onAlbums;
  final Future<Result<BrowsePage<CloudArtistCard>, SourceError>> Function(
    String? pageToken,
    CancelToken cancel,
  )?
  onArtists;
  final Future<Result<BrowsePage<CloudPlaylistCard>, SourceError>> Function(
    String? pageToken,
    CancelToken cancel,
  )?
  onPlaylists;
  final Future<Result<CloudAlbumDetail, SourceError>> Function(
    String id,
    CancelToken cancel,
  )?
  onAlbum;
  final Future<Result<CloudArtistDetail, SourceError>> Function(
    String id,
    CancelToken cancel,
  )?
  onArtist;
  final Future<Result<CloudPlaylistDetail, SourceError>> Function(
    String id,
    CancelToken cancel,
  )?
  onPlaylist;
  final Future<Result<CloudLibrarySearchResult, SourceError>> Function(
    String query,
    String? pageToken,
    CancelToken cancel,
  )?
  onLibrarySearch;
  final Future<Result<Uint8List?, SourceError>> Function(
    String coverRef,
    int? size,
    CancelToken cancel,
  )?
  onCover;

  @override
  Future<Result<FolderBrowsePage, SourceError>> level(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) =>
      onLevel?.call(folderId, pageToken, cancel) ??
      Future.value(const Ok(FolderBrowsePage(folders: [], files: [])));

  @override
  Future<Result<FolderBrowsePage, SourceError>> searchFolders(
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) =>
      onFolderSearch?.call(query, pageToken, cancel) ??
      (supportsServerSearch
          ? Future.value(const Ok(FolderBrowsePage(folders: [], files: [])))
          : throw UnsupportedError('Server search not supported'));

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> newest({
    String? pageToken,
    required CancelToken cancel,
  }) =>
      onNewest?.call(pageToken, cancel) ??
      Future.value(const Ok(BrowsePage(items: [])));

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> albums({
    String? pageToken,
    required CancelToken cancel,
  }) =>
      onAlbums?.call(pageToken, cancel) ??
      Future.value(const Ok(BrowsePage(items: [])));

  @override
  Future<Result<BrowsePage<CloudArtistCard>, SourceError>> artists({
    String? pageToken,
    required CancelToken cancel,
  }) =>
      onArtists?.call(pageToken, cancel) ??
      Future.value(const Ok(BrowsePage(items: [])));

  @override
  Future<Result<BrowsePage<CloudPlaylistCard>, SourceError>> playlists({
    String? pageToken,
    required CancelToken cancel,
  }) =>
      onPlaylists?.call(pageToken, cancel) ??
      Future.value(const Ok(BrowsePage(items: [])));

  @override
  Future<Result<CloudAlbumDetail, SourceError>> album(
    String id, {
    required CancelToken cancel,
  }) =>
      onAlbum?.call(id, cancel) ??
      Future.value(const Err(SourceError(SourceErrorKind.notFound)));

  @override
  Future<Result<CloudArtistDetail, SourceError>> artist(
    String id, {
    required CancelToken cancel,
  }) =>
      onArtist?.call(id, cancel) ??
      Future.value(const Err(SourceError(SourceErrorKind.notFound)));

  @override
  Future<Result<CloudPlaylistDetail, SourceError>> playlist(
    String id, {
    required CancelToken cancel,
  }) =>
      onPlaylist?.call(id, cancel) ??
      Future.value(const Err(SourceError(SourceErrorKind.notFound)));

  @override
  Future<Result<CloudLibrarySearchResult, SourceError>> search(
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) =>
      onLibrarySearch?.call(query, pageToken, cancel) ??
      Future.value(
        const Ok(
          CloudLibrarySearchResult(
            songs: BrowsePage(items: []),
            albums: BrowsePage(items: []),
            artists: BrowsePage(items: []),
          ),
        ),
      );

  @override
  Future<Result<Uint8List?, SourceError>> cover(
    String coverRef, {
    int? size,
    required CancelToken cancel,
  }) => onCover?.call(coverRef, size, cancel) ?? Future.value(const Ok(null));
}
