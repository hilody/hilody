import '../../../../l10n/gen/app_localizations.dart';

/// Text of the confirmation dialog when removing online songs from the library.
class RemoveDialogText {
  const RemoveDialogText({
    required this.title,
    required this.body,
    required this.loss,
    required this.confirmLabel,
  });

  final String title;
  final String body;
  final String? loss;
  final String confirmLabel;

  /// Whether Favorites or playlists lose entries, making the confirm button
  /// destructive.
  bool get hasLoss => loss != null;
}

/// Text of the confirmation dialog when hiding local songs and removing online
/// songs together.
class MixedHideDialogText {
  const MixedHideDialogText({
    required this.title,
    required this.localBody,
    required this.remoteBody,
    required this.hasLoss,
    required this.confirmLabel,
  });

  final String title;
  final String localBody;
  final String remoteBody;
  final bool hasLoss;
  final String confirmLabel;
}

/// Subtitle of the online-only "Remove from library" row in Advanced menus.
String onlineSongsSubtitle(AppLocalizations l10n, int count) =>
    l10n.libraryMenuOnlineSongsNote(count);

/// Subtitle of the mixed "Remove from library" row in Advanced menus.
String mixedHideSubtitle(
  AppLocalizations l10n, {
  required int local,
  required int remote,
}) => l10n.libraryMenuMixedHideNote(local, remote);

/// Builds the confirmation dialog text for removing [count] online songs from
/// the library.
///
/// Uses the single-song wording when [count] is 1 and [singleTitle] is set;
/// otherwise names [groupName] when set, or uses the generic selection wording.
RemoveDialogText removeFromLibraryDialogText(
  AppLocalizations l10n, {
  required int count,
  required int favorites,
  required int inPlaylists,
  String? singleTitle,
  String? groupName,
}) {
  final single = count == 1 && singleTitle != null;
  final title = single
      ? l10n.libraryRemoveTitleOne
      : l10n.libraryRemoveTitleMany(count);
  final body = single
      ? l10n.libraryRemoveBodyOne(singleTitle)
      : groupName != null
      ? l10n.libraryRemoveBodyGroup(count, groupName)
      : l10n.libraryRemoveBodySelection(count);
  final loss = _removeLossSentence(
    l10n,
    single: single,
    favorites: favorites,
    inPlaylists: inPlaylists,
  );
  final confirmLabel = single
      ? l10n.libraryMenuRemoveFromLibrary
      : l10n.libraryRemoveConfirmMany(count);
  return RemoveDialogText(
    title: title,
    body: body,
    loss: loss,
    confirmLabel: confirmLabel,
  );
}

String? _removeLossSentence(
  AppLocalizations l10n, {
  required bool single,
  required int favorites,
  required int inPlaylists,
}) {
  final hasFav = favorites > 0;
  final hasPl = inPlaylists > 0;
  if (!hasFav && !hasPl) return null;
  if (single) {
    if (hasFav && hasPl) return l10n.libraryRemoveLossOneBoth;
    if (hasPl) return l10n.libraryRemoveLossOnePlaylist;
    return l10n.libraryRemoveLossOneFavorite;
  }
  if (hasFav && hasPl) {
    return l10n.libraryRemoveLossManyBoth(favorites, inPlaylists);
  }
  if (hasFav) return l10n.libraryRemoveLossManyFavorite(favorites);
  return l10n.libraryRemoveLossManyPlaylist(inPlaylists);
}

/// SnackBar message after removing [count] online songs from the library.
String removeFromLibraryDoneText(
  AppLocalizations l10n, {
  required int count,
  String? singleTitle,
}) => count == 1 && singleTitle != null
    ? l10n.libraryRemovedOne(singleTitle)
    : l10n.libraryRemovedMany(count);

/// Builds the confirmation dialog text for excluding [local] local songs and
/// removing [remote] online songs together.
MixedHideDialogText mixedHideDialogText(
  AppLocalizations l10n, {
  required int local,
  required int remote,
  required int favorites,
  required int inPlaylists,
}) {
  final total = local + remote;
  final loss = _mixedLossSentence(
    l10n,
    favorites: favorites,
    inPlaylists: inPlaylists,
  );
  final baseRemote = l10n.libraryMixedHideRemote(remote);
  return MixedHideDialogText(
    title: l10n.libraryMixedHideTitle(total),
    localBody: l10n.libraryMixedHideLocal(local),
    remoteBody: loss == null ? baseRemote : '$baseRemote $loss',
    hasLoss: loss != null,
    confirmLabel: l10n.libraryMixedHideConfirm(total),
  );
}

String? _mixedLossSentence(
  AppLocalizations l10n, {
  required int favorites,
  required int inPlaylists,
}) {
  final hasFav = favorites > 0;
  final hasPl = inPlaylists > 0;
  if (!hasFav && !hasPl) return null;
  if (hasFav && hasPl) {
    return l10n.libraryMixedLossBoth(favorites, inPlaylists);
  }
  if (hasFav) return l10n.libraryMixedLossFavorite(favorites);
  return l10n.libraryMixedLossPlaylist(inPlaylists);
}
