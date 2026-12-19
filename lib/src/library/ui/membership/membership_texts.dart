import '../../../../l10n/gen/app_localizations.dart';

/// Text of the confirmation dialog when removing online songs from the library.
class RemoveDialogText {
  const RemoveDialogText({
    required this.title,
    required this.body,
    required this.loss,
    this.saved,
    required this.confirmLabel,
  });

  final String title;
  final String body;
  final String? loss;
  final String? saved;
  final String confirmLabel;

  /// Whether Favorites or playlists lose entries, making the confirm button
  /// destructive.
  bool get hasLoss => loss != null;

  /// Secondary warning paragraph shown below [body], or `null` when neither
  /// Favorites/playlists nor saved albums/playlists are affected.
  String? get details => loss ?? saved;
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
  int savedHeld = 0,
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
    savedHeld: savedHeld,
  );
  final saved = loss == null
      ? _removeSavedSentence(l10n, single: single, savedHeld: savedHeld)
      : null;
  final confirmLabel = single
      ? l10n.libraryMenuRemoveFromLibrary
      : l10n.libraryRemoveConfirmMany(count);
  return RemoveDialogText(
    title: title,
    body: body,
    loss: loss,
    saved: saved,
    confirmLabel: confirmLabel,
  );
}

String? _removeLossSentence(
  AppLocalizations l10n, {
  required bool single,
  required int favorites,
  required int inPlaylists,
  required int savedHeld,
}) {
  final hasFav = favorites > 0;
  final hasPl = inPlaylists > 0;
  if (!hasFav && !hasPl) return null;
  final hasSaved = savedHeld > 0;
  final kind = hasFav && hasPl
      ? 'both'
      : hasPl
      ? 'playlist'
      : 'favorite';
  if (single) {
    if (hasSaved) return l10n.libraryRemoveLossAndSavedOne(kind);
    if (hasFav && hasPl) return l10n.libraryRemoveLossOneBoth;
    if (hasPl) return l10n.libraryRemoveLossOnePlaylist;
    return l10n.libraryRemoveLossOneFavorite;
  }
  if (hasSaved) {
    return l10n.libraryRemoveLossAndSavedMany(
      kind,
      favorites,
      inPlaylists,
      savedHeld,
    );
  }
  if (hasFav && hasPl) {
    return l10n.libraryRemoveLossManyBoth(favorites, inPlaylists);
  }
  if (hasFav) return l10n.libraryRemoveLossManyFavorite(favorites);
  return l10n.libraryRemoveLossManyPlaylist(inPlaylists);
}

String? _removeSavedSentence(
  AppLocalizations l10n, {
  required bool single,
  required int savedHeld,
}) {
  if (savedHeld <= 0) return null;
  return single
      ? l10n.libraryRemoveSavedOne
      : l10n.libraryRemoveSavedMany(savedHeld);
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
  int savedHeld = 0,
}) {
  final total = local + remote;
  final hasLoss = favorites > 0 || inPlaylists > 0;
  final extra = _mixedExtraSentence(
    l10n,
    favorites: favorites,
    inPlaylists: inPlaylists,
    savedHeld: savedHeld,
  );
  final baseRemote = l10n.libraryMixedHideRemote(remote);
  return MixedHideDialogText(
    title: l10n.libraryMixedHideTitle(total),
    localBody: l10n.libraryMixedHideLocal(local),
    remoteBody: extra == null ? baseRemote : '$baseRemote $extra',
    hasLoss: hasLoss,
    confirmLabel: l10n.libraryMixedHideConfirm(total),
  );
}

String? _mixedExtraSentence(
  AppLocalizations l10n, {
  required int favorites,
  required int inPlaylists,
  required int savedHeld,
}) {
  final hasFav = favorites > 0;
  final hasPl = inPlaylists > 0;
  final hasSaved = savedHeld > 0;
  if (!hasFav && !hasPl) {
    return hasSaved ? l10n.libraryRemoveSavedMany(savedHeld) : null;
  }
  if (hasSaved) {
    final kind = hasFav && hasPl
        ? 'both'
        : hasPl
        ? 'playlist'
        : 'favorite';
    return l10n.libraryMixedLossAndSaved(
      kind,
      favorites,
      inPlaylists,
      savedHeld,
    );
  }
  if (hasFav && hasPl) {
    return l10n.libraryMixedLossBoth(favorites, inPlaylists);
  }
  if (hasFav) return l10n.libraryMixedLossFavorite(favorites);
  return l10n.libraryMixedLossPlaylist(inPlaylists);
}

/// Text of the confirmation dialog when un-hearting one or more songs that
/// include online songs in the library.
class UnfavoriteDialogText {
  const UnfavoriteDialogText({
    required this.title,
    required this.body,
    required this.checkLabel,
    required this.checkSubtitle,
    required this.confirmLabel,
    required this.confirmLabelChecked,
    required this.destructiveWhenChecked,
  });

  final String title;
  final String body;
  final String checkLabel;
  final String? checkSubtitle;
  final String confirmLabel;
  final String confirmLabelChecked;
  final bool destructiveWhenChecked;
}

/// Builds the un-heart confirmation dialog text for [total] songs, of which
/// [remoteCount] are online songs in the library and [inPlaylists] of those
/// belong to at least one writable playlist.
UnfavoriteDialogText unfavoriteDialogText(
  AppLocalizations l10n, {
  required int total,
  required int remoteCount,
  required int inPlaylists,
  String? singleTitle,
}) {
  final single = total == 1 && singleTitle != null;
  final title = single
      ? l10n.libraryUnfavoriteTitleOne
      : l10n.libraryUnfavoriteTitleMany(total);
  final body = single
      ? l10n.libraryUnfavoriteBodyOne(singleTitle)
      : l10n.libraryUnfavoriteBodyMany(total);
  final checkLabel = single
      ? l10n.libraryUnfavoriteAlsoRemoveOne
      : l10n.libraryUnfavoriteAlsoRemoveMany(remoteCount);
  final checkSubtitle = inPlaylists <= 0
      ? null
      : single
      ? l10n.libraryRemoveLossOnePlaylist
      : l10n.libraryRemoveLossManyPlaylist(inPlaylists);
  final confirmLabel = single
      ? l10n.libraryFavoriteRemove
      : l10n.libraryRemoveConfirmMany(total);
  return UnfavoriteDialogText(
    title: title,
    body: body,
    checkLabel: checkLabel,
    checkSubtitle: checkSubtitle,
    confirmLabel: confirmLabel,
    confirmLabelChecked: l10n.libraryMenuRemoveFromLibrary,
    destructiveWhenChecked: inPlaylists > 0,
  );
}

/// Plain toast shown after un-hearting [count] songs through the confirmation
/// dialog with "Also remove from library" left unchecked (no Undo).
String unfavoritedToastText(AppLocalizations l10n, {required int count}) =>
    count == 1
    ? l10n.onlineFavoriteRemoved
    : l10n.libraryUnfavoritedMany(count);

/// SnackBar text shown after un-hearting [count] songs with "Also remove from
/// library" checked (with Undo).
String unfavoritedAndRemovedToastText(
  AppLocalizations l10n, {
  required int count,
  String? singleTitle,
}) => count == 1 && singleTitle != null
    ? l10n.libraryUnfavoritedAndRemovedOne(singleTitle)
    : l10n.libraryUnfavoritedAndRemovedMany(count);
