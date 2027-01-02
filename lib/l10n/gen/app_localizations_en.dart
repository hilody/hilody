// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get navHome => 'Home';

  @override
  String get navLibrary => 'Library';

  @override
  String get navPlaylists => 'Playlists';

  @override
  String get navSearch => 'Search';

  @override
  String get navOnline => 'Online';

  @override
  String get navSettings => 'Settings';

  @override
  String get emptyHome => 'Nothing here yet. Your music will show up here.';

  @override
  String get emptySearch => 'Search your music.';

  @override
  String get proBadge => 'Pro';

  @override
  String get tooltipToggleSidebar => 'Show or hide the sidebar';

  @override
  String get tooltipBack => 'Back';

  @override
  String get tooltipForward => 'Forward';

  @override
  String get tooltipHome => 'Home';

  @override
  String get appComingSoon => 'Coming soon';

  @override
  String get appKeymap => 'Keyboard shortcuts';

  @override
  String get appAiChat => 'AI chat';

  @override
  String get appSearch => 'Search';

  @override
  String get appRescan => 'Rescan library';

  @override
  String appSidebarThemeTip(String current, String next) {
    return 'Theme: $current · tap to switch to $next';
  }

  @override
  String get appSidebarSleepNoTrack => 'Sleep timer, no song playing';

  @override
  String get appDbRefusedNewerTitle =>
      'Data was created by a newer version of Hilody';

  @override
  String get appDbRefusedIncompatibleTitle =>
      'Data is not compatible with this version of Hilody';

  @override
  String get appDbRefusedNewerBody =>
      'This database was created by a newer version of Hilody, so this version cannot open it. Update Hilody to the latest version to keep your data, or delete the database to start fresh.';

  @override
  String get appDbRefusedIncompatibleBody =>
      'This database is not compatible with this version of Hilody and cannot be opened safely. Update Hilody to a matching version, or delete the database to start fresh.';

  @override
  String get appDbRefusedDeleteAction => 'Delete data and start over';

  @override
  String get appDbRefusedConfirmTitle => 'Delete data and start over?';

  @override
  String get appDbRefusedConfirmBody =>
      'This deletes Hilody\'s library data (scanned library, playlists, history), settings stored in the database, and installed plugins and skins, then restarts startup. Your music files on this device will not be affected.';

  @override
  String get appDbRefusedConfirmCopies =>
      'Music kept for offline listening will also be deleted.';

  @override
  String get appDbRefusedConfirmButton => 'Delete and start over';

  @override
  String get appDbRefusedCancelButton => 'Cancel';

  @override
  String get appDbRefusedDeleteFailed =>
      'Could not delete the database files. Try again or check file permissions.';

  @override
  String get appDbRefusedTechTitle => 'Technical details';

  @override
  String get appDbRefusedCopyButton => 'Copy';

  @override
  String get appDbRefusedCopied => 'Technical details copied.';

  @override
  String get downloadWaiting => 'Waiting…';

  @override
  String get downloadUnknown => 'Downloading…';

  @override
  String downloadPercent(int percent) {
    return 'Downloading $percent %';
  }

  @override
  String downloadRunning(int percent, String amount) {
    return 'Downloading $percent % · $amount';
  }

  @override
  String get downloadInstalling => 'Installing…';

  @override
  String downloadInstallingNamed(String name) {
    return 'Installing $name';
  }

  @override
  String downloadCancel(String name) {
    return 'Cancel download of $name';
  }

  @override
  String downloadRetry(String name) {
    return 'Try again: $name';
  }

  @override
  String get downloadFailed =>
      'Download failed. Check your network and try again.';

  @override
  String get searchFieldHint => 'Search songs, albums, artists';

  @override
  String get searchFieldLabel => 'Search your music';

  @override
  String get searchAll => 'All';

  @override
  String get searchPlaceTitle => 'Search in';

  @override
  String searchPlaceButton(String name) {
    return 'Searching in: $name';
  }

  @override
  String get searchPlaceLibraryLine =>
      'Music on this device and music you added';

  @override
  String searchPlaceAsk(String query, String source) {
    return 'Search for “$query” on $source';
  }

  @override
  String get searchSourceOfflineMessage =>
      'Choose Library to search the music on this device.';

  @override
  String searchSourceNoResults(String query, String source) {
    return 'Nothing found for “$query” on $source.';
  }

  @override
  String get searchSourceNoResultsHint =>
      'Try other keywords, or choose another place.';

  @override
  String searchEverywhereLine(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count music sources',
      one: '1 music source',
    );
    return 'Library and $_temp0';
  }

  @override
  String get searchEverywhereAllKinds => 'Library, music sources and cloud';

  @override
  String get searchEverywhereCloudLine => 'Library and cloud';

  @override
  String get searchPlaceKinds => 'Source type';

  @override
  String get searchPlaceResults => 'Results';

  @override
  String get searchPlaceFilterHint => 'Find a source';

  @override
  String get searchPlacePinned => 'Pinned';

  @override
  String get searchScopeLabel => 'Sources to search';

  @override
  String searchEverywhereAsk(String query) {
    return 'Search for “$query” everywhere';
  }

  @override
  String searchEverywhereNoResults(String query) {
    return 'Nothing found for “$query” anywhere.';
  }

  @override
  String get searchEverywhereSearching => 'Searching';

  @override
  String get searchEverywhereNothing => 'Nothing found.';

  @override
  String get searchEverywhereHidden =>
      'Some sources have a problem. Turn off “With results” to see them.';

  @override
  String get searchOnlyResults => 'With results';

  @override
  String get searchPlaceNoAnswer => 'No answer';

  @override
  String get searchPlaceNothing => 'No results';

  @override
  String searchPlaceRetry(String source) {
    return 'Retry $source';
  }

  @override
  String searchMorePlaces(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more sources',
      one: '1 more source',
    );
    return 'Show $_temp0';
  }

  @override
  String searchPlacesFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources didn\'t answer',
      one: '1 source didn\'t answer',
    );
    return '$_temp0';
  }

  @override
  String searchNoResults(String query) {
    return 'Nothing found for “$query”.';
  }

  @override
  String get searchNoResultsHint => 'Try fewer words or type less.';

  @override
  String get searchFailed => 'Couldn\'t search';

  @override
  String get searchAlbumsFailed => 'Couldn\'t search albums';

  @override
  String get searchArtistsFailed => 'Couldn\'t search artists';

  @override
  String searchSongsCapped(int shown, int total) {
    return 'Showing the first $shown of $total songs in the library. Add a word to narrow the results.';
  }

  @override
  String searchAlbumsCapped(int shown, int total) {
    return 'Showing the first $shown of $total albums. Add a word to narrow the results.';
  }

  @override
  String searchArtistsCapped(int shown, int total) {
    return 'Showing the first $shown of $total artists. Add a word to narrow the results.';
  }

  @override
  String appMinimisedLabel(String name) {
    return '$name, minimised';
  }

  @override
  String appMinimisedLabelDetail(String name, String detail) {
    return '$name, $detail, minimised';
  }

  @override
  String get appMinimisedShowCards => 'Show cards';

  @override
  String appMinimisedOpen(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items open',
      one: '1 item open',
    );
    return '$_temp0';
  }

  @override
  String appMinimisedCount(int count) {
    return '$count items minimised';
  }

  @override
  String get appMinimisedCloseAll => 'Close all';

  @override
  String appMinimisedCloseAllTitle(int count) {
    return 'Close all $count items?';
  }

  @override
  String get appMinimisedCloseAllWeb =>
      'Text you were typing on the page will be lost. You stay signed in.';

  @override
  String get appMinimisedAnswering => 'Answering';

  @override
  String get appMinimisedNeedsUser => 'Needs your OK';

  @override
  String get appMinimisedAnswered => 'Answered';

  @override
  String get appMinimisedFailed => 'Failed';

  @override
  String appMinimisedCountDetail(String name, String detail, int count) {
    return '$name, $detail, $count items minimised';
  }

  @override
  String get appMinimisedNeedsUserAnnounce => 'AI chat needs your OK';

  @override
  String get scanSetupWelcomeTitle => 'Welcome to Hilody';

  @override
  String get scanSetupWelcomeSubtitle =>
      'A few basics to set up. You can change them in Settings at any time.';

  @override
  String get scanSetupPermissionsTitle => 'Permissions';

  @override
  String get scanSetupPermissionAudioTitle => 'Music and audio';

  @override
  String get scanSetupPermissionAudioSubtitle =>
      'Find and play songs on the device, read .lrc lyrics';

  @override
  String get scanSetupPermissionImagesTitle => 'Photos and videos';

  @override
  String get scanSetupPermissionImagesSubtitle =>
      'Only to read cover art (cover.jpg) in music folders. Hilody does not look at your photos or videos.';

  @override
  String get scanSetupPermissionAllowedLabel => 'Allowed';

  @override
  String get scanSetupPermissionMissingLabel => 'Not allowed';

  @override
  String get scanSetupPermissionsGranted => 'All permissions allowed';

  @override
  String get scanSetupPermissionsGrantedDesc =>
      'Music and audio · Photos and videos';

  @override
  String get scanSetupGrant => 'Allow';

  @override
  String get scanSetupGrantMissing => 'Allow the missing permission';

  @override
  String get scanSetupOpenAppSettings => 'Open app settings';

  @override
  String get scanSetupPermissionNote =>
      'Both are needed to continue. Hilody does not ask for “All files access”.';

  @override
  String get scanSetupPermissionBlockedNote =>
      'Android will not ask again because the permission was denied several times. Turn on both permissions in Settings › Apps › Hilody › Permissions, then come back here.';

  @override
  String get scanSetupAudioDenied =>
      'Music permission is needed to find songs on the device.';

  @override
  String get scanSetupImagesDenied =>
      'Photos permission is needed to read cover art in music folders.';

  @override
  String get scanSetupImagesLimited =>
      'Choosing only some photos cannot read cover.jpg: choose “Allow all”.';

  @override
  String get scanSetupAppearanceTitle => 'Appearance';

  @override
  String get scanSetupThemeLabel => 'Theme';

  @override
  String get scanSetupLanguageLabel => 'Language';

  @override
  String get scanSetupThemeSystem => 'Follow system';

  @override
  String get scanSetupThemeDark => 'Dark';

  @override
  String get scanSetupThemeLight => 'Light';

  @override
  String get scanSetupLanguageVietnamese => 'Tiếng Việt';

  @override
  String get scanSetupLanguageEnglish => 'English';

  @override
  String get scanSetupTabsTitle => 'Library tabs';

  @override
  String get scanSetupTabsHint =>
      'Turn on the tabs you want, drag to reorder. At least one tab stays on.';

  @override
  String scanSetupTabShow(String tab) {
    return 'Show the $tab tab';
  }

  @override
  String get scanSetupTabDrag => 'Drag to reorder';

  @override
  String get scanSetupTabLocked => 'At least one tab stays on';

  @override
  String get scanSetupFoldersTitle => 'Music folders';

  @override
  String get scanSetupFoldersHint =>
      'Hilody scans these folders and everything inside them.';

  @override
  String scanSetupFoldersHintCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'Hilody scans these folders · about $_temp0';
  }

  @override
  String get scanSetupFoldersNeedPermission =>
      'Allow music access to see the folders that have music.';

  @override
  String get scanSetupFoldersEmpty => 'No folder chosen yet.';

  @override
  String get scanSetupFoldersNoSystemMusic =>
      'Hilody could not find the system Music folder. Add the folder that holds your music.';

  @override
  String get scanSetupAddFolder => 'Add folder';

  @override
  String get scanSetupAddFolderDialog => 'Add folder…';

  @override
  String get scanSetupFolderSuggested => 'Suggested';

  @override
  String scanSetupFolderRemove(String name) {
    return 'Remove $name';
  }

  @override
  String scanSetupFolderSongs(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String get scanSetupFolderPickerTitle => 'Add music folders';

  @override
  String get scanSetupFolderPickerHint =>
      'Folders with music that Android found. Music you just copied to the phone may not be here until Android rescans.';

  @override
  String get scanSetupFolderSheetLoading => 'Looking for folders with music…';

  @override
  String get scanSetupNoMusicTitle => 'Android sees no music yet';

  @override
  String get scanSetupNoMusicBody =>
      'Music you just copied to the phone often does not show up until Android rescans.';

  @override
  String get scanSetupNoMusicCard =>
      'Android sees no music on this phone yet. Music you just copied often does not show up until Android rescans.';

  @override
  String get scanSetupRescan => 'Rescan';

  @override
  String get scanSetupRescanRow => 'Can\'t see your folder? Rescan';

  @override
  String get scanSetupRescanning => 'Rescanning…';

  @override
  String get scanSetupRescanningBody =>
      'Android is looking for music in the folders of internal storage and the SD card (Music and Download first).';

  @override
  String get scanSetupRescanningSheetNote =>
      'If you close this sheet, Android keeps scanning.';

  @override
  String scanSetupRescanDone(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Rescanned · Android found $countString songs.',
      one: 'Rescanned · Android found 1 song.',
    );
    return '$_temp0';
  }

  @override
  String get scanSetupStillNoMusicTitle => 'Still no music found';

  @override
  String get scanSetupStillNoMusicBody =>
      'Android rescanned but found no music files.';

  @override
  String get scanSetupStillNoMusicTipShared =>
      'Music must be in shared storage (for example Music or Download), not inside another app\'s Android › data folder.';

  @override
  String get scanSetupStillNoMusicTipRestart =>
      'Restart the phone so Android rescans all storage, then reopen Hilody.';

  @override
  String get scanSetupStillNoMusicCard => 'Android still sees no music.';

  @override
  String get scanSetupRescanFailed => 'Could not rescan.';

  @override
  String get scanSetupFolderListFailedTitle => 'Could not load the folder list';

  @override
  String get scanSetupFolderListFailedBody =>
      'Android did not answer in time or reported an error.';

  @override
  String get scanSetupExclusionSheetLoading => 'Looking for sub-folders…';

  @override
  String get scanSetupExclusionListFailed =>
      'Could not load the sub-folder list';

  @override
  String get scanSetupSheetCancel => 'Cancel';

  @override
  String get scanSetupExclusionsTitle => 'Excluded';

  @override
  String get scanSetupExclusionsHint =>
      'Skip these sub-folders when scanning (ringtones, recordings…).';

  @override
  String get scanSetupExclusionsEmpty => 'No folder excluded.';

  @override
  String get scanSetupAddExclusion => 'Add excluded folder';

  @override
  String get scanSetupAddExclusionDialog => 'Add excluded folder…';

  @override
  String scanSetupRefusedAlreadyChosen(String folder) {
    return '“$folder” is already chosen.';
  }

  @override
  String scanSetupRefusedInside(String folder, String root) {
    return '“$folder” is already inside “$root”.';
  }

  @override
  String scanSetupRefusedContains(String folder, String root) {
    return '“$folder” contains “$root”, which is already chosen.';
  }

  @override
  String scanSetupRefusedTooBroad(String folder) {
    return '“$folder” is too broad to scan.';
  }

  @override
  String scanSetupRefusedNotFolder(String folder) {
    return '“$folder” is not a folder.';
  }

  @override
  String scanSetupRefusedOutside(String folder) {
    return '“$folder” is not inside a music folder.';
  }

  @override
  String scanSetupRefusedAlreadyExcluded(String folder) {
    return '“$folder” is already excluded.';
  }

  @override
  String get scanSetupWriteFailed => 'Could not save that change. Try again.';

  @override
  String get scanSetupNext => 'Continue';

  @override
  String get scanSetupNextDisabled => 'Add at least one music folder';

  @override
  String get scanSetupNextBusy => 'Finishing…';

  @override
  String get scanSetupLoadFailed => 'Could not load this section.';

  @override
  String get scanSetupRetry => 'Try again';

  @override
  String get scanVolumeICloudDrive => 'iCloud Drive';

  @override
  String get scanVolumeInternal => 'Internal storage';

  @override
  String get scanVolumeSdCard => 'SD card';

  @override
  String get scanVolumeUsb => 'USB drive';

  @override
  String get scanHomeScanning => 'Scanning the library';

  @override
  String scanHomeProgress(int done, int total) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String doneString = doneNumberFormat.format(done);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Reading tags and covers · $doneString / $totalString songs';
  }

  @override
  String scanHomeAdded(int added) {
    final intl.NumberFormat addedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String addedString = addedNumberFormat.format(added);

    String _temp0 = intl.Intl.pluralLogic(
      added,
      locale: localeName,
      other: 'Added $addedString songs',
      one: 'Added 1 song',
    );
    return '$_temp0';
  }

  @override
  String scanHomeAddedDetail(int albums, int artists) {
    final intl.NumberFormat albumsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String albumsString = albumsNumberFormat.format(albums);
    final intl.NumberFormat artistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String artistsString = artistsNumberFormat.format(artists);

    String _temp0 = intl.Intl.pluralLogic(
      albums,
      locale: localeName,
      other: '$albumsString albums',
      one: '1 album',
    );
    String _temp1 = intl.Intl.pluralLogic(
      artists,
      locale: localeName,
      other: '$artistsString artists',
      one: '1 artist',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String get scanHomeNoTracks => 'No songs found';

  @override
  String get scanHomeChangeFolders => 'Change folders';

  @override
  String get scanHomeNoTracksDetail =>
      'Add another folder or remove some exclusions';

  @override
  String get scanHomeFailed => 'Could not scan the library';

  @override
  String get scanHomeFailedDetail =>
      'Could not read the music folders. Check access and try again.';

  @override
  String get scanHomeRetry => 'Try again';

  @override
  String get scanFolderPickerExcludeTitle => 'Choose a folder to exclude';

  @override
  String get scanFolderPickerExcludeCaption =>
      'Songs in the folder you choose and all its sub-folders will not show in the library. The files stay as they are.';

  @override
  String scanFolderPickerExcludeThis(String name) {
    return 'Exclude “$name”';
  }

  @override
  String get scanFolderPickerExcludeRoot => 'Exclude this folder';

  @override
  String get scanFolderPickerUseThis => 'Use this folder';

  @override
  String get scanFolderPickerAlreadyMusic => 'Already a music folder';

  @override
  String scanFolderPickerAlreadyMusicLine(int songs, int folders) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);
    final intl.NumberFormat foldersNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String foldersString = foldersNumberFormat.format(folders);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$foldersString folders',
      one: '1 folder',
    );
    String _temp2 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$foldersString folders',
      one: '1 folder',
    );
    String _temp3 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$_temp0 · $_temp1',
      zero: '$_temp2',
    );
    String _temp4 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp5 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$_temp3',
      zero: '$_temp4',
    );
    return 'Already a music folder · $_temp5';
  }

  @override
  String get scanFolderPickerInsideMusic => 'Already inside a music folder';

  @override
  String scanFolderPickerContainsMusic(String name) {
    return 'Contains the music folder “$name”';
  }

  @override
  String get scanFolderPickerExcluded => 'Excluded';

  @override
  String get scanFolderPickerEmpty => 'No sub-folders.';

  @override
  String get scanFolderPickerLoading => 'Loading folders…';

  @override
  String get scanFolderPickerFailed => 'Could not load the folders';

  @override
  String get scanFolderPickerUpHint => 'Go to the parent folder';

  @override
  String scanFolderPickerLevelLabel(String title, String path) {
    return '$title, in $path';
  }

  @override
  String get scanFolderPickerStorage => 'Storage';

  @override
  String get playbackNavQueue => 'Queue';

  @override
  String get playbackPlay => 'Play';

  @override
  String get playbackPause => 'Pause';

  @override
  String get playbackPauseLoading => 'Pause, loading';

  @override
  String get playbackLoadingText => 'Loading…';

  @override
  String get playbackOpenSongInfo => 'Open song info';

  @override
  String get playbackRowLoading => 'loading';

  @override
  String playbackAnnounceLoading(String title) {
    return 'Loading $title';
  }

  @override
  String get playbackNext => 'Next';

  @override
  String get playbackPrevious => 'Previous';

  @override
  String get playbackShuffle => 'Shuffle';

  @override
  String get playbackRepeatOff => 'Stop at the end';

  @override
  String get playbackRepeatOne => 'Repeat this song';

  @override
  String playbackRepeatTimes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Repeat this song $count more times',
      one: 'Repeat this song 1 more time',
    );
    return '$_temp0';
  }

  @override
  String get playbackRepeatAll => 'Repeat the whole queue';

  @override
  String get playbackRepeatAllShuffled =>
      'Repeat the whole queue, reshuffled every pass';

  @override
  String get playbackRepeatFewer => 'One time fewer';

  @override
  String get playbackRepeatMore => 'One time more';

  @override
  String get playbackFavoriteAdd => 'Add to favorites';

  @override
  String get playbackFavoriteRemove => 'Remove from favorites';

  @override
  String get playbackSleepTimer => 'Sleep timer';

  @override
  String get playbackLyrics => 'Lyrics';

  @override
  String get playbackVolume => 'Volume';

  @override
  String get playbackMute => 'Mute';

  @override
  String get playbackUnmute => 'Unmute';

  @override
  String get playbackExpand => 'Open Now Playing';

  @override
  String get playbackOpenNowPlaying => 'Open Now Playing';

  @override
  String get playbackPlayer => 'Player';

  @override
  String get playbackSeek => 'Playback position';

  @override
  String get playbackSeekCancel => 'Release to cancel';

  @override
  String playbackPositionValue(String position, String duration) {
    return '$position of $duration';
  }

  @override
  String playbackNoticeSkipped(String title) {
    return 'Skipped “$title”: file is gone';
  }

  @override
  String playbackNoticeSkippedMany(String title, String others) {
    return 'Skipped “$title” and $others more: files are gone';
  }

  @override
  String playbackNoticeFailed(String title) {
    return 'Could not play “$title”';
  }

  @override
  String get playbackStopAndClear => 'Stop playback';

  @override
  String get playbackBubbleShow => 'Show the player';

  @override
  String get playbackBubbleChangeStyle => 'Change style';

  @override
  String get playbackSwitchToBubble => 'Switch to bubble';

  @override
  String get playbackStoppedAnnouncement => 'Playback stopped';

  @override
  String get playbackNoticeFirstTrack => 'This is the first track';

  @override
  String get playbackNoticeQueueEnd => 'End of the queue';

  @override
  String get playbackNoticeQueueEmpty => 'The queue is empty';

  @override
  String get playbackNoticeFocusDenied =>
      'Could not play: another app is using the audio';

  @override
  String get playbackNoticeRepeatOff => 'Repeat: off';

  @override
  String get playbackNoticeRepeatAll => 'Repeat: whole queue';

  @override
  String get playbackNoticeRepeatOne => 'Repeat: this song';

  @override
  String get playbackNoticeRepeatDropped => 'Song changed, repeat not set';

  @override
  String get playbackNoticeRepeatThis => 'Repeat this song';

  @override
  String get playbackRepeatAllModes => 'All repeat modes…';

  @override
  String get playbackSidebarOpen => 'Menu';

  @override
  String get playbackSidebarClose => 'Close menu';

  @override
  String playbackQueueMobileCounts(int position, int total, String remaining) {
    final intl.NumberFormat positionNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String positionString = positionNumberFormat.format(position);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$positionString/$totalString · $remaining left';
  }

  @override
  String playbackRemainingHoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String playbackRemainingMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get playbackRemainingUnderMinute => 'under 1 min';

  @override
  String get playbackMore => 'More';

  @override
  String get playbackNowPlaying => 'Now playing';

  @override
  String get playbackMinimize => 'Minimise';

  @override
  String get playbackQueueSelectMany => 'Select several';

  @override
  String get playbackQueueAddTracks => 'Add tracks';

  @override
  String get playbackQueueCleanup => 'Clean up';

  @override
  String get playbackQueueSavePlaylist => 'Save as playlist';

  @override
  String get playbackQueueCleanupTitle => 'Remove from queue';

  @override
  String get playbackCleanupDuplicates => 'Duplicate tracks';

  @override
  String get playbackCleanupBefore => 'Earlier tracks';

  @override
  String get playbackCleanupAfter => 'Later tracks';

  @override
  String get playbackCleanupAll => 'All except the current track';

  @override
  String get playbackQueueLocate => 'Go to current track';

  @override
  String get playbackQueueReorder => 'Drag to reorder';

  @override
  String playbackQueueRemovedOne(String title) {
    return 'Removed “$title”';
  }

  @override
  String playbackQueueRemovedMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $countString tracks',
      one: 'Removed 1 track',
    );
    return '$_temp0';
  }

  @override
  String get playbackUndo => 'Undo';

  @override
  String get playbackRowFileMissing => 'File not found';

  @override
  String get playbackRowFileUnreadable => 'Couldn’t read the file';

  @override
  String playbackRowSourceNoAnswer(String source) {
    return '$source hasn’t answered';
  }

  @override
  String get playbackRowInsecure =>
      'Could not make a secure connection to this source';

  @override
  String get playbackRowRemoved => 'Removed from the library';

  @override
  String get playbackRowNoPermission => 'No permission to read music';

  @override
  String get playbackRowPlay => 'Play this track';

  @override
  String get playbackRowMoveUpNext => 'Move up next';

  @override
  String get playbackRowAlreadyNext => 'Already up next';

  @override
  String get playbackAskAi => 'Ask AI';

  @override
  String get playbackRemoveFromQueue => 'Remove from queue';

  @override
  String get playbackQueueStale => 'That track is no longer in the queue';

  @override
  String get playbackPickArtist => 'Choose an artist';

  @override
  String get playbackLyricsCard => 'Lyrics';

  @override
  String get playbackAddToPlaylist => 'Add to playlist';

  @override
  String get playbackLyricsSource => 'Lyrics source';

  @override
  String get playbackTranslateLyrics => 'Translate lyrics…';

  @override
  String playbackInfoSampleRate(String khz) {
    return '$khz kHz';
  }

  @override
  String playbackInfoBitrate(int kbps) {
    return '$kbps kbps';
  }

  @override
  String get playbackViewSplit => 'Split view';

  @override
  String get playbackViewLyricsOnly => 'Lyrics only';

  @override
  String get playbackViewCoverOnly => 'Cover only';

  @override
  String playbackViewSwitchTooltip(String mode) {
    return '$mode (V)';
  }

  @override
  String get playbackViewBackToSplit => 'Back to split view';

  @override
  String get playbackTranslate => 'Translate';

  @override
  String get playbackTabLyrics => 'Lyrics';

  @override
  String get playbackPanelClose => 'Close panel';

  @override
  String playbackQueuePanelCounts(int total, String remaining) {
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$totalString tracks',
      one: '1 track',
    );
    return '$_temp0 · $remaining left';
  }

  @override
  String playbackQueuePanelShort(int total) {
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$totalString tracks',
      one: '1 track',
    );
    return '$_temp0';
  }

  @override
  String playbackQueuePlayingAt(int position) {
    final intl.NumberFormat positionNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String positionString = positionNumberFormat.format(position);

    return 'Playing track $positionString';
  }

  @override
  String playbackQueueMobileShort(int position, int total) {
    final intl.NumberFormat positionNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String positionString = positionNumberFormat.format(position);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$positionString/$totalString';
  }

  @override
  String get playbackQueueEmpty => 'The queue is empty';

  @override
  String get playbackNoticeRetry => 'Try again';

  @override
  String get playbackNoticeOpenSettings => 'Open settings';

  @override
  String playbackNoticeFailedLink(String title, String source, String code) {
    return 'Could not play “$title”: $source returned no stream link ($code)';
  }

  @override
  String playbackNoticeFailedFormat(String title, String source) {
    return 'Could not play “$title”: Hilody cannot play $source\'s format yet';
  }

  @override
  String playbackNoticeFailedSecure(String title, String source) {
    return 'Could not play “$title”: no secure connection to $source';
  }

  @override
  String playbackNoticeFailedGone(String title, String source) {
    return 'Skipped “$title”: no longer on $source';
  }

  @override
  String playbackNoticeFailedGoneMany(
    String title,
    String others,
    String source,
  ) {
    return 'Skipped “$title” and $others more: no longer on $source';
  }

  @override
  String playbackNoticeFailedRestricted(String title, String source) {
    return 'Skipped “$title”: $source won’t let you play it';
  }

  @override
  String playbackNoticeFailedRestrictedMany(
    String title,
    String others,
    String source,
  ) {
    return 'Skipped “$title” and $others more: $source won’t let you play them';
  }

  @override
  String playbackNoticeStoppedRestricted(String title, String source) {
    return '$source won’t let you play “$title”. It may be limited by region or a paid plan.';
  }

  @override
  String playbackRowRestricted(String source) {
    return 'Restricted by $source';
  }

  @override
  String playbackNoticeFailedLive(String title) {
    return 'Skipped “$title”: it’s live, and Hilody can’t play that yet';
  }

  @override
  String playbackNoticeFailedLiveMany(String title, String others) {
    return 'Skipped “$title” and $others more: they’re live, and Hilody can’t play that yet';
  }

  @override
  String playbackNoticeStoppedLive(String title) {
    return '“$title” is live: Hilody can’t play it yet.';
  }

  @override
  String get playbackRowLive => 'Live: can’t play yet';

  @override
  String playbackNoticeFailedCode(String title, String code) {
    return 'Could not play “$title” ($code)';
  }

  @override
  String get playbackNoticePausedOffline =>
      'No network: online tracks cannot play';

  @override
  String playbackNoticePausedRateLimited(
    String source,
    String length,
    String time,
  ) {
    return '$source paused for $length (429). Playback can resume in $time.';
  }

  @override
  String playbackNoticePauseEnded(String source) {
    return '$source is no longer paused.';
  }

  @override
  String playbackNoticePauseMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String playbackNoticePauseSeconds(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n seconds',
      one: '1 second',
    );
    return '$_temp0';
  }

  @override
  String playbackNoticePausedNeedsConfig(String source) {
    return '$source needs setting up before it can play.';
  }

  @override
  String playbackNoticePausedBusy(String source) {
    return '$source is not answering: paused at this track.';
  }

  @override
  String playbackNoticeSourceSlow(String source) {
    return '$source is slow to answer, still loading…';
  }

  @override
  String playbackNoticeSkippedUnreadable(String title) {
    return 'Skipped “$title”: Hilody can’t read the file yet';
  }

  @override
  String playbackNoticeSkippedUnreadableMany(String title, String others) {
    return 'Skipped “$title” and $others more: Hilody can’t read the files yet';
  }

  @override
  String get playbackNoticeNextSong => 'Next song';

  @override
  String get playbackNoticeRescan => 'Scan again';

  @override
  String playbackNoticeStoppedMissing(String title) {
    return 'Can’t find the file of “$title”.';
  }

  @override
  String playbackNoticeStoppedUnreadable(String title) {
    return 'Hilody can’t read the file of “$title” yet.';
  }

  @override
  String playbackNoticeStoppedGone(String title, String source) {
    return '“$title” is no longer on $source.';
  }

  @override
  String playbackNoticeStoppedRemoved(String title) {
    return '“$title” was removed from the library.';
  }

  @override
  String get playbackNoticeStoppedNoPermission =>
      'Hilody can no longer read your music.';

  @override
  String get playbackNoticeGrant => 'Allow';

  @override
  String get playbackNoticeStoppedRow =>
      '3 songs in a row couldn’t play: paused.';

  @override
  String get playbackNoticeStoppedRowMissing =>
      '3 files in a row weren’t found: paused.';

  @override
  String playbackNoticeSkippedRemoved(String title) {
    return 'Skipped “$title”: its plugin was removed';
  }

  @override
  String playbackNoticeSkippedRemovedMany(String title, String others) {
    return 'Skipped “$title” and $others more: their plugin was removed';
  }

  @override
  String playbackNoticeSkippedLocked(String title) {
    return 'Skipped “$title”: can\'t play';
  }

  @override
  String playbackNoticeSkippedLockedMany(String title, String others) {
    return 'Skipped “$title” and $others more: can\'t play';
  }

  @override
  String playbackNoticeSkippedOffline(String title) {
    return 'Skipped “$title”: no network';
  }

  @override
  String playbackNoticeSkippedOfflineMany(String title, String others) {
    return 'Skipped “$title” and $others more: no network';
  }

  @override
  String get playbackSoundTitle => 'Sound';

  @override
  String playbackSoundSystemVolume(int percent) {
    return 'System volume $percent %';
  }

  @override
  String playbackSoundSystemVolumeSemantic(int percent) {
    return 'System volume $percent %, open the phone\'s volume panel';
  }

  @override
  String playbackVolumeLevel(int percent) {
    return 'Volume $percent %';
  }

  @override
  String get playbackVolumeMuted => 'Volume muted';

  @override
  String get playbackVolumeOwn => 'Hilody volume';

  @override
  String get playbackSongSpeed => 'Only for this song';

  @override
  String playbackOtherSongsSpeed(String speed) {
    return 'Other songs: $speed';
  }

  @override
  String get playbackSoundSpeed => 'Speed';

  @override
  String get playbackSpeedSlider => 'Playback speed';

  @override
  String get playbackSpeedSlower => 'Slower by 0.05';

  @override
  String get playbackSpeedFaster => 'Faster by 0.05';

  @override
  String playbackSpeedTapToType(String speed) {
    return 'Speed $speed, tap to type a number';
  }

  @override
  String get playbackSpeedField => 'Speed, from 0.5 to 2';

  @override
  String get playbackSoundOutput => 'Output';

  @override
  String get playbackOutputSpeaker => 'Phone speaker';

  @override
  String get playbackOutputWired => 'Wired headphones';

  @override
  String get playbackOutputBluetooth => 'Bluetooth';

  @override
  String get playbackOutputUsb => 'USB';

  @override
  String get playbackOutputHdmi => 'HDMI';

  @override
  String get playbackOutputOther => 'Audio output';

  @override
  String playbackOutputSemantic(String name) {
    return 'Output: $name. Open the system output picker';
  }

  @override
  String get playbackOutputOpenFailed => 'Couldn\'t open the output picker.';

  @override
  String playbackSoundReplayGain(String mode) {
    return 'ReplayGain · $mode';
  }

  @override
  String get playbackSoundOpen => 'Open Sound';

  @override
  String playbackSoundOpenSpeed(String speed) {
    return 'Open Sound, speed $speed';
  }

  @override
  String get playbackDeckInfo => 'Song info';

  @override
  String get playbackDeckNext => 'Next up';

  @override
  String playbackDeckPlays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'played $count times',
      one: 'played once',
    );
    return '$_temp0';
  }

  @override
  String get playbackDeckReshuffle => 'Reshuffles from the start';

  @override
  String get playbackDeckPreviousPage => 'Previous page';

  @override
  String get playbackDeckNextPage => 'Next page';

  @override
  String playbackDeckNextLeft(int count) {
    return 'Next up · $count left';
  }

  @override
  String get playbackEqTitle => 'Equalizer';

  @override
  String playbackEqEntry(String value) {
    return 'Equalizer · $value';
  }

  @override
  String get playbackEqOff => 'Off';

  @override
  String get playbackEqEdited => 'Edited';

  @override
  String get playbackEqInUse => 'In use';

  @override
  String get playbackEqOriginal => 'Hearing the original';

  @override
  String get playbackEqCompare => 'Hold to hear the original';

  @override
  String get playbackEqReset => 'Reset';

  @override
  String get playbackEqResetDone => 'Reset to Flat';

  @override
  String get playbackEqUndo => 'Undo';

  @override
  String get playbackEqZoneBass => 'Bass';

  @override
  String get playbackEqZoneMid => 'Mid';

  @override
  String get playbackEqZoneTreble => 'Treble';

  @override
  String get playbackEqBands => '10 frequency bands';

  @override
  String playbackEqDb(String value) {
    return '$value dB';
  }

  @override
  String get playbackEqStepDown => 'Lower by 0.5 dB';

  @override
  String get playbackEqStepUp => 'Raise by 0.5 dB';

  @override
  String get playbackEqQuick => 'Quick adjust';

  @override
  String get playbackEqQuickHint =>
      'Drag a knob right to raise it, left to lower it. Double-tap to set it back to 0.';

  @override
  String get playbackEqPresets => 'Presets';

  @override
  String get playbackEqSaveShort => 'Save…';

  @override
  String get playbackEqMore => 'More';

  @override
  String get playbackEqSaveAs => 'Save as preset…';

  @override
  String get playbackEqRename => 'Rename…';

  @override
  String get playbackEqDelete => 'Delete preset';

  @override
  String get playbackEqSaveTitle => 'Save preset';

  @override
  String get playbackEqRenameTitle => 'Rename preset';

  @override
  String get playbackEqName => 'Name';

  @override
  String get playbackEqNameTaken => 'A preset with this name exists';

  @override
  String get playbackEqSave => 'Save';

  @override
  String playbackEqDeleted(String name) {
    return 'Deleted “$name”';
  }

  @override
  String get playbackEqAutoVolume => 'Lower the volume automatically';

  @override
  String playbackEqAutoVolumeDesc(String state) {
    return 'So that boosted bands do not clip. $state.';
  }

  @override
  String playbackEqReducing(String db) {
    return 'Lowering by $db dB';
  }

  @override
  String get playbackEqNoReduction => 'No need to lower yet';

  @override
  String get playbackEqAutoOff => 'Off now';

  @override
  String get playbackEqPresetFlat => 'Flat';

  @override
  String get playbackEqPresetBass => 'Bass boost';

  @override
  String get playbackEqPresetTreble => 'Treble boost';

  @override
  String get playbackEqPresetVocal => 'Vocal';

  @override
  String get playbackEqPresetPop => 'Pop';

  @override
  String get playbackEqPresetRock => 'Rock';

  @override
  String get playbackEqPresetEdm => 'Electronic';

  @override
  String get playbackEqPresetJazz => 'Jazz';

  @override
  String get playbackEqPresetClassic => 'Classical';

  @override
  String get playbackEqPresetNight => 'Night';

  @override
  String get playbackEqHeadphones => 'Headphone correction';

  @override
  String get playbackEqHeadphonesDesc =>
      'Pick your headphones, the app sets the 10 bands to even them out';

  @override
  String get playbackEqHeadphonesIntro =>
      'The app sets the 10 bands to make up for what your headphones add or miss. Measurement data: AutoEq.';

  @override
  String get playbackEqHeadphonesSearch => 'Search headphones';

  @override
  String get playbackEqHeadphonesLoading => 'Loading the headphone list…';

  @override
  String get playbackEqHeadphonesOffline =>
      'A connection is needed to load the headphone list.';

  @override
  String playbackEqHeadphonesNone(String query) {
    return 'Nothing called “$query”. Try a shorter name, or pick a preset.';
  }

  @override
  String get playbackEqHeadphonesInEar => 'In-ear';

  @override
  String get playbackEqHeadphonesOverEar => 'Over-ear';

  @override
  String get playbackEqHeadphonesEarbud => 'Earbud';

  @override
  String get playbackEqHeadphonesFetching => 'Loading numbers…';

  @override
  String get playbackEqHeadphonesFailed =>
      'Could not load the numbers for these headphones.';

  @override
  String get playbackEqHeadphonesRetry => 'Try again';

  @override
  String get playbackNoticePausedSilence => 'Paused because the sound is off';

  @override
  String get playbackNoticeSettings => 'Settings';

  @override
  String get libraryTabSongs => 'Songs';

  @override
  String get libraryTabAlbums => 'Albums';

  @override
  String get libraryShelfSeeAll => 'See all';

  @override
  String get libraryTabArtists => 'Artists';

  @override
  String get libraryTabGenres => 'Genres';

  @override
  String get libraryTabLanguages => 'Languages';

  @override
  String get libraryTabFolders => 'Folders';

  @override
  String get libraryTabOffline => 'Offline';

  @override
  String get libraryNavFavorites => 'Favorites';

  @override
  String get libraryNavHistory => 'History';

  @override
  String get libraryNavMostPlayed => 'Most played';

  @override
  String librarySongCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String libraryAlbumCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString albums',
      one: '1 album',
    );
    return '$_temp0';
  }

  @override
  String libraryArtistCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString artists',
      one: '1 artist',
    );
    return '$_temp0';
  }

  @override
  String libraryGenreCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString genres',
      one: '1 genre',
    );
    return '$_temp0';
  }

  @override
  String libraryLanguageCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString languages',
      one: '1 language',
    );
    return '$_temp0';
  }

  @override
  String libraryFolderCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString folders',
      one: '1 folder',
    );
    return '$_temp0';
  }

  @override
  String libraryCountOf(int shown, int total, String unit) {
    final intl.NumberFormat shownNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String shownString = shownNumberFormat.format(shown);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$shownString / $totalString $unit';
  }

  @override
  String get libraryUnitSongs => 'songs';

  @override
  String get libraryUnitAlbums => 'albums';

  @override
  String get libraryUnitArtists => 'artists';

  @override
  String get libraryUnitGenres => 'genres';

  @override
  String get libraryUnitLanguages => 'languages';

  @override
  String get libraryUnitFolders => 'folders';

  @override
  String get libraryUnitMusicFolders => 'music folders';

  @override
  String get libraryPlayAll => 'Play';

  @override
  String get libraryShuffle => 'Shuffle';

  @override
  String get libraryPlayAlbum => 'Play album';

  @override
  String get libraryPlayArtist => 'Play all songs';

  @override
  String get libraryFilter => 'Filter';

  @override
  String get libraryFilterClose => 'Close filter';

  @override
  String get libraryFilterSongsHint => 'Filter songs';

  @override
  String get libraryFilterAlbumsHint => 'Filter albums';

  @override
  String get libraryFilterArtistsHint => 'Filter artists';

  @override
  String get libraryFilterGenresHint => 'Filter genres';

  @override
  String get libraryFilterLanguagesHint => 'Filter languages';

  @override
  String get libraryFilterFoldersHint => 'Filter in this folder';

  @override
  String get libraryOrderTooltip => 'Sort';

  @override
  String get libraryOrderAscText => 'A → Z';

  @override
  String get libraryOrderDescText => 'Z → A';

  @override
  String get libraryOrderAscNumber => 'Ascending';

  @override
  String get libraryOrderDescNumber => 'Descending';

  @override
  String get librarySortDialogTitle => 'Sort by';

  @override
  String get librarySortChosen => 'Chosen';

  @override
  String get librarySortNotChosen => 'Not chosen';

  @override
  String get librarySortReset => 'Reset';

  @override
  String get librarySortDone => 'Done';

  @override
  String get libraryOrderReverse => 'Reverse order';

  @override
  String librarySortDragHint(String label) {
    return 'Drag to reorder $label';
  }

  @override
  String librarySortFlipTooltip(String word) {
    return 'Switch direction: $word';
  }

  @override
  String librarySortFlipSemantics(String label, String word) {
    return '$label: $word, tap to switch direction';
  }

  @override
  String librarySortRemove(String label) {
    return 'Remove $label';
  }

  @override
  String librarySortAdd(String label) {
    return 'Add $label';
  }

  @override
  String get libraryOrderOldFirst => 'Oldest first';

  @override
  String get libraryOrderNewFirst => 'Newest first';

  @override
  String get libraryOrderFirstToLast => 'First → last';

  @override
  String get libraryOrderLastToFirst => 'Last → first';

  @override
  String librarySortMore(String label, int count) {
    return '$label +$count';
  }

  @override
  String get librarySortAdvanced => 'Advanced…';

  @override
  String get librarySortTitle => 'Name';

  @override
  String get librarySortArtist => 'Artist';

  @override
  String get librarySortAlbum => 'Album';

  @override
  String get librarySortYear => 'Year';

  @override
  String get librarySortDateAdded => 'Date added';

  @override
  String get librarySortPlayCount => 'Play count';

  @override
  String get librarySortDuration => 'Duration';

  @override
  String get librarySortTrackCount => 'Songs';

  @override
  String get librarySortAlbumCount => 'Albums';

  @override
  String get librarySortTrackNumber => 'Track number';

  @override
  String get librarySortName => 'Name';

  @override
  String get librarySortDateModified => 'Date modified';

  @override
  String get librarySortPlaylistOrder => 'Playlist order';

  @override
  String get libraryViewGrid => 'Grid';

  @override
  String get libraryViewList => 'List';

  @override
  String get libraryViewTree => 'Folder tree';

  @override
  String get libraryViewFlat => 'Flat list';

  @override
  String get libraryScanning => 'Scanning…';

  @override
  String libraryScanningTags(int done, int total) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String doneString = doneNumberFormat.format(done);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Scanning · $doneString / $totalString songs';
  }

  @override
  String libraryScanningTagsCount(int done) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String doneString = doneNumberFormat.format(done);

    return 'Scanning · $doneString songs';
  }

  @override
  String libraryScanningCovers(int done, int total) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String doneString = doneNumberFormat.format(done);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Fetching covers · $doneString / $totalString';
  }

  @override
  String get libraryScanningCoversStart => 'Fetching covers…';

  @override
  String get libraryEmptyTitle => 'Library is empty';

  @override
  String get libraryEmptyMessage => 'No songs in the chosen folders.';

  @override
  String get libraryChooseFolders => 'Choose music folders';

  @override
  String get libraryPlayFailed => 'Could not start playback';

  @override
  String get libraryNothingToPlay => 'Nothing to play';

  @override
  String get libraryLoadFailed => 'Could not load the list';

  @override
  String get libraryNowPlaying => 'Now playing';

  @override
  String get libraryFavoriteAdd => 'Add to favorites';

  @override
  String get libraryFavoriteRemove => 'Remove from favorites';

  @override
  String get libraryFavoriteFailed => 'Could not change favorites';

  @override
  String get libraryFavoriteLabel => 'Favorite';

  @override
  String libraryDurationMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String libraryDurationHours(int hours) {
    return '$hours h';
  }

  @override
  String librarySelectionCleared(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Deselected $countString songs',
      one: 'Deselected 1 song',
    );
    return '$_temp0';
  }

  @override
  String get librarySelectionGone =>
      'The selected songs are no longer in the library';

  @override
  String libraryDurationHoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String libraryAlbumStats(int songs, int minutes) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    return '$_temp0 • $minutes min';
  }

  @override
  String get libraryLanguageUnknown => 'Unknown';

  @override
  String get libraryLanguagesNote =>
      'From the language tag of each song; songs without a tag are detected by Hilody. Change this in Settings › Library.';

  @override
  String get libraryFoldersAll => 'All folders';

  @override
  String get libraryFoldersHidden => 'Hidden levels';

  @override
  String get libraryGoToFolder => 'Go to folder';

  @override
  String get libraryVolumeInternal => 'Internal storage';

  @override
  String get libraryVolumeSdCard => 'SD card';

  @override
  String get libraryVolumeUsb => 'USB drive';

  @override
  String libraryFolderCounts(int songs, int folders) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);
    final intl.NumberFormat foldersNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String foldersString = foldersNumberFormat.format(folders);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$foldersString folders',
      one: '1 folder',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String libraryFolderRowCounts(int songs, int folders) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);
    final intl.NumberFormat foldersNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String foldersString = foldersNumberFormat.format(folders);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$foldersString folders',
      one: '1 folder',
    );
    String _temp2 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$foldersString folders',
      one: '1 folder',
    );
    String _temp3 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$_temp0 · $_temp1',
      zero: '$_temp2',
    );
    String _temp4 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp5 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$_temp3',
      zero: '$_temp4',
    );
    return '$_temp5';
  }

  @override
  String libraryMusicFolderCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString music folders',
      one: '1 music folder',
    );
    return '$_temp0';
  }

  @override
  String libraryFolderBarCounts(int folders, int songs) {
    final intl.NumberFormat foldersNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String foldersString = foldersNumberFormat.format(folders);
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);

    String _temp0 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$foldersString folders',
      one: '1 folder',
    );
    String _temp1 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp2 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp3 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$_temp0 · $_temp1',
      zero: '$_temp2',
    );
    String _temp4 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$foldersString folders',
      one: '1 folder',
    );
    String _temp5 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$_temp3',
      zero: '$_temp4',
    );
    return '$_temp5';
  }

  @override
  String libraryFolderHeaderLabel(String name, String parent) {
    return '$name, in $parent';
  }

  @override
  String get libraryFolderHeaderUpHint => 'Go up to the parent folder';

  @override
  String libraryFolderMenuNote(int songs, String duration) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    return '$_temp0 • $duration';
  }

  @override
  String get libraryFolderNoSubfolders => 'No subfolders';

  @override
  String get libraryFolderNoMatch =>
      'No folders or songs in this folder match.';

  @override
  String get libraryFoldersNoMatch => 'No folders match.';

  @override
  String get libraryFolderSearchAll => 'Search all folders';

  @override
  String libraryMenuExcludeNamed(String name) {
    return 'Exclude “$name” from library';
  }

  @override
  String libraryFolderSongsHeader(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Songs in this folder · $countString';
  }

  @override
  String libraryFlatSongsHeader(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString songs in this folder (not including subfolders)';
  }

  @override
  String get libraryOfflineNoteTitle => 'No network';

  @override
  String libraryOfflineNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString online songs are dimmed and play',
      one: '1 online song is dimmed and plays',
    );
    return '$_temp0 when you’re back online.';
  }

  @override
  String libraryOfflineNoteKept(int kept, int count) {
    final intl.NumberFormat keptNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String keptString = keptNumberFormat.format(kept);
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      kept,
      locale: localeName,
      other: '$keptString offline songs still play',
      one: '1 offline song still plays',
    );
    String _temp1 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString online songs are dimmed and play',
      one: '1 online song is dimmed and plays',
    );
    return '$_temp0. $_temp1 when you’re back online.';
  }

  @override
  String get libraryRetry => 'Try again';

  @override
  String get libraryPermissionMissing => 'Missing permission to read music';

  @override
  String get libraryGrantPermission => 'Grant';

  @override
  String get libraryNotFoundTitle => 'Not found';

  @override
  String get libraryNotFoundMessage => 'This is no longer in your library.';

  @override
  String get libraryPlay => 'Play';

  @override
  String get libraryAppearsIn => 'Appears on';

  @override
  String libraryAlbumsOf(String name) {
    return 'Albums · $name';
  }

  @override
  String libraryArtistsOf(String name) {
    return 'Artists · $name';
  }

  @override
  String libraryAppearsInOf(String name) {
    return 'Appears on · $name';
  }

  @override
  String libraryAppearsInAlbumCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count albums',
      one: '1 album',
    );
    return 'Appears on $_temp0';
  }

  @override
  String get libraryLanguageNoTag => 'No language tag';

  @override
  String get libraryShowMore => 'Show more';

  @override
  String get libraryShowLess => 'Show less';

  @override
  String get libraryLanguageUnknownNote =>
      'These songs have no language tag and Hilody could not detect one (often instrumentals). Add a language tag in Edit info, or change how languages are detected in Settings › Library.';

  @override
  String get libraryMenuGoTo => 'Go to';

  @override
  String get libraryMenuGoAlbum => 'Go to album';

  @override
  String get libraryMenuGoArtist => 'Go to artist';

  @override
  String get libraryMenuGoAlbumArtist => 'Go to album artist';

  @override
  String get libraryMenuGoGenre => 'Go to genre';

  @override
  String get libraryMenuGoLanguage => 'Go to language';

  @override
  String get libraryMenuGoFolder => 'Go to folder';

  @override
  String get libraryMenuKindAlbum => 'Album';

  @override
  String get libraryMenuKindArtist => 'Artist';

  @override
  String get libraryMenuKindAlbumArtist => 'Album artist';

  @override
  String get libraryMenuKindFolder => 'Folder';

  @override
  String get libraryMenuKindGenre => 'Genre';

  @override
  String get libraryMenuKindLanguage => 'Language';

  @override
  String get libraryMenuKindComposer => 'Composer';

  @override
  String get libraryMenuKindPlaylist => 'Playlist';

  @override
  String libraryMenuAlbumArtistCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString album artists',
      one: '1 album artist',
    );
    return '$_temp0';
  }

  @override
  String get libraryMenuArtistAlbums => 'Albums by artist';

  @override
  String get libraryMenuReveal => 'Show in file manager';

  @override
  String get libraryMenuNoAlbum => 'No album';

  @override
  String get libraryMenuUntitledAlbum => 'Untitled album';

  @override
  String get libraryMenuNoArtist => 'No artist';

  @override
  String libraryMenuAppearsCount(int count) {
    return 'appears on $count';
  }

  @override
  String get libraryMenuCopy => 'Copy';

  @override
  String libraryMenuCopyItem(String what) {
    return 'Copy $what';
  }

  @override
  String get libraryMenuCopyFieldArtistTitle => 'Artist – Title';

  @override
  String get libraryMenuCopyFieldTitle => 'Title';

  @override
  String get libraryMenuCopyFieldArtist => 'Artist';

  @override
  String get libraryMenuCopyFieldAlbum => 'Album';

  @override
  String get libraryMenuCopyFieldFilePath => 'File path';

  @override
  String get libraryMenuCopyFieldFolderPath => 'Folder path';

  @override
  String get libraryMenuCopyFieldPath => 'Path';

  @override
  String get libraryMenuCopyFieldLink => 'Link';

  @override
  String libraryMenuCopyFieldLinkSource(String source) {
    return '$source link';
  }

  @override
  String get libraryMenuCopyFieldAlbumName => 'Album name';

  @override
  String get libraryMenuCopyFieldArtistAlbum => 'Artist – Album';

  @override
  String get libraryMenuCopyFieldArtistName => 'Artist name';

  @override
  String get libraryMenuCopyFieldPlaylistName => 'Playlist name';

  @override
  String get libraryMenuCopyFieldFolderName => 'Folder name';

  @override
  String get libraryMenuCopyFieldGenreName => 'Genre name';

  @override
  String get libraryMenuCopyFieldLanguageName => 'Language name';

  @override
  String get libraryMenuCopyFieldComposerName => 'Composer name';

  @override
  String get libraryMenuCopied => 'Copied';

  @override
  String get libraryMenuBarShuffle => 'Shuffle';

  @override
  String get libraryMenuBarSleepTimer => 'Sleep';

  @override
  String get libraryMenuBarLyrics => 'Lyrics';

  @override
  String get libraryMenuBarNext => 'Next';

  @override
  String get libraryMenuBarQueueEnd => 'Queue';

  @override
  String get libraryMenuAddToQueueEnd => 'Add to end of queue';

  @override
  String get libraryMenuBarUnfavoriteAll => 'Remove all from favorites';

  @override
  String get libraryMenuBarPlaylist => 'Playlist';

  @override
  String get libraryMenuBarNoFavoriteFolder => 'Not available for folders';

  @override
  String get libraryMenuBarAlreadyFavorites => 'Already in Favorites';

  @override
  String get libraryMenuBarStatusUnknown => 'Status unavailable';

  @override
  String get libraryMenuAddToPlaylist => 'Add to playlist…';

  @override
  String get libraryMenuFavoriteAll => 'Add all to favorites';

  @override
  String get libraryMenuEditSong => 'Edit song info';

  @override
  String get libraryMenuEditAlbum => 'Edit album info';

  @override
  String get libraryMenuSelect => 'Select';

  @override
  String get libraryMenuDeselect => 'Deselect';

  @override
  String get libraryMenuAskAiSong => 'Ask AI about this song';

  @override
  String get libraryMenuAskAiAlbum => 'Ask AI about this album';

  @override
  String get libraryMenuAskAiArtist => 'Ask AI about this artist';

  @override
  String get libraryMenuAskAiSongs => 'Ask AI about these songs';

  @override
  String get libraryMenuAdvanced => 'Advanced';

  @override
  String get libraryMenuHide => 'Remove from library';

  @override
  String get libraryMenuHideNote =>
      'Keeps the files; undo in Settings › Library';

  @override
  String get libraryMenuDeleteFiles => 'Delete files from device';

  @override
  String get libraryMenuMoveToTrash => 'Move files to Trash';

  @override
  String libraryMenuFileCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String get libraryMenuCopyPath => 'Copy path';

  @override
  String get libraryMenuExclude => 'Exclude from library';

  @override
  String get libraryMenuExcludeNote =>
      'Keeps the files; undo in Settings › Library › Exclusions';

  @override
  String get libraryMenuIncludesSubfolders => 'Includes subfolders';

  @override
  String get libraryMenuPlayDirect => 'Play only songs in this folder';

  @override
  String libraryMenuPlayDirectNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return '$_temp0, without subfolders';
  }

  @override
  String libraryMenuSelectionTitle(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs selected',
      one: '1 song selected',
    );
    return '$_temp0';
  }

  @override
  String get libraryMenuMore => 'More options';

  @override
  String get libraryMenuBack => 'Back';

  @override
  String get libraryMenuPlayNext => 'Play next';

  @override
  String get libraryMenuPlayingNext => 'Playing next';

  @override
  String get libraryMenuQueued => 'Added to queue';

  @override
  String get libraryMenuQueueFailed => 'Could not change the queue';

  @override
  String libraryMenuExcluded(String name) {
    return 'Excluded “$name” from the library';
  }

  @override
  String get libraryMenuUndo => 'Undo';

  @override
  String get libraryMenuExcludeFailed => 'Could not exclude the folder';

  @override
  String get libraryMenuUndoFailed => 'Could not undo';

  @override
  String get libraryMenuRevealFailed => 'Could not open the file manager';

  @override
  String get libraryMenuLoadFailed => 'Could not open the menu';

  @override
  String get libraryMenuSongInfo => 'Song info';

  @override
  String libraryMenuPluginGone(String source) {
    return 'Plugin removed · $source';
  }

  @override
  String get libraryInfoFormat => 'Format';

  @override
  String get libraryInfoBitrate => 'Bitrate';

  @override
  String get libraryInfoSampleRate => 'Sample rate';

  @override
  String libraryInfoSampleRateValue(String khz) {
    return '$khz kHz';
  }

  @override
  String get libraryInfoBitDepth => 'Bit depth';

  @override
  String libraryInfoBitDepthValue(int bits) {
    return '$bits-bit';
  }

  @override
  String get libraryInfoSize => 'Size';

  @override
  String get libraryInfoPath => 'Path';

  @override
  String get libraryInfoPlayCount => 'Plays';

  @override
  String get libraryInfoUnknown => 'Unknown';

  @override
  String get libraryInfoGroupTags => 'Tags';

  @override
  String get libraryInfoGroupAudio => 'Audio';

  @override
  String get libraryInfoGroupFile => 'File';

  @override
  String get libraryInfoGroupYou => 'Yours';

  @override
  String get libraryInfoTitle => 'Title';

  @override
  String get libraryInfoArtist => 'Artist';

  @override
  String get libraryInfoAlbum => 'Album';

  @override
  String get libraryInfoAlbumArtist => 'Album artist';

  @override
  String get libraryInfoGenre => 'Genre';

  @override
  String get libraryInfoComposer => 'Composer';

  @override
  String get libraryInfoReleased => 'Release date';

  @override
  String get libraryInfoTrackNo => 'Track';

  @override
  String get libraryInfoDisc => 'Disc';

  @override
  String get libraryInfoLanguage => 'Language';

  @override
  String get libraryInfoComment => 'Comment';

  @override
  String get libraryInfoDescription => 'Description';

  @override
  String get libraryInfoDuration => 'Duration';

  @override
  String get libraryInfoCodec => 'Codec';

  @override
  String get libraryInfoChannels => 'Channels';

  @override
  String get libraryInfoReplayGain => 'ReplayGain';

  @override
  String libraryInfoReplayGainTrack(String gain) {
    return 'Track $gain dB';
  }

  @override
  String libraryInfoReplayGainAlbum(String gain) {
    return 'Album $gain dB';
  }

  @override
  String libraryInfoReplayGainR128(String value) {
    return '$value (R128)';
  }

  @override
  String get libraryInfoMusicFolder => 'Music folder';

  @override
  String get libraryInfoModified => 'File modified';

  @override
  String get libraryInfoAdded => 'Added';

  @override
  String get libraryInfoFavorite => 'Favorite';

  @override
  String get libraryInfoRating => 'Rating';

  @override
  String get libraryInfoSkips => 'Skipped';

  @override
  String get libraryInfoFirstPlayed => 'First played';

  @override
  String get libraryInfoLastPlayed => 'Last played';

  @override
  String get libraryInfoNeverPlayed => 'Never played';

  @override
  String get libraryInfoFavoriteOn => 'Favorite';

  @override
  String get libraryInfoFavoriteOff => 'Not a favorite';

  @override
  String get libraryInfoUnknownArtist => 'Unknown artist';

  @override
  String get libraryInfoAutoDetected => 'detected';

  @override
  String get libraryInfoThisYear => 'this year';

  @override
  String get libraryInfoMono => 'Mono';

  @override
  String get libraryInfoStereo => 'Stereo';

  @override
  String libraryInfoYearsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count years ago',
      one: '1 year ago',
    );
    return '$_temp0';
  }

  @override
  String libraryInfoChannelCount(int count) {
    return '$count channels';
  }

  @override
  String libraryInfoTimes(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString times',
      one: '1 time',
    );
    return '$_temp0';
  }

  @override
  String libraryInfoBitrateAverage(int kbps) {
    return '$kbps kbps (average)';
  }

  @override
  String libraryInfoDateWithAge(String date, String age) {
    return '$date · $age';
  }

  @override
  String libraryInfoShowEmpty(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show $count empty fields',
      one: 'Show 1 empty field',
    );
    return '$_temp0';
  }

  @override
  String get libraryInfoHideEmpty => 'Hide empty fields';

  @override
  String get libraryInfoNoEmpty => 'No empty fields';

  @override
  String libraryInfoEmptyBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count empty fields',
      one: '1 empty field',
    );
    return '$_temp0';
  }

  @override
  String get libraryInfoMissingTitle => 'File not found';

  @override
  String get libraryInfoEditedTooltip => 'Edited in Hilody · open to edit';

  @override
  String libraryInfoEditedSpoken(String label) {
    return '$label edited in Hilody, open to edit';
  }

  @override
  String libraryInfoMissingBody(String date) {
    return 'Missing since $date. The song stays in the library with what was read last; it returns when the file is back and scanned again.';
  }

  @override
  String get libraryInfoMissingBodyNoDate =>
      'The song stays in the library with what was read last; it returns when the file is back and scanned again.';

  @override
  String get libraryInfoScanErrorTitle => 'Tags could not be read';

  @override
  String get libraryInfoScanErrorBody =>
      'The file is damaged or in a format Hilody cannot read tags from.';

  @override
  String get libraryInfoTaglessTitle => 'This file has almost no tags';

  @override
  String get libraryInfoTaglessBody =>
      'No artist, album, genre or year. The title comes from the file name. Edit tags in the song menu › Edit song info.';

  @override
  String libraryInfoCopied(String value) {
    return 'Copied: $value';
  }

  @override
  String libraryInfoGoArtist(String name) {
    return 'Open artist page $name';
  }

  @override
  String libraryInfoGoAlbum(String name) {
    return 'Open album page $name';
  }

  @override
  String libraryInfoGoGenre(String name) {
    return 'Open genre page $name';
  }

  @override
  String libraryInfoGoLanguage(String name) {
    return 'Open language page $name';
  }

  @override
  String get libraryInfoMore => 'More options';

  @override
  String get libraryInfoClose => 'Close';

  @override
  String get libraryInfoLoadFailed => 'Could not read the song info';

  @override
  String get libraryInfoGroupSource => 'Source';

  @override
  String get libraryInfoSourcePlugin => 'Plugin';

  @override
  String get libraryInfoSourceLink => 'Link';

  @override
  String get libraryInfoSourceCode => 'Track ID';

  @override
  String libraryInfoGoPlugin(String name) {
    return 'Open plugin page $name';
  }

  @override
  String libraryInfoOpenOn(String source) {
    return 'Open on $source';
  }

  @override
  String get libraryInfoOpenLinkFailed => 'Could not open the link';

  @override
  String libraryInfoSourceGoneTitle(String source) {
    return 'Plugin $source removed';
  }

  @override
  String get libraryInfoSourceGoneBody =>
      'The song stays in your playlists, Favorites and History with the saved info.';

  @override
  String libraryInfoSourceGoneReinstall(String source) {
    return 'Install $source again to play this song.';
  }

  @override
  String get libraryInfoSourceGoneReinstallBare =>
      'Install the plugin again to play this song.';

  @override
  String get libraryPanelLabel => 'Selected songs';

  @override
  String get libraryPanelClear => 'Clear selection';

  @override
  String get libraryPanelPlayAll => 'Play all selected';

  @override
  String get libraryPanelEdit => 'Edit info';

  @override
  String get libraryPanelAddToPlaylist => 'Add to playlist…';

  @override
  String get libraryPanelMore => 'Options for the selection';

  @override
  String get libraryPanelSelectAll => 'Select all songs on this screen';

  @override
  String get libraryPanelExpand => 'Show the selected songs';

  @override
  String get libraryPanelCollapse => 'Collapse';

  @override
  String get libraryPanelReorder => 'Drag to change the play order';

  @override
  String get libraryMenuCopyFailed => 'Could not copy';

  @override
  String get libraryActionFailed => 'Couldn\'t complete the action';

  @override
  String get libraryRowPluginGone => 'Plugin removed';

  @override
  String get libraryRowCannotPlay => 'Can\'t play';

  @override
  String libraryRowPluginGoneTap(String source) {
    return 'Plugin $source was removed.';
  }

  @override
  String get libraryRowPluginGoneTapBare => 'Plugin was removed.';

  @override
  String libraryRowSourceNoteCannotPlay(String source) {
    return 'Source: $source, can\'t play';
  }

  @override
  String libraryRowSourceNote(String source) {
    return 'Source: $source';
  }

  @override
  String libraryGroupDurationBelow(int min) {
    return '< $min min';
  }

  @override
  String libraryGroupDurationBetween(int from, int to) {
    return '$from–$to min';
  }

  @override
  String libraryGroupDurationFrom(int min) {
    return '≥ $min min';
  }

  @override
  String libraryGroupPlaysAtLeast(int n) {
    return '$n+ plays';
  }

  @override
  String libraryGroupPlaysRange(int from, int to) {
    return '$from–$to plays';
  }

  @override
  String get libraryGroupPlaysNone => 'Never played';

  @override
  String libraryGroupCountAtLeast(int n) {
    return '$n+';
  }

  @override
  String libraryGroupCountRange(int from, int to) {
    return '$from–$to';
  }

  @override
  String get libraryGroupNoAlbum => 'No album';

  @override
  String libraryGroupDisc(int n) {
    return 'Disc $n';
  }

  @override
  String get libraryJumpTitle => 'Jump to';

  @override
  String libraryJumpSubtitle(String sort, int count, String unit) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Sorted by $sort · $countString $unit';
  }

  @override
  String get libraryFastScrollLabel => 'Fast scroll';

  @override
  String libraryTypeAheadFound(String what, String prefix) {
    return 'Jump to $what: $prefix';
  }

  @override
  String libraryTypeAheadNone(String what, String prefix) {
    return 'No $what starting with $prefix';
  }

  @override
  String get libraryTypeAheadSongTitle => 'song title';

  @override
  String get libraryUnitItems => 'items';

  @override
  String libraryItemCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String get libraryVariousArtists => 'Various Artists';

  @override
  String get librarySinglesAndEps => 'Singles & EPs';

  @override
  String librarySinglesOf(String name) {
    return 'Singles & EPs · $name';
  }

  @override
  String librarySingleEpCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString singles & EPs',
      one: '1 single or EP',
    );
    return '$_temp0';
  }

  @override
  String get libraryReleaseSingle => 'Single';

  @override
  String get libraryReleaseEp => 'EP';

  @override
  String get libraryArtistRoleTooltip => 'Choose artist role';

  @override
  String libraryArtistRoleLabel(String role) {
    return 'Role: $role';
  }

  @override
  String get libraryRoleArtist => 'Artists';

  @override
  String get libraryRoleAlbumArtist => 'Album artists';

  @override
  String get libraryRoleComposer => 'Composers';

  @override
  String libraryAlbumArtistCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString album artists',
      one: '1 album artist',
    );
    return '$_temp0';
  }

  @override
  String libraryComposerCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString composers',
      one: '1 composer',
    );
    return '$_temp0';
  }

  @override
  String get libraryUnitAlbumArtists => 'album artists';

  @override
  String get libraryUnitComposers => 'composers';

  @override
  String get libraryMenuGoComposer => 'Go to composer';

  @override
  String libraryInfoGoComposer(String name) {
    return 'Open composer page $name';
  }

  @override
  String libraryHideOne(String title) {
    return 'Removed “$title” from the library';
  }

  @override
  String libraryHideMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $countString songs from the library',
      one: 'Removed 1 song from the library',
    );
    return '$_temp0';
  }

  @override
  String get libraryHideFailed => 'Could not remove from the library';

  @override
  String get libraryMenuAddToLibrary => 'Add to library';

  @override
  String get libraryMenuRemoveFromLibrary => 'Remove from library';

  @override
  String libraryMenuOnlineSongsNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString online songs',
      one: '1 online song',
    );
    return '$_temp0';
  }

  @override
  String libraryMenuMixedHideNote(int local, int remote) {
    final intl.NumberFormat localNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String localString = localNumberFormat.format(local);
    final intl.NumberFormat remoteNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String remoteString = remoteNumberFormat.format(remote);

    String _temp0 = intl.Intl.pluralLogic(
      local,
      locale: localeName,
      other: '$localString local songs',
      one: '1 local song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      remote,
      locale: localeName,
      other: '$remoteString online songs',
      one: '1 online song',
    );
    return '$_temp0: keep files · $_temp1: remove';
  }

  @override
  String get libraryRemoveTitleOne => 'Remove from library?';

  @override
  String libraryRemoveTitleMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove $countString songs from library?',
      one: 'Remove 1 song from library?',
    );
    return '$_temp0';
  }

  @override
  String libraryRemoveBodyOne(String title) {
    return '“$title” will no longer be in your library.';
  }

  @override
  String libraryRemoveBodyGroup(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$countString songs from “$name” will no longer be in your library.',
      one: '1 song from “$name” will no longer be in your library.',
    );
    return '$_temp0';
  }

  @override
  String libraryRemoveBodySelection(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs will no longer be in your library.',
      one: '1 song will no longer be in your library.',
    );
    return '$_temp0';
  }

  @override
  String get libraryRemoveLossOneBoth =>
      'It will also be removed from Favorites and playlists, but stays in History.';

  @override
  String get libraryRemoveLossOnePlaylist =>
      'It will also be removed from playlists, but stays in History.';

  @override
  String get libraryRemoveLossOneFavorite =>
      'It will also be removed from Favorites, but stays in History.';

  @override
  String libraryRemoveLossManyBoth(int favorites, int playlists) {
    final intl.NumberFormat favoritesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String favoritesString = favoritesNumberFormat.format(favorites);
    final intl.NumberFormat playlistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playlistsString = playlistsNumberFormat.format(playlists);

    String _temp0 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other: '$favoritesString songs will also be removed from Favorites',
      one: '1 song will also be removed from Favorites',
    );
    String _temp1 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other: '$playlistsString songs from playlists',
      one: '1 song from playlists',
    );
    return '$_temp0, $_temp1; they stay in History.';
  }

  @override
  String libraryRemoveLossManyFavorite(int favorites) {
    final intl.NumberFormat favoritesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String favoritesString = favoritesNumberFormat.format(favorites);

    String _temp0 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other:
          '$favoritesString songs will also be removed from Favorites; they stay in History.',
      one: '1 song will also be removed from Favorites; it stays in History.',
    );
    return '$_temp0';
  }

  @override
  String libraryRemoveLossManyPlaylist(int playlists) {
    final intl.NumberFormat playlistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playlistsString = playlistsNumberFormat.format(playlists);

    String _temp0 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other:
          '$playlistsString songs will also be removed from playlists; they stay in History.',
      one: '1 song will also be removed from playlists; it stays in History.',
    );
    return '$_temp0';
  }

  @override
  String get libraryRemoveSavedOne =>
      'It also leaves the saved album or playlist and won’t be added back automatically.';

  @override
  String libraryRemoveSavedMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$countString songs also leave saved albums or playlists and won’t be added back automatically.',
      one: '1 song also leaves a saved album or playlist and won’t be added back automatically.',
    );
    return '$_temp0';
  }

  @override
  String libraryRemoveLossAndSavedOne(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'both': 'Favorites and playlists',
      'playlist': 'playlists',
      'other': 'Favorites',
    });
    return 'It will also be removed from $_temp0, but stays in History, and leaves the saved album or playlist (won’t be added back automatically).';
  }

  @override
  String libraryRemoveLossAndSavedMany(
    String kind,
    int favorites,
    int playlists,
    int saved,
  ) {
    final intl.NumberFormat favoritesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String favoritesString = favoritesNumberFormat.format(favorites);
    final intl.NumberFormat playlistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playlistsString = playlistsNumberFormat.format(playlists);
    final intl.NumberFormat savedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String savedString = savedNumberFormat.format(saved);

    String _temp0 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other: '$favoritesString songs will also be removed from Favorites',
      one: '1 song will also be removed from Favorites',
    );
    String _temp1 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other: '$playlistsString songs from playlists',
      one: '1 song from playlists',
    );
    String _temp2 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other:
          '$playlistsString songs will also be removed from playlists; they stay in History',
      one: '1 song will also be removed from playlists; it stays in History',
    );
    String _temp3 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other:
          '$favoritesString songs will also be removed from Favorites; they stay in History',
      one: '1 song will also be removed from Favorites; it stays in History',
    );
    String _temp4 = intl.Intl.selectLogic(kind, {
      'both': '$_temp0, $_temp1; they stay in History',
      'playlist': '$_temp2',
      'other': '$_temp3',
    });
    String _temp5 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other:
          '$savedString songs leave saved albums or playlists (won’t be added back automatically).',
      one: '1 song leaves a saved album or playlist (won’t be added back automatically).',
    );
    return '$_temp4, and $_temp5';
  }

  @override
  String libraryRemoveConfirmMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove $countString songs',
      one: 'Remove 1 song',
    );
    return '$_temp0';
  }

  @override
  String get libraryAddedToLibrary => 'Added to library';

  @override
  String libraryAddedManyToLibrary(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Added $countString songs to library',
      one: 'Added 1 song to library',
    );
    return '$_temp0';
  }

  @override
  String libraryAddedSomeToLibrary(int added, int already) {
    final intl.NumberFormat addedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String addedString = addedNumberFormat.format(added);
    final intl.NumberFormat alreadyNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String alreadyString = alreadyNumberFormat.format(already);

    String _temp0 = intl.Intl.pluralLogic(
      added,
      locale: localeName,
      other: 'Added $addedString songs ($alreadyString already in library)',
      one: 'Added 1 song ($alreadyString already in library)',
    );
    return '$_temp0';
  }

  @override
  String libraryAddedPagedToLibrary(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Added $countString songs from “$name” to library',
      one: 'Added 1 song from “$name” to library',
    );
    return '$_temp0';
  }

  @override
  String libraryAddedCappedToLibrary(String name, int cap) {
    final intl.NumberFormat capNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String capString = capNumberFormat.format(cap);

    return 'Added the first $capString songs from “$name” to library (up to $capString songs at a time).';
  }

  @override
  String libraryAddedCappedUnnamedToLibrary(int count, int cap) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);
    final intl.NumberFormat capNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String capString = capNumberFormat.format(cap);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Added $countString songs to library (up to $capString songs at a time).',
      one: 'Added 1 song to library (up to $capString songs at a time).',
    );
    return '$_temp0';
  }

  @override
  String get libraryUnsaveStayNote =>
      'Songs you favorited, added to playlists, or added individually will stay.';

  @override
  String get libraryAddToLibraryFailed => 'Could not add to library';

  @override
  String libraryRemovedOne(String title) {
    return 'Removed “$title” from library';
  }

  @override
  String libraryRemovedMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $countString songs from library',
      one: 'Removed 1 song from library',
    );
    return '$_temp0';
  }

  @override
  String get libraryRemoveFailed => 'Could not remove from library';

  @override
  String libraryMixedHideTitle(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove $countString songs from library?',
      one: 'Remove 1 song from library?',
    );
    return '$_temp0';
  }

  @override
  String libraryMixedHideLocal(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$countString local songs move to Removed; files stay on your device and can be restored in Settings › Library › Removed.',
      one: '1 local song moves to Removed; the file stays on your device and can be restored in Settings › Library › Removed.',
    );
    return '$_temp0';
  }

  @override
  String libraryMixedHideRemote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString online songs will be removed from your library.',
      one: '1 online song will be removed from your library.',
    );
    return '$_temp0';
  }

  @override
  String libraryMixedLossBoth(int favorites, int playlists) {
    final intl.NumberFormat favoritesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String favoritesString = favoritesNumberFormat.format(favorites);
    final intl.NumberFormat playlistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playlistsString = playlistsNumberFormat.format(playlists);

    String _temp0 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other: '$favoritesString songs will also be removed from Favorites',
      one: '1 song will also be removed from Favorites',
    );
    String _temp1 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other: '$playlistsString songs from playlists',
      one: '1 song from playlists',
    );
    return '$_temp0, $_temp1.';
  }

  @override
  String libraryMixedLossFavorite(int favorites) {
    final intl.NumberFormat favoritesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String favoritesString = favoritesNumberFormat.format(favorites);

    String _temp0 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other: '$favoritesString songs will also be removed from Favorites.',
      one: '1 song will also be removed from Favorites.',
    );
    return '$_temp0';
  }

  @override
  String libraryMixedLossPlaylist(int playlists) {
    final intl.NumberFormat playlistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playlistsString = playlistsNumberFormat.format(playlists);

    String _temp0 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other: '$playlistsString songs will also be removed from playlists.',
      one: '1 song will also be removed from playlists.',
    );
    return '$_temp0';
  }

  @override
  String libraryMixedLossAndSaved(
    String kind,
    int favorites,
    int playlists,
    int saved,
  ) {
    final intl.NumberFormat favoritesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String favoritesString = favoritesNumberFormat.format(favorites);
    final intl.NumberFormat playlistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playlistsString = playlistsNumberFormat.format(playlists);
    final intl.NumberFormat savedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String savedString = savedNumberFormat.format(saved);

    String _temp0 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other: '$favoritesString songs will also be removed from Favorites',
      one: '1 song will also be removed from Favorites',
    );
    String _temp1 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other: '$playlistsString songs from playlists',
      one: '1 song from playlists',
    );
    String _temp2 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other: '$playlistsString songs will also be removed from playlists',
      one: '1 song will also be removed from playlists',
    );
    String _temp3 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other: '$favoritesString songs will also be removed from Favorites',
      one: '1 song will also be removed from Favorites',
    );
    String _temp4 = intl.Intl.selectLogic(kind, {
      'both': '$_temp0, $_temp1',
      'playlist': '$_temp2',
      'other': '$_temp3',
    });
    String _temp5 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other:
          '$savedString songs leave saved albums or playlists (won’t be added back automatically).',
      one: '1 song leaves a saved album or playlist (won’t be added back automatically).',
    );
    return '$_temp4, and $_temp5';
  }

  @override
  String libraryMixedHideConfirm(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove $countString songs',
      one: 'Remove 1 song',
    );
    return '$_temp0';
  }

  @override
  String get libraryUnfavoriteTitleOne => 'Remove from Favorites?';

  @override
  String libraryUnfavoriteTitleMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove $countString songs from Favorites?',
      one: 'Remove 1 song from Favorites?',
    );
    return '$_temp0';
  }

  @override
  String libraryUnfavoriteBodyOne(String title) {
    return '“$title” will no longer be in Favorites.';
  }

  @override
  String libraryUnfavoriteBodyMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs will no longer be in Favorites.',
      one: '1 song will no longer be in Favorites.',
    );
    return '$_temp0';
  }

  @override
  String get libraryUnfavoriteAlsoRemoveOne => 'Also remove from library';

  @override
  String libraryUnfavoriteAlsoRemoveMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Also remove $countString online songs from library',
      one: 'Also remove 1 online song from library',
    );
    return '$_temp0';
  }

  @override
  String libraryUnfavoritedMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $countString songs from Favorites',
      one: 'Removed 1 song from Favorites',
    );
    return '$_temp0';
  }

  @override
  String libraryUnfavoritedAndRemovedOne(String title) {
    return 'Removed “$title” from Favorites and library';
  }

  @override
  String libraryUnfavoritedAndRemovedMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $countString songs from Favorites and library',
      one: 'Removed 1 song from Favorites and library',
    );
    return '$_temp0';
  }

  @override
  String get libraryFavoriteAddedWithLibrary =>
      'Added to Favorites and library';

  @override
  String get libraryAiNotForSong => 'This source does not allow AI use';

  @override
  String get libraryAiNotForSongs => 'These sources do not allow AI use';

  @override
  String get librarySourceRetrying => 'Retrying';

  @override
  String librarySourceBusyUntil(String time) {
    return 'Busy · try again at $time';
  }

  @override
  String librarySourcesSearching(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more sources',
      one: '1 more source',
    );
    return 'Searching $_temp0';
  }

  @override
  String get playlistFavoritesName => 'Favorites';

  @override
  String get playlistDefaultName => 'New playlist';

  @override
  String playlistCopyName(String name) {
    return '$name (copy)';
  }

  @override
  String playlistFavoritesCopyName(String date) {
    return 'Favorites ($date)';
  }

  @override
  String get playlistYours => 'Your playlists';

  @override
  String playlistCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString playlists',
      one: '1 playlist',
    );
    return '$_temp0';
  }

  @override
  String playlistTrackCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
      zero: 'No songs',
    );
    return '$_temp0';
  }

  @override
  String playlistEditedOn(String date) {
    return 'Edited $date';
  }

  @override
  String get playlistFilterHint => 'Filter playlists';

  @override
  String get playlistFilterNoMatch => 'No playlists match.';

  @override
  String get playlistsEmptyTitle => 'No playlists yet';

  @override
  String get playlistsEmptyMessage =>
      'Create a playlist to keep songs in your own order, or import an M3U file.';

  @override
  String get playlistCreateAction => 'Create playlist';

  @override
  String get playlistImportM3uAction => 'Import M3U file…';

  @override
  String get playlistHubStats => 'Stats';

  @override
  String get playlistFabOpen => 'Create';

  @override
  String get playlistFabClose => 'Close';

  @override
  String get playlistFabNew => 'New playlist';

  @override
  String get playlistFabImport => 'Import M3U file';

  @override
  String get playlistFabSmart => 'Smart playlist';

  @override
  String get playlistFilterSongsNoMatch => 'No songs match.';

  @override
  String get playlistDragHandle => 'Drag to reorder';

  @override
  String get playlistNotInLibrary => 'Not in library';

  @override
  String playlistUnavailableNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs are',
      one: '1 song is',
    );
    return '$_temp0 not in your library: dimmed and skipped when playing.';
  }

  @override
  String playlistRemoveUnavailableAction(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Remove $countString';
  }

  @override
  String get playlistEmptyTitle => 'This playlist is empty';

  @override
  String get playlistEmptyMessage =>
      'Add songs from the menu of any song, album or artist (Add to playlist…), or select several songs and add them at once.';

  @override
  String get playlistFavoritesEmptyTitle => 'No favorites yet';

  @override
  String get playlistFavoritesEmptyMessage =>
      'Tap [icon] on a song to add it here.';

  @override
  String get playlistFavoritesEmptyIconLabel => 'favorite';

  @override
  String get playlistNotFoundTitle => 'Playlist not found';

  @override
  String get playlistNotFoundMessage => 'It may have been deleted.';

  @override
  String get playlistSaveFailed => 'Couldn\'t save the playlist';

  @override
  String get playlistMenuGoTo => 'Go to playlist';

  @override
  String get playlistMenuGoToFavorites => 'Go to Favorites';

  @override
  String get playlistMenuAskAi => 'Ask AI about this playlist';

  @override
  String get playlistMenuEdit => 'Edit playlist';

  @override
  String get playlistMenuEditHint => 'Change the name, description and cover.';

  @override
  String get playlistMenuChangeCover => 'Change playlist image';

  @override
  String get playlistMenuDelete => 'Delete playlist';

  @override
  String get playlistMenuDeleteHint => 'Music files stay';

  @override
  String get playlistMenuDuplicate => 'Duplicate playlist';

  @override
  String get playlistMenuExportM3u => 'Export M3U file…';

  @override
  String get playlistMenuExportM3uHint => 'Absolute paths';

  @override
  String get playlistMenuExportM3uRelative => 'Export M3U, relative paths…';

  @override
  String get playlistMenuExportM3uRelativeHint =>
      'Keep the .m3u8 file next to the music folder: copy the whole folder to another device and it still opens.';

  @override
  String get playlistMenuRemoveDuplicates => 'Remove duplicates';

  @override
  String playlistMenuRemoveDuplicatesHint(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString repeated songs',
      one: '1 repeated song',
    );
    return '$_temp0 · keep the first';
  }

  @override
  String get playlistMenuRemoveUnavailable => 'Remove missing songs';

  @override
  String playlistMenuRemoveUnavailableHint(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return '$_temp0 not in your library';
  }

  @override
  String get playlistMenuSaveAs => 'Save as playlist';

  @override
  String get playlistMenuClearFavorites => 'Remove all from Favorites';

  @override
  String playlistMenuClearFavoritesHint(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return '$_temp0 · music files stay';
  }

  @override
  String get playlistMenuMove => 'Move';

  @override
  String get playlistMenuMoveUp => 'Move up';

  @override
  String get playlistMenuMoveDown => 'Move down';

  @override
  String get playlistMenuRemoveEntry => 'Remove from playlist';

  @override
  String get playlistMenuRemoveFavorite => 'Remove from Favorites';

  @override
  String playlistRemovedEntry(String title) {
    return 'Removed “$title”';
  }

  @override
  String playlistRemovedFavorite(String title) {
    return 'Removed “$title” from Favorites';
  }

  @override
  String playlistRemovedDuplicates(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString duplicates',
      one: '1 duplicate',
    );
    return 'Removed $_temp0';
  }

  @override
  String playlistRemovedUnavailable(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString missing songs',
      one: '1 missing song',
    );
    return 'Removed $_temp0';
  }

  @override
  String get playlistClearedFavorites => 'Removed everything from Favorites';

  @override
  String get playlistSaved => 'Playlist saved';

  @override
  String playlistDuplicated(String name) {
    return 'Created “$name”';
  }

  @override
  String playlistFavoritedAll(int added, int skipped) {
    final intl.NumberFormat addedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String addedString = addedNumberFormat.format(added);
    final intl.NumberFormat skippedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String skippedString = skippedNumberFormat.format(skipped);

    String _temp0 = intl.Intl.pluralLogic(
      skipped,
      locale: localeName,
      other: ', skipped $skippedString',
      zero: '',
    );
    return 'Added $addedString to Favorites$_temp0';
  }

  @override
  String get playlistCreateTitle => 'New playlist';

  @override
  String get playlistCreateConfirm => 'Create';

  @override
  String get playlistEditTitle => 'Edit playlist';

  @override
  String get playlistNameLabel => 'Name';

  @override
  String get playlistDescriptionLabel => 'Description';

  @override
  String get playlistDescriptionHint => 'Add a description (optional)';

  @override
  String get playlistNameEmpty => 'Name can\'t be empty';

  @override
  String get playlistNameTooLong => 'Too long';

  @override
  String get playlistDescriptionTooLong => 'Too long';

  @override
  String get playlistCoverChoose => 'Change cover…';

  @override
  String get playlistCoverAuto => 'Automatic cover';

  @override
  String get playlistCoverUsingAuto => 'Using the automatic cover';

  @override
  String get playlistCoverAutoHint =>
      'The automatic cover combines the covers of the first 4 albums in the playlist.';

  @override
  String playlistDeleteTitle(String name) {
    return 'Delete “$name”?';
  }

  @override
  String playlistDeleteBody(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'The playlist has $_temp0. The songs stay in your library.';
  }

  @override
  String get playlistDeleteConfirm => 'Delete';

  @override
  String get playlistClearFavoritesTitle => 'Remove all from Favorites?';

  @override
  String playlistClearFavoritesBody(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs leave',
      one: '1 song leaves',
    );
    return '$_temp0 Favorites. The songs stay in your library.';
  }

  @override
  String get playlistClearFavoritesConfirm => 'Remove all';

  @override
  String get playlistCancel => 'Cancel';

  @override
  String get playlistSave => 'Save';

  @override
  String get playlistClose => 'Close';

  @override
  String get playlistConfirm => 'Confirm';

  @override
  String get playlistPickerTitle => 'Add to playlist';

  @override
  String playlistPickerSubtitle(int songs, String source) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    return '$_temp0 · $source';
  }

  @override
  String playlistPickerFrom(String name) {
    return 'from $name';
  }

  @override
  String playlistPickerSelectedSongs(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString selected songs';
  }

  @override
  String get playlistPickerFavoritesHint => 'Songs already there are skipped.';

  @override
  String get playlistPickerNew => 'New playlist…';

  @override
  String get playlistPickerNewConfirm => 'Add to list';

  @override
  String get playlistPickerNewBadge => 'New';

  @override
  String get playlistPickerNewHint => 'Created when you press Add';

  @override
  String playlistPickerEmpty(String button) {
    return 'No playlists yet. Press “$button” above to create one.';
  }

  @override
  String get playlistPickerHasThis => 'has this song';

  @override
  String playlistPickerHasSome(int have, int total) {
    final intl.NumberFormat haveNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String haveString = haveNumberFormat.format(have);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'has $haveString / $totalString';
  }

  @override
  String get playlistPickerNoneSelected => 'Choose one or more playlists';

  @override
  String playlistPickerSelected(int count) {
    return '$count selected';
  }

  @override
  String get playlistPickerAdd => 'Add';

  @override
  String get playlistAlreadyTitle => 'Already in the playlist';

  @override
  String get playlistAlreadySkip => 'Only add new songs';

  @override
  String get playlistAlreadySkipHint => 'Songs already there stay as they are';

  @override
  String get playlistAlreadyMove => 'Add all, drop the old copies';

  @override
  String get playlistAlreadyMoveHint => 'Songs already there move to the end';

  @override
  String get playlistAlreadyAll => 'Add all';

  @override
  String get playlistAlreadyAllHint => 'Songs already there appear twice';

  @override
  String get playlistAlreadyAppliesToAll =>
      'The choice applies to all of them.';

  @override
  String playlistAddedSummary(
    int songs,
    int playlists,
    int newPlaylists,
    int skipped,
  ) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);
    final intl.NumberFormat skippedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String skippedString = skippedNumberFormat.format(skipped);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other: '$playlists playlists',
      one: '1 playlist',
    );
    String _temp2 = intl.Intl.pluralLogic(
      newPlaylists,
      locale: localeName,
      other: ' ($newPlaylists new)',
      zero: '',
    );
    String _temp3 = intl.Intl.pluralLogic(
      skipped,
      locale: localeName,
      other: ', skipped $skippedString',
      zero: '',
    );
    return 'Added $_temp0 to $_temp1$_temp2$_temp3';
  }

  @override
  String playlistAddedGone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count playlists were',
      one: '1 playlist was',
    );
    return '$_temp0 deleted meanwhile';
  }

  @override
  String get playlistAddFailed => 'Couldn\'t add to the playlist';

  @override
  String get playlistM3uFileTypes => 'Playlist files';

  @override
  String playlistM3uImported(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'Imported $_temp0 into $name';
  }

  @override
  String get playlistM3uReportTitle => 'Playlist imported';

  @override
  String playlistM3uReportSummary(
    int added,
    int total,
    String file,
    String name,
  ) {
    final intl.NumberFormat addedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String addedString = addedNumberFormat.format(added);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Added $addedString / $totalString lines of $file to “$name”.';
  }

  @override
  String playlistM3uReportNotInLibrary(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$countString songs are not in your library yet: they appear after the next library scan.',
      one: '1 song is not in your library yet: it appears after the next library scan.',
    );
    return '$_temp0';
  }

  @override
  String playlistM3uReportUnresolved(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lines are',
      one: '1 line is',
    );
    return '$_temp0 not music files on this device or are outside your music folders (add that folder in Settings › Library):';
  }

  @override
  String playlistM3uReportSkipped(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lines are files',
      one: '1 line is a file',
    );
    return '$_temp0 the library skips when scanning (in a hidden folder, or shorter than 30 seconds while “Skip short songs” is on in Settings › Library):';
  }

  @override
  String playlistM3uReportNoBase(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lines use',
      one: '1 line uses',
    );
    return '$_temp0 relative paths, but the playlist file is not in internal storage, so their starting folder is unknown. Copy the playlist file next to the music folder and import it again:';
  }

  @override
  String get playlistM3uAllOutside =>
      'The songs of this playlist are outside your music folders. Add that folder in Settings › Library, then import again. Nothing was imported.';

  @override
  String playlistM3uReportLine(int line, String text) {
    return 'Line $line: $text';
  }

  @override
  String playlistM3uReportMore(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString more lines',
      one: '1 more line',
    );
    return 'and $_temp0';
  }

  @override
  String get playlistM3uOpenPlaylist => 'Open playlist';

  @override
  String get playlistM3uNothingFound =>
      'No song of this playlist was found on this device. Nothing was imported.';

  @override
  String get playlistM3uTooLarge => 'The file is too large to be a playlist.';

  @override
  String get playlistM3uReadFailed => 'Couldn\'t read the file.';

  @override
  String playlistM3uExported(int count, String file) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'Saved $_temp0 to $file';
  }

  @override
  String playlistM3uReplaceTitle(String file) {
    return 'Replace $file?';
  }

  @override
  String get playlistM3uExportFailed => 'Couldn\'t save the file.';

  @override
  String get playlistDiscardTitle => 'Discard selection?';

  @override
  String get playlistDiscardKeep => 'Keep choosing';

  @override
  String get playlistDiscardConfirm => 'Discard';

  @override
  String get plScreensFavoritesLine => 'Songs you tapped';

  @override
  String get plScreensFavoritesLineSemantics => 'Songs you liked';

  @override
  String plScreensDeleted(String name) {
    return 'Deleted “$name”';
  }

  @override
  String get plScreensDeleteFailed => 'Couldn\'t delete the playlist';

  @override
  String plScreensCharCount(int count, int max) {
    return '$count / $max';
  }

  @override
  String get plScreensCoverFailed => 'Couldn\'t change the cover';

  @override
  String get plScreensDuplicateCopyCover => 'Copy the custom cover too';

  @override
  String get plScreensDuplicateConfirm => 'Duplicate';

  @override
  String get plScreensPlay => 'Play playlist';

  @override
  String get plScreensEditList => 'Edit list';

  @override
  String get plScreensEditDone => 'Done';

  @override
  String plScreensEditBarLead(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return '$_temp0 · Playlist order';
  }

  @override
  String get plScreensUnitPlaylists => 'playlists';

  @override
  String plAddMovedSuffix(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: ', dropped $countString old copies',
      one: ', dropped 1 old copy',
    );
    return '$_temp0';
  }

  @override
  String plAddSkippedSuffix(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: ', skipped $countString',
      one: ', skipped 1',
    );
    return '$_temp0';
  }

  @override
  String plAddAlreadyInOne(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs are',
      one: '1 song is',
    );
    return '$_temp0 already in “$name”.';
  }

  @override
  String plAddAlreadyInMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Some songs are already in $count playlists.',
      one: 'Some songs are already in 1 playlist.',
    );
    return '$_temp0';
  }

  @override
  String plAddDefaultNameNumbered(int count) {
    return 'New playlist $count';
  }

  @override
  String plAddAddedToOne(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'Added $_temp0 to “$name”';
  }

  @override
  String plAddAddedToOneWithLibrary(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Added $countString songs to “$name” and library',
      one: 'Added to “$name” and library',
    );
    return '$_temp0';
  }

  @override
  String plAddNothingNewOne(String name) {
    return 'Every song is already in “$name”';
  }

  @override
  String plAddNothingNewMany(int count) {
    return 'Every song is already in the $count playlists';
  }

  @override
  String get plAddSourceQueue => 'from the queue';

  @override
  String plAddDroppedSuffix(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: ', $countString songs no longer in the library',
      one: ', 1 song no longer in the library',
    );
    return '$_temp0';
  }

  @override
  String get plAddSongsGone => 'These songs are no longer in your library';

  @override
  String get plAddTimedOut => 'This is taking too long. Try again.';

  @override
  String get plAddNotConfirmed =>
      'Couldn\'t confirm the songs were added. Check the playlist.';

  @override
  String m3uImportProgressTitle(String file) {
    return 'Importing $file';
  }

  @override
  String m3uImportProgressLines(int done, int total) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String doneString = doneNumberFormat.format(done);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$doneString / $totalString lines';
  }

  @override
  String get m3uImportFailed => 'Couldn\'t import the file.';

  @override
  String m3uReportTruncated(int max) {
    final intl.NumberFormat maxNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String maxString = maxNumberFormat.format(max);

    return 'The file has more lines than the limit, so only the first $maxString were read.';
  }

  @override
  String m3uExportedSkipped(int count, String file, int skipped) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);
    final intl.NumberFormat skippedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String skippedString = skippedNumberFormat.format(skipped);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      skipped,
      locale: localeName,
      other: '$skippedString skipped (no file on this device)',
      one: '1 skipped (no file on this device)',
    );
    return 'Saved $_temp0 to $file, $_temp1';
  }

  @override
  String get m3uExportFolderUnknown =>
      'Couldn\'t write relative paths: the folder of this file is unknown. Save it in internal storage, or export with absolute paths.';

  @override
  String get m3uExportReplace => 'Replace';

  @override
  String m3uReportNotIndexed(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$countString lines are files that are on this device but not in Android\'s media index, so the library cannot see them',
      one: '1 line is a file that is on this device but not in Android\'s media index, so the library cannot see it',
    );
    return '$_temp0. Go to Settings › Library › Music folders › Add folder, tap “Can\'t see your folder? Rescan”, then import again:';
  }

  @override
  String get m3uImportNotIndexed =>
      'Android\'s media index does not list the music files of this playlist yet, so the library cannot see them. Go to Settings › Library › Music folders › Add folder, tap “Can\'t see your folder? Rescan”, then import again. Nothing was imported.';

  @override
  String get coverDialogTitle => 'Cover';

  @override
  String get coverEditAlbumTooltip => 'Edit album cover';

  @override
  String get coverEditArtistTooltip => 'Set artist image';

  @override
  String get coverAutoTitle => 'Automatic';

  @override
  String get coverAutoSubtitleAlbum => 'Cover in the music file';

  @override
  String get coverAutoSubtitleArtist => 'First album cover';

  @override
  String get coverAutoSubtitlePlaylist => 'Made from the first 4 album covers';

  @override
  String get coverCurrentTitle => 'Current image';

  @override
  String get coverCurrentSubtitle => 'Chosen earlier';

  @override
  String get coverGroupArtistAlbums => 'Covers of the artist\'s albums';

  @override
  String get coverGroupPlaylistAlbums => 'Album covers in the playlist';

  @override
  String coverMoreAlbums(int count) {
    return 'Show $count more albums';
  }

  @override
  String get coverAlbumSubtitle => 'Album cover';

  @override
  String coverAlbumSubtitleYear(int year) {
    return 'Album cover · $year';
  }

  @override
  String get coverPick => 'Choose image from device…';

  @override
  String get coverPickedReading => 'Reading image…';

  @override
  String coverPickedSubtitle(int width, int height) {
    return 'From device · $width × $height';
  }

  @override
  String get coverPickedGeneratedName => 'Image from device';

  @override
  String get coverPanHint =>
      'Drag the image to choose the visible part (the image is cropped square)';

  @override
  String coverSmallImage(int width, int height) {
    return 'Small image ($width × $height px): it may look blurry in Now Playing and on the detail page. You can still save it.';
  }

  @override
  String get coverHintResetAlbum =>
      'Save: drops your image and uses the cover in the music file again';

  @override
  String get coverHintResetArtist =>
      'Save: drops your image and uses the automatic image again';

  @override
  String get coverHintResetPlaylist =>
      'Save: drops your image and uses the automatic cover again';

  @override
  String get coverHintCopied =>
      'The image is copied into Hilody\'s data; the original file and tags are unchanged';

  @override
  String get coverScopeAlbum => 'Applies to the album everywhere';

  @override
  String get coverScopeArtist => 'The artist\'s image everywhere';

  @override
  String get coverScopePlaylist => 'This playlist only';

  @override
  String get coverScopeForm =>
      'Saved with the other changes when you tap Save in Edit playlist';

  @override
  String get coverCancel => 'Cancel';

  @override
  String get coverSave => 'Save';

  @override
  String get coverChoose => 'Choose';

  @override
  String get coverDropHere => 'Drop the image here';

  @override
  String get coverChanged => 'Cover changed';

  @override
  String get coverResetDone => 'Automatic cover restored';

  @override
  String get coverUndo => 'Undo';

  @override
  String get coverUndoFailed => 'Couldn\'t undo';

  @override
  String get coverErrorFormat =>
      'This image can\'t be used (only JPEG, PNG and WebP are supported)';

  @override
  String get coverErrorRead =>
      'Couldn\'t read the image file. Try again later.';

  @override
  String get coverLinuxDialogLabel => 'Images';

  @override
  String get tagEditTitle => 'Edit song info';

  @override
  String get tagEditTitleAlbum => 'Edit album info';

  @override
  String tagEditTitleMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Edit $count songs',
      one: 'Edit 1 song',
    );
    return '$_temp0';
  }

  @override
  String tagEditSubtitleMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs selected',
      one: '1 song selected',
    );
    return '$_temp0';
  }

  @override
  String tagEditSubtitleAlbum(Object album, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$album · $_temp0';
  }

  @override
  String tagEditSongs(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String get tagEditSave => 'Save';

  @override
  String get tagEditSaving => 'Saving';

  @override
  String get tagEditSavingStatus => 'Saving…';

  @override
  String get tagEditSaveShortcut => 'Save (Ctrl+S)';

  @override
  String get tagEditCancel => 'Cancel';

  @override
  String get tagEditBack => 'Back';

  @override
  String get tagEditNothing => 'No song left to edit.';

  @override
  String get tagEditLoadFailed => 'Could not open the editor.';

  @override
  String tagEditSkipped(int count, Object reasons) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Skipped $count songs',
      one: 'Skipped 1 song',
    );
    return '$_temp0: $reasons';
  }

  @override
  String tagEditSkipMissing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs with a missing file',
      one: '1 song with a missing file',
    );
    return '$_temp0';
  }

  @override
  String tagEditSkipOutside(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs not in the Library',
      one: '1 song not in the Library',
    );
    return '$_temp0';
  }

  @override
  String tagEditSkipGone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs no longer in the library',
      one: '1 song no longer in the library',
    );
    return '$_temp0';
  }

  @override
  String tagEditSkipUnreadable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs with unreadable edits',
      one: '1 song with unreadable edits',
    );
    return '$_temp0';
  }

  @override
  String get tagEditGroupSong => 'Song';

  @override
  String get tagEditGroupAlbum => 'Album';

  @override
  String get tagEditGroupClass => 'Classification';

  @override
  String get tagEditGroupFile => 'File';

  @override
  String get tagEditGroupSource => 'Source';

  @override
  String tagEditGroupSongs(Object count) {
    return 'Songs ($count)';
  }

  @override
  String get tagEditFieldTitle => 'Title';

  @override
  String get tagEditFieldArtist => 'Artist';

  @override
  String get tagEditFieldComposer => 'Composer';

  @override
  String get tagEditFieldAlbum => 'Album';

  @override
  String get tagEditFieldAlbumArtist => 'Album artist';

  @override
  String get tagEditFieldYear => 'Year';

  @override
  String get tagEditFieldTrack => 'Track';

  @override
  String get tagEditFieldDisc => 'Disc';

  @override
  String get tagEditFieldTrackTotal => 'Total tracks';

  @override
  String get tagEditFieldDiscTotal => 'Total discs';

  @override
  String get tagEditTotal => 'Total';

  @override
  String get tagEditFieldGenre => 'Genre';

  @override
  String get tagEditFieldLanguage => 'Language';

  @override
  String get tagEditFieldComment => 'Comment';

  @override
  String get tagEditFieldDescription => 'Description';

  @override
  String get tagEditMultiple => 'Multiple values';

  @override
  String get tagEditChanged => '(changed)';

  @override
  String get tagEditUndoSource => 'Restore the original value';

  @override
  String get tagEditUndoKeep => 'Keep the edited value';

  @override
  String get tagEditUndoEach => 'Keep each song\'s own value';

  @override
  String get tagEditUndo => 'Restore the previous value';

  @override
  String tagEditWriteTo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Writes to $count songs',
      one: 'Writes to 1 song',
    );
    return '$_temp0';
  }

  @override
  String tagEditClearIn(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Clears it in $count songs',
      one: 'Clears it in 1 song',
    );
    return '$_temp0';
  }

  @override
  String get tagEditKeepEach => 'Each song keeps its own value';

  @override
  String get tagEditTitleHint => 'Leave empty: Hilody shows the file name';

  @override
  String get tagEditAlbumArtistHint =>
      'Leave empty: the album goes under the song\'s artist';

  @override
  String tagEditOriginFile(Object value) {
    return 'In the file: $value';
  }

  @override
  String tagEditOriginCloud(Object source, Object value) {
    return 'On $source: $value';
  }

  @override
  String tagEditOriginPlugin(Object source, Object value) {
    return 'From $source: $value';
  }

  @override
  String tagEditOriginMixed(Object value) {
    return 'Original: $value';
  }

  @override
  String get tagEditOriginMany => 'multiple values';

  @override
  String get tagEditOriginEmpty => '(empty)';

  @override
  String get tagEditErrorDate => 'Enter a year (2017) or a date (2017-05-12)';

  @override
  String get tagEditErrorNumber => 'Numbers from 1 to 999 only';

  @override
  String tagEditErrorOverTrack(Object total) {
    return 'Track number is above the total ($total)';
  }

  @override
  String tagEditErrorOverDisc(Object total) {
    return 'Disc number is above the total ($total)';
  }

  @override
  String get tagEditErrorTooLong => 'The description is too long';

  @override
  String tagEditSplitArtists(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Shows as $count artists',
      one: 'Shows as 1 artist',
    );
    return '$_temp0';
  }

  @override
  String tagEditSplitAlbumArtists(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Shows as $count album artists',
      one: 'Shows as 1 album artist',
    );
    return '$_temp0';
  }

  @override
  String tagEditSplitComposers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Shows as $count composers',
      one: 'Shows as 1 composer',
    );
    return '$_temp0';
  }

  @override
  String tagEditSplitGenres(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Shows as $count genres',
      one: 'Shows as 1 genre',
    );
    return '$_temp0';
  }

  @override
  String get tagEditSeparators => 'Separators';

  @override
  String tagEditSplitNote(String marks) {
    String _temp0 = intl.Intl.selectLogic(marks, {
      'comma':
          '“,” does not split names. Add separators in Settings if needed.',
      'amp': '“&” does not split names (group names like “Simon & Garfunkel” stay whole). Add separators in Settings if needed.',
      'other': '“,” and “&” do not split names (group names like “Simon & Garfunkel” stay whole). Add separators in Settings if needed.',
    });
    return '$_temp0';
  }

  @override
  String get tagEditInLibraryArtist => 'Artists in the library';

  @override
  String get tagEditInLibraryAlbumArtist => 'Album artists in the library';

  @override
  String get tagEditInLibraryComposer => 'Composers in the library';

  @override
  String get tagEditInLibraryAlbum => 'Albums in the library';

  @override
  String get tagEditInLibraryGenre => 'Genres in the library';

  @override
  String get tagEditTopArtist => 'Artists with the most songs';

  @override
  String get tagEditTopAlbumArtist => 'Album artists with the most songs';

  @override
  String get tagEditTopComposer => 'Composers with the most songs';

  @override
  String get tagEditTopAlbum => 'Albums with the most songs';

  @override
  String get tagEditTopGenre => 'Genres with the most songs';

  @override
  String get tagEditLangUnset => 'Not set';

  @override
  String tagEditLangGuess(Object language) {
    return 'Hilody guesses: $language';
  }

  @override
  String get tagEditLangUnsetSub =>
      'Hilody detects it from the title and lyrics';

  @override
  String tagEditLangUnsetGuessSub(Object language) {
    return 'Hilody detects it (now guessing: $language)';
  }

  @override
  String get tagEditLangNone => 'Instrumental';

  @override
  String get tagEditLangNoneSub => 'zxx · instrumental, no more guessing';

  @override
  String get tagEditLangKeep => 'Keep each song\'s own language';

  @override
  String tagEditNoteMany(Object count) {
    return 'Saved in Hilody for $count songs. “Multiple values” fields keep each song\'s own value; only the fields you edit are saved.';
  }

  @override
  String tagEditNoteAlbum(Object count) {
    return 'Saved in Hilody for all $count songs of the album. “Multiple values” fields keep each song\'s own value; only the fields you edit are saved.';
  }

  @override
  String tagEditNoteUnread(Object source) {
    return 'Waiting to read the info from $source';
  }

  @override
  String get tagEditNoteUnreadBody =>
      'The title comes from the file name. You can still edit; your fields stay when Hilody has read it.';

  @override
  String get tagEditNoCover => 'No cover yet';

  @override
  String get tagEditFootFiles =>
      'Saved in Hilody. Music files are not changed.';

  @override
  String tagEditFootPlugin(Object source) {
    return 'Saved in Hilody. The song on $source is not changed.';
  }

  @override
  String get tagEditStatusClean => 'No changes yet';

  @override
  String tagEditStatusDirty(Object count) {
    return '$count changed · saved in Hilody · Ctrl+S';
  }

  @override
  String tagEditStatusDirtyMany(Object count, Object songs) {
    return '$count changed · saved for $songs songs · Ctrl+S';
  }

  @override
  String tagEditStatusErrors(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Fix $count fields with errors first',
      one: 'Fix 1 field with errors first',
    );
    return '$_temp0';
  }

  @override
  String get tagEditDiscardTitle => 'Discard changes?';

  @override
  String tagEditDiscardBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'You changed $count fields. These changes are not saved.',
      one: 'You changed 1 field. This change is not saved.',
    );
    return '$_temp0';
  }

  @override
  String get tagEditDiscardKeep => 'Keep editing';

  @override
  String get tagEditDiscardConfirm => 'Discard';

  @override
  String get tagEditFailedTitle => 'Could not save';

  @override
  String get tagEditFailedBody =>
      'Hilody hit an error while saving, so nothing changed. Your edits are still here.';

  @override
  String tagEditFailedBodyMany(Object count) {
    return 'Hilody hit an error while saving, so none of the $count songs changed. Your edits are still here.';
  }

  @override
  String get tagEditClose => 'Close';

  @override
  String get tagEditRetry => 'Try again';

  @override
  String get tagEditSaved => 'Song info saved';

  @override
  String tagEditSavedMany(Object count) {
    return 'Info of $count songs saved';
  }

  @override
  String tagEditMerged(Object album, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '($count songs)',
      one: '(1 song)',
    );
    return 'Saved · The song joined the existing album “$album” $_temp0';
  }

  @override
  String tagEditMergedMany(Object songs, Object album, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '($count songs)',
      one: '(1 song)',
    );
    return 'Saved · $songs songs joined the existing album “$album” $_temp0';
  }

  @override
  String tagEditCoverMoved(Object message) {
    return '$message · The custom album cover moved to the new name';
  }

  @override
  String tagEditCoverKept(Object message) {
    return '$message · The album split in 2; the custom cover stays on the old name';
  }

  @override
  String get tagEditSavedNone => 'No song was saved';

  @override
  String tagEditUnchanged(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs were already like that',
      one: '1 song was already like that',
    );
    return '$_temp0';
  }

  @override
  String tagEditMergedPart(int songs, Object album, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songs songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '($count songs)',
      one: '(1 song)',
    );
    return '$_temp0 joined the existing album “$album” $_temp1';
  }

  @override
  String tagEditMergedTotal(int songs, int albums) {
    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songs songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      albums,
      locale: localeName,
      other: '$albums existing albums',
      one: '1 existing album',
    );
    return '$_temp0 joined $_temp1';
  }

  @override
  String get tagEditAlbumPickTitle => 'Choose an album';

  @override
  String tagEditAlbumPickBody(Object count, Object album) {
    return 'The library has $count albums named “$album”. Choose the one to join.';
  }

  @override
  String tagEditAlbumPickBodyMany(Object count, Object album, Object songs) {
    return 'The library has $count albums named “$album”. Choose the one for the $songs songs.';
  }

  @override
  String get tagEditAlbumOwn => 'Another album of the same name';

  @override
  String get tagEditAlbumOwnSub => 'The song becomes its own album';

  @override
  String tagEditAlbumOwnSubMany(Object count) {
    return 'The $count songs become their own album';
  }

  @override
  String get tagEditRowPlugin => 'Plugin';

  @override
  String get tagEditRowSongCode => 'Song ID';

  @override
  String get tagEditRowSource => 'Source';

  @override
  String get tagEditRowPath => 'Path';

  @override
  String get tagEditRowFormat => 'Format';

  @override
  String get tagEditRowBitrate => 'Bitrate';

  @override
  String get tagEditRowSampleRate => 'Sample rate';

  @override
  String get tagEditRowBitDepth => 'Bit depth';

  @override
  String get tagEditRowSize => 'Size';

  @override
  String get tagEditRowFile => 'File';

  @override
  String get tagEditUnknown => 'Unknown';

  @override
  String get tagEditCopyPath => 'Copy path';

  @override
  String get tagEditCopied => 'Path copied';

  @override
  String get tagEditLookupButton => 'Find info';

  @override
  String get tagEditLookupTitle => 'Find song info';

  @override
  String get tagEditLookupRetry => 'Try again';

  @override
  String get tagEditLookupClose => 'Close';

  @override
  String get tagEditLookupNeedTitle => 'Enter a title to search.';

  @override
  String get tagEditLookupOther => 'Other results';

  @override
  String get tagEditLookupNone =>
      'This song was not found. Edit the title or artist and search again.';

  @override
  String tagEditLookupRemoved(String source) {
    return 'The $source plugin was removed.';
  }

  @override
  String get tagEditLookupSearching => 'Searching…';

  @override
  String get tagEditLookupOtherVersion => 'May be another version';

  @override
  String get tagEditLookupMore => 'More results';

  @override
  String tagEditLookupTrack(String number) {
    return 'track $number';
  }

  @override
  String get tagEditLookupOffline => 'No network connection.';

  @override
  String get tagEditLookupBusyShort => 'Busy';

  @override
  String get tagEditLookupFailedShort => 'Could not search';

  @override
  String tagEditLookupFilled(String source) {
    return 'Filled in from $source, not saved yet';
  }

  @override
  String tagEditLookupFilledCleared(String source, String fields) {
    return 'Filled in from $source, not saved yet, cleared $fields';
  }

  @override
  String get tagEditLookupSame => 'The info is already the same';

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsNativeVersions => 'Native libraries';

  @override
  String get settingsSaveFailed =>
      'Couldn\'t save settings. Changes last until the app closes.';

  @override
  String get settingsRootAppearance => 'Appearance';

  @override
  String get settingsRootAppearanceDesc =>
      'Theme, language, colors, text, seek bar, lyrics style, tabs';

  @override
  String get settingsRootLibrary => 'Library';

  @override
  String get settingsRootLibraryDesc => 'Music folders, scan, artist split';

  @override
  String get settingsRootLibraryMissingPermission =>
      ' · music permission missing';

  @override
  String get settingsRootPlayback => 'Playback';

  @override
  String get settingsRootPlaybackDesc =>
      'Gapless, sound, ReplayGain, listening history';

  @override
  String get settingsRootLyrics => 'Lyrics';

  @override
  String get settingsRootLyricsDesc =>
      'Transliteration, search and save, sources, translation';

  @override
  String get settingsRootPlugins => 'Plugins';

  @override
  String get settingsRootPluginsDesc =>
      'Installed plugins, plugin store, updates';

  @override
  String get settingsRootAi => 'AI chat';

  @override
  String get settingsRootAiDesc =>
      'AI services, permissions, tools, skills, prompts, history';

  @override
  String get settingsRootIntegrations => 'Integrations';

  @override
  String get settingsRootIntegrationsDescDesktop =>
      'MCP server, web server on the local network';

  @override
  String get settingsRootIntegrationsDescMobile =>
      'Web server on the local network';

  @override
  String get settingsRootData => 'Data and storage';

  @override
  String get settingsRootDataDesc => 'Cache, backup';

  @override
  String get settingsRootAdvanced => 'Advanced';

  @override
  String get settingsRootAdvancedDesc => 'Logs, privacy, reset';

  @override
  String get settingsRootPro => 'Hilody Pro';

  @override
  String get settingsRootProFreeDesc =>
      'One-time purchase · sync, many sources, advanced stats…';

  @override
  String get settingsRootProActive => 'Activated · thank you';

  @override
  String get settingsRootAboutDesc => 'License, native libraries';

  @override
  String get settingsAppearanceColorMotionTitle => 'Color and motion';

  @override
  String get settingsAppearanceColor => 'Color';

  @override
  String get settingsAppearanceColorDesc =>
      'Color of buttons, selected items and the Now Playing background.';

  @override
  String get settingsAppearanceColorSourceGroup => 'Color source';

  @override
  String get settingsAppearanceColorImage => 'From an image';

  @override
  String get settingsAppearanceColorCustom => 'Custom';

  @override
  String get settingsAppearanceColorImageGroup => 'Take the color from';

  @override
  String get settingsAppearanceColorCover => 'Cover art';

  @override
  String get settingsAppearanceColorWallpaper => 'Device wallpaper';

  @override
  String get settingsAppearanceColorFromCover => 'From cover art';

  @override
  String get settingsAppearanceColorFromWallpaper => 'From device wallpaper';

  @override
  String get settingsAppearanceColorNoTrack =>
      'Nothing playing · default color';

  @override
  String get settingsAppearanceColorWallpaperAndroid => 'Material You color';

  @override
  String get settingsAppearanceColorWallpaperAccent => 'System accent color';

  @override
  String get settingsAppearanceColorWallpaperNeedsAndroid12 =>
      'Needs Android 12 or later';

  @override
  String get settingsAppearanceColorWallpaperUnsupported =>
      'The system gives no color';

  @override
  String get settingsAppearanceColorImageNote =>
      'Hilody\'s default color is used when nothing plays or the image gives no color.';

  @override
  String get settingsAppearanceColorLight => 'Light';

  @override
  String get settingsAppearanceColorDark => 'Dark';

  @override
  String get settingsAppearanceColorFollowsLight => 'Follows Light';

  @override
  String get settingsAppearanceColorSeparateDark =>
      'Separate color for the dark theme';

  @override
  String get settingsAppearanceColorToneNote =>
      'Your color is made darker or lighter by the theme so it stays easy to read.';

  @override
  String get settingsAppearanceColorDialogLight => 'Color · Light';

  @override
  String get settingsAppearanceColorDialogDark => 'Color · Dark';

  @override
  String get settingsAppearancePureBlack => 'Pure black';

  @override
  String get settingsAppearanceMotion => 'Animations';

  @override
  String get settingsAppearanceTextTitle => 'Text';

  @override
  String get settingsAppearanceFont => 'Font';

  @override
  String get settingsAppearanceTextSize => 'Text size';

  @override
  String get settingsAppearanceDisplayTitle => 'Display';

  @override
  String get settingsCoverHint =>
      'Only the phone\'s Now Playing changes. The mini player, lists and notifications keep the square cover. A song without art keeps the kind, with the default picture.';

  @override
  String get settingsCoverSquare => 'Square';

  @override
  String get settingsCoverSquareDesc => 'Rounded picture in the middle';

  @override
  String get settingsCoverBleed => 'Full bleed';

  @override
  String get settingsCoverBleedDesc =>
      'To the screen edges, fading into the page';

  @override
  String get settingsCoverArc => 'Arc';

  @override
  String get settingsCoverArcDesc =>
      'Round lower edge with the seek bar along it';

  @override
  String get settingsCoverDisc => 'Record';

  @override
  String get settingsCoverDiscDesc =>
      'Album cover with a turning record behind it';

  @override
  String get settingsCoverTurntable => 'Turntable';

  @override
  String get settingsCoverTurntableDesc =>
      'Large record on top, the tonearm seeks';

  @override
  String get settingsAppearanceSeekBar => 'Seek bar';

  @override
  String get settingsSmallPlayer => 'Mini player';

  @override
  String get settingsSmallPlayerKind => 'Style';

  @override
  String get settingsSmallPlayerCard => 'Card';

  @override
  String get settingsSmallPlayerBubble => 'Bubble';

  @override
  String get settingsSmallPlayerGestures => 'Gestures';

  @override
  String get settingsSmallPlayerHint =>
      'Hold the cover: change the number of buttons, then switch to the card. Hold the card\'s cover to go back to the bubble.\n\nTap the cover: open Now Playing.\n\nDrag: put it anywhere; let go and it goes to the nearest edge.\n\nPush into the edge: hides at once. Tap to bring it back.\n\n✕: stop playing and clear the queue.';

  @override
  String get settingsSmallPlayerButtons => 'Buttons';

  @override
  String get settingsSmallPlayerButtonsNone => 'Play, close';

  @override
  String get settingsSmallPlayerButtonsNext => 'Play, next, close';

  @override
  String get settingsSmallPlayerButtonsBoth => 'Previous, play, next, close';

  @override
  String get settingsSmallPlayerHideAfter => 'Tuck away after';

  @override
  String settingsSmallPlayerSeconds(int count) {
    return '$count seconds';
  }

  @override
  String get settingsSmallPlayerNever => 'Never';

  @override
  String get settingsSmallPlayerFade => 'Fade when tucked';

  @override
  String get settingsSmallPlayerTurn => 'Turn the cover while playing';

  @override
  String get settingsSmallPlayerTurnTucked => 'Also while tucked';

  @override
  String get settingsSmallPlayerTurnTuckedDesc => 'Uses more battery';

  @override
  String get settingsNowPlaying => 'Now Playing';

  @override
  String get settingsNowPlayingCover => 'Cover';

  @override
  String get settingsNowPlayingLyrics => 'Lyrics';

  @override
  String settingsNowPlayingValue(String cover, String lyrics) {
    return 'Cover: $cover · Lyrics: $lyrics';
  }

  @override
  String settingsStripPosition(String name, int index, int count) {
    return '$name, $index of $count';
  }

  @override
  String get settingsStripBack => 'Scroll left';

  @override
  String get settingsStripForward => 'Scroll right';

  @override
  String get settingsSeekBarAllTitle => 'All seek bar styles';

  @override
  String get settingsAppearanceWindowFrame => 'System window frame';

  @override
  String get settingsSeekBarStyleBars => 'Bars';

  @override
  String get settingsSeekBarStyleDots => 'Dots';

  @override
  String get settingsSeekBarStyleLine => 'Line';

  @override
  String get settingsSeekBarStyleMirror => 'Mirror';

  @override
  String get settingsSeekBarStyleSquiggle => 'Squiggle';

  @override
  String get settingsSeekBarStyleStrands => 'Strands';

  @override
  String get settingsSeekBarFlat => 'Flat bar';

  @override
  String get settingsSeekBarStyleBarsCaption =>
      'Default, compact and easy to read';

  @override
  String get settingsSeekBarStyleDotsCaption =>
      'A column of dots like an LED meter';

  @override
  String get settingsSeekBarStyleLineCaption =>
      'A soft outline rising from a baseline';

  @override
  String get settingsSeekBarStyleMirrorCaption =>
      'Wave on top, a faint reflection below';

  @override
  String get settingsSeekBarStyleSquiggleCaption =>
      'A wavy line that drifts while playing, flat when paused';

  @override
  String get settingsSeekBarStyleStrandsCaption =>
      'Interwoven sine strands that follow the music or drift';

  @override
  String get settingsSeekBarFlatCaption => 'Every track, no waveform needed';

  @override
  String get settingsSeekBarPreviewHint =>
      'Tap or drag to try seeking · drag up to cancel';

  @override
  String get settingsSeekBarStylesTitle => 'Seek bar style';

  @override
  String get settingsSeekBarStylesHint =>
      'Used in Now Playing and the lyrics screen. The mini player and the player bar keep the flat bar.\n\nTap a style to use it at once. Long-press a style to use it and open its Customise.';

  @override
  String get settingsSeekBarFallbackMark => 'Fallback style';

  @override
  String settingsSeekBarCardSelectedHint(String style) {
    return '$style, in use. Tap to customise';
  }

  @override
  String get settingsSeekBarFallbackRowTitle => 'While a track has no waveform';

  @override
  String settingsSeekBarFallbackRowValue(String style) {
    return 'Use ★ $style';
  }

  @override
  String get settingsSeekBarFallbackPickerTitle => 'Fallback style ★';

  @override
  String get settingsSeekBarFallbackNoWave => 'No waveform needed';

  @override
  String get settingsSeekBarCustomiseClose => 'Close';

  @override
  String get settingsSeekBarDescBars =>
      'Vertical bars drawn from the track\'s waveform.';

  @override
  String get settingsSeekBarDescDots =>
      'Columns of dots drawn from the track\'s waveform.';

  @override
  String get settingsSeekBarDescLine =>
      'A soft outline drawn from the track\'s waveform.';

  @override
  String get settingsSeekBarDescMirror =>
      'Bars standing on a baseline, with a reflection below.';

  @override
  String get settingsSeekBarDescSquiggle =>
      'A wavy line that follows the track, no waveform needed.';

  @override
  String get settingsSeekBarDescStrands =>
      'Interwoven sine strands shaped by the track\'s loudness; drifts when no waveform is available.';

  @override
  String get settingsSeekBarDescFlat =>
      'The familiar straight bar, no waveform needed.';

  @override
  String settingsSeekBarResetTooltip(String style) {
    return 'Reset $style to default';
  }

  @override
  String settingsSeekBarResetDone(String style) {
    return '$style set to default.';
  }

  @override
  String get settingsSeekBarRowStroke => 'Stroke';

  @override
  String get settingsSeekBarOptSolid => 'Solid';

  @override
  String get settingsSeekBarOptDots => 'Dots';

  @override
  String get settingsSeekBarOptDashes => 'Dashes';

  @override
  String get settingsSeekBarTune => 'Customise';

  @override
  String settingsSeekBarTuneFor(String style) {
    return 'Customise $style';
  }

  @override
  String get settingsSeekBarNoticeReduceMotion =>
      'Reduce motion is on: effects and moving thumbs stand still, the bar still follows the track.';

  @override
  String settingsSeekBarNoticeNoWave(String fallback, String style) {
    return 'This track has no waveform yet, so the fallback style ★ $fallback is shown. $style will show on a track with a waveform.';
  }

  @override
  String settingsSeekBarNoticeSampleWave(String style) {
    return 'Drawn over a sample waveform. This track has none yet, so playing it shows ★ $style.';
  }

  @override
  String get settingsSeekBarColourTitle => 'Color';

  @override
  String get settingsSeekBarColourHint =>
      'Shared by every style, except skins that keep their own colors.';

  @override
  String get settingsSeekBarColourReset => 'Reset color: App color · One color';

  @override
  String get settingsSeekBarColourResetDone => 'Color reset.';

  @override
  String get settingsSeekBarColourUndo => 'Undo';

  @override
  String get settingsSeekBarFillTitle => 'Fill style';

  @override
  String get settingsSeekBarFillSolid => 'One color';

  @override
  String get settingsSeekBarFillGradient => 'Gradient';

  @override
  String get settingsSeekBarFillHeight => 'By height';

  @override
  String get settingsSeekBarFillHeightDesc =>
      'Low bars take the low color, tall bars the high color.';

  @override
  String get settingsSeekBarFillHeightStrands =>
      'Strands blend from Low to High across strands.';

  @override
  String settingsSeekBarFillHeightFlat(String style) {
    return '$style has no height, so it is filled like Gradient.';
  }

  @override
  String get settingsSeekBarBoxColour => 'Color';

  @override
  String get settingsSeekBarBoxStart => 'Start';

  @override
  String get settingsSeekBarBoxEnd => 'End';

  @override
  String get settingsSeekBarBoxLow => 'Low';

  @override
  String get settingsSeekBarBoxHigh => 'High';

  @override
  String get settingsSeekBarDialogColour => 'Color';

  @override
  String get settingsSeekBarDialogStart => 'Start color';

  @override
  String get settingsSeekBarDialogEnd => 'End color';

  @override
  String get settingsSeekBarDialogLow => 'Low color';

  @override
  String get settingsSeekBarDialogHigh => 'High color';

  @override
  String get settingsSeekBarColourFromApp => 'App color · From cover art';

  @override
  String get settingsSeekBarColourFromAppWallpaper =>
      'App color · From device wallpaper';

  @override
  String get settingsSeekBarColourFromAppCustom => 'App color · Custom';

  @override
  String get settingsSeekBarColourNoteLighter =>
      'Your color is made lighter to read clearly on a dark background.';

  @override
  String get settingsSeekBarColourNoteDarker =>
      'Your color is made darker to read clearly on a light background.';

  @override
  String get settingsSeekBarColourNoteTheme =>
      'Your color is made darker or lighter by the theme so it stays easy to read.';

  @override
  String get settingsColourPickerSuggestions => 'Suggestions';

  @override
  String get settingsColourPickerApp => 'App color';

  @override
  String get settingsColourPickerCover => 'Cover';

  @override
  String get settingsColourPickerWallpaper => 'Wallpaper';

  @override
  String get settingsColourPickerWheel => 'Hue and shade';

  @override
  String get settingsColourPickerCode => 'Color code';

  @override
  String get settingsColourPickerCodeIncomplete =>
      'The code is not 6 characters yet: the color is unchanged.';

  @override
  String get settingsColourPickerCancel => 'Cancel';

  @override
  String get settingsColourPickerChoose => 'Choose';

  @override
  String get settingsSeekBarDriftNote =>
      'A track with no waveform drifts steadily.';

  @override
  String get settingsSeekBarRowDensity => 'Density';

  @override
  String get settingsSeekBarRowRest => 'Unplayed part';

  @override
  String get settingsSeekBarRowFeedback => 'Seek feedback';

  @override
  String get settingsSeekBarRowAmplitude => 'Wave height';

  @override
  String get settingsSeekBarRowStrandCount => 'Strands';

  @override
  String get settingsSeekBarOptStrandsTwo => '2';

  @override
  String get settingsSeekBarOptStrandsThree => '3';

  @override
  String get settingsSeekBarOptStrandsFour => '4';

  @override
  String get settingsSeekBarRowWavelength => 'Wave length';

  @override
  String get settingsSeekBarRowMotion => 'Motion';

  @override
  String get settingsSeekBarRowThumb => 'Thumb';

  @override
  String get settingsSeekBarRowThickness => 'Thickness';

  @override
  String get settingsSeekBarRowEffect => 'Effect while playing';

  @override
  String get settingsSeekBarOptLoose => 'Loose';

  @override
  String get settingsSeekBarOptMid => 'Medium';

  @override
  String get settingsSeekBarOptThick => 'Thick';

  @override
  String get settingsSeekBarOptDense => 'Dense';

  @override
  String get settingsSeekBarOptLow => 'Low';

  @override
  String get settingsSeekBarOptHigh => 'High';

  @override
  String get settingsSeekBarOptShort => 'Short';

  @override
  String get settingsSeekBarOptLong => 'Long';

  @override
  String get settingsSeekBarOptThin => 'Thin';

  @override
  String get settingsSeekBarOptDim => 'Faded';

  @override
  String get settingsSeekBarOptOutline => 'Outline';

  @override
  String get settingsSeekBarOptHidden => 'Hidden';

  @override
  String get settingsSeekBarOptJelly => 'Jelly';

  @override
  String get settingsSeekBarOptLens => 'Magnify';

  @override
  String get settingsSeekBarOptOff => 'Off';

  @override
  String get settingsSeekBarOptDrift => 'Drift';

  @override
  String get settingsSeekBarOptMusic => 'Follow music';

  @override
  String get settingsSeekBarOptStill => 'Still';

  @override
  String get settingsSeekBarOptThumbBar => 'Bar';

  @override
  String get settingsSeekBarOptThumbDot => 'Dot';

  @override
  String get settingsSeekBarOptThumbNone => 'None';

  @override
  String get settingsSeekBarOptShine => 'Shine';

  @override
  String get settingsSeekBarOptComet => 'Comet';

  @override
  String get settingsSeekBarOptSparks => 'Sparks';

  @override
  String get settingsAboutEditionFree => 'Free edition';

  @override
  String get settingsAboutEditionPro => 'Hilody Pro';

  @override
  String get settingsAboutLicenses => 'Open source licenses';

  @override
  String settingsPercent(int percent) {
    return '$percent %';
  }

  @override
  String get settingsAboutLicense => 'License';

  @override
  String get settingsPlaybackBlockPlay => 'Playback';

  @override
  String get settingsPlaybackBlockSound => 'Sound';

  @override
  String get settingsPlaybackBlockHistory => 'Listening history';

  @override
  String get settingsPlaybackGapless => 'Gapless playback';

  @override
  String get settingsPlaybackGaplessDesc => 'Applies from the next track';

  @override
  String get settingsPlaybackFadeIn => 'Fade in when playing';

  @override
  String get settingsPlaybackFadeOut => 'Fade out when pausing';

  @override
  String settingsPlaybackFadeMs(int ms) {
    return '$ms ms';
  }

  @override
  String get settingsPlaybackFadeSecond => '1 second';

  @override
  String get settingsPlaybackPauseAtSilence => 'Pause when volume reaches 0';

  @override
  String get settingsPlaybackPauseAtSilenceDesc => 'Also when muted.';

  @override
  String get settingsPlaybackResumeAfterSilence =>
      'Resume when volume increases';

  @override
  String get settingsPlaybackResumeAfterSilenceNever => 'Never';

  @override
  String get settingsPlaybackResumeAfterSilenceAlways => 'Always';

  @override
  String settingsPlaybackResumeAfterSilenceMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String get settingsPlaybackResumeAfterSilenceHour => '1 hour';

  @override
  String get settingsPlaybackCrossfade => 'Crossfade';

  @override
  String get settingsPlaybackCrossfadeDesc =>
      'Crossfade: the old track fades out while the new one fades in.';

  @override
  String get settingsPlaybackOutputDevice => 'Output device';

  @override
  String get settingsPlaybackReplayGain => 'ReplayGain';

  @override
  String get settingsPlaybackPreamp => 'Preamp';

  @override
  String get settingsPlaybackClipping => 'Prevent clipping';

  @override
  String get settingsPlaybackClippingDesc =>
      'Lowers the level when the preamp would distort the sound.';

  @override
  String get settingsPlaybackReplayGainCaption =>
      'Evens out the volume between tracks using the ReplayGain tags of the file.';

  @override
  String get settingsPlaybackReplayGainTrack => 'By track';

  @override
  String get settingsPlaybackReplayGainTrackDesc => 'Every track equally loud';

  @override
  String get settingsPlaybackReplayGainAlbum => 'By album';

  @override
  String get settingsPlaybackReplayGainAlbumDesc =>
      'Keeps the loud and quiet parts between the tracks of an album';

  @override
  String get settingsPlaybackReplayGainAuto => 'Automatic';

  @override
  String get settingsPlaybackReplayGainAutoDesc =>
      'By album when tracks of one album play in a row, otherwise by track';

  @override
  String get settingsPlaybackPreampCaption =>
      'Added on top of the ReplayGain level.';

  @override
  String get settingsPlaybackPreampDefault => 'Default';

  @override
  String get settingsPlaybackOff => 'Off';

  @override
  String get settingsPlaybackAuto => 'Automatic';

  @override
  String get settingsPlaybackPreviousButton => 'Previous button';

  @override
  String get settingsPlaybackPreviousAlways =>
      'Always go to the previous track';

  @override
  String get settingsPlaybackPreviousAlwaysDesc => 'Default';

  @override
  String get settingsPlaybackPreviousRestart => 'Restart after 3 seconds';

  @override
  String get settingsPlaybackPreviousRestartDesc =>
      'Within the first 3 seconds it goes to the previous track.';

  @override
  String get settingsPlaybackHistory => 'Record listening history';

  @override
  String get settingsPlaybackHistoryDesc =>
      'Used by History, Most played and Continue listening.';

  @override
  String get settingsPlaybackHistoryOff =>
      'Listening history you already have is kept';

  @override
  String get settingsPlaybackListenRule => 'Count a listen after';

  @override
  String get settingsPlaybackListenCaption =>
      'A track counts as a listen when it reaches whichever comes first. Default: 4 minutes or 50 %.';

  @override
  String get settingsPlaybackListenNoTime => 'Not used';

  @override
  String get settingsPlaybackListenEndLabel => 'Whole track';

  @override
  String settingsPlaybackListenTimeLive(String duration) {
    return 'After $duration of listening';
  }

  @override
  String get settingsPlaybackListenNoTimeLive => 'Not counted by time';

  @override
  String settingsPlaybackListenPercentLive(int percent) {
    return 'or after $percent % of the track';
  }

  @override
  String get settingsPlaybackListenEndLive => 'or after the whole track';

  @override
  String settingsPlaybackListenTimeOrPercent(String duration, int percent) {
    return '$duration or $percent %';
  }

  @override
  String settingsPlaybackListenTimeOrEnd(String duration) {
    return '$duration or the whole track';
  }

  @override
  String get settingsPlaybackListenEnd => 'Listen to the end';

  @override
  String settingsPlaybackListenPercentOnly(int percent) {
    return '$percent % of the track';
  }

  @override
  String settingsDurationSeconds(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds',
      one: '1 second',
    );
    return '$_temp0';
  }

  @override
  String settingsDurationMinutes(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String settingsDurationMinutesSeconds(int minutes, int seconds) {
    return '$minutes min $seconds s';
  }

  @override
  String get settingsAppearancePureBlackDesc =>
      'A fully black background in the Dark theme, good for OLED screens.';

  @override
  String get settingsAppearanceMotionDesc =>
      'Off: pages and sheets appear at once, without sliding.';

  @override
  String get settingsAppearanceWindowFrameDesc =>
      'Use the system title bar and window border instead of the Hilody bar.';

  @override
  String get settingsAppearanceWindowFrameApply =>
      'Applies after Hilody is reopened';

  @override
  String get settingsAppearanceTextSizeDefault => 'Default';

  @override
  String settingsSectionHintTooltip(String section) {
    return 'About $section';
  }

  @override
  String settingsLibraryTracksCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String settingsLibraryAlbumsCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString albums',
      one: '1 album',
    );
    return '$_temp0';
  }

  @override
  String settingsLibraryArtistsCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString artists',
      one: '1 artist',
    );
    return '$_temp0';
  }

  @override
  String settingsLibraryLastScan(String time, int added) {
    final intl.NumberFormat addedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String addedString = addedNumberFormat.format(added);

    String _temp0 = intl.Intl.pluralLogic(
      added,
      locale: localeName,
      other: '$addedString songs added',
      one: '1 song added',
    );
    return 'Last scan $time · $_temp0';
  }

  @override
  String get settingsLibraryBlockScan => 'Scan';

  @override
  String get settingsLibraryBlockOrganise => 'Organise';

  @override
  String get settingsLibraryBlockRemoved => 'Removed';

  @override
  String settingsLibraryFoldersEstimate(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'About $_temp0';
  }

  @override
  String get settingsLibraryMinDuration => 'Skip files shorter than';

  @override
  String get settingsLibraryMinDurationCaption =>
      'Ringtones, alerts and short recordings. Applies at the next scan.';

  @override
  String get settingsLibraryMinSize => 'Skip files smaller than';

  @override
  String get settingsLibraryMinSizeCaption =>
      'Measured by file size. Applies at the next scan.';

  @override
  String settingsLibrarySizeKb(int kb) {
    final intl.NumberFormat kbNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String kbString = kbNumberFormat.format(kb);

    return '$kbString KB';
  }

  @override
  String settingsLibrarySizeMb(double mb) {
    final intl.NumberFormat mbNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String mbString = mbNumberFormat.format(mb);

    return '$mbString MB';
  }

  @override
  String get settingsLibraryFormats => 'Scanned formats';

  @override
  String get settingsLibraryFormatsCaption =>
      'Untick a format to skip it when scanning. Keep at least one.';

  @override
  String get settingsLibraryFormatsKeepOne => 'keep at least one';

  @override
  String get settingsLibraryFormatsAll => 'All';

  @override
  String get settingsLibraryFormatsSelectAll => 'Select all';

  @override
  String settingsCountOfTotal(int n, int total) {
    return '$n / $total';
  }

  @override
  String get settingsLibraryDedupName => 'Merge tracks with the same file name';

  @override
  String get settingsLibraryDedupNameDesc =>
      'Files with the same name in different folders show as one track, the highest quality copy. Files are not deleted.';

  @override
  String get settingsLibraryNomedia => 'Skip folders with a .nomedia file';

  @override
  String get settingsLibraryNomediaDesc =>
      'Like Android: a folder with .nomedia is not scanned.';

  @override
  String get settingsLibraryWatch => 'Update when folders change';

  @override
  String get settingsLibraryWatchDesc =>
      'See new files at once, no rescan needed.';

  @override
  String get settingsLibraryRulesApplyLater => 'Applies at the next scan';

  @override
  String get settingsLibraryRescanning =>
      'Rescanning the library in the background';

  @override
  String get settingsLibraryMergeFolders =>
      'Merge folders with a single subfolder';

  @override
  String get settingsLibraryMergeFoldersDesc =>
      'Folders tab: go straight into the only subfolder.';

  @override
  String get settingsLibraryAlbumGrouping => 'Album grouping';

  @override
  String get settingsLibraryRemoved => 'Removed from library';

  @override
  String get settingsLibraryTabsHintMobile =>
      'Turn on the tabs you want, drag to reorder. At least one tab stays on. Tabs are the sub-tab row at the top of Library.';

  @override
  String get settingsLibraryTabsHintDesktop =>
      'Turn on the tabs you want, drag to reorder. At least one tab stays on. Tabs are the Library items in the sidebar.';

  @override
  String settingsLibraryRemoveFolderTitle(String name) {
    return 'Remove “$name”?';
  }

  @override
  String get settingsLibraryRemoveFolderBody =>
      'The songs in this folder leave the library (playlists keep their place and mark them as missing).\n\nFiles on your device are not deleted.';

  @override
  String settingsLibraryRemoveFolderBodyCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return '$_temp0 in this folder leave the library (playlists keep their place and mark them as missing).\n\nFiles on your device are not deleted.';
  }

  @override
  String get settingsLibraryRemoveFolderConfirm => 'Remove folder';

  @override
  String settingsLibraryFolderRemoved(String name) {
    return 'Removed “$name”';
  }

  @override
  String settingsLibraryFolderRemovedCount(String name, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'Removed “$name” · $_temp0 left the library';
  }

  @override
  String get settingsLibraryLastFolderTitle => 'Cannot remove the last folder';

  @override
  String settingsLibraryLastFolderBody(String name) {
    return 'The library needs at least one music folder. Add another folder first, then remove “$name”.';
  }

  @override
  String settingsLibraryExclusionRemoved(String name) {
    return '“$name” is no longer excluded · rescanning';
  }

  @override
  String get settingsLibraryArtistSplit => 'Split artists';

  @override
  String settingsLibrarySeparatorCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count separators',
      one: '1 separator',
    );
    return '$_temp0';
  }

  @override
  String get settingsArtistSplitIntro =>
      'One song, several artists: Hilody splits the names at these marks.';

  @override
  String get settingsArtistSplitExample => 'Example';

  @override
  String get settingsArtistSplitExampleNote =>
      'Adding , or & splits every name that contains it — remember to add group names (e.g. “Earth, Wind & Fire”) to Keep whole.';

  @override
  String get settingsArtistSplitSeparators => 'Separators';

  @override
  String get settingsArtistSplitSeparatorsHint =>
      'A space shows as ␣. Changes apply now; the library updates in the background.';

  @override
  String get settingsArtistSplitKeep => 'Keep whole';

  @override
  String get settingsArtistSplitKeepHint =>
      'Names that stay one artist even when they contain a separator.';

  @override
  String get settingsArtistSplitSeparatorInput => 'Add a separator, e.g. “ x ”';

  @override
  String get settingsArtistSplitKeepInput =>
      'Group name to keep whole, e.g. “Earth, Wind & Fire”';

  @override
  String get settingsArtistSplitAdd => 'Add';

  @override
  String settingsArtistSplitRemove(String value) {
    return 'Remove $value';
  }

  @override
  String get settingsArtistSplitNoSeparators =>
      'No separators: artist names stay as they are.';

  @override
  String get settingsArtistSplitErrEmpty => 'Nothing typed';

  @override
  String get settingsArtistSplitErrDuplicate => 'Already in the list';

  @override
  String settingsArtistSplitErrTooLong(int max) {
    return 'At most $max characters';
  }

  @override
  String settingsArtistSplitErrFull(int max) {
    return 'At most $max entries';
  }

  @override
  String get settingsArtistSplitReset => 'Restore defaults';

  @override
  String get settingsArtistSplitResetIsDefault => 'Already the default';

  @override
  String settingsArtistSplitResetTo(int count, String names) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count separators',
      one: '1 separator',
    );
    return '$_temp0, “$names”';
  }

  @override
  String get settingsArtistSplitResetTitle => 'Restore the default separators?';

  @override
  String get settingsArtistSplitResetBody =>
      'The separators and the kept names go back to how they were at install. The library updates in the background.';

  @override
  String get settingsArtistSplitResetConfirm => 'Restore';

  @override
  String settingsArtistSplitAdded(String value) {
    return 'Added “$value”';
  }

  @override
  String settingsArtistSplitAddedGroup(String value) {
    return 'Added “$value” · add band names that contain it to Keep whole';
  }

  @override
  String settingsArtistSplitRemoved(String value) {
    return 'Removed “$value”';
  }

  @override
  String get settingsArtistSplitRestored => 'Defaults restored';

  @override
  String get settingsLibraryLanguageSource => 'Language source';

  @override
  String get settingsLibraryLanguageSourceCaption =>
      'How Hilody decides which language a song is in (Language tab).';

  @override
  String get settingsLibraryNumberStyle => 'Number style';

  @override
  String get settingsLibraryNumberStyleCaption =>
      'Applies to album and playlist pages and charts.';

  @override
  String get settingsLibraryNumberStyleOnCover => 'On the cover';

  @override
  String get settingsLibraryNumberStyleColumn => 'Number column, no cover';

  @override
  String get settingsLibraryLanguageBoth => 'Tag, then detection';

  @override
  String get settingsLibraryLanguageBothDesc =>
      'Use the file\'s language tag, else guess from the title and lyrics';

  @override
  String get settingsLibraryLanguageTag => 'Tag only';

  @override
  String get settingsLibraryLanguageTagDesc =>
      'Songs with no tag go to “Unknown”';

  @override
  String get settingsLibraryLanguageDetected => 'Detection only';

  @override
  String get settingsLibraryLanguageDetectedDesc =>
      'Ignore the file\'s language tag';

  @override
  String settingsSeekBarFallbackRowValueBroken(String style, String plugin) {
    return 'Use ★ $style ($plugin cannot be read)';
  }

  @override
  String get settingsSeekBarSheetColourRow => 'Color';

  @override
  String get settingsSeekBarColourMine => 'My color';

  @override
  String get settingsSeekBarColourMineDesc =>
      'Follows the Color section at the bottom of the page.';

  @override
  String settingsLibraryExcludedRescanning(String name) {
    return 'Excluded “$name” · rescanning';
  }

  @override
  String settingsLibraryAddedRescanning(String name) {
    return 'Added “$name” · rescanning';
  }

  @override
  String get settingsLibraryExcludedUndo => 'Undo';

  @override
  String get settingsPlaybackOwnVolume => 'Hilody\'s own volume';

  @override
  String get settingsPlaybackOwnVolumeDesc =>
      'Finer control, and other apps\' volume stays as it is. The phone\'s volume buttons still change the system volume.';

  @override
  String get settingsLibraryGenreSplit => 'Split genres';

  @override
  String get settingsGenreSplitIntro =>
      'One song, several genres: Hilody splits them at these marks.';

  @override
  String get settingsGenreSplitExampleNote =>
      'Adding & splits every genre that contains it — remember to add compound names (e.g. “R&B/Soul”, “Drum & Bass”) to Keep whole.';

  @override
  String get settingsGenreSplitKeepHint =>
      'Genres that stay one tag even when they contain a separator.';

  @override
  String get settingsGenreSplitSeparatorInput => 'Add a separator, e.g. “ · ”';

  @override
  String get settingsGenreSplitKeepInput =>
      'Genre to keep whole, e.g. “R&B/Soul”';

  @override
  String get settingsGenreSplitNoSeparators =>
      'No separators: genres stay as they are.';

  @override
  String settingsGenreSplitResetTo(int separators, int keep) {
    String _temp0 = intl.Intl.pluralLogic(
      separators,
      locale: localeName,
      other: '$separators separators',
      one: '1 separator',
    );
    String _temp1 = intl.Intl.pluralLogic(
      keep,
      locale: localeName,
      other: '$keep kept genres',
      one: '1 kept genre',
    );
    return '$_temp0, $_temp1';
  }

  @override
  String get settingsGenreSplitResetTitle =>
      'Restore the default genre split rules?';

  @override
  String get settingsGenreSplitResetBody =>
      'The separators and kept genres go back to how they were at install. The library updates in the background.';

  @override
  String settingsGenreSplitAddedGroup(String value) {
    return 'Added “$value” · add compound genres that contain it to Keep whole';
  }

  @override
  String settingsSplitShowMore(int count) {
    return 'Show more ($count more)';
  }

  @override
  String get settingsSplitShowLess => 'Show less';

  @override
  String get settingsSplitMenuTooltip => 'More options';

  @override
  String get settingsSplitMenuExport => 'Export to file';

  @override
  String get settingsSplitMenuExportDesc => 'Save list to a .json file';

  @override
  String get settingsSplitMenuImport => 'Import from file';

  @override
  String get settingsSplitMenuImportDesc =>
      'Pick a .json file (Replace or Merge)';

  @override
  String get settingsSplitMenuRestoreDeleted => 'Restore deleted defaults';

  @override
  String get settingsSplitMenuRestoreDeletedDesc =>
      'Re-add removed default entries, keeping yours';

  @override
  String get settingsSplitMenuClearAll => 'Clear all';

  @override
  String get settingsSplitMenuClearAllDesc =>
      'Remove all separators and Keep whole entries';

  @override
  String get settingsSplitJsonFileTypes => 'JSON files';

  @override
  String settingsSplitExported(String fileName) {
    return 'Exported $fileName';
  }

  @override
  String get settingsSplitExportFailed => 'Could not export split rules';

  @override
  String get settingsSplitImportArtistTitle => 'Import artist split rules';

  @override
  String get settingsSplitImportGenreTitle => 'Import genre split rules';

  @override
  String settingsSplitImportFile(String fileName) {
    return 'File: $fileName';
  }

  @override
  String get settingsSplitImportMerge => 'Merge';

  @override
  String get settingsSplitImportMergeDesc =>
      'Add new entries to the current list without removing existing ones';

  @override
  String get settingsSplitImportReplace => 'Replace all';

  @override
  String get settingsSplitImportReplaceDesc =>
      'Clear the current list and replace it with the imported file';

  @override
  String settingsSplitImportPreviewMerge(int added, int existing, int dropped) {
    return '+$added new · $existing existing · $dropped skipped';
  }

  @override
  String settingsSplitImportPreviewReplace(int total, int dropped) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: 'Replace with $total entries',
      one: 'Replace with 1 entry',
    );
    return '$_temp0 · $dropped skipped';
  }

  @override
  String get settingsSplitImportLimitsNote =>
      'Empty, too-long, or over-limit (64 / 1,000) entries are skipped.';

  @override
  String settingsSplitImportSingleCharWarning(String chars) {
    return 'Warning: single-character separator ($chars) may split inside ordinary words.';
  }

  @override
  String get settingsSplitImportApply => 'Apply';

  @override
  String get settingsSplitImported =>
      'Imported split rules · library updating in the background';

  @override
  String get settingsSplitImportTooLarge => 'File is too large (maximum 1 MB)';

  @override
  String get settingsSplitImportInvalid =>
      'Not a valid Hilody split-rules file';

  @override
  String get settingsSplitImportEmptySection =>
      'File has no rules for this page';

  @override
  String get settingsSplitImportFailed => 'Could not read the selected file';

  @override
  String settingsSplitRestoredDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Restored $count deleted defaults',
      one: 'Restored 1 deleted default',
    );
    return '$_temp0';
  }

  @override
  String get settingsSplitNoDeletedDefaults =>
      'No default entries were deleted';

  @override
  String get settingsSplitClearArtistTitle => 'Clear all artist split rules?';

  @override
  String get settingsSplitClearArtistBody =>
      'All separators and Keep whole entries will be removed. Without separators, artist names stay exactly as written in tags.\n\nYou can tap Undo right after; the library only rescans after the banner closes.';

  @override
  String get settingsSplitClearGenreTitle => 'Clear all genre split rules?';

  @override
  String get settingsSplitClearGenreBody =>
      'All separators and Keep whole entries will be removed. Without separators, genres stay exactly as written in tags.\n\nYou can tap Undo right after; the library only rescans after the banner closes.';

  @override
  String get settingsSplitClearConfirm => 'Clear all';

  @override
  String get settingsSplitCleared => 'Cleared all split rules';

  @override
  String get settingsSplitUndo => 'Undo';

  @override
  String get settingsAlbumGroupingValueArtist => 'Album artist';

  @override
  String get settingsAlbumGroupingValueYear => 'Year';

  @override
  String get settingsAlbumGroupingValueArtistYear => 'Album artist · Year';

  @override
  String get settingsAlbumGroupingValueTitleOnly => 'Album title only';

  @override
  String get settingsAlbumGroupingIntro =>
      'Songs with the same album title form one album. Turn on extra rules below to separate releases that share a title.';

  @override
  String get settingsAlbumGroupingSection => 'Split by';

  @override
  String get settingsAlbumGroupingSectionHint =>
      'MusicBrainz release IDs in tags are always used automatically when present. Changes apply in the background without re-reading tags from files.';

  @override
  String get settingsAlbumGroupingByArtist => 'Split by album artist';

  @override
  String get settingsAlbumGroupingByArtistDesc =>
      'Separate albums with the same title and different album artists. Albums missing album artist with multiple artists in one folder still group as Various Artists.';

  @override
  String get settingsAlbumGroupingByYear => 'Split by year';

  @override
  String get settingsAlbumGroupingByYearDesc =>
      'Separate albums with the same title released in different years (e.g. original and reissue).';

  @override
  String get settingsAlbumGroupingRegroup => 'Regroup albums';

  @override
  String get settingsAlbumGroupingRegroupDesc =>
      'Rebuild album groups from stored data without re-reading tags';

  @override
  String get settingsAlbumGroupingUpdated =>
      'Album grouping updated · library updating in the background';

  @override
  String get settingsAlbumGroupingRegrouping =>
      'Updating album grouping in the background (without re-reading tags)';

  @override
  String get settingsLibraryRemovedNone => 'None';

  @override
  String get settingsLibraryRemovedIntro =>
      'These songs do not appear in the library, even after a rescan. The files stay on your device.';

  @override
  String get settingsLibraryRemovedEmpty =>
      'No removed songs. Remove a song from the ⋮ menu › Remove from library.';

  @override
  String get settingsLibraryRemovedRestore => 'Restore';

  @override
  String settingsLibraryRemovedRestoreLabel(String title) {
    return 'Restore “$title”';
  }

  @override
  String get settingsLibraryRemovedRestoreAll => 'Restore all';

  @override
  String settingsLibraryRemovedRestoreAllNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs back to the library',
      one: '1 song back to the library',
    );
    return '$_temp0';
  }

  @override
  String settingsLibraryRemovedRestored(String title) {
    return '“$title” is back in the library';
  }

  @override
  String get settingsLibraryRemovedRestoredAll => 'Restored all songs';

  @override
  String get settingsLibraryRemovedRestoreFailed => 'Could not restore';

  @override
  String get settingsDataTitle => 'Data';

  @override
  String get settingsDataMeasuring => 'Calculating…';

  @override
  String get settingsDataClearing => 'Clearing…';

  @override
  String get settingsDataClear => 'Clear';

  @override
  String get settingsDataCleared => 'Cleared';

  @override
  String get settingsDataError => 'Not everything was cleared. Try again.';

  @override
  String get settingsDataUnknown => 'Size unavailable';

  @override
  String get settingsSongSources => 'Song info sources';

  @override
  String get settingsSongSourcesHint =>
      'When looking up song info, Hilody asks every installed source and you pick the right result. To remove a source, uninstall it on its plugin page.';

  @override
  String get settingsSongSourcesEmpty =>
      'No installed plugin can find song info.';

  @override
  String get settingsSongSourceAdd => 'Add a song info source';

  @override
  String settingsSourcesCountProblems(int count, int problems) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return '$_temp0 · $problems need attention';
  }

  @override
  String settingsSourcesShowAll(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Show all $count sources',
      one: 'Show 1 source',
    );
    return '$_temp0';
  }

  @override
  String get settingsSourcesShowLess => 'Show less';

  @override
  String get settingsSourcesLoading => 'Reading installed plugins…';

  @override
  String get settingsDataCacheSection => 'Cache';

  @override
  String get settingsDataCacheHint =>
      'Safe to clear: Hilody makes or downloads them again when needed. Dictionaries you download again yourself, in the lyrics settings.';

  @override
  String get settingsDataReadings => 'Transliterations';

  @override
  String get settingsDataReadingsDesc =>
      'Ones made on this device come back with the lyrics';

  @override
  String get settingsDataReadingsMessage =>
      'Transliterations made on this device are made again when lyrics are shown. Ones from a plugin come back only when the lyrics are looked up again, and ones made by AI may cost money.';

  @override
  String get settingsDataWaveforms => 'Waveforms';

  @override
  String get settingsDataWaveformsDesc => 'Made again when you play';

  @override
  String get settingsDataWaveformsClear => 'Clear waveforms';

  @override
  String get settingsDataWaveformsTitle => 'Clear waveforms?';

  @override
  String get settingsDataWaveformsMessage =>
      'Each song\'s waveform is made again when you play it.';

  @override
  String get settingsDataLyrics => 'Downloaded lyrics';

  @override
  String get settingsDataLyricsDesc => 'Lyrics you chose to keep stay';

  @override
  String get settingsDataLyricsClear => 'Clear downloaded lyrics';

  @override
  String get settingsDataLyricsTitle => 'Clear downloaded lyrics?';

  @override
  String get settingsDataLyricsMessage =>
      'Lyrics are looked up again when you open a song. Lyrics you chose to keep are not lost.';

  @override
  String get settingsDataTranslations => 'Lyrics translations';

  @override
  String get settingsDataTranslationsDesc =>
      'Translating again may use AI calls';

  @override
  String get settingsDataTranslationsClear => 'Clear lyrics translations';

  @override
  String get settingsDataTranslationsTitle => 'Clear lyrics translations?';

  @override
  String get settingsDataTranslationsMessage =>
      'Translated songs need translating again. With an AI service that may cost money.';

  @override
  String get settingsDataLogs => 'Plugin logs';

  @override
  String get settingsDataLogsDesc => 'Used when reporting a plugin problem';

  @override
  String get settingsDataLogsClear => 'Clear plugin logs';

  @override
  String get settingsDataLogsTitle => 'Clear plugin logs?';

  @override
  String get settingsDataLogsMessage =>
      'Earlier plugin runs will no longer be in the log.';

  @override
  String get settingsDataDictionaries => 'Downloaded dictionaries';

  @override
  String get settingsDataDictionariesDesc =>
      'For transliteration on this device';

  @override
  String get settingsDataDictionariesClear => 'Clear downloaded dictionaries';

  @override
  String get settingsDataDictionariesTitle => 'Clear downloaded dictionaries?';

  @override
  String get settingsDataDictionariesMessage =>
      'Transliteration that needs them stops until you download them again in the lyrics settings.';

  @override
  String get settingsDataCovers => 'Covers from your music';

  @override
  String get settingsDataCoversDesc => 'Made or downloaded again when needed';

  @override
  String get settingsDataCoversScanning =>
      'Scanning: can be cleared when the scan ends';

  @override
  String get settingsDataCoversClear => 'Clear covers from your music';

  @override
  String get settingsDataCoversTitle => 'Clear covers from your music?';

  @override
  String get settingsDataCoversMessage =>
      'Covers of music on this device are made again right away by a scan. Covers of cloud music are downloaded again when needed.';

  @override
  String get settingsDataOnlineCovers => 'Online covers';

  @override
  String get settingsDataOnlineCoversDesc => 'Downloaded again when needed';

  @override
  String get settingsDataOnlineCoversKept =>
      'Covers in use were kept. Restart the app to clear them.';

  @override
  String get settingsDataOnlineCoversClear => 'Clear online covers';

  @override
  String get settingsDataOnlineCoversTitle => 'Clear online covers?';

  @override
  String get settingsDataOnlineCoversMessage =>
      'Covers of online songs are downloaded again when you open them. Those from a removed plugin come back only after you install it again.';

  @override
  String get settingsDataYoursSection => 'Your data';

  @override
  String get settingsDataYoursHint =>
      'Things you made or kept. Once deleted they are gone.';

  @override
  String get settingsDataCustomCovers => 'Covers you chose';

  @override
  String get settingsDataCustomCoversDesc => 'Of albums, artists and playlists';

  @override
  String get settingsDataCustomCoversClear => 'Delete covers you chose';

  @override
  String get settingsDataCustomCoversTitle => 'Delete covers you chose?';

  @override
  String get settingsDataCustomCoversMessage =>
      'The covers you chose for albums, artists and playlists are lost and the automatic ones come back. This cannot be undone.';

  @override
  String get settingsDataLibrary => 'Library, playlists, listening history';

  @override
  String get settingsDataLibraryDesc => 'Not cleared here';

  @override
  String get settingsDataTotal => 'Total';

  @override
  String get settingsDataEstimate => 'Estimate';

  @override
  String get settingsDataEstimateOffline =>
      'Estimate. Songs kept offline are under Library › Offline';

  @override
  String get settingsDataFilesSection => 'Music files';

  @override
  String get settingsUnreadableTitle => 'Unreadable files';

  @override
  String settingsUnreadableCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString files',
      one: '1 file',
      zero: 'No files',
    );
    return '$_temp0';
  }

  @override
  String settingsUnreadableFoldersCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString folders cannot be opened',
      one: '1 folder cannot be opened',
    );
    return '$_temp0';
  }

  @override
  String settingsUnreadableNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'These files are still where they were. Replace damaged files, then scan again.',
      one: 'This file is still where it was. Replace a damaged file, then scan again.',
    );
    return '$_temp0';
  }

  @override
  String get settingsUnreadableRescan => 'Scan again';

  @override
  String get settingsUnreadableScanning => 'Scanning again';

  @override
  String get settingsUnreadableScanningDesc =>
      'The list updates when the scan ends';

  @override
  String get settingsUnreadableNone => 'Every music file could be read.';

  @override
  String get settingsUnreadableFolders => 'Folders that cannot be opened';

  @override
  String get settingsUnreadableFoldersHint =>
      'Songs in them stay as they were after the last scan.';

  @override
  String get settingsUnreadableBroken => 'Damaged or not fully copied';

  @override
  String get settingsUnreadableBrokenHint =>
      'Their tags could not be read, so the title, artist or album may be missing.';

  @override
  String get settingsUnreadableCover => 'Cover could not be read';

  @override
  String get settingsUnreadableCoverHint => 'The songs still play.';

  @override
  String get settingsUnreadableTransient => 'Passing errors in the last scan';

  @override
  String get settingsUnreadableTransientHint =>
      'Hilody tries again in the next scan.';

  @override
  String settingsUnreadableSkipped(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$countString more files could not be read this time and keep what was known',
      one: '1 more file could not be read this time and keeps what was known',
    );
    return '$_temp0';
  }

  @override
  String settingsUnreadableMore(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Show more ($countString left)';
  }

  @override
  String settingsUnreadableGroup(String title, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$title · $countString';
  }

  @override
  String get settingsBackupSection => 'Backup';

  @override
  String get settingsBackupExport => 'Export to a file';

  @override
  String get settingsBackupExportDesc =>
      'Playlists, listening history, your edits and settings in one file';

  @override
  String get settingsBackupChoose => 'Pick what to export';

  @override
  String get settingsBackupPlaylists => 'Playlists and Favorites';

  @override
  String settingsBackupPlaylistsCount(
    int playlists,
    int favorites,
    int saved,
    int library,
  ) {
    final intl.NumberFormat playlistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playlistsString = playlistsNumberFormat.format(playlists);
    final intl.NumberFormat favoritesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String favoritesString = favoritesNumberFormat.format(favorites);
    final intl.NumberFormat savedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String savedString = savedNumberFormat.format(saved);
    final intl.NumberFormat libraryNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String libraryString = libraryNumberFormat.format(library);

    String _temp0 = intl.Intl.pluralLogic(
      playlists,
      locale: localeName,
      other: '$playlistsString playlists',
      one: '1 playlist',
    );
    String _temp1 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other: '$favoritesString favorite songs',
      one: '1 favorite song',
    );
    String _temp2 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other: '$savedString saved online albums and playlists',
      one: '1 saved online album or playlist',
    );
    String _temp3 = intl.Intl.pluralLogic(
      library,
      locale: localeName,
      other: '$libraryString online songs in the Library',
      one: '1 online song in the Library',
    );
    return '$_temp0, $_temp1, $_temp2, $_temp3';
  }

  @override
  String get settingsBackupHistory => 'Listening history';

  @override
  String settingsBackupHistoryCount(int plays) {
    final intl.NumberFormat playsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playsString = playsNumberFormat.format(plays);

    String _temp0 = intl.Intl.pluralLogic(
      plays,
      locale: localeName,
      other: '$playsString plays',
      one: '1 play',
    );
    return '$_temp0';
  }

  @override
  String get settingsBackupEdits => 'My edits';

  @override
  String get settingsBackupEditsDesc =>
      'Tags, lyrics, chosen covers, excluded songs';

  @override
  String get settingsBackupSettings => 'Settings';

  @override
  String get settingsBackupSettingsDesc =>
      'App settings, AI instructions and skills, lists of plugins and accounts';

  @override
  String get settingsBackupCountFailed => 'Could not count';

  @override
  String get settingsBackupContents =>
      'The file holds song names. Cloud songs come with the server address and user name. Songs on this device come with folder paths.';

  @override
  String get settingsBackupSettingsContents =>
      'Settings come with the server addresses and user names of your cloud accounts, repository addresses and the AI instructions you wrote.';

  @override
  String get settingsBackupNoAudio =>
      'Music files and songs kept offline are not included.';

  @override
  String get settingsBackupStart => 'Export…';

  @override
  String get settingsBackupRunning => 'Exporting';

  @override
  String get settingsBackupWriting => 'Writing the file';

  @override
  String get settingsBackupCancel => 'Cancel';

  @override
  String get settingsBackupCancelled => 'Cancelled, no file was saved';

  @override
  String get settingsBackupSaved => 'Backup saved';

  @override
  String settingsBackupDropped(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString items could not be read and were left out.',
      one: '1 item could not be read and was left out.',
    );
    return '$_temp0';
  }

  @override
  String get settingsBackupDone => 'Done';

  @override
  String get settingsBackupError => 'Could not export. Try again.';

  @override
  String get settingsBackupWriteError =>
      'Could not write the file to the chosen place. Choose another place and export again.';

  @override
  String get settingsBackupSpaceError =>
      'Not enough free space to export. Free some up and try again.';

  @override
  String settingsBackupBrokenError(String file) {
    return 'The file at the place you chose is damaged. Delete $file, then export again.';
  }

  @override
  String get settingsBackupTooLargeError =>
      'The backup is larger than 512 MB, so it was not exported. Leave out a part and export again.';

  @override
  String get settingsImport => 'Import from a file';

  @override
  String get settingsImportDesc => 'Adds to what is here, removes nothing';

  @override
  String get settingsImportReading => 'Reading the file';

  @override
  String get settingsImportRunning => 'Importing';

  @override
  String get settingsImportKeepUsing =>
      'You can keep listening and using the app';

  @override
  String settingsImportCreated(String date) {
    return 'Made on $date';
  }

  @override
  String get settingsImportHolds => 'In the file';

  @override
  String get settingsImportPlaylists => 'Playlists';

  @override
  String get settingsImportFavorites => 'Favorite songs';

  @override
  String get settingsImportPlays => 'Plays';

  @override
  String get settingsImportNote =>
      'Importing only adds: nothing here is removed, and the same file twice adds nothing twice.';

  @override
  String get settingsImportStart => 'Import';

  @override
  String get settingsImportWaitExport =>
      'An export is running. Import when it is done.';

  @override
  String get settingsBackupWaitImport =>
      'An import is running. Export when it is done.';

  @override
  String get settingsImportChooseOther => 'Choose another';

  @override
  String get settingsImportDamagedTitle => 'This file cannot be read';

  @override
  String get settingsImportDamaged =>
      'The file is damaged or was not copied completely. Nothing on this device changed.';

  @override
  String get settingsImportNewerTitle => 'This file is from a newer Hilody';

  @override
  String get settingsImportNewer =>
      'Update Hilody and import it again. Nothing on this device changed.';

  @override
  String get settingsImportTooLargeTitle => 'The file is too large';

  @override
  String get settingsImportTooLarge =>
      'A Hilody backup is never over 512 MB. You may have picked the wrong file.';

  @override
  String get settingsImportNoDialogTitle => 'Couldn’t open the file picker';

  @override
  String get settingsImportNoDialog =>
      'Try again. Nothing on this device changed.';

  @override
  String get settingsImportUnreadableTitle => 'Could not read the file';

  @override
  String get settingsImportUnreadable =>
      'Check the free space and pick it again. Nothing on this device changed.';

  @override
  String get settingsImportNotBackupTitle => 'This is not a Hilody backup';

  @override
  String get settingsImportNotBackup =>
      'Pick a file whose name starts with hilody-backup.';

  @override
  String get settingsImportFailed =>
      'The import did not work. Your data is as it was.';

  @override
  String get settingsImportDone => 'Import finished';

  @override
  String settingsImportDonePlaylists(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString playlists',
      one: '1 playlist',
    );
    return '$_temp0';
  }

  @override
  String settingsImportDoneFavorites(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString favorite songs',
      one: '1 favorite song',
    );
    return '$_temp0';
  }

  @override
  String settingsImportDonePlays(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString plays',
      one: '1 play',
    );
    return '$_temp0';
  }

  @override
  String get settingsImportNothing => 'Nothing new';

  @override
  String get settingsImportNothingDesc => 'Nothing to add to this device';

  @override
  String get settingsImportPartial => 'Imported, but not all of it';

  @override
  String get settingsImportPartialDesc =>
      'Part of it failed. Import the file again to finish.';

  @override
  String settingsImportPending(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString items waiting for their songs',
      one: '1 item waiting for its song',
    );
    return '$_temp0';
  }

  @override
  String get settingsImportPendingDesc =>
      'Added when a scan finds the song, or when you add the account again';

  @override
  String get settingsImportPendingDrop => 'Discard';

  @override
  String get settingsImportPendingDropLabel => 'Discard waiting items';

  @override
  String settingsImportPendingDropTitle(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Discard $nString waiting items?',
      one: 'Discard 1 waiting item?',
    );
    return '$_temp0';
  }

  @override
  String get settingsImportPendingDropMessage =>
      'Plays, Favorites, playlist songs, saved albums and edits still waiting will no longer be added.\n\nImport the backup file again to get them back.';

  @override
  String get settingsImportPendingDropped => 'Waiting items discarded';

  @override
  String get settingsImportPendingKeepFile =>
      'Added when a scan finds the song or when you add the account again. Keep this file until nothing is waiting';

  @override
  String settingsImportInvalid(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString items left out',
      one: '1 item left out',
    );
    return '$_temp0';
  }

  @override
  String get settingsImportInvalidDesc => 'That data in the file is not valid';

  @override
  String get settingsImportEditedSongs => 'Songs with edited tags or lyrics';

  @override
  String get settingsImportCovers => 'Cover images you chose';

  @override
  String get settingsImportChooseMore => 'Also import';

  @override
  String get settingsImportUseSettings => 'Use the settings in the file';

  @override
  String get settingsImportUseSettingsDesc =>
      'Replaces the current settings of this device';

  @override
  String get settingsImportGuides => 'AI instructions and skills';

  @override
  String get settingsImportGuidesInstructions => 'general AI instructions';

  @override
  String settingsImportGuidesPrompts(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString prompts',
      one: '1 prompt',
    );
    return '$_temp0';
  }

  @override
  String settingsImportGuidesSkills(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString skills',
      one: '1 skill',
    );
    return '$_temp0';
  }

  @override
  String get settingsImportGuidesTrust =>
      'Turn on only if you trust who made the file';

  @override
  String get settingsImportView => 'See instructions, prompts and skills';

  @override
  String get settingsImportViewTitle =>
      'Instructions, prompts and skills in the file';

  @override
  String get settingsImportViewInstructions => 'Instructions';

  @override
  String settingsImportViewPrompt(String name) {
    return 'Prompt · $name';
  }

  @override
  String settingsImportViewSkill(String name) {
    return 'Skill · $name';
  }

  @override
  String settingsImportViewSkillTools(String names) {
    return 'Tools: $names';
  }

  @override
  String get settingsImportViewSkillNoTools => 'Uses no tools';

  @override
  String settingsImportDoneCovers(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString cover images',
      one: '1 cover image',
    );
    return '$_temp0';
  }

  @override
  String get settingsImportDoneEdits => 'song edits';

  @override
  String get settingsImportDoneSettings => 'settings';

  @override
  String get settingsImportDoneGuides => 'AI instructions and skills';

  @override
  String get settingsImportPartCovers => 'cover images';

  @override
  String get settingsImportPartSettings => 'settings';

  @override
  String get settingsImportPartGuides => 'AI instructions and skills';

  @override
  String settingsImportFailedParts(String parts) {
    return 'Not imported: $parts. Import the file again to finish';
  }

  @override
  String settingsImportCoversWaiting(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          '$nString cover images were not copied. Scan your music or add the account again, then import this file again',
      one: '1 cover image was not copied. Scan your music or add the account again, then import this file again',
    );
    return '$_temp0';
  }

  @override
  String settingsImportCoversNoPlaylist(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other:
          '$nString cover images of playlists that are not on this device were left out',
      one:
          '1 cover image of a playlist that is not on this device was left out',
    );
    return '$_temp0';
  }

  @override
  String get settingsImportToAdd => 'For you to add after the import';

  @override
  String settingsImportToAddAccounts(String names) {
    return 'Cloud accounts: $names';
  }

  @override
  String settingsImportToAddPlugins(String names) {
    return 'Plugins: $names';
  }

  @override
  String settingsImportToAddSkins(String names) {
    return 'Skins: $names';
  }

  @override
  String settingsImportToAddSkills(String names) {
    return 'Skills from a repository: $names';
  }

  @override
  String settingsImportToAddRepos(String names) {
    return 'Repository: $names';
  }

  @override
  String settingsImportToAddReading(String names) {
    return 'Choose the AI transliteration plugin again: $names';
  }

  @override
  String settingsImportToAddTranslation(String names) {
    return 'Choose the translation service again: $names';
  }

  @override
  String settingsImportMoreNames(String names, int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$names and $nString more';
  }

  @override
  String get settingsStreamSection => 'Streamed music';

  @override
  String get settingsStreamListened => 'Music you have streamed';

  @override
  String get settingsStreamListenedDesc => 'Plays again without using data';

  @override
  String get settingsStreamFull =>
      'The device is almost full, so saving is paused';

  @override
  String get settingsStreamClear => 'Clear streamed music';

  @override
  String get settingsStreamClearTitle => 'Clear streamed music?';

  @override
  String get settingsStreamClearMessage =>
      'Playing these songs again will use data. Music you keep offline is not removed.';

  @override
  String get settingsStreamPreload => 'Download the next song early';

  @override
  String get settingsStreamPreloadDesc => 'Only on Wi-Fi.';

  @override
  String get settingsStreamMax => 'Maximum size';

  @override
  String get settingsStreamMaxCaption =>
      'When full, the music heard longest ago goes first. 500 MB of the device is always left free.';

  @override
  String get settingsStreamMaxCaptionNoReserve =>
      'When full, the music heard longest ago goes first.';

  @override
  String get settingsStreamOff => 'Off';

  @override
  String get settingsStreamOffDesc => 'Streamed music is not saved';

  @override
  String settingsStreamLowerTitle(String size) {
    return 'Lower to $size?';
  }

  @override
  String settingsStreamLowerMessage(String size) {
    return 'About $size of the music heard longest ago will be removed. Playing it again will use data.';
  }

  @override
  String get settingsStreamLower => 'Lower';

  @override
  String get settingsStreamOffTitle => 'Stop saving streamed music?';

  @override
  String settingsStreamOffMessage(String size) {
    return '$size of saved music will be removed. Playing it again will use data.';
  }

  @override
  String get settingsStreamTurnOff => 'Turn off';

  @override
  String get sleepTimerHint => 'Tap an item to start right away.';

  @override
  String get sleepTimerCancel => 'Cancel';

  @override
  String get sleepTimerSectionDuration => 'After a while';

  @override
  String get sleepTimerSectionTracks => 'By track';

  @override
  String sleepTimerTileUntil(String time) {
    return 'until $time';
  }

  @override
  String sleepTimerTileStartLabel(String duration, String time) {
    return 'Start $duration, stops at $time';
  }

  @override
  String get sleepTimerCustom => 'Custom…';

  @override
  String sleepTimerCustomRange(int min, int max) {
    return '$min–$max minutes';
  }

  @override
  String get sleepTimerEndOfTrack => 'End of this track';

  @override
  String get sleepTimerEndOfAlbum => 'End of this album';

  @override
  String get sleepTimerEndOfQueue => 'End of the queue';

  @override
  String get sleepTimerAfterTracks => 'After a number of tracks…';

  @override
  String get sleepTimerAfterTracksTitle => 'After a number of tracks';

  @override
  String sleepTimerAfterTracksRange(int min, int max) {
    return '$min–$max tracks, this one included';
  }

  @override
  String get sleepTimerNoAlbum => 'This track has no album';

  @override
  String sleepTimerLeftTime(String time) {
    return '$time left';
  }

  @override
  String sleepTimerLeftTracks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks left',
      one: '1 track left',
    );
    return '$_temp0';
  }

  @override
  String get sleepTimerRepeatOneStops =>
      'Repeating one track · stops after this one';

  @override
  String get sleepTimerRepeatingOne => 'Repeating one track';

  @override
  String sleepTimerLeftTracksCapped(int count) {
    return '$count+ tracks left';
  }

  @override
  String sleepTimerLeftTracksDuration(int count, String duration) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks left',
      one: '1 track left',
    );
    return '$_temp0 · $duration';
  }

  @override
  String sleepTimerRunningWith(String status) {
    return 'Running · $status';
  }

  @override
  String get sleepTimerCustomTitle => 'Custom';

  @override
  String get sleepTimerKindLabel => 'Timer type';

  @override
  String get sleepTimerKindMinutes => 'Minutes';

  @override
  String get sleepTimerKindTracks => 'Tracks';

  @override
  String get sleepTimerFieldMinutes => 'Minutes';

  @override
  String get sleepTimerUnitMinutes => 'minutes';

  @override
  String sleepTimerUnitMinutesWords(String words) {
    return 'minutes · $words';
  }

  @override
  String sleepTimerUnitTracks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'tracks',
      one: 'track',
    );
    return '$_temp0';
  }

  @override
  String sleepTimerStopsAt(String time) {
    return 'Stops at $time';
  }

  @override
  String sleepTimerStopsAfterTracks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks',
      one: '1 track',
    );
    return 'Pauses after $_temp0, this one included';
  }

  @override
  String sleepTimerTracksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks',
      one: '1 track',
    );
    return '$_temp0';
  }

  @override
  String get sleepTimerStart => 'Start';

  @override
  String sleepTimerMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes',
      one: '$count minute',
    );
    return '$_temp0';
  }

  @override
  String sleepTimerHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours',
      one: '$count hour',
    );
    return '$_temp0';
  }

  @override
  String sleepTimerHoursMinutes(int hours, int minutes) {
    return '$hours h $minutes min';
  }

  @override
  String sleepTimerHoursMinutesShort(int hours, int minutes) {
    return '$hours h $minutes';
  }

  @override
  String sleepTimerChipMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String sleepTimerAddMinutes(int minutes) {
    return 'Add $minutes minutes';
  }

  @override
  String sleepTimerRemoveMinutes(int minutes) {
    return 'Take off $minutes minutes';
  }

  @override
  String get sleepTimerRemoveOneMinute => 'Take off 1 minute';

  @override
  String get sleepTimerAddTrack => 'Add one track';

  @override
  String get sleepTimerRemoveTrack => 'Remove one track';

  @override
  String sleepTimerChipPlusMinutes(int minutes) {
    return '+$minutes min';
  }

  @override
  String get sleepTimerChipPlusHour => '+1 h';

  @override
  String get sleepTimerAddHour => 'Add 1 hour';

  @override
  String sleepTimerStepMinus(int amount) {
    return '−$amount';
  }

  @override
  String sleepTimerStepPlus(int amount) {
    return '+$amount';
  }

  @override
  String get sleepTimerLabelSleepIn => 'Sleep in';

  @override
  String get sleepTimerLabelHeld => 'Counting paused';

  @override
  String get sleepTimerLabelPauseAfter => 'Pause after';

  @override
  String get sleepTimerLabelPauseAtEnd => 'Pause at the end of';

  @override
  String get sleepTimerWordTrack => 'this track';

  @override
  String get sleepTimerWordAlbum => 'this album';

  @override
  String get sleepTimerWordQueue => 'the queue';

  @override
  String get sleepTimerRowHeld => 'Counting paused';

  @override
  String get sleepTimerRowCurrentCounts => 'The current track counts as one';

  @override
  String get sleepTimerRowLastTrack => 'this is the last track';

  @override
  String sleepTimerRowTracksOf(int left, int total) {
    return '$left / $total';
  }

  @override
  String get sleepTimerRowQueueKept => 'the queue stays';

  @override
  String get sleepTimerPauseCounting => 'Pause counting';

  @override
  String get sleepTimerResumeCounting => 'Resume counting';

  @override
  String get sleepTimerTurnOff => 'Turn off timer';

  @override
  String get sleepTimerChange => 'Change…';

  @override
  String sleepTimerStatusMinutes(String duration) {
    return 'Sleep in $duration';
  }

  @override
  String sleepTimerStatusHeld(String duration) {
    return 'Counting paused · $duration left';
  }

  @override
  String sleepTimerStatusTracks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks',
      one: '1 track',
    );
    return 'Pause after $_temp0';
  }

  @override
  String get sleepTimerStatusEndTrack => 'Pause at the end of this track';

  @override
  String get sleepTimerStatusEndAlbum => 'Pause at the end of this album';

  @override
  String get sleepTimerStatusEndQueue => 'Pause at the end of the queue';

  @override
  String get sleepTimerPillTrack => 'Track';

  @override
  String get sleepTimerPillAlbum => 'Album';

  @override
  String get sleepTimerTileQueue => 'Queue end';

  @override
  String sleepTimerKindLeft(String kind, String left) {
    return '$kind, $left';
  }

  @override
  String get sleepTimerEntryEndTrack => 'end of this track';

  @override
  String get sleepTimerEntryEndAlbum => 'end of this album';

  @override
  String get sleepTimerEntryEndQueue => 'end of the queue';

  @override
  String sleepTimerEntryRunning(String status) {
    return 'Sleep timer: $status';
  }

  @override
  String sleepTimerMenuRunning(String status) {
    return 'Sleep timer · $status';
  }

  @override
  String get sleepTimerHeldSuffix => '(counting paused)';

  @override
  String sleepTimerAnnounceStartMinutes(String duration, String time) {
    return 'Sleep timer set for $duration, stops at $time';
  }

  @override
  String sleepTimerAnnounceStartTracks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tracks',
      one: '1 track',
    );
    return 'Sleep timer set, pausing after $_temp0';
  }

  @override
  String get sleepTimerAnnounceStartEndTrack =>
      'Sleep timer set, pausing at the end of this track';

  @override
  String get sleepTimerAnnounceStartEndAlbum =>
      'Sleep timer set, pausing at the end of this album';

  @override
  String get sleepTimerAnnounceStartEndQueue =>
      'Sleep timer set, pausing at the end of the queue';

  @override
  String get sleepTimerAnnounceHeld => 'Counting paused';

  @override
  String get sleepTimerAnnounceResumed => 'Counting resumed';

  @override
  String get sleepTimerAnnounceCancelled => 'Sleep timer turned off';

  @override
  String get sleepTimerAnnounceExpired => 'Sleep timer ended, playback paused';

  @override
  String get sleepTimerKindAt => 'At time';

  @override
  String get sleepTimerAtTitle => 'At a time…';

  @override
  String get sleepTimerAtCaption => 'Set it like an alarm';

  @override
  String get sleepTimerFieldAt => 'Stop time';

  @override
  String get sleepTimerToday => 'today';

  @override
  String get sleepTimerTomorrow => 'tomorrow';

  @override
  String sleepTimerPillLeft(String duration) {
    return '$duration left';
  }

  @override
  String sleepTimerAtTooFar(String time) {
    return 'Only the next 12 hours, up to $time';
  }

  @override
  String get historyTitle => 'History';

  @override
  String historyHeroPlays(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString plays',
      one: '1 play',
    );
    return '$_temp0';
  }

  @override
  String historyHeroSongsSince(int songs, String date) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    return '$_temp0 · since $date';
  }

  @override
  String historyBarCount(String year, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString plays',
      one: '1 play',
    );
    return '$year · $_temp0';
  }

  @override
  String get historyJumpToDay => 'Jump to date';

  @override
  String get historyYearsLabel => 'Years';

  @override
  String get historyDayToday => 'Today';

  @override
  String get historyDayYesterday => 'Yesterday';

  @override
  String historyDayPlays(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString plays',
      one: '1 play',
    );
    return '$_temp0';
  }

  @override
  String historyDayMenuLabel(String day) {
    return 'More options for $day';
  }

  @override
  String historyRowOrdinal(String time, int n) {
    return '$time · play #$n';
  }

  @override
  String historyRowMissing(String time) {
    return '$time · can\'t play';
  }

  @override
  String get historyMissingTap => 'Can\'t play this song';

  @override
  String historyRemoved(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $countString plays',
      one: 'Removed 1 play',
    );
    return '$_temp0';
  }

  @override
  String get historyRemoveFailed => 'Could not remove the play';

  @override
  String get historyWriteFailed => 'Could not save the change';

  @override
  String get historyEmptyMessage => 'The songs you play will show up here.';

  @override
  String get historyRecordingOff =>
      'Listening history is off. What was recorded stays.';

  @override
  String get historyRecordingOn => 'Turn on';

  @override
  String get historyRecordingOnLabel => 'Turn on recording listening history';

  @override
  String get historyRecordingEnabled => 'Listening history is on';

  @override
  String historyYearFooter(String year) {
    return 'See $year';
  }

  @override
  String get historyPlayFailed => 'Could not play the history';

  @override
  String get historyMenuMostPlayed => 'Most played';

  @override
  String get historyMenuClear => 'Clear history…';

  @override
  String get historyMenuPlayDay => 'Play the day';

  @override
  String get historyMenuDeleteDay => 'Remove the day from history';

  @override
  String get historyMenuTrackHistory => 'History of this song';

  @override
  String get historyMenuRemovePlay => 'Remove from history';

  @override
  String get historyNothingToAdd => 'No playable songs to add';

  @override
  String get historyMenuExportM3u => 'Export M3U…';

  @override
  String get historyNothingToExport => 'Nothing to export';

  @override
  String get historyClearTitle => 'Clear history?';

  @override
  String get historyClearHour => 'Last hour';

  @override
  String get historyClearToday => 'Today';

  @override
  String get historyClearWeek => 'Last 7 days';

  @override
  String get historyClearAll => 'Everything';

  @override
  String get historyClearConfirm => 'Clear';

  @override
  String get historyClearCountFailed => 'Could not count the plays';

  @override
  String get historyClearRetry => 'Try again';

  @override
  String get historyClearFailed => 'Could not clear the history';

  @override
  String historyCleared(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $countString plays',
      one: 'Removed 1 play',
    );
    return '$_temp0';
  }

  @override
  String get historyDeleteDayTitle => 'Remove this day from history?';

  @override
  String historyDeleteDayBody(int count, String date) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString plays',
      one: '1 play',
    );
    return '$_temp0 on $date will be removed. This cannot be undone.';
  }

  @override
  String historyFilterHint(String year) {
    return 'Filter in $year';
  }

  @override
  String historyFilterMatches(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString plays match',
      one: '1 play matches',
    );
    return '$_temp0 · not split by day';
  }

  @override
  String historyFilterCapped(int max) {
    final intl.NumberFormat maxNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String maxString = maxNumberFormat.format(max);

    return 'Showing the first $maxString plays. Narrow the filter to see more.';
  }

  @override
  String historyFilterEmpty(String query) {
    return 'No plays match “$query”.';
  }

  @override
  String get historyMenuMissing => 'Can\'t play';

  @override
  String get historyTrackEmpty => 'No plays yet';

  @override
  String get historyTrackColDay => 'Day';

  @override
  String get historyTrackColTime => 'Time';

  @override
  String get historyTrackColListened => 'Listened';

  @override
  String historyTrackListHeader(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString plays, newest first',
      one: '$countString play, newest first',
    );
    return '$_temp0';
  }

  @override
  String historyTrackRemovePlayLabel(String time, String date) {
    return 'Remove the play at $time, $date';
  }

  @override
  String historyTrackSummaryLast(String when) {
    return 'Last played: $when';
  }

  @override
  String historyTrackSummaryFirst(String date) {
    return 'First played: $date';
  }

  @override
  String historyTrackSummaryTotal(String duration) {
    return 'Listened in total: $duration';
  }

  @override
  String historyTrackListened(String duration) {
    return 'listened $duration';
  }

  @override
  String historyTrackWhen(String day, String time) {
    return '$day $time';
  }

  @override
  String get historyRangeDialogCaption => 'Custom range';

  @override
  String get historyRangePickStart => 'Pick the start date';

  @override
  String get historyRangePickEnd => 'Pick the end date';

  @override
  String historyRangeDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get historyRangeDayHasListens => 'Has listens';

  @override
  String get historyRangeStartPlaceholder => 'Start date';

  @override
  String get historyRangeEndPlaceholder => 'End date';

  @override
  String get historyRangeSave => 'Save';

  @override
  String get historyMostPlayedRange1Day => '1 day';

  @override
  String get historyMostPlayedRange7Days => '7 days';

  @override
  String get historyMostPlayedRange30Days => '30 days';

  @override
  String get historyMostPlayedRange6Months => '6 months';

  @override
  String get historyMostPlayedRange1Year => '1 year';

  @override
  String get historyMostPlayedRangeAll => 'All time';

  @override
  String get historyMostPlayedRangeCustom => 'Custom…';

  @override
  String get historyMostPlayedRangesLabel => 'Time range';

  @override
  String get historyMostPlayedPrevious => 'Previous period';

  @override
  String get historyMostPlayedNext => 'Next period';

  @override
  String historyMostPlayedTop(int count) {
    return 'Top $count';
  }

  @override
  String get historyMostPlayedLimitCustom => 'Custom…';

  @override
  String get historyMostPlayedLimitHint => 'From 1 to 1000 songs';

  @override
  String historyMostPlayedLimitCustomValue(int count) {
    return 'Top $count · from 1 to 1000 songs';
  }

  @override
  String get historyMostPlayedLimitTitle => 'Ranked songs';

  @override
  String get historyMostPlayedLimitField => 'Songs';

  @override
  String get historyMostPlayedLimitError => 'Only numbers from 1 to 1000';

  @override
  String historyMostPlayedHeroTotals(int songs, int plays) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);
    final intl.NumberFormat playsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playsString = playsNumberFormat.format(plays);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      plays,
      locale: localeName,
      other: '$playsString plays',
      one: '1 play',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String historyMostPlayedPlays(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString plays',
      one: '1 play',
    );
    return '$_temp0';
  }

  @override
  String historyMostPlayedRowMissing(String plays) {
    return '$plays · can\'t play';
  }

  @override
  String get historyMostPlayedEmpty => 'No plays in this range.';

  @override
  String get historyMostPlayedPlayFailed => 'Couldn\'t play the list';

  @override
  String get historyMostPlayedMenuPlay => 'Play (by rank)';

  @override
  String historyMostPlayedPlaylistName(String range) {
    return 'Most played · $range';
  }

  @override
  String get historyMostPlayedOpenDay => 'Open in Most played';

  @override
  String get homeShelfRecent => 'Recently played';

  @override
  String get homeShelfAdded => 'Recently added';

  @override
  String get homeShelfMemories => 'Memories';

  @override
  String get homeShelfAlbums => 'Recent albums';

  @override
  String get homeShelfArtists => 'Recent artists';

  @override
  String homeWindowDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get homeWindowAll => 'All';

  @override
  String get homeWindowGroup => 'Time range';

  @override
  String get homeWindowCustom => 'Custom…';

  @override
  String get homeAddedDayMark => 'Songs were added';

  @override
  String get homeAddedEmpty => 'No songs were added in this range.';

  @override
  String get homeMemoriesEmpty =>
      'You did not listen to anything around this day last year.';

  @override
  String get homeAlbumsEmpty => 'No albums from the library listened to yet.';

  @override
  String get homeArtistsEmpty => 'No artists from the library listened to yet.';

  @override
  String get homeNoPlaysTitle => 'Listen to a few songs to fill Home';

  @override
  String get homeNoPlaysBody =>
      'Songs, albums and artists you listen to will show up here.';

  @override
  String get homePermissionTitle => 'Hilody can no longer read your music';

  @override
  String get homePermissionBody =>
      'It cannot scan or play songs on the device. Turn the Music and audio permission back on.';

  @override
  String get homePermissionLater => 'Not now';

  @override
  String get homePermissionGrant => 'Allow';

  @override
  String get homePermissionOpenSettings => 'Open app settings';

  @override
  String get savedQueueExplain =>
      'When you play something else, the queue it replaces is kept here (up to 20, the oldest is dropped).';

  @override
  String get savedQueueEmpty =>
      'No saved queues yet. When you play something else, the queue it replaces is kept here.';

  @override
  String savedQueueName(String day, String time) {
    return '$day · $time';
  }

  @override
  String savedQueueExportName(String date) {
    return 'Queue $date';
  }

  @override
  String savedQueueMissing(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs gone',
      one: '1 song gone',
    );
    return '$_temp0';
  }

  @override
  String savedQueueFromAlbum(String name) {
    return 'From album $name';
  }

  @override
  String savedQueueFromArtist(String name) {
    return 'From artist $name';
  }

  @override
  String savedQueueFromGenre(String name) {
    return 'From genre $name';
  }

  @override
  String savedQueueFromLanguage(String name) {
    return 'From language $name';
  }

  @override
  String savedQueueFromFolder(String name) {
    return 'From folder $name';
  }

  @override
  String savedQueueFromPlaylist(String name) {
    return 'From playlist $name';
  }

  @override
  String get savedQueueFromFavorites => 'From Favorites';

  @override
  String get savedQueueFromSongs => 'From Songs';

  @override
  String get savedQueueFromSelection => 'From the selected songs';

  @override
  String savedQueueFromList(String name) {
    return 'From $name';
  }

  @override
  String get savedQueueNoSongs => 'This queue has no songs left.';

  @override
  String get savedQueuePlayRow => 'Play this queue';

  @override
  String savedQueueBar(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs, in played order',
      one: '1 song, in played order',
    );
    return '$_temp0';
  }

  @override
  String savedQueuePlaying(String name, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'Playing queue $name ($_temp0). The previous queue was saved.';
  }

  @override
  String get savedQueueNotFoundTitle => 'Queue not found';

  @override
  String get savedQueueNotFoundMessage =>
      'This queue was deleted, or dropped when there were more than 20.';

  @override
  String get savedQueueMenuPlay => 'Play (replace the current queue)';

  @override
  String get savedQueueMenuAppend => 'Add to the end of the queue';

  @override
  String get savedQueueMenuSaveAsPlaylist => 'Save as playlist…';

  @override
  String get savedQueueMenuRemoveMissing => 'Remove songs that are gone';

  @override
  String get savedQueueMenuDelete => 'Delete this queue';

  @override
  String get savedQueueDeleteTitle => 'Delete this queue?';

  @override
  String get savedQueueDeleteBody => 'The songs stay in your library.';

  @override
  String get savedQueueDeleted => 'Queue deleted';

  @override
  String get savedQueueDeleteFailed => 'Couldn\'t delete the queue';

  @override
  String savedQueueRemovedMissing(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Removed $countString songs',
      one: 'Removed 1 song',
    );
    return '$_temp0';
  }

  @override
  String get savedQueueRemoveFailed => 'Couldn\'t remove the missing songs';

  @override
  String savedQueueLivePlaying(String songs) {
    return 'Playing · $songs';
  }

  @override
  String savedQueueLivePaused(String songs) {
    return 'Paused · $songs';
  }

  @override
  String get lyricsLabelTagKaraoke => 'Lyrics in tag · Karaoke';

  @override
  String get lyricsLabelTagSynced => 'Lyrics in tag · Synced';

  @override
  String get lyricsLabelTagPlain => 'Lyrics in tag · Plain';

  @override
  String get lyricsLabelLrcKaraoke => 'LRC file · Karaoke';

  @override
  String get lyricsLabelLrcSynced => 'LRC file · Synced';

  @override
  String get lyricsLabelLrcPlain => 'LRC file · Plain';

  @override
  String get lyricsLabelOff => 'Lyrics off';

  @override
  String get lyricsLabelNone => 'No lyrics';

  @override
  String get lyricsPlainNote =>
      'Plain lyrics, no time marks: they do not scroll by themselves.';

  @override
  String get lyricsNoneMessage =>
      'No lyrics in the file or in an .lrc file next to the song.';

  @override
  String get lyricsOffMessageDesktop =>
      'Right-click the lyrics button to turn them back on.';

  @override
  String get lyricsOffMessageMobile =>
      'You chose “Don’t show lyrics” in Lyrics for this song.';

  @override
  String get lyricsOffOpenChoice => 'Lyrics for this song';

  @override
  String get lyricsBackToLine => 'Back to current line';

  @override
  String lyricsSeekHint(String time) {
    return 'Seek to $time';
  }

  @override
  String lyricsChatGapLeft(int seconds) {
    return '$seconds s';
  }

  @override
  String lyricsChatAgain(int count) {
    return 'Sung again, time $count';
  }

  @override
  String lyricsRouteAgain(int count) {
    return 'Sung again, time $count';
  }

  @override
  String get lyricsGapLabel => 'Instrumental break';

  @override
  String get lyricsHide => 'Hide';

  @override
  String get lyricsHideLabel => 'Hide lyrics until the next song';

  @override
  String get lyricsShowAgain => 'Show lyrics';

  @override
  String get lyricsHideRow => 'Hide lyrics';

  @override
  String get lyricsOpenScreen => 'Open lyrics screen';

  @override
  String get lyricsPlaceRow => 'Lyrics in Now Playing…';

  @override
  String get lyricsStyleSetting => 'Lyrics style';

  @override
  String get lyricsStyleAll => 'All lyrics styles';

  @override
  String get lyricsSettingsRomanizeRow => 'Japanese, Chinese and Korean lyrics';

  @override
  String get lyricsStyleList => 'List';

  @override
  String get lyricsStyleListDesc =>
      'The lines stack as a list and the line being sung lights up.';

  @override
  String get lyricsStyleChat => 'Two-sided chat';

  @override
  String get lyricsStyleChatDesc =>
      'Each line is a bubble, changing sides with every stanza.';

  @override
  String get lyricsStyleRoute => 'Train line';

  @override
  String get lyricsStyleRouteDesc =>
      'Each line is a station. The train reaches the next one as the next line starts.';

  @override
  String get lyricsStyleDialog => 'Game dialog';

  @override
  String get lyricsStyleDialogDesc =>
      'Lyrics show in a dialog box, as in a game.';

  @override
  String get lyricsDialogLog => 'Log';

  @override
  String get lyricsDialogBack => 'Back';

  @override
  String get lyricsDialogNext => 'Next';

  @override
  String get lyricsDialogEnd => 'End of song';

  @override
  String get lyricsDialogReplay => 'sing it again';

  @override
  String lyricsDialogBoxLabel(String name, String line) {
    return '$name: $line';
  }

  @override
  String get lyricsStyleHint => 'Show what comes next';

  @override
  String get lyricsStyleHintDesc =>
      'The part not sung yet shows faintly, to sing along.';

  @override
  String get lyricsStyleReply => 'Translation as a reply';

  @override
  String get lyricsStyleReplyDesc =>
      'Not used when the translation replaces the line.';

  @override
  String lyricsStyleUsing(String name) {
    return 'Using $name.';
  }

  @override
  String get lyricsHiddenNotice =>
      'Lyrics hidden until the next song. Reopen in ⋮.';

  @override
  String get lyricsPlaceHint =>
      'Only the phone\'s Now Playing changes. The lyrics screen stays as it is.';

  @override
  String get lyricsPlaceSmallScreens =>
      'On small screens, lyrics show as Card.';

  @override
  String get lyricsPlaceCard => 'Card';

  @override
  String get lyricsPlaceCover => 'On the cover';

  @override
  String get lyricsPlaceUnder => 'Under the cover';

  @override
  String get lyricsPlaceTitle => 'Under the title';

  @override
  String get lyricsPlaceCardDesc =>
      'The line being sung and the next, on the card below the buttons';

  @override
  String get lyricsPlaceCoverDesc => 'Tap the cover to see the lyrics';

  @override
  String get lyricsPlaceUnderDesc => 'One line, centred';

  @override
  String get lyricsPlaceTitleDesc => 'One line, below the title and artist';

  @override
  String get lyricsUndoHide => 'Show again';

  @override
  String get lyricsCardOpenHint => 'Open the lyrics screen';

  @override
  String lyricsCardLabel(String title, String source) {
    return '$title · $source';
  }

  @override
  String get lyricsStatePlain => 'Lyrics don’t follow the song';

  @override
  String get lyricsStatePlainAction => 'Show all';

  @override
  String get lyricsStateNotFound => 'Searched, no lyrics found';

  @override
  String get lyricsStateFindMore => 'Search more';

  @override
  String get lyricsStateNoneLocal => 'No lyrics on this device';

  @override
  String get lyricsStateSearchOnline => 'Search online';

  @override
  String get lyricsStateNone => 'No lyrics';

  @override
  String get lyricsStateNetwork => 'Network error while searching';

  @override
  String get lyricsStateNoAnswer => 'Lyrics sources didn’t answer';

  @override
  String get lyricsStateRetry => 'Try again';

  @override
  String get lyricsStateNeedsConfig => 'Lyrics sources need setup';

  @override
  String get lyricsStateOpenSettings => 'Open settings';

  @override
  String get lyricsStatePaused => 'Lyrics sources are busy';

  @override
  String lyricsStatePausedUntil(String title, String time) {
    return '$title · retry at $time';
  }

  @override
  String get lyricsStateNoSource => 'No online lyrics source yet';

  @override
  String get lyricsStateInstall => 'Install';

  @override
  String get lyricsStateInstrumental => 'Instrumental song';

  @override
  String get lyricsStateNotInstrumental => 'Not instrumental?';

  @override
  String get lyricsStateOff => 'Lyrics are off for this song';

  @override
  String get lyricsStateTurnOn => 'Turn on';

  @override
  String get lyricsToastTurnedOn => 'Lyrics turned on for this song';

  @override
  String get lyricsForTrackTitle => 'Lyrics for this song';

  @override
  String get lyricsModalClose => 'Close';

  @override
  String get lyricsModalNoneOnDevice => 'No lyrics on this device';

  @override
  String get lyricsChoiceFile => 'Lyrics in file';

  @override
  String get lyricsChoiceFileNone => 'No lyrics in the file';

  @override
  String get lyricsChoiceOff => 'Don’t show lyrics';

  @override
  String get lyricsChoiceSubTagKaraoke => 'In tag · Karaoke';

  @override
  String get lyricsChoiceSubTagSynced => 'In tag · Synced';

  @override
  String get lyricsChoiceSubTagPlain => 'In tag · Plain';

  @override
  String get lyricsChoiceSubLrcKaraoke => 'LRC file · Karaoke';

  @override
  String get lyricsChoiceSubLrcSynced => 'LRC file · Synced';

  @override
  String get lyricsChoiceSubLrcPlain => 'LRC file · Plain';

  @override
  String get lyricsFindOnline => 'Find lyrics online…';

  @override
  String get lyricsFromAudio => 'Create lyrics from audio…';

  @override
  String get lyricsFromAudioSub => 'Groq Whisper';

  @override
  String get lyricsSaveLyrics => 'Save lyrics…';

  @override
  String lyricsSourceTooltipDesktop(String label) {
    return '$label (L)';
  }

  @override
  String get lyricsSourceToggleHint =>
      'Right-click: turn this song’s lyrics on or off';

  @override
  String get lyricsSettingsModalSettings => 'Lyrics settings';

  @override
  String get lyricsSettingsDefault => 'Default';

  @override
  String get lyricsSettingsDisplay => 'Display';

  @override
  String get lyricsSettingsFind => 'Find and save';

  @override
  String get lyricsSettingsSources => 'Online sources';

  @override
  String get lyricsSettingsSourcesEmpty => 'No lyrics source installed.';

  @override
  String get lyricsSettingsWhere => 'Where lyrics show';

  @override
  String get lyricsSettingsTranslation => 'Translation';

  @override
  String get lyricsSettingsSpeech => 'Create lyrics from audio';

  @override
  String get lyricsSettingsSpeechHint =>
      'Speech-to-text plugins, used by “Create lyrics from audio…” in Lyrics for this song.';

  @override
  String get lyricsSettingsFontSize => 'Lyrics text size';

  @override
  String get lyricsSettingsFontSizeCaption =>
      'Applies to the lyrics screen, the Lyrics tab and the lyrics card on small phones.';

  @override
  String get lyricsSettingsSizeSmall => 'Small';

  @override
  String get lyricsSettingsSizeMedium => 'Medium';

  @override
  String get lyricsSettingsSizeLarge => 'Large';

  @override
  String get lyricsSettingsAlignLeftStyle =>
      'This lyrics style always starts at the left.';

  @override
  String get lyricsSettingsAlignSkin => 'This skin aligns the lyrics itself.';

  @override
  String get lyricsSettingsAlign => 'Lyrics alignment';

  @override
  String get lyricsSettingsAlignStyle => 'Follow lyrics style';

  @override
  String get lyricsSettingsAlignCaption =>
      'Follow lyrics style: Two-sided chat uses both sides, other styles align left.';

  @override
  String get lyricsSettingsAlignStart => 'Left';

  @override
  String get lyricsSettingsAlignCenter => 'Center';

  @override
  String get lyricsSettingsAutoReturn => 'Return to the current line';

  @override
  String get lyricsSettingsAutoReturnCaption =>
      'After you scroll the lyrics by hand. Off keeps the lyrics still until you tap “Back to current line”.';

  @override
  String get lyricsSettingsAutoReturnOff => 'Off';

  @override
  String get lyricsSettingsAutoReturn3 => '3 seconds';

  @override
  String get lyricsSettingsAutoReturn5 => '5 seconds';

  @override
  String get lyricsSettingsAutoReturn10 => '10 seconds';

  @override
  String get lyricsSettingsDim => 'Dim the lines not being sung';

  @override
  String get lyricsSettingsDimLight => 'Slightly dimmed';

  @override
  String get lyricsSettingsDimStrong => 'Strongly dimmed';

  @override
  String get lyricsSettingsDimOff => 'Off';

  @override
  String get lyricsSettingsRomanize => 'Transliteration';

  @override
  String get lyricsSettingsRomanizeDesc =>
      'Romaji, Pinyin, Furigana for Japanese, Chinese and Korean lyrics.';

  @override
  String get lyricsSettingsKeepAwake => 'Keep the screen on';

  @override
  String get lyricsSettingsKeepAwakeDesc =>
      'The screen stays on while the lyrics screen is open.';

  @override
  String get lyricsSettingsAutoFind => 'Find lyrics for songs without any';

  @override
  String get lyricsSettingsAutoFindDesc =>
      'Searches your installed lyrics sources when a song has no lyrics on this device. With this off, Hilody no longer sends song titles to them by itself.';

  @override
  String get lyricsSettingsLocalFirst => 'Lyrics on this device';

  @override
  String get lyricsSettingsLocalFirstCaption =>
      'Synced lyrics always win over plain ones.';

  @override
  String get lyricsSettingsLocalTag => 'Lyrics in the music file first';

  @override
  String get lyricsSettingsLocalTagSub => 'Then the .lrc file';

  @override
  String get lyricsSettingsLocalLrc => '.lrc file first';

  @override
  String get lyricsSettingsLocalLrcSub => 'Then the lyrics in the music file';

  @override
  String get lyricsSettingsAutoSave => 'Save found lyrics as .lrc';

  @override
  String get lyricsSettingsAutoSaveDesc =>
      'Writes an .lrc file next to the song when online lyrics are found.';

  @override
  String get lyricsSettingsAddSource => 'Add an online lyrics source';

  @override
  String get lyricsSettingsFloating => 'Floating lyrics';

  @override
  String get lyricsSettingsFloatingDesc =>
      'A small lyrics window that stays above other windows.';

  @override
  String get lyricsSettingsLockScreen =>
      'Lyrics on the lock screen and notification';

  @override
  String get lyricsSettingsLockScreenDesc =>
      'The line being sung shows in the playback notification and on the lock screen.';

  @override
  String get lyricsSettingsTrService => 'Default translation service';

  @override
  String get lyricsSettingsTrServiceNone => 'Not chosen';

  @override
  String get lyricsSettingsTrTarget => 'Default translation language';

  @override
  String get lyricsSettingsTrAhead => 'Translate ahead';

  @override
  String get lyricsSettingsTrAheadNow => 'Current song only';

  @override
  String get lyricsSettingsAddTrService => 'Add a translation service';

  @override
  String lyricsSettingsTrTargetAppNamed(String name) {
    return 'Follows the app language ($name)';
  }

  @override
  String get lyricsSettingsTrTargetCaption =>
      'Used for songs that have no language of their own.';

  @override
  String get lyricsSettingsTrSize => 'Translation text size';

  @override
  String get lyricsSettingsTrSizeCaption =>
      'The translation line under the lyrics, or the small original line when the translation replaces it. Applies to the lyrics screen, the Lyrics tab, the line under the cover and the lyrics card.';

  @override
  String lyricsSettingsTrServiceNeedsConfig(String fields) {
    return 'Needs setup: $fields';
  }

  @override
  String get lyricsSettingsAddSpeech => 'Add a speech-to-text plugin';

  @override
  String get lyricsSearchingTitle => 'Searching for lyrics…';

  @override
  String lyricsSearchingMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return 'No lyrics on this device yet · searching $_temp0.';
  }

  @override
  String get lyricsNoneAutoOffMessage =>
      'No lyrics in the file or in an .lrc file next to the song. Automatic search is off.';

  @override
  String get lyricsFindManually => 'Search manually…';

  @override
  String lyricsNotFoundAsked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return 'Searched $_temp0.';
  }

  @override
  String get lyricsNoSourceMessage =>
      'No lyrics on this device and no online lyrics source yet.';

  @override
  String get lyricsAddSource => 'Add an online lyrics source';

  @override
  String get lyricsInstrumentalTitle => 'Instrumental';

  @override
  String get lyricsInstrumentalMessage =>
      'The lyrics source says this song is instrumental.';

  @override
  String get lyricsInstrumentalFindOnline =>
      'Not instrumental? Find lyrics online…';

  @override
  String lyricsFailNetwork(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return 'Network error searching $_temp0';
  }

  @override
  String get lyricsFailNeedsConfig => 'The sources need setting up';

  @override
  String get lyricsFailNoAnswer => 'The lyrics sources did not answer';

  @override
  String lyricsFailedMessage(String reason) {
    return '$reason.';
  }

  @override
  String lyricsFailedRetryAt(String time) {
    return 'Trying again at $time.';
  }

  @override
  String lyricsFailedMessageRetry(String reason, String time) {
    return '$reason · trying again at $time.';
  }

  @override
  String lyricsPausedMessage(String time) {
    return 'The lyrics sources are paused until $time: the server reported too many requests. Hilody searches again then.';
  }

  @override
  String get lyricsKindKaraoke => 'Karaoke';

  @override
  String get lyricsKindSynced => 'Synced';

  @override
  String get lyricsKindPlain => 'Plain';

  @override
  String lyricsOnlineLabel(String plugin, String kind) {
    return '$plugin · $kind';
  }

  @override
  String get lyricsLabelSearching => 'Searching…';

  @override
  String get lyricsLabelFailed => 'Couldn’t find lyrics';

  @override
  String get lyricsLabelPaused => 'Lyrics sources paused';

  @override
  String get lyricsChoiceOnline => 'Online lyrics';

  @override
  String get lyricsOnlineAuto => 'found automatically';

  @override
  String get lyricsOnlineKept => 'kept';

  @override
  String get lyricsOnlineRemoved => 'plugin removed';

  @override
  String get lyricsOnlineInstrumental => 'Instrumental';

  @override
  String lyricsStatusSearching(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return 'No lyrics on this device · searching $_temp0';
  }

  @override
  String lyricsStatusNotFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return 'No lyrics found, even in $_temp0';
  }

  @override
  String get lyricsStatusAutoOff =>
      'No lyrics on this device · automatic search is off';

  @override
  String get lyricsStatusNoSource =>
      'No lyrics on this device · no online source yet';

  @override
  String lyricsStatusFailed(String reason) {
    return 'Couldn’t find lyrics · $reason';
  }

  @override
  String lyricsStatusFailedRetry(String reason, String time) {
    return 'Couldn’t find lyrics · $reason · trying again at $time';
  }

  @override
  String get lyricsFailShortNetwork => 'network error';

  @override
  String get lyricsFailShortNeedsConfig => 'needs setting up';

  @override
  String get lyricsFailShortNoAnswer => 'no answer';

  @override
  String lyricsStatusPaused(String time) {
    return 'The lyrics sources are paused until $time (the server reported too many requests)';
  }

  @override
  String lyricsFindOnlineSub(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return '$_temp0';
  }

  @override
  String get lyricsAddSourceSub =>
      'No lyrics plugin installed · open the plugin store';

  @override
  String get lyricsChoiceReject => 'Wrong song';

  @override
  String get lyricsChoiceKeep => 'Keep this copy';

  @override
  String get lyricsStatusEnableAuto => 'Turn on auto search';

  @override
  String get lyricsPickerTitle => 'Choose lyrics';

  @override
  String get lyricsPickerBack => 'Back to Lyrics for this song';

  @override
  String get lyricsPickerSearchHint => 'Song, artist';

  @override
  String get lyricsPickerFilterAll => 'All sources';

  @override
  String get lyricsPickerDeltaEqual => '±0 s';

  @override
  String get lyricsPickerDeltaEqualTip => 'Same length as the song';

  @override
  String lyricsPickerDeltaLonger(int seconds) {
    return '+$seconds s';
  }

  @override
  String lyricsPickerDeltaShorter(int seconds) {
    return '−$seconds s';
  }

  @override
  String lyricsPickerDeltaLongerTip(int seconds) {
    return '$seconds seconds longer than the song: may be another version (live, remix…)';
  }

  @override
  String lyricsPickerDeltaShorterTip(int seconds) {
    return '$seconds seconds shorter than the song: may be another version (live, remix…)';
  }

  @override
  String lyricsPickerDeltaLongerNearTip(int seconds) {
    return '$seconds s longer than the song';
  }

  @override
  String lyricsPickerDeltaShorterNearTip(int seconds) {
    return '$seconds s shorter than the song';
  }

  @override
  String get lyricsPickerOpenPlugin => 'Open plugin page';

  @override
  String lyricsPickerEmptyNotFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Nothing found in $count sources',
      one: 'Nothing found in 1 source',
    );
    return '$_temp0';
  }

  @override
  String get lyricsPickerPreview => 'Preview';

  @override
  String lyricsPickerPreviewFrom(String name) {
    return 'Preview · $name';
  }

  @override
  String get lyricsPickerPickOne => 'Choose a result';

  @override
  String get lyricsPickerPreviewBack => 'Back to the list';

  @override
  String get lyricsPickerPreviewBackLabel => 'Back to the results';

  @override
  String get lyricsPickerPlainNote => 'Plain lyrics, no timestamps';

  @override
  String get lyricsPickerPreviewLoading => 'Loading lyrics…';

  @override
  String get lyricsPickerPreviewFailed =>
      'Could not load the lyrics of this result';

  @override
  String get lyricsPickerPreviewMissing => 'This result has no lyrics';

  @override
  String get lyricsPickerPreviewInstrumental => 'Instrumental';

  @override
  String get lyricsPickerFootNote => 'For this song only';

  @override
  String get lyricsPickerCancel => 'Cancel';

  @override
  String get lyricsPickerUse => 'Use these lyrics';

  @override
  String get lyricsPickerSourcesTitle => 'Search sources';

  @override
  String get lyricsPickerSourcesAll => 'All sources';

  @override
  String lyricsPickerSourcesResults(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count results',
      one: '1 result',
    );
    return '$_temp0';
  }

  @override
  String get lyricsPickerSourcesNone => 'No results';

  @override
  String get lyricsPickerClearSearch => 'Clear the search text';

  @override
  String get lyricsKeepFailed => 'Couldn\'t save the lyrics. Try again.';

  @override
  String lyricsToastKept(String plugin) {
    return 'Kept the $plugin copy for this song';
  }

  @override
  String get lyricsToastRefusedAuto => 'Dropped this copy, searching again…';

  @override
  String get lyricsToastRefusedKept => 'Dropped the kept copy';

  @override
  String lyricsToastChosen(String plugin) {
    return 'Chose the lyrics from $plugin for this song';
  }

  @override
  String get lyricsSettingsAutoFindNone =>
      'No lyrics source installed · add one below';

  @override
  String lyricsSettingsSourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sources',
      one: '1 source',
    );
    return '$_temp0';
  }

  @override
  String get lyricsSettingsSourcesHint =>
      'Hilody asks the sources that find lyrics most often first, then picks the best match. Lyrics on this device are still used first. For online songs, the plugin that plays the song is asked too. To remove a source, uninstall it on its plugin page.';

  @override
  String lyricsSettingsSourceRepo(int version) {
    return 'Plugin · v$version';
  }

  @override
  String lyricsSettingsSourceFile(int version) {
    return 'Installed from a file · v$version';
  }

  @override
  String lyricsSettingsSourceLink(int version) {
    return 'Installed from a link · v$version';
  }

  @override
  String get lyricsSettingsSourceNeedsConfig => 'Needs setup';

  @override
  String lyricsSettingsSourcePaused(String time) {
    return 'Paused until $time';
  }

  @override
  String get lyricsSettingsSourceBroken => 'Broken package';

  @override
  String get lyricsInfoGroup => 'Lyrics';

  @override
  String get lyricsInfoSourceRow => 'Lyrics source';

  @override
  String get lyricsInfoSourceTag => 'In the file\'s tags';

  @override
  String lyricsInfoSourceLrc(String name) {
    return '.lrc file next to the song · $name';
  }

  @override
  String get lyricsInfoSourceLrcBare => '.lrc file next to the song';

  @override
  String lyricsInfoSourceKept(String plugin) {
    return 'Kept online copy · $plugin';
  }

  @override
  String get lyricsInfoNone => 'No lyrics yet';

  @override
  String get lyricsInfoNoneHint =>
      'Add lyrics from the song menu › Lyrics source';

  @override
  String lyricsInfoLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines',
      one: '1 line',
    );
    return '$_temp0';
  }

  @override
  String get lyricsInfoSeeAll => 'See all lyrics';

  @override
  String get lyricsInfoCopy => 'Copy lyrics';

  @override
  String lyricsInfoCopied(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Lyrics copied ($count lines)',
      one: 'Lyrics copied (1 line)',
    );
    return '$_temp0';
  }

  @override
  String get lyricsInfoShowStamps => 'Show timestamps';

  @override
  String get lyricsInfoHideStamps => 'Hide timestamps';

  @override
  String get lyricsInfoUnreadable => 'Couldn\'t read the lyrics';

  @override
  String lyricsTranslationCredit(String by, String language) {
    return 'Translated by $by · $language';
  }

  @override
  String lyricsTranslationCreditPartial(
    String by,
    String language,
    int done,
    int total,
  ) {
    return 'Translated by $by · $language · partial $done/$total lines';
  }

  @override
  String lyricsTranslationCreditOther(String plugin) {
    return 'Existing translation from $plugin';
  }

  @override
  String get lyricsLangVi => 'Vietnamese';

  @override
  String get lyricsLangEn => 'English';

  @override
  String get lyricsLangJa => 'Japanese';

  @override
  String get lyricsLangKo => 'Korean';

  @override
  String get lyricsLangZhHans => 'Chinese (Simplified)';

  @override
  String get lyricsLangZhHant => 'Chinese (Traditional)';

  @override
  String get lyricsLangFr => 'French';

  @override
  String get lyricsLangDe => 'German';

  @override
  String get lyricsLangEs => 'Spanish';

  @override
  String get lyricsLangIt => 'Italian';

  @override
  String get lyricsLangRu => 'Russian';

  @override
  String get lyricsLangPt => 'Portuguese';

  @override
  String get lyricsLangTh => 'Thai';

  @override
  String get lyricsLangId => 'Indonesian';

  @override
  String get lyricsLangHi => 'Hindi';

  @override
  String get lyricsLangAr => 'Arabic';

  @override
  String get lyricsLangNl => 'Dutch';

  @override
  String get lyricsLangSv => 'Swedish';

  @override
  String get lyricsLangPl => 'Polish';

  @override
  String get lyricsLangTr => 'Turkish';

  @override
  String get lyricsLangUk => 'Ukrainian';

  @override
  String get lyricsLangCs => 'Czech';

  @override
  String get lyricsLangEl => 'Greek';

  @override
  String get lyricsLangFa => 'Persian';

  @override
  String get lyricsLangRo => 'Romanian';

  @override
  String get lyricsLangMs => 'Malay';

  @override
  String get lyricsLangHe => 'Hebrew';

  @override
  String get lyricsLangFi => 'Finnish';

  @override
  String get lyricsLangDa => 'Danish';

  @override
  String get lyricsLangNo => 'Norwegian';

  @override
  String get lyricsLangHu => 'Hungarian';

  @override
  String get lyricsLangCy => 'Welsh';

  @override
  String get lyricsLangSk => 'Slovak';

  @override
  String get lyricsLangSq => 'Albanian';

  @override
  String get lyricsLangHy => 'Armenian';

  @override
  String get lyricsLangEu => 'Basque';

  @override
  String get lyricsLangMy => 'Burmese';

  @override
  String get lyricsLangKa => 'Georgian';

  @override
  String get lyricsLangIs => 'Icelandic';

  @override
  String get lyricsLangMk => 'Macedonian';

  @override
  String get lyricsLangMi => 'Māori';

  @override
  String get lyricsTranslateTitle => 'Translate lyrics';

  @override
  String get lyricsTranslateSettings => 'Translation settings';

  @override
  String get lyricsTranslatePreview => 'Preview';

  @override
  String get lyricsTranslateDisplay => 'How the translation shows';

  @override
  String get lyricsTranslateDisplayUnder => 'Below line';

  @override
  String get lyricsTranslateDisplayReplace => 'Replace line';

  @override
  String get lyricsTranslateRetranslate => 'Translate again';

  @override
  String get lyricsTranslateSection => 'Translation';

  @override
  String get lyricsTranslateSourceAuto => 'Auto-detect';

  @override
  String lyricsTranslateSourceDetected(String language) {
    return '$language · detected';
  }

  @override
  String get lyricsTranslateSourceHint =>
      'Language of the lyrics, detected by the translation service';

  @override
  String get lyricsTranslateSwitch => 'Show translation';

  @override
  String lyricsTranslateTarget(String language) {
    return 'Translate into $language';
  }

  @override
  String get lyricsTranslateNoPluginTitle => 'No translation plugin yet';

  @override
  String get lyricsTranslateNoPluginBody =>
      'Install a translation plugin from the plugin store to translate lyrics.';

  @override
  String get lyricsTranslateOpenStore => 'Open plugin store';

  @override
  String get lyricsTranslateServiceTitle => 'Service';

  @override
  String get lyricsTranslateServiceUnset => 'No service chosen';

  @override
  String get lyricsTranslateServiceGone =>
      'The default service was removed, choose another';

  @override
  String get lyricsTranslateServiceScope => 'Default for every song';

  @override
  String get lyricsTranslateAiTag => 'AI';

  @override
  String get lyricsTranslateTuneTitle => 'AI tuning';

  @override
  String get lyricsTranslatePhoneticSection => 'Transliteration';

  @override
  String get lyricsTranslatePhoneticLanguageHint => 'Language of the lyrics';

  @override
  String get lyricsTranslatePhoneticForSong => 'Transliteration for this song';

  @override
  String get lyricsTranslatePhoneticBothShort => 'Furigana + Romaji';

  @override
  String get lyricsTranslatePhoneticFuriganaShort => 'Furigana';

  @override
  String get lyricsTranslatePhoneticRomajiShort => 'Romaji';

  @override
  String get lyricsTranslatePhoneticPinyinBothShort => 'Above and below';

  @override
  String get lyricsTranslatePhoneticOnDevice => 'On device';

  @override
  String get lyricsTranslatePhoneticOff => 'Transliteration is off';

  @override
  String get lyricsTranslatePhoneticOffDesc =>
      'Turn it on again in Settings › Lyrics › Transliteration';

  @override
  String get lyricsTranslatePhoneticGlobal => 'Default for every song';

  @override
  String lyricsTranslatePhoneticPerSong(String value) {
    return 'This song only · default: $value';
  }

  @override
  String get lyricsTranslatePhoneticStyleTitle => 'Transliteration style';

  @override
  String get lyricsTranslatePhoneticSourceTitle => 'Transliteration source';

  @override
  String get lyricsTranslatePhoneticReset => 'Use the default for this song';

  @override
  String lyricsTranslatePhoneticResetDesc(String value) {
    return 'Back to $value';
  }

  @override
  String get lyricsTranslatePhoneticSaveFailed =>
      'Could not save transliteration choice';

  @override
  String get lyricsTranslateWorking => 'Translating…';

  @override
  String lyricsTranslateWorkingCount(int done, int total) {
    return 'Translating… $done/$total lines';
  }

  @override
  String get lyricsTranslateWorkingAgain => 'Translating again…';

  @override
  String lyricsTranslateWorkingAgainCount(int done, int total) {
    return 'Translating again… $done/$total lines';
  }

  @override
  String get lyricsTranslateCancel => 'Cancel';

  @override
  String lyricsTranslateSame(String language, String service) {
    return 'The lyrics already are in $language (per $service)';
  }

  @override
  String lyricsTranslatePartialTitle(int done, int total) {
    return 'Only $done/$total lines translated';
  }

  @override
  String lyricsTranslatePartialLine(String reason) {
    return 'The rest failed: $reason';
  }

  @override
  String lyricsTranslatePausedTitle(String service) {
    return '$service is paused';
  }

  @override
  String lyricsTranslatePausedLine(String time) {
    return 'The server reports too many requests (429) · Hilody translates again after $time';
  }

  @override
  String lyricsTranslateNetworkTitle(String service) {
    return 'Cannot reach $service';
  }

  @override
  String get lyricsTranslateNetworkLine => 'Network error or timeout';

  @override
  String lyricsTranslateServerTitle(String service) {
    return '$service has an error';
  }

  @override
  String get lyricsTranslateServerLine =>
      'The service\'s server returned an error';

  @override
  String lyricsTranslateQuotaTitle(String service) {
    return '$service is out of quota';
  }

  @override
  String get lyricsTranslateQuotaLine =>
      'This API key has no translations left · wait for the next period or change service';

  @override
  String lyricsTranslateBadKeyTitle(String service) {
    return '$service reports an error';
  }

  @override
  String get lyricsTranslateBadKeyLine => 'The API key is invalid or expired';

  @override
  String lyricsTranslateConfigTitle(String service) {
    return '$service needs to be set up';
  }

  @override
  String lyricsTranslateConfigLine(String fields) {
    return 'Missing: $fields';
  }

  @override
  String get lyricsTranslateInvalidTitle =>
      'The translation has the wrong number of lines';

  @override
  String lyricsTranslateInvalidLine(String service) {
    return '$service returned a different number of lines than the lyrics';
  }

  @override
  String get lyricsTranslateTooLongTitle =>
      'The lyrics are too long to translate';

  @override
  String lyricsTranslateTooLongLine(String service) {
    return 'The lyrics exceed what $service translates in one run';
  }

  @override
  String lyricsTranslateUnsupportedTitle(String service, String language) {
    return '$service does not translate into $language';
  }

  @override
  String get lyricsTranslateUnsupportedLine =>
      'Choose another language or change service';

  @override
  String get lyricsTranslateGoneTitle => 'The translation service was removed';

  @override
  String get lyricsTranslateGoneLine =>
      'Choose another service to keep translating';

  @override
  String get lyricsTranslateUnsetTitle => 'No translation service chosen';

  @override
  String get lyricsTranslateUnsetLine =>
      'The lyrics are sent only after you choose';

  @override
  String lyricsTranslateReasonPaused(String service) {
    return '$service is paused';
  }

  @override
  String lyricsTranslateReasonNetwork(String service) {
    return 'cannot reach $service';
  }

  @override
  String lyricsTranslateReasonServer(String service) {
    return '$service has an error';
  }

  @override
  String lyricsTranslateReasonQuota(String service) {
    return '$service is out of quota';
  }

  @override
  String get lyricsTranslateReasonBadKey => 'the API key is invalid or expired';

  @override
  String lyricsTranslateReasonConfig(String service) {
    return '$service needs to be set up';
  }

  @override
  String get lyricsTranslateReasonInvalid =>
      'the translation had the wrong number of lines';

  @override
  String get lyricsTranslateReasonTooLong =>
      'the lyrics are too long to translate';

  @override
  String lyricsTranslateReasonUnsupported(String service, String language) {
    return '$service does not translate into $language';
  }

  @override
  String get lyricsTranslateReasonGone => 'the service was removed';

  @override
  String get lyricsTranslateReasonNoService => 'no service chosen';

  @override
  String get lyricsTranslateRetry => 'Try again';

  @override
  String get lyricsTranslateConfigure => 'Set up';

  @override
  String get lyricsTranslateChangeService => 'Change service';

  @override
  String get lyricsTranslateChoose => 'Choose';

  @override
  String lyricsTranslateBarOtherLine(String service) {
    return 'Translate again with $service';
  }

  @override
  String get lyricsTranslateBarDiffTitle =>
      'Settings differ from the translation shown';

  @override
  String get lyricsTranslateDiffNote => 'instruction changed';

  @override
  String get lyricsTranslateDiffVersion => 'plugin updated';

  @override
  String lyricsTranslateRetranslated(String name) {
    return 'Translated again · $name';
  }

  @override
  String get lyricsTranslateServicePageTitle => 'Translation service';

  @override
  String get lyricsTranslateServiceSent =>
      'Lyrics, song title and artist are sent to the plugin when translating.';

  @override
  String get lyricsTranslateScopeTitle => 'Apply to';

  @override
  String get lyricsTranslateScopeSong => 'This song';

  @override
  String get lyricsTranslateScopeQueue => 'Queue';

  @override
  String get lyricsTranslateScopeAll => 'Every song';

  @override
  String get lyricsTranslateScopePro =>
      'A service of its own for a song or the queue: a Pro feature';

  @override
  String get lyricsTranslateServiceSection => 'Service';

  @override
  String get lyricsTranslateMoreServices => 'Get more translation plugins';

  @override
  String get lyricsTranslateMoreServicesSub => 'Open plugin store';

  @override
  String get lyricsTranslateTargetTitle => 'Translate into';

  @override
  String get lyricsTranslateTargetApp => 'Follows the app language';

  @override
  String get lyricsTranslateTargetFailed => 'Could not save the language';

  @override
  String get lyricsTranslateModelTitle => 'Model';

  @override
  String get lyricsTranslateStyleTitle => 'Style';

  @override
  String get lyricsTranslateStylePickerTitle => 'Translation style';

  @override
  String get lyricsTranslateNoteTitle => 'Extra instructions';

  @override
  String lyricsTranslateNoteHelper(String plugin) {
    return 'Extra instructions for every song (saved in the settings of $plugin).';
  }

  @override
  String lyricsTranslateSearchHint(int count) {
    return 'Search $count items';
  }

  @override
  String get lyricsTranslateDefaultTag => 'default';

  @override
  String get lyricsTranslateLater => 'Later';

  @override
  String get lyricsTranslateDone => 'Done';

  @override
  String get lyricsTranslateWriteInvalid => 'The value is not valid';

  @override
  String get lyricsTranslateWriteTooLarge => 'The instructions are too long';

  @override
  String get lyricsTranslateWriteUnknown => 'This plugin has no such setting';

  @override
  String get lyricsTranslateWriteFailed => 'Could not save the setting';

  @override
  String lyricsTranslateMenuOn(String language) {
    return 'Translating into $language';
  }

  @override
  String get lyricsTranslateMenuOff => 'Off';

  @override
  String get lyricsTranslateEntryFailed => 'Translation failed';

  @override
  String get lyricsTranslateEntryNoLyrics => 'No lyrics to translate';

  @override
  String get lyricsTranslatePillWorking => 'Translating';

  @override
  String lyricsTranslateToastOn(String language) {
    return 'Translation: $language';
  }

  @override
  String get lyricsTranslateToastOff => 'Translation off';

  @override
  String get lyricsToastLyricsOff => 'Lyrics off for this song';

  @override
  String get lyricsToastLyricsOn => 'Lyrics back on for this song';

  @override
  String get lyricsTranslateEntryHintDesktop =>
      'Right-click or T: turn translation on or off';

  @override
  String lyricsSourceRowRunning(String plugin) {
    return 'Getting lyrics from $plugin…';
  }

  @override
  String get lyricsSourceRowMissed => 'No lyrics for this song';

  @override
  String lyricsSourceRowFailed(String reason) {
    return 'Couldn’t get lyrics · $reason';
  }

  @override
  String get lyricsSourceRowRetry => 'Try again';

  @override
  String get lyricsSourceRowNotAsked => 'Not fetched · tap to fetch';

  @override
  String get lyricsFailShortRateLimited =>
      'the server reports too many requests';

  @override
  String lyricsToastFetched(String plugin) {
    return 'Got lyrics from $plugin';
  }

  @override
  String lyricsNoSourceMissedMessage(String plugin) {
    return '$plugin (the playing source) has no lyrics for this song and no lyrics plugin is installed.';
  }

  @override
  String lyricsStatusNoSourceMissed(String plugin) {
    return '$plugin has no lyrics for this song · no lyrics plugin installed';
  }

  @override
  String get lyricsInstallLyricsPlugin => 'Install a lyrics plugin';

  @override
  String lyricsCreditSource(String plugin) {
    return 'Lyrics: $plugin';
  }

  @override
  String get lyricsReadingCreditOnDevice => 'Transliterated on device';

  @override
  String lyricsReadingCreditBy(String source) {
    return 'Transliterated by $source';
  }

  @override
  String lyricsReadingCreditCombined(String plugin) {
    return 'Transliterated by $plugin + On device';
  }

  @override
  String get lyricsReadingDictNoticeJa =>
      'Kanji has no reading yet: Japanese dictionary not downloaded';

  @override
  String get lyricsReadingDictNoticeZh =>
      'Chinese characters have no reading yet: Chinese dictionary not downloaded';

  @override
  String get lyricsReadingDictDismiss => 'Dismiss';

  @override
  String get lyricsReadingDictDownload => 'Download';

  @override
  String lyricsReadingEnabled(String source) {
    return 'On · $source';
  }

  @override
  String get lyricsReadingOff => 'Off';

  @override
  String get lyricsReadingShow => 'Show transliteration';

  @override
  String get lyricsReadingLanguages => 'By language';

  @override
  String get lyricsReadingLanguagesHint =>
      'Applies to all songs. Change one song in Translate lyrics › Transliteration.';

  @override
  String get lyricsReadingChinese => 'Chinese';

  @override
  String get lyricsReadingJapaneseHint =>
      'Furigana is small kana above kanji. Romaji is a line in Latin letters below the lyrics.';

  @override
  String get lyricsReadingBoth => 'Furigana and Romaji';

  @override
  String get lyricsReadingFurigana => 'Furigana only';

  @override
  String get lyricsReadingRomaji => 'Romaji only';

  @override
  String get lyricsReadingNone => 'No transliteration';

  @override
  String get lyricsReadingPinyinUnder => 'Pinyin below lyrics';

  @override
  String get lyricsReadingPinyinAbove => 'Pinyin above characters';

  @override
  String get lyricsReadingPinyinBoth => 'Above characters and below lyrics';

  @override
  String get lyricsReadingRomaja => 'Romaja below lyrics';

  @override
  String get lyricsReadingSize => 'Transliteration text size';

  @override
  String get lyricsReadingSizeHint =>
      'Sizes the line below the lyrics and the small text above characters on the lyrics screen, Lyrics tab and lyrics card.';

  @override
  String get lyricsReadingSourceSection => 'Source';

  @override
  String get lyricsReadingSource => 'Transliteration source';

  @override
  String get lyricsReadingSourceHint =>
      'When generated on device, lyrics stay on your device.';

  @override
  String get lyricsReadingAuto => 'Automatic';

  @override
  String get lyricsReadingAutoDesc =>
      'Use transliteration supplied with plugin lyrics, or generate it on device when missing';

  @override
  String get lyricsReadingLocal => 'On device only';

  @override
  String get lyricsReadingLocalDesc =>
      'Always generate on device, even when plugin lyrics include transliteration';

  @override
  String get lyricsReadingAi => 'AI plugin';

  @override
  String get lyricsReadingDicts => 'On-device dictionaries';

  @override
  String get lyricsReadingDictHint =>
      'Japanese and Chinese characters need a one-time dictionary download for on-device transliteration. Korean and kana need no dictionary. Download one when Japanese or Chinese lyrics lack transliteration. Hilody prompts you once on the lyrics screen. If you dismiss it, download here when needed.';

  @override
  String get lyricsReadingDictJa => 'Japanese dictionary';

  @override
  String get lyricsReadingDictZh => 'Chinese dictionary';

  @override
  String get lyricsReadingDictKana => 'only kana can be transliterated';

  @override
  String get lyricsReadingDictChinese =>
      'Chinese lyrics have no transliteration';

  @override
  String lyricsReadingDictPromptWaiting(String lang) {
    String _temp0 = intl.Intl.selectLogic(lang, {
      'ja': 'Japanese',
      'other': 'Chinese',
    });
    return 'Waiting to download the $_temp0 dictionary…';
  }

  @override
  String lyricsReadingDictPromptRunning(String lang, int percent) {
    String _temp0 = intl.Intl.selectLogic(lang, {
      'ja': 'Japanese',
      'other': 'Chinese',
    });
    return 'Downloading the $_temp0 dictionary $percent %';
  }

  @override
  String lyricsReadingDictPromptInstalling(String lang) {
    String _temp0 = intl.Intl.selectLogic(lang, {
      'ja': 'Japanese',
      'other': 'Chinese',
    });
    return 'Installing the $_temp0 dictionary…';
  }

  @override
  String get lyricsReadingDictPromptNetworkError =>
      'Couldn\'t download the dictionary. Check your network and try again.';

  @override
  String get lyricsReadingDictReady => 'Downloaded';

  @override
  String get lyricsReadingDictError =>
      'Dictionary unavailable. Try downloading again.';

  @override
  String get lyricsReadingClear => 'Clear saved transliterations';

  @override
  String get lyricsReadingClearDesc =>
      'On-device and plugin transliterations for lyrics you opened. On-device transliterations regenerate when you open the lyrics. The AI plugin has to be asked again for its own.';

  @override
  String get lyricsReadingClearTitle => 'Clear transliterations?';

  @override
  String get lyricsReadingClearMessage =>
      'Transliterations in lyrics you kept will remain. On-device transliterations regenerate when you open the lyrics. Plugin transliterations only return when you search for lyrics again. AI plugin transliterations need the plugin to be asked again.';

  @override
  String get lyricsDiscardTitle => 'Discard search results?';

  @override
  String get lyricsDiscardKeep => 'Stay';

  @override
  String get lyricsDiscardConfirm => 'Discard';

  @override
  String get lyricsReadingAiDesc =>
      'Lyrics are sent to an AI plugin to transliterate';

  @override
  String get lyricsReadingPlugin => 'AI transliteration plugin';

  @override
  String get lyricsReadingPluginSent =>
      'The lyrics are sent to this plugin to transliterate them.';

  @override
  String get lyricsReadingPluginAdd => 'Add an AI plugin';

  @override
  String get lyricsReadingPluginHint =>
      'Choose a plugin to transliterate this song. Until then the lyrics use on-device transliteration.';

  @override
  String get lyricsReadingUnset =>
      'No plugin chosen · using on-device transliteration';

  @override
  String get lyricsReadingRunning => 'Transliterating…';

  @override
  String get lyricsReadingNoCantonese =>
      'The AI plugin can\'t read Cantonese yet';

  @override
  String get lyricsReadingAgain => 'Transliterate again';

  @override
  String get lyricsReadingChangePlugin => 'Change plugin';

  @override
  String lyricsReadingFailRest(String line) {
    return '$line · lyrics use on-device transliteration';
  }

  @override
  String lyricsReadingFailPartial(String line) {
    return '$line · other lines use on-device transliteration';
  }

  @override
  String lyricsReadingPausedLine(String time) {
    return 'The server reports too many requests (429) · you can try again after $time';
  }

  @override
  String get lyricsReadingQuotaLine =>
      'This API key has no requests left · wait for the next period or change plugin';

  @override
  String get lyricsReadingInvalidTitle => 'The transliteration cannot be used';

  @override
  String lyricsReadingInvalidLine(String plugin) {
    return '$plugin returned a transliteration that does not match the lyrics';
  }

  @override
  String get lyricsReadingTooLongTitle =>
      'The lyrics are too long to transliterate';

  @override
  String lyricsReadingTooLongLine(String plugin) {
    return 'The lyrics exceed what $plugin transliterates in one run';
  }

  @override
  String lyricsReadingUnsupportedTitle(String plugin, String language) {
    return '$plugin does not transliterate $language';
  }

  @override
  String get lyricsReadingUnsupportedLine =>
      'Change plugin to transliterate this language';

  @override
  String lyricsReadingDone(String plugin) {
    return 'Transliterated again · $plugin';
  }

  @override
  String get lyricsReadingBarDiffTitle =>
      'Settings differ from the transliteration shown';

  @override
  String lyricsReadingBarModel(String plugin, String from, String to) {
    return 'The saved one used $plugin · $from, now chosen $to';
  }

  @override
  String lyricsStyleUnreadableNote(String skin) {
    return '$skin cannot be read, so lyrics show as a list. They go back to $skin once it can be read.';
  }

  @override
  String get lyricsTranslateNotForAiTitle => 'Cannot translate with AI';

  @override
  String get lyricsReadingNotForAiTitle => 'Cannot add pronunciation with AI';

  @override
  String get pluginsStoreTitle => 'Plugin store';

  @override
  String get pluginsFilterTooltip => 'Filter';

  @override
  String get pluginsFilterDiffersLabel => 'differs from default';

  @override
  String get pluginsMenuTooltip => 'More options';

  @override
  String get pluginsMenuInstallFile => 'Install from file…';

  @override
  String get pluginsMenuInstallLink => 'Install from link…';

  @override
  String pluginsMenuRepositories(int count) {
    return 'Repositories ($count)';
  }

  @override
  String get pluginsMenuRefreshAll => 'Refresh all';

  @override
  String pluginsRefreshingRepos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Refreshing $count repositories…',
      one: 'Refreshing 1 repository…',
    );
    return '$_temp0';
  }

  @override
  String pluginsRefreshedRepos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Refreshed $count repositories.',
      one: 'Refreshed 1 repository.',
    );
    return '$_temp0';
  }

  @override
  String get pluginsRefreshOffline =>
      'Couldn\'t refresh: no network connection';

  @override
  String get pluginsRefreshFailed => 'Couldn\'t refresh any repository.';

  @override
  String get pluginsMenuLogsDesktop => 'Open log folder';

  @override
  String get pluginsSearchHint => 'Search name, author, repository, #type';

  @override
  String get pluginsSearchClear => 'Clear';

  @override
  String pluginsSectionUpdates(int count) {
    return 'Updates ($count)';
  }

  @override
  String pluginsSectionInstalled(int count) {
    return 'Installed ($count)';
  }

  @override
  String pluginsSectionAvailable(int count) {
    return 'Not installed ($count)';
  }

  @override
  String pluginsUpdateAll(int count) {
    return 'Update all ($count)';
  }

  @override
  String get pluginsUpdate => 'Update';

  @override
  String pluginsUpdateTooltip(String name) {
    return 'Update $name';
  }

  @override
  String get pluginsPageSettingsTitle => 'The plugin’s settings';

  @override
  String get pluginsPageRefreshFailed => 'Could not refresh the list';

  @override
  String pluginsInstallTooltip(String name) {
    return 'Install $name';
  }

  @override
  String pluginsRemoveTooltip(String name) {
    return 'Remove $name';
  }

  @override
  String get pluginsAlertLabel => 'Has a problem';

  @override
  String pluginsFreeLimit(String slot, int limit) {
    String _temp0 = intl.Intl.selectLogic(slot, {
      'music':
          'The Free edition installs $limit music source plugins. Remove one to install this.',
      'lyrics':
          'The Free edition installs $limit lyrics plugins. Remove one to install this.',
      'translation':
          'The Free edition installs $limit translation plugins. Remove one to install this.',
      'metadata':
          'The Free edition installs $limit song info plugins. Remove one to install this.',
      'aiChat':
          'The Free edition installs $limit AI chat plugins. Remove one to install this.',
      'other':
          'The Free edition installs $limit plugins of this kind. Remove one to install this.',
    });
    return '$_temp0';
  }

  @override
  String get pluginsKindLyrics => 'Lyrics';

  @override
  String get pluginsKindTranslate => 'Translation';

  @override
  String get pluginsKindStreaming => 'Music source';

  @override
  String get pluginsKindNounLyrics => 'Lyrics plugin';

  @override
  String get pluginsKindNounTranslate => 'Translation plugin';

  @override
  String get pluginsKindNounStreaming => 'Music source plugin';

  @override
  String get pluginsKindNounAiChat => 'AI plugin';

  @override
  String get pluginsKindNounMetadata => 'Metadata plugin';

  @override
  String get pluginsKindHelpLyrics =>
      'Finds lyrics for the song playing, with lines that follow the song.';

  @override
  String get pluginsKindHelpTranslate =>
      'Translates lyrics into the language you choose.';

  @override
  String get pluginsKindHelpStreaming =>
      'Searches and plays music from an online service.';

  @override
  String get pluginsKindAiChat => 'AI chat';

  @override
  String get pluginsKindHelpAiChat =>
      'Connects an AI service you can chat with.';

  @override
  String get pluginsKindWeb => 'Web search';

  @override
  String get pluginsKindNounWeb => 'Web search plugin';

  @override
  String get pluginsKindHelpWeb =>
      'Connects a web search service for the AI assistant.';

  @override
  String get pluginsKindMetadata => 'Metadata';

  @override
  String get pluginsKindHelpMetadata => 'Finds song info to fill in tags.';

  @override
  String get pluginsAuthorUnknown => 'Unknown author';

  @override
  String pluginsFooterNewer(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugins need a newer Hilody',
      one: '1 plugin needs a newer Hilody',
    );
    return '$_temp0';
  }

  @override
  String get pluginsSandboxNote =>
      'Plugins run in a sandbox and choose where they connect. Music and covers may load from other servers.';

  @override
  String get pluginsNoMatch => 'No matching plugins.';

  @override
  String get pluginsClearFilters => 'Clear filters';

  @override
  String get pluginsLoadFailed => 'Couldn\'t read the plugin list.';

  @override
  String get pluginsNoRepoTitle => 'No repository yet';

  @override
  String get pluginsNoRepoBody =>
      'Hilody has no built-in repository. A repository is a list of plugins (a plugins.json file) published by plugin authors.';

  @override
  String get pluginsNoRepoStep1 =>
      'Find the address of the plugins.json file of a repository you trust, usually in the author\'s README. It starts with https://.';

  @override
  String get pluginsNoRepoStep2 =>
      'Press Add repository, paste the address, then press Add.';

  @override
  String get pluginsNoRepoStep3 =>
      'The repository\'s plugins appear here; press Install to read the description before installing.';

  @override
  String get pluginsAddRepository => 'Add repository';

  @override
  String pluginsRepoFailedOne(String name, String reason) {
    return 'Couldn\'t load $name: $reason';
  }

  @override
  String pluginsRepoFailedMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count repositories couldn\'t load',
    );
    return '$_temp0';
  }

  @override
  String pluginsRepoShowingSaved(String time) {
    return 'Showing the list saved at $time.';
  }

  @override
  String get pluginsRetry => 'Try again';

  @override
  String get pluginsOfflineTitle => 'No network connection';

  @override
  String get pluginsOfflineBody =>
      'Showing the list saved last time. Installing and updating need a network.';

  @override
  String get pluginsLoadReasonNetwork => 'network error';

  @override
  String get pluginsLoadReasonNotFound => 'file not found';

  @override
  String get pluginsLoadReasonTooLarge => 'file too large';

  @override
  String get pluginsLoadReasonInvalid => 'not a valid plugin list';

  @override
  String get pluginsLoadReasonBlocked => 'address blocked';

  @override
  String get pluginsLoadReasonStorage => 'could not be saved';

  @override
  String get pluginsFilterTitle => 'Filter';

  @override
  String get pluginsFilterGroupKind => 'Plugin type';

  @override
  String get pluginsFilterKindAll => 'All';

  @override
  String get pluginsFilterGroupState => 'Status';

  @override
  String get pluginsFilterGroupLanguage => 'Language';

  @override
  String get pluginsFilterGroupAuthor => 'Author';

  @override
  String get pluginsFilterGroupRepository => 'Repository';

  @override
  String get pluginsStateInstalled => 'Installed';

  @override
  String get pluginsStateNotInstalled => 'Not installed';

  @override
  String get pluginsStateUpdatable => 'Update available';

  @override
  String pluginsFilterShowing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Showing $count plugins',
      one: 'Showing 1 plugin',
    );
    return '$_temp0';
  }

  @override
  String get pluginsFilterClearAll => 'Reset';

  @override
  String get pluginsFilterDone => 'Done';

  @override
  String get pluginsReposTitle => 'Repositories';

  @override
  String get pluginsReposRefreshAll => 'Refresh all';

  @override
  String pluginsRepoPluginCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugins',
      one: '1 plugin',
    );
    return '$_temp0';
  }

  @override
  String pluginsRepoSkinCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skins',
      one: '1 skin',
    );
    return '$_temp0';
  }

  @override
  String pluginsRepoSkillCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skills',
      one: '1 skill',
    );
    return '$_temp0';
  }

  @override
  String pluginsRepoLastError(String reason) {
    return 'Last load failed: $reason';
  }

  @override
  String pluginsRepoRemoveTooltip(String name) {
    return 'Remove repository $name';
  }

  @override
  String get pluginsReposEmpty => 'No repository yet.';

  @override
  String get pluginsReposFooter =>
      'Removing a repository keeps the plugins installed from it, but they no longer get updates.';

  @override
  String get pluginsAddDialogUrlLabel => 'URL';

  @override
  String get pluginsAddDialogUrlHint => 'https://…/plugins.json';

  @override
  String get pluginsAddDialogHelper =>
      'The address of the repository\'s catalog. Must be https, except for machines on your home network (localhost, 192.168.x…).';

  @override
  String get pluginsAddDialogConfirm => 'Add';

  @override
  String get pluginsAddDialogLoading => 'Loading…';

  @override
  String get pluginsCancel => 'Cancel';

  @override
  String pluginsAddedRepo(String counts, String name) {
    return 'Added $name · $counts';
  }

  @override
  String get pluginsAddErrNeedsHttps => 'Public addresses need https';

  @override
  String get pluginsAddErrInvalidUrl => 'Invalid URL';

  @override
  String get pluginsAddErrDuplicate => 'This repository is already added';

  @override
  String get pluginsAddErrNetwork => 'Couldn\'t load the list: network error';

  @override
  String get pluginsAddErrNotFound => 'No plugin list found at this address';

  @override
  String get pluginsAddErrBadFormat => 'The file is not a valid plugin list';

  @override
  String get pluginsAddErrBlocked => 'This address is blocked';

  @override
  String pluginsAddErrBlockedReason(String reason) {
    return 'This address is blocked: $reason';
  }

  @override
  String get pluginsAddErrStorage => 'Couldn\'t save the repository';

  @override
  String get pluginsAddressUserInfo =>
      'the address must not contain a user name or password';

  @override
  String get pluginsAddressLocalFromPublic =>
      'a public repository must not point to a local address';

  @override
  String get pluginsAddressRefused => 'this address is not allowed';

  @override
  String get pluginsAddressMixed =>
      'the domain points to both local and public addresses';

  @override
  String get pluginsAddressLocalNamePublic =>
      'a local-looking name points to a public address';

  @override
  String pluginsRemoveRepoTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get pluginsRemoveRepoBody =>
      'Everything already installed from this repository is kept, but it will no longer get updates.';

  @override
  String get pluginsRemoveRepoConfirm => 'Remove';

  @override
  String pluginsRemoveRepoFailed(String name) {
    return 'Couldn\'t remove $name';
  }

  @override
  String get pluginsRootAlertLabel => 'A plugin has a problem';

  @override
  String get pluginsPkgClose => 'Close';

  @override
  String get pluginsPkgCheckingTitle => 'Checking the package…';

  @override
  String get pluginsPkgChecking => 'Checking file names and scripts';

  @override
  String pluginsPkgInstallTitle(String name) {
    return 'Install $name?';
  }

  @override
  String pluginsPkgUpdateTitle(String name) {
    return 'Update $name';
  }

  @override
  String pluginsPkgInstallSubtitle(String kind, int version, String author) {
    return '$kind · version $version · $author';
  }

  @override
  String pluginsPkgUpdateSubtitle(String kind, String author) {
    return '$kind · $author';
  }

  @override
  String pluginsPkgAuthorDeclared(String author) {
    return '$author (self-declared)';
  }

  @override
  String pluginsPkgFromRepo(String name) {
    return 'From repository $name';
  }

  @override
  String pluginsPkgFromFile(String name, String size) {
    return 'From file $name · $size';
  }

  @override
  String get pluginsPkgFromLink => 'From link';

  @override
  String get pluginsPkgConsentInstall =>
      'The plugin chooses where it sends data. Only install plugins you trust.';

  @override
  String get pluginsPkgMetadataSends =>
      'When you search for a song\'s info, its title and artist are sent to the plugin\'s service. Your music files and music list stay on your device.';

  @override
  String get pluginsPkgViewOnlySends =>
      'Song titles and artists are sent to your installed playing sources when you play.';

  @override
  String get pluginsPkgFacts => 'Static facts';

  @override
  String get pluginsPkgFactsUpdate =>
      'Static facts · compared with the installed version';

  @override
  String get pluginsFactsHint =>
      'Hilody reads these from the package itself; an AI cannot change them. A plugin can still put together other addresses while it runs.';

  @override
  String get pluginsFactsHosts => 'Addresses seen in the code';

  @override
  String pluginsFactsForeignHost(String host) {
    return '$host (has letters outside a–z)';
  }

  @override
  String get pluginsFactsApis => 'Hilody API used';

  @override
  String get pluginsFactsWebSession => 'signed-in web session';

  @override
  String get pluginsFactsEval => 'eval / new Function / dynamic import';

  @override
  String get pluginsFactsEvalBlocked => 'Blocked when it runs';

  @override
  String get pluginsFactsSize => 'Size';

  @override
  String pluginsFactsSizeLine(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0 · $size';
  }

  @override
  String get pluginsFactsPlain => 'not minified or scrambled';

  @override
  String get pluginsFactsScrambled => 'minified or scrambled';

  @override
  String get pluginsFactsHardToRead => 'Hard to read';

  @override
  String get pluginsFactsAi => 'Comments aimed at an AI';

  @override
  String get pluginsFactsFiles => 'Files changed since the installed version';

  @override
  String pluginsFactsFileAdded(String file) {
    return '$file (new)';
  }

  @override
  String pluginsFactsFileRemoved(String file) {
    return '$file (removed)';
  }

  @override
  String get pluginsFactsNewHosts => 'New addresses';

  @override
  String get pluginsFactsNewApis => 'New permissions';

  @override
  String pluginsFactsMore(int count) {
    return 'Show $count more';
  }

  @override
  String get pluginsFactsLess => 'Show less';

  @override
  String pluginsFactsRest(int count) {
    return 'and $count more';
  }

  @override
  String pluginsFactsHashHeld(String hash) {
    return 'What was checked is the package about to be installed (sha256 $hash), not its repo.';
  }

  @override
  String pluginsFactsHashInstalled(String hash) {
    return 'What was checked is the installed package (sha256 $hash), not its repo.';
  }

  @override
  String get pluginsFactsReading => 'Reading the package…';

  @override
  String get pluginsFactsUnreadable => 'The package cannot be read';

  @override
  String get pluginsFactsNoCompare =>
      'The installed version cannot be read, so there is nothing to compare with.';

  @override
  String pluginsFactsNoFlags(String files) {
    return '$files · no flags';
  }

  @override
  String pluginsFactsFlags(int count, String list) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count flags',
      one: '1 flag',
    );
    return '$_temp0: $list';
  }

  @override
  String get pluginsFactsFlagAi => 'comments aimed at an AI';

  @override
  String get pluginsFactsFlagHard => 'code hard to read';

  @override
  String pluginsFactsInstalled(String name, int version) {
    return '$name · version $version · installed package';
  }

  @override
  String get pluginsPkgAskAi => 'Ask AI about this plugin';

  @override
  String get pluginsPkgAskAiUpdate => 'Ask AI what the new version changes';

  @override
  String get pluginsPkgLater => 'Later';

  @override
  String get pluginsPkgInstall => 'Install';

  @override
  String get pluginsPkgUpdate => 'Update';

  @override
  String get pluginsPkgInstalling => 'Installing…';

  @override
  String get pluginsPkgUpdating => 'Updating…';

  @override
  String pluginsPkgInstalled(String name) {
    return 'Installed $name';
  }

  @override
  String pluginsPkgUpdated(String name, int version) {
    return 'Updated $name to version $version';
  }

  @override
  String pluginsPkgErrDownload(String reason) {
    return 'Couldn’t download the plugin package: $reason';
  }

  @override
  String pluginsPkgErrFile(String reason) {
    return 'Couldn’t read the file: $reason';
  }

  @override
  String get pluginsPkgNothingNetwork =>
      'Check your connection and try again. Nothing has been installed.';

  @override
  String get pluginsPkgNothing => 'Nothing has been installed.';

  @override
  String get pluginsPkgReasonNetwork => 'network error';

  @override
  String get pluginsPkgReasonTimeout => 'timed out';

  @override
  String pluginsPkgReasonStatus(int status) {
    return 'the server answered $status';
  }

  @override
  String get pluginsPkgReasonTooLarge => 'the package is too large';

  @override
  String get pluginsPkgReasonBlocked => 'the address is blocked';

  @override
  String get pluginsPkgReasonInvalidUrl => 'invalid URL';

  @override
  String get pluginsPkgReasonCancelled => 'cancelled';

  @override
  String get pluginsPkgReasonNotZip => 'not a .zip file';

  @override
  String get pluginsPkgReasonFileLarge => 'the file is too large';

  @override
  String get pluginsPkgReasonUnreadable => 'it can’t be read';

  @override
  String get pluginsPkgReasonFileSlow =>
      'the file provider did not answer in time';

  @override
  String get pluginsPkgErrGone =>
      'This plugin is no longer in its repository’s list.';

  @override
  String get pluginsPkgErrUnexpected =>
      'Something went wrong while checking the package. Nothing has been installed.';

  @override
  String get pluginsPkgErrWrite =>
      'The plugin could not be saved on this device. Nothing has changed.';

  @override
  String get pluginsPkgNoticeStale =>
      'The plugin changed while you were looking. Hilody checked the package again: review it before installing.';

  @override
  String get pluginsPkgNoticeExpired =>
      'The package waited too long, so Hilody checked it again.';

  @override
  String get pluginsPkgProTitle => 'Needs Hilody Pro';

  @override
  String get pluginsPkgFilePickerFailed => 'Couldn’t open the file picker.';

  @override
  String get pluginsProblemTitle => 'Can’t install';

  @override
  String pluginsProblemFileBody(String name) {
    return 'The file $name isn’t a valid plugin.';
  }

  @override
  String pluginsProblemPluginBody(String name) {
    return '$name can’t be installed.';
  }

  @override
  String get pluginsProblemReasons => 'Reasons';

  @override
  String get pluginsProblemNewerTitle => 'Needs a newer Hilody';

  @override
  String pluginsProblemNewerBody(String name) {
    return '$name uses a newer plugin API than this Hilody supports. Update Hilody, then install it again.';
  }

  @override
  String pluginsProblemNewerBodyVersion(String name, String version, int max) {
    return '$name uses a newer plugin API than this Hilody supports (apiVersion $version, this version supports up to $max). Update Hilody, then install it again.';
  }

  @override
  String get pluginsReasonTooLarge =>
      'The package, or an entry in it, is too large';

  @override
  String get pluginsReasonNotZip => 'The file isn’t a readable zip package';

  @override
  String pluginsReasonUnsafeEntry(String detail) {
    return 'The package has an unsafe entry name ($detail)';
  }

  @override
  String get pluginsReasonTooManyEntries => 'The package has too many files';

  @override
  String get pluginsReasonMissingManifest =>
      'plugin.json not found at the top of the package';

  @override
  String pluginsReasonInvalidManifest(String detail) {
    return '“$detail” in plugin.json is not valid';
  }

  @override
  String get pluginsReasonInvalidManifestPlain => 'plugin.json is not valid';

  @override
  String pluginsReasonUnknownFormat(String detail) {
    return '$detail: this kind of field is not supported';
  }

  @override
  String get pluginsReasonNeedsNewerApp =>
      'Needs a newer Hilody: the plugin uses a newer plugin API than this version supports';

  @override
  String pluginsReasonMissingScript(String detail) {
    return 'src/$detail not found in the package';
  }

  @override
  String pluginsReasonScriptNotUtf8(String detail) {
    return 'Script $detail is not valid UTF-8';
  }

  @override
  String pluginsReasonScriptError(String detail) {
    return 'Script $detail has an error';
  }

  @override
  String pluginsReasonScriptErrorLine(String detail, int line) {
    return 'Script $detail has an error at line $line';
  }

  @override
  String get pluginsReasonCheckUnavailable =>
      'Hilody can’t check scripts right now (the plugin runtime did not load), so it can’t tell whether the package is valid';

  @override
  String get pluginsReasonSameVersion =>
      'This package is the same version as the installed one.';

  @override
  String get pluginsReasonOlderVersion =>
      'This package is older than the installed version, so it can’t be used.';

  @override
  String get pluginsReasonKindChange =>
      'This package is another kind of plugin than the installed one, or no longer plays music like it, so it can’t be used. Remove the plugin, then install the new one.';

  @override
  String pluginsReasonOtherOrigin(String source) {
    return 'This plugin is already installed from $source. A package from another place can’t replace it: remove the installed plugin, then install again.';
  }

  @override
  String pluginsOriginRepo(String url) {
    return 'repository $url';
  }

  @override
  String pluginsOriginFile(String name) {
    return 'file $name';
  }

  @override
  String get pluginsOriginLink => 'a link';

  @override
  String get pluginsOriginOther => 'another source';

  @override
  String get pluginsMismatchTitle => 'Package doesn’t match the list';

  @override
  String pluginsMismatchBody(String name, String repo) {
    return '$name · Repository: $repo';
  }

  @override
  String get pluginsMismatchDiffs => 'Differences';

  @override
  String get pluginsMismatchKind =>
      'The plugin type of the package differs from the list';

  @override
  String get pluginsMismatchVersion =>
      'The version of the package differs from the list';

  @override
  String get pluginsMismatchSha =>
      'The checksum (sha256) of the package differs from the list';

  @override
  String get pluginsMismatchSize =>
      'The size of the package differs from the list';

  @override
  String get pluginsMismatchHint =>
      'This usually happens when the repository was just updated and its cache has not caught up. Refresh the list and try again in a few minutes. If it still differs, tell the repository owner.';

  @override
  String get pluginsMismatchRetry => 'Refresh and try again';

  @override
  String get pluginsLinkTitle => 'Install from link';

  @override
  String get pluginsLinkLabel => 'Link to the .zip package';

  @override
  String get pluginsLinkHint => 'https://…/plugin.zip';

  @override
  String get pluginsLinkHelper =>
      'Hilody downloads the package and checks it, then shows the install screen. Nothing is installed until you tap Install.';

  @override
  String get pluginsLinkHelperCatalog =>
      'This is a plugin list (plugins.json), not a package. Add it as a repository?';

  @override
  String get pluginsLinkErrInvalid => 'Invalid URL';

  @override
  String get pluginsLinkContinue => 'Continue';

  @override
  String get pluginsLinkAddRepo => 'Add repository';

  @override
  String pluginsUpdateAllRunning(int done, int total) {
    return 'Updating $done / $total…';
  }

  @override
  String pluginsUpdateFailedLine(String reason) {
    return 'Couldn’t update: $reason';
  }

  @override
  String get pluginsUpdateReasonProblems => 'the new package is not valid';

  @override
  String get pluginsUpdateReasonKind =>
      'the new version is another kind or no longer plays music; remove the plugin, then install it';

  @override
  String get pluginsUpdateReasonGone => 'the plugin or its repository is gone';

  @override
  String get pluginsUpdateReasonNoNewer => 'no newer version';

  @override
  String get pluginsUpdateReasonStorage =>
      'it could not be saved on this device';

  @override
  String get pluginsUpdateReasonPro => 'needs Hilody Pro';

  @override
  String get pluginsUpdateReasonOther => 'something went wrong';

  @override
  String pluginsUpdateAllUpdated(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Updated $count plugins',
      one: 'Updated 1 plugin',
    );
    return '$_temp0';
  }

  @override
  String pluginsUpdateAllFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count could not be updated',
      one: '1 could not be updated',
    );
    return '$_temp0';
  }

  @override
  String pluginsRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String pluginsRemoveBy(String author, int version) {
    return '$author · version $version';
  }

  @override
  String get pluginsRemoveWillDelete => 'Will be removed';

  @override
  String get pluginsRemoveCode => 'The plugin’s code';

  @override
  String get pluginsRemoveSettings => 'The plugin’s settings';

  @override
  String get pluginsRemoveConfirm => 'Remove';

  @override
  String pluginsRemoved(String name) {
    return 'Removed $name';
  }

  @override
  String pluginsRemoveFailed(String name) {
    return 'Couldn’t remove $name';
  }

  @override
  String get pluginsPkgLoadingTitle => 'Install plugin';

  @override
  String pluginsUpdatedNoVersion(String name) {
    return 'Updated $name';
  }

  @override
  String get pluginsPageTitle => 'Plugin details';

  @override
  String get pluginsPageLoadFailed => 'Couldn’t read the plugin list';

  @override
  String get pluginsPageGone => 'This plugin is no longer installed.';

  @override
  String get pluginsPageToStore => 'Back to the plugin store';

  @override
  String pluginsPageByline(String author, int version) {
    return '$author · version $version';
  }

  @override
  String pluginsPageUpdateTitle(int version) {
    return 'New version $version';
  }

  @override
  String get pluginsPageUpdateBusy => 'Working';

  @override
  String get pluginsPageRefreshList => 'Refresh the list';

  @override
  String pluginsPageNeedsConfigTitle(String name) {
    return '$name needs to be set up';
  }

  @override
  String pluginsPageNeedsConfigBody(String fields) {
    return 'The plugin can’t run until it has: $fields.';
  }

  @override
  String get pluginsPageOpenConfig => 'Open settings';

  @override
  String get pluginsPageBrokenTitle => 'Couldn’t read the plugin’s package';

  @override
  String get pluginsPageBrokenBody =>
      'The plugin’s folder is missing or damaged, so it doesn’t run. Reinstalling keeps its settings and data.';

  @override
  String get pluginsPageBrokenBodyFile =>
      'The plugin’s folder is missing or damaged, so it doesn’t run. This plugin was installed from a file: remove it and install the file again.';

  @override
  String get pluginsPageReinstall => 'Reinstall';

  @override
  String pluginsPageReinstalled(String name) {
    return 'Reinstalled $name';
  }

  @override
  String pluginsPageReinstallFailed(String reason) {
    return 'Couldn’t reinstall: $reason';
  }

  @override
  String get pluginsPageDetails => 'Details';

  @override
  String get pluginsPageDescription => 'Description';

  @override
  String get pluginsRemoveKeepTranslations =>
      'Saved translations, until you choose “Delete saved translations”';

  @override
  String get pluginsRemoveKeepSongInfo =>
      'Information filled in and saved to songs';

  @override
  String get pluginsPageConnection => 'Connection';

  @override
  String get pluginsPageAbilities => 'What this plugin does';

  @override
  String get pluginsAbilityViewOnly => 'View only';

  @override
  String get pluginsAbilitySearchMusic => 'Search music';

  @override
  String get pluginsAbilityDiscover => 'Discover page';

  @override
  String get pluginsAbilityRadio => 'Radio';

  @override
  String get pluginsAbilitySourceLyrics => 'Lyrics of songs from this source';

  @override
  String get pluginsAbilityFindLyrics => 'Find lyrics';

  @override
  String get pluginsAbilitySynced => 'Line by line';

  @override
  String get pluginsAbilityWordTimed => 'Word by word (karaoke)';

  @override
  String get pluginsAbilityTranslate => 'Translate lyrics';

  @override
  String get pluginsAbilityTranslateAi => 'Translate lyrics with AI';

  @override
  String get pluginsAbilityRomanizeAi => 'Transliterate lyrics with AI';

  @override
  String get pluginsAbilityMetadata => 'Finds song info to fill in tags';

  @override
  String get pluginsAbilityAiChat => 'Connects an AI service you can chat with';

  @override
  String get pluginsAbilityWeb => 'Searches the web for the AI assistant';

  @override
  String get pluginsPageData => 'Data';

  @override
  String get pluginsPageOwnStorage => 'Plugin’s own storage';

  @override
  String get pluginsPageSavedLyrics => 'Lyrics saved from this source';

  @override
  String get pluginsPageTrackCache => 'Track and cover cache';

  @override
  String get pluginsPageLog => 'Log';

  @override
  String get pluginsPageOpen => 'Open';

  @override
  String get pluginsPageBadgeAi => 'AI';

  @override
  String get pluginsRepoAddressCopied => 'Repository address copied';

  @override
  String get pluginsRepoCopyAddress => 'Copy address';

  @override
  String get pluginsCfgReadFailed => 'Couldn’t read the plugin’s settings';

  @override
  String get pluginsCfgRequired => 'This setting is required';

  @override
  String get pluginsCfgNotNumber => 'Enter a number';

  @override
  String get pluginsCfgNotInteger => 'Enter a whole number';

  @override
  String pluginsCfgMin(String min) {
    return 'Must be $min or more';
  }

  @override
  String pluginsCfgMax(String max) {
    return 'Must be $max or less';
  }

  @override
  String pluginsCfgMinLength(String n) {
    return 'Enter at least $n characters';
  }

  @override
  String pluginsCfgMaxLength(String n) {
    return 'Enter at most $n characters';
  }

  @override
  String get pluginsCfgBadUrl =>
      'Enter an https address, or http for a device on your home network';

  @override
  String pluginsCfgTooFew(String n) {
    return 'Choose or add at least $n items';
  }

  @override
  String pluginsCfgTooMany(String n) {
    return 'At most $n items';
  }

  @override
  String get pluginsCfgBadItem => 'One of the items is not valid';

  @override
  String get pluginsCfgBadName =>
      'Enter a name of 1 to 100 characters with no space at either end';

  @override
  String get pluginsCfgDuplicateName => 'Another row already uses this name';

  @override
  String get pluginsCfgRefusedValue =>
      'This setting doesn’t accept that value.';

  @override
  String get pluginsCfgRefusedTooLarge =>
      'The plugin’s settings are too large to save.';

  @override
  String get pluginsCfgRefusedGone =>
      'This setting no longer exists. The plugin may have been removed or changed.';

  @override
  String get pluginsCfgRefusedOther =>
      'Couldn’t save the setting (try again later)';

  @override
  String get pluginsCfgNotChosen => 'Not chosen';

  @override
  String get pluginsCfgNoModel => 'No model';

  @override
  String get pluginsCfgOwnTag => 'Added by you';

  @override
  String get pluginsCfgRemoveModel => 'Remove this model';

  @override
  String get pluginsCfgAddModel => 'Add model…';

  @override
  String get pluginsCfgAddModelTitle => 'Add model';

  @override
  String get pluginsCfgModelNameHint =>
      'Model name, exactly as the server expects it';

  @override
  String get pluginsCfgModelNoteHint =>
      'Note (optional), for example: Ollama at home';

  @override
  String get pluginsCfgAddAndChoose => 'Add and choose';

  @override
  String pluginsCfgMaxChosen(String n) {
    return 'At most $n';
  }

  @override
  String get pluginsCfgAddRow => 'Add';

  @override
  String get pluginsCfgRemoveRow => 'Remove';

  @override
  String get pluginsCfgNameLabel => 'Name';

  @override
  String get pluginsCfgValueLabel => 'Value';

  @override
  String pluginsCfgStepDown(String step) {
    return 'Decrease by $step';
  }

  @override
  String pluginsCfgStepUp(String step) {
    return 'Increase by $step';
  }

  @override
  String pluginsDataStorageValue(int used, int quota) {
    return '$used KB / $quota KB';
  }

  @override
  String get pluginsDataClear => 'Clear';

  @override
  String get pluginsDataClearStorageTooltip => 'Clear the plugin’s own storage';

  @override
  String get pluginsDataClearLyricsTooltip =>
      'Clear the lyrics saved from this source';

  @override
  String get pluginsDataClearStorageTitle => 'Clear the plugin’s own storage?';

  @override
  String get pluginsDataClearStorageBody =>
      'The plugin may need to sign in or be set up again.';

  @override
  String get pluginsDataStorageCleared => 'Own storage cleared';

  @override
  String pluginsDataSavedLyricsValue(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0 · $size';
  }

  @override
  String get pluginsDataSavedLyricsNone => 'None yet';

  @override
  String get pluginsDataClearLyricsTitle =>
      'Clear the lyrics saved from this source?';

  @override
  String get pluginsDataClearLyricsBody =>
      'Lyrics saved from this source will be deleted. Pinned lyrics and .lrc files are kept.';

  @override
  String get pluginsDataLyricsCleared => 'Saved lyrics cleared';

  @override
  String get pluginsDataClearFailed => 'Couldn’t clear the data';

  @override
  String pluginsDataLogSummary(int errors, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      errors,
      locale: localeName,
      other: '$errors errors today',
      one: '1 error today',
    );
    String _temp1 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$total entries',
      one: '1 entry',
    );
    return '$_temp0 · $_temp1';
  }

  @override
  String get pluginsDataLogNoErrors => 'No errors';

  @override
  String pluginsPausedTitle(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes minutes',
      one: '1 minute',
    );
    return 'Paused for $_temp0: the server says too many requests (429)';
  }

  @override
  String pluginsPausedBody(String time) {
    return 'Hilody asks this source again after $time. Other sources still search as usual.';
  }

  @override
  String get pluginsLogsTitle => 'Log';

  @override
  String get pluginsLogsFilterLabel => 'Filter the log';

  @override
  String get pluginsLogsAll => 'All';

  @override
  String get pluginsLogsErrors => 'Errors';

  @override
  String get pluginsLogsCaption =>
      'Every time the plugin fails or writes to the console. Hilody hides the settings values, own storage and tokens it knows of. A plugin can still write other information: look before you share.';

  @override
  String pluginsLogsFooter(String path) {
    return 'Kept for the last 7 days (at most 1 MB per plugin). File: $path';
  }

  @override
  String get pluginsLogsEmpty => 'No entries yet';

  @override
  String get pluginsLogsLoadFailed => 'Couldn’t read the log';

  @override
  String get pluginsLogsOpenFolder => 'Open the log folder';

  @override
  String get pluginsLogsOpenFailed => 'Couldn’t open the log folder';

  @override
  String pluginsLogsShareSoon(String soon) {
    return 'Share · $soon';
  }

  @override
  String get pluginsLogsClear => 'Clear the log';

  @override
  String get pluginsLogsClearTitle => 'Clear the plugin’s log?';

  @override
  String pluginsLogsClearBody(String name) {
    return 'The log entries of $name will be deleted. The plugin is not affected.';
  }

  @override
  String get pluginsLogsCleared => 'Log cleared';

  @override
  String pluginsLogsJobTarget(String job, String target) {
    return '$job · $target';
  }

  @override
  String get pluginsLogsResultOk => 'Console output only';

  @override
  String pluginsLogsResultError(String reason) {
    return 'Error: $reason';
  }

  @override
  String pluginsLogsResultErrorWith(String reason, String message) {
    return 'Error: $reason · $message';
  }

  @override
  String get pluginsLogsKindRateLimited => 'too many requests (429)';

  @override
  String get pluginsLogsKindInvalidResponse => 'invalid response';

  @override
  String get pluginsLogsKindServer => 'server error';

  @override
  String get pluginsLogsKindAuth => 'sign-in needed or wrong key';

  @override
  String get pluginsLogsKindQuota => 'quota used up';

  @override
  String get pluginsLogsKindTimeout => 'timed out';

  @override
  String get pluginsLogsKindMemory => 'out of memory';

  @override
  String get pluginsLogsKindStack => 'code nested too deep';

  @override
  String get pluginsLogsKindOutputTooLarge => 'result too large';

  @override
  String get pluginsLogsKindInternal => 'internal error';

  @override
  String get pluginsLogsKindNetwork => 'network error';

  @override
  String get pluginsLogsKindTls => 'secure connection failed';

  @override
  String get pluginsLogsKindUnavailable => 'no longer on the source';

  @override
  String get pluginsLogsKindUnsupported => 'not supported';

  @override
  String pluginsLogsKindOther(String kind) {
    return '$kind';
  }

  @override
  String pluginsRemoveStorage(int size) {
    return 'Own storage ($size KB)';
  }

  @override
  String get pluginsRemoveLog => 'The plugin’s log';

  @override
  String pluginsRemoveKeepLyrics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'Saved lyrics of $_temp0 and pinned lyrics from this source';
  }

  @override
  String get pluginsRemoveKeepPinned =>
      'Pinned lyrics from this source (if any)';

  @override
  String get pluginsRemoveKeepLrc => 'The .lrc files written next to songs';

  @override
  String get pluginsRemoveKeepSongsAgain =>
      'Songs of this source in playlists, Favorites and history (they cannot play until it is installed again)';

  @override
  String get pluginsRemoveKeepSongs =>
      'Songs of this source in playlists, Favorites and history (they no longer play, even after installing from a file again)';

  @override
  String get pluginsRemoveKeepCovers =>
      'Covers already downloaded for those songs';

  @override
  String get pluginsRemoveKeep => 'Kept';

  @override
  String get pluginsPageConnectionRow => 'Requests at once, spacing';

  @override
  String pluginsReasonSeekbarCode(String detail) {
    return '$detail: a skin cannot contain code';
  }

  @override
  String pluginsReasonAssetMissing(String detail) {
    return '$detail: the package does not contain this file';
  }

  @override
  String pluginsReasonAssetFormat(String detail) {
    return '$detail: not a valid PNG or WebP image';
  }

  @override
  String pluginsReasonAssetAnimated(String detail) {
    return '$detail: animated images are not supported, use a still image';
  }

  @override
  String pluginsReasonAssetExtension(String detail) {
    return '$detail: the file extension does not match the image';
  }

  @override
  String pluginsReasonAssetSize(String detail, int max) {
    return '$detail: the image is too large, at most $max px on each side';
  }

  @override
  String pluginsReasonAssetSizeOver(
    String detail,
    int width,
    int height,
    int max,
  ) {
    return '$detail: the image is $width × $height px, at most $max px on each side';
  }

  @override
  String pluginsReasonAssetSizeZero(String detail) {
    return '$detail: the image has a side of 0 px';
  }

  @override
  String get pluginsReasonAssetPair =>
      'The two pictures of the scene must be the same size.';

  @override
  String pluginsReasonAssetFrames(String detail) {
    return '$detail: the image width does not divide by its number of frames';
  }

  @override
  String pluginsReasonThumbTooLarge(int max, String width, String height) {
    return 'Seek bar thumb is at most $max × $max (package declares $width × $height)';
  }

  @override
  String pluginsReasonAssetOther(String detail) {
    return '$detail: the image cannot be used';
  }

  @override
  String pluginsReasonAssetLottie(String detail, String reason) {
    String _temp0 = intl.Intl.selectLogic(reason, {
      'format': 'is not valid Lottie JSON or is over 256 KB',
      'depth': 'is nested more than 32 levels deep',
      'nodes': 'has more than 20,000 values',
      'frameRate': 'needs a frame rate of 1 to 60',
      'duration': 'must run 1 to 300 frames',
      'canvas': 'needs a width and height of 1 to 1024',
      'threeD': 'uses 3D layers, which are not supported',
      'assets': 'uses images, precompositions, fonts or text, which are not supported',
      'layers': 'must have 1 to 20 layers',
      'layerType': 'uses a layer type that is not supported (only shape and null layers)',
      'matte': 'uses mattes, which are not supported',
      'effects': 'uses layer effects, which are not supported',
      'expression': 'uses expressions, which are not supported',
      'shape': 'uses a shape type that is not supported (repeaters and merges included)',
      'starPoints': 'has a star with more than 64 points',
      'layerIndex': 'needs unique whole-number layer indexes',
      'parent': 'has a layer whose parent does not exist',
      'parentCycle': 'has layers that are each other\'s parent',
      'recolor':
          'names more than 8 recolor groups, or a group it does not have',
      'paused': 'has a paused frame outside the animation',
      'slots': 'uses slots, which are not supported',
      'dash': 'uses dashed strokes, which are not supported',
      'gradient': 'has a gradient with more than 16 stops',
      'key': 'has a setting this app does not know',
      'number': 'has a number that is too large',
      'easing': 'has a keyframe easing that is too extreme, or more than 64 different easings',
      'decode': 'could not be read as a Lottie animation',
      'other': 'breaks a limit',
    });
    return '$detail: this Lottie file $_temp0';
  }

  @override
  String get pluginsRemoveSeekBars => 'Seek bar goes back to Bars.';

  @override
  String get pluginsRemoveSeekStar => '★ goes back to Flat bar.';

  @override
  String pluginsDataSavedLyricsMisses(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'None yet · $_temp0 without lyrics';
  }

  @override
  String get pluginsSuggestTitle => 'Suggested';

  @override
  String get pluginsSuggestCaption =>
      'Hilody only suggests. It never adds a repository by itself.';

  @override
  String get pluginsSuggestByHilody => 'By Hilody';

  @override
  String get pluginsSuggestThirdParty => 'Third party';

  @override
  String get pluginsSuggestPlugins => 'plugins';

  @override
  String get pluginsSuggestSkins => 'skins';

  @override
  String get pluginsSuggestSkills => 'skills';

  @override
  String pluginsSuggestAdd(String name) {
    return 'Add repository $name';
  }

  @override
  String get pluginsNoRepoWithPlugins => 'No repository with plugins yet';

  @override
  String get pluginsWebClose => 'Close';

  @override
  String get pluginsWebReload => 'Reload';

  @override
  String get pluginsWebStop => 'Stop loading';

  @override
  String get pluginsWebAddress => 'Page address';

  @override
  String pluginsWebAddressTap(String url) {
    return 'Page address: $url, tap to edit';
  }

  @override
  String get pluginsWebLoading => 'Loading the page';

  @override
  String get pluginsWebBadAddress => 'Not a valid address';

  @override
  String get pluginsWebHttpsOnly => 'Hilody opens https pages only';

  @override
  String get pluginsWebBack => 'Back';

  @override
  String get pluginsWebFailedTitle => 'Can’t open the page';

  @override
  String pluginsWebFailedBody(String host) {
    return '$host is not answering. Try again later, or open it in the browser.';
  }

  @override
  String get pluginsWebOfflineTitle => 'No network.';

  @override
  String get pluginsWebOfflineBody =>
      'Web pages need a network. Music on this device still plays from the Library.';

  @override
  String get pluginsWebUnsafeTitle => 'Connection is not secure';

  @override
  String pluginsWebUnsafeBody(String host) {
    return 'The certificate of $host is not valid, so Hilody does not open this page.';
  }

  @override
  String get pluginsWebUnavailableBody =>
      'Android System WebView is missing or turned off on this device.';

  @override
  String get pluginsWebOpenBrowser => 'Open in browser';

  @override
  String get pluginsWebOpenBrowserFailed => 'Couldn’t open the browser';

  @override
  String get pluginsWebPageGone => 'The web page hit an error and was closed';

  @override
  String get pluginsWebDialogBlock => 'Block dialogs';

  @override
  String get pluginsWebDialogClose => 'Close';

  @override
  String get pluginsWebDialogAccept => 'Accept';

  @override
  String get pluginsWebDownloadTitle => 'Open in browser?';

  @override
  String pluginsWebDownloadBody(String host) {
    return 'Hilody does not download files in the app. Open the download link from $host in the browser.';
  }

  @override
  String get pluginsWebMenu => 'Options';

  @override
  String get pluginsWebCopyLink => 'Copy link';

  @override
  String get pluginsWebLinkCopied => 'Link copied';

  @override
  String get pluginsWebShare => 'Share link';

  @override
  String get pluginsWebClear => 'Clear website data';

  @override
  String get pluginsWebClearTitle => 'Clear website data?';

  @override
  String get pluginsWebClearBody =>
      'Removes the cookies and sign-in data of every page opened in Hilody. You will be signed out of those sites. Music and plugin settings do not change.';

  @override
  String get pluginsWebClearConfirm => 'Clear';

  @override
  String get pluginsWebCleared => 'Website data cleared';

  @override
  String get pluginsWebClearFailed => 'Couldn’t clear website data';

  @override
  String get pluginsWebOpenInHilody => 'Open in Hilody';

  @override
  String get pluginsWebCannotOpen => 'Hilody cannot open this page';

  @override
  String get pluginsWebSourceLocked =>
      'This source is locked in the Free version';

  @override
  String get pluginsWebPickTitle => 'Open with which plugin?';

  @override
  String pluginsWebPickCaption(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count installed plugins take this link',
      one: '$count installed plugin takes this link',
    );
    return '$_temp0';
  }

  @override
  String get pluginsWebOpenInApp => 'Open in app';

  @override
  String get pluginsWebSession => 'Use the signed-in account';

  @override
  String pluginsWebSessionHost(String host) {
    return 'Uses the cookies of $host';
  }

  @override
  String get pluginsCookie => 'Cookie';

  @override
  String pluginsCookieCount(String host, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cookies',
      one: '1 cookie',
    );
    return '$host · $_temp0';
  }

  @override
  String pluginsCookieNone(String host) {
    return '$host · None yet';
  }

  @override
  String get pluginsCookieHint => 'name=value; name=value';

  @override
  String get pluginsCookieFormat => 'Use name=value, separated by ;';

  @override
  String get pluginsCookieClearAll => 'Clear all';

  @override
  String get pluginsCookieSave => 'Save';

  @override
  String get pluginsCookieClearTitle => 'Clear all cookies?';

  @override
  String pluginsCookieClearBody(String host) {
    return 'You may be signed out of $host.';
  }

  @override
  String get pluginsCookieFailed => 'Couldn\'t change every cookie';

  @override
  String get pluginsCookieReadFailed => 'Couldn\'t read the cookies';

  @override
  String get pluginsWebForward => 'Forward';

  @override
  String pluginsWebShowBars(String host) {
    return 'Show the toolbar, $host';
  }

  @override
  String get pluginsWebShareFailed => 'Couldn’t open the share sheet';

  @override
  String get pluginsWebMinimise => 'Minimise';

  @override
  String get pluginsWebTapReload => 'Tap to reload';

  @override
  String get pluginsWebClosePage => 'Close the web page';

  @override
  String get fontsBuiltInTitle => 'Built in';

  @override
  String get fontsBuiltInHint =>
      'Chinese, Korean and Japanese characters and emoji always use the system font.';

  @override
  String get fontsDefaultSuffix => ' · default';

  @override
  String get fontsSystemFont => 'System font';

  @override
  String get fontsChanged => 'Font changed';

  @override
  String fontsUseFailed(String name) {
    return 'Couldn\'t use the font $name.';
  }

  @override
  String get fontsCatalogTitle => 'Online fonts';

  @override
  String get fontsCatalogHint =>
      'Download once, then use without a connection.';

  @override
  String fontsDownloadTooltip(String name) {
    return 'Download $name';
  }

  @override
  String fontsDeleteTooltip(String name) {
    return 'Delete $name';
  }

  @override
  String get fontsDownloaded => 'Font downloaded';

  @override
  String get fontsDeleted => 'Font deleted (you can download it again)';

  @override
  String fontsDownloadFailed(String name) {
    return 'Couldn\'t download the font $name. Check your connection and try again.';
  }

  @override
  String get fontsCustomTitle => 'Custom';

  @override
  String get fontsCustomHint => 'Fonts you import from a .ttf or .otf file.';

  @override
  String get fontsImportRow => 'Import font';

  @override
  String get fontsImportRowDialog => 'Import font…';

  @override
  String get fontsImportTitle => 'Import font';

  @override
  String get fontsImportBody =>
      'Only import fonts you have the right to use. Hilody copies the .ttf / .otf file into the app\'s data folder.';

  @override
  String get fontsImportPick => 'Choose file…';

  @override
  String fontsImported(String name) {
    return 'Imported “$name” · tap to use';
  }

  @override
  String get fontsImportTooLarge =>
      'The font file is too large (20 MB at most).';

  @override
  String get fontsImportInvalid => 'This file is not a .ttf or .otf font.';

  @override
  String get fontsImportFileTypes => 'Fonts';

  @override
  String fontsRemoveTitle(String name) {
    return 'Delete the font “$name”?';
  }

  @override
  String get fontsRemoveBody =>
      'The imported font file is deleted from Hilody. To use it again you have to import it again.';

  @override
  String get fontsRemoveConfirm => 'Delete';

  @override
  String get fontsRemoved => 'Font deleted';

  @override
  String fontsDeleteFailed(String name) {
    return 'Couldn\'t delete the font $name';
  }

  @override
  String get aiChatPlayContextLabel => 'AI assistant';

  @override
  String get aiChatNewTitle => 'New conversation';

  @override
  String get aiChatActionNewChat => 'New chat';

  @override
  String get aiChatMenuTooltip => 'Chat options';

  @override
  String get aiChatMenuHistory => 'Chat history';

  @override
  String get aiChatMenuRename => 'Rename';

  @override
  String get aiChatMenuDelete => 'Delete this conversation';

  @override
  String get aiChatMenuSettings => 'AI settings';

  @override
  String get aiChatRenameField => 'Conversation name';

  @override
  String get aiChatRenameSave => 'Save name';

  @override
  String get aiChatCloseMobile => 'Close chat';

  @override
  String get aiChatMinimise => 'Minimise';

  @override
  String get aiChatClosePanel => 'Close panel (Ctrl+J)';

  @override
  String get aiChatDeleteTitle => 'Delete this conversation?';

  @override
  String get aiChatDeleteBody =>
      'Its messages and attached images are removed from this device. This cannot be undone.';

  @override
  String get aiChatDeleteConfirm => 'Delete';

  @override
  String get aiChatDeleted => 'Conversation deleted';

  @override
  String get aiChatEmptyTitle => 'What do you want to ask about your music?';

  @override
  String get aiChatEmptyBody =>
      'The AI can read your library, the playing song, lyrics and the queue through the tools you turn on in Settings.';

  @override
  String get aiChatGuideTitle => 'Choose an AI service';

  @override
  String get aiChatGuideBody =>
      'Hilody has no AI server of its own. You use your own service; data goes straight to it.';

  @override
  String get aiChatGuideCloudTitle => 'Cloud service';

  @override
  String get aiChatGuideCloudBody =>
      'Install an AI plugin, then enter your API key (kept in the plugin\'s settings).';

  @override
  String get aiChatGuideCloudAction => 'Open the AI plugin store';

  @override
  String get aiChatGuideCloudActionShort => 'Open store';

  @override
  String get aiChatGuideFoot =>
      'Installing a plugin lets it choose where it sends data. The chat does not ask again.';

  @override
  String get aiChatCopy => 'Copy';

  @override
  String get aiChatStopped => 'Stopped';

  @override
  String get aiChatAnswering => 'Answering';

  @override
  String aiChatToolRunning(String name) {
    return 'Running: $name';
  }

  @override
  String get aiChatToolParams => 'Parameters';

  @override
  String get aiChatToolResult => 'Result';

  @override
  String aiChatPluginSwitch(String plugin, String model) {
    return 'From here on: $plugin · $model';
  }

  @override
  String aiChatPluginSwitchNoModel(String plugin) {
    return 'From here on: $plugin';
  }

  @override
  String get aiChatJumpToEnd => 'Jump to the end';

  @override
  String get aiChatMessagesError => 'Could not load this conversation.';

  @override
  String get aiChatMessagesRetry => 'Try again';

  @override
  String get aiChatTrackMenu => 'Song menu';

  @override
  String get aiChatToolPlayTracks => 'Play songs';

  @override
  String get aiChatToolQueueTracks => 'Add to queue';

  @override
  String get aiChatToolRemoveFromQueue => 'Remove from queue';

  @override
  String get aiChatToolListPlaylists => 'List playlists';

  @override
  String get aiChatToolGetPlaylistTracks => 'Playlist songs';

  @override
  String get aiChatToolGetLyrics => 'Lyrics';

  @override
  String get aiChatToolGetListeningStats => 'Listening stats';

  @override
  String get aiChatToolCreatePlaylist => 'Create playlist';

  @override
  String get aiChatToolAddToPlaylist => 'Add to playlist';

  @override
  String get aiChatToolRemoveFromPlaylist => 'Remove from playlist';

  @override
  String get aiChatToolGetNowPlaying => 'Now playing';

  @override
  String get aiChatToolGetQueue => 'Queue';

  @override
  String aiChatToolSummaryList(int shown, int total) {
    final intl.NumberFormat shownNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String shownString = shownNumberFormat.format(shown);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$shownString / $totalString songs';
  }

  @override
  String aiChatToolSummaryListMore(int shown, int total) {
    final intl.NumberFormat shownNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String shownString = shownNumberFormat.format(shown);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$shownString / $totalString songs · the AI can look further';
  }

  @override
  String aiChatToolSummaryCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String aiChatToolSummaryItems(int shown, int total) {
    final intl.NumberFormat shownNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String shownString = shownNumberFormat.format(shown);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$shownString / $totalString items';
  }

  @override
  String aiChatToolSummaryItemsMore(int shown, int total) {
    final intl.NumberFormat shownNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String shownString = shownNumberFormat.format(shown);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$shownString / $totalString items · the AI can look further';
  }

  @override
  String aiChatToolSummaryItemsCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String aiChatToolSummaryOverview(int songs, int albums, int artists) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);
    final intl.NumberFormat albumsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String albumsString = albumsNumberFormat.format(albums);
    final intl.NumberFormat artistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String artistsString = artistsNumberFormat.format(artists);

    String _temp0 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$songsString songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      albums,
      locale: localeName,
      other: '$albumsString albums',
      one: '1 album',
    );
    String _temp2 = intl.Intl.pluralLogic(
      artists,
      locale: localeName,
      other: '$artistsString artists',
      one: '1 artist',
    );
    return '$_temp0 · $_temp1 · $_temp2';
  }

  @override
  String get aiChatToolSummaryDone => 'Done';

  @override
  String get aiChatToolSearchLibrary => 'Search the library';

  @override
  String get aiChatToolGetLibraryOverview => 'Library overview';

  @override
  String get aiChatToolGetTrackInfo => 'Song info';

  @override
  String get aiChatComposerLabel => 'Message';

  @override
  String get aiChatComposerHint => 'Ask about your music… (@ song, / skill)';

  @override
  String get aiChatMentionListLabel => 'Choose context';

  @override
  String get aiChatMentionListTitle => 'Context';

  @override
  String aiChatMentionListTitleQuery(String query) {
    return 'Context · “@$query”';
  }

  @override
  String get aiChatMentionEmpty =>
      'Play a song, open an album or select a few songs to bring them in here.';

  @override
  String aiChatMentionNowPlaying(String title) {
    return 'Now playing · $title';
  }

  @override
  String aiChatMentionSelected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs selected',
      one: '$count song selected',
    );
    return '$_temp0';
  }

  @override
  String get aiChatMentionAlbum => 'Open album';

  @override
  String get aiChatMentionArtist => 'Open artist';

  @override
  String get aiChatMentionGenre => 'Open genre';

  @override
  String get aiChatMentionLanguage => 'Open language';

  @override
  String get aiChatMentionPlaylist => 'Open playlist';

  @override
  String get aiChatComposerHintLocked => 'Choose a plugin to continue…';

  @override
  String get aiChatSend => 'Send';

  @override
  String get aiChatStop => 'Stop';

  @override
  String get aiChatStopTools =>
      'Stop (the running tool finishes, later ones do not run)';

  @override
  String get aiChatPluginGone => 'Plugin removed · choose another';

  @override
  String aiChatPermissionLabel(String mode) {
    return 'Permission: $mode';
  }

  @override
  String get aiChatPermissionReadOnly => 'Read only';

  @override
  String get aiChatPermissionAsk => 'Ask first';

  @override
  String get aiChatPermissionAuto => 'Automatic';

  @override
  String get aiChatPermissionReadOnlyHint =>
      'Reads and suggests, never changes data';

  @override
  String get aiChatPermissionAskHint => 'Asks before changing anything';

  @override
  String get aiChatPermissionAutoHint => 'Makes changes without asking';

  @override
  String get aiChatModelNeeded => 'Choose a model';

  @override
  String get aiChatModelCustom => 'Custom';

  @override
  String get aiChatCapVision => 'Images';

  @override
  String get aiChatCapTools => 'Tools';

  @override
  String aiChatCapUnavailable(String cap) {
    return '$cap: unavailable';
  }

  @override
  String get aiChatOptionsTitle => 'Options for this chat';

  @override
  String get aiChatOptionsModel => 'Model';

  @override
  String get aiChatOptionsPickService => 'Choose an AI service';

  @override
  String get aiChatPluginPickerTitle => 'AI service';

  @override
  String aiChatModelPickerTitle(String plugin) {
    return 'Model · $plugin';
  }

  @override
  String get aiChatModelPickerCaption => 'Applies from the next message.';

  @override
  String get aiChatPluginPickerCaption =>
      'Applies from the next message. History stays as it is.';

  @override
  String get aiChatPluginPickerAdd => 'Add an AI service…';

  @override
  String get aiChatPluginHasKey => 'API key set';

  @override
  String get aiChatPluginReady => 'Ready';

  @override
  String get aiChatPluginNeedsKey => 'Needs an API key';

  @override
  String get aiChatPluginNeedsModel => 'No model chosen';

  @override
  String get aiChatPluginNeedsConfig => 'Needs setup';

  @override
  String get aiChatNoticeDismiss => 'Dismiss';

  @override
  String get aiChatActionOpenPluginSettings => 'Open plugin settings';

  @override
  String get aiChatActionPickModel => 'Choose a model';

  @override
  String get aiChatActionPickPlugin => 'Choose a plugin';

  @override
  String get aiChatActionFindLyrics => 'Find lyrics for this song';

  @override
  String get aiChatActionSendShort => 'Send the short version';

  @override
  String aiChatNoticeNeedsKey(String plugin) {
    return '$plugin needs an API key';
  }

  @override
  String get aiChatNoticeNeedsModel => 'No model chosen';

  @override
  String aiChatNoticeNeedsConfig(String fields) {
    return 'Fill in $fields';
  }

  @override
  String get aiChatNoticeRemoved => 'This chat\'s plugin was removed';

  @override
  String get aiChatNoticeReinstalled =>
      'This chat\'s plugin was installed again';

  @override
  String get aiChatNoticeMissingLyrics => 'The playing song has no lyrics';

  @override
  String get aiChatNoticeMissingPlaying => 'Nothing is playing';

  @override
  String get aiChatNoticeMissingQueue => 'The queue is empty';

  @override
  String aiChatNoticeGroupOff(String group) {
    return '“$group” is off';
  }

  @override
  String aiChatNoticeLeftoverInput(String variable) {
    return 'Type something in $variable';
  }

  @override
  String aiChatNoticeChipUnavailable(String chip) {
    return 'Could not get the data of $chip';
  }

  @override
  String get aiChatNoticeOversize => 'The content is too long to send';

  @override
  String get aiChatNoticeOversizeQueue => 'The queue is too long to send';

  @override
  String aiChatActionSendShortQueue(int count) {
    return 'Send only $count songs';
  }

  @override
  String get aiChatNoticeSendFailed => 'The message was not saved';

  @override
  String get aiChatChipNowPlaying => 'Now playing';

  @override
  String aiChatChipNowPlayingNamed(String title) {
    return 'Now playing: $title';
  }

  @override
  String get aiChatChipSong => 'Song';

  @override
  String aiChatChipSongs(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '$count song',
    );
    return '$_temp0';
  }

  @override
  String aiChatChipAlbum(String label) {
    return 'Album: $label';
  }

  @override
  String aiChatChipArtist(String label) {
    return 'Artist: $label';
  }

  @override
  String aiChatChipGenre(String label) {
    return 'Genre: $label';
  }

  @override
  String aiChatChipLanguage(String label) {
    return 'Language: $label';
  }

  @override
  String aiChatChipPlaylist(String label) {
    return 'Playlist: $label';
  }

  @override
  String get aiChatGroupNowPlaying => 'Now playing';

  @override
  String get aiChatGroupTrackInfo => 'Song info';

  @override
  String get aiChatGroupPlaylists => 'Playlists';

  @override
  String get aiChatGroupLyrics => 'Lyrics';

  @override
  String get aiChatGroupQueue => 'Queue';

  @override
  String get aiChatVarListLabel => 'Insert a variable';

  @override
  String get aiChatVarListTitle =>
      'Insert a variable · the app fills it when you send';

  @override
  String get aiChatPromptsLabel => 'Saved prompts';

  @override
  String get aiChatPromptNoPlaying => 'Nothing is playing';

  @override
  String get aiChatPromptEmptyQueue => 'The queue is empty';

  @override
  String get aiChatCardAllow => 'Allow';

  @override
  String get aiChatCardDeny => 'Decline';

  @override
  String get aiChatCardView => 'View';

  @override
  String get aiChatCardOpenQueue => 'Open queue';

  @override
  String get aiChatCardReplayQueue => 'Play the old queue again';

  @override
  String get aiChatCardReplayQueueShort => 'Restore';

  @override
  String aiChatCardRetryIn(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds',
      one: '1 second',
    );
    return 'Try again in $_temp0';
  }

  @override
  String aiChatCardRetryInMinutes(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes minutes',
      one: '1 minute',
    );
    return 'Try again in $_temp0';
  }

  @override
  String aiChatCardRetryInMinutesSeconds(int minutes, int seconds) {
    return 'Try again in $minutes min $seconds s';
  }

  @override
  String aiChatCardRetryAt(String time) {
    return 'Try again at $time';
  }

  @override
  String get aiChatCardCanRetry => 'You can try again now';

  @override
  String aiChatCardAddedFold(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0 added';
  }

  @override
  String aiChatCardRemovedFold(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0 removed';
  }

  @override
  String aiChatCardOldQueueFold(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'Old queue · $_temp0';
  }

  @override
  String aiChatCardMoreTracks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '+$_temp0';
  }

  @override
  String aiChatCardTrackList(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String get aiChatCardTrackGone => 'No longer in the library';

  @override
  String aiChatActCreatePlaylist(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'create playlist “$name” · $_temp0';
  }

  @override
  String aiChatActAddToPlaylist(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'add $_temp0 to a playlist';
  }

  @override
  String aiChatActAddToPlaylistNamed(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'add $_temp0 to playlist “$name”';
  }

  @override
  String aiChatActRemoveFromPlaylist(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'remove $_temp0 from a playlist';
  }

  @override
  String aiChatActRemoveFromPlaylistNamed(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'remove $_temp0 from playlist “$name”';
  }

  @override
  String aiChatActPlay(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'play $_temp0';
  }

  @override
  String aiChatActQueue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'add $_temp0 to the queue';
  }

  @override
  String aiChatActRemoveFromQueue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return 'remove $_temp0 from the queue';
  }

  @override
  String get aiChatGroupPlay => 'Playback control';

  @override
  String get aiChatGroupQueueEdit => 'Queue edits';

  @override
  String get aiChatGroupPlaylistCreate => 'Playlist creation';

  @override
  String get aiChatGroupPlaylistEdit => 'Playlist edits';

  @override
  String aiChatCardNeedsAllow(String tool) {
    return '$tool · needs your OK';
  }

  @override
  String get aiChatCardAllowedByUser => 'You allowed it';

  @override
  String get aiChatCardAutomatic => 'Automatic';

  @override
  String aiChatCardDoneTitle(String action) {
    return 'Done: $action';
  }

  @override
  String get aiChatCardOldQueueReplaced => 'the old queue was replaced';

  @override
  String aiChatCardGoneFromQueue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0 already gone from the queue';
  }

  @override
  String aiChatCardGoneFromPlaylist(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0 already gone from the playlist';
  }

  @override
  String aiChatCardNotInLibrary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs',
      one: '1 song',
    );
    return '$_temp0 not in the library';
  }

  @override
  String get aiChatCardDenied => 'Declined';

  @override
  String get aiChatCardDeniedByNewMessage =>
      'Declined (you sent another message)';

  @override
  String get aiChatCardDeniedNotAllowed => 'Declined: no longer allowed';

  @override
  String get aiChatCardExpired => 'Expired';

  @override
  String get aiChatCardSkippedStopped => 'Not run: you stopped it';

  @override
  String get aiChatCardSkipped => 'Not run';

  @override
  String aiChatCardNothingChanged(String action) {
    return '$action · nothing changed';
  }

  @override
  String get aiChatCardExpiredWhy =>
      'The card waited over 24 hours. Ask the AI again if you still want it.';

  @override
  String get aiChatCardWhyReadOnly =>
      'You switched this chat to Read-only before this ran.';

  @override
  String get aiChatCardWhyGroupOff =>
      'You turned this tool group off before this ran.';

  @override
  String get aiChatCardWhyPluginChanged =>
      'This chat\'s plugin changed before this ran.';

  @override
  String get aiChatCardWhyModelChanged =>
      'This chat\'s model changed before this ran.';

  @override
  String get aiChatCardWhyChangedAfterAllow =>
      'This changed after you allowed it, so Hilody did not run it.';

  @override
  String get aiChatCardWhyNotAsked => 'Your message did not ask for this tool.';

  @override
  String get aiChatCardWhyNotAllowed => 'This is no longer allowed to run.';

  @override
  String get aiChatCardWhyTooLarge => 'This chat grew too long to send.';

  @override
  String get aiChatCardWhyLimit =>
      'The AI reached its change limit for this message.';

  @override
  String get aiChatCardWhyInterrupted =>
      'An earlier action in this turn was interrupted.';

  @override
  String get aiChatCardWhyClosed =>
      'This turn was interrupted when Hilody closed.';

  @override
  String aiChatCardUnknownTitle(String action) {
    return 'Result unknown: $action';
  }

  @override
  String get aiChatCardUnknownClosed =>
      'Hilody was closed while this was running, so it is not known whether it finished.';

  @override
  String get aiChatCardUnknownTimedOut =>
      'This took too long, so it is not known whether it finished.';

  @override
  String get aiChatCardUnknownInterrupted =>
      'This action was interrupted, so it is not known whether it finished.';

  @override
  String get aiChatCardLookQueue =>
      'Check the queue before asking the AI to do it again.';

  @override
  String get aiChatCardLookPlaylist =>
      'Check the playlist before asking the AI to do it again.';

  @override
  String get aiChatCardLimitTitle =>
      'The AI reached its change limit for this message';

  @override
  String aiChatCardLimitBody(int removed, int added) {
    String _temp0 = intl.Intl.pluralLogic(
      removed,
      locale: localeName,
      other: '$removed songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      added,
      locale: localeName,
      other: '$added songs',
      one: '1 song',
    );
    return 'One message may remove at most $_temp0 and add at most $_temp1. Send a new message to continue.';
  }

  @override
  String aiChatCardLimitBodyAction(int removed, int added, String action) {
    String _temp0 = intl.Intl.pluralLogic(
      removed,
      locale: localeName,
      other: '$removed songs',
      one: '1 song',
    );
    String _temp1 = intl.Intl.pluralLogic(
      added,
      locale: localeName,
      other: '$added songs',
      one: '1 song',
    );
    return 'One message may remove at most $_temp0 and add at most $_temp1. “$action” did not run. Send a new message to continue.';
  }

  @override
  String get aiChatErrPluginFallback => 'Plugin';

  @override
  String get aiChatErrNetworkTitle => 'Could not reach the server';

  @override
  String get aiChatErrNetworkBody =>
      'Check your connection and try again. Your message is still here.';

  @override
  String aiChatErrRateTitle(String plugin) {
    return '$plugin is limiting requests';
  }

  @override
  String get aiChatErrRateBody =>
      'The plugin reported error 429 (too many requests). When the countdown ends, tap Try again; Hilody never resends on its own.';

  @override
  String get aiChatErrRateBodyNoClock =>
      'The plugin reported error 429 (too many requests). Wait a moment, then tap Try again; Hilody never resends on its own.';

  @override
  String get aiChatErrBusyTitle => 'The previous turn has not stopped yet';

  @override
  String get aiChatErrBusyBody =>
      'Hilody is still finishing the previous answer. Try again in a moment.';

  @override
  String get aiChatErrBusyStuckTitle =>
      'The previous turn still has not stopped';

  @override
  String get aiChatErrBusyStuckBody =>
      'Tried 3 times and the previous turn has not ended. Restart Hilody and try again.';

  @override
  String aiChatErrKeyTitle(String plugin) {
    return '$plugin did not accept the API key';
  }

  @override
  String get aiChatErrKeyBody =>
      'The API key is wrong or was revoked. Fix it in the plugin\'s settings, then try again.';

  @override
  String aiChatErrQuotaTitle(String plugin) {
    return 'The $plugin account is out of quota';
  }

  @override
  String get aiChatErrQuotaBody =>
      'Top up or change your plan on the provider\'s site, then try again.';

  @override
  String aiChatErrConfigTitle(String plugin) {
    return 'The settings of $plugin are incomplete';
  }

  @override
  String get aiChatErrConfigBody =>
      'The plugin says a setting is missing. Open its settings, fill it in and try again.';

  @override
  String aiChatErrModelGoneTitle(String model) {
    return 'Model no longer available: $model';
  }

  @override
  String get aiChatErrModelGoneTitleNoModel => 'Model no longer available';

  @override
  String aiChatErrModelGoneBody(String plugin) {
    return '$plugin no longer has this model. Pick another model, then try again.';
  }

  @override
  String get aiChatErrContextTitle =>
      'This conversation is too long for this model';

  @override
  String aiChatErrContextBody(String model) {
    return '$model cannot take more. Start a new conversation to go on; this one stays readable.';
  }

  @override
  String get aiChatErrTooLargeTitle => 'This conversation is too long to send';

  @override
  String get aiChatErrTooLargeBody =>
      'Hilody shortened the older turns and it is still over the send limit. Start a new conversation, or send a shorter message.';

  @override
  String get aiChatErrBlockedTitle => 'The model will not answer this request';

  @override
  String aiChatErrBlockedBody(String model) {
    return '$model refused (the provider\'s reason). Rephrase it, or change the model in the input box.';
  }

  @override
  String get aiChatErrEmptyTitle => 'The model gave no answer';

  @override
  String aiChatErrEmptyBody(String model) {
    return '$model returned an empty answer. Try again, or change the model in the input box.';
  }

  @override
  String aiChatErrGenericTitle(String plugin) {
    return '$plugin ran into an error';
  }

  @override
  String aiChatErrGenericBody(String code) {
    return 'The service reported an error (code: $code). Try again in a few minutes.';
  }

  @override
  String get aiChatErrHostTitle =>
      'The plugin is not allowed to call this address';

  @override
  String get aiChatErrHostBody =>
      'A public address must use https. http works only for a device on your home network.';

  @override
  String get aiChatErrUpdatedTitle => 'The plugin was just updated';

  @override
  String aiChatErrUpdatedBody(String plugin) {
    return '$plugin was updated during the answer, so this turn stopped. What was received stays above.';
  }

  @override
  String get aiChatErrRemovedTitle => 'Plugin removed';

  @override
  String aiChatErrRemovedBody(String plugin) {
    return '$plugin was removed during the answer. Pick another plugin to go on.';
  }

  @override
  String get aiChatErrBrokenTitle =>
      'The plugin is broken and needs reinstalling';

  @override
  String aiChatErrBrokenBody(String plugin) {
    return 'The package of $plugin cannot be read. Open the plugin page to reinstall it.';
  }

  @override
  String get aiChatErrTimeoutTitle => 'Timed out';

  @override
  String aiChatErrTimeoutBody(String plugin) {
    return '$plugin sent nothing more, so this turn stopped. What was received stays above.';
  }

  @override
  String get aiChatErrCrashTitle => 'The plugin ran into an error';

  @override
  String aiChatErrCrashBody(String plugin) {
    return '$plugin stopped midway because of an error inside the plugin. Try again; if it repeats, check the plugin\'s log.';
  }

  @override
  String get aiChatErrCutOffTitle =>
      'The answer was cut off when Hilody closed';

  @override
  String get aiChatErrCutOffBody =>
      'What was received stays above. Hilody does not resend when it opens; tap Try again to let the AI go on.';

  @override
  String get aiChatErrCutOffBodyEmpty =>
      'Nothing of the answer had arrived when Hilody closed. Hilody does not resend when it opens; tap Try again to let the AI answer.';

  @override
  String get aiChatErrCutOffBodyActions =>
      'The remaining actions did not run. Hilody does not resend when it opens; tap Try again to let the AI go on.';

  @override
  String get aiChatErrSaveFailedTitle =>
      'Hilody could not save the result of the last action';

  @override
  String get aiChatErrSaveFailedBody =>
      'The remaining actions did not run. Tap Try again to let the AI go on.';

  @override
  String get aiChatErrStopSaveFailedTitle => 'Hilody could not save the Stop';

  @override
  String get aiChatErrStopSaveFailedBody =>
      'The remaining actions did not run. Tap Try again to save it again.';

  @override
  String get aiChatActionOpenPlugin => 'Open plugin';

  @override
  String get aiChatActionChangeModel => 'Change model';

  @override
  String get aiChatHistoryTitle => 'Chat history';

  @override
  String get aiChatHistoryBackPanel => 'Back to the open conversation';

  @override
  String get aiChatHistoryBackPage => 'Back';

  @override
  String get aiChatHistorySearch => 'Search conversations';

  @override
  String get aiChatHistoryToday => 'Today';

  @override
  String get aiChatHistoryWeek => 'Past 7 days';

  @override
  String get aiChatHistoryOlder => 'Older';

  @override
  String get aiChatHistoryPluginRemoved => 'plugin removed';

  @override
  String aiChatHistoryNoMatch(String query) {
    return 'No conversation matches “$query”.';
  }

  @override
  String aiChatHistoryRowOptions(String title) {
    return 'Options for $title';
  }

  @override
  String get aiChatToolListSources => 'Online music sources';

  @override
  String get aiChatToolSearchSource => 'Search online sources';

  @override
  String aiChatToolSearchSourceOn(String source) {
    return 'Search on $source';
  }

  @override
  String get aiChatToolSearchSourceRunning => 'Searching online sources…';

  @override
  String aiChatToolSearchSourceRunningOn(String source) {
    return 'Searching $source…';
  }

  @override
  String get aiChatToolBrowseSource => 'Browse online source';

  @override
  String aiChatToolBrowseSourceOn(String source) {
    return 'Browse $source';
  }

  @override
  String get aiChatToolBrowseAlbum => 'Online album';

  @override
  String aiChatToolBrowseAlbumOn(String source) {
    return 'Album on $source';
  }

  @override
  String get aiChatToolBrowseArtist => 'Online artist';

  @override
  String aiChatToolBrowseArtistOn(String source) {
    return 'Artist on $source';
  }

  @override
  String get aiChatToolBrowsePlaylist => 'Online playlist';

  @override
  String aiChatToolBrowsePlaylistOn(String source) {
    return 'Playlist on $source';
  }

  @override
  String get aiChatToolBrowseHome => 'Online source home';

  @override
  String aiChatToolBrowseHomeOn(String source) {
    return 'Home on $source';
  }

  @override
  String get aiChatToolBrowseGenres => 'Online genres';

  @override
  String aiChatToolBrowseGenresOn(String source) {
    return 'Genres on $source';
  }

  @override
  String aiChatToolBrowseGenre(String genre) {
    return '$genre genre';
  }

  @override
  String aiChatToolBrowseGenreOn(String genre, String source) {
    return 'Genre $genre on $source';
  }

  @override
  String get aiChatToolBrowseTab => 'Online source section';

  @override
  String aiChatToolBrowseTabOn(String source) {
    return 'Section on $source';
  }

  @override
  String get aiChatToolBrowseRelated => 'Online related songs';

  @override
  String aiChatToolBrowseRelatedOn(String source) {
    return 'Related songs on $source';
  }

  @override
  String aiChatSourceSummarySources(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString sources',
      one: '1 source',
    );
    return '$_temp0';
  }

  @override
  String aiChatSourceSummarySourcesCurrent(int n, String source) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString sources',
      one: '1 source',
    );
    return '$_temp0 · using $source';
  }

  @override
  String aiChatSourceSummaryAlbums(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString albums',
      one: '1 album',
    );
    return '$_temp0';
  }

  @override
  String aiChatSourceSummaryArtists(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString artists',
      one: '1 artist',
    );
    return '$_temp0';
  }

  @override
  String aiChatSourceSummaryPlaylists(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString playlists',
      one: '1 playlist',
    );
    return '$_temp0';
  }

  @override
  String aiChatSourceSummaryGenres(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString genres',
      one: '1 genre',
    );
    return '$_temp0';
  }

  @override
  String aiChatSourceSummarySections(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString sections',
      one: '1 section',
    );
    return '$_temp0';
  }

  @override
  String get aiChatSourceSummaryNextPage => 'next page';

  @override
  String get aiChatSourceNoResults => 'No results';

  @override
  String get aiChatSourceNoSources => 'No sources installed';

  @override
  String get aiChatSourceStateInUse => 'in use';

  @override
  String get aiChatSourceStateReady => 'ready';

  @override
  String get aiChatSourceStateLocked => 'locked';

  @override
  String get aiChatSourceStatePaused => 'paused';

  @override
  String get aiChatSourceStateNeedsSetup => 'needs setup';

  @override
  String get aiChatSourceStateBroken => 'broken';

  @override
  String get aiChatSourceHeadingSongs => 'Songs';

  @override
  String get aiChatSourceHeadingAlbums => 'Albums';

  @override
  String get aiChatSourceHeadingArtistAlbums => 'Albums by this artist';

  @override
  String get aiChatSourceHeadingPlaylists => 'Playlists';

  @override
  String get aiChatSourceHeadingArtists => 'Artists';

  @override
  String get aiChatSourceHeadingCollections => 'Albums, artists, playlists';

  @override
  String get aiChatSourceHeadingGenres => 'Genres';

  @override
  String get aiChatSourceHeadingSections => 'Sections';

  @override
  String get aiChatSourceKindAlbum => 'Album';

  @override
  String get aiChatSourceKindArtist => 'Artist';

  @override
  String get aiChatSourceKindPlaylist => 'Playlist';

  @override
  String get aiChatSourceFallbackName => 'Online source';

  @override
  String aiChatSourceErrLocked(String source) {
    return '$source is locked (Free allows 2 sources)';
  }

  @override
  String aiChatSourceErrPausedSeconds(String source, int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds',
      one: '1 second',
    );
    return '$source is paused, try again in $_temp0';
  }

  @override
  String aiChatSourceErrPaused(String source) {
    return '$source is paused';
  }

  @override
  String aiChatSourceErrNeedsSetup(String source) {
    return '$source needs setup before use';
  }

  @override
  String aiChatSourceErrBroken(String source) {
    return '$source is broken and cannot run';
  }

  @override
  String get aiChatSourceErrRefInvalid =>
      'Item reference is not from a prior result';

  @override
  String get aiChatSourceErrRefAlbumInvalid =>
      'Album reference is not from a prior result';

  @override
  String get aiChatSourceErrRefArtistInvalid =>
      'Artist reference is not from a prior result';

  @override
  String get aiChatSourceErrRefPlaylistInvalid =>
      'Playlist reference is not from a prior result';

  @override
  String get aiChatSourceErrRefGenreInvalid =>
      'Genre reference is not from a prior result';

  @override
  String get aiChatSourceErrRefTabInvalid =>
      'Section reference is not from a prior result';

  @override
  String aiChatSourceErrTurnLimit(int count) {
    return 'Reached the limit of $count online source calls for this message';
  }

  @override
  String aiChatSourceErrSourceLimit(int count, String source) {
    return 'Reached the limit of $count calls to $source for this message';
  }

  @override
  String aiChatSourceErrNetwork(String source) {
    return 'Could not connect to $source';
  }

  @override
  String aiChatSourceErrTimeout(String source, int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds',
      one: '1 second',
    );
    return '$source did not reply after $_temp0';
  }

  @override
  String aiChatToolErrTimeout(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: '$seconds seconds',
      one: '1 second',
    );
    return 'Timed out after $_temp0';
  }

  @override
  String get aiChatSourceErrStopped => 'You stopped it';

  @override
  String aiChatSourceErrBusy(String source) {
    return '$source is busy, try again later';
  }

  @override
  String aiChatSourceErrServer(String source) {
    return '$source ran into an error';
  }

  @override
  String get aiChatSourceErrNotFound =>
      'Not found (online results expire after a day)';

  @override
  String aiChatSourceErrUnsupported(String source) {
    return '$source does not support this page';
  }

  @override
  String get aiChatSourceErrUnknown => 'This source is not installed';

  @override
  String get aiChatSourceErrNoSource => 'No online music source is installed';

  @override
  String get aiChatSourceErrAmbiguous => 'This name matches several sources';

  @override
  String get aiChatSourceErrChanged => 'The source just changed, try again';

  @override
  String get aiChatSourceErrStartFailed => 'Could not run the source';

  @override
  String get aiChatSourceErrNotReady => 'This source can\'t be used now';

  @override
  String get aiChatSourceErrGeneric => 'Could not use the source';

  @override
  String aiChatSourceCollectionList(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$nString items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String get aiChatSentNothing => 'Nothing sent';

  @override
  String get aiChatSentHostsMore => 'and other hosts';

  @override
  String aiChatSentNextPage(String what) {
    return '$what (next page)';
  }

  @override
  String aiChatSentQuery(String query) {
    return '“$query”';
  }

  @override
  String aiChatSentAlbumNamed(String title) {
    return 'album id for “$title”';
  }

  @override
  String get aiChatSentAlbum => 'an album id';

  @override
  String aiChatSentArtistNamed(String title) {
    return 'artist id for “$title”';
  }

  @override
  String get aiChatSentArtist => 'an artist id';

  @override
  String aiChatSentPlaylistNamed(String title) {
    return 'playlist id for “$title”';
  }

  @override
  String get aiChatSentPlaylist => 'a playlist id';

  @override
  String aiChatSentTrackNamed(String title) {
    return 'song id for “$title”';
  }

  @override
  String get aiChatSentTrack => 'a song id';

  @override
  String aiChatSentGenreNamed(String title) {
    return 'genre “$title”';
  }

  @override
  String get aiChatSentGenre => 'a genre';

  @override
  String aiChatSentTabNamed(String title) {
    return 'section “$title”';
  }

  @override
  String get aiChatSentTab => 'a section';

  @override
  String aiChatSentItemNamed(String title) {
    return 'item “$title”';
  }

  @override
  String get aiChatSentRequest => 'a request';

  @override
  String aiChatSentDone(String what, String source) {
    return 'Sent $what to $source';
  }

  @override
  String aiChatSentRunning(String what, String source) {
    return 'Sending $what to $source';
  }

  @override
  String aiChatSentMaybe(String what, String source) {
    return 'May have sent $what to $source';
  }

  @override
  String aiChatSentHomeDone(String source) {
    return 'Opened $source home';
  }

  @override
  String aiChatSentHomeRunning(String source) {
    return 'Opening $source home';
  }

  @override
  String aiChatSentHomeMaybe(String source) {
    return 'May have opened $source home';
  }

  @override
  String aiChatSentGenresDone(String source) {
    return 'Opened $source genres';
  }

  @override
  String aiChatSentGenresRunning(String source) {
    return 'Opening $source genres';
  }

  @override
  String aiChatSentGenresMaybe(String source) {
    return 'May have opened $source genres';
  }

  @override
  String get aiChatSentSourceFallback => 'online source';

  @override
  String get aiChatCardUnknownReadClosed =>
      'Hilody was closed while this was running.';

  @override
  String aiChatCardOnlineToLibrary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count online songs will be added to your Library',
      one: '1 online song will be added to your Library',
    );
    return '$_temp0';
  }

  @override
  String get aiChatCardAutoAfterSource =>
      'Because the AI just read results from an online source.';

  @override
  String get aiChatCardAutoAfterWeb => 'Because the AI just read web pages.';

  @override
  String get aiChatCardAutoAfterEarlierRead =>
      'Because this chat has read content from outside the app.';

  @override
  String get aiChatSkillManage => 'Manage skills';

  @override
  String get aiChatSkillStore => 'Find in the store';

  @override
  String get aiChatSkillBroken => 'Bad variable · fix it in Settings';

  @override
  String get aiChatSkillListLabel => 'Choose a skill';

  @override
  String get aiChatSkillListTitle => 'Skill';

  @override
  String aiChatSkillListTitleQuery(String query) {
    return 'Skill · “/$query”';
  }

  @override
  String get aiChatSkillKeyHint => '↑ ↓ select · Enter use · Esc close';

  @override
  String get aiChatSkillKeyHintSend => 'Enter sends as a message · Esc close';

  @override
  String aiChatSkillNoMatch(String query) {
    return 'No skill matches “/$query”.';
  }

  @override
  String aiChatSkillUsed(String name) {
    return 'Skill used: $name';
  }

  @override
  String aiChatNoticeMissingValue(String variable) {
    return 'The playing song has no $variable';
  }

  @override
  String get aiChatNoticeMissingUnavailable =>
      'The AI cannot read the playing song';

  @override
  String get aiChatNoticeChipNotForAi =>
      'This source does not let the AI use its data';

  @override
  String get aiChatNoticeSkillTooLarge => 'The skill is too long to send';

  @override
  String get aiChatActionEnterKey => 'Enter key';

  @override
  String aiChatActionEnterKeyFor(String plugin) {
    return 'Enter the API key of $plugin';
  }

  @override
  String aiChatActionPickModelFor(String plugin) {
    return 'Choose a model for $plugin';
  }

  @override
  String get aiChatActionOpenSettings => 'Settings';

  @override
  String aiChatActionOpenSettingsOf(String plugin) {
    return 'Open the settings of $plugin';
  }

  @override
  String get aiChatNoticeSkillNeedsFix => 'This skill needs a fix';

  @override
  String get aiChatActionOpenSkillSettings => 'Open the skill settings';

  @override
  String get aiChatActionOpenToolSettings => 'Open the AI tool settings';

  @override
  String get aiChatActionPickOtherPlugin => 'Choose another plugin';

  @override
  String get aiChatActionFindLyricsShort => 'Find lyrics';

  @override
  String aiChatActionSendCount(int count) {
    return 'Send $count songs';
  }

  @override
  String get aiChatActionSendTrimmed => 'Send shorter';

  @override
  String get aiChatActionResend => 'Send again';

  @override
  String get aiChatActionResendMessage => 'Send the message again';

  @override
  String get aiSetServicesTitle => 'AI services';

  @override
  String get aiSetServicesHint =>
      'Tap a service to open its plugin settings (API key, default model). New chats use the service you picked last in the chat.';

  @override
  String get aiSetServicesEmpty =>
      'No AI service installed. AI chat needs an AI plugin and your own API key.';

  @override
  String get aiSetServiceAdd => 'Add AI service';

  @override
  String aiSetServiceModelLastUsed(String model) {
    return '$model · last used';
  }

  @override
  String get aiSetServiceLastUsed => 'Last used';

  @override
  String get aiSetServiceNeedsKey => 'Needs API key';

  @override
  String aiSetServiceNeedsConfig(String fields) {
    return 'Needs setup: $fields';
  }

  @override
  String aiSetServicesGone(String removed, String next) {
    return 'The service you used last ($removed) was removed. New chats use $next until you pick another service in the chat.';
  }

  @override
  String get aiSetPermTitle => 'Permission';

  @override
  String get aiSetPermRow => 'Default permission for new chats';

  @override
  String get aiSetPermCaption =>
      'Each chat keeps its own permission and you can change it at once in the input box.';

  @override
  String get aiSetPermReadOnly => 'Read only';

  @override
  String get aiSetPermReadOnlyDesc => 'Reads and suggests, never changes data';

  @override
  String get aiSetPermAsk => 'Ask first';

  @override
  String get aiSetPermAskDesc => 'Asks before changing anything · default';

  @override
  String get aiSetPermAuto => 'Automatic';

  @override
  String get aiSetPermAutoDesc => 'Makes changes without asking';

  @override
  String get aiSetInstructionsTitle => 'General instructions';

  @override
  String get aiSetInstructionsHint =>
      'Sent with every chat, to every AI service.';

  @override
  String get aiSetInstructionsPlaceholder =>
      'For example: answer in English, keep it short';

  @override
  String get aiSetToolsTitle => 'Tools';

  @override
  String get aiSetToolsHint =>
      'The AI fetches data through the tools that are on. With a tool off, it does not fetch that data by itself.';

  @override
  String aiSetToolsState(int on, int total) {
    return '$on of $total on';
  }

  @override
  String aiSetPromptsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count prompts',
      one: '$count prompt',
    );
    return '$_temp0';
  }

  @override
  String get aiSetPromptsNone => 'No prompts';

  @override
  String aiSetPromptsToFix(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count to fix',
    );
    return '$_temp0';
  }

  @override
  String get aiSetPromptsAlert => 'A prompt needs fixing';

  @override
  String get aiSetToolsGroupRead => 'Read';

  @override
  String get aiSetToolsGroupWrite => 'Edits data · follows the chat permission';

  @override
  String get aiSetToolsStatsLocked =>
      'Turn on “Record listening history” in Playback first';

  @override
  String get aiSetToolNowPlaying => 'Now playing';

  @override
  String aiSetToolNowPlayingDesc(String variables) {
    return 'Title, artist, album · variables $variables';
  }

  @override
  String get aiSetToolQueue => 'Queue';

  @override
  String aiSetToolQueueDesc(String variables) {
    return 'Up to 50 songs around the playing one · variable $variables';
  }

  @override
  String get aiSetToolLibrarySearch => 'Search the library';

  @override
  String get aiSetToolLibrarySearchDesc =>
      'Up to 50 results at a time, the AI can ask for more';

  @override
  String get aiSetToolLyrics => 'Lyrics';

  @override
  String aiSetToolLyricsDesc(String variables) {
    return 'Plain text, no timestamps · variable $variables';
  }

  @override
  String get aiSetToolTrackInfo => 'Song info';

  @override
  String get aiSetToolTrackInfoDesc =>
      'Song tags, album, the selected songs · Album and N selected songs cards';

  @override
  String get aiSetToolListeningStats => 'Listening stats';

  @override
  String get aiSetToolListeningStatsDesc => 'History, most played';

  @override
  String get aiSetToolPlaylists => 'Playlist list';

  @override
  String get aiSetToolPlaylistsDesc =>
      'Names, song counts and the songs in each playlist';

  @override
  String get aiSetToolOnlineSources => 'Online music sources';

  @override
  String get aiSetToolOnlineSourcesDesc =>
      'Search and browse music on sources you installed. Search queries are sent to that source, along with your account if signed in.';

  @override
  String get aiSetToolWebSearch => 'Web search';

  @override
  String get aiSetToolWebSearchDesc =>
      'Search the web. Search queries are sent to the web search service you installed.';

  @override
  String get aiSetToolPlayControl => 'Playback control';

  @override
  String get aiSetToolPlayControlDesc => 'Play a song';

  @override
  String get aiSetToolQueueEdit => 'Edit queue';

  @override
  String get aiSetToolQueueEditDesc => 'Add, remove';

  @override
  String get aiSetToolPlaylistCreate => 'Create playlist';

  @override
  String get aiSetToolPlaylistEdit => 'Edit playlist';

  @override
  String get aiSetToolPlaylistEditDesc => 'Add, remove songs';

  @override
  String get aiSetVarBypassTitle => 'Send variables even when a tool is off';

  @override
  String get aiSetVarBypassDesc =>
      'Variables and context cards you send yourself still insert data (lyrics, queue, now playing…) even if its tool is off. A tool that is off then only stops the AI from fetching the data by itself.';

  @override
  String get aiSetAutoTitleDefault => 'Turn on Automatic for new chats?';

  @override
  String get aiSetAutoTitleConversation => 'Turn on Automatic for this chat?';

  @override
  String get aiSetAutoBody =>
      'The AI will create and edit playlists, edit the queue and control playback without asking again. Every change still shows as a “Done” card. There is no undo.';

  @override
  String get aiSetAutoShowAgain => 'Show this again next time';

  @override
  String get aiSetAutoConfirm => 'Turn on Automatic';

  @override
  String get aiSetAutoToastDefault => 'New chats: Automatic';

  @override
  String get aiSetAutoToastConversation => 'This chat: Automatic';

  @override
  String get aiSetAutoToastDefaultQuiet =>
      'New chats: Automatic · will not ask next time (turn it back on in the Confirmation box block)';

  @override
  String get aiSetAutoToastConversationQuiet =>
      'This chat: Automatic · will not ask next time (turn it back on in Settings › AI chat)';

  @override
  String get aiSetTemplateExplainLyricsLabel => 'Explain the lyrics';

  @override
  String aiSetTemplateExplainLyricsBody(String lyrics, String nowPlaying) {
    return 'Explain the lyrics of $nowPlaying: $lyrics';
  }

  @override
  String get aiSetTemplateSimilarSongsLabel => 'Similar songs in my library';

  @override
  String aiSetTemplateSimilarSongsBody(String nowPlaying) {
    return 'Find songs in my library like $nowPlaying';
  }

  @override
  String get aiSetTemplateMoodPlaylistLabel => 'Playlist for a mood';

  @override
  String aiSetTemplateMoodPlaylistBody(String input) {
    return 'Create a playlist for this mood: $input';
  }

  @override
  String get aiSetTemplateSongStoryLabel => 'About this song';

  @override
  String aiSetTemplateSongStoryBody(String nowPlaying) {
    return 'Tell me about $nowPlaying';
  }

  @override
  String get aiSetTemplateTranslateLyricsLabel => 'Translate the lyrics';

  @override
  String aiSetTemplateTranslateLyricsBody(String lyrics, String nowPlaying) {
    return 'Translate the lyrics of $nowPlaying into English: $lyrics';
  }

  @override
  String get aiSetTemplateTasteSummaryLabel => 'Summarise my listening';

  @override
  String get aiSetTemplateTasteSummaryBody =>
      'Summarise my listening habits this month';

  @override
  String get aiSetVarNowPlaying => 'Now playing: title and artist';

  @override
  String get aiSetVarTitle => 'Title of the playing song';

  @override
  String get aiSetVarArtist => 'Artist of the playing song';

  @override
  String get aiSetVarAlbum => 'Album of the playing song';

  @override
  String get aiSetVarLyrics => 'Lyrics of the playing song, plain text';

  @override
  String get aiSetVarQueue =>
      'The queue, up to 50 songs around the playing one';

  @override
  String get aiSetVarInput =>
      'Where you type next: tapping the chip only fills the prompt into the box, with the cursor here';

  @override
  String get aiSetPromptsTitle => 'Prompt templates';

  @override
  String get aiSetPromptsHint =>
      'Shown as chips on the input, in this order. Tap a row to edit.';

  @override
  String get aiSetPromptDrag => 'Drag to reorder';

  @override
  String aiSetPromptSwitch(String label) {
    return 'Show “$label” on the input';
  }

  @override
  String aiSetPromptTap(String label) {
    return '$label, open to edit';
  }

  @override
  String aiSetPromptBadLine(String variable) {
    return 'Variable $variable no longer exists · tap to edit';
  }

  @override
  String get aiSetPromptsEmpty =>
      'No prompts yet: the chat input has no prompt chips. Add a prompt, or restore the built-in ones.';

  @override
  String get aiSetPromptAdd => 'Add prompt';

  @override
  String get aiSetPromptRestore => 'Restore default prompts';

  @override
  String get aiSetPromptRestoreDesc =>
      'Only adds back built-in prompts you deleted; edited and your own prompts stay';

  @override
  String aiSetPromptRestored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Added back $count built-in prompts',
      one: 'Added back $count built-in prompt',
    );
    return '$_temp0';
  }

  @override
  String get aiSetPromptRestoredNone => 'No built-in prompt was deleted';

  @override
  String get aiSetHistTitle => 'Chat history';

  @override
  String get aiSetHistLoading => 'Reading chat history…';

  @override
  String get aiSetHistErrorTitle => 'Could not read chat history';

  @override
  String get aiSetHistErrorDesc =>
      'The count and size are not available. Delete all still works.';

  @override
  String get aiSetHistRetry => 'Try again';

  @override
  String aiSetHistCount(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count conversations · $size MB',
      one: '$count conversation · $size MB',
    );
    return '$_temp0';
  }

  @override
  String get aiSetHistNone => 'No conversations yet';

  @override
  String get aiSetHistWhere => 'Stored on this device';

  @override
  String get aiSetHistClearTitle => 'Delete all conversations';

  @override
  String get aiSetHistClearDesc =>
      'Prompt templates, skills and settings stay. Cannot be undone';

  @override
  String get aiSetHistDialogTitle => 'Delete all conversations?';

  @override
  String aiSetHistDialogWhat(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count AI conversations',
      one: '$count AI conversation',
    );
    return '$_temp0';
  }

  @override
  String get aiSetHistDialogWhatAll => 'Every AI conversation';

  @override
  String aiSetHistDialogRemoved(String what) {
    return '$what will be deleted from this device.';
  }

  @override
  String get aiSetHistDialogStop => 'The answer in progress will stop.';

  @override
  String get aiSetHistDialogLogs =>
      'The run logs of the AI services are deleted too. Prompt templates, skills and settings stay.';

  @override
  String get aiSetHistDialogUndo => 'Cannot be undone.';

  @override
  String get aiSetHistDialogConfirm => 'Delete all';

  @override
  String get aiSetHistCleared => 'All conversations deleted';

  @override
  String get aiSetConfirmTitle => 'Confirmation box';

  @override
  String get aiSetConfirmRow => 'Ask before turning on Automatic';

  @override
  String get aiSetConfirmDesc =>
      'You turned this box off in the chat: choosing Automatic turns it on at once, without asking. Turn it back on to be asked every time.';

  @override
  String get aiSetConfirmOn => 'Turn on';

  @override
  String get aiSetConfirmToast =>
      'Choosing Automatic in the chat will ask again';

  @override
  String get aiSetRemoveKeepChats =>
      'Chats that used this plugin (readable; pick another plugin to continue)';

  @override
  String get aiSetEdTitleEdit => 'Edit prompt';

  @override
  String get aiSetEdTitleNew => 'New prompt';

  @override
  String get aiSetEdLabel => 'Label';

  @override
  String get aiSetEdLabelPlaceholder => 'e.g. Explain the lyrics';

  @override
  String get aiSetEdLabelHelp => 'Text on the chip in the chat input';

  @override
  String get aiSetEdBodyTitle => 'Prompt';

  @override
  String aiSetEdBodyHint(String input) {
    return 'Hilody fills in variables when sending; with no data it sends nothing and the text stays in the box. $input is where you type next: tapping a chip with $input only fills the prompt into the box, with the cursor there. There are no custom variables.';
  }

  @override
  String aiSetEdBodyPlaceholder(String nowPlaying, String lyrics) {
    return 'e.g. Explain the lyrics of $nowPlaying: $lyrics';
  }

  @override
  String get aiSetEdBodyHelp =>
      'Sent as your own message when you tap the chip in the chat input.';

  @override
  String get aiSetEdVars => 'Insert variable';

  @override
  String aiSetEdUnknown(String names, String allowed) {
    return 'Variable $names does not exist. You can use: $allowed';
  }

  @override
  String aiSetEdGroupOff(String names, String groups, String setting) {
    return '$names needs the $groups tool, which is off. You can still save; tapping the chip will not send it until the tool is back on, or turn on “$setting”.';
  }

  @override
  String aiSetEdGroupOffBypass(String names, String groups, String setting) {
    return '$names: the $groups tool is off, but the variable is still sent because “$setting” is on.';
  }

  @override
  String get aiSetEdPreviewTitle => 'Preview';

  @override
  String get aiSetEdPreviewHint =>
      'Filled with sample data (the song Blinding Lights), not the playing song. When you tap the chip, Hilody fills in the real data when sending.';

  @override
  String get aiSetEdPreviewEmpty => 'Type the prompt above to preview it.';

  @override
  String get aiSetEdPreviewUnknown => 'No such variable';

  @override
  String aiSetEdPreviewOff(String variable, String group) {
    return '$variable · the “$group” tool is off';
  }

  @override
  String get aiSetEdSampleNowPlaying => 'Blinding Lights · The Weeknd';

  @override
  String get aiSetEdSampleTitle => 'Blinding Lights';

  @override
  String get aiSetEdSampleArtist => 'The Weeknd';

  @override
  String get aiSetEdSampleAlbum => 'After Hours';

  @override
  String get aiSetEdSampleLyrics => '‹lyrics of Blinding Lights · 42 lines›';

  @override
  String get aiSetEdSampleQueue => '‹queue · 12 songs›';

  @override
  String get aiSetEdSampleInput => '‹what you type›';

  @override
  String get aiSetEdDeleteRow => 'Delete prompt';

  @override
  String aiSetEdDeleteBuiltinDesc(String restore) {
    return 'Built-in prompt: “$restore” adds the original back';
  }

  @override
  String aiSetEdDeleteTitle(String label) {
    return 'Delete the prompt “$label”?';
  }

  @override
  String aiSetEdDeleteBodyBuiltin(String restore) {
    return 'This is a built-in prompt: “$restore” adds the original back, but your edits are lost.';
  }

  @override
  String get aiSetEdDeleteBodyCustom =>
      'The chip of this prompt disappears from the chat input. This cannot be undone.';

  @override
  String get aiSetEdDeleteConfirm => 'Delete';

  @override
  String aiSetEdDeleted(String label) {
    return 'Deleted “$label”';
  }

  @override
  String aiSetEdSaved(String label) {
    return 'Saved “$label”';
  }

  @override
  String get aiSetEdCancel => 'Cancel';

  @override
  String get aiSetEdSave => 'Save';

  @override
  String get aiSetEdDiscardTitle => 'Discard changes?';

  @override
  String get aiSetEdDiscardBody => 'The changes to this prompt are not saved.';

  @override
  String get aiSetEdDiscardKeep => 'Keep editing';

  @override
  String get aiSetEdDiscardConfirm => 'Discard';

  @override
  String get aiSetSkillsTitle => 'Skills';

  @override
  String aiSetSkillsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skills',
      one: '1 skill',
    );
    return '$_temp0';
  }

  @override
  String get aiSetSkillsNone => 'No skills';

  @override
  String aiSetSkillsToFix(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count to fix',
    );
    return '$_temp0';
  }

  @override
  String get aiSetSkillsAlert => 'A skill needs fixing';

  @override
  String get aiSetSkillsSection => 'Your skills';

  @override
  String get aiSetSkillsSectionHint =>
      'Instructions you reuse: type “/” at the start of the chat input to pick one. Unlike a prompt template, which is sent as your own message, a skill tells the AI what to do and which tools it may use. The switch turns a skill on or off; a skill that is off is not in the “/” list.';

  @override
  String get aiSetSkillsEmpty => 'No skills yet.';

  @override
  String get aiSetSkillsLoading => 'Reading skills…';

  @override
  String get aiSetSkillsError => 'Could not read the skills';

  @override
  String get aiSetSkillsRetry => 'Try again';

  @override
  String get aiSetSkillAdd => 'New skill';

  @override
  String aiSetSkillSwitch(String name) {
    return 'Turn on skill “$name”';
  }

  @override
  String aiSetSkillTap(String name) {
    return '$name, tap to edit';
  }

  @override
  String aiSetSkillMore(String name) {
    return 'Options for $name';
  }

  @override
  String aiSetSkillBadLine(String variable) {
    return 'Variable $variable does not exist · tap to fix';
  }

  @override
  String get aiSetSkillDamagedLine => 'Damaged tool list · tap to fix';

  @override
  String get aiSetSkillEdit => 'Edit';

  @override
  String get aiSetSkillDuplicate => 'Duplicate';

  @override
  String aiSetSkillDeleteTitle(String name) {
    return 'Delete the skill “$name”?';
  }

  @override
  String get aiSetSkillDeleteBody =>
      'Messages that used this skill still show its name. This cannot be undone.';

  @override
  String aiSetSkillDeleted(String name) {
    return 'Deleted “$name”';
  }

  @override
  String get aiSetSkillStale => 'This skill was changed somewhere else';

  @override
  String get aiSetSkillWriteFailed => 'The change could not be saved';

  @override
  String get aiSetSkillEdTitleEdit => 'Edit skill';

  @override
  String get aiSetSkillEdTitleNew => 'New skill';

  @override
  String get aiSetSkillName => 'Name';

  @override
  String get aiSetSkillNamePlaceholder => 'e.g. Running playlist';

  @override
  String get aiSetSkillNameHelp => 'Shown in the “/” list and on messages';

  @override
  String aiSetSkillNameTaken(String name) {
    return 'A skill named “$name” already exists. Pick another name.';
  }

  @override
  String get aiSetSkillDesc => 'Short description';

  @override
  String get aiSetSkillDescPlaceholder => 'One line: what this skill does';

  @override
  String get aiSetSkillDescHelp => 'Second line in the “/” list';

  @override
  String get aiSetSkillInsTitle => 'Instructions for the AI';

  @override
  String aiSetSkillInsSectionHint(String input) {
    return 'What the AI is told, sent with your message when you pick the skill. Hilody fills variables when sending; if one has no data, nothing is sent and the input says why. No custom variables and no $input.';
  }

  @override
  String get aiSetSkillIns => 'Instructions';

  @override
  String get aiSetSkillInsPlaceholder =>
      'e.g. When I describe a run, find 10 fast songs in my library…';

  @override
  String get aiSetSkillInsHelp =>
      'Sent with your message when you pick this skill. Hilody fills variables when sending.';

  @override
  String aiSetSkillInputVar(String input, String allowed) {
    return '$input works in prompt templates only, not in a skill. You can use: $allowed';
  }

  @override
  String aiSetSkillGroupOff(String names, String groups, String setting) {
    return '$names needs the tool $groups, which is off. You can still save, but the skill cannot be sent until the tool is on again (skills ignore “$setting”).';
  }

  @override
  String get aiSetSkillToolsTitle => 'Tools the skill may use';

  @override
  String get aiSetSkillToolsSectionHint =>
      'This can only narrow: a tool turned off in Settings stays off, and every change still follows the chat permission.';

  @override
  String get aiSetSkillToolsAll => 'Every tool that is on';

  @override
  String get aiSetSkillToolsAllDesc => 'Follows Settings › AI chat › Tools';

  @override
  String get aiSetSkillToolsPick => 'Only the tools chosen below';

  @override
  String aiSetSkillToolsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tools',
      one: '1 tool',
    );
    return '$_temp0';
  }

  @override
  String get aiSetSkillToolsNone => 'This skill uses no tool';

  @override
  String get aiSetSkillToolsGroupLabel => 'Chosen tools';

  @override
  String get aiSetSkillToolRead => 'Read only';

  @override
  String get aiSetSkillToolWrite => 'Edits data';

  @override
  String get aiSetSkillToolOff =>
      'Off in Settings · the skill cannot use it yet';

  @override
  String aiSetSkillToolPart(int chosen, int total) {
    return '$chosen / $total tools';
  }

  @override
  String get aiSetSkillToolUnknown => 'Not in Hilody';

  @override
  String aiSetSkillToolRemove(String name) {
    return 'Remove $name from the skill';
  }

  @override
  String get aiSetSkillToolsDamaged =>
      'The stored tool list of this skill is damaged, so the skill uses no tool. Choose again, then Save.';

  @override
  String aiSetSkillToolsTooMany(int max) {
    return 'At most $max tool names. Remove some to save.';
  }

  @override
  String get aiSetSkillDeleteRow => 'Delete skill';

  @override
  String get aiSetSkillCopySuffix => '(copy)';

  @override
  String aiSetSkillSaved(String name) {
    return 'Saved “$name” · type “/” in the chat to use it';
  }

  @override
  String get aiSetSkillDiscardBody =>
      'The changes to this skill are not saved.';

  @override
  String get aiSetSkillSaveFailed => 'The skill could not be saved';

  @override
  String get aiSetSkillGone =>
      'This skill was deleted somewhere else. Use “Duplicate” to save what you typed as a new skill.';

  @override
  String get aiSetSkillReloadBody =>
      'Loading the stored skill drops what you changed.';

  @override
  String get aiSetSkillReload => 'Reload';

  @override
  String get aiSetSkillReloadKeep => 'Keep editing';

  @override
  String get aiSetSkillImport => 'Import from a file (.md, .zip)…';

  @override
  String get aiSetSkillImpFileType => 'Skill files';

  @override
  String aiSetSkillImpTitle(String name) {
    return 'Import the skill “$name”?';
  }

  @override
  String get aiSetSkillImpFile => 'File';

  @override
  String get aiSetSkillImpDesc => 'Description';

  @override
  String get aiSetSkillImpNoDesc => 'No description';

  @override
  String get aiSetSkillImpCut =>
      'The description in the file is longer than 1,024 characters, so it was cut.';

  @override
  String get aiSetSkillImpInsBox => 'Skill instructions';

  @override
  String get aiSetSkillImpIns => 'Instructions';

  @override
  String get aiSetSkillImpVars => 'Variables in the instructions';

  @override
  String get aiSetSkillImpNoVars => 'No variables';

  @override
  String get aiSetSkillImpVarOff => 'tool is off';

  @override
  String get aiSetSkillImpVarBad =>
      'not in Hilody: the skill is imported with a broken variable';

  @override
  String get aiSetSkillImpVarInput =>
      'works in prompt templates only: the skill is imported with a broken variable';

  @override
  String get aiSetSkillImpTools => 'Tools';

  @override
  String get aiSetSkillImpAllTools =>
      'Every tool that is on (the file has no allowed-tools line)';

  @override
  String aiSetSkillImpUnknownCount(int count) {
    return '$count names not in Hilody';
  }

  @override
  String aiSetSkillImpUnknownTools(String names) {
    return '$names · not in Hilody';
  }

  @override
  String get aiSetSkillImpNoTool =>
      'This skill cannot use any tool yet. Choose tools in the editor.';

  @override
  String aiSetSkillImpRenamed(String name, String suffix) {
    return 'A skill named “$name” already exists, so the name got “$suffix”.';
  }

  @override
  String get aiSetSkillImpInvisible =>
      'Hidden characters in the file were removed.';

  @override
  String get aiSetSkillImpNote =>
      'Instructions only tell the AI what to do; every change still follows the chat permission.';

  @override
  String get aiSetSkillImpConfirm => 'Import';

  @override
  String aiSetSkillImpDone(String name) {
    return 'Imported “$name”';
  }

  @override
  String get aiSetSkillImpErrTitle => 'Could not import the skill';

  @override
  String aiSetSkillImpErrNotMd(String file) {
    return '“$file” is not an .md or .zip file.';
  }

  @override
  String aiSetSkillImpErrRead(String file) {
    return 'Could not read “$file”.';
  }

  @override
  String aiSetSkillImpErrBig(String file) {
    return '“$file” is larger than 64 KB, so Hilody does not read it.';
  }

  @override
  String aiSetSkillImpIgnored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count other files',
      one: '$count other file',
    );
    return 'The zip holds $_temp0. Hilody reads only SKILL.md, so nothing else is imported.';
  }

  @override
  String aiSetSkillImpErrCode(String file, String entry) {
    return '“$file” holds code ($entry). A skill is only instructions and runs no code. If this is a plugin, install it in Settings › Plugins.';
  }

  @override
  String aiSetSkillImpErrNoMd(String file) {
    return '“$file” has no SKILL.md at the top or in a single folder.';
  }

  @override
  String aiSetSkillImpErrZipBig(String file) {
    return '“$file” is too large: at most 1 MB, and SKILL.md at most 64 KB.';
  }

  @override
  String aiSetSkillImpErrZip(String file) {
    return 'Could not read the zip “$file”.';
  }

  @override
  String aiSetSkillImpErrUtf8(String file) {
    return '“$file” is not UTF-8 text, so Hilody cannot read it.';
  }

  @override
  String aiSetSkillImpErrFront(String file) {
    return '“$file” does not have the header of a SKILL.md file: two “---” lines with name and description between them.';
  }

  @override
  String aiSetSkillImpErrLine(String file, int line) {
    return 'The header of “$file” cannot be read (line $line).';
  }

  @override
  String aiSetSkillImpErrMissing(String file) {
    return '“$file” has no name or description in its header.';
  }

  @override
  String aiSetSkillImpErrEmpty(String file) {
    return '“$file” has no instructions.';
  }

  @override
  String aiSetSkillImpErrLong(String count) {
    return 'The instructions in the file are $count characters long, over the limit of 8,000 characters for a skill. Shorten the file, then import it again.';
  }

  @override
  String get aiSetSkillImpErrTaken =>
      'A skill with this name was added meanwhile. Import the file again.';

  @override
  String get aiSetSkillImpErrPicker => 'Could not open the file dialog.';

  @override
  String get aiSetSkillImpErrOther =>
      'Something went wrong. The skill was not imported.';

  @override
  String get aiSetSkillExport => 'Export to a file…';

  @override
  String aiSetSkillExpReplaceTitle(String name) {
    return 'Replace “$name”?';
  }

  @override
  String get aiSetSkillExpReplaceBody =>
      'This file is already in the folder you chose. Its old content will be lost.';

  @override
  String get aiSetSkillExpReplace => 'Replace';

  @override
  String aiSetSkillExpDone(String name) {
    return 'Exported “$name”';
  }

  @override
  String aiSetSkillExpErrWrite(String name) {
    return 'Could not export “$name”: cannot write to this folder';
  }

  @override
  String aiSetSkillExpErrPicker(String name) {
    return 'Could not export “$name”: the file dialog did not open';
  }

  @override
  String get aiSetSkillExpErrTitle => 'Could not export the skill';

  @override
  String aiSetSkillExpErrOther(String name) {
    return 'Something went wrong. “$name” was not exported.';
  }

  @override
  String aiSetStoreByline(int version) {
    return 'version $version';
  }

  @override
  String aiSetStoreFrom(String repository) {
    return 'From $repository';
  }

  @override
  String get aiSetStoreToolsTitle => 'Tools it uses';

  @override
  String get aiSetStoreToolOnline =>
      'Read only · sends search words to your enabled music sources';

  @override
  String get aiSetStoreDataTitle => 'Data sent along';

  @override
  String get aiSetStoreShowAll => 'Show all';

  @override
  String get aiSetStoreFoot =>
      'The author’s words, sent with your message when you pick this skill. Every change still follows the conversation’s permissions.';

  @override
  String get aiSetStoreInstall => 'Install';

  @override
  String get aiSetStoreInstalling => 'Installing…';

  @override
  String get aiSetStoreUpdating => 'Updating…';

  @override
  String get aiSetStoreLoading => 'Loading the skill';

  @override
  String get aiSetStoreLoadNetwork =>
      'Couldn’t download the skill’s instructions.';

  @override
  String get aiSetStoreLoadFile =>
      'Couldn’t get the right skill file from this repository. Try again later, or tell the publisher.';

  @override
  String get aiSetStoreLoadUnusable =>
      'Hilody can’t use this skill. It may need a newer Hilody, or the file is broken.';

  @override
  String get aiSetStoreLoadStorage =>
      'Something went wrong on this device, so the skill couldn’t be read.';

  @override
  String get aiSetStoreSlash => 'Use in chat';

  @override
  String get aiSetStoreRemove => 'Remove skill';

  @override
  String get aiSetStoreCopy => 'Make a copy to edit';

  @override
  String aiSetStoreRemoveTitle(String name) {
    return 'Remove “$name”?';
  }

  @override
  String get aiSetStoreRemoveBody =>
      'The skill is deleted from this device. Messages that used it still show its name; copies you made to edit are kept.';

  @override
  String get aiSetStoreRemoveConfirm => 'Remove';

  @override
  String get aiSetStoreReviewTitle => 'The new version changes:';

  @override
  String aiSetStoreReviewTools(String items) {
    return 'Uses more tools: $items';
  }

  @override
  String aiSetStoreReviewData(String items) {
    return 'Sends more data: $items';
  }

  @override
  String get aiSetStoreReviewInstructions =>
      'The instructions for the AI changed.';

  @override
  String aiSetStoreReviewMore(int count) {
    return 'and $count more';
  }

  @override
  String aiSetStoreInstalled(String name) {
    return 'Installed “$name” · type “/” in chat to use it';
  }

  @override
  String aiSetStoreUpdated(String name) {
    return 'Updated “$name”.';
  }

  @override
  String aiSetStoreRemoved(String name) {
    return 'Removed “$name”.';
  }

  @override
  String aiSetStoreUpdateFailed(String name, String reason) {
    return 'Couldn’t update “$name”: $reason';
  }

  @override
  String get aiSetStoreReasonFile =>
      'couldn’t get the right file from the repository';

  @override
  String get aiSetStoreReasonUnusable => 'Hilody can’t use this new version';

  @override
  String aiSetStoreInstallFailed(String name) {
    return 'Couldn’t install “$name”: couldn’t save';
  }

  @override
  String aiSetStoreRemoveFailed(String name) {
    return 'Couldn’t remove “$name”.';
  }

  @override
  String aiSetStoreGone(String name) {
    return '“$name” just changed or is no longer there.';
  }

  @override
  String aiSetStoreLatest(String name) {
    return '“$name” is already the latest version.';
  }

  @override
  String get aiSetStoreTitle => 'Skill store';

  @override
  String get aiSetStoreSection => 'From the store';

  @override
  String get aiSetStoreButton => 'Store';

  @override
  String get aiSetStoreSectionEmpty => 'No skills installed from the store.';

  @override
  String get aiSetStoreRowNew => 'New version';

  @override
  String get aiSetStoreSearchHint => 'Search name, description, author';

  @override
  String aiSetStoreNewer(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skills need a newer Hilody',
      one: '1 skill needs a newer Hilody',
    );
    return '$_temp0';
  }

  @override
  String get aiSetStoreNote =>
      'A skill is only instructions for the AI and runs no code. Every change still follows the permissions of the chat.';

  @override
  String get aiSetStoreNoMatch => 'No matching skills.';

  @override
  String get aiSetStoreOffline => 'No network. Showing installed skills only.';

  @override
  String get aiSetStoreListFailed => 'Couldn’t read the skill list.';

  @override
  String get aiSetStoreFilterTools => 'Tools';

  @override
  String aiSetStoreShowing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Showing $count skills',
      one: 'Showing 1 skill',
    );
    return '$_temp0';
  }

  @override
  String get aiSetStoreNoRepoWithSkills => 'No repository has skills yet';

  @override
  String get aiSetStoreNoRepoBody =>
      'Skills come from repositories: lists of skills published by their makers. Add a repository you trust.';

  @override
  String get aiSetStoreNoRepoBodySuggest =>
      'Skills come from repositories: lists of skills published by their makers. Add a repository you trust, or add the suggestion below.';

  @override
  String get aiSetStoreReposFooter =>
      'This page is shared with the plugin store and the skin store. Removing a repository keeps everything installed from it, but it gets no more updates.';

  @override
  String aiSetStoreAllDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Updated $count skills',
      one: 'Updated 1 skill',
    );
    return '$_temp0';
  }

  @override
  String aiSetStoreAllDoneAlone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Updated $count skills.',
      one: 'Updated 1 skill.',
    );
    return '$_temp0';
  }

  @override
  String aiSetStoreAllReview(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count need review before updating',
      one: '1 needs review before updating',
    );
    return '$_temp0';
  }

  @override
  String aiSetStoreAllFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skills failed',
      one: '1 skill failed',
    );
    return '$_temp0';
  }

  @override
  String get onlineTitle => 'Online';

  @override
  String onlineSearchTooltip(String source) {
    return 'Search $source or paste a link';
  }

  @override
  String get onlineNoSourceTitle => 'No online sources yet.';

  @override
  String get onlineNoSourceMessage =>
      'Install a music source plugin to search and play music online.';

  @override
  String get onlineAddSource => 'Add a music source';

  @override
  String get onlineOfflineTitle => 'No network.';

  @override
  String get onlineOfflineMessage =>
      'Online needs a network. Music on this device still plays from Library.';

  @override
  String get onlineRetry => 'Try again';

  @override
  String onlineRetryIn(String time) {
    return 'Retry in $time';
  }

  @override
  String onlineServerDownTitle(String source) {
    return 'Could not reach $source.';
  }

  @override
  String get onlineServerDownMessage =>
      'The source\'s server is not answering. Try again in a few minutes.';

  @override
  String onlineInsecureTitle(String source) {
    return 'No secure connection to $source.';
  }

  @override
  String get onlineInsecureMessage =>
      'The source\'s server could not be verified. Try again later.';

  @override
  String onlineBusyTitle(String source) {
    return '$source is busy.';
  }

  @override
  String get onlineBusyMessage =>
      'The source is doing something else, such as opening a song. Try again.';

  @override
  String onlineNeedsConfigTitle(String field) {
    return 'Needs setting up: $field';
  }

  @override
  String onlineNeedsConfigMessage(String source) {
    return '$source needs this field before it can load anything.';
  }

  @override
  String onlineAuthRefusedMessage(String source) {
    return '$source did not accept the saved sign-in or key. Open the plugin page to fix it.';
  }

  @override
  String get onlineOpenPluginSettings => 'Open plugin settings';

  @override
  String onlineRateLimitedTitle(String length) {
    return 'Paused for $length: the server reported too many requests (429)';
  }

  @override
  String get onlineRateLimitedMessage => 'Showing what was loaded before.';

  @override
  String onlineInvalidDataTitle(String source) {
    return '$source returned data Hilody cannot read';
  }

  @override
  String get onlineInvalidDataMessage =>
      'The source\'s site may have changed. A plugin update usually fixes this.';

  @override
  String get onlineCheckUpdates => 'Check for updates';

  @override
  String onlineSearchPlaceholder(String source) {
    return 'Search $source';
  }

  @override
  String get onlineSearchFieldLabel => 'Search online';

  @override
  String get onlineClearText => 'Clear text';

  @override
  String get onlineClearTextEsc => 'Clear text (Esc)';

  @override
  String get onlineRecentTitle => 'Recent searches';

  @override
  String onlineRecentEmpty(String source) {
    return 'Search $source.';
  }

  @override
  String get onlineRecentFillTooltip => 'Fill the search box';

  @override
  String onlineRecentFillLabel(String query) {
    return 'Fill “$query” into the search box';
  }

  @override
  String get onlineRecentRemoveTooltip => 'Remove from history';

  @override
  String onlineRecentRemoveLabel(String query) {
    return 'Remove “$query” from history';
  }

  @override
  String onlineRecentRemoved(String query) {
    return 'Removed “$query” from search history';
  }

  @override
  String get onlineEnterToSearch => 'Press Enter to search';

  @override
  String get onlineClearAll => 'Clear all';

  @override
  String get onlineClearAllTitle => 'Clear all recent searches?';

  @override
  String get onlineClearAllBody =>
      'The search history on this device will be deleted.';

  @override
  String onlineResultsTitle(String query) {
    return 'Results for “$query”';
  }

  @override
  String get onlineTopResultTitle => 'Top result';

  @override
  String get onlineKindSong => 'Song';

  @override
  String get onlineKindAlbum => 'Album';

  @override
  String get onlineKindPlaylist => 'Playlist';

  @override
  String get onlineKindArtist => 'Artist';

  @override
  String get onlinePlay => 'Play';

  @override
  String get onlineLoadingMore => 'Loading more…';

  @override
  String onlineNoResults(String source, String query) {
    return '$source has no results for “$query”.';
  }

  @override
  String get onlineNoResultsHint =>
      'Try other keywords, or search another source.';

  @override
  String get onlineLoading => 'Loading';

  @override
  String get onlineRateLimitedNoTime =>
      'The server reported too many requests (429)';

  @override
  String onlineRateMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String onlineRateSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seconds',
      one: '1 second',
    );
    return '$_temp0';
  }

  @override
  String get onlineRetryReady => 'You can retry now';

  @override
  String get onlineSourcesTitle => 'Plugins';

  @override
  String onlineSourcesCount(int count) {
    return '· $count';
  }

  @override
  String get onlineSourcesStore => 'Open plugin store';

  @override
  String get onlineSourcesClose => 'Close';

  @override
  String get onlineSourcesFilterHint => 'Search plugins';

  @override
  String get onlineSourcesChips => 'Plugin type';

  @override
  String get onlineSourcesChipMusic => 'Music sources';

  @override
  String get onlineSourcesChipCloud => 'Cloud';

  @override
  String get onlineSourcesInUse => 'In use';

  @override
  String get onlineSourcesUsedToday => 'Used today';

  @override
  String get onlineSourcesUsedYesterday => 'Used yesterday';

  @override
  String onlineSourcesUsedDaysAgo(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Used $n days ago',
    );
    return '$_temp0';
  }

  @override
  String get onlineSourcesCapHome => 'Home';

  @override
  String get onlineSourcesCapGenre => 'Genres';

  @override
  String get onlineSourcesCapSearch => 'Search';

  @override
  String get onlineSourcesCapLink => 'Link';

  @override
  String get onlineSourcesCapSearchLink => 'Search and open links only';

  @override
  String get onlineSourcesCapSearchOnly => 'Search only';

  @override
  String onlineSourcesSettings(String name) {
    return '$name settings';
  }

  @override
  String get onlineSourcesWeb => 'Open website';

  @override
  String onlineSourcesWebOf(String name) {
    return 'Open the website of $name';
  }

  @override
  String onlineSourcesSwitchAccount(String kind) {
    return 'Switch $kind account';
  }

  @override
  String get onlineSourcesPin => 'Pin to top';

  @override
  String get onlineSourcesMenuPin => 'Pin';

  @override
  String get onlineSourcesUnpin => 'Unpin';

  @override
  String get onlineSourcesLockedHint => 'Needs Hilody Pro';

  @override
  String get onlineSourcesViewOnly => 'view only';

  @override
  String onlineSourcesFreeLineViewOnly(int limit) {
    return 'The Free version uses $limit music sources, not counting view-only ones. Pro has no limit.';
  }

  @override
  String onlineSourcesFreeLine(int limit) {
    return 'The Free version uses $limit music sources. Pro has no limit.';
  }

  @override
  String get onlineSourcesEmpty => 'No music sources yet.';

  @override
  String onlineSourcesNoMatch(String query) {
    return 'No source matches “$query”.';
  }

  @override
  String onlineSourcesCloudNoMatch(String query) {
    return 'Nothing matches “$query”.';
  }

  @override
  String onlineSourcesSoon(String desc) {
    return '$desc · Coming soon';
  }

  @override
  String get onlineSourcesCloudDrive => 'Google Drive';

  @override
  String get onlineSourcesCloudDriveDesc => 'Sign in with Google';

  @override
  String get onlineSourcesCloudDropbox => 'Dropbox';

  @override
  String get onlineSourcesCloudDropboxDesc => 'Sign in with Dropbox';

  @override
  String get onlineSourcesCloudOnedrive => 'OneDrive';

  @override
  String get onlineSourcesCloudOnedriveDesc => 'Sign in with Microsoft';

  @override
  String onlineSourcesButton(String source) {
    return 'Plugin: $source';
  }

  @override
  String get onlineSourcesButtonNone => 'Plugin: no source yet';

  @override
  String get onlineDiscoverTab => 'Discover';

  @override
  String onlineTabFailedTitle(String tab) {
    return 'Couldn’t load “$tab”.';
  }

  @override
  String onlineTabFailedMessage(String source) {
    return '$source did not answer for this tab. The other tabs still work.';
  }

  @override
  String onlineTabRefreshFailed(String tab) {
    return 'Couldn’t refresh “$tab”.';
  }

  @override
  String get onlineNextPageFailed => 'Couldn’t load the next page.';

  @override
  String onlineSectionFailedTitle(String section) {
    return 'Couldn’t load “$section”.';
  }

  @override
  String get onlineSectionFailedUntitled => 'Couldn’t load this section.';

  @override
  String onlineSeeAllOf(String title) {
    return 'See all: $title';
  }

  @override
  String onlineSeeOnlyKind(String title) {
    return 'Only $title';
  }

  @override
  String get onlineEndOfList => 'End of list';

  @override
  String get onlineTopSongsTitle => 'Top songs';

  @override
  String onlineDetailSongCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return '$_temp0';
  }

  @override
  String onlineManySongs(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString+ songs',
      one: '1+ song',
    );
    return '$_temp0';
  }

  @override
  String get onlineTabEmpty => 'This tab has nothing yet.';

  @override
  String get onlineTabsBackTooltip => 'Previous tab';

  @override
  String get onlineTabsForwardTooltip => 'Next tab';

  @override
  String get onlineTabsScrollBack => 'Scroll tabs back';

  @override
  String get onlineTabsScrollForward => 'Scroll tabs forward';

  @override
  String get onlineAddTo => 'Add to…';

  @override
  String get onlinePageRadio => 'Start radio';

  @override
  String onlinePageRadioHint(String title, String source) {
    return 'Songs like “$title” on $source';
  }

  @override
  String get onlineArtistShuffle => 'Shuffle';

  @override
  String get onlineMenuCopyLink => 'Copy link';

  @override
  String get onlineMenuLinkCopied => 'Link copied';

  @override
  String onlineSourceLine(String source) {
    return 'From $source · $source plugin';
  }

  @override
  String onlinePlaysCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString plays',
      one: '1 play',
    );
    return '$_temp0';
  }

  @override
  String get onlineStartRadio => 'Start radio from this song';

  @override
  String onlineStartRadioHint(String source) {
    return 'Songs like this one on $source';
  }

  @override
  String get onlineAddToQueue => 'Queue';

  @override
  String get onlineAddToLibrary => 'Library';

  @override
  String get onlineAddToLibrarySavedHint =>
      'Saved · tap to remove from library';

  @override
  String get onlineAddToPlaylist => 'Your playlist…';

  @override
  String get onlineSaveAsNewPlaylist => 'Save as new playlist';

  @override
  String get onlineSaveAsPlaylist => 'Save as playlist';

  @override
  String get onlineSaveHint => 'Copy the songs into one of your playlists';

  @override
  String get onlineFavoriteAdded => 'Added to Favorites';

  @override
  String get onlineFavoriteRemoved => 'Removed from Favorites';

  @override
  String onlineSaveBody(String name, String source) {
    return 'Hilody loads every page of “$name” on $source before saving.';
  }

  @override
  String onlineSaveProgress(int loaded, int total) {
    final intl.NumberFormat loadedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String loadedString = loadedNumberFormat.format(loaded);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Loading $loadedString / $totalString songs';
  }

  @override
  String onlineSaveProgressUnknown(int loaded) {
    final intl.NumberFormat loadedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String loadedString = loadedNumberFormat.format(loaded);

    return 'Loading $loadedString songs';
  }

  @override
  String onlineSaveStopped(int loaded, int total) {
    final intl.NumberFormat loadedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String loadedString = loadedNumberFormat.format(loaded);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Stopped at $loadedString / $totalString songs';
  }

  @override
  String onlineSaveStoppedUnknown(int loaded) {
    final intl.NumberFormat loadedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String loadedString = loadedNumberFormat.format(loaded);

    return 'Stopped at $loadedString songs';
  }

  @override
  String onlineSaveCap(int total, int cap) {
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);
    final intl.NumberFormat capNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String capString = capNumberFormat.format(cap);

    return 'The playlist has $totalString songs: Hilody saves the first $capString.';
  }

  @override
  String onlineSaveRateLimited(String source) {
    return 'Could not load everything: $source reported too many requests (429). Nothing was saved.';
  }

  @override
  String onlineSaveFailed(String source) {
    return 'Could not load everything: $source did not answer. Nothing was saved.';
  }

  @override
  String get onlineSaveBarLabel => 'Loading songs';

  @override
  String get onlineSaveCancel => 'Cancel';

  @override
  String get onlineSaveClose => 'Close';

  @override
  String get onlineSaveCancelled => 'Cancelled. Nothing was saved.';

  @override
  String get onlineSaveNothing => 'Nothing was saved';

  @override
  String onlineAddToLibraryBody(String name, String source) {
    return 'Hilody loads every page of “$name” on $source before adding to library.';
  }

  @override
  String onlineAddToLibraryCap(int total, int cap) {
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);
    final intl.NumberFormat capNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String capString = capNumberFormat.format(cap);

    return 'The playlist has $totalString songs: Hilody adds the first $capString.';
  }

  @override
  String onlineAddToLibraryRateLimited(String source) {
    return 'Could not load everything: $source reported too many requests (429). Nothing was added.';
  }

  @override
  String onlineAddToLibraryFailed(String source) {
    return 'Could not load everything: $source did not answer. Nothing was added.';
  }

  @override
  String get onlineAddToLibraryCancelled => 'Cancelled. Nothing was added.';

  @override
  String get onlineAddToLibraryNothing => 'Nothing was added';

  @override
  String get onlineSaveUndone => 'Deleted the playlist you just saved';

  @override
  String onlineSavedCapped(String name, int cap) {
    final intl.NumberFormat capNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String capString = capNumberFormat.format(cap);

    return 'Saved the first $capString songs as playlist “$name” (up to $capString songs per save).';
  }

  @override
  String onlineSavedCutShort(String name, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'Saved $_temp0 to “$name”. The source has more, but they could not be loaded.';
  }

  @override
  String onlineSaved(String name, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString songs',
      one: '1 song',
    );
    return 'Saved “$name” as a playlist ($_temp0)';
  }

  @override
  String onlineSaveFallbackName(String kind, String source) {
    return '$kind · $source';
  }

  @override
  String onlineDetailGone(String name, String source) {
    return '“$name” is no longer on $source.';
  }

  @override
  String onlineDetailRestricted(String name, String source) {
    return '$source won’t let you open “$name”.';
  }

  @override
  String onlineLinkRestricted(String source) {
    return '$source won’t let you open this link.';
  }

  @override
  String get onlineRestrictedHint =>
      'It may be limited by region or a paid plan.';

  @override
  String onlineDetailLive(String name) {
    return '“$name” is live now.';
  }

  @override
  String get onlineLinkLive => 'This link is live now.';

  @override
  String get onlineLiveHint => 'Hilody can’t play live streams yet.';

  @override
  String get onlineDetailEmpty => 'This page has no content yet.';

  @override
  String get onlineGenresTitle => 'Genres';

  @override
  String get onlineFilterAll => 'All';

  @override
  String onlineFiltersLabel(String source) {
    return 'Filters of $source';
  }

  @override
  String get onlineOpenLink => 'Open link';

  @override
  String get onlineFromLinkTitle => 'From link';

  @override
  String get onlineLinkNoMatch => 'No source can open this link.';

  @override
  String get onlineLinkNoMatchHint =>
      'Install the music source plugin of that site, then paste the link again.';

  @override
  String onlineLinkGone(String source) {
    return 'This link is no longer on $source.';
  }

  @override
  String get onlineFindInStore => 'Find in the plugin store';

  @override
  String onlineFromLinkLine(String source, String link) {
    return '$source · $link';
  }

  @override
  String get onlineMenuBarNoFavoriteAll => 'Open the page to like each song';

  @override
  String get onlinePageBarNoFavoriteAll => 'Tap ♥ on each song on this page';

  @override
  String get onlineMenuBarLoading => 'Loading songs';

  @override
  String onlineMatchSkippedUnsure(String title) {
    return 'Skipped “$title”: not sure it\'s the right one';
  }

  @override
  String onlineMatchSkippedMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Skipped $count songs',
      one: 'Skipped 1 song',
    );
    return '$_temp0';
  }

  @override
  String get onlineMatchListStopped =>
      'Stopped: 5 songs in a row couldn\'t be played';

  @override
  String get onlineMatchChoose => 'Choose version';

  @override
  String get onlineMatchChange => 'Change version';

  @override
  String get onlineMatchFinding => 'Looking for a playable version…';

  @override
  String onlineMatchFrom(String source) {
    return 'Playing from $source';
  }

  @override
  String get onlineMatchFromLibrary => 'Playing from the copy in Library';

  @override
  String get onlineMatchUnsure =>
      'Not sure it\'s the right one · tap to choose';

  @override
  String get onlineMatchNone => 'No playable version found';

  @override
  String get onlineMatchNoneBody => 'No playable version found at all.';

  @override
  String get onlineMatchOtherVersions => 'May be another version';

  @override
  String get onlineMatchNoPlayerTitle => 'No playing source yet';

  @override
  String onlineMatchNoPlayerBody(String source) {
    return '$source only shows songs. Add a source that can play them.';
  }

  @override
  String get onlineMatchGetSource => 'Get source';

  @override
  String get onlineMatchLater => 'Later';

  @override
  String get onlineMatchCaptionPick =>
      'Not sure which one is right. Pick one and Hilody plays it next time.';

  @override
  String get onlineMatchCaptionChange =>
      'Hilody remembers the version you pick for this song.';

  @override
  String get onlineMatchCaptionNone =>
      'Edit the song name and search again, or add a music source.';

  @override
  String get onlineMatchSearchHint => 'Search another version';

  @override
  String onlineMatchSearching(String sources) {
    return 'Searching $sources…';
  }

  @override
  String onlineMatchNoAnswer(String source) {
    return '$source didn\'t answer';
  }

  @override
  String onlineMatchNote(String source) {
    return '$source is only for browsing. Tap a song and Hilody looks for it in your Library and other sources, then plays it.';
  }

  @override
  String get onlineMatchNoteClose => 'Close note';

  @override
  String onlineMatchFavoriteAdded(String from) {
    return 'Added to Favorites · $from';
  }

  @override
  String get onlineMatchLibraryCopy => 'the Library copy';

  @override
  String get onlineMatchChooseRow => 'Choose version…';

  @override
  String get onlineMatchChangeRow => 'Change version…';

  @override
  String onlineMatchInUse(String from) {
    return 'Using $from';
  }

  @override
  String get onlineMatchLookHint => 'Find this song on a source that plays';

  @override
  String onlineMatchHeadFrom(String source, String from) {
    return '$source · playing from $from';
  }

  @override
  String get onlineMatchTakeLive => 'Live version';

  @override
  String get onlineOtherSourceRow => 'Listen on another source…';

  @override
  String get onlineOtherSource => 'Other source';

  @override
  String get onlineOtherSourceRead => 'Listen on another source';

  @override
  String get onlineOtherSourceOnce =>
      'Only changes this play. The original stays as it is.';

  @override
  String get onlineOtherSourceNone => 'Not found on other sources.';

  @override
  String onlineMatchProgress(int done, int total) {
    return 'Checked $done of $total songs';
  }

  @override
  String get onlineMatchBarLabel => 'Looking for playable versions';

  @override
  String get onlineMatchResting =>
      'The playing source is limiting searches. Try again later.';

  @override
  String onlineMatchSaved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Saved $count songs.',
      one: 'Saved 1 song.',
    );
    return '$_temp0';
  }

  @override
  String onlineMatchSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs have no playable version.',
      one: '1 song has no playable version.',
    );
    return '$_temp0';
  }

  @override
  String onlineMatchCapped(int cap) {
    return 'Only the first $cap songs were taken.';
  }

  @override
  String onlineMatchBody(String name) {
    return 'Hilody looks for a playable version of each song in “$name”. Songs it can’t find or isn’t sure about are skipped.';
  }

  @override
  String onlineMatchWaiting(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other:
          'The source asks to wait. Searching again in about $minutes minutes.',
      one: 'The source asks to wait. Searching again in about 1 minute.',
    );
    return '$_temp0';
  }

  @override
  String get onlineMatchSourceError =>
      'The playing source isn’t working. Try again later.';

  @override
  String get onlineMatchSourcesUnread =>
      'Couldn’t read the list of playing sources. Try again later.';

  @override
  String onlineMatchUnreached(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count songs couldn’t be searched because of a source error.',
      one: '1 song couldn’t be searched because of a source error.',
    );
    return '$_temp0';
  }

  @override
  String get cloudTitle => 'Cloud';

  @override
  String get cloudConnect => 'Connect to a server';

  @override
  String get cloudChoose => 'Choose your server type.';

  @override
  String cloudAccounts(Object n) {
    return 'Accounts · $n';
  }

  @override
  String cloudEmpty(Object kind) {
    return 'No $kind accounts yet.';
  }

  @override
  String get cloudAdd => 'Add account';

  @override
  String get cloudEdit => 'Edit account';

  @override
  String get cloudOnline => 'Connected';

  @override
  String get cloudOffline => 'Can’t connect';

  @override
  String get cloudLogin => 'Sign in again';

  @override
  String get cloudLoginHint =>
      'The server rejected the saved password. Enter your new password below and select Check and save.';

  @override
  String get cloudReconnect =>
      'Make sure the server is running and on the same network. Songs in your library will play once you reconnect.';

  @override
  String get cloudKeyringTitle => 'Can’t open this device’s keyring';

  @override
  String get cloudKeyringMessage =>
      'Hilody couldn’t read the saved sign-in, so it can’t open this account. The account and the songs in your library are still there.';

  @override
  String get cloudKeyringBroken =>
      'If the keyring is broken for good, sign in again.';

  @override
  String get cloudSignInAgain => 'Sign in again';

  @override
  String cloudSongs(Object n) {
    return '$n songs';
  }

  @override
  String cloudSynced(Object time) {
    return 'Synced $time';
  }

  @override
  String cloudMinutes(Object n) {
    return '$n minutes ago';
  }

  @override
  String cloudHours(Object n) {
    return '$n hours ago';
  }

  @override
  String cloudDays(Object n) {
    return '$n days ago';
  }

  @override
  String get cloudNow => 'just now';

  @override
  String get cloudListing => 'Listing files';

  @override
  String get cloudReading => 'Reading tags';

  @override
  String get cloudPaused => 'Tag reading paused';

  @override
  String get cloudStop => 'Pause';

  @override
  String get cloudResume => 'Resume';

  @override
  String cloudWait(Object songs) {
    return 'Waiting for Wi-Fi to read tags ($songs)';
  }

  @override
  String get cloudBusy => 'Server busy, try again later';

  @override
  String get cloudNoFolders => 'No folders in the library yet';

  @override
  String get cloudChecking => 'Checking…';

  @override
  String get cloudRescan => 'Full rescan';

  @override
  String get cloudRescanDetail =>
      'Use this when Hilody misses music copied directly to the server drive.';

  @override
  String get cloudCell => 'Rescan using mobile data?';

  @override
  String cloudCellDetail(Object n, Object name) {
    return 'Hilody will list all library folders on $name (about $n files). No music will be downloaded.';
  }

  @override
  String get cloudWifi => 'Wait for Wi-Fi';

  @override
  String get cloudScanNow => 'Scan now';

  @override
  String get cloudDelete => 'Delete account';

  @override
  String cloudDeleteTitle(Object name) {
    return 'Delete account “$name”?';
  }

  @override
  String cloudLeaving(Object n) {
    return '$n songs leave the library';
  }

  @override
  String cloudSavedLeaving(Object n) {
    return '$n songs added to the library will be removed';
  }

  @override
  String get cloudRetained =>
      'Liked songs and songs in playlists stay dimmed until you add this account again. History keeps song titles.';

  @override
  String get cloudNone =>
      'There are no songs from this account in the library.';

  @override
  String get cloudSafe => 'Data on the server won’t be deleted.';

  @override
  String cloudDeleted(Object name) {
    return 'Deleted “$name”';
  }

  @override
  String get cloudSessionLeft =>
      'A session may be left. Check the service’s list of devices.';

  @override
  String get cloudPick => 'Choose a music folder';

  @override
  String cloudCaption(Object name) {
    return 'Hilody scans this folder and all its subfolders on $name into your library.';
  }

  @override
  String get cloudSkip => 'Skip';

  @override
  String get cloudUse => 'Use this folder';

  @override
  String get cloudLoading => 'Loading…';

  @override
  String get cloudLoadError => 'Couldn’t load this folder.';

  @override
  String get cloudLoadDetail =>
      'The server didn’t respond. Check your connection and try again.';

  @override
  String get cloudNoChildren =>
      'No subfolders. You can still use this folder if it contains music.';

  @override
  String get cloudIncluded => 'Already in library';

  @override
  String cloudVia(Object name) {
    return 'Already in library (via $name)';
  }

  @override
  String get cloudAll => 'Already in library (whole account)';

  @override
  String cloudFolderAdded(Object name) {
    return 'Added “$name” to library · listing files';
  }

  @override
  String cloudSkipped(String kind) {
    return 'No folders added to the library · browse them on the $kind page';
  }

  @override
  String get cloudHint =>
      'Applies to every account with folders in the Library. Add and edit accounts under Online › Cloud.';

  @override
  String get cloudMobile => 'Use mobile data';

  @override
  String get cloudMobileHint =>
      'When off, tag reading and automatic rescans wait for Wi-Fi.';

  @override
  String get cloudInterval => 'Periodic full rescan';

  @override
  String get cloudIntervalHint =>
      'From time to time Hilody checks the whole song list of these accounts for deleted or moved songs. Between full scans it only checks for changes.';

  @override
  String get cloudIntervalWifi =>
      'Scans wait for Wi-Fi unless Use mobile data is on.';

  @override
  String get cloudLaunch => 'Every app launch';

  @override
  String get cloudQuarter => '15 minutes';

  @override
  String get cloudHour => '1 hour';

  @override
  String get cloudSix => '6 hours';

  @override
  String get cloudDay => '1 day';

  @override
  String get cloudWeek => '7 days';

  @override
  String get cloudDefault => 'Default';

  @override
  String cloudRemoved(Object name) {
    return 'Account deleted · $name';
  }

  @override
  String cloudRemovedTap(Object name) {
    return '$name was deleted';
  }

  @override
  String get cloudReAdd => 'Add again';

  @override
  String get cloudSignIn => 'Sign in';

  @override
  String get cloudNetwork => 'Network required';

  @override
  String cloudGone(Object name) {
    return 'No longer on $name';
  }

  @override
  String cloudUnsupported(Object name) {
    return 'Not supported in this version · $name';
  }

  @override
  String cloudUnsupportedTap(Object name) {
    return 'This version of Hilody doesn’t support the account “$name”.';
  }

  @override
  String get cloudUnsupportedKind =>
      'This version of Hilody doesn’t support this type of account.';

  @override
  String cloudNeedsProTap(Object name) {
    return 'The account “$name” needs Hilody Pro.';
  }

  @override
  String get cloudTags => 'Tags not read yet';

  @override
  String get cloudTrackId => 'Song ID';

  @override
  String cloudTagsHint(Object name) {
    return 'The title comes from the file name. Artist, album, cover and duration appear after Hilody reads the file tags on $name.';
  }

  @override
  String cloudAccountCount(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n accounts',
      one: '1 account',
    );
    return '$_temp0';
  }

  @override
  String cloudSourceButton(String kind) {
    return 'Source: $kind';
  }

  @override
  String cloudSearchHint(String account) {
    return 'Search on $account';
  }

  @override
  String cloudSearchFolderHint(String folder) {
    return 'Search in $folder';
  }

  @override
  String cloudSearchFolderTitle(String folder) {
    return 'In $folder';
  }

  @override
  String get cloudSearchNoAnswerTitle => 'Couldn’t reach the server';

  @override
  String get cloudSearchNoAnswerMessage => 'These are already known.';

  @override
  String get cloudSearchClear => 'Clear text';

  @override
  String cloudAccountButtonLabel(String kind, String account) {
    return '$kind accounts: viewing $account. Switch account';
  }

  @override
  String cloudAccountSheetTitle(String kind) {
    return '$kind accounts';
  }

  @override
  String cloudManageAccounts(int n) {
    return 'Manage accounts ($n)';
  }

  @override
  String get cloudFolderKeepTooMany =>
      'This folder has more than 1,000 songs. Add it to the library and keep it from there.';

  @override
  String get cloudFolderKeepTooManyFolders =>
      'This folder has too many subfolders. Add it to the library and keep it from there.';

  @override
  String get cloudKeepReading => 'Reading the song list…';

  @override
  String get cloudOfflineTitle => 'No internet connection.';

  @override
  String get cloudOfflineMessage =>
      'Cloud needs a network connection. Music on this device still plays in Library.';

  @override
  String cloudAccountNeedsLoginTitle(String account) {
    return '$account needs you to sign in again.';
  }

  @override
  String get cloudAccountNeedsLoginMessage =>
      'The server rejected the saved password (you may have changed it).';

  @override
  String cloudAccountUnreachableTitle(String account) {
    return 'Can’t connect to $account.';
  }

  @override
  String get cloudAccountUnreachableMessage =>
      'Make sure the server is running and on the same network as this device.';

  @override
  String cloudNoAnswerTitle(String source) {
    return '$source hasn\'t answered.';
  }

  @override
  String get cloudNoAnswerMessage => 'The app will try again.';

  @override
  String cloudServerBusyTitle(String account) {
    return '$account is busy';
  }

  @override
  String get cloudServerBusyLibraryMessage =>
      'The server is scanning its library. Newly added songs may not appear yet.';

  @override
  String get cloudServerBusyFolderMessage =>
      'The server is scanning its library.';

  @override
  String get cloudTabNewest => 'Recently added';

  @override
  String cloudEmptyAlbums(String account) {
    return 'No albums on $account yet.';
  }

  @override
  String cloudEmptyArtists(String account) {
    return 'No artists on $account yet.';
  }

  @override
  String cloudEmptyPlaylists(String account) {
    return 'No playlists on $account yet.';
  }

  @override
  String cloudSearchEmptyTitle(String query) {
    return 'No results for “$query”.';
  }

  @override
  String cloudSearchEmptyMessage(String account) {
    return 'Searched on $account.';
  }

  @override
  String cloudFolderFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String get cloudFolderCountEmpty => 'Empty';

  @override
  String get cloudFolderEmpty => 'This folder is empty.';

  @override
  String get cloudFolderLoading => 'Loading folder';

  @override
  String cloudFolderLoadErrorDetail(String account) {
    return '$account didn’t respond. Check your connection and try again.';
  }

  @override
  String get cloudSearchFoldersAndFiles => 'Folders and files';

  @override
  String get cloudFolderMenuAdd => 'Add to library';

  @override
  String get cloudFolderMenuAddDesc =>
      'Scan this folder and all its subfolders';

  @override
  String get cloudFolderMenuRemove => 'Remove from library';

  @override
  String get cloudFolderMenuRemoveDesc =>
      'Files on the server won’t be deleted';

  @override
  String cloudFolderAddedScanning(String name) {
    return 'Added “$name” to library · scanning';
  }

  @override
  String cloudFolderRemoveTitle(String name) {
    return 'Remove “$name” from the library?';
  }

  @override
  String get cloudFolderRemoveBody =>
      'Songs in this folder leave the library. Liked songs and songs in playlists stay in the library. History keeps song titles.';

  @override
  String cloudFolderRemoveDetail(String account) {
    return 'Files on $account won’t be deleted; you can still browse this folder in Online.';
  }

  @override
  String get cloudFolderRemoveConfirm => 'Remove folder';

  @override
  String cloudFolderRemoved(String name) {
    return 'Removed “$name” from the library';
  }

  @override
  String get cloudFolderUndoStale =>
      'Couldn’t undo because library folders changed';

  @override
  String get cloudWholeAccount => 'Whole account';

  @override
  String cloudLibraryEmpty(String kind) {
    return 'No folders in the library yet. Add one here, or use ⋮ › Add to library on a folder on the $kind page.';
  }

  @override
  String cloudFolderRemoveTooltip(String name) {
    return 'Remove from library: $name';
  }

  @override
  String get cloudRootFolder => 'Root folder';

  @override
  String get cloudUnsupportedAccounts => 'Unsupported accounts';

  @override
  String get cloudUnsupportedAccount => 'Unsupported account';

  @override
  String get cloudUnsupportedListIntro =>
      'This version of Hilody doesn’t support the types of account below. Their songs are kept.';

  @override
  String get cloudUnsupportedIntro =>
      'This version of Hilody doesn’t support this type of account. Its songs are kept. The sign-in details stay on this device until you delete the account.';

  @override
  String cloudStoredKind(String kind) {
    return 'Type: $kind';
  }

  @override
  String get cloudDeleting => 'Deleting…';

  @override
  String get cloudRetainedUnsupported =>
      'Liked songs and songs in playlists stay, dimmed. History keeps song titles.';

  @override
  String cloudLockedTitle(String name) {
    return '$name needs Hilody Pro.';
  }

  @override
  String cloudLockedNoAccount(String name) {
    return 'With Pro you can listen to music from $name. Already have Pro? Sign in under Settings › Account.';
  }

  @override
  String cloudLockedMessage(String name) {
    return 'Sign in to Hilody under Settings › Account to go on. Downloaded songs stay on this device but cannot play yet. Your $name accounts and the songs in your Library stay.';
  }

  @override
  String cloudLockedOutTitle(String name) {
    return '$name needs Hilody Pro. This device has no Pro now.';
  }

  @override
  String get cloudLockedLapsedTitle =>
      'Hilody has not been able to check Pro again for 30 days.';

  @override
  String get cloudLockedLapsedNoAccount =>
      'Connect to the internet and open Hilody again to go on.';

  @override
  String cloudLockedLapsedMessage(String name) {
    return 'Connect to the internet and open Hilody again to go on, without signing in to $name again. Downloaded songs still play. Your $name accounts and the songs in your Library stay.';
  }

  @override
  String get cloudPagingStalled => 'There’s more to load.';

  @override
  String get cloudPagingStalledEmpty =>
      'Nothing found yet, but there’s more to load.';

  @override
  String get cloudPagingReadMore => 'Load more';

  @override
  String get skinsStoreButton => 'Store';

  @override
  String get skinsAddCardLabel => 'Add';

  @override
  String get skinsAddCardSemantics => 'Add skins from the store';

  @override
  String get skinsStateHasUpdate => 'Update available';

  @override
  String get skinsStateShowingOnTrack => 'Showing on this track';

  @override
  String get skinsStateUnreadable => 'Cannot be read';

  @override
  String get skinsRandomSwitchTitle => 'Random skin per track';

  @override
  String get skinsRandomSwitchSubtitle => 'Each track shows a different skin.';

  @override
  String get skinsRandomSwitchSubtitleBuiltins =>
      'Each track shows a different style, built-in ones included.';

  @override
  String get skinsRandomSwitchNeedTwo => 'Needs at least 2 installed skins.';

  @override
  String get skinsRandomIncludeBuiltinsTitle => 'Include built-in styles';

  @override
  String get skinsRandomTurnedOffNeedTwo =>
      'Random skin turned off with fewer than 2 readable skins left.';

  @override
  String skinsSeekBarUsing(String style) {
    return 'Using $style.';
  }

  @override
  String skinsSeekBarUsingRandomOff(String style) {
    return 'Using $style. Random skin turned off.';
  }

  @override
  String skinsSeekBarNoticeUnreadable(String skin) {
    return '$skin cannot be read, so Bars is used. When the skin can be read again, the bar goes back to $skin.';
  }

  @override
  String get skinsSeekBarFallbackPickerCaption =>
      'While a track has no waveform, wave styles (Bars, Dots, Line, Mirror and skins built on them) are replaced by this style. The style you chose does not change.';

  @override
  String skinsSeekBarFallbackSub(String base) {
    return 'Skin · based on $base';
  }

  @override
  String get skinsSeekBarBaseScene => 'Scene';

  @override
  String get skinsSeekBarSceneNoTuning =>
      'This skin is drawn with pictures, so there is nothing to customise.';

  @override
  String skinsSeekBarSubline(String base) {
    return 'Skin · based on $base';
  }

  @override
  String skinsSeekBarSublineBy(String base, String author) {
    return 'Skin · based on $base · $author';
  }

  @override
  String skinsSeekBarResetTooltip(String style) {
    return 'Reset $style to the skin\'s';
  }

  @override
  String skinsSeekBarResetDone(String style) {
    return '$style set to the skin\'s.';
  }

  @override
  String get skinsSeekBarColourOwn => 'The skin\'s';

  @override
  String get skinsSeekBarColourOwnDesc =>
      'The Color section at the bottom of the page does not change this skin.';

  @override
  String get skinsSeekBarRemove => 'Remove skin';

  @override
  String skinsSeekBarRemoveNamed(String style) {
    return 'Remove skin $style';
  }

  @override
  String skinsSeekBarUnreadableDialogTitle(String style) {
    return 'Cannot read “$style”';
  }

  @override
  String get skinsSeekBarUnreadableClose => 'Close';

  @override
  String get skinsSeekBarUnreadableTitle => 'The skin cannot be read.';

  @override
  String get skinsSeekBarLockedImage => 'Skin image';

  @override
  String get skinsSeekBarLockedLottie => 'Skin Lottie';

  @override
  String get skinsSeekBarUnreadableBroken =>
      'skin.json or its assets cannot be read.';

  @override
  String get skinsSeekBarUnreadablePackageMissing =>
      'The skin\'s package is no longer on this device. Install it again from the skin store.';

  @override
  String get skinsSeekBarUnreadableReinstall =>
      'The skin\'s package is no longer on this device. Pick the package file again to install it.';

  @override
  String skinsSeekBarUnreadableHeld(String skin) {
    return 'The seek bar is using Bars instead. Your choice of $skin is kept: when the skin can be read again, the bar goes back to it.';
  }

  @override
  String get skinsSeekBarUnreadableNotUsable =>
      'This skin cannot be used until it can be read again.';

  @override
  String get skinsStoreTitle => 'Skin store';

  @override
  String get skinsSearchHint => 'Search by name, author, repository';

  @override
  String get skinsSearchClear => 'Clear';

  @override
  String get skinsFilterTooltip => 'Filter';

  @override
  String get skinsFilterDiffersLabel => 'Filter, active';

  @override
  String get skinsMenuTooltip => 'More options';

  @override
  String get skinsMenuInstallFile => 'Install from .zip file…';

  @override
  String skinsSectionUpdates(int count) {
    return 'Updates ($count)';
  }

  @override
  String skinsSectionInstalled(int count) {
    return 'Installed ($count)';
  }

  @override
  String skinsSectionNotInstalled(int count) {
    return 'Available ($count)';
  }

  @override
  String skinsUpdateAll(int count) {
    return 'Update all ($count)';
  }

  @override
  String get skinsFooterNote =>
      'Skins are data only (skin.json and images), with no code. List previews come from the package; the app does not render them.';

  @override
  String skinsFooterNewer(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skins need a newer Hilody',
      one: '1 skin needs a newer Hilody',
    );
    return '$_temp0';
  }

  @override
  String get skinsNoMatch => 'No matching skins.';

  @override
  String get skinsLoadFailed => 'Couldn\'t load the skin list.';

  @override
  String get skinsOfflineBanner =>
      'No network connection. Showing installed skins only.';

  @override
  String get skinsInUse => 'In use';

  @override
  String skinsFromRepo(String repo) {
    return 'From $repo';
  }

  @override
  String skinsCardUpdateTooltip(String name) {
    return 'Update $name';
  }

  @override
  String skinsCardRemoveTooltip(String name) {
    return 'Remove $name';
  }

  @override
  String skinsCardInstallTooltip(String name) {
    return 'Install $name';
  }

  @override
  String skinsCardSemantics(String name, String state) {
    return '$name, $state. Preview';
  }

  @override
  String get skinsStateInstalled => 'Installed';

  @override
  String get skinsStateNotInstalled => 'Not installed';

  @override
  String get skinsStateUpdatable => 'Update available';

  @override
  String get skinsFilterGroupKind => 'Skin type';

  @override
  String get skinsFilterKindSeekbar => 'Seek bar';

  @override
  String skinsFilterShowing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Showing $count skins',
      one: 'Showing 1 skin',
    );
    return '$_temp0';
  }

  @override
  String get skinsFilterReset => 'Reset';

  @override
  String get skinsNoRepoBody =>
      'Skins come from repositories: lists published by skin makers. Add a repository you trust, or add the suggestion below.';

  @override
  String get skinsPreviewTitle => 'Preview';

  @override
  String get skinsPreviewLoadFailed => 'Couldn\'t load the skin to preview.';

  @override
  String skinsPreviewFromFile(String file) {
    return 'From file $file';
  }

  @override
  String skinsPreviewMetaVersion(int version) {
    return 'v$version';
  }

  @override
  String get skinsPreviewInstallAndUse => 'Install and use';

  @override
  String get skinsPreviewLoading => 'Loading the skin…';

  @override
  String get skinsPreviewInstalling => 'Installing…';

  @override
  String get skinsPreviewUse => 'Use';

  @override
  String skinsPreviewUpdateTo(int version) {
    return 'Update to v$version';
  }

  @override
  String get skinsPreviewUpdating => 'Updating…';

  @override
  String get skinsPreviewInUse => 'In use';

  @override
  String get skinsPreviewThemeLabel => 'Preview theme';

  @override
  String get skinsPreviewThemeLight => 'Light';

  @override
  String get skinsPreviewThemeDark => 'Dark';

  @override
  String get skinsPreviewWaveLabel => 'Waveform';

  @override
  String get skinsPreviewWaveYes => 'With waveform';

  @override
  String get skinsPreviewWaveNo => 'None yet';

  @override
  String get skinsPreviewFullscreen => 'Full screen';

  @override
  String get skinsPreviewExitFullscreen => 'Exit full screen';

  @override
  String get skinsPreviewPrevTrack => 'Previous sample track';

  @override
  String get skinsPreviewNextTrack => 'Next sample track';

  @override
  String skinsWarningsLine(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count invalid values in skin.json',
      one: '1 invalid value in skin.json',
    );
    return '$_temp0';
  }

  @override
  String get skinsWarningsView => 'View';

  @override
  String get skinsWarningsIntro =>
      'The app uses a fallback for each line; the skin can still be previewed and installed.';

  @override
  String skinsWarningsMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'and $count more',
      one: 'and 1 more',
    );
    return '$_temp0';
  }

  @override
  String skinsWarnMissing(String path, String fallback) {
    return '$path: missing value, $fallback';
  }

  @override
  String skinsWarnEmpty(String path, String fallback) {
    return '$path: empty value, $fallback';
  }

  @override
  String skinsWarnTruncated(String path, int length, int limit) {
    return '$path: $length characters long, trimmed to $limit';
  }

  @override
  String skinsWarnWrongType(String path, String expected, String fallback) {
    return '$path: wrong type (expected $expected), $fallback';
  }

  @override
  String skinsWarnOutOfRange(
    String path,
    String min,
    String max,
    String fallback,
  ) {
    return '$path: out of range ($min–$max), $fallback';
  }

  @override
  String skinsWarnReversedRange(String path, String fallback) {
    return '$path: reversed range, $fallback';
  }

  @override
  String skinsWarnUnknownValue(String path, String fallback) {
    return '$path: unknown value, $fallback';
  }

  @override
  String skinsWarnWrongCombination(String path) {
    return '$path: does not work with the other keys of this skin, left out';
  }

  @override
  String skinsWarnLowContrast(String path, String fallback) {
    return '$path: hard to read, $fallback';
  }

  @override
  String skinsWarnInvalidColor(String path, String fallback) {
    return '$path: not a valid colour, $fallback';
  }

  @override
  String skinsWarnInvalidPath(String path, String fallback) {
    return '$path: invalid path, $fallback';
  }

  @override
  String skinsWarnDroppedPart(String path, String part) {
    return '$path: invalid, dropped $part';
  }

  @override
  String skinsWarnUnsupportedPart(String path, String part) {
    return '$path: needs a newer app, dropped $part';
  }

  @override
  String skinsWarnPreviewNotFound(String path, String fallback) {
    return '$path: preview image not found in package, $fallback';
  }

  @override
  String skinsWarnPreviewTooLarge(String path, int limit, String fallback) {
    return '$path: image exceeds $limit KB, $fallback';
  }

  @override
  String skinsWarnPreviewUnreadable(String path, String fallback) {
    return '$path: preview image unreadable, $fallback';
  }

  @override
  String skinsWarnPreviewInvalidFormat(String path, String fallback) {
    return '$path: not a valid PNG/WebP image, $fallback';
  }

  @override
  String skinsWarnPreviewAnimated(String path, String fallback) {
    return '$path: animated preview image is not supported, $fallback';
  }

  @override
  String skinsWarnPreviewWrongExtension(String path, String fallback) {
    return '$path: file extension does not match image format, $fallback';
  }

  @override
  String skinsWarnPreviewDimTooLarge(
    String path,
    int width,
    int height,
    int limit,
    String fallback,
  ) {
    return '$path: image size $width×$height exceeds $limit px, $fallback';
  }

  @override
  String skinsWarnPreviewDimUnexpected(
    String path,
    int width,
    int height,
    int expectedWidth,
    int expectedHeight,
    String fallback,
  ) {
    return '$path: image size $width×$height (expected $expectedWidth×$expectedHeight), $fallback';
  }

  @override
  String get skinsWarnTypeString => 'text';

  @override
  String get skinsWarnTypeNumber => 'number';

  @override
  String get skinsWarnTypeInteger => 'integer';

  @override
  String get skinsWarnTypeBoolean => 'boolean';

  @override
  String get skinsWarnTypeObject => 'object';

  @override
  String get skinsWarnTypeNumberPair => 'number pair';

  @override
  String get skinsWarnTypePreviewSpec => 'preview image';

  @override
  String get skinsWarnTypePausedFrame => 'paused frame';

  @override
  String skinsWarnFallbackValue(String value) {
    return 'using $value';
  }

  @override
  String get skinsWarnFallbackEmpty => 'left empty';

  @override
  String get skinsWarnFallbackEmptyPreview => 'showing empty tile';

  @override
  String get skinsWarnFallbackCenterCrop => 'centre-cropped to fit';

  @override
  String get skinsWarnFallbackDefault => 'using default';

  @override
  String get skinsWarnFallbackDropped => 'dropped';

  @override
  String get skinsProblemTitle => 'Can\'t install skin';

  @override
  String skinsProblemFileBody(String file) {
    return '$file is not a valid skin package.';
  }

  @override
  String skinsProblemSkinBody(String skin) {
    return '$skin can\'t be installed.';
  }

  @override
  String skinsProblemNewerBody(String skin) {
    return '$skin requires a newer version of Hilody.';
  }

  @override
  String get skinsReasonMissingManifest => 'The package has no skin.json.';

  @override
  String skinsReasonDecodeFailed(String asset, String reason) {
    return 'Couldn\'t decode $asset ($reason).';
  }

  @override
  String get skinsReasonOtherOrigin =>
      'This skin is already installed from another source. Remove it first.';

  @override
  String get skinsReasonSameVersion =>
      'This skin is already installed at the same version.';

  @override
  String get skinsReasonOlderVersion =>
      'This package is older than the installed version.';

  @override
  String get skinsReasonFileReadFailed =>
      'Couldn\'t read the skin package file.';

  @override
  String get skinsReasonFileTooLarge =>
      'The skin package file is too large (max 1 MB).';

  @override
  String get skinsReasonFileTimedOut =>
      'Reading the skin package file timed out.';

  @override
  String skinsMismatchBody(String skin, String repo) {
    return 'The package for $skin downloaded from $repo does not match the repository catalog.';
  }

  @override
  String get skinsMismatchFieldId => 'Skin id';

  @override
  String get skinsMismatchFieldSchema => 'Schema version';

  @override
  String get skinsMismatchFieldParts => 'Skin parts';

  @override
  String skinsUpdated(String name) {
    return 'Updated $name.';
  }

  @override
  String skinsUpdateFailed(String name, String reason) {
    return 'Couldn\'t update $name: $reason';
  }

  @override
  String skinsUpdateAllDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Updated $count skins.',
      one: 'Updated 1 skin.',
    );
    return '$_temp0';
  }

  @override
  String skinsUpdateAllFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skins failed',
      one: '1 skin failed',
    );
    return '$_temp0';
  }

  @override
  String skinsRemoveTitle(String name) {
    return 'Remove $name?';
  }

  @override
  String get skinsRemoveBody => 'The skin will be removed from this device.';

  @override
  String get skinsRemoveRandomOff =>
      'Random skin will turn off with fewer than 2 readable skins left.';

  @override
  String get skinsRemoveConfirm => 'Remove';

  @override
  String skinsRemoved(String name) {
    return 'Removed $name.';
  }

  @override
  String skinsRemovedNote(String name, String note) {
    return 'Removed $name. $note';
  }

  @override
  String skinsRemoveFailed(String name) {
    return 'Couldn\'t remove $name.';
  }

  @override
  String get skinsReposFooter =>
      'Shared with the plugin store. Removing a repository keeps plugins and skins installed from it, but they no longer get updates.';

  @override
  String get skinsPreviewExport => 'Export preview images';

  @override
  String skinsPreviewExportSaved(String name) {
    return 'Saved $name';
  }

  @override
  String get skinsPreviewExportFailed => 'Couldn\'t export the preview images.';

  @override
  String skinsPreviewExportBrokenAsset(String asset) {
    return 'This skin has a broken file ($asset), so it can\'t be exported.';
  }

  @override
  String get skinsNoRepoWithSkins => 'No repository with skins yet';

  @override
  String get skinsNoRepoBodyAlone =>
      'Skins come from repositories: lists published by skin makers. Add a repository you trust.';

  @override
  String skinsRemoveLyrics(String style) {
    return 'Lyrics go back to $style.';
  }

  @override
  String get skinsRemoveBodyBoth =>
      'The skin will be removed from this device, lyrics and seek bar.';

  @override
  String get skinsFilterKindLyrics => 'Lyrics';

  @override
  String get skinsStateWaiting => 'Cannot be read · waiting';

  @override
  String get skinsPreviewTextLabel => 'Sample lyrics';

  @override
  String get skinsPreviewTextOriginal => 'Original';

  @override
  String get skinsPreviewTextTranslated => 'Translated';

  @override
  String get skinsBothParts => 'Lyrics + seek bar';

  @override
  String get skinsPreviewUseSet => 'Use the whole set';

  @override
  String get skinsPreviewInstallAndUseSet => 'Install and use the set';

  @override
  String get skinsPreviewSetInUse => 'Using the whole set';

  @override
  String get skinsPreviewOnlyLyrics => 'Lyrics only';

  @override
  String get skinsPreviewOnlySeekbar => 'Seek bar only';

  @override
  String get skinsPreviewLyricsInUse => 'Using the lyrics part.';

  @override
  String get skinsPreviewSeekbarInUse => 'Using the seek bar part.';

  @override
  String skinsUsingSet(String name) {
    return 'Using the whole “$name” set.';
  }

  @override
  String skinsUsingSetRandomOff(String name) {
    return 'Using the whole “$name” set. Random skin turned off.';
  }

  @override
  String skinsUsingLyricsOfSet(String name) {
    return 'Using the lyrics of “$name”.';
  }

  @override
  String skinsUsingSeekbarOfSet(String name) {
    return 'Using the seek bar of “$name”.';
  }

  @override
  String skinsUsingSeekbarOfSetRandomOff(String name) {
    return 'Using the seek bar of “$name”. Random skin turned off.';
  }
}
