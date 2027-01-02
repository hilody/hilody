import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_vi.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'gen/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('vi'),
  ];

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get navLibrary;

  /// No description provided for @navPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get navPlaylists;

  /// No description provided for @navSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get navSearch;

  /// No description provided for @navOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get navOnline;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @emptyHome.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet. Your music will show up here.'**
  String get emptyHome;

  /// No description provided for @emptySearch.
  ///
  /// In en, this message translates to:
  /// **'Search your music.'**
  String get emptySearch;

  /// No description provided for @proBadge.
  ///
  /// In en, this message translates to:
  /// **'Pro'**
  String get proBadge;

  /// No description provided for @tooltipToggleSidebar.
  ///
  /// In en, this message translates to:
  /// **'Show or hide the sidebar'**
  String get tooltipToggleSidebar;

  /// No description provided for @tooltipBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get tooltipBack;

  /// No description provided for @tooltipForward.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get tooltipForward;

  /// No description provided for @tooltipHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get tooltipHome;

  /// No description provided for @appComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get appComingSoon;

  /// No description provided for @appKeymap.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts'**
  String get appKeymap;

  /// No description provided for @appAiChat.
  ///
  /// In en, this message translates to:
  /// **'AI chat'**
  String get appAiChat;

  /// No description provided for @appSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get appSearch;

  /// No description provided for @appRescan.
  ///
  /// In en, this message translates to:
  /// **'Rescan library'**
  String get appRescan;

  /// No description provided for @appSidebarThemeTip.
  ///
  /// In en, this message translates to:
  /// **'Theme: {current} · tap to switch to {next}'**
  String appSidebarThemeTip(String current, String next);

  /// No description provided for @appSidebarSleepNoTrack.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer, no song playing'**
  String get appSidebarSleepNoTrack;

  /// No description provided for @appDbRefusedNewerTitle.
  ///
  /// In en, this message translates to:
  /// **'Data was created by a newer version of Hilody'**
  String get appDbRefusedNewerTitle;

  /// No description provided for @appDbRefusedIncompatibleTitle.
  ///
  /// In en, this message translates to:
  /// **'Data is not compatible with this version of Hilody'**
  String get appDbRefusedIncompatibleTitle;

  /// No description provided for @appDbRefusedNewerBody.
  ///
  /// In en, this message translates to:
  /// **'This database was created by a newer version of Hilody, so this version cannot open it. Update Hilody to the latest version to keep your data, or delete the database to start fresh.'**
  String get appDbRefusedNewerBody;

  /// No description provided for @appDbRefusedIncompatibleBody.
  ///
  /// In en, this message translates to:
  /// **'This database is not compatible with this version of Hilody and cannot be opened safely. Update Hilody to a matching version, or delete the database to start fresh.'**
  String get appDbRefusedIncompatibleBody;

  /// No description provided for @appDbRefusedDeleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete data and start over'**
  String get appDbRefusedDeleteAction;

  /// No description provided for @appDbRefusedConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete data and start over?'**
  String get appDbRefusedConfirmTitle;

  /// No description provided for @appDbRefusedConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This deletes Hilody\'s library data (scanned library, playlists, history), settings stored in the database, and installed plugins and skins, then restarts startup. Your music files on this device will not be affected.'**
  String get appDbRefusedConfirmBody;

  /// No description provided for @appDbRefusedConfirmCopies.
  ///
  /// In en, this message translates to:
  /// **'Music kept for offline listening will also be deleted.'**
  String get appDbRefusedConfirmCopies;

  /// No description provided for @appDbRefusedConfirmButton.
  ///
  /// In en, this message translates to:
  /// **'Delete and start over'**
  String get appDbRefusedConfirmButton;

  /// No description provided for @appDbRefusedCancelButton.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get appDbRefusedCancelButton;

  /// No description provided for @appDbRefusedDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete the database files. Try again or check file permissions.'**
  String get appDbRefusedDeleteFailed;

  /// No description provided for @appDbRefusedTechTitle.
  ///
  /// In en, this message translates to:
  /// **'Technical details'**
  String get appDbRefusedTechTitle;

  /// No description provided for @appDbRefusedCopyButton.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get appDbRefusedCopyButton;

  /// No description provided for @appDbRefusedCopied.
  ///
  /// In en, this message translates to:
  /// **'Technical details copied.'**
  String get appDbRefusedCopied;

  /// No description provided for @downloadWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting…'**
  String get downloadWaiting;

  /// No description provided for @downloadUnknown.
  ///
  /// In en, this message translates to:
  /// **'Downloading…'**
  String get downloadUnknown;

  /// No description provided for @downloadPercent.
  ///
  /// In en, this message translates to:
  /// **'Downloading {percent} %'**
  String downloadPercent(int percent);

  /// No description provided for @downloadRunning.
  ///
  /// In en, this message translates to:
  /// **'Downloading {percent} % · {amount}'**
  String downloadRunning(int percent, String amount);

  /// No description provided for @downloadInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get downloadInstalling;

  /// No description provided for @downloadInstallingNamed.
  ///
  /// In en, this message translates to:
  /// **'Installing {name}'**
  String downloadInstallingNamed(String name);

  /// No description provided for @downloadCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel download of {name}'**
  String downloadCancel(String name);

  /// No description provided for @downloadRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again: {name}'**
  String downloadRetry(String name);

  /// No description provided for @downloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed. Check your network and try again.'**
  String get downloadFailed;

  /// No description provided for @searchFieldHint.
  ///
  /// In en, this message translates to:
  /// **'Search songs, albums, artists'**
  String get searchFieldHint;

  /// No description provided for @searchFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Search your music'**
  String get searchFieldLabel;

  /// No description provided for @searchAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get searchAll;

  /// No description provided for @searchPlaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Search in'**
  String get searchPlaceTitle;

  /// No description provided for @searchPlaceButton.
  ///
  /// In en, this message translates to:
  /// **'Searching in: {name}'**
  String searchPlaceButton(String name);

  /// No description provided for @searchPlaceLibraryLine.
  ///
  /// In en, this message translates to:
  /// **'Music on this device and music you added'**
  String get searchPlaceLibraryLine;

  /// No description provided for @searchPlaceAsk.
  ///
  /// In en, this message translates to:
  /// **'Search for “{query}” on {source}'**
  String searchPlaceAsk(String query, String source);

  /// No description provided for @searchSourceOfflineMessage.
  ///
  /// In en, this message translates to:
  /// **'Choose Library to search the music on this device.'**
  String get searchSourceOfflineMessage;

  /// No description provided for @searchSourceNoResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing found for “{query}” on {source}.'**
  String searchSourceNoResults(String query, String source);

  /// No description provided for @searchSourceNoResultsHint.
  ///
  /// In en, this message translates to:
  /// **'Try other keywords, or choose another place.'**
  String get searchSourceNoResultsHint;

  /// No description provided for @searchEverywhereLine.
  ///
  /// In en, this message translates to:
  /// **'Library and {count, plural, =1{1 music source} other{{count} music sources}}'**
  String searchEverywhereLine(int count);

  /// No description provided for @searchEverywhereAllKinds.
  ///
  /// In en, this message translates to:
  /// **'Library, music sources and cloud'**
  String get searchEverywhereAllKinds;

  /// No description provided for @searchEverywhereCloudLine.
  ///
  /// In en, this message translates to:
  /// **'Library and cloud'**
  String get searchEverywhereCloudLine;

  /// No description provided for @searchPlaceKinds.
  ///
  /// In en, this message translates to:
  /// **'Source type'**
  String get searchPlaceKinds;

  /// No description provided for @searchPlaceResults.
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get searchPlaceResults;

  /// No description provided for @searchPlaceFilterHint.
  ///
  /// In en, this message translates to:
  /// **'Find a source'**
  String get searchPlaceFilterHint;

  /// No description provided for @searchPlacePinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get searchPlacePinned;

  /// No description provided for @searchScopeLabel.
  ///
  /// In en, this message translates to:
  /// **'Sources to search'**
  String get searchScopeLabel;

  /// No description provided for @searchEverywhereAsk.
  ///
  /// In en, this message translates to:
  /// **'Search for “{query}” everywhere'**
  String searchEverywhereAsk(String query);

  /// No description provided for @searchEverywhereNoResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing found for “{query}” anywhere.'**
  String searchEverywhereNoResults(String query);

  /// No description provided for @searchEverywhereSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching'**
  String get searchEverywhereSearching;

  /// No description provided for @searchEverywhereNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing found.'**
  String get searchEverywhereNothing;

  /// No description provided for @searchEverywhereHidden.
  ///
  /// In en, this message translates to:
  /// **'Some sources have a problem. Turn off “With results” to see them.'**
  String get searchEverywhereHidden;

  /// No description provided for @searchOnlyResults.
  ///
  /// In en, this message translates to:
  /// **'With results'**
  String get searchOnlyResults;

  /// No description provided for @searchPlaceNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'No answer'**
  String get searchPlaceNoAnswer;

  /// No description provided for @searchPlaceNothing.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get searchPlaceNothing;

  /// No description provided for @searchPlaceRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry {source}'**
  String searchPlaceRetry(String source);

  /// No description provided for @searchMorePlaces.
  ///
  /// In en, this message translates to:
  /// **'Show {count, plural, =1{1 more source} other{{count} more sources}}'**
  String searchMorePlaces(int count);

  /// No description provided for @searchPlacesFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 source didn\'t answer} other{{count} sources didn\'t answer}}'**
  String searchPlacesFailed(int count);

  /// No description provided for @searchNoResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing found for “{query}”.'**
  String searchNoResults(String query);

  /// No description provided for @searchNoResultsHint.
  ///
  /// In en, this message translates to:
  /// **'Try fewer words or type less.'**
  String get searchNoResultsHint;

  /// No description provided for @searchFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search'**
  String get searchFailed;

  /// No description provided for @searchAlbumsFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search albums'**
  String get searchAlbumsFailed;

  /// No description provided for @searchArtistsFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t search artists'**
  String get searchArtistsFailed;

  /// No description provided for @searchSongsCapped.
  ///
  /// In en, this message translates to:
  /// **'Showing the first {shown} of {total} songs in the library. Add a word to narrow the results.'**
  String searchSongsCapped(int shown, int total);

  /// No description provided for @searchAlbumsCapped.
  ///
  /// In en, this message translates to:
  /// **'Showing the first {shown} of {total} albums. Add a word to narrow the results.'**
  String searchAlbumsCapped(int shown, int total);

  /// No description provided for @searchArtistsCapped.
  ///
  /// In en, this message translates to:
  /// **'Showing the first {shown} of {total} artists. Add a word to narrow the results.'**
  String searchArtistsCapped(int shown, int total);

  /// No description provided for @appMinimisedLabel.
  ///
  /// In en, this message translates to:
  /// **'{name}, minimised'**
  String appMinimisedLabel(String name);

  /// No description provided for @appMinimisedLabelDetail.
  ///
  /// In en, this message translates to:
  /// **'{name}, {detail}, minimised'**
  String appMinimisedLabelDetail(String name, String detail);

  /// No description provided for @appMinimisedShowCards.
  ///
  /// In en, this message translates to:
  /// **'Show cards'**
  String get appMinimisedShowCards;

  /// No description provided for @appMinimisedOpen.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item open} other{{count} items open}}'**
  String appMinimisedOpen(int count);

  /// No description provided for @appMinimisedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} items minimised'**
  String appMinimisedCount(int count);

  /// No description provided for @appMinimisedCloseAll.
  ///
  /// In en, this message translates to:
  /// **'Close all'**
  String get appMinimisedCloseAll;

  /// No description provided for @appMinimisedCloseAllTitle.
  ///
  /// In en, this message translates to:
  /// **'Close all {count} items?'**
  String appMinimisedCloseAllTitle(int count);

  /// No description provided for @appMinimisedCloseAllWeb.
  ///
  /// In en, this message translates to:
  /// **'Text you were typing on the page will be lost. You stay signed in.'**
  String get appMinimisedCloseAllWeb;

  /// No description provided for @appMinimisedAnswering.
  ///
  /// In en, this message translates to:
  /// **'Answering'**
  String get appMinimisedAnswering;

  /// No description provided for @appMinimisedNeedsUser.
  ///
  /// In en, this message translates to:
  /// **'Needs your OK'**
  String get appMinimisedNeedsUser;

  /// No description provided for @appMinimisedAnswered.
  ///
  /// In en, this message translates to:
  /// **'Answered'**
  String get appMinimisedAnswered;

  /// No description provided for @appMinimisedFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get appMinimisedFailed;

  /// No description provided for @appMinimisedCountDetail.
  ///
  /// In en, this message translates to:
  /// **'{name}, {detail}, {count} items minimised'**
  String appMinimisedCountDetail(String name, String detail, int count);

  /// No description provided for @appMinimisedNeedsUserAnnounce.
  ///
  /// In en, this message translates to:
  /// **'AI chat needs your OK'**
  String get appMinimisedNeedsUserAnnounce;

  /// No description provided for @scanSetupWelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Hilody'**
  String get scanSetupWelcomeTitle;

  /// No description provided for @scanSetupWelcomeSubtitle.
  ///
  /// In en, this message translates to:
  /// **'A few basics to set up. You can change them in Settings at any time.'**
  String get scanSetupWelcomeSubtitle;

  /// No description provided for @scanSetupPermissionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get scanSetupPermissionsTitle;

  /// No description provided for @scanSetupPermissionAudioTitle.
  ///
  /// In en, this message translates to:
  /// **'Music and audio'**
  String get scanSetupPermissionAudioTitle;

  /// No description provided for @scanSetupPermissionAudioSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Find and play songs on the device, read .lrc lyrics'**
  String get scanSetupPermissionAudioSubtitle;

  /// No description provided for @scanSetupPermissionImagesTitle.
  ///
  /// In en, this message translates to:
  /// **'Photos and videos'**
  String get scanSetupPermissionImagesTitle;

  /// No description provided for @scanSetupPermissionImagesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Only to read cover art (cover.jpg) in music folders. Hilody does not look at your photos or videos.'**
  String get scanSetupPermissionImagesSubtitle;

  /// No description provided for @scanSetupPermissionAllowedLabel.
  ///
  /// In en, this message translates to:
  /// **'Allowed'**
  String get scanSetupPermissionAllowedLabel;

  /// No description provided for @scanSetupPermissionMissingLabel.
  ///
  /// In en, this message translates to:
  /// **'Not allowed'**
  String get scanSetupPermissionMissingLabel;

  /// No description provided for @scanSetupPermissionsGranted.
  ///
  /// In en, this message translates to:
  /// **'All permissions allowed'**
  String get scanSetupPermissionsGranted;

  /// No description provided for @scanSetupPermissionsGrantedDesc.
  ///
  /// In en, this message translates to:
  /// **'Music and audio · Photos and videos'**
  String get scanSetupPermissionsGrantedDesc;

  /// No description provided for @scanSetupGrant.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get scanSetupGrant;

  /// No description provided for @scanSetupGrantMissing.
  ///
  /// In en, this message translates to:
  /// **'Allow the missing permission'**
  String get scanSetupGrantMissing;

  /// No description provided for @scanSetupOpenAppSettings.
  ///
  /// In en, this message translates to:
  /// **'Open app settings'**
  String get scanSetupOpenAppSettings;

  /// No description provided for @scanSetupPermissionNote.
  ///
  /// In en, this message translates to:
  /// **'Both are needed to continue. Hilody does not ask for “All files access”.'**
  String get scanSetupPermissionNote;

  /// No description provided for @scanSetupPermissionBlockedNote.
  ///
  /// In en, this message translates to:
  /// **'Android will not ask again because the permission was denied several times. Turn on both permissions in Settings › Apps › Hilody › Permissions, then come back here.'**
  String get scanSetupPermissionBlockedNote;

  /// No description provided for @scanSetupAudioDenied.
  ///
  /// In en, this message translates to:
  /// **'Music permission is needed to find songs on the device.'**
  String get scanSetupAudioDenied;

  /// No description provided for @scanSetupImagesDenied.
  ///
  /// In en, this message translates to:
  /// **'Photos permission is needed to read cover art in music folders.'**
  String get scanSetupImagesDenied;

  /// No description provided for @scanSetupImagesLimited.
  ///
  /// In en, this message translates to:
  /// **'Choosing only some photos cannot read cover.jpg: choose “Allow all”.'**
  String get scanSetupImagesLimited;

  /// No description provided for @scanSetupAppearanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get scanSetupAppearanceTitle;

  /// No description provided for @scanSetupThemeLabel.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get scanSetupThemeLabel;

  /// No description provided for @scanSetupLanguageLabel.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get scanSetupLanguageLabel;

  /// No description provided for @scanSetupThemeSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get scanSetupThemeSystem;

  /// No description provided for @scanSetupThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get scanSetupThemeDark;

  /// No description provided for @scanSetupThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get scanSetupThemeLight;

  /// No description provided for @scanSetupLanguageVietnamese.
  ///
  /// In en, this message translates to:
  /// **'Tiếng Việt'**
  String get scanSetupLanguageVietnamese;

  /// No description provided for @scanSetupLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get scanSetupLanguageEnglish;

  /// No description provided for @scanSetupTabsTitle.
  ///
  /// In en, this message translates to:
  /// **'Library tabs'**
  String get scanSetupTabsTitle;

  /// No description provided for @scanSetupTabsHint.
  ///
  /// In en, this message translates to:
  /// **'Turn on the tabs you want, drag to reorder. At least one tab stays on.'**
  String get scanSetupTabsHint;

  /// No description provided for @scanSetupTabShow.
  ///
  /// In en, this message translates to:
  /// **'Show the {tab} tab'**
  String scanSetupTabShow(String tab);

  /// No description provided for @scanSetupTabDrag.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder'**
  String get scanSetupTabDrag;

  /// No description provided for @scanSetupTabLocked.
  ///
  /// In en, this message translates to:
  /// **'At least one tab stays on'**
  String get scanSetupTabLocked;

  /// No description provided for @scanSetupFoldersTitle.
  ///
  /// In en, this message translates to:
  /// **'Music folders'**
  String get scanSetupFoldersTitle;

  /// No description provided for @scanSetupFoldersHint.
  ///
  /// In en, this message translates to:
  /// **'Hilody scans these folders and everything inside them.'**
  String get scanSetupFoldersHint;

  /// No description provided for @scanSetupFoldersHintCount.
  ///
  /// In en, this message translates to:
  /// **'Hilody scans these folders · about {count, plural, =1{1 song} other{{count} songs}}'**
  String scanSetupFoldersHintCount(int count);

  /// No description provided for @scanSetupFoldersNeedPermission.
  ///
  /// In en, this message translates to:
  /// **'Allow music access to see the folders that have music.'**
  String get scanSetupFoldersNeedPermission;

  /// No description provided for @scanSetupFoldersEmpty.
  ///
  /// In en, this message translates to:
  /// **'No folder chosen yet.'**
  String get scanSetupFoldersEmpty;

  /// No description provided for @scanSetupFoldersNoSystemMusic.
  ///
  /// In en, this message translates to:
  /// **'Hilody could not find the system Music folder. Add the folder that holds your music.'**
  String get scanSetupFoldersNoSystemMusic;

  /// No description provided for @scanSetupAddFolder.
  ///
  /// In en, this message translates to:
  /// **'Add folder'**
  String get scanSetupAddFolder;

  /// No description provided for @scanSetupAddFolderDialog.
  ///
  /// In en, this message translates to:
  /// **'Add folder…'**
  String get scanSetupAddFolderDialog;

  /// No description provided for @scanSetupFolderSuggested.
  ///
  /// In en, this message translates to:
  /// **'Suggested'**
  String get scanSetupFolderSuggested;

  /// No description provided for @scanSetupFolderRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String scanSetupFolderRemove(String name);

  /// No description provided for @scanSetupFolderSongs.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String scanSetupFolderSongs(int count);

  /// No description provided for @scanSetupFolderPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Add music folders'**
  String get scanSetupFolderPickerTitle;

  /// No description provided for @scanSetupFolderPickerHint.
  ///
  /// In en, this message translates to:
  /// **'Folders with music that Android found. Music you just copied to the phone may not be here until Android rescans.'**
  String get scanSetupFolderPickerHint;

  /// No description provided for @scanSetupFolderSheetLoading.
  ///
  /// In en, this message translates to:
  /// **'Looking for folders with music…'**
  String get scanSetupFolderSheetLoading;

  /// No description provided for @scanSetupNoMusicTitle.
  ///
  /// In en, this message translates to:
  /// **'Android sees no music yet'**
  String get scanSetupNoMusicTitle;

  /// No description provided for @scanSetupNoMusicBody.
  ///
  /// In en, this message translates to:
  /// **'Music you just copied to the phone often does not show up until Android rescans.'**
  String get scanSetupNoMusicBody;

  /// No description provided for @scanSetupNoMusicCard.
  ///
  /// In en, this message translates to:
  /// **'Android sees no music on this phone yet. Music you just copied often does not show up until Android rescans.'**
  String get scanSetupNoMusicCard;

  /// No description provided for @scanSetupRescan.
  ///
  /// In en, this message translates to:
  /// **'Rescan'**
  String get scanSetupRescan;

  /// No description provided for @scanSetupRescanRow.
  ///
  /// In en, this message translates to:
  /// **'Can\'t see your folder? Rescan'**
  String get scanSetupRescanRow;

  /// No description provided for @scanSetupRescanning.
  ///
  /// In en, this message translates to:
  /// **'Rescanning…'**
  String get scanSetupRescanning;

  /// No description provided for @scanSetupRescanningBody.
  ///
  /// In en, this message translates to:
  /// **'Android is looking for music in the folders of internal storage and the SD card (Music and Download first).'**
  String get scanSetupRescanningBody;

  /// No description provided for @scanSetupRescanningSheetNote.
  ///
  /// In en, this message translates to:
  /// **'If you close this sheet, Android keeps scanning.'**
  String get scanSetupRescanningSheetNote;

  /// No description provided for @scanSetupRescanDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Rescanned · Android found 1 song.} other{Rescanned · Android found {count} songs.}}'**
  String scanSetupRescanDone(int count);

  /// No description provided for @scanSetupStillNoMusicTitle.
  ///
  /// In en, this message translates to:
  /// **'Still no music found'**
  String get scanSetupStillNoMusicTitle;

  /// No description provided for @scanSetupStillNoMusicBody.
  ///
  /// In en, this message translates to:
  /// **'Android rescanned but found no music files.'**
  String get scanSetupStillNoMusicBody;

  /// No description provided for @scanSetupStillNoMusicTipShared.
  ///
  /// In en, this message translates to:
  /// **'Music must be in shared storage (for example Music or Download), not inside another app\'s Android › data folder.'**
  String get scanSetupStillNoMusicTipShared;

  /// No description provided for @scanSetupStillNoMusicTipRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart the phone so Android rescans all storage, then reopen Hilody.'**
  String get scanSetupStillNoMusicTipRestart;

  /// No description provided for @scanSetupStillNoMusicCard.
  ///
  /// In en, this message translates to:
  /// **'Android still sees no music.'**
  String get scanSetupStillNoMusicCard;

  /// No description provided for @scanSetupRescanFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not rescan.'**
  String get scanSetupRescanFailed;

  /// No description provided for @scanSetupFolderListFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not load the folder list'**
  String get scanSetupFolderListFailedTitle;

  /// No description provided for @scanSetupFolderListFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Android did not answer in time or reported an error.'**
  String get scanSetupFolderListFailedBody;

  /// No description provided for @scanSetupExclusionSheetLoading.
  ///
  /// In en, this message translates to:
  /// **'Looking for sub-folders…'**
  String get scanSetupExclusionSheetLoading;

  /// No description provided for @scanSetupExclusionListFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the sub-folder list'**
  String get scanSetupExclusionListFailed;

  /// No description provided for @scanSetupSheetCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get scanSetupSheetCancel;

  /// No description provided for @scanSetupExclusionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Excluded'**
  String get scanSetupExclusionsTitle;

  /// No description provided for @scanSetupExclusionsHint.
  ///
  /// In en, this message translates to:
  /// **'Skip these sub-folders when scanning (ringtones, recordings…).'**
  String get scanSetupExclusionsHint;

  /// No description provided for @scanSetupExclusionsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No folder excluded.'**
  String get scanSetupExclusionsEmpty;

  /// No description provided for @scanSetupAddExclusion.
  ///
  /// In en, this message translates to:
  /// **'Add excluded folder'**
  String get scanSetupAddExclusion;

  /// No description provided for @scanSetupAddExclusionDialog.
  ///
  /// In en, this message translates to:
  /// **'Add excluded folder…'**
  String get scanSetupAddExclusionDialog;

  /// No description provided for @scanSetupRefusedAlreadyChosen.
  ///
  /// In en, this message translates to:
  /// **'“{folder}” is already chosen.'**
  String scanSetupRefusedAlreadyChosen(String folder);

  /// No description provided for @scanSetupRefusedInside.
  ///
  /// In en, this message translates to:
  /// **'“{folder}” is already inside “{root}”.'**
  String scanSetupRefusedInside(String folder, String root);

  /// No description provided for @scanSetupRefusedContains.
  ///
  /// In en, this message translates to:
  /// **'“{folder}” contains “{root}”, which is already chosen.'**
  String scanSetupRefusedContains(String folder, String root);

  /// No description provided for @scanSetupRefusedTooBroad.
  ///
  /// In en, this message translates to:
  /// **'“{folder}” is too broad to scan.'**
  String scanSetupRefusedTooBroad(String folder);

  /// No description provided for @scanSetupRefusedNotFolder.
  ///
  /// In en, this message translates to:
  /// **'“{folder}” is not a folder.'**
  String scanSetupRefusedNotFolder(String folder);

  /// No description provided for @scanSetupRefusedOutside.
  ///
  /// In en, this message translates to:
  /// **'“{folder}” is not inside a music folder.'**
  String scanSetupRefusedOutside(String folder);

  /// No description provided for @scanSetupRefusedAlreadyExcluded.
  ///
  /// In en, this message translates to:
  /// **'“{folder}” is already excluded.'**
  String scanSetupRefusedAlreadyExcluded(String folder);

  /// No description provided for @scanSetupWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save that change. Try again.'**
  String get scanSetupWriteFailed;

  /// No description provided for @scanSetupNext.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get scanSetupNext;

  /// No description provided for @scanSetupNextDisabled.
  ///
  /// In en, this message translates to:
  /// **'Add at least one music folder'**
  String get scanSetupNextDisabled;

  /// No description provided for @scanSetupNextBusy.
  ///
  /// In en, this message translates to:
  /// **'Finishing…'**
  String get scanSetupNextBusy;

  /// No description provided for @scanSetupLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load this section.'**
  String get scanSetupLoadFailed;

  /// No description provided for @scanSetupRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get scanSetupRetry;

  /// No description provided for @scanVolumeICloudDrive.
  ///
  /// In en, this message translates to:
  /// **'iCloud Drive'**
  String get scanVolumeICloudDrive;

  /// No description provided for @scanVolumeInternal.
  ///
  /// In en, this message translates to:
  /// **'Internal storage'**
  String get scanVolumeInternal;

  /// No description provided for @scanVolumeSdCard.
  ///
  /// In en, this message translates to:
  /// **'SD card'**
  String get scanVolumeSdCard;

  /// No description provided for @scanVolumeUsb.
  ///
  /// In en, this message translates to:
  /// **'USB drive'**
  String get scanVolumeUsb;

  /// No description provided for @scanHomeScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning the library'**
  String get scanHomeScanning;

  /// No description provided for @scanHomeProgress.
  ///
  /// In en, this message translates to:
  /// **'Reading tags and covers · {done} / {total} songs'**
  String scanHomeProgress(int done, int total);

  /// No description provided for @scanHomeAdded.
  ///
  /// In en, this message translates to:
  /// **'{added, plural, =1{Added 1 song} other{Added {added} songs}}'**
  String scanHomeAdded(int added);

  /// No description provided for @scanHomeAddedDetail.
  ///
  /// In en, this message translates to:
  /// **'{albums, plural, =1{1 album} other{{albums} albums}} · {artists, plural, =1{1 artist} other{{artists} artists}}'**
  String scanHomeAddedDetail(int albums, int artists);

  /// No description provided for @scanHomeNoTracks.
  ///
  /// In en, this message translates to:
  /// **'No songs found'**
  String get scanHomeNoTracks;

  /// No description provided for @scanHomeChangeFolders.
  ///
  /// In en, this message translates to:
  /// **'Change folders'**
  String get scanHomeChangeFolders;

  /// No description provided for @scanHomeNoTracksDetail.
  ///
  /// In en, this message translates to:
  /// **'Add another folder or remove some exclusions'**
  String get scanHomeNoTracksDetail;

  /// No description provided for @scanHomeFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not scan the library'**
  String get scanHomeFailed;

  /// No description provided for @scanHomeFailedDetail.
  ///
  /// In en, this message translates to:
  /// **'Could not read the music folders. Check access and try again.'**
  String get scanHomeFailedDetail;

  /// No description provided for @scanHomeRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get scanHomeRetry;

  /// No description provided for @scanFolderPickerExcludeTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a folder to exclude'**
  String get scanFolderPickerExcludeTitle;

  /// No description provided for @scanFolderPickerExcludeCaption.
  ///
  /// In en, this message translates to:
  /// **'Songs in the folder you choose and all its sub-folders will not show in the library. The files stay as they are.'**
  String get scanFolderPickerExcludeCaption;

  /// No description provided for @scanFolderPickerExcludeThis.
  ///
  /// In en, this message translates to:
  /// **'Exclude “{name}”'**
  String scanFolderPickerExcludeThis(String name);

  /// No description provided for @scanFolderPickerExcludeRoot.
  ///
  /// In en, this message translates to:
  /// **'Exclude this folder'**
  String get scanFolderPickerExcludeRoot;

  /// No description provided for @scanFolderPickerUseThis.
  ///
  /// In en, this message translates to:
  /// **'Use this folder'**
  String get scanFolderPickerUseThis;

  /// No description provided for @scanFolderPickerAlreadyMusic.
  ///
  /// In en, this message translates to:
  /// **'Already a music folder'**
  String get scanFolderPickerAlreadyMusic;

  /// No description provided for @scanFolderPickerAlreadyMusicLine.
  ///
  /// In en, this message translates to:
  /// **'Already a music folder · {folders, plural, =0{{songs, plural, =1{1 song} other{{songs} songs}}} other{{songs, plural, =0{{folders, plural, =1{1 folder} other{{folders} folders}}} other{{songs, plural, =1{1 song} other{{songs} songs}} · {folders, plural, =1{1 folder} other{{folders} folders}}}}}}'**
  String scanFolderPickerAlreadyMusicLine(int songs, int folders);

  /// No description provided for @scanFolderPickerInsideMusic.
  ///
  /// In en, this message translates to:
  /// **'Already inside a music folder'**
  String get scanFolderPickerInsideMusic;

  /// No description provided for @scanFolderPickerContainsMusic.
  ///
  /// In en, this message translates to:
  /// **'Contains the music folder “{name}”'**
  String scanFolderPickerContainsMusic(String name);

  /// No description provided for @scanFolderPickerExcluded.
  ///
  /// In en, this message translates to:
  /// **'Excluded'**
  String get scanFolderPickerExcluded;

  /// No description provided for @scanFolderPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No sub-folders.'**
  String get scanFolderPickerEmpty;

  /// No description provided for @scanFolderPickerLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading folders…'**
  String get scanFolderPickerLoading;

  /// No description provided for @scanFolderPickerFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the folders'**
  String get scanFolderPickerFailed;

  /// No description provided for @scanFolderPickerUpHint.
  ///
  /// In en, this message translates to:
  /// **'Go to the parent folder'**
  String get scanFolderPickerUpHint;

  /// No description provided for @scanFolderPickerLevelLabel.
  ///
  /// In en, this message translates to:
  /// **'{title}, in {path}'**
  String scanFolderPickerLevelLabel(String title, String path);

  /// No description provided for @scanFolderPickerStorage.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get scanFolderPickerStorage;

  /// No description provided for @playbackNavQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get playbackNavQueue;

  /// No description provided for @playbackPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get playbackPlay;

  /// No description provided for @playbackPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get playbackPause;

  /// No description provided for @playbackPauseLoading.
  ///
  /// In en, this message translates to:
  /// **'Pause, loading'**
  String get playbackPauseLoading;

  /// No description provided for @playbackLoadingText.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get playbackLoadingText;

  /// No description provided for @playbackOpenSongInfo.
  ///
  /// In en, this message translates to:
  /// **'Open song info'**
  String get playbackOpenSongInfo;

  /// No description provided for @playbackRowLoading.
  ///
  /// In en, this message translates to:
  /// **'loading'**
  String get playbackRowLoading;

  /// No description provided for @playbackAnnounceLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading {title}'**
  String playbackAnnounceLoading(String title);

  /// No description provided for @playbackNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get playbackNext;

  /// No description provided for @playbackPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get playbackPrevious;

  /// No description provided for @playbackShuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get playbackShuffle;

  /// No description provided for @playbackRepeatOff.
  ///
  /// In en, this message translates to:
  /// **'Stop at the end'**
  String get playbackRepeatOff;

  /// No description provided for @playbackRepeatOne.
  ///
  /// In en, this message translates to:
  /// **'Repeat this song'**
  String get playbackRepeatOne;

  /// No description provided for @playbackRepeatTimes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Repeat this song 1 more time} other{Repeat this song {count} more times}}'**
  String playbackRepeatTimes(int count);

  /// No description provided for @playbackRepeatAll.
  ///
  /// In en, this message translates to:
  /// **'Repeat the whole queue'**
  String get playbackRepeatAll;

  /// No description provided for @playbackRepeatAllShuffled.
  ///
  /// In en, this message translates to:
  /// **'Repeat the whole queue, reshuffled every pass'**
  String get playbackRepeatAllShuffled;

  /// No description provided for @playbackRepeatFewer.
  ///
  /// In en, this message translates to:
  /// **'One time fewer'**
  String get playbackRepeatFewer;

  /// No description provided for @playbackRepeatMore.
  ///
  /// In en, this message translates to:
  /// **'One time more'**
  String get playbackRepeatMore;

  /// No description provided for @playbackFavoriteAdd.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get playbackFavoriteAdd;

  /// No description provided for @playbackFavoriteRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get playbackFavoriteRemove;

  /// No description provided for @playbackSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get playbackSleepTimer;

  /// No description provided for @playbackLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get playbackLyrics;

  /// No description provided for @playbackVolume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get playbackVolume;

  /// No description provided for @playbackMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get playbackMute;

  /// No description provided for @playbackUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get playbackUnmute;

  /// No description provided for @playbackExpand.
  ///
  /// In en, this message translates to:
  /// **'Open Now Playing'**
  String get playbackExpand;

  /// No description provided for @playbackOpenNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Open Now Playing'**
  String get playbackOpenNowPlaying;

  /// No description provided for @playbackPlayer.
  ///
  /// In en, this message translates to:
  /// **'Player'**
  String get playbackPlayer;

  /// No description provided for @playbackSeek.
  ///
  /// In en, this message translates to:
  /// **'Playback position'**
  String get playbackSeek;

  /// No description provided for @playbackSeekCancel.
  ///
  /// In en, this message translates to:
  /// **'Release to cancel'**
  String get playbackSeekCancel;

  /// No description provided for @playbackPositionValue.
  ///
  /// In en, this message translates to:
  /// **'{position} of {duration}'**
  String playbackPositionValue(String position, String duration);

  /// No description provided for @playbackNoticeSkipped.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}”: file is gone'**
  String playbackNoticeSkipped(String title);

  /// No description provided for @playbackNoticeSkippedMany.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}” and {others} more: files are gone'**
  String playbackNoticeSkippedMany(String title, String others);

  /// No description provided for @playbackNoticeFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not play “{title}”'**
  String playbackNoticeFailed(String title);

  /// No description provided for @playbackStopAndClear.
  ///
  /// In en, this message translates to:
  /// **'Stop playback'**
  String get playbackStopAndClear;

  /// No description provided for @playbackBubbleShow.
  ///
  /// In en, this message translates to:
  /// **'Show the player'**
  String get playbackBubbleShow;

  /// No description provided for @playbackBubbleChangeStyle.
  ///
  /// In en, this message translates to:
  /// **'Change style'**
  String get playbackBubbleChangeStyle;

  /// No description provided for @playbackSwitchToBubble.
  ///
  /// In en, this message translates to:
  /// **'Switch to bubble'**
  String get playbackSwitchToBubble;

  /// No description provided for @playbackStoppedAnnouncement.
  ///
  /// In en, this message translates to:
  /// **'Playback stopped'**
  String get playbackStoppedAnnouncement;

  /// No description provided for @playbackNoticeFirstTrack.
  ///
  /// In en, this message translates to:
  /// **'This is the first track'**
  String get playbackNoticeFirstTrack;

  /// No description provided for @playbackNoticeQueueEnd.
  ///
  /// In en, this message translates to:
  /// **'End of the queue'**
  String get playbackNoticeQueueEnd;

  /// No description provided for @playbackNoticeQueueEmpty.
  ///
  /// In en, this message translates to:
  /// **'The queue is empty'**
  String get playbackNoticeQueueEmpty;

  /// No description provided for @playbackNoticeFocusDenied.
  ///
  /// In en, this message translates to:
  /// **'Could not play: another app is using the audio'**
  String get playbackNoticeFocusDenied;

  /// No description provided for @playbackNoticeRepeatOff.
  ///
  /// In en, this message translates to:
  /// **'Repeat: off'**
  String get playbackNoticeRepeatOff;

  /// No description provided for @playbackNoticeRepeatAll.
  ///
  /// In en, this message translates to:
  /// **'Repeat: whole queue'**
  String get playbackNoticeRepeatAll;

  /// No description provided for @playbackNoticeRepeatOne.
  ///
  /// In en, this message translates to:
  /// **'Repeat: this song'**
  String get playbackNoticeRepeatOne;

  /// No description provided for @playbackNoticeRepeatDropped.
  ///
  /// In en, this message translates to:
  /// **'Song changed, repeat not set'**
  String get playbackNoticeRepeatDropped;

  /// No description provided for @playbackNoticeRepeatThis.
  ///
  /// In en, this message translates to:
  /// **'Repeat this song'**
  String get playbackNoticeRepeatThis;

  /// No description provided for @playbackRepeatAllModes.
  ///
  /// In en, this message translates to:
  /// **'All repeat modes…'**
  String get playbackRepeatAllModes;

  /// No description provided for @playbackSidebarOpen.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get playbackSidebarOpen;

  /// No description provided for @playbackSidebarClose.
  ///
  /// In en, this message translates to:
  /// **'Close menu'**
  String get playbackSidebarClose;

  /// No description provided for @playbackQueueMobileCounts.
  ///
  /// In en, this message translates to:
  /// **'{position}/{total} · {remaining} left'**
  String playbackQueueMobileCounts(int position, int total, String remaining);

  /// No description provided for @playbackRemainingHoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String playbackRemainingHoursMinutes(int hours, int minutes);

  /// No description provided for @playbackRemainingMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String playbackRemainingMinutes(int minutes);

  /// No description provided for @playbackRemainingUnderMinute.
  ///
  /// In en, this message translates to:
  /// **'under 1 min'**
  String get playbackRemainingUnderMinute;

  /// No description provided for @playbackMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get playbackMore;

  /// No description provided for @playbackNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get playbackNowPlaying;

  /// No description provided for @playbackMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimise'**
  String get playbackMinimize;

  /// No description provided for @playbackQueueSelectMany.
  ///
  /// In en, this message translates to:
  /// **'Select several'**
  String get playbackQueueSelectMany;

  /// No description provided for @playbackQueueAddTracks.
  ///
  /// In en, this message translates to:
  /// **'Add tracks'**
  String get playbackQueueAddTracks;

  /// No description provided for @playbackQueueCleanup.
  ///
  /// In en, this message translates to:
  /// **'Clean up'**
  String get playbackQueueCleanup;

  /// No description provided for @playbackQueueSavePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Save as playlist'**
  String get playbackQueueSavePlaylist;

  /// No description provided for @playbackQueueCleanupTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove from queue'**
  String get playbackQueueCleanupTitle;

  /// No description provided for @playbackCleanupDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Duplicate tracks'**
  String get playbackCleanupDuplicates;

  /// No description provided for @playbackCleanupBefore.
  ///
  /// In en, this message translates to:
  /// **'Earlier tracks'**
  String get playbackCleanupBefore;

  /// No description provided for @playbackCleanupAfter.
  ///
  /// In en, this message translates to:
  /// **'Later tracks'**
  String get playbackCleanupAfter;

  /// No description provided for @playbackCleanupAll.
  ///
  /// In en, this message translates to:
  /// **'All except the current track'**
  String get playbackCleanupAll;

  /// No description provided for @playbackQueueLocate.
  ///
  /// In en, this message translates to:
  /// **'Go to current track'**
  String get playbackQueueLocate;

  /// No description provided for @playbackQueueReorder.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder'**
  String get playbackQueueReorder;

  /// No description provided for @playbackQueueRemovedOne.
  ///
  /// In en, this message translates to:
  /// **'Removed “{title}”'**
  String playbackQueueRemovedOne(String title);

  /// No description provided for @playbackQueueRemovedMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Removed 1 track} other{Removed {count} tracks}}'**
  String playbackQueueRemovedMany(int count);

  /// No description provided for @playbackUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get playbackUndo;

  /// No description provided for @playbackRowFileMissing.
  ///
  /// In en, this message translates to:
  /// **'File not found'**
  String get playbackRowFileMissing;

  /// No description provided for @playbackRowFileUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the file'**
  String get playbackRowFileUnreadable;

  /// No description provided for @playbackRowSourceNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'{source} hasn’t answered'**
  String playbackRowSourceNoAnswer(String source);

  /// No description provided for @playbackRowInsecure.
  ///
  /// In en, this message translates to:
  /// **'Could not make a secure connection to this source'**
  String get playbackRowInsecure;

  /// No description provided for @playbackRowRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed from the library'**
  String get playbackRowRemoved;

  /// No description provided for @playbackRowNoPermission.
  ///
  /// In en, this message translates to:
  /// **'No permission to read music'**
  String get playbackRowNoPermission;

  /// No description provided for @playbackRowPlay.
  ///
  /// In en, this message translates to:
  /// **'Play this track'**
  String get playbackRowPlay;

  /// No description provided for @playbackRowMoveUpNext.
  ///
  /// In en, this message translates to:
  /// **'Move up next'**
  String get playbackRowMoveUpNext;

  /// No description provided for @playbackRowAlreadyNext.
  ///
  /// In en, this message translates to:
  /// **'Already up next'**
  String get playbackRowAlreadyNext;

  /// No description provided for @playbackAskAi.
  ///
  /// In en, this message translates to:
  /// **'Ask AI'**
  String get playbackAskAi;

  /// No description provided for @playbackRemoveFromQueue.
  ///
  /// In en, this message translates to:
  /// **'Remove from queue'**
  String get playbackRemoveFromQueue;

  /// No description provided for @playbackQueueStale.
  ///
  /// In en, this message translates to:
  /// **'That track is no longer in the queue'**
  String get playbackQueueStale;

  /// No description provided for @playbackPickArtist.
  ///
  /// In en, this message translates to:
  /// **'Choose an artist'**
  String get playbackPickArtist;

  /// No description provided for @playbackLyricsCard.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get playbackLyricsCard;

  /// No description provided for @playbackAddToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get playbackAddToPlaylist;

  /// No description provided for @playbackLyricsSource.
  ///
  /// In en, this message translates to:
  /// **'Lyrics source'**
  String get playbackLyricsSource;

  /// No description provided for @playbackTranslateLyrics.
  ///
  /// In en, this message translates to:
  /// **'Translate lyrics…'**
  String get playbackTranslateLyrics;

  /// No description provided for @playbackInfoSampleRate.
  ///
  /// In en, this message translates to:
  /// **'{khz} kHz'**
  String playbackInfoSampleRate(String khz);

  /// No description provided for @playbackInfoBitrate.
  ///
  /// In en, this message translates to:
  /// **'{kbps} kbps'**
  String playbackInfoBitrate(int kbps);

  /// No description provided for @playbackViewSplit.
  ///
  /// In en, this message translates to:
  /// **'Split view'**
  String get playbackViewSplit;

  /// No description provided for @playbackViewLyricsOnly.
  ///
  /// In en, this message translates to:
  /// **'Lyrics only'**
  String get playbackViewLyricsOnly;

  /// No description provided for @playbackViewCoverOnly.
  ///
  /// In en, this message translates to:
  /// **'Cover only'**
  String get playbackViewCoverOnly;

  /// No description provided for @playbackViewSwitchTooltip.
  ///
  /// In en, this message translates to:
  /// **'{mode} (V)'**
  String playbackViewSwitchTooltip(String mode);

  /// No description provided for @playbackViewBackToSplit.
  ///
  /// In en, this message translates to:
  /// **'Back to split view'**
  String get playbackViewBackToSplit;

  /// No description provided for @playbackTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translate'**
  String get playbackTranslate;

  /// No description provided for @playbackTabLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get playbackTabLyrics;

  /// No description provided for @playbackPanelClose.
  ///
  /// In en, this message translates to:
  /// **'Close panel'**
  String get playbackPanelClose;

  /// No description provided for @playbackQueuePanelCounts.
  ///
  /// In en, this message translates to:
  /// **'{total, plural, one{1 track} other{{total} tracks}} · {remaining} left'**
  String playbackQueuePanelCounts(int total, String remaining);

  /// No description provided for @playbackQueuePanelShort.
  ///
  /// In en, this message translates to:
  /// **'{total, plural, one{1 track} other{{total} tracks}}'**
  String playbackQueuePanelShort(int total);

  /// No description provided for @playbackQueuePlayingAt.
  ///
  /// In en, this message translates to:
  /// **'Playing track {position}'**
  String playbackQueuePlayingAt(int position);

  /// No description provided for @playbackQueueMobileShort.
  ///
  /// In en, this message translates to:
  /// **'{position}/{total}'**
  String playbackQueueMobileShort(int position, int total);

  /// No description provided for @playbackQueueEmpty.
  ///
  /// In en, this message translates to:
  /// **'The queue is empty'**
  String get playbackQueueEmpty;

  /// No description provided for @playbackNoticeRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get playbackNoticeRetry;

  /// No description provided for @playbackNoticeOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get playbackNoticeOpenSettings;

  /// No description provided for @playbackNoticeFailedLink.
  ///
  /// In en, this message translates to:
  /// **'Could not play “{title}”: {source} returned no stream link ({code})'**
  String playbackNoticeFailedLink(String title, String source, String code);

  /// No description provided for @playbackNoticeFailedFormat.
  ///
  /// In en, this message translates to:
  /// **'Could not play “{title}”: Hilody cannot play {source}\'s format yet'**
  String playbackNoticeFailedFormat(String title, String source);

  /// No description provided for @playbackNoticeFailedSecure.
  ///
  /// In en, this message translates to:
  /// **'Could not play “{title}”: no secure connection to {source}'**
  String playbackNoticeFailedSecure(String title, String source);

  /// No description provided for @playbackNoticeFailedGone.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}”: no longer on {source}'**
  String playbackNoticeFailedGone(String title, String source);

  /// No description provided for @playbackNoticeFailedGoneMany.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}” and {others} more: no longer on {source}'**
  String playbackNoticeFailedGoneMany(
    String title,
    String others,
    String source,
  );

  /// No description provided for @playbackNoticeFailedRestricted.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}”: {source} won’t let you play it'**
  String playbackNoticeFailedRestricted(String title, String source);

  /// No description provided for @playbackNoticeFailedRestrictedMany.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}” and {others} more: {source} won’t let you play them'**
  String playbackNoticeFailedRestrictedMany(
    String title,
    String others,
    String source,
  );

  /// No description provided for @playbackNoticeStoppedRestricted.
  ///
  /// In en, this message translates to:
  /// **'{source} won’t let you play “{title}”. It may be limited by region or a paid plan.'**
  String playbackNoticeStoppedRestricted(String title, String source);

  /// No description provided for @playbackRowRestricted.
  ///
  /// In en, this message translates to:
  /// **'Restricted by {source}'**
  String playbackRowRestricted(String source);

  /// No description provided for @playbackNoticeFailedLive.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}”: it’s live, and Hilody can’t play that yet'**
  String playbackNoticeFailedLive(String title);

  /// No description provided for @playbackNoticeFailedLiveMany.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}” and {others} more: they’re live, and Hilody can’t play that yet'**
  String playbackNoticeFailedLiveMany(String title, String others);

  /// No description provided for @playbackNoticeStoppedLive.
  ///
  /// In en, this message translates to:
  /// **'“{title}” is live: Hilody can’t play it yet.'**
  String playbackNoticeStoppedLive(String title);

  /// No description provided for @playbackRowLive.
  ///
  /// In en, this message translates to:
  /// **'Live: can’t play yet'**
  String get playbackRowLive;

  /// No description provided for @playbackNoticeFailedCode.
  ///
  /// In en, this message translates to:
  /// **'Could not play “{title}” ({code})'**
  String playbackNoticeFailedCode(String title, String code);

  /// No description provided for @playbackNoticePausedOffline.
  ///
  /// In en, this message translates to:
  /// **'No network: online tracks cannot play'**
  String get playbackNoticePausedOffline;

  /// No description provided for @playbackNoticePausedRateLimited.
  ///
  /// In en, this message translates to:
  /// **'{source} paused for {length} (429). Playback can resume in {time}.'**
  String playbackNoticePausedRateLimited(
    String source,
    String length,
    String time,
  );

  /// No description provided for @playbackNoticePauseEnded.
  ///
  /// In en, this message translates to:
  /// **'{source} is no longer paused.'**
  String playbackNoticePauseEnded(String source);

  /// No description provided for @playbackNoticePauseMinutes.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 minute} other{{n} minutes}}'**
  String playbackNoticePauseMinutes(int n);

  /// No description provided for @playbackNoticePauseSeconds.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 second} other{{n} seconds}}'**
  String playbackNoticePauseSeconds(int n);

  /// No description provided for @playbackNoticePausedNeedsConfig.
  ///
  /// In en, this message translates to:
  /// **'{source} needs setting up before it can play.'**
  String playbackNoticePausedNeedsConfig(String source);

  /// No description provided for @playbackNoticePausedBusy.
  ///
  /// In en, this message translates to:
  /// **'{source} is not answering: paused at this track.'**
  String playbackNoticePausedBusy(String source);

  /// No description provided for @playbackNoticeSourceSlow.
  ///
  /// In en, this message translates to:
  /// **'{source} is slow to answer, still loading…'**
  String playbackNoticeSourceSlow(String source);

  /// No description provided for @playbackNoticeSkippedUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}”: Hilody can’t read the file yet'**
  String playbackNoticeSkippedUnreadable(String title);

  /// No description provided for @playbackNoticeSkippedUnreadableMany.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}” and {others} more: Hilody can’t read the files yet'**
  String playbackNoticeSkippedUnreadableMany(String title, String others);

  /// No description provided for @playbackNoticeNextSong.
  ///
  /// In en, this message translates to:
  /// **'Next song'**
  String get playbackNoticeNextSong;

  /// No description provided for @playbackNoticeRescan.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get playbackNoticeRescan;

  /// No description provided for @playbackNoticeStoppedMissing.
  ///
  /// In en, this message translates to:
  /// **'Can’t find the file of “{title}”.'**
  String playbackNoticeStoppedMissing(String title);

  /// No description provided for @playbackNoticeStoppedUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Hilody can’t read the file of “{title}” yet.'**
  String playbackNoticeStoppedUnreadable(String title);

  /// No description provided for @playbackNoticeStoppedGone.
  ///
  /// In en, this message translates to:
  /// **'“{title}” is no longer on {source}.'**
  String playbackNoticeStoppedGone(String title, String source);

  /// No description provided for @playbackNoticeStoppedRemoved.
  ///
  /// In en, this message translates to:
  /// **'“{title}” was removed from the library.'**
  String playbackNoticeStoppedRemoved(String title);

  /// No description provided for @playbackNoticeStoppedNoPermission.
  ///
  /// In en, this message translates to:
  /// **'Hilody can no longer read your music.'**
  String get playbackNoticeStoppedNoPermission;

  /// No description provided for @playbackNoticeGrant.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get playbackNoticeGrant;

  /// No description provided for @playbackNoticeStoppedRow.
  ///
  /// In en, this message translates to:
  /// **'3 songs in a row couldn’t play: paused.'**
  String get playbackNoticeStoppedRow;

  /// No description provided for @playbackNoticeStoppedRowMissing.
  ///
  /// In en, this message translates to:
  /// **'3 files in a row weren’t found: paused.'**
  String get playbackNoticeStoppedRowMissing;

  /// No description provided for @playbackNoticeSkippedRemoved.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}”: its plugin was removed'**
  String playbackNoticeSkippedRemoved(String title);

  /// No description provided for @playbackNoticeSkippedRemovedMany.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}” and {others} more: their plugin was removed'**
  String playbackNoticeSkippedRemovedMany(String title, String others);

  /// No description provided for @playbackNoticeSkippedLocked.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}”: can\'t play'**
  String playbackNoticeSkippedLocked(String title);

  /// No description provided for @playbackNoticeSkippedLockedMany.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}” and {others} more: can\'t play'**
  String playbackNoticeSkippedLockedMany(String title, String others);

  /// No description provided for @playbackNoticeSkippedOffline.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}”: no network'**
  String playbackNoticeSkippedOffline(String title);

  /// No description provided for @playbackNoticeSkippedOfflineMany.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}” and {others} more: no network'**
  String playbackNoticeSkippedOfflineMany(String title, String others);

  /// No description provided for @playbackSoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get playbackSoundTitle;

  /// No description provided for @playbackSoundSystemVolume.
  ///
  /// In en, this message translates to:
  /// **'System volume {percent} %'**
  String playbackSoundSystemVolume(int percent);

  /// No description provided for @playbackSoundSystemVolumeSemantic.
  ///
  /// In en, this message translates to:
  /// **'System volume {percent} %, open the phone\'s volume panel'**
  String playbackSoundSystemVolumeSemantic(int percent);

  /// No description provided for @playbackVolumeLevel.
  ///
  /// In en, this message translates to:
  /// **'Volume {percent} %'**
  String playbackVolumeLevel(int percent);

  /// No description provided for @playbackVolumeMuted.
  ///
  /// In en, this message translates to:
  /// **'Volume muted'**
  String get playbackVolumeMuted;

  /// No description provided for @playbackVolumeOwn.
  ///
  /// In en, this message translates to:
  /// **'Hilody volume'**
  String get playbackVolumeOwn;

  /// No description provided for @playbackSongSpeed.
  ///
  /// In en, this message translates to:
  /// **'Only for this song'**
  String get playbackSongSpeed;

  /// No description provided for @playbackOtherSongsSpeed.
  ///
  /// In en, this message translates to:
  /// **'Other songs: {speed}'**
  String playbackOtherSongsSpeed(String speed);

  /// No description provided for @playbackSoundSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get playbackSoundSpeed;

  /// No description provided for @playbackSpeedSlider.
  ///
  /// In en, this message translates to:
  /// **'Playback speed'**
  String get playbackSpeedSlider;

  /// No description provided for @playbackSpeedSlower.
  ///
  /// In en, this message translates to:
  /// **'Slower by 0.05'**
  String get playbackSpeedSlower;

  /// No description provided for @playbackSpeedFaster.
  ///
  /// In en, this message translates to:
  /// **'Faster by 0.05'**
  String get playbackSpeedFaster;

  /// No description provided for @playbackSpeedTapToType.
  ///
  /// In en, this message translates to:
  /// **'Speed {speed}, tap to type a number'**
  String playbackSpeedTapToType(String speed);

  /// No description provided for @playbackSpeedField.
  ///
  /// In en, this message translates to:
  /// **'Speed, from 0.5 to 2'**
  String get playbackSpeedField;

  /// No description provided for @playbackSoundOutput.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get playbackSoundOutput;

  /// No description provided for @playbackOutputSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Phone speaker'**
  String get playbackOutputSpeaker;

  /// No description provided for @playbackOutputWired.
  ///
  /// In en, this message translates to:
  /// **'Wired headphones'**
  String get playbackOutputWired;

  /// No description provided for @playbackOutputBluetooth.
  ///
  /// In en, this message translates to:
  /// **'Bluetooth'**
  String get playbackOutputBluetooth;

  /// No description provided for @playbackOutputUsb.
  ///
  /// In en, this message translates to:
  /// **'USB'**
  String get playbackOutputUsb;

  /// No description provided for @playbackOutputHdmi.
  ///
  /// In en, this message translates to:
  /// **'HDMI'**
  String get playbackOutputHdmi;

  /// No description provided for @playbackOutputOther.
  ///
  /// In en, this message translates to:
  /// **'Audio output'**
  String get playbackOutputOther;

  /// No description provided for @playbackOutputSemantic.
  ///
  /// In en, this message translates to:
  /// **'Output: {name}. Open the system output picker'**
  String playbackOutputSemantic(String name);

  /// No description provided for @playbackOutputOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the output picker.'**
  String get playbackOutputOpenFailed;

  /// No description provided for @playbackSoundReplayGain.
  ///
  /// In en, this message translates to:
  /// **'ReplayGain · {mode}'**
  String playbackSoundReplayGain(String mode);

  /// No description provided for @playbackSoundOpen.
  ///
  /// In en, this message translates to:
  /// **'Open Sound'**
  String get playbackSoundOpen;

  /// No description provided for @playbackSoundOpenSpeed.
  ///
  /// In en, this message translates to:
  /// **'Open Sound, speed {speed}'**
  String playbackSoundOpenSpeed(String speed);

  /// No description provided for @playbackDeckInfo.
  ///
  /// In en, this message translates to:
  /// **'Song info'**
  String get playbackDeckInfo;

  /// No description provided for @playbackDeckNext.
  ///
  /// In en, this message translates to:
  /// **'Next up'**
  String get playbackDeckNext;

  /// No description provided for @playbackDeckPlays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{played once} other{played {count} times}}'**
  String playbackDeckPlays(int count);

  /// No description provided for @playbackDeckReshuffle.
  ///
  /// In en, this message translates to:
  /// **'Reshuffles from the start'**
  String get playbackDeckReshuffle;

  /// No description provided for @playbackDeckPreviousPage.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get playbackDeckPreviousPage;

  /// No description provided for @playbackDeckNextPage.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get playbackDeckNextPage;

  /// No description provided for @playbackDeckNextLeft.
  ///
  /// In en, this message translates to:
  /// **'Next up · {count} left'**
  String playbackDeckNextLeft(int count);

  /// No description provided for @playbackEqTitle.
  ///
  /// In en, this message translates to:
  /// **'Equalizer'**
  String get playbackEqTitle;

  /// No description provided for @playbackEqEntry.
  ///
  /// In en, this message translates to:
  /// **'Equalizer · {value}'**
  String playbackEqEntry(String value);

  /// No description provided for @playbackEqOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get playbackEqOff;

  /// No description provided for @playbackEqEdited.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get playbackEqEdited;

  /// No description provided for @playbackEqInUse.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get playbackEqInUse;

  /// No description provided for @playbackEqOriginal.
  ///
  /// In en, this message translates to:
  /// **'Hearing the original'**
  String get playbackEqOriginal;

  /// No description provided for @playbackEqCompare.
  ///
  /// In en, this message translates to:
  /// **'Hold to hear the original'**
  String get playbackEqCompare;

  /// No description provided for @playbackEqReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get playbackEqReset;

  /// No description provided for @playbackEqResetDone.
  ///
  /// In en, this message translates to:
  /// **'Reset to Flat'**
  String get playbackEqResetDone;

  /// No description provided for @playbackEqUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get playbackEqUndo;

  /// No description provided for @playbackEqZoneBass.
  ///
  /// In en, this message translates to:
  /// **'Bass'**
  String get playbackEqZoneBass;

  /// No description provided for @playbackEqZoneMid.
  ///
  /// In en, this message translates to:
  /// **'Mid'**
  String get playbackEqZoneMid;

  /// No description provided for @playbackEqZoneTreble.
  ///
  /// In en, this message translates to:
  /// **'Treble'**
  String get playbackEqZoneTreble;

  /// No description provided for @playbackEqBands.
  ///
  /// In en, this message translates to:
  /// **'10 frequency bands'**
  String get playbackEqBands;

  /// No description provided for @playbackEqDb.
  ///
  /// In en, this message translates to:
  /// **'{value} dB'**
  String playbackEqDb(String value);

  /// No description provided for @playbackEqStepDown.
  ///
  /// In en, this message translates to:
  /// **'Lower by 0.5 dB'**
  String get playbackEqStepDown;

  /// No description provided for @playbackEqStepUp.
  ///
  /// In en, this message translates to:
  /// **'Raise by 0.5 dB'**
  String get playbackEqStepUp;

  /// No description provided for @playbackEqQuick.
  ///
  /// In en, this message translates to:
  /// **'Quick adjust'**
  String get playbackEqQuick;

  /// No description provided for @playbackEqQuickHint.
  ///
  /// In en, this message translates to:
  /// **'Drag a knob right to raise it, left to lower it. Double-tap to set it back to 0.'**
  String get playbackEqQuickHint;

  /// No description provided for @playbackEqPresets.
  ///
  /// In en, this message translates to:
  /// **'Presets'**
  String get playbackEqPresets;

  /// No description provided for @playbackEqSaveShort.
  ///
  /// In en, this message translates to:
  /// **'Save…'**
  String get playbackEqSaveShort;

  /// No description provided for @playbackEqMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get playbackEqMore;

  /// No description provided for @playbackEqSaveAs.
  ///
  /// In en, this message translates to:
  /// **'Save as preset…'**
  String get playbackEqSaveAs;

  /// No description provided for @playbackEqRename.
  ///
  /// In en, this message translates to:
  /// **'Rename…'**
  String get playbackEqRename;

  /// No description provided for @playbackEqDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete preset'**
  String get playbackEqDelete;

  /// No description provided for @playbackEqSaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save preset'**
  String get playbackEqSaveTitle;

  /// No description provided for @playbackEqRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename preset'**
  String get playbackEqRenameTitle;

  /// No description provided for @playbackEqName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get playbackEqName;

  /// No description provided for @playbackEqNameTaken.
  ///
  /// In en, this message translates to:
  /// **'A preset with this name exists'**
  String get playbackEqNameTaken;

  /// No description provided for @playbackEqSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get playbackEqSave;

  /// No description provided for @playbackEqDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted “{name}”'**
  String playbackEqDeleted(String name);

  /// No description provided for @playbackEqAutoVolume.
  ///
  /// In en, this message translates to:
  /// **'Lower the volume automatically'**
  String get playbackEqAutoVolume;

  /// No description provided for @playbackEqAutoVolumeDesc.
  ///
  /// In en, this message translates to:
  /// **'So that boosted bands do not clip. {state}.'**
  String playbackEqAutoVolumeDesc(String state);

  /// No description provided for @playbackEqReducing.
  ///
  /// In en, this message translates to:
  /// **'Lowering by {db} dB'**
  String playbackEqReducing(String db);

  /// No description provided for @playbackEqNoReduction.
  ///
  /// In en, this message translates to:
  /// **'No need to lower yet'**
  String get playbackEqNoReduction;

  /// No description provided for @playbackEqAutoOff.
  ///
  /// In en, this message translates to:
  /// **'Off now'**
  String get playbackEqAutoOff;

  /// No description provided for @playbackEqPresetFlat.
  ///
  /// In en, this message translates to:
  /// **'Flat'**
  String get playbackEqPresetFlat;

  /// No description provided for @playbackEqPresetBass.
  ///
  /// In en, this message translates to:
  /// **'Bass boost'**
  String get playbackEqPresetBass;

  /// No description provided for @playbackEqPresetTreble.
  ///
  /// In en, this message translates to:
  /// **'Treble boost'**
  String get playbackEqPresetTreble;

  /// No description provided for @playbackEqPresetVocal.
  ///
  /// In en, this message translates to:
  /// **'Vocal'**
  String get playbackEqPresetVocal;

  /// No description provided for @playbackEqPresetPop.
  ///
  /// In en, this message translates to:
  /// **'Pop'**
  String get playbackEqPresetPop;

  /// No description provided for @playbackEqPresetRock.
  ///
  /// In en, this message translates to:
  /// **'Rock'**
  String get playbackEqPresetRock;

  /// No description provided for @playbackEqPresetEdm.
  ///
  /// In en, this message translates to:
  /// **'Electronic'**
  String get playbackEqPresetEdm;

  /// No description provided for @playbackEqPresetJazz.
  ///
  /// In en, this message translates to:
  /// **'Jazz'**
  String get playbackEqPresetJazz;

  /// No description provided for @playbackEqPresetClassic.
  ///
  /// In en, this message translates to:
  /// **'Classical'**
  String get playbackEqPresetClassic;

  /// No description provided for @playbackEqPresetNight.
  ///
  /// In en, this message translates to:
  /// **'Night'**
  String get playbackEqPresetNight;

  /// No description provided for @playbackEqHeadphones.
  ///
  /// In en, this message translates to:
  /// **'Headphone correction'**
  String get playbackEqHeadphones;

  /// No description provided for @playbackEqHeadphonesDesc.
  ///
  /// In en, this message translates to:
  /// **'Pick your headphones, the app sets the 10 bands to even them out'**
  String get playbackEqHeadphonesDesc;

  /// No description provided for @playbackEqHeadphonesIntro.
  ///
  /// In en, this message translates to:
  /// **'The app sets the 10 bands to make up for what your headphones add or miss. Measurement data: AutoEq.'**
  String get playbackEqHeadphonesIntro;

  /// No description provided for @playbackEqHeadphonesSearch.
  ///
  /// In en, this message translates to:
  /// **'Search headphones'**
  String get playbackEqHeadphonesSearch;

  /// No description provided for @playbackEqHeadphonesLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading the headphone list…'**
  String get playbackEqHeadphonesLoading;

  /// No description provided for @playbackEqHeadphonesOffline.
  ///
  /// In en, this message translates to:
  /// **'A connection is needed to load the headphone list.'**
  String get playbackEqHeadphonesOffline;

  /// No description provided for @playbackEqHeadphonesNone.
  ///
  /// In en, this message translates to:
  /// **'Nothing called “{query}”. Try a shorter name, or pick a preset.'**
  String playbackEqHeadphonesNone(String query);

  /// No description provided for @playbackEqHeadphonesInEar.
  ///
  /// In en, this message translates to:
  /// **'In-ear'**
  String get playbackEqHeadphonesInEar;

  /// No description provided for @playbackEqHeadphonesOverEar.
  ///
  /// In en, this message translates to:
  /// **'Over-ear'**
  String get playbackEqHeadphonesOverEar;

  /// No description provided for @playbackEqHeadphonesEarbud.
  ///
  /// In en, this message translates to:
  /// **'Earbud'**
  String get playbackEqHeadphonesEarbud;

  /// No description provided for @playbackEqHeadphonesFetching.
  ///
  /// In en, this message translates to:
  /// **'Loading numbers…'**
  String get playbackEqHeadphonesFetching;

  /// No description provided for @playbackEqHeadphonesFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the numbers for these headphones.'**
  String get playbackEqHeadphonesFailed;

  /// No description provided for @playbackEqHeadphonesRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get playbackEqHeadphonesRetry;

  /// No description provided for @playbackNoticePausedSilence.
  ///
  /// In en, this message translates to:
  /// **'Paused because the sound is off'**
  String get playbackNoticePausedSilence;

  /// No description provided for @playbackNoticeSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get playbackNoticeSettings;

  /// No description provided for @libraryTabSongs.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get libraryTabSongs;

  /// No description provided for @libraryTabAlbums.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get libraryTabAlbums;

  /// No description provided for @libraryShelfSeeAll.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get libraryShelfSeeAll;

  /// No description provided for @libraryTabArtists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get libraryTabArtists;

  /// No description provided for @libraryTabGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get libraryTabGenres;

  /// No description provided for @libraryTabLanguages.
  ///
  /// In en, this message translates to:
  /// **'Languages'**
  String get libraryTabLanguages;

  /// No description provided for @libraryTabFolders.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get libraryTabFolders;

  /// No description provided for @libraryTabOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get libraryTabOffline;

  /// No description provided for @libraryNavFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get libraryNavFavorites;

  /// No description provided for @libraryNavHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get libraryNavHistory;

  /// No description provided for @libraryNavMostPlayed.
  ///
  /// In en, this message translates to:
  /// **'Most played'**
  String get libraryNavMostPlayed;

  /// No description provided for @librarySongCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String librarySongCount(int count);

  /// No description provided for @libraryAlbumCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 album} other{{count} albums}}'**
  String libraryAlbumCount(int count);

  /// No description provided for @libraryArtistCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 artist} other{{count} artists}}'**
  String libraryArtistCount(int count);

  /// No description provided for @libraryGenreCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 genre} other{{count} genres}}'**
  String libraryGenreCount(int count);

  /// No description provided for @libraryLanguageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 language} other{{count} languages}}'**
  String libraryLanguageCount(int count);

  /// No description provided for @libraryFolderCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 folder} other{{count} folders}}'**
  String libraryFolderCount(int count);

  /// No description provided for @libraryCountOf.
  ///
  /// In en, this message translates to:
  /// **'{shown} / {total} {unit}'**
  String libraryCountOf(int shown, int total, String unit);

  /// No description provided for @libraryUnitSongs.
  ///
  /// In en, this message translates to:
  /// **'songs'**
  String get libraryUnitSongs;

  /// No description provided for @libraryUnitAlbums.
  ///
  /// In en, this message translates to:
  /// **'albums'**
  String get libraryUnitAlbums;

  /// No description provided for @libraryUnitArtists.
  ///
  /// In en, this message translates to:
  /// **'artists'**
  String get libraryUnitArtists;

  /// No description provided for @libraryUnitGenres.
  ///
  /// In en, this message translates to:
  /// **'genres'**
  String get libraryUnitGenres;

  /// No description provided for @libraryUnitLanguages.
  ///
  /// In en, this message translates to:
  /// **'languages'**
  String get libraryUnitLanguages;

  /// No description provided for @libraryUnitFolders.
  ///
  /// In en, this message translates to:
  /// **'folders'**
  String get libraryUnitFolders;

  /// No description provided for @libraryUnitMusicFolders.
  ///
  /// In en, this message translates to:
  /// **'music folders'**
  String get libraryUnitMusicFolders;

  /// No description provided for @libraryPlayAll.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get libraryPlayAll;

  /// No description provided for @libraryShuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get libraryShuffle;

  /// No description provided for @libraryPlayAlbum.
  ///
  /// In en, this message translates to:
  /// **'Play album'**
  String get libraryPlayAlbum;

  /// No description provided for @libraryPlayArtist.
  ///
  /// In en, this message translates to:
  /// **'Play all songs'**
  String get libraryPlayArtist;

  /// No description provided for @libraryFilter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get libraryFilter;

  /// No description provided for @libraryFilterClose.
  ///
  /// In en, this message translates to:
  /// **'Close filter'**
  String get libraryFilterClose;

  /// No description provided for @libraryFilterSongsHint.
  ///
  /// In en, this message translates to:
  /// **'Filter songs'**
  String get libraryFilterSongsHint;

  /// No description provided for @libraryFilterAlbumsHint.
  ///
  /// In en, this message translates to:
  /// **'Filter albums'**
  String get libraryFilterAlbumsHint;

  /// No description provided for @libraryFilterArtistsHint.
  ///
  /// In en, this message translates to:
  /// **'Filter artists'**
  String get libraryFilterArtistsHint;

  /// No description provided for @libraryFilterGenresHint.
  ///
  /// In en, this message translates to:
  /// **'Filter genres'**
  String get libraryFilterGenresHint;

  /// No description provided for @libraryFilterLanguagesHint.
  ///
  /// In en, this message translates to:
  /// **'Filter languages'**
  String get libraryFilterLanguagesHint;

  /// No description provided for @libraryFilterFoldersHint.
  ///
  /// In en, this message translates to:
  /// **'Filter in this folder'**
  String get libraryFilterFoldersHint;

  /// No description provided for @libraryOrderTooltip.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get libraryOrderTooltip;

  /// No description provided for @libraryOrderAscText.
  ///
  /// In en, this message translates to:
  /// **'A → Z'**
  String get libraryOrderAscText;

  /// No description provided for @libraryOrderDescText.
  ///
  /// In en, this message translates to:
  /// **'Z → A'**
  String get libraryOrderDescText;

  /// No description provided for @libraryOrderAscNumber.
  ///
  /// In en, this message translates to:
  /// **'Ascending'**
  String get libraryOrderAscNumber;

  /// No description provided for @libraryOrderDescNumber.
  ///
  /// In en, this message translates to:
  /// **'Descending'**
  String get libraryOrderDescNumber;

  /// No description provided for @librarySortDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get librarySortDialogTitle;

  /// No description provided for @librarySortChosen.
  ///
  /// In en, this message translates to:
  /// **'Chosen'**
  String get librarySortChosen;

  /// No description provided for @librarySortNotChosen.
  ///
  /// In en, this message translates to:
  /// **'Not chosen'**
  String get librarySortNotChosen;

  /// No description provided for @librarySortReset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get librarySortReset;

  /// No description provided for @librarySortDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get librarySortDone;

  /// No description provided for @libraryOrderReverse.
  ///
  /// In en, this message translates to:
  /// **'Reverse order'**
  String get libraryOrderReverse;

  /// No description provided for @librarySortDragHint.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder {label}'**
  String librarySortDragHint(String label);

  /// No description provided for @librarySortFlipTooltip.
  ///
  /// In en, this message translates to:
  /// **'Switch direction: {word}'**
  String librarySortFlipTooltip(String word);

  /// No description provided for @librarySortFlipSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}: {word}, tap to switch direction'**
  String librarySortFlipSemantics(String label, String word);

  /// No description provided for @librarySortRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {label}'**
  String librarySortRemove(String label);

  /// No description provided for @librarySortAdd.
  ///
  /// In en, this message translates to:
  /// **'Add {label}'**
  String librarySortAdd(String label);

  /// No description provided for @libraryOrderOldFirst.
  ///
  /// In en, this message translates to:
  /// **'Oldest first'**
  String get libraryOrderOldFirst;

  /// No description provided for @libraryOrderNewFirst.
  ///
  /// In en, this message translates to:
  /// **'Newest first'**
  String get libraryOrderNewFirst;

  /// No description provided for @libraryOrderFirstToLast.
  ///
  /// In en, this message translates to:
  /// **'First → last'**
  String get libraryOrderFirstToLast;

  /// No description provided for @libraryOrderLastToFirst.
  ///
  /// In en, this message translates to:
  /// **'Last → first'**
  String get libraryOrderLastToFirst;

  /// No description provided for @librarySortMore.
  ///
  /// In en, this message translates to:
  /// **'{label} +{count}'**
  String librarySortMore(String label, int count);

  /// No description provided for @librarySortAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced…'**
  String get librarySortAdvanced;

  /// No description provided for @librarySortTitle.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get librarySortTitle;

  /// No description provided for @librarySortArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get librarySortArtist;

  /// No description provided for @librarySortAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get librarySortAlbum;

  /// No description provided for @librarySortYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get librarySortYear;

  /// No description provided for @librarySortDateAdded.
  ///
  /// In en, this message translates to:
  /// **'Date added'**
  String get librarySortDateAdded;

  /// No description provided for @librarySortPlayCount.
  ///
  /// In en, this message translates to:
  /// **'Play count'**
  String get librarySortPlayCount;

  /// No description provided for @librarySortDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get librarySortDuration;

  /// No description provided for @librarySortTrackCount.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get librarySortTrackCount;

  /// No description provided for @librarySortAlbumCount.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get librarySortAlbumCount;

  /// No description provided for @librarySortTrackNumber.
  ///
  /// In en, this message translates to:
  /// **'Track number'**
  String get librarySortTrackNumber;

  /// No description provided for @librarySortName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get librarySortName;

  /// No description provided for @librarySortDateModified.
  ///
  /// In en, this message translates to:
  /// **'Date modified'**
  String get librarySortDateModified;

  /// No description provided for @librarySortPlaylistOrder.
  ///
  /// In en, this message translates to:
  /// **'Playlist order'**
  String get librarySortPlaylistOrder;

  /// No description provided for @libraryViewGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid'**
  String get libraryViewGrid;

  /// No description provided for @libraryViewList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get libraryViewList;

  /// No description provided for @libraryViewTree.
  ///
  /// In en, this message translates to:
  /// **'Folder tree'**
  String get libraryViewTree;

  /// No description provided for @libraryViewFlat.
  ///
  /// In en, this message translates to:
  /// **'Flat list'**
  String get libraryViewFlat;

  /// No description provided for @libraryScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning…'**
  String get libraryScanning;

  /// No description provided for @libraryScanningTags.
  ///
  /// In en, this message translates to:
  /// **'Scanning · {done} / {total} songs'**
  String libraryScanningTags(int done, int total);

  /// No description provided for @libraryScanningTagsCount.
  ///
  /// In en, this message translates to:
  /// **'Scanning · {done} songs'**
  String libraryScanningTagsCount(int done);

  /// No description provided for @libraryScanningCovers.
  ///
  /// In en, this message translates to:
  /// **'Fetching covers · {done} / {total}'**
  String libraryScanningCovers(int done, int total);

  /// No description provided for @libraryScanningCoversStart.
  ///
  /// In en, this message translates to:
  /// **'Fetching covers…'**
  String get libraryScanningCoversStart;

  /// No description provided for @libraryEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Library is empty'**
  String get libraryEmptyTitle;

  /// No description provided for @libraryEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'No songs in the chosen folders.'**
  String get libraryEmptyMessage;

  /// No description provided for @libraryChooseFolders.
  ///
  /// In en, this message translates to:
  /// **'Choose music folders'**
  String get libraryChooseFolders;

  /// No description provided for @libraryPlayFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not start playback'**
  String get libraryPlayFailed;

  /// No description provided for @libraryNothingToPlay.
  ///
  /// In en, this message translates to:
  /// **'Nothing to play'**
  String get libraryNothingToPlay;

  /// No description provided for @libraryLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the list'**
  String get libraryLoadFailed;

  /// No description provided for @libraryNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get libraryNowPlaying;

  /// No description provided for @libraryFavoriteAdd.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get libraryFavoriteAdd;

  /// No description provided for @libraryFavoriteRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get libraryFavoriteRemove;

  /// No description provided for @libraryFavoriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not change favorites'**
  String get libraryFavoriteFailed;

  /// No description provided for @libraryFavoriteLabel.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get libraryFavoriteLabel;

  /// No description provided for @libraryDurationMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String libraryDurationMinutes(int minutes);

  /// No description provided for @libraryDurationHours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h'**
  String libraryDurationHours(int hours);

  /// No description provided for @librarySelectionCleared.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Deselected 1 song} other{Deselected {count} songs}}'**
  String librarySelectionCleared(int count);

  /// No description provided for @librarySelectionGone.
  ///
  /// In en, this message translates to:
  /// **'The selected songs are no longer in the library'**
  String get librarySelectionGone;

  /// No description provided for @libraryDurationHoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String libraryDurationHoursMinutes(int hours, int minutes);

  /// No description provided for @libraryAlbumStats.
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, =1{1 song} other{{songs} songs}} • {minutes} min'**
  String libraryAlbumStats(int songs, int minutes);

  /// No description provided for @libraryLanguageUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get libraryLanguageUnknown;

  /// No description provided for @libraryLanguagesNote.
  ///
  /// In en, this message translates to:
  /// **'From the language tag of each song; songs without a tag are detected by Hilody. Change this in Settings › Library.'**
  String get libraryLanguagesNote;

  /// No description provided for @libraryFoldersAll.
  ///
  /// In en, this message translates to:
  /// **'All folders'**
  String get libraryFoldersAll;

  /// No description provided for @libraryFoldersHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden levels'**
  String get libraryFoldersHidden;

  /// No description provided for @libraryGoToFolder.
  ///
  /// In en, this message translates to:
  /// **'Go to folder'**
  String get libraryGoToFolder;

  /// No description provided for @libraryVolumeInternal.
  ///
  /// In en, this message translates to:
  /// **'Internal storage'**
  String get libraryVolumeInternal;

  /// No description provided for @libraryVolumeSdCard.
  ///
  /// In en, this message translates to:
  /// **'SD card'**
  String get libraryVolumeSdCard;

  /// No description provided for @libraryVolumeUsb.
  ///
  /// In en, this message translates to:
  /// **'USB drive'**
  String get libraryVolumeUsb;

  /// No description provided for @libraryFolderCounts.
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, =1{1 song} other{{songs} songs}} · {folders, plural, =1{1 folder} other{{folders} folders}}'**
  String libraryFolderCounts(int songs, int folders);

  /// No description provided for @libraryFolderRowCounts.
  ///
  /// In en, this message translates to:
  /// **'{folders, plural, =0{{songs, plural, =1{1 song} other{{songs} songs}}} other{{songs, plural, =0{{folders, plural, =1{1 folder} other{{folders} folders}}} other{{songs, plural, =1{1 song} other{{songs} songs}} · {folders, plural, =1{1 folder} other{{folders} folders}}}}}}'**
  String libraryFolderRowCounts(int songs, int folders);

  /// No description provided for @libraryMusicFolderCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 music folder} other{{count} music folders}}'**
  String libraryMusicFolderCount(int count);

  /// No description provided for @libraryFolderBarCounts.
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, =0{{folders, plural, =1{1 folder} other{{folders} folders}}} other{{folders, plural, =0{{songs, plural, =1{1 song} other{{songs} songs}}} other{{folders, plural, =1{1 folder} other{{folders} folders}} · {songs, plural, =1{1 song} other{{songs} songs}}}}}}'**
  String libraryFolderBarCounts(int folders, int songs);

  /// No description provided for @libraryFolderHeaderLabel.
  ///
  /// In en, this message translates to:
  /// **'{name}, in {parent}'**
  String libraryFolderHeaderLabel(String name, String parent);

  /// No description provided for @libraryFolderHeaderUpHint.
  ///
  /// In en, this message translates to:
  /// **'Go up to the parent folder'**
  String get libraryFolderHeaderUpHint;

  /// No description provided for @libraryFolderMenuNote.
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, =1{1 song} other{{songs} songs}} • {duration}'**
  String libraryFolderMenuNote(int songs, String duration);

  /// No description provided for @libraryFolderNoSubfolders.
  ///
  /// In en, this message translates to:
  /// **'No subfolders'**
  String get libraryFolderNoSubfolders;

  /// No description provided for @libraryFolderNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No folders or songs in this folder match.'**
  String get libraryFolderNoMatch;

  /// No description provided for @libraryFoldersNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No folders match.'**
  String get libraryFoldersNoMatch;

  /// No description provided for @libraryFolderSearchAll.
  ///
  /// In en, this message translates to:
  /// **'Search all folders'**
  String get libraryFolderSearchAll;

  /// No description provided for @libraryMenuExcludeNamed.
  ///
  /// In en, this message translates to:
  /// **'Exclude “{name}” from library'**
  String libraryMenuExcludeNamed(String name);

  /// No description provided for @libraryFolderSongsHeader.
  ///
  /// In en, this message translates to:
  /// **'Songs in this folder · {count}'**
  String libraryFolderSongsHeader(int count);

  /// No description provided for @libraryFlatSongsHeader.
  ///
  /// In en, this message translates to:
  /// **'{count} songs in this folder (not including subfolders)'**
  String libraryFlatSongsHeader(int count);

  /// No description provided for @libraryOfflineNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'No network'**
  String get libraryOfflineNoteTitle;

  /// No description provided for @libraryOfflineNote.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 online song is dimmed and plays} other{{count} online songs are dimmed and play}} when you’re back online.'**
  String libraryOfflineNote(int count);

  /// No description provided for @libraryOfflineNoteKept.
  ///
  /// In en, this message translates to:
  /// **'{kept, plural, =1{1 offline song still plays} other{{kept} offline songs still play}}. {count, plural, =1{1 online song is dimmed and plays} other{{count} online songs are dimmed and play}} when you’re back online.'**
  String libraryOfflineNoteKept(int kept, int count);

  /// No description provided for @libraryRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get libraryRetry;

  /// No description provided for @libraryPermissionMissing.
  ///
  /// In en, this message translates to:
  /// **'Missing permission to read music'**
  String get libraryPermissionMissing;

  /// No description provided for @libraryGrantPermission.
  ///
  /// In en, this message translates to:
  /// **'Grant'**
  String get libraryGrantPermission;

  /// No description provided for @libraryNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Not found'**
  String get libraryNotFoundTitle;

  /// No description provided for @libraryNotFoundMessage.
  ///
  /// In en, this message translates to:
  /// **'This is no longer in your library.'**
  String get libraryNotFoundMessage;

  /// No description provided for @libraryPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get libraryPlay;

  /// No description provided for @libraryAppearsIn.
  ///
  /// In en, this message translates to:
  /// **'Appears on'**
  String get libraryAppearsIn;

  /// No description provided for @libraryAlbumsOf.
  ///
  /// In en, this message translates to:
  /// **'Albums · {name}'**
  String libraryAlbumsOf(String name);

  /// No description provided for @libraryArtistsOf.
  ///
  /// In en, this message translates to:
  /// **'Artists · {name}'**
  String libraryArtistsOf(String name);

  /// No description provided for @libraryAppearsInOf.
  ///
  /// In en, this message translates to:
  /// **'Appears on · {name}'**
  String libraryAppearsInOf(String name);

  /// No description provided for @libraryAppearsInAlbumCount.
  ///
  /// In en, this message translates to:
  /// **'Appears on {count, plural, =1{1 album} other{{count} albums}}'**
  String libraryAppearsInAlbumCount(int count);

  /// No description provided for @libraryLanguageNoTag.
  ///
  /// In en, this message translates to:
  /// **'No language tag'**
  String get libraryLanguageNoTag;

  /// No description provided for @libraryShowMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get libraryShowMore;

  /// No description provided for @libraryShowLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get libraryShowLess;

  /// No description provided for @libraryLanguageUnknownNote.
  ///
  /// In en, this message translates to:
  /// **'These songs have no language tag and Hilody could not detect one (often instrumentals). Add a language tag in Edit info, or change how languages are detected in Settings › Library.'**
  String get libraryLanguageUnknownNote;

  /// No description provided for @libraryMenuGoTo.
  ///
  /// In en, this message translates to:
  /// **'Go to'**
  String get libraryMenuGoTo;

  /// No description provided for @libraryMenuGoAlbum.
  ///
  /// In en, this message translates to:
  /// **'Go to album'**
  String get libraryMenuGoAlbum;

  /// No description provided for @libraryMenuGoArtist.
  ///
  /// In en, this message translates to:
  /// **'Go to artist'**
  String get libraryMenuGoArtist;

  /// No description provided for @libraryMenuGoAlbumArtist.
  ///
  /// In en, this message translates to:
  /// **'Go to album artist'**
  String get libraryMenuGoAlbumArtist;

  /// No description provided for @libraryMenuGoGenre.
  ///
  /// In en, this message translates to:
  /// **'Go to genre'**
  String get libraryMenuGoGenre;

  /// No description provided for @libraryMenuGoLanguage.
  ///
  /// In en, this message translates to:
  /// **'Go to language'**
  String get libraryMenuGoLanguage;

  /// No description provided for @libraryMenuGoFolder.
  ///
  /// In en, this message translates to:
  /// **'Go to folder'**
  String get libraryMenuGoFolder;

  /// No description provided for @libraryMenuKindAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get libraryMenuKindAlbum;

  /// No description provided for @libraryMenuKindArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get libraryMenuKindArtist;

  /// No description provided for @libraryMenuKindAlbumArtist.
  ///
  /// In en, this message translates to:
  /// **'Album artist'**
  String get libraryMenuKindAlbumArtist;

  /// No description provided for @libraryMenuKindFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get libraryMenuKindFolder;

  /// No description provided for @libraryMenuKindGenre.
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get libraryMenuKindGenre;

  /// No description provided for @libraryMenuKindLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get libraryMenuKindLanguage;

  /// No description provided for @libraryMenuKindComposer.
  ///
  /// In en, this message translates to:
  /// **'Composer'**
  String get libraryMenuKindComposer;

  /// No description provided for @libraryMenuKindPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get libraryMenuKindPlaylist;

  /// No description provided for @libraryMenuAlbumArtistCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 album artist} other{{count} album artists}}'**
  String libraryMenuAlbumArtistCount(int count);

  /// No description provided for @libraryMenuArtistAlbums.
  ///
  /// In en, this message translates to:
  /// **'Albums by artist'**
  String get libraryMenuArtistAlbums;

  /// No description provided for @libraryMenuReveal.
  ///
  /// In en, this message translates to:
  /// **'Show in file manager'**
  String get libraryMenuReveal;

  /// No description provided for @libraryMenuNoAlbum.
  ///
  /// In en, this message translates to:
  /// **'No album'**
  String get libraryMenuNoAlbum;

  /// No description provided for @libraryMenuUntitledAlbum.
  ///
  /// In en, this message translates to:
  /// **'Untitled album'**
  String get libraryMenuUntitledAlbum;

  /// No description provided for @libraryMenuNoArtist.
  ///
  /// In en, this message translates to:
  /// **'No artist'**
  String get libraryMenuNoArtist;

  /// No description provided for @libraryMenuAppearsCount.
  ///
  /// In en, this message translates to:
  /// **'appears on {count}'**
  String libraryMenuAppearsCount(int count);

  /// No description provided for @libraryMenuCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get libraryMenuCopy;

  /// No description provided for @libraryMenuCopyItem.
  ///
  /// In en, this message translates to:
  /// **'Copy {what}'**
  String libraryMenuCopyItem(String what);

  /// No description provided for @libraryMenuCopyFieldArtistTitle.
  ///
  /// In en, this message translates to:
  /// **'Artist – Title'**
  String get libraryMenuCopyFieldArtistTitle;

  /// No description provided for @libraryMenuCopyFieldTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get libraryMenuCopyFieldTitle;

  /// No description provided for @libraryMenuCopyFieldArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get libraryMenuCopyFieldArtist;

  /// No description provided for @libraryMenuCopyFieldAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get libraryMenuCopyFieldAlbum;

  /// No description provided for @libraryMenuCopyFieldFilePath.
  ///
  /// In en, this message translates to:
  /// **'File path'**
  String get libraryMenuCopyFieldFilePath;

  /// No description provided for @libraryMenuCopyFieldFolderPath.
  ///
  /// In en, this message translates to:
  /// **'Folder path'**
  String get libraryMenuCopyFieldFolderPath;

  /// No description provided for @libraryMenuCopyFieldPath.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get libraryMenuCopyFieldPath;

  /// No description provided for @libraryMenuCopyFieldLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get libraryMenuCopyFieldLink;

  /// No description provided for @libraryMenuCopyFieldLinkSource.
  ///
  /// In en, this message translates to:
  /// **'{source} link'**
  String libraryMenuCopyFieldLinkSource(String source);

  /// No description provided for @libraryMenuCopyFieldAlbumName.
  ///
  /// In en, this message translates to:
  /// **'Album name'**
  String get libraryMenuCopyFieldAlbumName;

  /// No description provided for @libraryMenuCopyFieldArtistAlbum.
  ///
  /// In en, this message translates to:
  /// **'Artist – Album'**
  String get libraryMenuCopyFieldArtistAlbum;

  /// No description provided for @libraryMenuCopyFieldArtistName.
  ///
  /// In en, this message translates to:
  /// **'Artist name'**
  String get libraryMenuCopyFieldArtistName;

  /// No description provided for @libraryMenuCopyFieldPlaylistName.
  ///
  /// In en, this message translates to:
  /// **'Playlist name'**
  String get libraryMenuCopyFieldPlaylistName;

  /// No description provided for @libraryMenuCopyFieldFolderName.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get libraryMenuCopyFieldFolderName;

  /// No description provided for @libraryMenuCopyFieldGenreName.
  ///
  /// In en, this message translates to:
  /// **'Genre name'**
  String get libraryMenuCopyFieldGenreName;

  /// No description provided for @libraryMenuCopyFieldLanguageName.
  ///
  /// In en, this message translates to:
  /// **'Language name'**
  String get libraryMenuCopyFieldLanguageName;

  /// No description provided for @libraryMenuCopyFieldComposerName.
  ///
  /// In en, this message translates to:
  /// **'Composer name'**
  String get libraryMenuCopyFieldComposerName;

  /// No description provided for @libraryMenuCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get libraryMenuCopied;

  /// No description provided for @libraryMenuBarShuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get libraryMenuBarShuffle;

  /// No description provided for @libraryMenuBarSleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep'**
  String get libraryMenuBarSleepTimer;

  /// No description provided for @libraryMenuBarLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get libraryMenuBarLyrics;

  /// No description provided for @libraryMenuBarNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get libraryMenuBarNext;

  /// No description provided for @libraryMenuBarQueueEnd.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get libraryMenuBarQueueEnd;

  /// No description provided for @libraryMenuAddToQueueEnd.
  ///
  /// In en, this message translates to:
  /// **'Add to end of queue'**
  String get libraryMenuAddToQueueEnd;

  /// No description provided for @libraryMenuBarUnfavoriteAll.
  ///
  /// In en, this message translates to:
  /// **'Remove all from favorites'**
  String get libraryMenuBarUnfavoriteAll;

  /// No description provided for @libraryMenuBarPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get libraryMenuBarPlaylist;

  /// No description provided for @libraryMenuBarNoFavoriteFolder.
  ///
  /// In en, this message translates to:
  /// **'Not available for folders'**
  String get libraryMenuBarNoFavoriteFolder;

  /// No description provided for @libraryMenuBarAlreadyFavorites.
  ///
  /// In en, this message translates to:
  /// **'Already in Favorites'**
  String get libraryMenuBarAlreadyFavorites;

  /// No description provided for @libraryMenuBarStatusUnknown.
  ///
  /// In en, this message translates to:
  /// **'Status unavailable'**
  String get libraryMenuBarStatusUnknown;

  /// No description provided for @libraryMenuAddToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist…'**
  String get libraryMenuAddToPlaylist;

  /// No description provided for @libraryMenuFavoriteAll.
  ///
  /// In en, this message translates to:
  /// **'Add all to favorites'**
  String get libraryMenuFavoriteAll;

  /// No description provided for @libraryMenuEditSong.
  ///
  /// In en, this message translates to:
  /// **'Edit song info'**
  String get libraryMenuEditSong;

  /// No description provided for @libraryMenuEditAlbum.
  ///
  /// In en, this message translates to:
  /// **'Edit album info'**
  String get libraryMenuEditAlbum;

  /// No description provided for @libraryMenuSelect.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get libraryMenuSelect;

  /// No description provided for @libraryMenuDeselect.
  ///
  /// In en, this message translates to:
  /// **'Deselect'**
  String get libraryMenuDeselect;

  /// No description provided for @libraryMenuAskAiSong.
  ///
  /// In en, this message translates to:
  /// **'Ask AI about this song'**
  String get libraryMenuAskAiSong;

  /// No description provided for @libraryMenuAskAiAlbum.
  ///
  /// In en, this message translates to:
  /// **'Ask AI about this album'**
  String get libraryMenuAskAiAlbum;

  /// No description provided for @libraryMenuAskAiArtist.
  ///
  /// In en, this message translates to:
  /// **'Ask AI about this artist'**
  String get libraryMenuAskAiArtist;

  /// No description provided for @libraryMenuAskAiSongs.
  ///
  /// In en, this message translates to:
  /// **'Ask AI about these songs'**
  String get libraryMenuAskAiSongs;

  /// No description provided for @libraryMenuAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get libraryMenuAdvanced;

  /// No description provided for @libraryMenuHide.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get libraryMenuHide;

  /// No description provided for @libraryMenuHideNote.
  ///
  /// In en, this message translates to:
  /// **'Keeps the files; undo in Settings › Library'**
  String get libraryMenuHideNote;

  /// No description provided for @libraryMenuDeleteFiles.
  ///
  /// In en, this message translates to:
  /// **'Delete files from device'**
  String get libraryMenuDeleteFiles;

  /// No description provided for @libraryMenuMoveToTrash.
  ///
  /// In en, this message translates to:
  /// **'Move files to Trash'**
  String get libraryMenuMoveToTrash;

  /// No description provided for @libraryMenuFileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}'**
  String libraryMenuFileCount(int count);

  /// No description provided for @libraryMenuCopyPath.
  ///
  /// In en, this message translates to:
  /// **'Copy path'**
  String get libraryMenuCopyPath;

  /// No description provided for @libraryMenuExclude.
  ///
  /// In en, this message translates to:
  /// **'Exclude from library'**
  String get libraryMenuExclude;

  /// No description provided for @libraryMenuExcludeNote.
  ///
  /// In en, this message translates to:
  /// **'Keeps the files; undo in Settings › Library › Exclusions'**
  String get libraryMenuExcludeNote;

  /// No description provided for @libraryMenuIncludesSubfolders.
  ///
  /// In en, this message translates to:
  /// **'Includes subfolders'**
  String get libraryMenuIncludesSubfolders;

  /// No description provided for @libraryMenuPlayDirect.
  ///
  /// In en, this message translates to:
  /// **'Play only songs in this folder'**
  String get libraryMenuPlayDirect;

  /// No description provided for @libraryMenuPlayDirectNote.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}, without subfolders'**
  String libraryMenuPlayDirectNote(int count);

  /// No description provided for @libraryMenuSelectionTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song selected} other{{count} songs selected}}'**
  String libraryMenuSelectionTitle(int count);

  /// No description provided for @libraryMenuMore.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get libraryMenuMore;

  /// No description provided for @libraryMenuBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get libraryMenuBack;

  /// No description provided for @libraryMenuPlayNext.
  ///
  /// In en, this message translates to:
  /// **'Play next'**
  String get libraryMenuPlayNext;

  /// No description provided for @libraryMenuPlayingNext.
  ///
  /// In en, this message translates to:
  /// **'Playing next'**
  String get libraryMenuPlayingNext;

  /// No description provided for @libraryMenuQueued.
  ///
  /// In en, this message translates to:
  /// **'Added to queue'**
  String get libraryMenuQueued;

  /// No description provided for @libraryMenuQueueFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not change the queue'**
  String get libraryMenuQueueFailed;

  /// No description provided for @libraryMenuExcluded.
  ///
  /// In en, this message translates to:
  /// **'Excluded “{name}” from the library'**
  String libraryMenuExcluded(String name);

  /// No description provided for @libraryMenuUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get libraryMenuUndo;

  /// No description provided for @libraryMenuExcludeFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not exclude the folder'**
  String get libraryMenuExcludeFailed;

  /// No description provided for @libraryMenuUndoFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not undo'**
  String get libraryMenuUndoFailed;

  /// No description provided for @libraryMenuRevealFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file manager'**
  String get libraryMenuRevealFailed;

  /// No description provided for @libraryMenuLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the menu'**
  String get libraryMenuLoadFailed;

  /// No description provided for @libraryMenuSongInfo.
  ///
  /// In en, this message translates to:
  /// **'Song info'**
  String get libraryMenuSongInfo;

  /// No description provided for @libraryMenuPluginGone.
  ///
  /// In en, this message translates to:
  /// **'Plugin removed · {source}'**
  String libraryMenuPluginGone(String source);

  /// No description provided for @libraryInfoFormat.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get libraryInfoFormat;

  /// No description provided for @libraryInfoBitrate.
  ///
  /// In en, this message translates to:
  /// **'Bitrate'**
  String get libraryInfoBitrate;

  /// No description provided for @libraryInfoSampleRate.
  ///
  /// In en, this message translates to:
  /// **'Sample rate'**
  String get libraryInfoSampleRate;

  /// No description provided for @libraryInfoSampleRateValue.
  ///
  /// In en, this message translates to:
  /// **'{khz} kHz'**
  String libraryInfoSampleRateValue(String khz);

  /// No description provided for @libraryInfoBitDepth.
  ///
  /// In en, this message translates to:
  /// **'Bit depth'**
  String get libraryInfoBitDepth;

  /// No description provided for @libraryInfoBitDepthValue.
  ///
  /// In en, this message translates to:
  /// **'{bits}-bit'**
  String libraryInfoBitDepthValue(int bits);

  /// No description provided for @libraryInfoSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get libraryInfoSize;

  /// No description provided for @libraryInfoPath.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get libraryInfoPath;

  /// No description provided for @libraryInfoPlayCount.
  ///
  /// In en, this message translates to:
  /// **'Plays'**
  String get libraryInfoPlayCount;

  /// No description provided for @libraryInfoUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get libraryInfoUnknown;

  /// No description provided for @libraryInfoGroupTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get libraryInfoGroupTags;

  /// No description provided for @libraryInfoGroupAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get libraryInfoGroupAudio;

  /// No description provided for @libraryInfoGroupFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get libraryInfoGroupFile;

  /// No description provided for @libraryInfoGroupYou.
  ///
  /// In en, this message translates to:
  /// **'Yours'**
  String get libraryInfoGroupYou;

  /// No description provided for @libraryInfoTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get libraryInfoTitle;

  /// No description provided for @libraryInfoArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get libraryInfoArtist;

  /// No description provided for @libraryInfoAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get libraryInfoAlbum;

  /// No description provided for @libraryInfoAlbumArtist.
  ///
  /// In en, this message translates to:
  /// **'Album artist'**
  String get libraryInfoAlbumArtist;

  /// No description provided for @libraryInfoGenre.
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get libraryInfoGenre;

  /// No description provided for @libraryInfoComposer.
  ///
  /// In en, this message translates to:
  /// **'Composer'**
  String get libraryInfoComposer;

  /// No description provided for @libraryInfoReleased.
  ///
  /// In en, this message translates to:
  /// **'Release date'**
  String get libraryInfoReleased;

  /// No description provided for @libraryInfoTrackNo.
  ///
  /// In en, this message translates to:
  /// **'Track'**
  String get libraryInfoTrackNo;

  /// No description provided for @libraryInfoDisc.
  ///
  /// In en, this message translates to:
  /// **'Disc'**
  String get libraryInfoDisc;

  /// No description provided for @libraryInfoLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get libraryInfoLanguage;

  /// No description provided for @libraryInfoComment.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get libraryInfoComment;

  /// No description provided for @libraryInfoDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get libraryInfoDescription;

  /// No description provided for @libraryInfoDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get libraryInfoDuration;

  /// No description provided for @libraryInfoCodec.
  ///
  /// In en, this message translates to:
  /// **'Codec'**
  String get libraryInfoCodec;

  /// No description provided for @libraryInfoChannels.
  ///
  /// In en, this message translates to:
  /// **'Channels'**
  String get libraryInfoChannels;

  /// No description provided for @libraryInfoReplayGain.
  ///
  /// In en, this message translates to:
  /// **'ReplayGain'**
  String get libraryInfoReplayGain;

  /// No description provided for @libraryInfoReplayGainTrack.
  ///
  /// In en, this message translates to:
  /// **'Track {gain} dB'**
  String libraryInfoReplayGainTrack(String gain);

  /// No description provided for @libraryInfoReplayGainAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album {gain} dB'**
  String libraryInfoReplayGainAlbum(String gain);

  /// No description provided for @libraryInfoReplayGainR128.
  ///
  /// In en, this message translates to:
  /// **'{value} (R128)'**
  String libraryInfoReplayGainR128(String value);

  /// No description provided for @libraryInfoMusicFolder.
  ///
  /// In en, this message translates to:
  /// **'Music folder'**
  String get libraryInfoMusicFolder;

  /// No description provided for @libraryInfoModified.
  ///
  /// In en, this message translates to:
  /// **'File modified'**
  String get libraryInfoModified;

  /// No description provided for @libraryInfoAdded.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get libraryInfoAdded;

  /// No description provided for @libraryInfoFavorite.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get libraryInfoFavorite;

  /// No description provided for @libraryInfoRating.
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get libraryInfoRating;

  /// No description provided for @libraryInfoSkips.
  ///
  /// In en, this message translates to:
  /// **'Skipped'**
  String get libraryInfoSkips;

  /// No description provided for @libraryInfoFirstPlayed.
  ///
  /// In en, this message translates to:
  /// **'First played'**
  String get libraryInfoFirstPlayed;

  /// No description provided for @libraryInfoLastPlayed.
  ///
  /// In en, this message translates to:
  /// **'Last played'**
  String get libraryInfoLastPlayed;

  /// No description provided for @libraryInfoNeverPlayed.
  ///
  /// In en, this message translates to:
  /// **'Never played'**
  String get libraryInfoNeverPlayed;

  /// No description provided for @libraryInfoFavoriteOn.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get libraryInfoFavoriteOn;

  /// No description provided for @libraryInfoFavoriteOff.
  ///
  /// In en, this message translates to:
  /// **'Not a favorite'**
  String get libraryInfoFavoriteOff;

  /// No description provided for @libraryInfoUnknownArtist.
  ///
  /// In en, this message translates to:
  /// **'Unknown artist'**
  String get libraryInfoUnknownArtist;

  /// No description provided for @libraryInfoAutoDetected.
  ///
  /// In en, this message translates to:
  /// **'detected'**
  String get libraryInfoAutoDetected;

  /// No description provided for @libraryInfoThisYear.
  ///
  /// In en, this message translates to:
  /// **'this year'**
  String get libraryInfoThisYear;

  /// No description provided for @libraryInfoMono.
  ///
  /// In en, this message translates to:
  /// **'Mono'**
  String get libraryInfoMono;

  /// No description provided for @libraryInfoStereo.
  ///
  /// In en, this message translates to:
  /// **'Stereo'**
  String get libraryInfoStereo;

  /// No description provided for @libraryInfoYearsAgo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 year ago} other{{count} years ago}}'**
  String libraryInfoYearsAgo(int count);

  /// No description provided for @libraryInfoChannelCount.
  ///
  /// In en, this message translates to:
  /// **'{count} channels'**
  String libraryInfoChannelCount(int count);

  /// No description provided for @libraryInfoTimes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 time} other{{count} times}}'**
  String libraryInfoTimes(int count);

  /// No description provided for @libraryInfoBitrateAverage.
  ///
  /// In en, this message translates to:
  /// **'{kbps} kbps (average)'**
  String libraryInfoBitrateAverage(int kbps);

  /// No description provided for @libraryInfoDateWithAge.
  ///
  /// In en, this message translates to:
  /// **'{date} · {age}'**
  String libraryInfoDateWithAge(String date, String age);

  /// No description provided for @libraryInfoShowEmpty.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Show 1 empty field} other{Show {count} empty fields}}'**
  String libraryInfoShowEmpty(int count);

  /// No description provided for @libraryInfoHideEmpty.
  ///
  /// In en, this message translates to:
  /// **'Hide empty fields'**
  String get libraryInfoHideEmpty;

  /// No description provided for @libraryInfoNoEmpty.
  ///
  /// In en, this message translates to:
  /// **'No empty fields'**
  String get libraryInfoNoEmpty;

  /// No description provided for @libraryInfoEmptyBadge.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 empty field} other{{count} empty fields}}'**
  String libraryInfoEmptyBadge(int count);

  /// No description provided for @libraryInfoMissingTitle.
  ///
  /// In en, this message translates to:
  /// **'File not found'**
  String get libraryInfoMissingTitle;

  /// No description provided for @libraryInfoEditedTooltip.
  ///
  /// In en, this message translates to:
  /// **'Edited in Hilody · open to edit'**
  String get libraryInfoEditedTooltip;

  /// No description provided for @libraryInfoEditedSpoken.
  ///
  /// In en, this message translates to:
  /// **'{label} edited in Hilody, open to edit'**
  String libraryInfoEditedSpoken(String label);

  /// No description provided for @libraryInfoMissingBody.
  ///
  /// In en, this message translates to:
  /// **'Missing since {date}. The song stays in the library with what was read last; it returns when the file is back and scanned again.'**
  String libraryInfoMissingBody(String date);

  /// No description provided for @libraryInfoMissingBodyNoDate.
  ///
  /// In en, this message translates to:
  /// **'The song stays in the library with what was read last; it returns when the file is back and scanned again.'**
  String get libraryInfoMissingBodyNoDate;

  /// No description provided for @libraryInfoScanErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Tags could not be read'**
  String get libraryInfoScanErrorTitle;

  /// No description provided for @libraryInfoScanErrorBody.
  ///
  /// In en, this message translates to:
  /// **'The file is damaged or in a format Hilody cannot read tags from.'**
  String get libraryInfoScanErrorBody;

  /// No description provided for @libraryInfoTaglessTitle.
  ///
  /// In en, this message translates to:
  /// **'This file has almost no tags'**
  String get libraryInfoTaglessTitle;

  /// No description provided for @libraryInfoTaglessBody.
  ///
  /// In en, this message translates to:
  /// **'No artist, album, genre or year. The title comes from the file name. Edit tags in the song menu › Edit song info.'**
  String get libraryInfoTaglessBody;

  /// No description provided for @libraryInfoCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied: {value}'**
  String libraryInfoCopied(String value);

  /// No description provided for @libraryInfoGoArtist.
  ///
  /// In en, this message translates to:
  /// **'Open artist page {name}'**
  String libraryInfoGoArtist(String name);

  /// No description provided for @libraryInfoGoAlbum.
  ///
  /// In en, this message translates to:
  /// **'Open album page {name}'**
  String libraryInfoGoAlbum(String name);

  /// No description provided for @libraryInfoGoGenre.
  ///
  /// In en, this message translates to:
  /// **'Open genre page {name}'**
  String libraryInfoGoGenre(String name);

  /// No description provided for @libraryInfoGoLanguage.
  ///
  /// In en, this message translates to:
  /// **'Open language page {name}'**
  String libraryInfoGoLanguage(String name);

  /// No description provided for @libraryInfoMore.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get libraryInfoMore;

  /// No description provided for @libraryInfoClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get libraryInfoClose;

  /// No description provided for @libraryInfoLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the song info'**
  String get libraryInfoLoadFailed;

  /// No description provided for @libraryInfoGroupSource.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get libraryInfoGroupSource;

  /// No description provided for @libraryInfoSourcePlugin.
  ///
  /// In en, this message translates to:
  /// **'Plugin'**
  String get libraryInfoSourcePlugin;

  /// No description provided for @libraryInfoSourceLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get libraryInfoSourceLink;

  /// No description provided for @libraryInfoSourceCode.
  ///
  /// In en, this message translates to:
  /// **'Track ID'**
  String get libraryInfoSourceCode;

  /// No description provided for @libraryInfoGoPlugin.
  ///
  /// In en, this message translates to:
  /// **'Open plugin page {name}'**
  String libraryInfoGoPlugin(String name);

  /// No description provided for @libraryInfoOpenOn.
  ///
  /// In en, this message translates to:
  /// **'Open on {source}'**
  String libraryInfoOpenOn(String source);

  /// No description provided for @libraryInfoOpenLinkFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the link'**
  String get libraryInfoOpenLinkFailed;

  /// No description provided for @libraryInfoSourceGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugin {source} removed'**
  String libraryInfoSourceGoneTitle(String source);

  /// No description provided for @libraryInfoSourceGoneBody.
  ///
  /// In en, this message translates to:
  /// **'The song stays in your playlists, Favorites and History with the saved info.'**
  String get libraryInfoSourceGoneBody;

  /// No description provided for @libraryInfoSourceGoneReinstall.
  ///
  /// In en, this message translates to:
  /// **'Install {source} again to play this song.'**
  String libraryInfoSourceGoneReinstall(String source);

  /// No description provided for @libraryInfoSourceGoneReinstallBare.
  ///
  /// In en, this message translates to:
  /// **'Install the plugin again to play this song.'**
  String get libraryInfoSourceGoneReinstallBare;

  /// No description provided for @libraryPanelLabel.
  ///
  /// In en, this message translates to:
  /// **'Selected songs'**
  String get libraryPanelLabel;

  /// No description provided for @libraryPanelClear.
  ///
  /// In en, this message translates to:
  /// **'Clear selection'**
  String get libraryPanelClear;

  /// No description provided for @libraryPanelPlayAll.
  ///
  /// In en, this message translates to:
  /// **'Play all selected'**
  String get libraryPanelPlayAll;

  /// No description provided for @libraryPanelEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit info'**
  String get libraryPanelEdit;

  /// No description provided for @libraryPanelAddToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist…'**
  String get libraryPanelAddToPlaylist;

  /// No description provided for @libraryPanelMore.
  ///
  /// In en, this message translates to:
  /// **'Options for the selection'**
  String get libraryPanelMore;

  /// No description provided for @libraryPanelSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all songs on this screen'**
  String get libraryPanelSelectAll;

  /// No description provided for @libraryPanelExpand.
  ///
  /// In en, this message translates to:
  /// **'Show the selected songs'**
  String get libraryPanelExpand;

  /// No description provided for @libraryPanelCollapse.
  ///
  /// In en, this message translates to:
  /// **'Collapse'**
  String get libraryPanelCollapse;

  /// No description provided for @libraryPanelReorder.
  ///
  /// In en, this message translates to:
  /// **'Drag to change the play order'**
  String get libraryPanelReorder;

  /// No description provided for @libraryMenuCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not copy'**
  String get libraryMenuCopyFailed;

  /// No description provided for @libraryActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t complete the action'**
  String get libraryActionFailed;

  /// No description provided for @libraryRowPluginGone.
  ///
  /// In en, this message translates to:
  /// **'Plugin removed'**
  String get libraryRowPluginGone;

  /// No description provided for @libraryRowCannotPlay.
  ///
  /// In en, this message translates to:
  /// **'Can\'t play'**
  String get libraryRowCannotPlay;

  /// No description provided for @libraryRowPluginGoneTap.
  ///
  /// In en, this message translates to:
  /// **'Plugin {source} was removed.'**
  String libraryRowPluginGoneTap(String source);

  /// No description provided for @libraryRowPluginGoneTapBare.
  ///
  /// In en, this message translates to:
  /// **'Plugin was removed.'**
  String get libraryRowPluginGoneTapBare;

  /// No description provided for @libraryRowSourceNoteCannotPlay.
  ///
  /// In en, this message translates to:
  /// **'Source: {source}, can\'t play'**
  String libraryRowSourceNoteCannotPlay(String source);

  /// No description provided for @libraryRowSourceNote.
  ///
  /// In en, this message translates to:
  /// **'Source: {source}'**
  String libraryRowSourceNote(String source);

  /// No description provided for @libraryGroupDurationBelow.
  ///
  /// In en, this message translates to:
  /// **'< {min} min'**
  String libraryGroupDurationBelow(int min);

  /// No description provided for @libraryGroupDurationBetween.
  ///
  /// In en, this message translates to:
  /// **'{from}–{to} min'**
  String libraryGroupDurationBetween(int from, int to);

  /// No description provided for @libraryGroupDurationFrom.
  ///
  /// In en, this message translates to:
  /// **'≥ {min} min'**
  String libraryGroupDurationFrom(int min);

  /// No description provided for @libraryGroupPlaysAtLeast.
  ///
  /// In en, this message translates to:
  /// **'{n}+ plays'**
  String libraryGroupPlaysAtLeast(int n);

  /// No description provided for @libraryGroupPlaysRange.
  ///
  /// In en, this message translates to:
  /// **'{from}–{to} plays'**
  String libraryGroupPlaysRange(int from, int to);

  /// No description provided for @libraryGroupPlaysNone.
  ///
  /// In en, this message translates to:
  /// **'Never played'**
  String get libraryGroupPlaysNone;

  /// No description provided for @libraryGroupCountAtLeast.
  ///
  /// In en, this message translates to:
  /// **'{n}+'**
  String libraryGroupCountAtLeast(int n);

  /// No description provided for @libraryGroupCountRange.
  ///
  /// In en, this message translates to:
  /// **'{from}–{to}'**
  String libraryGroupCountRange(int from, int to);

  /// No description provided for @libraryGroupNoAlbum.
  ///
  /// In en, this message translates to:
  /// **'No album'**
  String get libraryGroupNoAlbum;

  /// No description provided for @libraryGroupDisc.
  ///
  /// In en, this message translates to:
  /// **'Disc {n}'**
  String libraryGroupDisc(int n);

  /// No description provided for @libraryJumpTitle.
  ///
  /// In en, this message translates to:
  /// **'Jump to'**
  String get libraryJumpTitle;

  /// No description provided for @libraryJumpSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sorted by {sort} · {count} {unit}'**
  String libraryJumpSubtitle(String sort, int count, String unit);

  /// No description provided for @libraryFastScrollLabel.
  ///
  /// In en, this message translates to:
  /// **'Fast scroll'**
  String get libraryFastScrollLabel;

  /// No description provided for @libraryTypeAheadFound.
  ///
  /// In en, this message translates to:
  /// **'Jump to {what}: {prefix}'**
  String libraryTypeAheadFound(String what, String prefix);

  /// No description provided for @libraryTypeAheadNone.
  ///
  /// In en, this message translates to:
  /// **'No {what} starting with {prefix}'**
  String libraryTypeAheadNone(String what, String prefix);

  /// No description provided for @libraryTypeAheadSongTitle.
  ///
  /// In en, this message translates to:
  /// **'song title'**
  String get libraryTypeAheadSongTitle;

  /// No description provided for @libraryUnitItems.
  ///
  /// In en, this message translates to:
  /// **'items'**
  String get libraryUnitItems;

  /// No description provided for @libraryItemCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item} other{{count} items}}'**
  String libraryItemCount(int count);

  /// No description provided for @libraryVariousArtists.
  ///
  /// In en, this message translates to:
  /// **'Various Artists'**
  String get libraryVariousArtists;

  /// No description provided for @librarySinglesAndEps.
  ///
  /// In en, this message translates to:
  /// **'Singles & EPs'**
  String get librarySinglesAndEps;

  /// No description provided for @librarySinglesOf.
  ///
  /// In en, this message translates to:
  /// **'Singles & EPs · {name}'**
  String librarySinglesOf(String name);

  /// No description provided for @librarySingleEpCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 single or EP} other{{count} singles & EPs}}'**
  String librarySingleEpCount(int count);

  /// No description provided for @libraryReleaseSingle.
  ///
  /// In en, this message translates to:
  /// **'Single'**
  String get libraryReleaseSingle;

  /// No description provided for @libraryReleaseEp.
  ///
  /// In en, this message translates to:
  /// **'EP'**
  String get libraryReleaseEp;

  /// No description provided for @libraryArtistRoleTooltip.
  ///
  /// In en, this message translates to:
  /// **'Choose artist role'**
  String get libraryArtistRoleTooltip;

  /// No description provided for @libraryArtistRoleLabel.
  ///
  /// In en, this message translates to:
  /// **'Role: {role}'**
  String libraryArtistRoleLabel(String role);

  /// No description provided for @libraryRoleArtist.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get libraryRoleArtist;

  /// No description provided for @libraryRoleAlbumArtist.
  ///
  /// In en, this message translates to:
  /// **'Album artists'**
  String get libraryRoleAlbumArtist;

  /// No description provided for @libraryRoleComposer.
  ///
  /// In en, this message translates to:
  /// **'Composers'**
  String get libraryRoleComposer;

  /// No description provided for @libraryAlbumArtistCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 album artist} other{{count} album artists}}'**
  String libraryAlbumArtistCount(int count);

  /// No description provided for @libraryComposerCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 composer} other{{count} composers}}'**
  String libraryComposerCount(int count);

  /// No description provided for @libraryUnitAlbumArtists.
  ///
  /// In en, this message translates to:
  /// **'album artists'**
  String get libraryUnitAlbumArtists;

  /// No description provided for @libraryUnitComposers.
  ///
  /// In en, this message translates to:
  /// **'composers'**
  String get libraryUnitComposers;

  /// No description provided for @libraryMenuGoComposer.
  ///
  /// In en, this message translates to:
  /// **'Go to composer'**
  String get libraryMenuGoComposer;

  /// No description provided for @libraryInfoGoComposer.
  ///
  /// In en, this message translates to:
  /// **'Open composer page {name}'**
  String libraryInfoGoComposer(String name);

  /// No description provided for @libraryHideOne.
  ///
  /// In en, this message translates to:
  /// **'Removed “{title}” from the library'**
  String libraryHideOne(String title);

  /// No description provided for @libraryHideMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Removed 1 song from the library} other{Removed {count} songs from the library}}'**
  String libraryHideMany(int count);

  /// No description provided for @libraryHideFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not remove from the library'**
  String get libraryHideFailed;

  /// No description provided for @libraryMenuAddToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Add to library'**
  String get libraryMenuAddToLibrary;

  /// No description provided for @libraryMenuRemoveFromLibrary.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get libraryMenuRemoveFromLibrary;

  /// No description provided for @libraryMenuOnlineSongsNote.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 online song} other{{count} online songs}}'**
  String libraryMenuOnlineSongsNote(int count);

  /// No description provided for @libraryMenuMixedHideNote.
  ///
  /// In en, this message translates to:
  /// **'{local, plural, =1{1 local song} other{{local} local songs}}: keep files · {remote, plural, =1{1 online song} other{{remote} online songs}}: remove'**
  String libraryMenuMixedHideNote(int local, int remote);

  /// No description provided for @libraryRemoveTitleOne.
  ///
  /// In en, this message translates to:
  /// **'Remove from library?'**
  String get libraryRemoveTitleOne;

  /// No description provided for @libraryRemoveTitleMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Remove 1 song from library?} other{Remove {count} songs from library?}}'**
  String libraryRemoveTitleMany(int count);

  /// No description provided for @libraryRemoveBodyOne.
  ///
  /// In en, this message translates to:
  /// **'“{title}” will no longer be in your library.'**
  String libraryRemoveBodyOne(String title);

  /// No description provided for @libraryRemoveBodyGroup.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song from “{name}” will no longer be in your library.} other{{count} songs from “{name}” will no longer be in your library.}}'**
  String libraryRemoveBodyGroup(int count, String name);

  /// No description provided for @libraryRemoveBodySelection.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song will no longer be in your library.} other{{count} songs will no longer be in your library.}}'**
  String libraryRemoveBodySelection(int count);

  /// No description provided for @libraryRemoveLossOneBoth.
  ///
  /// In en, this message translates to:
  /// **'It will also be removed from Favorites and playlists, but stays in History.'**
  String get libraryRemoveLossOneBoth;

  /// No description provided for @libraryRemoveLossOnePlaylist.
  ///
  /// In en, this message translates to:
  /// **'It will also be removed from playlists, but stays in History.'**
  String get libraryRemoveLossOnePlaylist;

  /// No description provided for @libraryRemoveLossOneFavorite.
  ///
  /// In en, this message translates to:
  /// **'It will also be removed from Favorites, but stays in History.'**
  String get libraryRemoveLossOneFavorite;

  /// No description provided for @libraryRemoveLossManyBoth.
  ///
  /// In en, this message translates to:
  /// **'{favorites, plural, =1{1 song will also be removed from Favorites} other{{favorites} songs will also be removed from Favorites}}, {playlists, plural, =1{1 song from playlists} other{{playlists} songs from playlists}}; they stay in History.'**
  String libraryRemoveLossManyBoth(int favorites, int playlists);

  /// No description provided for @libraryRemoveLossManyFavorite.
  ///
  /// In en, this message translates to:
  /// **'{favorites, plural, =1{1 song will also be removed from Favorites; it stays in History.} other{{favorites} songs will also be removed from Favorites; they stay in History.}}'**
  String libraryRemoveLossManyFavorite(int favorites);

  /// No description provided for @libraryRemoveLossManyPlaylist.
  ///
  /// In en, this message translates to:
  /// **'{playlists, plural, =1{1 song will also be removed from playlists; it stays in History.} other{{playlists} songs will also be removed from playlists; they stay in History.}}'**
  String libraryRemoveLossManyPlaylist(int playlists);

  /// No description provided for @libraryRemoveSavedOne.
  ///
  /// In en, this message translates to:
  /// **'It also leaves the saved album or playlist and won’t be added back automatically.'**
  String get libraryRemoveSavedOne;

  /// No description provided for @libraryRemoveSavedMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song also leaves a saved album or playlist and won’t be added back automatically.} other{{count} songs also leave saved albums or playlists and won’t be added back automatically.}}'**
  String libraryRemoveSavedMany(int count);

  /// No description provided for @libraryRemoveLossAndSavedOne.
  ///
  /// In en, this message translates to:
  /// **'It will also be removed from {kind, select, both{Favorites and playlists} playlist{playlists} other{Favorites}}, but stays in History, and leaves the saved album or playlist (won’t be added back automatically).'**
  String libraryRemoveLossAndSavedOne(String kind);

  /// No description provided for @libraryRemoveLossAndSavedMany.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, both{{favorites, plural, =1{1 song will also be removed from Favorites} other{{favorites} songs will also be removed from Favorites}}, {playlists, plural, =1{1 song from playlists} other{{playlists} songs from playlists}}; they stay in History} playlist{{playlists, plural, =1{1 song will also be removed from playlists; it stays in History} other{{playlists} songs will also be removed from playlists; they stay in History}}} other{{favorites, plural, =1{1 song will also be removed from Favorites; it stays in History} other{{favorites} songs will also be removed from Favorites; they stay in History}}}}, and {saved, plural, =1{1 song leaves a saved album or playlist (won’t be added back automatically).} other{{saved} songs leave saved albums or playlists (won’t be added back automatically).}}'**
  String libraryRemoveLossAndSavedMany(
    String kind,
    int favorites,
    int playlists,
    int saved,
  );

  /// No description provided for @libraryRemoveConfirmMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Remove 1 song} other{Remove {count} songs}}'**
  String libraryRemoveConfirmMany(int count);

  /// No description provided for @libraryAddedToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Added to library'**
  String get libraryAddedToLibrary;

  /// No description provided for @libraryAddedManyToLibrary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Added 1 song to library} other{Added {count} songs to library}}'**
  String libraryAddedManyToLibrary(int count);

  /// No description provided for @libraryAddedSomeToLibrary.
  ///
  /// In en, this message translates to:
  /// **'{added, plural, =1{Added 1 song ({already} already in library)} other{Added {added} songs ({already} already in library)}}'**
  String libraryAddedSomeToLibrary(int added, int already);

  /// No description provided for @libraryAddedPagedToLibrary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Added 1 song from “{name}” to library} other{Added {count} songs from “{name}” to library}}'**
  String libraryAddedPagedToLibrary(int count, String name);

  /// No description provided for @libraryAddedCappedToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Added the first {cap} songs from “{name}” to library (up to {cap} songs at a time).'**
  String libraryAddedCappedToLibrary(String name, int cap);

  /// No description provided for @libraryAddedCappedUnnamedToLibrary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Added 1 song to library (up to {cap} songs at a time).} other{Added {count} songs to library (up to {cap} songs at a time).}}'**
  String libraryAddedCappedUnnamedToLibrary(int count, int cap);

  /// No description provided for @libraryUnsaveStayNote.
  ///
  /// In en, this message translates to:
  /// **'Songs you favorited, added to playlists, or added individually will stay.'**
  String get libraryUnsaveStayNote;

  /// No description provided for @libraryAddToLibraryFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not add to library'**
  String get libraryAddToLibraryFailed;

  /// No description provided for @libraryRemovedOne.
  ///
  /// In en, this message translates to:
  /// **'Removed “{title}” from library'**
  String libraryRemovedOne(String title);

  /// No description provided for @libraryRemovedMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Removed 1 song from library} other{Removed {count} songs from library}}'**
  String libraryRemovedMany(int count);

  /// No description provided for @libraryRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not remove from library'**
  String get libraryRemoveFailed;

  /// No description provided for @libraryMixedHideTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Remove 1 song from library?} other{Remove {count} songs from library?}}'**
  String libraryMixedHideTitle(int count);

  /// No description provided for @libraryMixedHideLocal.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 local song moves to Removed; the file stays on your device and can be restored in Settings › Library › Removed.} other{{count} local songs move to Removed; files stay on your device and can be restored in Settings › Library › Removed.}}'**
  String libraryMixedHideLocal(int count);

  /// No description provided for @libraryMixedHideRemote.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 online song will be removed from your library.} other{{count} online songs will be removed from your library.}}'**
  String libraryMixedHideRemote(int count);

  /// No description provided for @libraryMixedLossBoth.
  ///
  /// In en, this message translates to:
  /// **'{favorites, plural, =1{1 song will also be removed from Favorites} other{{favorites} songs will also be removed from Favorites}}, {playlists, plural, =1{1 song from playlists} other{{playlists} songs from playlists}}.'**
  String libraryMixedLossBoth(int favorites, int playlists);

  /// No description provided for @libraryMixedLossFavorite.
  ///
  /// In en, this message translates to:
  /// **'{favorites, plural, =1{1 song will also be removed from Favorites.} other{{favorites} songs will also be removed from Favorites.}}'**
  String libraryMixedLossFavorite(int favorites);

  /// No description provided for @libraryMixedLossPlaylist.
  ///
  /// In en, this message translates to:
  /// **'{playlists, plural, =1{1 song will also be removed from playlists.} other{{playlists} songs will also be removed from playlists.}}'**
  String libraryMixedLossPlaylist(int playlists);

  /// No description provided for @libraryMixedLossAndSaved.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, both{{favorites, plural, =1{1 song will also be removed from Favorites} other{{favorites} songs will also be removed from Favorites}}, {playlists, plural, =1{1 song from playlists} other{{playlists} songs from playlists}}} playlist{{playlists, plural, =1{1 song will also be removed from playlists} other{{playlists} songs will also be removed from playlists}}} other{{favorites, plural, =1{1 song will also be removed from Favorites} other{{favorites} songs will also be removed from Favorites}}}}, and {saved, plural, =1{1 song leaves a saved album or playlist (won’t be added back automatically).} other{{saved} songs leave saved albums or playlists (won’t be added back automatically).}}'**
  String libraryMixedLossAndSaved(
    String kind,
    int favorites,
    int playlists,
    int saved,
  );

  /// No description provided for @libraryMixedHideConfirm.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Remove 1 song} other{Remove {count} songs}}'**
  String libraryMixedHideConfirm(int count);

  /// No description provided for @libraryUnfavoriteTitleOne.
  ///
  /// In en, this message translates to:
  /// **'Remove from Favorites?'**
  String get libraryUnfavoriteTitleOne;

  /// No description provided for @libraryUnfavoriteTitleMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Remove 1 song from Favorites?} other{Remove {count} songs from Favorites?}}'**
  String libraryUnfavoriteTitleMany(int count);

  /// No description provided for @libraryUnfavoriteBodyOne.
  ///
  /// In en, this message translates to:
  /// **'“{title}” will no longer be in Favorites.'**
  String libraryUnfavoriteBodyOne(String title);

  /// No description provided for @libraryUnfavoriteBodyMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song will no longer be in Favorites.} other{{count} songs will no longer be in Favorites.}}'**
  String libraryUnfavoriteBodyMany(int count);

  /// No description provided for @libraryUnfavoriteAlsoRemoveOne.
  ///
  /// In en, this message translates to:
  /// **'Also remove from library'**
  String get libraryUnfavoriteAlsoRemoveOne;

  /// No description provided for @libraryUnfavoriteAlsoRemoveMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Also remove 1 online song from library} other{Also remove {count} online songs from library}}'**
  String libraryUnfavoriteAlsoRemoveMany(int count);

  /// No description provided for @libraryUnfavoritedMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Removed 1 song from Favorites} other{Removed {count} songs from Favorites}}'**
  String libraryUnfavoritedMany(int count);

  /// No description provided for @libraryUnfavoritedAndRemovedOne.
  ///
  /// In en, this message translates to:
  /// **'Removed “{title}” from Favorites and library'**
  String libraryUnfavoritedAndRemovedOne(String title);

  /// No description provided for @libraryUnfavoritedAndRemovedMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Removed 1 song from Favorites and library} other{Removed {count} songs from Favorites and library}}'**
  String libraryUnfavoritedAndRemovedMany(int count);

  /// No description provided for @libraryFavoriteAddedWithLibrary.
  ///
  /// In en, this message translates to:
  /// **'Added to Favorites and library'**
  String get libraryFavoriteAddedWithLibrary;

  /// No description provided for @libraryAiNotForSong.
  ///
  /// In en, this message translates to:
  /// **'This source does not allow AI use'**
  String get libraryAiNotForSong;

  /// No description provided for @libraryAiNotForSongs.
  ///
  /// In en, this message translates to:
  /// **'These sources do not allow AI use'**
  String get libraryAiNotForSongs;

  /// No description provided for @librarySourceRetrying.
  ///
  /// In en, this message translates to:
  /// **'Retrying'**
  String get librarySourceRetrying;

  /// No description provided for @librarySourceBusyUntil.
  ///
  /// In en, this message translates to:
  /// **'Busy · try again at {time}'**
  String librarySourceBusyUntil(String time);

  /// No description provided for @librarySourcesSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching {count, plural, =1{1 more source} other{{count} more sources}}'**
  String librarySourcesSearching(int count);

  /// No description provided for @playlistFavoritesName.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get playlistFavoritesName;

  /// No description provided for @playlistDefaultName.
  ///
  /// In en, this message translates to:
  /// **'New playlist'**
  String get playlistDefaultName;

  /// No description provided for @playlistCopyName.
  ///
  /// In en, this message translates to:
  /// **'{name} (copy)'**
  String playlistCopyName(String name);

  /// No description provided for @playlistFavoritesCopyName.
  ///
  /// In en, this message translates to:
  /// **'Favorites ({date})'**
  String playlistFavoritesCopyName(String date);

  /// No description provided for @playlistYours.
  ///
  /// In en, this message translates to:
  /// **'Your playlists'**
  String get playlistYours;

  /// No description provided for @playlistCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 playlist} other{{count} playlists}}'**
  String playlistCount(int count);

  /// No description provided for @playlistTrackCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No songs} =1{1 song} other{{count} songs}}'**
  String playlistTrackCount(int count);

  /// No description provided for @playlistEditedOn.
  ///
  /// In en, this message translates to:
  /// **'Edited {date}'**
  String playlistEditedOn(String date);

  /// No description provided for @playlistFilterHint.
  ///
  /// In en, this message translates to:
  /// **'Filter playlists'**
  String get playlistFilterHint;

  /// No description provided for @playlistFilterNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No playlists match.'**
  String get playlistFilterNoMatch;

  /// No description provided for @playlistsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No playlists yet'**
  String get playlistsEmptyTitle;

  /// No description provided for @playlistsEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Create a playlist to keep songs in your own order, or import an M3U file.'**
  String get playlistsEmptyMessage;

  /// No description provided for @playlistCreateAction.
  ///
  /// In en, this message translates to:
  /// **'Create playlist'**
  String get playlistCreateAction;

  /// No description provided for @playlistImportM3uAction.
  ///
  /// In en, this message translates to:
  /// **'Import M3U file…'**
  String get playlistImportM3uAction;

  /// No description provided for @playlistHubStats.
  ///
  /// In en, this message translates to:
  /// **'Stats'**
  String get playlistHubStats;

  /// No description provided for @playlistFabOpen.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get playlistFabOpen;

  /// No description provided for @playlistFabClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get playlistFabClose;

  /// No description provided for @playlistFabNew.
  ///
  /// In en, this message translates to:
  /// **'New playlist'**
  String get playlistFabNew;

  /// No description provided for @playlistFabImport.
  ///
  /// In en, this message translates to:
  /// **'Import M3U file'**
  String get playlistFabImport;

  /// No description provided for @playlistFabSmart.
  ///
  /// In en, this message translates to:
  /// **'Smart playlist'**
  String get playlistFabSmart;

  /// No description provided for @playlistFilterSongsNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No songs match.'**
  String get playlistFilterSongsNoMatch;

  /// No description provided for @playlistDragHandle.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder'**
  String get playlistDragHandle;

  /// No description provided for @playlistNotInLibrary.
  ///
  /// In en, this message translates to:
  /// **'Not in library'**
  String get playlistNotInLibrary;

  /// No description provided for @playlistUnavailableNote.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song is} other{{count} songs are}} not in your library: dimmed and skipped when playing.'**
  String playlistUnavailableNote(int count);

  /// No description provided for @playlistRemoveUnavailableAction.
  ///
  /// In en, this message translates to:
  /// **'Remove {count}'**
  String playlistRemoveUnavailableAction(int count);

  /// No description provided for @playlistEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'This playlist is empty'**
  String get playlistEmptyTitle;

  /// No description provided for @playlistEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Add songs from the menu of any song, album or artist (Add to playlist…), or select several songs and add them at once.'**
  String get playlistEmptyMessage;

  /// No description provided for @playlistFavoritesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No favorites yet'**
  String get playlistFavoritesEmptyTitle;

  /// No description provided for @playlistFavoritesEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Tap [icon] on a song to add it here.'**
  String get playlistFavoritesEmptyMessage;

  /// No description provided for @playlistFavoritesEmptyIconLabel.
  ///
  /// In en, this message translates to:
  /// **'favorite'**
  String get playlistFavoritesEmptyIconLabel;

  /// No description provided for @playlistNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Playlist not found'**
  String get playlistNotFoundTitle;

  /// No description provided for @playlistNotFoundMessage.
  ///
  /// In en, this message translates to:
  /// **'It may have been deleted.'**
  String get playlistNotFoundMessage;

  /// No description provided for @playlistSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the playlist'**
  String get playlistSaveFailed;

  /// No description provided for @playlistMenuGoTo.
  ///
  /// In en, this message translates to:
  /// **'Go to playlist'**
  String get playlistMenuGoTo;

  /// No description provided for @playlistMenuGoToFavorites.
  ///
  /// In en, this message translates to:
  /// **'Go to Favorites'**
  String get playlistMenuGoToFavorites;

  /// No description provided for @playlistMenuAskAi.
  ///
  /// In en, this message translates to:
  /// **'Ask AI about this playlist'**
  String get playlistMenuAskAi;

  /// No description provided for @playlistMenuEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit playlist'**
  String get playlistMenuEdit;

  /// No description provided for @playlistMenuEditHint.
  ///
  /// In en, this message translates to:
  /// **'Change the name, description and cover.'**
  String get playlistMenuEditHint;

  /// No description provided for @playlistMenuChangeCover.
  ///
  /// In en, this message translates to:
  /// **'Change playlist image'**
  String get playlistMenuChangeCover;

  /// No description provided for @playlistMenuDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete playlist'**
  String get playlistMenuDelete;

  /// No description provided for @playlistMenuDeleteHint.
  ///
  /// In en, this message translates to:
  /// **'Music files stay'**
  String get playlistMenuDeleteHint;

  /// No description provided for @playlistMenuDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate playlist'**
  String get playlistMenuDuplicate;

  /// No description provided for @playlistMenuExportM3u.
  ///
  /// In en, this message translates to:
  /// **'Export M3U file…'**
  String get playlistMenuExportM3u;

  /// No description provided for @playlistMenuExportM3uHint.
  ///
  /// In en, this message translates to:
  /// **'Absolute paths'**
  String get playlistMenuExportM3uHint;

  /// No description provided for @playlistMenuExportM3uRelative.
  ///
  /// In en, this message translates to:
  /// **'Export M3U, relative paths…'**
  String get playlistMenuExportM3uRelative;

  /// No description provided for @playlistMenuExportM3uRelativeHint.
  ///
  /// In en, this message translates to:
  /// **'Keep the .m3u8 file next to the music folder: copy the whole folder to another device and it still opens.'**
  String get playlistMenuExportM3uRelativeHint;

  /// No description provided for @playlistMenuRemoveDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Remove duplicates'**
  String get playlistMenuRemoveDuplicates;

  /// No description provided for @playlistMenuRemoveDuplicatesHint.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 repeated song} other{{count} repeated songs}} · keep the first'**
  String playlistMenuRemoveDuplicatesHint(int count);

  /// No description provided for @playlistMenuRemoveUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Remove missing songs'**
  String get playlistMenuRemoveUnavailable;

  /// No description provided for @playlistMenuRemoveUnavailableHint.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} not in your library'**
  String playlistMenuRemoveUnavailableHint(int count);

  /// No description provided for @playlistMenuSaveAs.
  ///
  /// In en, this message translates to:
  /// **'Save as playlist'**
  String get playlistMenuSaveAs;

  /// No description provided for @playlistMenuClearFavorites.
  ///
  /// In en, this message translates to:
  /// **'Remove all from Favorites'**
  String get playlistMenuClearFavorites;

  /// No description provided for @playlistMenuClearFavoritesHint.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} · music files stay'**
  String playlistMenuClearFavoritesHint(int count);

  /// No description provided for @playlistMenuMove.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get playlistMenuMove;

  /// No description provided for @playlistMenuMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get playlistMenuMoveUp;

  /// No description provided for @playlistMenuMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get playlistMenuMoveDown;

  /// No description provided for @playlistMenuRemoveEntry.
  ///
  /// In en, this message translates to:
  /// **'Remove from playlist'**
  String get playlistMenuRemoveEntry;

  /// No description provided for @playlistMenuRemoveFavorite.
  ///
  /// In en, this message translates to:
  /// **'Remove from Favorites'**
  String get playlistMenuRemoveFavorite;

  /// No description provided for @playlistRemovedEntry.
  ///
  /// In en, this message translates to:
  /// **'Removed “{title}”'**
  String playlistRemovedEntry(String title);

  /// No description provided for @playlistRemovedFavorite.
  ///
  /// In en, this message translates to:
  /// **'Removed “{title}” from Favorites'**
  String playlistRemovedFavorite(String title);

  /// No description provided for @playlistRemovedDuplicates.
  ///
  /// In en, this message translates to:
  /// **'Removed {count, plural, =1{1 duplicate} other{{count} duplicates}}'**
  String playlistRemovedDuplicates(int count);

  /// No description provided for @playlistRemovedUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Removed {count, plural, =1{1 missing song} other{{count} missing songs}}'**
  String playlistRemovedUnavailable(int count);

  /// No description provided for @playlistClearedFavorites.
  ///
  /// In en, this message translates to:
  /// **'Removed everything from Favorites'**
  String get playlistClearedFavorites;

  /// No description provided for @playlistSaved.
  ///
  /// In en, this message translates to:
  /// **'Playlist saved'**
  String get playlistSaved;

  /// No description provided for @playlistDuplicated.
  ///
  /// In en, this message translates to:
  /// **'Created “{name}”'**
  String playlistDuplicated(String name);

  /// No description provided for @playlistFavoritedAll.
  ///
  /// In en, this message translates to:
  /// **'Added {added} to Favorites{skipped, plural, =0{} other{, skipped {skipped}}}'**
  String playlistFavoritedAll(int added, int skipped);

  /// No description provided for @playlistCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'New playlist'**
  String get playlistCreateTitle;

  /// No description provided for @playlistCreateConfirm.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get playlistCreateConfirm;

  /// No description provided for @playlistEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit playlist'**
  String get playlistEditTitle;

  /// No description provided for @playlistNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get playlistNameLabel;

  /// No description provided for @playlistDescriptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get playlistDescriptionLabel;

  /// No description provided for @playlistDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Add a description (optional)'**
  String get playlistDescriptionHint;

  /// No description provided for @playlistNameEmpty.
  ///
  /// In en, this message translates to:
  /// **'Name can\'t be empty'**
  String get playlistNameEmpty;

  /// No description provided for @playlistNameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Too long'**
  String get playlistNameTooLong;

  /// No description provided for @playlistDescriptionTooLong.
  ///
  /// In en, this message translates to:
  /// **'Too long'**
  String get playlistDescriptionTooLong;

  /// No description provided for @playlistCoverChoose.
  ///
  /// In en, this message translates to:
  /// **'Change cover…'**
  String get playlistCoverChoose;

  /// No description provided for @playlistCoverAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic cover'**
  String get playlistCoverAuto;

  /// No description provided for @playlistCoverUsingAuto.
  ///
  /// In en, this message translates to:
  /// **'Using the automatic cover'**
  String get playlistCoverUsingAuto;

  /// No description provided for @playlistCoverAutoHint.
  ///
  /// In en, this message translates to:
  /// **'The automatic cover combines the covers of the first 4 albums in the playlist.'**
  String get playlistCoverAutoHint;

  /// No description provided for @playlistDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete “{name}”?'**
  String playlistDeleteTitle(String name);

  /// No description provided for @playlistDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'The playlist has {count, plural, =1{1 song} other{{count} songs}}. The songs stay in your library.'**
  String playlistDeleteBody(int count);

  /// No description provided for @playlistDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get playlistDeleteConfirm;

  /// No description provided for @playlistClearFavoritesTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove all from Favorites?'**
  String get playlistClearFavoritesTitle;

  /// No description provided for @playlistClearFavoritesBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song leaves} other{{count} songs leave}} Favorites. The songs stay in your library.'**
  String playlistClearFavoritesBody(int count);

  /// No description provided for @playlistClearFavoritesConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove all'**
  String get playlistClearFavoritesConfirm;

  /// No description provided for @playlistCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get playlistCancel;

  /// No description provided for @playlistSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get playlistSave;

  /// No description provided for @playlistClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get playlistClose;

  /// No description provided for @playlistConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get playlistConfirm;

  /// No description provided for @playlistPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get playlistPickerTitle;

  /// No description provided for @playlistPickerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, =1{1 song} other{{songs} songs}} · {source}'**
  String playlistPickerSubtitle(int songs, String source);

  /// No description provided for @playlistPickerFrom.
  ///
  /// In en, this message translates to:
  /// **'from {name}'**
  String playlistPickerFrom(String name);

  /// No description provided for @playlistPickerSelectedSongs.
  ///
  /// In en, this message translates to:
  /// **'{count} selected songs'**
  String playlistPickerSelectedSongs(int count);

  /// No description provided for @playlistPickerFavoritesHint.
  ///
  /// In en, this message translates to:
  /// **'Songs already there are skipped.'**
  String get playlistPickerFavoritesHint;

  /// No description provided for @playlistPickerNew.
  ///
  /// In en, this message translates to:
  /// **'New playlist…'**
  String get playlistPickerNew;

  /// No description provided for @playlistPickerNewConfirm.
  ///
  /// In en, this message translates to:
  /// **'Add to list'**
  String get playlistPickerNewConfirm;

  /// No description provided for @playlistPickerNewBadge.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get playlistPickerNewBadge;

  /// No description provided for @playlistPickerNewHint.
  ///
  /// In en, this message translates to:
  /// **'Created when you press Add'**
  String get playlistPickerNewHint;

  /// No description provided for @playlistPickerEmpty.
  ///
  /// In en, this message translates to:
  /// **'No playlists yet. Press “{button}” above to create one.'**
  String playlistPickerEmpty(String button);

  /// No description provided for @playlistPickerHasThis.
  ///
  /// In en, this message translates to:
  /// **'has this song'**
  String get playlistPickerHasThis;

  /// No description provided for @playlistPickerHasSome.
  ///
  /// In en, this message translates to:
  /// **'has {have} / {total}'**
  String playlistPickerHasSome(int have, int total);

  /// No description provided for @playlistPickerNoneSelected.
  ///
  /// In en, this message translates to:
  /// **'Choose one or more playlists'**
  String get playlistPickerNoneSelected;

  /// No description provided for @playlistPickerSelected.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String playlistPickerSelected(int count);

  /// No description provided for @playlistPickerAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get playlistPickerAdd;

  /// No description provided for @playlistAlreadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Already in the playlist'**
  String get playlistAlreadyTitle;

  /// No description provided for @playlistAlreadySkip.
  ///
  /// In en, this message translates to:
  /// **'Only add new songs'**
  String get playlistAlreadySkip;

  /// No description provided for @playlistAlreadySkipHint.
  ///
  /// In en, this message translates to:
  /// **'Songs already there stay as they are'**
  String get playlistAlreadySkipHint;

  /// No description provided for @playlistAlreadyMove.
  ///
  /// In en, this message translates to:
  /// **'Add all, drop the old copies'**
  String get playlistAlreadyMove;

  /// No description provided for @playlistAlreadyMoveHint.
  ///
  /// In en, this message translates to:
  /// **'Songs already there move to the end'**
  String get playlistAlreadyMoveHint;

  /// No description provided for @playlistAlreadyAll.
  ///
  /// In en, this message translates to:
  /// **'Add all'**
  String get playlistAlreadyAll;

  /// No description provided for @playlistAlreadyAllHint.
  ///
  /// In en, this message translates to:
  /// **'Songs already there appear twice'**
  String get playlistAlreadyAllHint;

  /// No description provided for @playlistAlreadyAppliesToAll.
  ///
  /// In en, this message translates to:
  /// **'The choice applies to all of them.'**
  String get playlistAlreadyAppliesToAll;

  /// No description provided for @playlistAddedSummary.
  ///
  /// In en, this message translates to:
  /// **'Added {songs, plural, =1{1 song} other{{songs} songs}} to {playlists, plural, =1{1 playlist} other{{playlists} playlists}}{newPlaylists, plural, =0{} other{ ({newPlaylists} new)}}{skipped, plural, =0{} other{, skipped {skipped}}}'**
  String playlistAddedSummary(
    int songs,
    int playlists,
    int newPlaylists,
    int skipped,
  );

  /// No description provided for @playlistAddedGone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 playlist was} other{{count} playlists were}} deleted meanwhile'**
  String playlistAddedGone(int count);

  /// No description provided for @playlistAddFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add to the playlist'**
  String get playlistAddFailed;

  /// No description provided for @playlistM3uFileTypes.
  ///
  /// In en, this message translates to:
  /// **'Playlist files'**
  String get playlistM3uFileTypes;

  /// No description provided for @playlistM3uImported.
  ///
  /// In en, this message translates to:
  /// **'Imported {count, plural, =1{1 song} other{{count} songs}} into {name}'**
  String playlistM3uImported(int count, String name);

  /// No description provided for @playlistM3uReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Playlist imported'**
  String get playlistM3uReportTitle;

  /// No description provided for @playlistM3uReportSummary.
  ///
  /// In en, this message translates to:
  /// **'Added {added} / {total} lines of {file} to “{name}”.'**
  String playlistM3uReportSummary(
    int added,
    int total,
    String file,
    String name,
  );

  /// No description provided for @playlistM3uReportNotInLibrary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song is not in your library yet: it appears after the next library scan.} other{{count} songs are not in your library yet: they appear after the next library scan.}}'**
  String playlistM3uReportNotInLibrary(int count);

  /// No description provided for @playlistM3uReportUnresolved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line is} other{{count} lines are}} not music files on this device or are outside your music folders (add that folder in Settings › Library):'**
  String playlistM3uReportUnresolved(int count);

  /// No description provided for @playlistM3uReportSkipped.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line is a file} other{{count} lines are files}} the library skips when scanning (in a hidden folder, or shorter than 30 seconds while “Skip short songs” is on in Settings › Library):'**
  String playlistM3uReportSkipped(int count);

  /// No description provided for @playlistM3uReportNoBase.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line uses} other{{count} lines use}} relative paths, but the playlist file is not in internal storage, so their starting folder is unknown. Copy the playlist file next to the music folder and import it again:'**
  String playlistM3uReportNoBase(int count);

  /// No description provided for @playlistM3uAllOutside.
  ///
  /// In en, this message translates to:
  /// **'The songs of this playlist are outside your music folders. Add that folder in Settings › Library, then import again. Nothing was imported.'**
  String get playlistM3uAllOutside;

  /// No description provided for @playlistM3uReportLine.
  ///
  /// In en, this message translates to:
  /// **'Line {line}: {text}'**
  String playlistM3uReportLine(int line, String text);

  /// No description provided for @playlistM3uReportMore.
  ///
  /// In en, this message translates to:
  /// **'and {count, plural, =1{1 more line} other{{count} more lines}}'**
  String playlistM3uReportMore(int count);

  /// No description provided for @playlistM3uOpenPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Open playlist'**
  String get playlistM3uOpenPlaylist;

  /// No description provided for @playlistM3uNothingFound.
  ///
  /// In en, this message translates to:
  /// **'No song of this playlist was found on this device. Nothing was imported.'**
  String get playlistM3uNothingFound;

  /// No description provided for @playlistM3uTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The file is too large to be a playlist.'**
  String get playlistM3uTooLarge;

  /// No description provided for @playlistM3uReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the file.'**
  String get playlistM3uReadFailed;

  /// No description provided for @playlistM3uExported.
  ///
  /// In en, this message translates to:
  /// **'Saved {count, plural, =1{1 song} other{{count} songs}} to {file}'**
  String playlistM3uExported(int count, String file);

  /// No description provided for @playlistM3uReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace {file}?'**
  String playlistM3uReplaceTitle(String file);

  /// No description provided for @playlistM3uExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the file.'**
  String get playlistM3uExportFailed;

  /// No description provided for @playlistDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard selection?'**
  String get playlistDiscardTitle;

  /// No description provided for @playlistDiscardKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep choosing'**
  String get playlistDiscardKeep;

  /// No description provided for @playlistDiscardConfirm.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get playlistDiscardConfirm;

  /// No description provided for @plScreensFavoritesLine.
  ///
  /// In en, this message translates to:
  /// **'Songs you tapped'**
  String get plScreensFavoritesLine;

  /// No description provided for @plScreensFavoritesLineSemantics.
  ///
  /// In en, this message translates to:
  /// **'Songs you liked'**
  String get plScreensFavoritesLineSemantics;

  /// No description provided for @plScreensDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted “{name}”'**
  String plScreensDeleted(String name);

  /// No description provided for @plScreensDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete the playlist'**
  String get plScreensDeleteFailed;

  /// No description provided for @plScreensCharCount.
  ///
  /// In en, this message translates to:
  /// **'{count} / {max}'**
  String plScreensCharCount(int count, int max);

  /// No description provided for @plScreensCoverFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t change the cover'**
  String get plScreensCoverFailed;

  /// No description provided for @plScreensDuplicateCopyCover.
  ///
  /// In en, this message translates to:
  /// **'Copy the custom cover too'**
  String get plScreensDuplicateCopyCover;

  /// No description provided for @plScreensDuplicateConfirm.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get plScreensDuplicateConfirm;

  /// No description provided for @plScreensPlay.
  ///
  /// In en, this message translates to:
  /// **'Play playlist'**
  String get plScreensPlay;

  /// No description provided for @plScreensEditList.
  ///
  /// In en, this message translates to:
  /// **'Edit list'**
  String get plScreensEditList;

  /// No description provided for @plScreensEditDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get plScreensEditDone;

  /// No description provided for @plScreensEditBarLead.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} · Playlist order'**
  String plScreensEditBarLead(int count);

  /// No description provided for @plScreensUnitPlaylists.
  ///
  /// In en, this message translates to:
  /// **'playlists'**
  String get plScreensUnitPlaylists;

  /// Toast suffix: old copies of songs removed when they were moved to the end of a playlist.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{, dropped 1 old copy} other{, dropped {count} old copies}}'**
  String plAddMovedSuffix(int count);

  /// Toast suffix for one target: songs skipped because the playlist already had them.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{, skipped 1} other{, skipped {count}}}'**
  String plAddSkippedSuffix(int count);

  /// Question body: songs the one ticked playlist already holds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song is} other{{count} songs are}} already in “{name}”.'**
  String plAddAlreadyInOne(int count, String name);

  /// Question body: several ticked playlists already hold some songs.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Some songs are already in 1 playlist.} other{Some songs are already in {count} playlists.}}'**
  String plAddAlreadyInMany(int count);

  /// Default name of a new playlist when the plain default is taken; the number starts at 2.
  ///
  /// In en, this message translates to:
  /// **'New playlist {count}'**
  String plAddDefaultNameNumbered(int count);

  /// Toast: songs added to one playlist.
  ///
  /// In en, this message translates to:
  /// **'Added {count, plural, =1{1 song} other{{count} songs}} to “{name}”'**
  String plAddAddedToOne(int count, String name);

  /// Toast: songs added to one playlist, with at least one online song also added to the library.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Added to “{name}” and library} other{Added {count} songs to “{name}” and library}}'**
  String plAddAddedToOneWithLibrary(int count, String name);

  /// Toast: nothing was added because the one playlist held every song.
  ///
  /// In en, this message translates to:
  /// **'Every song is already in “{name}”'**
  String plAddNothingNewOne(String name);

  /// Toast: nothing was added because every playlist held every song.
  ///
  /// In en, this message translates to:
  /// **'Every song is already in the {count} playlists'**
  String plAddNothingNewMany(int count);

  /// Source label in the picker header when the songs are the play queue.
  ///
  /// In en, this message translates to:
  /// **'from the queue'**
  String get plAddSourceQueue;

  /// Toast suffix: songs left out because they were removed from the library.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{, 1 song no longer in the library} other{, {count} songs no longer in the library}}'**
  String plAddDroppedSuffix(int count);

  /// Toast: every song was removed from the library before adding.
  ///
  /// In en, this message translates to:
  /// **'These songs are no longer in your library'**
  String get plAddSongsGone;

  /// Toast: reading playlists took too long.
  ///
  /// In en, this message translates to:
  /// **'This is taking too long. Try again.'**
  String get plAddTimedOut;

  /// Toast: the write did not answer in time.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t confirm the songs were added. Check the playlist.'**
  String get plAddNotConfirmed;

  /// Title of the card shown on the playlists page while an M3U file is imported.
  ///
  /// In en, this message translates to:
  /// **'Importing {file}'**
  String m3uImportProgressTitle(String file);

  /// Subtitle of the M3U import card: lines read so far out of all lines.
  ///
  /// In en, this message translates to:
  /// **'{done} / {total} lines'**
  String m3uImportProgressLines(int done, int total);

  /// Toast: an M3U import failed for an unexpected reason. Nothing was created.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t import the file.'**
  String get m3uImportFailed;

  /// Note at the end of the M3U import report when the file was cut.
  ///
  /// In en, this message translates to:
  /// **'The file has more lines than the limit, so only the first {max} were read.'**
  String m3uReportTruncated(int max);

  /// Export toast when some songs were left out of the M3U file.
  ///
  /// In en, this message translates to:
  /// **'Saved {count, plural, =1{1 song} other{{count} songs}} to {file}, {skipped, plural, =1{1 skipped (no file on this device)} other{{skipped} skipped (no file on this device)}}'**
  String m3uExportedSkipped(int count, String file, int skipped);

  /// Toast: a relative-path export was refused because the chosen location has no known folder.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t write relative paths: the folder of this file is unknown. Save it in internal storage, or export with absolute paths.'**
  String get m3uExportFolderUnknown;

  /// Confirm button when the chosen M3U file already exists.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get m3uExportReplace;

  /// M3U import report (Android): lines naming files that exist but are not in MediaStore, so no placeholder was created.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line is a file that is on this device but not in Android\'s media index, so the library cannot see it} other{{count} lines are files that are on this device but not in Android\'s media index, so the library cannot see them}}. Go to Settings › Library › Music folders › Add folder, tap “Can\'t see your folder? Rescan”, then import again:'**
  String m3uReportNotIndexed(int count);

  /// Toast: an M3U import created nothing because every usable line is a file Android has not indexed.
  ///
  /// In en, this message translates to:
  /// **'Android\'s media index does not list the music files of this playlist yet, so the library cannot see them. Go to Settings › Library › Music folders › Add folder, tap “Can\'t see your folder? Rescan”, then import again. Nothing was imported.'**
  String get m3uImportNotIndexed;

  /// Title of the cover dialog (album, artist, playlist).
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get coverDialogTitle;

  /// Tooltip of the cover button in an album menu header.
  ///
  /// In en, this message translates to:
  /// **'Edit album cover'**
  String get coverEditAlbumTooltip;

  /// Tooltip of the cover button in an artist menu header.
  ///
  /// In en, this message translates to:
  /// **'Set artist image'**
  String get coverEditArtistTooltip;

  /// Row that picks the automatic cover.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get coverAutoTitle;

  /// Subtitle of the automatic cover row (album).
  ///
  /// In en, this message translates to:
  /// **'Cover in the music file'**
  String get coverAutoSubtitleAlbum;

  /// Subtitle of the automatic cover row (artist).
  ///
  /// In en, this message translates to:
  /// **'First album cover'**
  String get coverAutoSubtitleArtist;

  /// Subtitle of the automatic cover row (playlist).
  ///
  /// In en, this message translates to:
  /// **'Made from the first 4 album covers'**
  String get coverAutoSubtitlePlaylist;

  /// Row of the custom cover the item has now.
  ///
  /// In en, this message translates to:
  /// **'Current image'**
  String get coverCurrentTitle;

  /// Subtitle of the current custom cover row.
  ///
  /// In en, this message translates to:
  /// **'Chosen earlier'**
  String get coverCurrentSubtitle;

  /// Group title of the album suggestions for an artist.
  ///
  /// In en, this message translates to:
  /// **'Covers of the artist\'s albums'**
  String get coverGroupArtistAlbums;

  /// Group title of the album suggestions for a playlist.
  ///
  /// In en, this message translates to:
  /// **'Album covers in the playlist'**
  String get coverGroupPlaylistAlbums;

  /// Row that shows the remaining album suggestions.
  ///
  /// In en, this message translates to:
  /// **'Show {count} more albums'**
  String coverMoreAlbums(int count);

  /// Subtitle of an album suggestion without a year.
  ///
  /// In en, this message translates to:
  /// **'Album cover'**
  String get coverAlbumSubtitle;

  /// Subtitle of an album suggestion.
  ///
  /// In en, this message translates to:
  /// **'Album cover · {year}'**
  String coverAlbumSubtitleYear(int year);

  /// Action button that opens the image chooser.
  ///
  /// In en, this message translates to:
  /// **'Choose image from device…'**
  String get coverPick;

  /// Subtitle of the picked-image row while its preview is prepared.
  ///
  /// In en, this message translates to:
  /// **'Reading image…'**
  String get coverPickedReading;

  /// Subtitle of the picked-image row; size of the upright original.
  ///
  /// In en, this message translates to:
  /// **'From device · {width} × {height}'**
  String coverPickedSubtitle(int width, int height);

  /// Title of the picked-image row when the picker gave no real file name.
  ///
  /// In en, this message translates to:
  /// **'Image from device'**
  String get coverPickedGeneratedName;

  /// Hint under the preview of a non-square picked image.
  ///
  /// In en, this message translates to:
  /// **'Drag the image to choose the visible part (the image is cropped square)'**
  String get coverPanHint;

  /// Warning card for a picked image with a short side under 500 px.
  ///
  /// In en, this message translates to:
  /// **'Small image ({width} × {height} px): it may look blurry in Now Playing and on the detail page. You can still save it.'**
  String coverSmallImage(int width, int height);

  /// Hint under the preview: automatic chosen while a custom cover exists (album).
  ///
  /// In en, this message translates to:
  /// **'Save: drops your image and uses the cover in the music file again'**
  String get coverHintResetAlbum;

  /// Hint under the preview: automatic chosen while a custom cover exists (artist).
  ///
  /// In en, this message translates to:
  /// **'Save: drops your image and uses the automatic image again'**
  String get coverHintResetArtist;

  /// Hint under the preview: automatic chosen while a custom cover exists (playlist).
  ///
  /// In en, this message translates to:
  /// **'Save: drops your image and uses the automatic cover again'**
  String get coverHintResetPlaylist;

  /// Hint under the preview when an image is chosen.
  ///
  /// In en, this message translates to:
  /// **'The image is copied into Hilody\'s data; the original file and tags are unchanged'**
  String get coverHintCopied;

  /// Footer scope of the album cover dialog.
  ///
  /// In en, this message translates to:
  /// **'Applies to the album everywhere'**
  String get coverScopeAlbum;

  /// Footer scope of the artist cover dialog.
  ///
  /// In en, this message translates to:
  /// **'The artist\'s image everywhere'**
  String get coverScopeArtist;

  /// Footer scope of the playlist cover dialog.
  ///
  /// In en, this message translates to:
  /// **'This playlist only'**
  String get coverScopePlaylist;

  /// Footer scope when the dialog is opened from the playlist edit form.
  ///
  /// In en, this message translates to:
  /// **'Saved with the other changes when you tap Save in Edit playlist'**
  String get coverScopeForm;

  /// Cancel button of the cover dialog.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get coverCancel;

  /// Save button of the cover dialog.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get coverSave;

  /// Confirm button of the cover dialog opened from the playlist edit form.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get coverChoose;

  /// Overlay on the preview while a file is dragged over it (desktop).
  ///
  /// In en, this message translates to:
  /// **'Drop the image here'**
  String get coverDropHere;

  /// Snack bar after a custom cover was saved.
  ///
  /// In en, this message translates to:
  /// **'Cover changed'**
  String get coverChanged;

  /// Snack bar after the custom cover was removed.
  ///
  /// In en, this message translates to:
  /// **'Automatic cover restored'**
  String get coverResetDone;

  /// Action of the cover snack bar.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get coverUndo;

  /// Snack bar when undoing a cover change failed or is no longer possible.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t undo'**
  String get coverUndoFailed;

  /// Error: the image is undecodable or an unsupported format.
  ///
  /// In en, this message translates to:
  /// **'This image can\'t be used (only JPEG, PNG and WebP are supported)'**
  String get coverErrorFormat;

  /// Error: read/write problem, timeout or any other failure.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the image file. Try again later.'**
  String get coverErrorRead;

  /// Filter label of the Linux file dialog.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get coverLinuxDialogLabel;

  /// Song info edit screen: Title
  ///
  /// In en, this message translates to:
  /// **'Edit song info'**
  String get tagEditTitle;

  /// Song info edit screen: TitleAlbum
  ///
  /// In en, this message translates to:
  /// **'Edit album info'**
  String get tagEditTitleAlbum;

  /// Song info edit screen: TitleMany
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Edit 1 song} other{Edit {count} songs}}'**
  String tagEditTitleMany(int count);

  /// Song info edit screen: SubtitleMany
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 song selected} other{{count} songs selected}}'**
  String tagEditSubtitleMany(int count);

  /// Song info edit screen: SubtitleAlbum
  ///
  /// In en, this message translates to:
  /// **'{album} · {count, plural, one{1 song} other{{count} songs}}'**
  String tagEditSubtitleAlbum(Object album, int count);

  /// Song info edit screen: Songs
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 song} other{{count} songs}}'**
  String tagEditSongs(int count);

  /// Song info edit screen: Save
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get tagEditSave;

  /// Song info edit screen: Saving
  ///
  /// In en, this message translates to:
  /// **'Saving'**
  String get tagEditSaving;

  /// Song info edit screen: SavingStatus
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get tagEditSavingStatus;

  /// Song info edit screen: SaveShortcut
  ///
  /// In en, this message translates to:
  /// **'Save (Ctrl+S)'**
  String get tagEditSaveShortcut;

  /// Song info edit screen: Cancel
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get tagEditCancel;

  /// Song info edit screen: Back
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get tagEditBack;

  /// Song info edit screen: Nothing
  ///
  /// In en, this message translates to:
  /// **'No song left to edit.'**
  String get tagEditNothing;

  /// Song info edit screen: LoadFailed
  ///
  /// In en, this message translates to:
  /// **'Could not open the editor.'**
  String get tagEditLoadFailed;

  /// Song info edit screen: Skipped
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Skipped 1 song} other{Skipped {count} songs}}: {reasons}'**
  String tagEditSkipped(int count, Object reasons);

  /// Song info edit screen: SkipMissing
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 song with a missing file} other{{count} songs with a missing file}}'**
  String tagEditSkipMissing(int count);

  /// Song info edit screen: SkipOutside
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 song not in the Library} other{{count} songs not in the Library}}'**
  String tagEditSkipOutside(int count);

  /// Song info edit screen: SkipGone
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 song no longer in the library} other{{count} songs no longer in the library}}'**
  String tagEditSkipGone(int count);

  /// Song info edit screen: SkipUnreadable
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 song with unreadable edits} other{{count} songs with unreadable edits}}'**
  String tagEditSkipUnreadable(int count);

  /// Song info edit screen: GroupSong
  ///
  /// In en, this message translates to:
  /// **'Song'**
  String get tagEditGroupSong;

  /// Song info edit screen: GroupAlbum
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get tagEditGroupAlbum;

  /// Song info edit screen: GroupClass
  ///
  /// In en, this message translates to:
  /// **'Classification'**
  String get tagEditGroupClass;

  /// Song info edit screen: GroupFile
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get tagEditGroupFile;

  /// Song info edit screen: GroupSource
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get tagEditGroupSource;

  /// Song info edit screen: GroupSongs
  ///
  /// In en, this message translates to:
  /// **'Songs ({count})'**
  String tagEditGroupSongs(Object count);

  /// Song info edit screen: FieldTitle
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get tagEditFieldTitle;

  /// Song info edit screen: FieldArtist
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get tagEditFieldArtist;

  /// Song info edit screen: FieldComposer
  ///
  /// In en, this message translates to:
  /// **'Composer'**
  String get tagEditFieldComposer;

  /// Song info edit screen: FieldAlbum
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get tagEditFieldAlbum;

  /// Song info edit screen: FieldAlbumArtist
  ///
  /// In en, this message translates to:
  /// **'Album artist'**
  String get tagEditFieldAlbumArtist;

  /// Song info edit screen: FieldYear
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get tagEditFieldYear;

  /// Song info edit screen: FieldTrack
  ///
  /// In en, this message translates to:
  /// **'Track'**
  String get tagEditFieldTrack;

  /// Song info edit screen: FieldDisc
  ///
  /// In en, this message translates to:
  /// **'Disc'**
  String get tagEditFieldDisc;

  /// Song info edit screen: FieldTrackTotal
  ///
  /// In en, this message translates to:
  /// **'Total tracks'**
  String get tagEditFieldTrackTotal;

  /// Song info edit screen: FieldDiscTotal
  ///
  /// In en, this message translates to:
  /// **'Total discs'**
  String get tagEditFieldDiscTotal;

  /// Song info edit screen: Total
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get tagEditTotal;

  /// Song info edit screen: FieldGenre
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get tagEditFieldGenre;

  /// Song info edit screen: FieldLanguage
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get tagEditFieldLanguage;

  /// Song info edit screen: FieldComment
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get tagEditFieldComment;

  /// Song info edit screen: FieldDescription
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get tagEditFieldDescription;

  /// Song info edit screen: Multiple
  ///
  /// In en, this message translates to:
  /// **'Multiple values'**
  String get tagEditMultiple;

  /// Song info edit screen: Changed
  ///
  /// In en, this message translates to:
  /// **'(changed)'**
  String get tagEditChanged;

  /// Song info edit screen: UndoSource
  ///
  /// In en, this message translates to:
  /// **'Restore the original value'**
  String get tagEditUndoSource;

  /// Song info edit screen: UndoKeep
  ///
  /// In en, this message translates to:
  /// **'Keep the edited value'**
  String get tagEditUndoKeep;

  /// Song info edit screen: UndoEach
  ///
  /// In en, this message translates to:
  /// **'Keep each song\'s own value'**
  String get tagEditUndoEach;

  /// Song info edit screen: Undo
  ///
  /// In en, this message translates to:
  /// **'Restore the previous value'**
  String get tagEditUndo;

  /// Song info edit screen: WriteTo
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Writes to 1 song} other{Writes to {count} songs}}'**
  String tagEditWriteTo(int count);

  /// Song info edit screen: ClearIn
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Clears it in 1 song} other{Clears it in {count} songs}}'**
  String tagEditClearIn(int count);

  /// Song info edit screen: KeepEach
  ///
  /// In en, this message translates to:
  /// **'Each song keeps its own value'**
  String get tagEditKeepEach;

  /// Song info edit screen: TitleHint
  ///
  /// In en, this message translates to:
  /// **'Leave empty: Hilody shows the file name'**
  String get tagEditTitleHint;

  /// Song info edit screen: AlbumArtistHint
  ///
  /// In en, this message translates to:
  /// **'Leave empty: the album goes under the song\'s artist'**
  String get tagEditAlbumArtistHint;

  /// Song info edit screen: OriginFile
  ///
  /// In en, this message translates to:
  /// **'In the file: {value}'**
  String tagEditOriginFile(Object value);

  /// Song info edit screen: OriginCloud
  ///
  /// In en, this message translates to:
  /// **'On {source}: {value}'**
  String tagEditOriginCloud(Object source, Object value);

  /// Song info edit screen: OriginPlugin
  ///
  /// In en, this message translates to:
  /// **'From {source}: {value}'**
  String tagEditOriginPlugin(Object source, Object value);

  /// Song info edit screen: OriginMixed
  ///
  /// In en, this message translates to:
  /// **'Original: {value}'**
  String tagEditOriginMixed(Object value);

  /// Song info edit screen: OriginMany
  ///
  /// In en, this message translates to:
  /// **'multiple values'**
  String get tagEditOriginMany;

  /// Song info edit screen: OriginEmpty
  ///
  /// In en, this message translates to:
  /// **'(empty)'**
  String get tagEditOriginEmpty;

  /// Song info edit screen: ErrorDate
  ///
  /// In en, this message translates to:
  /// **'Enter a year (2017) or a date (2017-05-12)'**
  String get tagEditErrorDate;

  /// Song info edit screen: ErrorNumber
  ///
  /// In en, this message translates to:
  /// **'Numbers from 1 to 999 only'**
  String get tagEditErrorNumber;

  /// Song info edit screen: ErrorOverTrack
  ///
  /// In en, this message translates to:
  /// **'Track number is above the total ({total})'**
  String tagEditErrorOverTrack(Object total);

  /// Song info edit screen: ErrorOverDisc
  ///
  /// In en, this message translates to:
  /// **'Disc number is above the total ({total})'**
  String tagEditErrorOverDisc(Object total);

  /// Song info edit screen: ErrorTooLong
  ///
  /// In en, this message translates to:
  /// **'The description is too long'**
  String get tagEditErrorTooLong;

  /// Song info edit screen: SplitArtists
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Shows as 1 artist} other{Shows as {count} artists}}'**
  String tagEditSplitArtists(int count);

  /// Song info edit screen: SplitAlbumArtists
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Shows as 1 album artist} other{Shows as {count} album artists}}'**
  String tagEditSplitAlbumArtists(int count);

  /// Song info edit screen: SplitComposers
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Shows as 1 composer} other{Shows as {count} composers}}'**
  String tagEditSplitComposers(int count);

  /// Song info edit screen: SplitGenres
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Shows as 1 genre} other{Shows as {count} genres}}'**
  String tagEditSplitGenres(int count);

  /// Song info edit screen: Separators
  ///
  /// In en, this message translates to:
  /// **'Separators'**
  String get tagEditSeparators;

  /// Song info edit screen: SplitNote
  ///
  /// In en, this message translates to:
  /// **'{marks, select, comma{“,” does not split names. Add separators in Settings if needed.} amp{“&” does not split names (group names like “Simon & Garfunkel” stay whole). Add separators in Settings if needed.} other{“,” and “&” do not split names (group names like “Simon & Garfunkel” stay whole). Add separators in Settings if needed.}}'**
  String tagEditSplitNote(String marks);

  /// Song info edit screen: InLibraryArtist
  ///
  /// In en, this message translates to:
  /// **'Artists in the library'**
  String get tagEditInLibraryArtist;

  /// Song info edit screen: InLibraryAlbumArtist
  ///
  /// In en, this message translates to:
  /// **'Album artists in the library'**
  String get tagEditInLibraryAlbumArtist;

  /// Song info edit screen: InLibraryComposer
  ///
  /// In en, this message translates to:
  /// **'Composers in the library'**
  String get tagEditInLibraryComposer;

  /// Song info edit screen: InLibraryAlbum
  ///
  /// In en, this message translates to:
  /// **'Albums in the library'**
  String get tagEditInLibraryAlbum;

  /// Song info edit screen: InLibraryGenre
  ///
  /// In en, this message translates to:
  /// **'Genres in the library'**
  String get tagEditInLibraryGenre;

  /// Song info edit screen: TopArtist
  ///
  /// In en, this message translates to:
  /// **'Artists with the most songs'**
  String get tagEditTopArtist;

  /// Song info edit screen: TopAlbumArtist
  ///
  /// In en, this message translates to:
  /// **'Album artists with the most songs'**
  String get tagEditTopAlbumArtist;

  /// Song info edit screen: TopComposer
  ///
  /// In en, this message translates to:
  /// **'Composers with the most songs'**
  String get tagEditTopComposer;

  /// Song info edit screen: TopAlbum
  ///
  /// In en, this message translates to:
  /// **'Albums with the most songs'**
  String get tagEditTopAlbum;

  /// Song info edit screen: TopGenre
  ///
  /// In en, this message translates to:
  /// **'Genres with the most songs'**
  String get tagEditTopGenre;

  /// Song info edit screen: LangUnset
  ///
  /// In en, this message translates to:
  /// **'Not set'**
  String get tagEditLangUnset;

  /// Song info edit screen: LangGuess
  ///
  /// In en, this message translates to:
  /// **'Hilody guesses: {language}'**
  String tagEditLangGuess(Object language);

  /// Song info edit screen: LangUnsetSub
  ///
  /// In en, this message translates to:
  /// **'Hilody detects it from the title and lyrics'**
  String get tagEditLangUnsetSub;

  /// Song info edit screen: LangUnsetGuessSub
  ///
  /// In en, this message translates to:
  /// **'Hilody detects it (now guessing: {language})'**
  String tagEditLangUnsetGuessSub(Object language);

  /// Song info edit screen: LangNone
  ///
  /// In en, this message translates to:
  /// **'Instrumental'**
  String get tagEditLangNone;

  /// Song info edit screen: LangNoneSub
  ///
  /// In en, this message translates to:
  /// **'zxx · instrumental, no more guessing'**
  String get tagEditLangNoneSub;

  /// Song info edit screen: LangKeep
  ///
  /// In en, this message translates to:
  /// **'Keep each song\'s own language'**
  String get tagEditLangKeep;

  /// Song info edit screen: NoteMany
  ///
  /// In en, this message translates to:
  /// **'Saved in Hilody for {count} songs. “Multiple values” fields keep each song\'s own value; only the fields you edit are saved.'**
  String tagEditNoteMany(Object count);

  /// Song info edit screen: NoteAlbum
  ///
  /// In en, this message translates to:
  /// **'Saved in Hilody for all {count} songs of the album. “Multiple values” fields keep each song\'s own value; only the fields you edit are saved.'**
  String tagEditNoteAlbum(Object count);

  /// Song info edit screen: NoteUnread
  ///
  /// In en, this message translates to:
  /// **'Waiting to read the info from {source}'**
  String tagEditNoteUnread(Object source);

  /// Song info edit screen: NoteUnreadBody
  ///
  /// In en, this message translates to:
  /// **'The title comes from the file name. You can still edit; your fields stay when Hilody has read it.'**
  String get tagEditNoteUnreadBody;

  /// Song info edit screen: NoCover
  ///
  /// In en, this message translates to:
  /// **'No cover yet'**
  String get tagEditNoCover;

  /// Song info edit screen: FootFiles
  ///
  /// In en, this message translates to:
  /// **'Saved in Hilody. Music files are not changed.'**
  String get tagEditFootFiles;

  /// Song info edit screen: FootPlugin
  ///
  /// In en, this message translates to:
  /// **'Saved in Hilody. The song on {source} is not changed.'**
  String tagEditFootPlugin(Object source);

  /// Song info edit screen: StatusClean
  ///
  /// In en, this message translates to:
  /// **'No changes yet'**
  String get tagEditStatusClean;

  /// Song info edit screen: StatusDirty
  ///
  /// In en, this message translates to:
  /// **'{count} changed · saved in Hilody · Ctrl+S'**
  String tagEditStatusDirty(Object count);

  /// Song info edit screen: StatusDirtyMany
  ///
  /// In en, this message translates to:
  /// **'{count} changed · saved for {songs} songs · Ctrl+S'**
  String tagEditStatusDirtyMany(Object count, Object songs);

  /// Song info edit screen: StatusErrors
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Fix 1 field with errors first} other{Fix {count} fields with errors first}}'**
  String tagEditStatusErrors(int count);

  /// Song info edit screen: DiscardTitle
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get tagEditDiscardTitle;

  /// Song info edit screen: DiscardBody
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{You changed 1 field. This change is not saved.} other{You changed {count} fields. These changes are not saved.}}'**
  String tagEditDiscardBody(int count);

  /// Song info edit screen: DiscardKeep
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get tagEditDiscardKeep;

  /// Song info edit screen: DiscardConfirm
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get tagEditDiscardConfirm;

  /// Song info edit screen: FailedTitle
  ///
  /// In en, this message translates to:
  /// **'Could not save'**
  String get tagEditFailedTitle;

  /// Song info edit screen: FailedBody
  ///
  /// In en, this message translates to:
  /// **'Hilody hit an error while saving, so nothing changed. Your edits are still here.'**
  String get tagEditFailedBody;

  /// Song info edit screen: FailedBodyMany
  ///
  /// In en, this message translates to:
  /// **'Hilody hit an error while saving, so none of the {count} songs changed. Your edits are still here.'**
  String tagEditFailedBodyMany(Object count);

  /// Song info edit screen: Close
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get tagEditClose;

  /// Song info edit screen: Retry
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tagEditRetry;

  /// Song info edit screen: Saved
  ///
  /// In en, this message translates to:
  /// **'Song info saved'**
  String get tagEditSaved;

  /// Song info edit screen: SavedMany
  ///
  /// In en, this message translates to:
  /// **'Info of {count} songs saved'**
  String tagEditSavedMany(Object count);

  /// Song info edit screen: Merged
  ///
  /// In en, this message translates to:
  /// **'Saved · The song joined the existing album “{album}” {count, plural, one{(1 song)} other{({count} songs)}}'**
  String tagEditMerged(Object album, int count);

  /// Song info edit screen: MergedMany
  ///
  /// In en, this message translates to:
  /// **'Saved · {songs} songs joined the existing album “{album}” {count, plural, one{(1 song)} other{({count} songs)}}'**
  String tagEditMergedMany(Object songs, Object album, int count);

  /// Song info edit screen: CoverMoved
  ///
  /// In en, this message translates to:
  /// **'{message} · The custom album cover moved to the new name'**
  String tagEditCoverMoved(Object message);

  /// Song info edit screen: CoverKept
  ///
  /// In en, this message translates to:
  /// **'{message} · The album split in 2; the custom cover stays on the old name'**
  String tagEditCoverKept(Object message);

  /// Song info edit screen: SavedNone
  ///
  /// In en, this message translates to:
  /// **'No song was saved'**
  String get tagEditSavedNone;

  /// Song info edit screen: Unchanged
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 song was already like that} other{{count} songs were already like that}}'**
  String tagEditUnchanged(int count);

  /// Song info edit screen: MergedPart
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, one{1 song} other{{songs} songs}} joined the existing album “{album}” {count, plural, one{(1 song)} other{({count} songs)}}'**
  String tagEditMergedPart(int songs, Object album, int count);

  /// Song info edit screen: MergedTotal
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, one{1 song} other{{songs} songs}} joined {albums, plural, one{1 existing album} other{{albums} existing albums}}'**
  String tagEditMergedTotal(int songs, int albums);

  /// Song info edit screen: AlbumPickTitle
  ///
  /// In en, this message translates to:
  /// **'Choose an album'**
  String get tagEditAlbumPickTitle;

  /// Song info edit screen: AlbumPickBody
  ///
  /// In en, this message translates to:
  /// **'The library has {count} albums named “{album}”. Choose the one to join.'**
  String tagEditAlbumPickBody(Object count, Object album);

  /// Song info edit screen: AlbumPickBodyMany
  ///
  /// In en, this message translates to:
  /// **'The library has {count} albums named “{album}”. Choose the one for the {songs} songs.'**
  String tagEditAlbumPickBodyMany(Object count, Object album, Object songs);

  /// Song info edit screen: AlbumOwn
  ///
  /// In en, this message translates to:
  /// **'Another album of the same name'**
  String get tagEditAlbumOwn;

  /// Song info edit screen: AlbumOwnSub
  ///
  /// In en, this message translates to:
  /// **'The song becomes its own album'**
  String get tagEditAlbumOwnSub;

  /// Song info edit screen: AlbumOwnSubMany
  ///
  /// In en, this message translates to:
  /// **'The {count} songs become their own album'**
  String tagEditAlbumOwnSubMany(Object count);

  /// Song info edit screen: RowPlugin
  ///
  /// In en, this message translates to:
  /// **'Plugin'**
  String get tagEditRowPlugin;

  /// Song info edit screen: RowSongCode
  ///
  /// In en, this message translates to:
  /// **'Song ID'**
  String get tagEditRowSongCode;

  /// Song info edit screen: RowSource
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get tagEditRowSource;

  /// Song info edit screen: RowPath
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get tagEditRowPath;

  /// Song info edit screen: RowFormat
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get tagEditRowFormat;

  /// Song info edit screen: RowBitrate
  ///
  /// In en, this message translates to:
  /// **'Bitrate'**
  String get tagEditRowBitrate;

  /// Song info edit screen: RowSampleRate
  ///
  /// In en, this message translates to:
  /// **'Sample rate'**
  String get tagEditRowSampleRate;

  /// Song info edit screen: RowBitDepth
  ///
  /// In en, this message translates to:
  /// **'Bit depth'**
  String get tagEditRowBitDepth;

  /// Song info edit screen: RowSize
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get tagEditRowSize;

  /// Song info edit screen: RowFile
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get tagEditRowFile;

  /// Song info edit screen: Unknown
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get tagEditUnknown;

  /// Song info edit screen: CopyPath
  ///
  /// In en, this message translates to:
  /// **'Copy path'**
  String get tagEditCopyPath;

  /// Song info edit screen: Copied
  ///
  /// In en, this message translates to:
  /// **'Path copied'**
  String get tagEditCopied;

  /// Song lookup: tagEditLookupButton
  ///
  /// In en, this message translates to:
  /// **'Find info'**
  String get tagEditLookupButton;

  /// Song lookup: tagEditLookupTitle
  ///
  /// In en, this message translates to:
  /// **'Find song info'**
  String get tagEditLookupTitle;

  /// Song info lookup: tagLookupRetry
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tagEditLookupRetry;

  /// Song info lookup: tagLookupClose
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get tagEditLookupClose;

  /// Song info lookup: tagLookupNeedTitle
  ///
  /// In en, this message translates to:
  /// **'Enter a title to search.'**
  String get tagEditLookupNeedTitle;

  /// Song info lookup: tagLookupOther
  ///
  /// In en, this message translates to:
  /// **'Other results'**
  String get tagEditLookupOther;

  /// Song lookup: tagEditLookupNone
  ///
  /// In en, this message translates to:
  /// **'This song was not found. Edit the title or artist and search again.'**
  String get tagEditLookupNone;

  /// Song info lookup: tagLookupRemoved
  ///
  /// In en, this message translates to:
  /// **'The {source} plugin was removed.'**
  String tagEditLookupRemoved(String source);

  /// Song lookup: tagEditLookupSearching
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get tagEditLookupSearching;

  /// Song lookup: tagEditLookupOtherVersion
  ///
  /// In en, this message translates to:
  /// **'May be another version'**
  String get tagEditLookupOtherVersion;

  /// Song lookup: tagEditLookupMore
  ///
  /// In en, this message translates to:
  /// **'More results'**
  String get tagEditLookupMore;

  /// Song lookup: tagEditLookupTrack
  ///
  /// In en, this message translates to:
  /// **'track {number}'**
  String tagEditLookupTrack(String number);

  /// Song lookup: tagEditLookupOffline
  ///
  /// In en, this message translates to:
  /// **'No network connection.'**
  String get tagEditLookupOffline;

  /// Song lookup: tagEditLookupBusyShort
  ///
  /// In en, this message translates to:
  /// **'Busy'**
  String get tagEditLookupBusyShort;

  /// Song lookup: tagEditLookupFailedShort
  ///
  /// In en, this message translates to:
  /// **'Could not search'**
  String get tagEditLookupFailedShort;

  /// Song lookup: tagEditLookupFilled
  ///
  /// In en, this message translates to:
  /// **'Filled in from {source}, not saved yet'**
  String tagEditLookupFilled(String source);

  /// Song lookup: tagEditLookupFilledCleared
  ///
  /// In en, this message translates to:
  /// **'Filled in from {source}, not saved yet, cleared {fields}'**
  String tagEditLookupFilledCleared(String source, String fields);

  /// Song lookup: tagEditLookupSame
  ///
  /// In en, this message translates to:
  /// **'The info is already the same'**
  String get tagEditLookupSame;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// No description provided for @settingsNativeVersions.
  ///
  /// In en, this message translates to:
  /// **'Native libraries'**
  String get settingsNativeVersions;

  /// No description provided for @settingsSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save settings. Changes last until the app closes.'**
  String get settingsSaveFailed;

  /// No description provided for @settingsRootAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsRootAppearance;

  /// No description provided for @settingsRootAppearanceDesc.
  ///
  /// In en, this message translates to:
  /// **'Theme, language, colors, text, seek bar, lyrics style, tabs'**
  String get settingsRootAppearanceDesc;

  /// No description provided for @settingsRootLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get settingsRootLibrary;

  /// No description provided for @settingsRootLibraryDesc.
  ///
  /// In en, this message translates to:
  /// **'Music folders, scan, artist split'**
  String get settingsRootLibraryDesc;

  /// No description provided for @settingsRootLibraryMissingPermission.
  ///
  /// In en, this message translates to:
  /// **' · music permission missing'**
  String get settingsRootLibraryMissingPermission;

  /// No description provided for @settingsRootPlayback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get settingsRootPlayback;

  /// No description provided for @settingsRootPlaybackDesc.
  ///
  /// In en, this message translates to:
  /// **'Gapless, sound, ReplayGain, listening history'**
  String get settingsRootPlaybackDesc;

  /// No description provided for @settingsRootLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get settingsRootLyrics;

  /// No description provided for @settingsRootLyricsDesc.
  ///
  /// In en, this message translates to:
  /// **'Transliteration, search and save, sources, translation'**
  String get settingsRootLyricsDesc;

  /// No description provided for @settingsRootPlugins.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get settingsRootPlugins;

  /// No description provided for @settingsRootPluginsDesc.
  ///
  /// In en, this message translates to:
  /// **'Installed plugins, plugin store, updates'**
  String get settingsRootPluginsDesc;

  /// No description provided for @settingsRootAi.
  ///
  /// In en, this message translates to:
  /// **'AI chat'**
  String get settingsRootAi;

  /// No description provided for @settingsRootAiDesc.
  ///
  /// In en, this message translates to:
  /// **'AI services, permissions, tools, skills, prompts, history'**
  String get settingsRootAiDesc;

  /// No description provided for @settingsRootIntegrations.
  ///
  /// In en, this message translates to:
  /// **'Integrations'**
  String get settingsRootIntegrations;

  /// No description provided for @settingsRootIntegrationsDescDesktop.
  ///
  /// In en, this message translates to:
  /// **'MCP server, web server on the local network'**
  String get settingsRootIntegrationsDescDesktop;

  /// No description provided for @settingsRootIntegrationsDescMobile.
  ///
  /// In en, this message translates to:
  /// **'Web server on the local network'**
  String get settingsRootIntegrationsDescMobile;

  /// No description provided for @settingsRootData.
  ///
  /// In en, this message translates to:
  /// **'Data and storage'**
  String get settingsRootData;

  /// No description provided for @settingsRootDataDesc.
  ///
  /// In en, this message translates to:
  /// **'Cache, backup'**
  String get settingsRootDataDesc;

  /// No description provided for @settingsRootAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get settingsRootAdvanced;

  /// No description provided for @settingsRootAdvancedDesc.
  ///
  /// In en, this message translates to:
  /// **'Logs, privacy, reset'**
  String get settingsRootAdvancedDesc;

  /// No description provided for @settingsRootPro.
  ///
  /// In en, this message translates to:
  /// **'Hilody Pro'**
  String get settingsRootPro;

  /// No description provided for @settingsRootProFreeDesc.
  ///
  /// In en, this message translates to:
  /// **'One-time purchase · sync, many sources, advanced stats…'**
  String get settingsRootProFreeDesc;

  /// No description provided for @settingsRootProActive.
  ///
  /// In en, this message translates to:
  /// **'Activated · thank you'**
  String get settingsRootProActive;

  /// No description provided for @settingsRootAboutDesc.
  ///
  /// In en, this message translates to:
  /// **'License, native libraries'**
  String get settingsRootAboutDesc;

  /// No description provided for @settingsAppearanceColorMotionTitle.
  ///
  /// In en, this message translates to:
  /// **'Color and motion'**
  String get settingsAppearanceColorMotionTitle;

  /// No description provided for @settingsAppearanceColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get settingsAppearanceColor;

  /// No description provided for @settingsAppearanceColorDesc.
  ///
  /// In en, this message translates to:
  /// **'Color of buttons, selected items and the Now Playing background.'**
  String get settingsAppearanceColorDesc;

  /// No description provided for @settingsAppearanceColorSourceGroup.
  ///
  /// In en, this message translates to:
  /// **'Color source'**
  String get settingsAppearanceColorSourceGroup;

  /// No description provided for @settingsAppearanceColorImage.
  ///
  /// In en, this message translates to:
  /// **'From an image'**
  String get settingsAppearanceColorImage;

  /// No description provided for @settingsAppearanceColorCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get settingsAppearanceColorCustom;

  /// No description provided for @settingsAppearanceColorImageGroup.
  ///
  /// In en, this message translates to:
  /// **'Take the color from'**
  String get settingsAppearanceColorImageGroup;

  /// No description provided for @settingsAppearanceColorCover.
  ///
  /// In en, this message translates to:
  /// **'Cover art'**
  String get settingsAppearanceColorCover;

  /// No description provided for @settingsAppearanceColorWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Device wallpaper'**
  String get settingsAppearanceColorWallpaper;

  /// No description provided for @settingsAppearanceColorFromCover.
  ///
  /// In en, this message translates to:
  /// **'From cover art'**
  String get settingsAppearanceColorFromCover;

  /// No description provided for @settingsAppearanceColorFromWallpaper.
  ///
  /// In en, this message translates to:
  /// **'From device wallpaper'**
  String get settingsAppearanceColorFromWallpaper;

  /// No description provided for @settingsAppearanceColorNoTrack.
  ///
  /// In en, this message translates to:
  /// **'Nothing playing · default color'**
  String get settingsAppearanceColorNoTrack;

  /// No description provided for @settingsAppearanceColorWallpaperAndroid.
  ///
  /// In en, this message translates to:
  /// **'Material You color'**
  String get settingsAppearanceColorWallpaperAndroid;

  /// No description provided for @settingsAppearanceColorWallpaperAccent.
  ///
  /// In en, this message translates to:
  /// **'System accent color'**
  String get settingsAppearanceColorWallpaperAccent;

  /// No description provided for @settingsAppearanceColorWallpaperNeedsAndroid12.
  ///
  /// In en, this message translates to:
  /// **'Needs Android 12 or later'**
  String get settingsAppearanceColorWallpaperNeedsAndroid12;

  /// No description provided for @settingsAppearanceColorWallpaperUnsupported.
  ///
  /// In en, this message translates to:
  /// **'The system gives no color'**
  String get settingsAppearanceColorWallpaperUnsupported;

  /// No description provided for @settingsAppearanceColorImageNote.
  ///
  /// In en, this message translates to:
  /// **'Hilody\'s default color is used when nothing plays or the image gives no color.'**
  String get settingsAppearanceColorImageNote;

  /// No description provided for @settingsAppearanceColorLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get settingsAppearanceColorLight;

  /// No description provided for @settingsAppearanceColorDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get settingsAppearanceColorDark;

  /// No description provided for @settingsAppearanceColorFollowsLight.
  ///
  /// In en, this message translates to:
  /// **'Follows Light'**
  String get settingsAppearanceColorFollowsLight;

  /// No description provided for @settingsAppearanceColorSeparateDark.
  ///
  /// In en, this message translates to:
  /// **'Separate color for the dark theme'**
  String get settingsAppearanceColorSeparateDark;

  /// No description provided for @settingsAppearanceColorToneNote.
  ///
  /// In en, this message translates to:
  /// **'Your color is made darker or lighter by the theme so it stays easy to read.'**
  String get settingsAppearanceColorToneNote;

  /// No description provided for @settingsAppearanceColorDialogLight.
  ///
  /// In en, this message translates to:
  /// **'Color · Light'**
  String get settingsAppearanceColorDialogLight;

  /// No description provided for @settingsAppearanceColorDialogDark.
  ///
  /// In en, this message translates to:
  /// **'Color · Dark'**
  String get settingsAppearanceColorDialogDark;

  /// No description provided for @settingsAppearancePureBlack.
  ///
  /// In en, this message translates to:
  /// **'Pure black'**
  String get settingsAppearancePureBlack;

  /// No description provided for @settingsAppearanceMotion.
  ///
  /// In en, this message translates to:
  /// **'Animations'**
  String get settingsAppearanceMotion;

  /// No description provided for @settingsAppearanceTextTitle.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get settingsAppearanceTextTitle;

  /// No description provided for @settingsAppearanceFont.
  ///
  /// In en, this message translates to:
  /// **'Font'**
  String get settingsAppearanceFont;

  /// No description provided for @settingsAppearanceTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get settingsAppearanceTextSize;

  /// No description provided for @settingsAppearanceDisplayTitle.
  ///
  /// In en, this message translates to:
  /// **'Display'**
  String get settingsAppearanceDisplayTitle;

  /// No description provided for @settingsCoverHint.
  ///
  /// In en, this message translates to:
  /// **'Only the phone\'s Now Playing changes. The mini player, lists and notifications keep the square cover. A song without art keeps the kind, with the default picture.'**
  String get settingsCoverHint;

  /// No description provided for @settingsCoverSquare.
  ///
  /// In en, this message translates to:
  /// **'Square'**
  String get settingsCoverSquare;

  /// No description provided for @settingsCoverSquareDesc.
  ///
  /// In en, this message translates to:
  /// **'Rounded picture in the middle'**
  String get settingsCoverSquareDesc;

  /// No description provided for @settingsCoverBleed.
  ///
  /// In en, this message translates to:
  /// **'Full bleed'**
  String get settingsCoverBleed;

  /// No description provided for @settingsCoverBleedDesc.
  ///
  /// In en, this message translates to:
  /// **'To the screen edges, fading into the page'**
  String get settingsCoverBleedDesc;

  /// No description provided for @settingsCoverArc.
  ///
  /// In en, this message translates to:
  /// **'Arc'**
  String get settingsCoverArc;

  /// No description provided for @settingsCoverArcDesc.
  ///
  /// In en, this message translates to:
  /// **'Round lower edge with the seek bar along it'**
  String get settingsCoverArcDesc;

  /// No description provided for @settingsCoverDisc.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get settingsCoverDisc;

  /// No description provided for @settingsCoverDiscDesc.
  ///
  /// In en, this message translates to:
  /// **'Album cover with a turning record behind it'**
  String get settingsCoverDiscDesc;

  /// No description provided for @settingsCoverTurntable.
  ///
  /// In en, this message translates to:
  /// **'Turntable'**
  String get settingsCoverTurntable;

  /// No description provided for @settingsCoverTurntableDesc.
  ///
  /// In en, this message translates to:
  /// **'Large record on top, the tonearm seeks'**
  String get settingsCoverTurntableDesc;

  /// No description provided for @settingsAppearanceSeekBar.
  ///
  /// In en, this message translates to:
  /// **'Seek bar'**
  String get settingsAppearanceSeekBar;

  /// No description provided for @settingsSmallPlayer.
  ///
  /// In en, this message translates to:
  /// **'Mini player'**
  String get settingsSmallPlayer;

  /// No description provided for @settingsSmallPlayerKind.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get settingsSmallPlayerKind;

  /// No description provided for @settingsSmallPlayerCard.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get settingsSmallPlayerCard;

  /// No description provided for @settingsSmallPlayerBubble.
  ///
  /// In en, this message translates to:
  /// **'Bubble'**
  String get settingsSmallPlayerBubble;

  /// No description provided for @settingsSmallPlayerGestures.
  ///
  /// In en, this message translates to:
  /// **'Gestures'**
  String get settingsSmallPlayerGestures;

  /// No description provided for @settingsSmallPlayerHint.
  ///
  /// In en, this message translates to:
  /// **'Hold the cover: change the number of buttons, then switch to the card. Hold the card\'s cover to go back to the bubble.\n\nTap the cover: open Now Playing.\n\nDrag: put it anywhere; let go and it goes to the nearest edge.\n\nPush into the edge: hides at once. Tap to bring it back.\n\n✕: stop playing and clear the queue.'**
  String get settingsSmallPlayerHint;

  /// No description provided for @settingsSmallPlayerButtons.
  ///
  /// In en, this message translates to:
  /// **'Buttons'**
  String get settingsSmallPlayerButtons;

  /// No description provided for @settingsSmallPlayerButtonsNone.
  ///
  /// In en, this message translates to:
  /// **'Play, close'**
  String get settingsSmallPlayerButtonsNone;

  /// No description provided for @settingsSmallPlayerButtonsNext.
  ///
  /// In en, this message translates to:
  /// **'Play, next, close'**
  String get settingsSmallPlayerButtonsNext;

  /// No description provided for @settingsSmallPlayerButtonsBoth.
  ///
  /// In en, this message translates to:
  /// **'Previous, play, next, close'**
  String get settingsSmallPlayerButtonsBoth;

  /// No description provided for @settingsSmallPlayerHideAfter.
  ///
  /// In en, this message translates to:
  /// **'Tuck away after'**
  String get settingsSmallPlayerHideAfter;

  /// No description provided for @settingsSmallPlayerSeconds.
  ///
  /// In en, this message translates to:
  /// **'{count} seconds'**
  String settingsSmallPlayerSeconds(int count);

  /// No description provided for @settingsSmallPlayerNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get settingsSmallPlayerNever;

  /// No description provided for @settingsSmallPlayerFade.
  ///
  /// In en, this message translates to:
  /// **'Fade when tucked'**
  String get settingsSmallPlayerFade;

  /// No description provided for @settingsSmallPlayerTurn.
  ///
  /// In en, this message translates to:
  /// **'Turn the cover while playing'**
  String get settingsSmallPlayerTurn;

  /// No description provided for @settingsSmallPlayerTurnTucked.
  ///
  /// In en, this message translates to:
  /// **'Also while tucked'**
  String get settingsSmallPlayerTurnTucked;

  /// No description provided for @settingsSmallPlayerTurnTuckedDesc.
  ///
  /// In en, this message translates to:
  /// **'Uses more battery'**
  String get settingsSmallPlayerTurnTuckedDesc;

  /// No description provided for @settingsNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now Playing'**
  String get settingsNowPlaying;

  /// No description provided for @settingsNowPlayingCover.
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get settingsNowPlayingCover;

  /// No description provided for @settingsNowPlayingLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get settingsNowPlayingLyrics;

  /// No description provided for @settingsNowPlayingValue.
  ///
  /// In en, this message translates to:
  /// **'Cover: {cover} · Lyrics: {lyrics}'**
  String settingsNowPlayingValue(String cover, String lyrics);

  /// No description provided for @settingsStripPosition.
  ///
  /// In en, this message translates to:
  /// **'{name}, {index} of {count}'**
  String settingsStripPosition(String name, int index, int count);

  /// No description provided for @settingsStripBack.
  ///
  /// In en, this message translates to:
  /// **'Scroll left'**
  String get settingsStripBack;

  /// No description provided for @settingsStripForward.
  ///
  /// In en, this message translates to:
  /// **'Scroll right'**
  String get settingsStripForward;

  /// No description provided for @settingsSeekBarAllTitle.
  ///
  /// In en, this message translates to:
  /// **'All seek bar styles'**
  String get settingsSeekBarAllTitle;

  /// No description provided for @settingsAppearanceWindowFrame.
  ///
  /// In en, this message translates to:
  /// **'System window frame'**
  String get settingsAppearanceWindowFrame;

  /// No description provided for @settingsSeekBarStyleBars.
  ///
  /// In en, this message translates to:
  /// **'Bars'**
  String get settingsSeekBarStyleBars;

  /// No description provided for @settingsSeekBarStyleDots.
  ///
  /// In en, this message translates to:
  /// **'Dots'**
  String get settingsSeekBarStyleDots;

  /// No description provided for @settingsSeekBarStyleLine.
  ///
  /// In en, this message translates to:
  /// **'Line'**
  String get settingsSeekBarStyleLine;

  /// No description provided for @settingsSeekBarStyleMirror.
  ///
  /// In en, this message translates to:
  /// **'Mirror'**
  String get settingsSeekBarStyleMirror;

  /// No description provided for @settingsSeekBarStyleSquiggle.
  ///
  /// In en, this message translates to:
  /// **'Squiggle'**
  String get settingsSeekBarStyleSquiggle;

  /// No description provided for @settingsSeekBarStyleStrands.
  ///
  /// In en, this message translates to:
  /// **'Strands'**
  String get settingsSeekBarStyleStrands;

  /// No description provided for @settingsSeekBarFlat.
  ///
  /// In en, this message translates to:
  /// **'Flat bar'**
  String get settingsSeekBarFlat;

  /// No description provided for @settingsSeekBarStyleBarsCaption.
  ///
  /// In en, this message translates to:
  /// **'Default, compact and easy to read'**
  String get settingsSeekBarStyleBarsCaption;

  /// No description provided for @settingsSeekBarStyleDotsCaption.
  ///
  /// In en, this message translates to:
  /// **'A column of dots like an LED meter'**
  String get settingsSeekBarStyleDotsCaption;

  /// No description provided for @settingsSeekBarStyleLineCaption.
  ///
  /// In en, this message translates to:
  /// **'A soft outline rising from a baseline'**
  String get settingsSeekBarStyleLineCaption;

  /// No description provided for @settingsSeekBarStyleMirrorCaption.
  ///
  /// In en, this message translates to:
  /// **'Wave on top, a faint reflection below'**
  String get settingsSeekBarStyleMirrorCaption;

  /// No description provided for @settingsSeekBarStyleSquiggleCaption.
  ///
  /// In en, this message translates to:
  /// **'A wavy line that drifts while playing, flat when paused'**
  String get settingsSeekBarStyleSquiggleCaption;

  /// No description provided for @settingsSeekBarStyleStrandsCaption.
  ///
  /// In en, this message translates to:
  /// **'Interwoven sine strands that follow the music or drift'**
  String get settingsSeekBarStyleStrandsCaption;

  /// No description provided for @settingsSeekBarFlatCaption.
  ///
  /// In en, this message translates to:
  /// **'Every track, no waveform needed'**
  String get settingsSeekBarFlatCaption;

  /// No description provided for @settingsSeekBarPreviewHint.
  ///
  /// In en, this message translates to:
  /// **'Tap or drag to try seeking · drag up to cancel'**
  String get settingsSeekBarPreviewHint;

  /// No description provided for @settingsSeekBarStylesTitle.
  ///
  /// In en, this message translates to:
  /// **'Seek bar style'**
  String get settingsSeekBarStylesTitle;

  /// No description provided for @settingsSeekBarStylesHint.
  ///
  /// In en, this message translates to:
  /// **'Used in Now Playing and the lyrics screen. The mini player and the player bar keep the flat bar.\n\nTap a style to use it at once. Long-press a style to use it and open its Customise.'**
  String get settingsSeekBarStylesHint;

  /// No description provided for @settingsSeekBarFallbackMark.
  ///
  /// In en, this message translates to:
  /// **'Fallback style'**
  String get settingsSeekBarFallbackMark;

  /// No description provided for @settingsSeekBarCardSelectedHint.
  ///
  /// In en, this message translates to:
  /// **'{style}, in use. Tap to customise'**
  String settingsSeekBarCardSelectedHint(String style);

  /// No description provided for @settingsSeekBarFallbackRowTitle.
  ///
  /// In en, this message translates to:
  /// **'While a track has no waveform'**
  String get settingsSeekBarFallbackRowTitle;

  /// No description provided for @settingsSeekBarFallbackRowValue.
  ///
  /// In en, this message translates to:
  /// **'Use ★ {style}'**
  String settingsSeekBarFallbackRowValue(String style);

  /// No description provided for @settingsSeekBarFallbackPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Fallback style ★'**
  String get settingsSeekBarFallbackPickerTitle;

  /// No description provided for @settingsSeekBarFallbackNoWave.
  ///
  /// In en, this message translates to:
  /// **'No waveform needed'**
  String get settingsSeekBarFallbackNoWave;

  /// No description provided for @settingsSeekBarCustomiseClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get settingsSeekBarCustomiseClose;

  /// No description provided for @settingsSeekBarDescBars.
  ///
  /// In en, this message translates to:
  /// **'Vertical bars drawn from the track\'s waveform.'**
  String get settingsSeekBarDescBars;

  /// No description provided for @settingsSeekBarDescDots.
  ///
  /// In en, this message translates to:
  /// **'Columns of dots drawn from the track\'s waveform.'**
  String get settingsSeekBarDescDots;

  /// No description provided for @settingsSeekBarDescLine.
  ///
  /// In en, this message translates to:
  /// **'A soft outline drawn from the track\'s waveform.'**
  String get settingsSeekBarDescLine;

  /// No description provided for @settingsSeekBarDescMirror.
  ///
  /// In en, this message translates to:
  /// **'Bars standing on a baseline, with a reflection below.'**
  String get settingsSeekBarDescMirror;

  /// No description provided for @settingsSeekBarDescSquiggle.
  ///
  /// In en, this message translates to:
  /// **'A wavy line that follows the track, no waveform needed.'**
  String get settingsSeekBarDescSquiggle;

  /// No description provided for @settingsSeekBarDescStrands.
  ///
  /// In en, this message translates to:
  /// **'Interwoven sine strands shaped by the track\'s loudness; drifts when no waveform is available.'**
  String get settingsSeekBarDescStrands;

  /// No description provided for @settingsSeekBarDescFlat.
  ///
  /// In en, this message translates to:
  /// **'The familiar straight bar, no waveform needed.'**
  String get settingsSeekBarDescFlat;

  /// No description provided for @settingsSeekBarResetTooltip.
  ///
  /// In en, this message translates to:
  /// **'Reset {style} to default'**
  String settingsSeekBarResetTooltip(String style);

  /// No description provided for @settingsSeekBarResetDone.
  ///
  /// In en, this message translates to:
  /// **'{style} set to default.'**
  String settingsSeekBarResetDone(String style);

  /// No description provided for @settingsSeekBarRowStroke.
  ///
  /// In en, this message translates to:
  /// **'Stroke'**
  String get settingsSeekBarRowStroke;

  /// No description provided for @settingsSeekBarOptSolid.
  ///
  /// In en, this message translates to:
  /// **'Solid'**
  String get settingsSeekBarOptSolid;

  /// No description provided for @settingsSeekBarOptDots.
  ///
  /// In en, this message translates to:
  /// **'Dots'**
  String get settingsSeekBarOptDots;

  /// No description provided for @settingsSeekBarOptDashes.
  ///
  /// In en, this message translates to:
  /// **'Dashes'**
  String get settingsSeekBarOptDashes;

  /// No description provided for @settingsSeekBarTune.
  ///
  /// In en, this message translates to:
  /// **'Customise'**
  String get settingsSeekBarTune;

  /// No description provided for @settingsSeekBarTuneFor.
  ///
  /// In en, this message translates to:
  /// **'Customise {style}'**
  String settingsSeekBarTuneFor(String style);

  /// No description provided for @settingsSeekBarNoticeReduceMotion.
  ///
  /// In en, this message translates to:
  /// **'Reduce motion is on: effects and moving thumbs stand still, the bar still follows the track.'**
  String get settingsSeekBarNoticeReduceMotion;

  /// No description provided for @settingsSeekBarNoticeNoWave.
  ///
  /// In en, this message translates to:
  /// **'This track has no waveform yet, so the fallback style ★ {fallback} is shown. {style} will show on a track with a waveform.'**
  String settingsSeekBarNoticeNoWave(String fallback, String style);

  /// No description provided for @settingsSeekBarNoticeSampleWave.
  ///
  /// In en, this message translates to:
  /// **'Drawn over a sample waveform. This track has none yet, so playing it shows ★ {style}.'**
  String settingsSeekBarNoticeSampleWave(String style);

  /// No description provided for @settingsSeekBarColourTitle.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get settingsSeekBarColourTitle;

  /// No description provided for @settingsSeekBarColourHint.
  ///
  /// In en, this message translates to:
  /// **'Shared by every style, except skins that keep their own colors.'**
  String get settingsSeekBarColourHint;

  /// No description provided for @settingsSeekBarColourReset.
  ///
  /// In en, this message translates to:
  /// **'Reset color: App color · One color'**
  String get settingsSeekBarColourReset;

  /// No description provided for @settingsSeekBarColourResetDone.
  ///
  /// In en, this message translates to:
  /// **'Color reset.'**
  String get settingsSeekBarColourResetDone;

  /// No description provided for @settingsSeekBarColourUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get settingsSeekBarColourUndo;

  /// No description provided for @settingsSeekBarFillTitle.
  ///
  /// In en, this message translates to:
  /// **'Fill style'**
  String get settingsSeekBarFillTitle;

  /// No description provided for @settingsSeekBarFillSolid.
  ///
  /// In en, this message translates to:
  /// **'One color'**
  String get settingsSeekBarFillSolid;

  /// No description provided for @settingsSeekBarFillGradient.
  ///
  /// In en, this message translates to:
  /// **'Gradient'**
  String get settingsSeekBarFillGradient;

  /// No description provided for @settingsSeekBarFillHeight.
  ///
  /// In en, this message translates to:
  /// **'By height'**
  String get settingsSeekBarFillHeight;

  /// No description provided for @settingsSeekBarFillHeightDesc.
  ///
  /// In en, this message translates to:
  /// **'Low bars take the low color, tall bars the high color.'**
  String get settingsSeekBarFillHeightDesc;

  /// No description provided for @settingsSeekBarFillHeightStrands.
  ///
  /// In en, this message translates to:
  /// **'Strands blend from Low to High across strands.'**
  String get settingsSeekBarFillHeightStrands;

  /// No description provided for @settingsSeekBarFillHeightFlat.
  ///
  /// In en, this message translates to:
  /// **'{style} has no height, so it is filled like Gradient.'**
  String settingsSeekBarFillHeightFlat(String style);

  /// No description provided for @settingsSeekBarBoxColour.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get settingsSeekBarBoxColour;

  /// No description provided for @settingsSeekBarBoxStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get settingsSeekBarBoxStart;

  /// No description provided for @settingsSeekBarBoxEnd.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get settingsSeekBarBoxEnd;

  /// No description provided for @settingsSeekBarBoxLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get settingsSeekBarBoxLow;

  /// No description provided for @settingsSeekBarBoxHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get settingsSeekBarBoxHigh;

  /// No description provided for @settingsSeekBarDialogColour.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get settingsSeekBarDialogColour;

  /// No description provided for @settingsSeekBarDialogStart.
  ///
  /// In en, this message translates to:
  /// **'Start color'**
  String get settingsSeekBarDialogStart;

  /// No description provided for @settingsSeekBarDialogEnd.
  ///
  /// In en, this message translates to:
  /// **'End color'**
  String get settingsSeekBarDialogEnd;

  /// No description provided for @settingsSeekBarDialogLow.
  ///
  /// In en, this message translates to:
  /// **'Low color'**
  String get settingsSeekBarDialogLow;

  /// No description provided for @settingsSeekBarDialogHigh.
  ///
  /// In en, this message translates to:
  /// **'High color'**
  String get settingsSeekBarDialogHigh;

  /// No description provided for @settingsSeekBarColourFromApp.
  ///
  /// In en, this message translates to:
  /// **'App color · From cover art'**
  String get settingsSeekBarColourFromApp;

  /// No description provided for @settingsSeekBarColourFromAppWallpaper.
  ///
  /// In en, this message translates to:
  /// **'App color · From device wallpaper'**
  String get settingsSeekBarColourFromAppWallpaper;

  /// No description provided for @settingsSeekBarColourFromAppCustom.
  ///
  /// In en, this message translates to:
  /// **'App color · Custom'**
  String get settingsSeekBarColourFromAppCustom;

  /// No description provided for @settingsSeekBarColourNoteLighter.
  ///
  /// In en, this message translates to:
  /// **'Your color is made lighter to read clearly on a dark background.'**
  String get settingsSeekBarColourNoteLighter;

  /// No description provided for @settingsSeekBarColourNoteDarker.
  ///
  /// In en, this message translates to:
  /// **'Your color is made darker to read clearly on a light background.'**
  String get settingsSeekBarColourNoteDarker;

  /// No description provided for @settingsSeekBarColourNoteTheme.
  ///
  /// In en, this message translates to:
  /// **'Your color is made darker or lighter by the theme so it stays easy to read.'**
  String get settingsSeekBarColourNoteTheme;

  /// No description provided for @settingsColourPickerSuggestions.
  ///
  /// In en, this message translates to:
  /// **'Suggestions'**
  String get settingsColourPickerSuggestions;

  /// No description provided for @settingsColourPickerApp.
  ///
  /// In en, this message translates to:
  /// **'App color'**
  String get settingsColourPickerApp;

  /// No description provided for @settingsColourPickerCover.
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get settingsColourPickerCover;

  /// No description provided for @settingsColourPickerWallpaper.
  ///
  /// In en, this message translates to:
  /// **'Wallpaper'**
  String get settingsColourPickerWallpaper;

  /// No description provided for @settingsColourPickerWheel.
  ///
  /// In en, this message translates to:
  /// **'Hue and shade'**
  String get settingsColourPickerWheel;

  /// No description provided for @settingsColourPickerCode.
  ///
  /// In en, this message translates to:
  /// **'Color code'**
  String get settingsColourPickerCode;

  /// No description provided for @settingsColourPickerCodeIncomplete.
  ///
  /// In en, this message translates to:
  /// **'The code is not 6 characters yet: the color is unchanged.'**
  String get settingsColourPickerCodeIncomplete;

  /// No description provided for @settingsColourPickerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get settingsColourPickerCancel;

  /// No description provided for @settingsColourPickerChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get settingsColourPickerChoose;

  /// No description provided for @settingsSeekBarDriftNote.
  ///
  /// In en, this message translates to:
  /// **'A track with no waveform drifts steadily.'**
  String get settingsSeekBarDriftNote;

  /// No description provided for @settingsSeekBarRowDensity.
  ///
  /// In en, this message translates to:
  /// **'Density'**
  String get settingsSeekBarRowDensity;

  /// No description provided for @settingsSeekBarRowRest.
  ///
  /// In en, this message translates to:
  /// **'Unplayed part'**
  String get settingsSeekBarRowRest;

  /// No description provided for @settingsSeekBarRowFeedback.
  ///
  /// In en, this message translates to:
  /// **'Seek feedback'**
  String get settingsSeekBarRowFeedback;

  /// No description provided for @settingsSeekBarRowAmplitude.
  ///
  /// In en, this message translates to:
  /// **'Wave height'**
  String get settingsSeekBarRowAmplitude;

  /// No description provided for @settingsSeekBarRowStrandCount.
  ///
  /// In en, this message translates to:
  /// **'Strands'**
  String get settingsSeekBarRowStrandCount;

  /// No description provided for @settingsSeekBarOptStrandsTwo.
  ///
  /// In en, this message translates to:
  /// **'2'**
  String get settingsSeekBarOptStrandsTwo;

  /// No description provided for @settingsSeekBarOptStrandsThree.
  ///
  /// In en, this message translates to:
  /// **'3'**
  String get settingsSeekBarOptStrandsThree;

  /// No description provided for @settingsSeekBarOptStrandsFour.
  ///
  /// In en, this message translates to:
  /// **'4'**
  String get settingsSeekBarOptStrandsFour;

  /// No description provided for @settingsSeekBarRowWavelength.
  ///
  /// In en, this message translates to:
  /// **'Wave length'**
  String get settingsSeekBarRowWavelength;

  /// No description provided for @settingsSeekBarRowMotion.
  ///
  /// In en, this message translates to:
  /// **'Motion'**
  String get settingsSeekBarRowMotion;

  /// No description provided for @settingsSeekBarRowThumb.
  ///
  /// In en, this message translates to:
  /// **'Thumb'**
  String get settingsSeekBarRowThumb;

  /// No description provided for @settingsSeekBarRowThickness.
  ///
  /// In en, this message translates to:
  /// **'Thickness'**
  String get settingsSeekBarRowThickness;

  /// No description provided for @settingsSeekBarRowEffect.
  ///
  /// In en, this message translates to:
  /// **'Effect while playing'**
  String get settingsSeekBarRowEffect;

  /// No description provided for @settingsSeekBarOptLoose.
  ///
  /// In en, this message translates to:
  /// **'Loose'**
  String get settingsSeekBarOptLoose;

  /// No description provided for @settingsSeekBarOptMid.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get settingsSeekBarOptMid;

  /// No description provided for @settingsSeekBarOptThick.
  ///
  /// In en, this message translates to:
  /// **'Thick'**
  String get settingsSeekBarOptThick;

  /// No description provided for @settingsSeekBarOptDense.
  ///
  /// In en, this message translates to:
  /// **'Dense'**
  String get settingsSeekBarOptDense;

  /// No description provided for @settingsSeekBarOptLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get settingsSeekBarOptLow;

  /// No description provided for @settingsSeekBarOptHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get settingsSeekBarOptHigh;

  /// No description provided for @settingsSeekBarOptShort.
  ///
  /// In en, this message translates to:
  /// **'Short'**
  String get settingsSeekBarOptShort;

  /// No description provided for @settingsSeekBarOptLong.
  ///
  /// In en, this message translates to:
  /// **'Long'**
  String get settingsSeekBarOptLong;

  /// No description provided for @settingsSeekBarOptThin.
  ///
  /// In en, this message translates to:
  /// **'Thin'**
  String get settingsSeekBarOptThin;

  /// No description provided for @settingsSeekBarOptDim.
  ///
  /// In en, this message translates to:
  /// **'Faded'**
  String get settingsSeekBarOptDim;

  /// No description provided for @settingsSeekBarOptOutline.
  ///
  /// In en, this message translates to:
  /// **'Outline'**
  String get settingsSeekBarOptOutline;

  /// No description provided for @settingsSeekBarOptHidden.
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get settingsSeekBarOptHidden;

  /// No description provided for @settingsSeekBarOptJelly.
  ///
  /// In en, this message translates to:
  /// **'Jelly'**
  String get settingsSeekBarOptJelly;

  /// No description provided for @settingsSeekBarOptLens.
  ///
  /// In en, this message translates to:
  /// **'Magnify'**
  String get settingsSeekBarOptLens;

  /// No description provided for @settingsSeekBarOptOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsSeekBarOptOff;

  /// No description provided for @settingsSeekBarOptDrift.
  ///
  /// In en, this message translates to:
  /// **'Drift'**
  String get settingsSeekBarOptDrift;

  /// No description provided for @settingsSeekBarOptMusic.
  ///
  /// In en, this message translates to:
  /// **'Follow music'**
  String get settingsSeekBarOptMusic;

  /// No description provided for @settingsSeekBarOptStill.
  ///
  /// In en, this message translates to:
  /// **'Still'**
  String get settingsSeekBarOptStill;

  /// No description provided for @settingsSeekBarOptThumbBar.
  ///
  /// In en, this message translates to:
  /// **'Bar'**
  String get settingsSeekBarOptThumbBar;

  /// No description provided for @settingsSeekBarOptThumbDot.
  ///
  /// In en, this message translates to:
  /// **'Dot'**
  String get settingsSeekBarOptThumbDot;

  /// No description provided for @settingsSeekBarOptThumbNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get settingsSeekBarOptThumbNone;

  /// No description provided for @settingsSeekBarOptShine.
  ///
  /// In en, this message translates to:
  /// **'Shine'**
  String get settingsSeekBarOptShine;

  /// No description provided for @settingsSeekBarOptComet.
  ///
  /// In en, this message translates to:
  /// **'Comet'**
  String get settingsSeekBarOptComet;

  /// No description provided for @settingsSeekBarOptSparks.
  ///
  /// In en, this message translates to:
  /// **'Sparks'**
  String get settingsSeekBarOptSparks;

  /// No description provided for @settingsAboutEditionFree.
  ///
  /// In en, this message translates to:
  /// **'Free edition'**
  String get settingsAboutEditionFree;

  /// No description provided for @settingsAboutEditionPro.
  ///
  /// In en, this message translates to:
  /// **'Hilody Pro'**
  String get settingsAboutEditionPro;

  /// No description provided for @settingsAboutLicenses.
  ///
  /// In en, this message translates to:
  /// **'Open source licenses'**
  String get settingsAboutLicenses;

  /// No description provided for @settingsPercent.
  ///
  /// In en, this message translates to:
  /// **'{percent} %'**
  String settingsPercent(int percent);

  /// No description provided for @settingsAboutLicense.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get settingsAboutLicense;

  /// No description provided for @settingsPlaybackBlockPlay.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get settingsPlaybackBlockPlay;

  /// No description provided for @settingsPlaybackBlockSound.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get settingsPlaybackBlockSound;

  /// No description provided for @settingsPlaybackBlockHistory.
  ///
  /// In en, this message translates to:
  /// **'Listening history'**
  String get settingsPlaybackBlockHistory;

  /// No description provided for @settingsPlaybackGapless.
  ///
  /// In en, this message translates to:
  /// **'Gapless playback'**
  String get settingsPlaybackGapless;

  /// No description provided for @settingsPlaybackGaplessDesc.
  ///
  /// In en, this message translates to:
  /// **'Applies from the next track'**
  String get settingsPlaybackGaplessDesc;

  /// No description provided for @settingsPlaybackFadeIn.
  ///
  /// In en, this message translates to:
  /// **'Fade in when playing'**
  String get settingsPlaybackFadeIn;

  /// No description provided for @settingsPlaybackFadeOut.
  ///
  /// In en, this message translates to:
  /// **'Fade out when pausing'**
  String get settingsPlaybackFadeOut;

  /// No description provided for @settingsPlaybackFadeMs.
  ///
  /// In en, this message translates to:
  /// **'{ms} ms'**
  String settingsPlaybackFadeMs(int ms);

  /// No description provided for @settingsPlaybackFadeSecond.
  ///
  /// In en, this message translates to:
  /// **'1 second'**
  String get settingsPlaybackFadeSecond;

  /// No description provided for @settingsPlaybackPauseAtSilence.
  ///
  /// In en, this message translates to:
  /// **'Pause when volume reaches 0'**
  String get settingsPlaybackPauseAtSilence;

  /// No description provided for @settingsPlaybackPauseAtSilenceDesc.
  ///
  /// In en, this message translates to:
  /// **'Also when muted.'**
  String get settingsPlaybackPauseAtSilenceDesc;

  /// No description provided for @settingsPlaybackResumeAfterSilence.
  ///
  /// In en, this message translates to:
  /// **'Resume when volume increases'**
  String get settingsPlaybackResumeAfterSilence;

  /// No description provided for @settingsPlaybackResumeAfterSilenceNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get settingsPlaybackResumeAfterSilenceNever;

  /// No description provided for @settingsPlaybackResumeAfterSilenceAlways.
  ///
  /// In en, this message translates to:
  /// **'Always'**
  String get settingsPlaybackResumeAfterSilenceAlways;

  /// No description provided for @settingsPlaybackResumeAfterSilenceMinutes.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 minute} other{{n} minutes}}'**
  String settingsPlaybackResumeAfterSilenceMinutes(int n);

  /// No description provided for @settingsPlaybackResumeAfterSilenceHour.
  ///
  /// In en, this message translates to:
  /// **'1 hour'**
  String get settingsPlaybackResumeAfterSilenceHour;

  /// No description provided for @settingsPlaybackCrossfade.
  ///
  /// In en, this message translates to:
  /// **'Crossfade'**
  String get settingsPlaybackCrossfade;

  /// No description provided for @settingsPlaybackCrossfadeDesc.
  ///
  /// In en, this message translates to:
  /// **'Crossfade: the old track fades out while the new one fades in.'**
  String get settingsPlaybackCrossfadeDesc;

  /// No description provided for @settingsPlaybackOutputDevice.
  ///
  /// In en, this message translates to:
  /// **'Output device'**
  String get settingsPlaybackOutputDevice;

  /// No description provided for @settingsPlaybackReplayGain.
  ///
  /// In en, this message translates to:
  /// **'ReplayGain'**
  String get settingsPlaybackReplayGain;

  /// No description provided for @settingsPlaybackPreamp.
  ///
  /// In en, this message translates to:
  /// **'Preamp'**
  String get settingsPlaybackPreamp;

  /// No description provided for @settingsPlaybackClipping.
  ///
  /// In en, this message translates to:
  /// **'Prevent clipping'**
  String get settingsPlaybackClipping;

  /// No description provided for @settingsPlaybackClippingDesc.
  ///
  /// In en, this message translates to:
  /// **'Lowers the level when the preamp would distort the sound.'**
  String get settingsPlaybackClippingDesc;

  /// No description provided for @settingsPlaybackReplayGainCaption.
  ///
  /// In en, this message translates to:
  /// **'Evens out the volume between tracks using the ReplayGain tags of the file.'**
  String get settingsPlaybackReplayGainCaption;

  /// No description provided for @settingsPlaybackReplayGainTrack.
  ///
  /// In en, this message translates to:
  /// **'By track'**
  String get settingsPlaybackReplayGainTrack;

  /// No description provided for @settingsPlaybackReplayGainTrackDesc.
  ///
  /// In en, this message translates to:
  /// **'Every track equally loud'**
  String get settingsPlaybackReplayGainTrackDesc;

  /// No description provided for @settingsPlaybackReplayGainAlbum.
  ///
  /// In en, this message translates to:
  /// **'By album'**
  String get settingsPlaybackReplayGainAlbum;

  /// No description provided for @settingsPlaybackReplayGainAlbumDesc.
  ///
  /// In en, this message translates to:
  /// **'Keeps the loud and quiet parts between the tracks of an album'**
  String get settingsPlaybackReplayGainAlbumDesc;

  /// No description provided for @settingsPlaybackReplayGainAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get settingsPlaybackReplayGainAuto;

  /// No description provided for @settingsPlaybackReplayGainAutoDesc.
  ///
  /// In en, this message translates to:
  /// **'By album when tracks of one album play in a row, otherwise by track'**
  String get settingsPlaybackReplayGainAutoDesc;

  /// No description provided for @settingsPlaybackPreampCaption.
  ///
  /// In en, this message translates to:
  /// **'Added on top of the ReplayGain level.'**
  String get settingsPlaybackPreampCaption;

  /// No description provided for @settingsPlaybackPreampDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get settingsPlaybackPreampDefault;

  /// No description provided for @settingsPlaybackOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsPlaybackOff;

  /// No description provided for @settingsPlaybackAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get settingsPlaybackAuto;

  /// No description provided for @settingsPlaybackPreviousButton.
  ///
  /// In en, this message translates to:
  /// **'Previous button'**
  String get settingsPlaybackPreviousButton;

  /// No description provided for @settingsPlaybackPreviousAlways.
  ///
  /// In en, this message translates to:
  /// **'Always go to the previous track'**
  String get settingsPlaybackPreviousAlways;

  /// No description provided for @settingsPlaybackPreviousAlwaysDesc.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get settingsPlaybackPreviousAlwaysDesc;

  /// No description provided for @settingsPlaybackPreviousRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart after 3 seconds'**
  String get settingsPlaybackPreviousRestart;

  /// No description provided for @settingsPlaybackPreviousRestartDesc.
  ///
  /// In en, this message translates to:
  /// **'Within the first 3 seconds it goes to the previous track.'**
  String get settingsPlaybackPreviousRestartDesc;

  /// No description provided for @settingsPlaybackHistory.
  ///
  /// In en, this message translates to:
  /// **'Record listening history'**
  String get settingsPlaybackHistory;

  /// No description provided for @settingsPlaybackHistoryDesc.
  ///
  /// In en, this message translates to:
  /// **'Used by History, Most played and Continue listening.'**
  String get settingsPlaybackHistoryDesc;

  /// No description provided for @settingsPlaybackHistoryOff.
  ///
  /// In en, this message translates to:
  /// **'Listening history you already have is kept'**
  String get settingsPlaybackHistoryOff;

  /// No description provided for @settingsPlaybackListenRule.
  ///
  /// In en, this message translates to:
  /// **'Count a listen after'**
  String get settingsPlaybackListenRule;

  /// No description provided for @settingsPlaybackListenCaption.
  ///
  /// In en, this message translates to:
  /// **'A track counts as a listen when it reaches whichever comes first. Default: 4 minutes or 50 %.'**
  String get settingsPlaybackListenCaption;

  /// No description provided for @settingsPlaybackListenNoTime.
  ///
  /// In en, this message translates to:
  /// **'Not used'**
  String get settingsPlaybackListenNoTime;

  /// No description provided for @settingsPlaybackListenEndLabel.
  ///
  /// In en, this message translates to:
  /// **'Whole track'**
  String get settingsPlaybackListenEndLabel;

  /// No description provided for @settingsPlaybackListenTimeLive.
  ///
  /// In en, this message translates to:
  /// **'After {duration} of listening'**
  String settingsPlaybackListenTimeLive(String duration);

  /// No description provided for @settingsPlaybackListenNoTimeLive.
  ///
  /// In en, this message translates to:
  /// **'Not counted by time'**
  String get settingsPlaybackListenNoTimeLive;

  /// No description provided for @settingsPlaybackListenPercentLive.
  ///
  /// In en, this message translates to:
  /// **'or after {percent} % of the track'**
  String settingsPlaybackListenPercentLive(int percent);

  /// No description provided for @settingsPlaybackListenEndLive.
  ///
  /// In en, this message translates to:
  /// **'or after the whole track'**
  String get settingsPlaybackListenEndLive;

  /// No description provided for @settingsPlaybackListenTimeOrPercent.
  ///
  /// In en, this message translates to:
  /// **'{duration} or {percent} %'**
  String settingsPlaybackListenTimeOrPercent(String duration, int percent);

  /// No description provided for @settingsPlaybackListenTimeOrEnd.
  ///
  /// In en, this message translates to:
  /// **'{duration} or the whole track'**
  String settingsPlaybackListenTimeOrEnd(String duration);

  /// No description provided for @settingsPlaybackListenEnd.
  ///
  /// In en, this message translates to:
  /// **'Listen to the end'**
  String get settingsPlaybackListenEnd;

  /// No description provided for @settingsPlaybackListenPercentOnly.
  ///
  /// In en, this message translates to:
  /// **'{percent} % of the track'**
  String settingsPlaybackListenPercentOnly(int percent);

  /// No description provided for @settingsDurationSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, =1{1 second} other{{seconds} seconds}}'**
  String settingsDurationSeconds(int seconds);

  /// No description provided for @settingsDurationMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{1 minute} other{{minutes} minutes}}'**
  String settingsDurationMinutes(int minutes);

  /// No description provided for @settingsDurationMinutesSeconds.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min {seconds} s'**
  String settingsDurationMinutesSeconds(int minutes, int seconds);

  /// No description provided for @settingsAppearancePureBlackDesc.
  ///
  /// In en, this message translates to:
  /// **'A fully black background in the Dark theme, good for OLED screens.'**
  String get settingsAppearancePureBlackDesc;

  /// No description provided for @settingsAppearanceMotionDesc.
  ///
  /// In en, this message translates to:
  /// **'Off: pages and sheets appear at once, without sliding.'**
  String get settingsAppearanceMotionDesc;

  /// No description provided for @settingsAppearanceWindowFrameDesc.
  ///
  /// In en, this message translates to:
  /// **'Use the system title bar and window border instead of the Hilody bar.'**
  String get settingsAppearanceWindowFrameDesc;

  /// No description provided for @settingsAppearanceWindowFrameApply.
  ///
  /// In en, this message translates to:
  /// **'Applies after Hilody is reopened'**
  String get settingsAppearanceWindowFrameApply;

  /// No description provided for @settingsAppearanceTextSizeDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get settingsAppearanceTextSizeDefault;

  /// No description provided for @settingsSectionHintTooltip.
  ///
  /// In en, this message translates to:
  /// **'About {section}'**
  String settingsSectionHintTooltip(String section);

  /// No description provided for @settingsLibraryTracksCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String settingsLibraryTracksCount(int count);

  /// No description provided for @settingsLibraryAlbumsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 album} other{{count} albums}}'**
  String settingsLibraryAlbumsCount(int count);

  /// No description provided for @settingsLibraryArtistsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 artist} other{{count} artists}}'**
  String settingsLibraryArtistsCount(int count);

  /// No description provided for @settingsLibraryLastScan.
  ///
  /// In en, this message translates to:
  /// **'Last scan {time} · {added, plural, =1{1 song added} other{{added} songs added}}'**
  String settingsLibraryLastScan(String time, int added);

  /// No description provided for @settingsLibraryBlockScan.
  ///
  /// In en, this message translates to:
  /// **'Scan'**
  String get settingsLibraryBlockScan;

  /// No description provided for @settingsLibraryBlockOrganise.
  ///
  /// In en, this message translates to:
  /// **'Organise'**
  String get settingsLibraryBlockOrganise;

  /// No description provided for @settingsLibraryBlockRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get settingsLibraryBlockRemoved;

  /// No description provided for @settingsLibraryFoldersEstimate.
  ///
  /// In en, this message translates to:
  /// **'About {count, plural, =1{1 song} other{{count} songs}}'**
  String settingsLibraryFoldersEstimate(int count);

  /// No description provided for @settingsLibraryMinDuration.
  ///
  /// In en, this message translates to:
  /// **'Skip files shorter than'**
  String get settingsLibraryMinDuration;

  /// No description provided for @settingsLibraryMinDurationCaption.
  ///
  /// In en, this message translates to:
  /// **'Ringtones, alerts and short recordings. Applies at the next scan.'**
  String get settingsLibraryMinDurationCaption;

  /// No description provided for @settingsLibraryMinSize.
  ///
  /// In en, this message translates to:
  /// **'Skip files smaller than'**
  String get settingsLibraryMinSize;

  /// No description provided for @settingsLibraryMinSizeCaption.
  ///
  /// In en, this message translates to:
  /// **'Measured by file size. Applies at the next scan.'**
  String get settingsLibraryMinSizeCaption;

  /// No description provided for @settingsLibrarySizeKb.
  ///
  /// In en, this message translates to:
  /// **'{kb} KB'**
  String settingsLibrarySizeKb(int kb);

  /// No description provided for @settingsLibrarySizeMb.
  ///
  /// In en, this message translates to:
  /// **'{mb} MB'**
  String settingsLibrarySizeMb(double mb);

  /// No description provided for @settingsLibraryFormats.
  ///
  /// In en, this message translates to:
  /// **'Scanned formats'**
  String get settingsLibraryFormats;

  /// No description provided for @settingsLibraryFormatsCaption.
  ///
  /// In en, this message translates to:
  /// **'Untick a format to skip it when scanning. Keep at least one.'**
  String get settingsLibraryFormatsCaption;

  /// No description provided for @settingsLibraryFormatsKeepOne.
  ///
  /// In en, this message translates to:
  /// **'keep at least one'**
  String get settingsLibraryFormatsKeepOne;

  /// No description provided for @settingsLibraryFormatsAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get settingsLibraryFormatsAll;

  /// No description provided for @settingsLibraryFormatsSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get settingsLibraryFormatsSelectAll;

  /// No description provided for @settingsCountOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{n} / {total}'**
  String settingsCountOfTotal(int n, int total);

  /// No description provided for @settingsLibraryDedupName.
  ///
  /// In en, this message translates to:
  /// **'Merge tracks with the same file name'**
  String get settingsLibraryDedupName;

  /// No description provided for @settingsLibraryDedupNameDesc.
  ///
  /// In en, this message translates to:
  /// **'Files with the same name in different folders show as one track, the highest quality copy. Files are not deleted.'**
  String get settingsLibraryDedupNameDesc;

  /// No description provided for @settingsLibraryNomedia.
  ///
  /// In en, this message translates to:
  /// **'Skip folders with a .nomedia file'**
  String get settingsLibraryNomedia;

  /// No description provided for @settingsLibraryNomediaDesc.
  ///
  /// In en, this message translates to:
  /// **'Like Android: a folder with .nomedia is not scanned.'**
  String get settingsLibraryNomediaDesc;

  /// No description provided for @settingsLibraryWatch.
  ///
  /// In en, this message translates to:
  /// **'Update when folders change'**
  String get settingsLibraryWatch;

  /// No description provided for @settingsLibraryWatchDesc.
  ///
  /// In en, this message translates to:
  /// **'See new files at once, no rescan needed.'**
  String get settingsLibraryWatchDesc;

  /// No description provided for @settingsLibraryRulesApplyLater.
  ///
  /// In en, this message translates to:
  /// **'Applies at the next scan'**
  String get settingsLibraryRulesApplyLater;

  /// No description provided for @settingsLibraryRescanning.
  ///
  /// In en, this message translates to:
  /// **'Rescanning the library in the background'**
  String get settingsLibraryRescanning;

  /// No description provided for @settingsLibraryMergeFolders.
  ///
  /// In en, this message translates to:
  /// **'Merge folders with a single subfolder'**
  String get settingsLibraryMergeFolders;

  /// No description provided for @settingsLibraryMergeFoldersDesc.
  ///
  /// In en, this message translates to:
  /// **'Folders tab: go straight into the only subfolder.'**
  String get settingsLibraryMergeFoldersDesc;

  /// No description provided for @settingsLibraryAlbumGrouping.
  ///
  /// In en, this message translates to:
  /// **'Album grouping'**
  String get settingsLibraryAlbumGrouping;

  /// No description provided for @settingsLibraryRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed from library'**
  String get settingsLibraryRemoved;

  /// No description provided for @settingsLibraryTabsHintMobile.
  ///
  /// In en, this message translates to:
  /// **'Turn on the tabs you want, drag to reorder. At least one tab stays on. Tabs are the sub-tab row at the top of Library.'**
  String get settingsLibraryTabsHintMobile;

  /// No description provided for @settingsLibraryTabsHintDesktop.
  ///
  /// In en, this message translates to:
  /// **'Turn on the tabs you want, drag to reorder. At least one tab stays on. Tabs are the Library items in the sidebar.'**
  String get settingsLibraryTabsHintDesktop;

  /// No description provided for @settingsLibraryRemoveFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove “{name}”?'**
  String settingsLibraryRemoveFolderTitle(String name);

  /// No description provided for @settingsLibraryRemoveFolderBody.
  ///
  /// In en, this message translates to:
  /// **'The songs in this folder leave the library (playlists keep their place and mark them as missing).\n\nFiles on your device are not deleted.'**
  String get settingsLibraryRemoveFolderBody;

  /// No description provided for @settingsLibraryRemoveFolderBodyCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} in this folder leave the library (playlists keep their place and mark them as missing).\n\nFiles on your device are not deleted.'**
  String settingsLibraryRemoveFolderBodyCount(int count);

  /// No description provided for @settingsLibraryRemoveFolderConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove folder'**
  String get settingsLibraryRemoveFolderConfirm;

  /// No description provided for @settingsLibraryFolderRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed “{name}”'**
  String settingsLibraryFolderRemoved(String name);

  /// No description provided for @settingsLibraryFolderRemovedCount.
  ///
  /// In en, this message translates to:
  /// **'Removed “{name}” · {count, plural, =1{1 song} other{{count} songs}} left the library'**
  String settingsLibraryFolderRemovedCount(String name, int count);

  /// No description provided for @settingsLibraryLastFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Cannot remove the last folder'**
  String get settingsLibraryLastFolderTitle;

  /// No description provided for @settingsLibraryLastFolderBody.
  ///
  /// In en, this message translates to:
  /// **'The library needs at least one music folder. Add another folder first, then remove “{name}”.'**
  String settingsLibraryLastFolderBody(String name);

  /// No description provided for @settingsLibraryExclusionRemoved.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is no longer excluded · rescanning'**
  String settingsLibraryExclusionRemoved(String name);

  /// No description provided for @settingsLibraryArtistSplit.
  ///
  /// In en, this message translates to:
  /// **'Split artists'**
  String get settingsLibraryArtistSplit;

  /// No description provided for @settingsLibrarySeparatorCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 separator} other{{count} separators}}'**
  String settingsLibrarySeparatorCount(int count);

  /// No description provided for @settingsArtistSplitIntro.
  ///
  /// In en, this message translates to:
  /// **'One song, several artists: Hilody splits the names at these marks.'**
  String get settingsArtistSplitIntro;

  /// No description provided for @settingsArtistSplitExample.
  ///
  /// In en, this message translates to:
  /// **'Example'**
  String get settingsArtistSplitExample;

  /// No description provided for @settingsArtistSplitExampleNote.
  ///
  /// In en, this message translates to:
  /// **'Adding , or & splits every name that contains it — remember to add group names (e.g. “Earth, Wind & Fire”) to Keep whole.'**
  String get settingsArtistSplitExampleNote;

  /// No description provided for @settingsArtistSplitSeparators.
  ///
  /// In en, this message translates to:
  /// **'Separators'**
  String get settingsArtistSplitSeparators;

  /// No description provided for @settingsArtistSplitSeparatorsHint.
  ///
  /// In en, this message translates to:
  /// **'A space shows as ␣. Changes apply now; the library updates in the background.'**
  String get settingsArtistSplitSeparatorsHint;

  /// No description provided for @settingsArtistSplitKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep whole'**
  String get settingsArtistSplitKeep;

  /// No description provided for @settingsArtistSplitKeepHint.
  ///
  /// In en, this message translates to:
  /// **'Names that stay one artist even when they contain a separator.'**
  String get settingsArtistSplitKeepHint;

  /// No description provided for @settingsArtistSplitSeparatorInput.
  ///
  /// In en, this message translates to:
  /// **'Add a separator, e.g. “ x ”'**
  String get settingsArtistSplitSeparatorInput;

  /// No description provided for @settingsArtistSplitKeepInput.
  ///
  /// In en, this message translates to:
  /// **'Group name to keep whole, e.g. “Earth, Wind & Fire”'**
  String get settingsArtistSplitKeepInput;

  /// No description provided for @settingsArtistSplitAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get settingsArtistSplitAdd;

  /// No description provided for @settingsArtistSplitRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {value}'**
  String settingsArtistSplitRemove(String value);

  /// No description provided for @settingsArtistSplitNoSeparators.
  ///
  /// In en, this message translates to:
  /// **'No separators: artist names stay as they are.'**
  String get settingsArtistSplitNoSeparators;

  /// No description provided for @settingsArtistSplitErrEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing typed'**
  String get settingsArtistSplitErrEmpty;

  /// No description provided for @settingsArtistSplitErrDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Already in the list'**
  String get settingsArtistSplitErrDuplicate;

  /// No description provided for @settingsArtistSplitErrTooLong.
  ///
  /// In en, this message translates to:
  /// **'At most {max} characters'**
  String settingsArtistSplitErrTooLong(int max);

  /// No description provided for @settingsArtistSplitErrFull.
  ///
  /// In en, this message translates to:
  /// **'At most {max} entries'**
  String settingsArtistSplitErrFull(int max);

  /// No description provided for @settingsArtistSplitReset.
  ///
  /// In en, this message translates to:
  /// **'Restore defaults'**
  String get settingsArtistSplitReset;

  /// No description provided for @settingsArtistSplitResetIsDefault.
  ///
  /// In en, this message translates to:
  /// **'Already the default'**
  String get settingsArtistSplitResetIsDefault;

  /// No description provided for @settingsArtistSplitResetTo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 separator} other{{count} separators}}, “{names}”'**
  String settingsArtistSplitResetTo(int count, String names);

  /// No description provided for @settingsArtistSplitResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore the default separators?'**
  String get settingsArtistSplitResetTitle;

  /// No description provided for @settingsArtistSplitResetBody.
  ///
  /// In en, this message translates to:
  /// **'The separators and the kept names go back to how they were at install. The library updates in the background.'**
  String get settingsArtistSplitResetBody;

  /// No description provided for @settingsArtistSplitResetConfirm.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get settingsArtistSplitResetConfirm;

  /// No description provided for @settingsArtistSplitAdded.
  ///
  /// In en, this message translates to:
  /// **'Added “{value}”'**
  String settingsArtistSplitAdded(String value);

  /// No description provided for @settingsArtistSplitAddedGroup.
  ///
  /// In en, this message translates to:
  /// **'Added “{value}” · add band names that contain it to Keep whole'**
  String settingsArtistSplitAddedGroup(String value);

  /// No description provided for @settingsArtistSplitRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed “{value}”'**
  String settingsArtistSplitRemoved(String value);

  /// No description provided for @settingsArtistSplitRestored.
  ///
  /// In en, this message translates to:
  /// **'Defaults restored'**
  String get settingsArtistSplitRestored;

  /// No description provided for @settingsLibraryLanguageSource.
  ///
  /// In en, this message translates to:
  /// **'Language source'**
  String get settingsLibraryLanguageSource;

  /// No description provided for @settingsLibraryLanguageSourceCaption.
  ///
  /// In en, this message translates to:
  /// **'How Hilody decides which language a song is in (Language tab).'**
  String get settingsLibraryLanguageSourceCaption;

  /// No description provided for @settingsLibraryNumberStyle.
  ///
  /// In en, this message translates to:
  /// **'Number style'**
  String get settingsLibraryNumberStyle;

  /// No description provided for @settingsLibraryNumberStyleCaption.
  ///
  /// In en, this message translates to:
  /// **'Applies to album and playlist pages and charts.'**
  String get settingsLibraryNumberStyleCaption;

  /// No description provided for @settingsLibraryNumberStyleOnCover.
  ///
  /// In en, this message translates to:
  /// **'On the cover'**
  String get settingsLibraryNumberStyleOnCover;

  /// No description provided for @settingsLibraryNumberStyleColumn.
  ///
  /// In en, this message translates to:
  /// **'Number column, no cover'**
  String get settingsLibraryNumberStyleColumn;

  /// No description provided for @settingsLibraryLanguageBoth.
  ///
  /// In en, this message translates to:
  /// **'Tag, then detection'**
  String get settingsLibraryLanguageBoth;

  /// No description provided for @settingsLibraryLanguageBothDesc.
  ///
  /// In en, this message translates to:
  /// **'Use the file\'s language tag, else guess from the title and lyrics'**
  String get settingsLibraryLanguageBothDesc;

  /// No description provided for @settingsLibraryLanguageTag.
  ///
  /// In en, this message translates to:
  /// **'Tag only'**
  String get settingsLibraryLanguageTag;

  /// No description provided for @settingsLibraryLanguageTagDesc.
  ///
  /// In en, this message translates to:
  /// **'Songs with no tag go to “Unknown”'**
  String get settingsLibraryLanguageTagDesc;

  /// No description provided for @settingsLibraryLanguageDetected.
  ///
  /// In en, this message translates to:
  /// **'Detection only'**
  String get settingsLibraryLanguageDetected;

  /// No description provided for @settingsLibraryLanguageDetectedDesc.
  ///
  /// In en, this message translates to:
  /// **'Ignore the file\'s language tag'**
  String get settingsLibraryLanguageDetectedDesc;

  /// No description provided for @settingsSeekBarFallbackRowValueBroken.
  ///
  /// In en, this message translates to:
  /// **'Use ★ {style} ({plugin} cannot be read)'**
  String settingsSeekBarFallbackRowValueBroken(String style, String plugin);

  /// No description provided for @settingsSeekBarSheetColourRow.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get settingsSeekBarSheetColourRow;

  /// No description provided for @settingsSeekBarColourMine.
  ///
  /// In en, this message translates to:
  /// **'My color'**
  String get settingsSeekBarColourMine;

  /// No description provided for @settingsSeekBarColourMineDesc.
  ///
  /// In en, this message translates to:
  /// **'Follows the Color section at the bottom of the page.'**
  String get settingsSeekBarColourMineDesc;

  /// No description provided for @settingsLibraryExcludedRescanning.
  ///
  /// In en, this message translates to:
  /// **'Excluded “{name}” · rescanning'**
  String settingsLibraryExcludedRescanning(String name);

  /// No description provided for @settingsLibraryAddedRescanning.
  ///
  /// In en, this message translates to:
  /// **'Added “{name}” · rescanning'**
  String settingsLibraryAddedRescanning(String name);

  /// No description provided for @settingsLibraryExcludedUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get settingsLibraryExcludedUndo;

  /// No description provided for @settingsPlaybackOwnVolume.
  ///
  /// In en, this message translates to:
  /// **'Hilody\'s own volume'**
  String get settingsPlaybackOwnVolume;

  /// No description provided for @settingsPlaybackOwnVolumeDesc.
  ///
  /// In en, this message translates to:
  /// **'Finer control, and other apps\' volume stays as it is. The phone\'s volume buttons still change the system volume.'**
  String get settingsPlaybackOwnVolumeDesc;

  /// No description provided for @settingsLibraryGenreSplit.
  ///
  /// In en, this message translates to:
  /// **'Split genres'**
  String get settingsLibraryGenreSplit;

  /// No description provided for @settingsGenreSplitIntro.
  ///
  /// In en, this message translates to:
  /// **'One song, several genres: Hilody splits them at these marks.'**
  String get settingsGenreSplitIntro;

  /// No description provided for @settingsGenreSplitExampleNote.
  ///
  /// In en, this message translates to:
  /// **'Adding & splits every genre that contains it — remember to add compound names (e.g. “R&B/Soul”, “Drum & Bass”) to Keep whole.'**
  String get settingsGenreSplitExampleNote;

  /// No description provided for @settingsGenreSplitKeepHint.
  ///
  /// In en, this message translates to:
  /// **'Genres that stay one tag even when they contain a separator.'**
  String get settingsGenreSplitKeepHint;

  /// No description provided for @settingsGenreSplitSeparatorInput.
  ///
  /// In en, this message translates to:
  /// **'Add a separator, e.g. “ · ”'**
  String get settingsGenreSplitSeparatorInput;

  /// No description provided for @settingsGenreSplitKeepInput.
  ///
  /// In en, this message translates to:
  /// **'Genre to keep whole, e.g. “R&B/Soul”'**
  String get settingsGenreSplitKeepInput;

  /// No description provided for @settingsGenreSplitNoSeparators.
  ///
  /// In en, this message translates to:
  /// **'No separators: genres stay as they are.'**
  String get settingsGenreSplitNoSeparators;

  /// No description provided for @settingsGenreSplitResetTo.
  ///
  /// In en, this message translates to:
  /// **'{separators, plural, =1{1 separator} other{{separators} separators}}, {keep, plural, =1{1 kept genre} other{{keep} kept genres}}'**
  String settingsGenreSplitResetTo(int separators, int keep);

  /// No description provided for @settingsGenreSplitResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore the default genre split rules?'**
  String get settingsGenreSplitResetTitle;

  /// No description provided for @settingsGenreSplitResetBody.
  ///
  /// In en, this message translates to:
  /// **'The separators and kept genres go back to how they were at install. The library updates in the background.'**
  String get settingsGenreSplitResetBody;

  /// No description provided for @settingsGenreSplitAddedGroup.
  ///
  /// In en, this message translates to:
  /// **'Added “{value}” · add compound genres that contain it to Keep whole'**
  String settingsGenreSplitAddedGroup(String value);

  /// No description provided for @settingsSplitShowMore.
  ///
  /// In en, this message translates to:
  /// **'Show more ({count} more)'**
  String settingsSplitShowMore(int count);

  /// No description provided for @settingsSplitShowLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get settingsSplitShowLess;

  /// No description provided for @settingsSplitMenuTooltip.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get settingsSplitMenuTooltip;

  /// No description provided for @settingsSplitMenuExport.
  ///
  /// In en, this message translates to:
  /// **'Export to file'**
  String get settingsSplitMenuExport;

  /// No description provided for @settingsSplitMenuExportDesc.
  ///
  /// In en, this message translates to:
  /// **'Save list to a .json file'**
  String get settingsSplitMenuExportDesc;

  /// No description provided for @settingsSplitMenuImport.
  ///
  /// In en, this message translates to:
  /// **'Import from file'**
  String get settingsSplitMenuImport;

  /// No description provided for @settingsSplitMenuImportDesc.
  ///
  /// In en, this message translates to:
  /// **'Pick a .json file (Replace or Merge)'**
  String get settingsSplitMenuImportDesc;

  /// No description provided for @settingsSplitMenuRestoreDeleted.
  ///
  /// In en, this message translates to:
  /// **'Restore deleted defaults'**
  String get settingsSplitMenuRestoreDeleted;

  /// No description provided for @settingsSplitMenuRestoreDeletedDesc.
  ///
  /// In en, this message translates to:
  /// **'Re-add removed default entries, keeping yours'**
  String get settingsSplitMenuRestoreDeletedDesc;

  /// No description provided for @settingsSplitMenuClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get settingsSplitMenuClearAll;

  /// No description provided for @settingsSplitMenuClearAllDesc.
  ///
  /// In en, this message translates to:
  /// **'Remove all separators and Keep whole entries'**
  String get settingsSplitMenuClearAllDesc;

  /// No description provided for @settingsSplitJsonFileTypes.
  ///
  /// In en, this message translates to:
  /// **'JSON files'**
  String get settingsSplitJsonFileTypes;

  /// No description provided for @settingsSplitExported.
  ///
  /// In en, this message translates to:
  /// **'Exported {fileName}'**
  String settingsSplitExported(String fileName);

  /// No description provided for @settingsSplitExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not export split rules'**
  String get settingsSplitExportFailed;

  /// No description provided for @settingsSplitImportArtistTitle.
  ///
  /// In en, this message translates to:
  /// **'Import artist split rules'**
  String get settingsSplitImportArtistTitle;

  /// No description provided for @settingsSplitImportGenreTitle.
  ///
  /// In en, this message translates to:
  /// **'Import genre split rules'**
  String get settingsSplitImportGenreTitle;

  /// No description provided for @settingsSplitImportFile.
  ///
  /// In en, this message translates to:
  /// **'File: {fileName}'**
  String settingsSplitImportFile(String fileName);

  /// No description provided for @settingsSplitImportMerge.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get settingsSplitImportMerge;

  /// No description provided for @settingsSplitImportMergeDesc.
  ///
  /// In en, this message translates to:
  /// **'Add new entries to the current list without removing existing ones'**
  String get settingsSplitImportMergeDesc;

  /// No description provided for @settingsSplitImportReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace all'**
  String get settingsSplitImportReplace;

  /// No description provided for @settingsSplitImportReplaceDesc.
  ///
  /// In en, this message translates to:
  /// **'Clear the current list and replace it with the imported file'**
  String get settingsSplitImportReplaceDesc;

  /// No description provided for @settingsSplitImportPreviewMerge.
  ///
  /// In en, this message translates to:
  /// **'+{added} new · {existing} existing · {dropped} skipped'**
  String settingsSplitImportPreviewMerge(int added, int existing, int dropped);

  /// No description provided for @settingsSplitImportPreviewReplace.
  ///
  /// In en, this message translates to:
  /// **'{total, plural, =1{Replace with 1 entry} other{Replace with {total} entries}} · {dropped} skipped'**
  String settingsSplitImportPreviewReplace(int total, int dropped);

  /// No description provided for @settingsSplitImportLimitsNote.
  ///
  /// In en, this message translates to:
  /// **'Empty, too-long, or over-limit (64 / 1,000) entries are skipped.'**
  String get settingsSplitImportLimitsNote;

  /// No description provided for @settingsSplitImportSingleCharWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning: single-character separator ({chars}) may split inside ordinary words.'**
  String settingsSplitImportSingleCharWarning(String chars);

  /// No description provided for @settingsSplitImportApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get settingsSplitImportApply;

  /// No description provided for @settingsSplitImported.
  ///
  /// In en, this message translates to:
  /// **'Imported split rules · library updating in the background'**
  String get settingsSplitImported;

  /// No description provided for @settingsSplitImportTooLarge.
  ///
  /// In en, this message translates to:
  /// **'File is too large (maximum 1 MB)'**
  String get settingsSplitImportTooLarge;

  /// No description provided for @settingsSplitImportInvalid.
  ///
  /// In en, this message translates to:
  /// **'Not a valid Hilody split-rules file'**
  String get settingsSplitImportInvalid;

  /// No description provided for @settingsSplitImportEmptySection.
  ///
  /// In en, this message translates to:
  /// **'File has no rules for this page'**
  String get settingsSplitImportEmptySection;

  /// No description provided for @settingsSplitImportFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read the selected file'**
  String get settingsSplitImportFailed;

  /// No description provided for @settingsSplitRestoredDeleted.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Restored 1 deleted default} other{Restored {count} deleted defaults}}'**
  String settingsSplitRestoredDeleted(int count);

  /// No description provided for @settingsSplitNoDeletedDefaults.
  ///
  /// In en, this message translates to:
  /// **'No default entries were deleted'**
  String get settingsSplitNoDeletedDefaults;

  /// No description provided for @settingsSplitClearArtistTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear all artist split rules?'**
  String get settingsSplitClearArtistTitle;

  /// No description provided for @settingsSplitClearArtistBody.
  ///
  /// In en, this message translates to:
  /// **'All separators and Keep whole entries will be removed. Without separators, artist names stay exactly as written in tags.\n\nYou can tap Undo right after; the library only rescans after the banner closes.'**
  String get settingsSplitClearArtistBody;

  /// No description provided for @settingsSplitClearGenreTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear all genre split rules?'**
  String get settingsSplitClearGenreTitle;

  /// No description provided for @settingsSplitClearGenreBody.
  ///
  /// In en, this message translates to:
  /// **'All separators and Keep whole entries will be removed. Without separators, genres stay exactly as written in tags.\n\nYou can tap Undo right after; the library only rescans after the banner closes.'**
  String get settingsSplitClearGenreBody;

  /// No description provided for @settingsSplitClearConfirm.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get settingsSplitClearConfirm;

  /// No description provided for @settingsSplitCleared.
  ///
  /// In en, this message translates to:
  /// **'Cleared all split rules'**
  String get settingsSplitCleared;

  /// No description provided for @settingsSplitUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get settingsSplitUndo;

  /// No description provided for @settingsAlbumGroupingValueArtist.
  ///
  /// In en, this message translates to:
  /// **'Album artist'**
  String get settingsAlbumGroupingValueArtist;

  /// No description provided for @settingsAlbumGroupingValueYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get settingsAlbumGroupingValueYear;

  /// No description provided for @settingsAlbumGroupingValueArtistYear.
  ///
  /// In en, this message translates to:
  /// **'Album artist · Year'**
  String get settingsAlbumGroupingValueArtistYear;

  /// No description provided for @settingsAlbumGroupingValueTitleOnly.
  ///
  /// In en, this message translates to:
  /// **'Album title only'**
  String get settingsAlbumGroupingValueTitleOnly;

  /// No description provided for @settingsAlbumGroupingIntro.
  ///
  /// In en, this message translates to:
  /// **'Songs with the same album title form one album. Turn on extra rules below to separate releases that share a title.'**
  String get settingsAlbumGroupingIntro;

  /// No description provided for @settingsAlbumGroupingSection.
  ///
  /// In en, this message translates to:
  /// **'Split by'**
  String get settingsAlbumGroupingSection;

  /// No description provided for @settingsAlbumGroupingSectionHint.
  ///
  /// In en, this message translates to:
  /// **'MusicBrainz release IDs in tags are always used automatically when present. Changes apply in the background without re-reading tags from files.'**
  String get settingsAlbumGroupingSectionHint;

  /// No description provided for @settingsAlbumGroupingByArtist.
  ///
  /// In en, this message translates to:
  /// **'Split by album artist'**
  String get settingsAlbumGroupingByArtist;

  /// No description provided for @settingsAlbumGroupingByArtistDesc.
  ///
  /// In en, this message translates to:
  /// **'Separate albums with the same title and different album artists. Albums missing album artist with multiple artists in one folder still group as Various Artists.'**
  String get settingsAlbumGroupingByArtistDesc;

  /// No description provided for @settingsAlbumGroupingByYear.
  ///
  /// In en, this message translates to:
  /// **'Split by year'**
  String get settingsAlbumGroupingByYear;

  /// No description provided for @settingsAlbumGroupingByYearDesc.
  ///
  /// In en, this message translates to:
  /// **'Separate albums with the same title released in different years (e.g. original and reissue).'**
  String get settingsAlbumGroupingByYearDesc;

  /// No description provided for @settingsAlbumGroupingRegroup.
  ///
  /// In en, this message translates to:
  /// **'Regroup albums'**
  String get settingsAlbumGroupingRegroup;

  /// No description provided for @settingsAlbumGroupingRegroupDesc.
  ///
  /// In en, this message translates to:
  /// **'Rebuild album groups from stored data without re-reading tags'**
  String get settingsAlbumGroupingRegroupDesc;

  /// No description provided for @settingsAlbumGroupingUpdated.
  ///
  /// In en, this message translates to:
  /// **'Album grouping updated · library updating in the background'**
  String get settingsAlbumGroupingUpdated;

  /// No description provided for @settingsAlbumGroupingRegrouping.
  ///
  /// In en, this message translates to:
  /// **'Updating album grouping in the background (without re-reading tags)'**
  String get settingsAlbumGroupingRegrouping;

  /// No description provided for @settingsLibraryRemovedNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get settingsLibraryRemovedNone;

  /// No description provided for @settingsLibraryRemovedIntro.
  ///
  /// In en, this message translates to:
  /// **'These songs do not appear in the library, even after a rescan. The files stay on your device.'**
  String get settingsLibraryRemovedIntro;

  /// No description provided for @settingsLibraryRemovedEmpty.
  ///
  /// In en, this message translates to:
  /// **'No removed songs. Remove a song from the ⋮ menu › Remove from library.'**
  String get settingsLibraryRemovedEmpty;

  /// No description provided for @settingsLibraryRemovedRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get settingsLibraryRemovedRestore;

  /// No description provided for @settingsLibraryRemovedRestoreLabel.
  ///
  /// In en, this message translates to:
  /// **'Restore “{title}”'**
  String settingsLibraryRemovedRestoreLabel(String title);

  /// No description provided for @settingsLibraryRemovedRestoreAll.
  ///
  /// In en, this message translates to:
  /// **'Restore all'**
  String get settingsLibraryRemovedRestoreAll;

  /// No description provided for @settingsLibraryRemovedRestoreAllNote.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song back to the library} other{{count} songs back to the library}}'**
  String settingsLibraryRemovedRestoreAllNote(int count);

  /// No description provided for @settingsLibraryRemovedRestored.
  ///
  /// In en, this message translates to:
  /// **'“{title}” is back in the library'**
  String settingsLibraryRemovedRestored(String title);

  /// No description provided for @settingsLibraryRemovedRestoredAll.
  ///
  /// In en, this message translates to:
  /// **'Restored all songs'**
  String get settingsLibraryRemovedRestoredAll;

  /// No description provided for @settingsLibraryRemovedRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not restore'**
  String get settingsLibraryRemovedRestoreFailed;

  /// No description provided for @settingsDataTitle.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get settingsDataTitle;

  /// No description provided for @settingsDataMeasuring.
  ///
  /// In en, this message translates to:
  /// **'Calculating…'**
  String get settingsDataMeasuring;

  /// No description provided for @settingsDataClearing.
  ///
  /// In en, this message translates to:
  /// **'Clearing…'**
  String get settingsDataClearing;

  /// No description provided for @settingsDataClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get settingsDataClear;

  /// No description provided for @settingsDataCleared.
  ///
  /// In en, this message translates to:
  /// **'Cleared'**
  String get settingsDataCleared;

  /// No description provided for @settingsDataError.
  ///
  /// In en, this message translates to:
  /// **'Not everything was cleared. Try again.'**
  String get settingsDataError;

  /// No description provided for @settingsDataUnknown.
  ///
  /// In en, this message translates to:
  /// **'Size unavailable'**
  String get settingsDataUnknown;

  /// Settings, Library: section of the song info plugins
  ///
  /// In en, this message translates to:
  /// **'Song info sources'**
  String get settingsSongSources;

  /// No description provided for @settingsSongSourcesHint.
  ///
  /// In en, this message translates to:
  /// **'When looking up song info, Hilody asks every installed source and you pick the right result. To remove a source, uninstall it on its plugin page.'**
  String get settingsSongSourcesHint;

  /// No description provided for @settingsSongSourcesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No installed plugin can find song info.'**
  String get settingsSongSourcesEmpty;

  /// No description provided for @settingsSongSourceAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a song info source'**
  String get settingsSongSourceAdd;

  /// No description provided for @settingsSourcesCountProblems.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 source} other{{count} sources}} · {problems} need attention'**
  String settingsSourcesCountProblems(int count, int problems);

  /// No description provided for @settingsSourcesShowAll.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Show 1 source} other{Show all {count} sources}}'**
  String settingsSourcesShowAll(int count);

  /// No description provided for @settingsSourcesShowLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get settingsSourcesShowLess;

  /// No description provided for @settingsSourcesLoading.
  ///
  /// In en, this message translates to:
  /// **'Reading installed plugins…'**
  String get settingsSourcesLoading;

  /// No description provided for @settingsDataCacheSection.
  ///
  /// In en, this message translates to:
  /// **'Cache'**
  String get settingsDataCacheSection;

  /// No description provided for @settingsDataCacheHint.
  ///
  /// In en, this message translates to:
  /// **'Safe to clear: Hilody makes or downloads them again when needed. Dictionaries you download again yourself, in the lyrics settings.'**
  String get settingsDataCacheHint;

  /// No description provided for @settingsDataReadings.
  ///
  /// In en, this message translates to:
  /// **'Transliterations'**
  String get settingsDataReadings;

  /// No description provided for @settingsDataReadingsDesc.
  ///
  /// In en, this message translates to:
  /// **'Ones made on this device come back with the lyrics'**
  String get settingsDataReadingsDesc;

  /// No description provided for @settingsDataReadingsMessage.
  ///
  /// In en, this message translates to:
  /// **'Transliterations made on this device are made again when lyrics are shown. Ones from a plugin come back only when the lyrics are looked up again, and ones made by AI may cost money.'**
  String get settingsDataReadingsMessage;

  /// No description provided for @settingsDataWaveforms.
  ///
  /// In en, this message translates to:
  /// **'Waveforms'**
  String get settingsDataWaveforms;

  /// No description provided for @settingsDataWaveformsDesc.
  ///
  /// In en, this message translates to:
  /// **'Made again when you play'**
  String get settingsDataWaveformsDesc;

  /// No description provided for @settingsDataWaveformsClear.
  ///
  /// In en, this message translates to:
  /// **'Clear waveforms'**
  String get settingsDataWaveformsClear;

  /// No description provided for @settingsDataWaveformsTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear waveforms?'**
  String get settingsDataWaveformsTitle;

  /// No description provided for @settingsDataWaveformsMessage.
  ///
  /// In en, this message translates to:
  /// **'Each song\'s waveform is made again when you play it.'**
  String get settingsDataWaveformsMessage;

  /// No description provided for @settingsDataLyrics.
  ///
  /// In en, this message translates to:
  /// **'Downloaded lyrics'**
  String get settingsDataLyrics;

  /// No description provided for @settingsDataLyricsDesc.
  ///
  /// In en, this message translates to:
  /// **'Lyrics you chose to keep stay'**
  String get settingsDataLyricsDesc;

  /// No description provided for @settingsDataLyricsClear.
  ///
  /// In en, this message translates to:
  /// **'Clear downloaded lyrics'**
  String get settingsDataLyricsClear;

  /// No description provided for @settingsDataLyricsTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear downloaded lyrics?'**
  String get settingsDataLyricsTitle;

  /// No description provided for @settingsDataLyricsMessage.
  ///
  /// In en, this message translates to:
  /// **'Lyrics are looked up again when you open a song. Lyrics you chose to keep are not lost.'**
  String get settingsDataLyricsMessage;

  /// No description provided for @settingsDataTranslations.
  ///
  /// In en, this message translates to:
  /// **'Lyrics translations'**
  String get settingsDataTranslations;

  /// No description provided for @settingsDataTranslationsDesc.
  ///
  /// In en, this message translates to:
  /// **'Translating again may use AI calls'**
  String get settingsDataTranslationsDesc;

  /// No description provided for @settingsDataTranslationsClear.
  ///
  /// In en, this message translates to:
  /// **'Clear lyrics translations'**
  String get settingsDataTranslationsClear;

  /// No description provided for @settingsDataTranslationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear lyrics translations?'**
  String get settingsDataTranslationsTitle;

  /// No description provided for @settingsDataTranslationsMessage.
  ///
  /// In en, this message translates to:
  /// **'Translated songs need translating again. With an AI service that may cost money.'**
  String get settingsDataTranslationsMessage;

  /// No description provided for @settingsDataLogs.
  ///
  /// In en, this message translates to:
  /// **'Plugin logs'**
  String get settingsDataLogs;

  /// No description provided for @settingsDataLogsDesc.
  ///
  /// In en, this message translates to:
  /// **'Used when reporting a plugin problem'**
  String get settingsDataLogsDesc;

  /// No description provided for @settingsDataLogsClear.
  ///
  /// In en, this message translates to:
  /// **'Clear plugin logs'**
  String get settingsDataLogsClear;

  /// No description provided for @settingsDataLogsTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear plugin logs?'**
  String get settingsDataLogsTitle;

  /// No description provided for @settingsDataLogsMessage.
  ///
  /// In en, this message translates to:
  /// **'Earlier plugin runs will no longer be in the log.'**
  String get settingsDataLogsMessage;

  /// No description provided for @settingsDataDictionaries.
  ///
  /// In en, this message translates to:
  /// **'Downloaded dictionaries'**
  String get settingsDataDictionaries;

  /// No description provided for @settingsDataDictionariesDesc.
  ///
  /// In en, this message translates to:
  /// **'For transliteration on this device'**
  String get settingsDataDictionariesDesc;

  /// No description provided for @settingsDataDictionariesClear.
  ///
  /// In en, this message translates to:
  /// **'Clear downloaded dictionaries'**
  String get settingsDataDictionariesClear;

  /// No description provided for @settingsDataDictionariesTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear downloaded dictionaries?'**
  String get settingsDataDictionariesTitle;

  /// No description provided for @settingsDataDictionariesMessage.
  ///
  /// In en, this message translates to:
  /// **'Transliteration that needs them stops until you download them again in the lyrics settings.'**
  String get settingsDataDictionariesMessage;

  /// No description provided for @settingsDataCovers.
  ///
  /// In en, this message translates to:
  /// **'Covers from your music'**
  String get settingsDataCovers;

  /// No description provided for @settingsDataCoversDesc.
  ///
  /// In en, this message translates to:
  /// **'Made or downloaded again when needed'**
  String get settingsDataCoversDesc;

  /// No description provided for @settingsDataCoversScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning: can be cleared when the scan ends'**
  String get settingsDataCoversScanning;

  /// No description provided for @settingsDataCoversClear.
  ///
  /// In en, this message translates to:
  /// **'Clear covers from your music'**
  String get settingsDataCoversClear;

  /// No description provided for @settingsDataCoversTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear covers from your music?'**
  String get settingsDataCoversTitle;

  /// No description provided for @settingsDataCoversMessage.
  ///
  /// In en, this message translates to:
  /// **'Covers of music on this device are made again right away by a scan. Covers of cloud music are downloaded again when needed.'**
  String get settingsDataCoversMessage;

  /// No description provided for @settingsDataOnlineCovers.
  ///
  /// In en, this message translates to:
  /// **'Online covers'**
  String get settingsDataOnlineCovers;

  /// No description provided for @settingsDataOnlineCoversDesc.
  ///
  /// In en, this message translates to:
  /// **'Downloaded again when needed'**
  String get settingsDataOnlineCoversDesc;

  /// No description provided for @settingsDataOnlineCoversKept.
  ///
  /// In en, this message translates to:
  /// **'Covers in use were kept. Restart the app to clear them.'**
  String get settingsDataOnlineCoversKept;

  /// No description provided for @settingsDataOnlineCoversClear.
  ///
  /// In en, this message translates to:
  /// **'Clear online covers'**
  String get settingsDataOnlineCoversClear;

  /// No description provided for @settingsDataOnlineCoversTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear online covers?'**
  String get settingsDataOnlineCoversTitle;

  /// No description provided for @settingsDataOnlineCoversMessage.
  ///
  /// In en, this message translates to:
  /// **'Covers of online songs are downloaded again when you open them. Those from a removed plugin come back only after you install it again.'**
  String get settingsDataOnlineCoversMessage;

  /// No description provided for @settingsDataYoursSection.
  ///
  /// In en, this message translates to:
  /// **'Your data'**
  String get settingsDataYoursSection;

  /// No description provided for @settingsDataYoursHint.
  ///
  /// In en, this message translates to:
  /// **'Things you made or kept. Once deleted they are gone.'**
  String get settingsDataYoursHint;

  /// No description provided for @settingsDataCustomCovers.
  ///
  /// In en, this message translates to:
  /// **'Covers you chose'**
  String get settingsDataCustomCovers;

  /// No description provided for @settingsDataCustomCoversDesc.
  ///
  /// In en, this message translates to:
  /// **'Of albums, artists and playlists'**
  String get settingsDataCustomCoversDesc;

  /// No description provided for @settingsDataCustomCoversClear.
  ///
  /// In en, this message translates to:
  /// **'Delete covers you chose'**
  String get settingsDataCustomCoversClear;

  /// No description provided for @settingsDataCustomCoversTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete covers you chose?'**
  String get settingsDataCustomCoversTitle;

  /// No description provided for @settingsDataCustomCoversMessage.
  ///
  /// In en, this message translates to:
  /// **'The covers you chose for albums, artists and playlists are lost and the automatic ones come back. This cannot be undone.'**
  String get settingsDataCustomCoversMessage;

  /// No description provided for @settingsDataLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library, playlists, listening history'**
  String get settingsDataLibrary;

  /// No description provided for @settingsDataLibraryDesc.
  ///
  /// In en, this message translates to:
  /// **'Not cleared here'**
  String get settingsDataLibraryDesc;

  /// No description provided for @settingsDataTotal.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get settingsDataTotal;

  /// No description provided for @settingsDataEstimate.
  ///
  /// In en, this message translates to:
  /// **'Estimate'**
  String get settingsDataEstimate;

  /// No description provided for @settingsDataEstimateOffline.
  ///
  /// In en, this message translates to:
  /// **'Estimate. Songs kept offline are under Library › Offline'**
  String get settingsDataEstimateOffline;

  /// No description provided for @settingsDataFilesSection.
  ///
  /// In en, this message translates to:
  /// **'Music files'**
  String get settingsDataFilesSection;

  /// No description provided for @settingsUnreadableTitle.
  ///
  /// In en, this message translates to:
  /// **'Unreadable files'**
  String get settingsUnreadableTitle;

  /// No description provided for @settingsUnreadableCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No files} =1{1 file} other{{count} files}}'**
  String settingsUnreadableCount(int count);

  /// No description provided for @settingsUnreadableFoldersCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 folder cannot be opened} other{{count} folders cannot be opened}}'**
  String settingsUnreadableFoldersCount(int count);

  /// No description provided for @settingsUnreadableNote.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This file is still where it was. Replace a damaged file, then scan again.} other{These files are still where they were. Replace damaged files, then scan again.}}'**
  String settingsUnreadableNote(int count);

  /// No description provided for @settingsUnreadableRescan.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get settingsUnreadableRescan;

  /// No description provided for @settingsUnreadableScanning.
  ///
  /// In en, this message translates to:
  /// **'Scanning again'**
  String get settingsUnreadableScanning;

  /// No description provided for @settingsUnreadableScanningDesc.
  ///
  /// In en, this message translates to:
  /// **'The list updates when the scan ends'**
  String get settingsUnreadableScanningDesc;

  /// No description provided for @settingsUnreadableNone.
  ///
  /// In en, this message translates to:
  /// **'Every music file could be read.'**
  String get settingsUnreadableNone;

  /// No description provided for @settingsUnreadableFolders.
  ///
  /// In en, this message translates to:
  /// **'Folders that cannot be opened'**
  String get settingsUnreadableFolders;

  /// No description provided for @settingsUnreadableFoldersHint.
  ///
  /// In en, this message translates to:
  /// **'Songs in them stay as they were after the last scan.'**
  String get settingsUnreadableFoldersHint;

  /// No description provided for @settingsUnreadableBroken.
  ///
  /// In en, this message translates to:
  /// **'Damaged or not fully copied'**
  String get settingsUnreadableBroken;

  /// No description provided for @settingsUnreadableBrokenHint.
  ///
  /// In en, this message translates to:
  /// **'Their tags could not be read, so the title, artist or album may be missing.'**
  String get settingsUnreadableBrokenHint;

  /// No description provided for @settingsUnreadableCover.
  ///
  /// In en, this message translates to:
  /// **'Cover could not be read'**
  String get settingsUnreadableCover;

  /// No description provided for @settingsUnreadableCoverHint.
  ///
  /// In en, this message translates to:
  /// **'The songs still play.'**
  String get settingsUnreadableCoverHint;

  /// No description provided for @settingsUnreadableTransient.
  ///
  /// In en, this message translates to:
  /// **'Passing errors in the last scan'**
  String get settingsUnreadableTransient;

  /// No description provided for @settingsUnreadableTransientHint.
  ///
  /// In en, this message translates to:
  /// **'Hilody tries again in the next scan.'**
  String get settingsUnreadableTransientHint;

  /// No description provided for @settingsUnreadableSkipped.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more file could not be read this time and keeps what was known} other{{count} more files could not be read this time and keep what was known}}'**
  String settingsUnreadableSkipped(int count);

  /// No description provided for @settingsUnreadableMore.
  ///
  /// In en, this message translates to:
  /// **'Show more ({count} left)'**
  String settingsUnreadableMore(int count);

  /// No description provided for @settingsUnreadableGroup.
  ///
  /// In en, this message translates to:
  /// **'{title} · {count}'**
  String settingsUnreadableGroup(String title, int count);

  /// No description provided for @settingsBackupSection.
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get settingsBackupSection;

  /// No description provided for @settingsBackupExport.
  ///
  /// In en, this message translates to:
  /// **'Export to a file'**
  String get settingsBackupExport;

  /// No description provided for @settingsBackupExportDesc.
  ///
  /// In en, this message translates to:
  /// **'Playlists, listening history, your edits and settings in one file'**
  String get settingsBackupExportDesc;

  /// No description provided for @settingsBackupChoose.
  ///
  /// In en, this message translates to:
  /// **'Pick what to export'**
  String get settingsBackupChoose;

  /// No description provided for @settingsBackupPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Playlists and Favorites'**
  String get settingsBackupPlaylists;

  /// No description provided for @settingsBackupPlaylistsCount.
  ///
  /// In en, this message translates to:
  /// **'{playlists, plural, =1{1 playlist} other{{playlists} playlists}}, {favorites, plural, =1{1 favorite song} other{{favorites} favorite songs}}, {saved, plural, =1{1 saved online album or playlist} other{{saved} saved online albums and playlists}}, {library, plural, =1{1 online song in the Library} other{{library} online songs in the Library}}'**
  String settingsBackupPlaylistsCount(
    int playlists,
    int favorites,
    int saved,
    int library,
  );

  /// No description provided for @settingsBackupHistory.
  ///
  /// In en, this message translates to:
  /// **'Listening history'**
  String get settingsBackupHistory;

  /// No description provided for @settingsBackupHistoryCount.
  ///
  /// In en, this message translates to:
  /// **'{plays, plural, =1{1 play} other{{plays} plays}}'**
  String settingsBackupHistoryCount(int plays);

  /// No description provided for @settingsBackupEdits.
  ///
  /// In en, this message translates to:
  /// **'My edits'**
  String get settingsBackupEdits;

  /// No description provided for @settingsBackupEditsDesc.
  ///
  /// In en, this message translates to:
  /// **'Tags, lyrics, chosen covers, excluded songs'**
  String get settingsBackupEditsDesc;

  /// No description provided for @settingsBackupSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsBackupSettings;

  /// No description provided for @settingsBackupSettingsDesc.
  ///
  /// In en, this message translates to:
  /// **'App settings, AI instructions and skills, lists of plugins and accounts'**
  String get settingsBackupSettingsDesc;

  /// No description provided for @settingsBackupCountFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not count'**
  String get settingsBackupCountFailed;

  /// No description provided for @settingsBackupContents.
  ///
  /// In en, this message translates to:
  /// **'The file holds song names. Cloud songs come with the server address and user name. Songs on this device come with folder paths.'**
  String get settingsBackupContents;

  /// No description provided for @settingsBackupSettingsContents.
  ///
  /// In en, this message translates to:
  /// **'Settings come with the server addresses and user names of your cloud accounts, repository addresses and the AI instructions you wrote.'**
  String get settingsBackupSettingsContents;

  /// No description provided for @settingsBackupNoAudio.
  ///
  /// In en, this message translates to:
  /// **'Music files and songs kept offline are not included.'**
  String get settingsBackupNoAudio;

  /// No description provided for @settingsBackupStart.
  ///
  /// In en, this message translates to:
  /// **'Export…'**
  String get settingsBackupStart;

  /// No description provided for @settingsBackupRunning.
  ///
  /// In en, this message translates to:
  /// **'Exporting'**
  String get settingsBackupRunning;

  /// No description provided for @settingsBackupWriting.
  ///
  /// In en, this message translates to:
  /// **'Writing the file'**
  String get settingsBackupWriting;

  /// No description provided for @settingsBackupCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get settingsBackupCancel;

  /// No description provided for @settingsBackupCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled, no file was saved'**
  String get settingsBackupCancelled;

  /// No description provided for @settingsBackupSaved.
  ///
  /// In en, this message translates to:
  /// **'Backup saved'**
  String get settingsBackupSaved;

  /// No description provided for @settingsBackupDropped.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 item could not be read and was left out.} other{{n} items could not be read and were left out.}}'**
  String settingsBackupDropped(int n);

  /// No description provided for @settingsBackupDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get settingsBackupDone;

  /// No description provided for @settingsBackupError.
  ///
  /// In en, this message translates to:
  /// **'Could not export. Try again.'**
  String get settingsBackupError;

  /// No description provided for @settingsBackupWriteError.
  ///
  /// In en, this message translates to:
  /// **'Could not write the file to the chosen place. Choose another place and export again.'**
  String get settingsBackupWriteError;

  /// No description provided for @settingsBackupSpaceError.
  ///
  /// In en, this message translates to:
  /// **'Not enough free space to export. Free some up and try again.'**
  String get settingsBackupSpaceError;

  /// No description provided for @settingsBackupBrokenError.
  ///
  /// In en, this message translates to:
  /// **'The file at the place you chose is damaged. Delete {file}, then export again.'**
  String settingsBackupBrokenError(String file);

  /// No description provided for @settingsBackupTooLargeError.
  ///
  /// In en, this message translates to:
  /// **'The backup is larger than 512 MB, so it was not exported. Leave out a part and export again.'**
  String get settingsBackupTooLargeError;

  /// No description provided for @settingsImport.
  ///
  /// In en, this message translates to:
  /// **'Import from a file'**
  String get settingsImport;

  /// No description provided for @settingsImportDesc.
  ///
  /// In en, this message translates to:
  /// **'Adds to what is here, removes nothing'**
  String get settingsImportDesc;

  /// No description provided for @settingsImportReading.
  ///
  /// In en, this message translates to:
  /// **'Reading the file'**
  String get settingsImportReading;

  /// No description provided for @settingsImportRunning.
  ///
  /// In en, this message translates to:
  /// **'Importing'**
  String get settingsImportRunning;

  /// No description provided for @settingsImportKeepUsing.
  ///
  /// In en, this message translates to:
  /// **'You can keep listening and using the app'**
  String get settingsImportKeepUsing;

  /// No description provided for @settingsImportCreated.
  ///
  /// In en, this message translates to:
  /// **'Made on {date}'**
  String settingsImportCreated(String date);

  /// No description provided for @settingsImportHolds.
  ///
  /// In en, this message translates to:
  /// **'In the file'**
  String get settingsImportHolds;

  /// No description provided for @settingsImportPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get settingsImportPlaylists;

  /// No description provided for @settingsImportFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favorite songs'**
  String get settingsImportFavorites;

  /// No description provided for @settingsImportPlays.
  ///
  /// In en, this message translates to:
  /// **'Plays'**
  String get settingsImportPlays;

  /// No description provided for @settingsImportNote.
  ///
  /// In en, this message translates to:
  /// **'Importing only adds: nothing here is removed, and the same file twice adds nothing twice.'**
  String get settingsImportNote;

  /// No description provided for @settingsImportStart.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get settingsImportStart;

  /// No description provided for @settingsImportWaitExport.
  ///
  /// In en, this message translates to:
  /// **'An export is running. Import when it is done.'**
  String get settingsImportWaitExport;

  /// No description provided for @settingsBackupWaitImport.
  ///
  /// In en, this message translates to:
  /// **'An import is running. Export when it is done.'**
  String get settingsBackupWaitImport;

  /// No description provided for @settingsImportChooseOther.
  ///
  /// In en, this message translates to:
  /// **'Choose another'**
  String get settingsImportChooseOther;

  /// No description provided for @settingsImportDamagedTitle.
  ///
  /// In en, this message translates to:
  /// **'This file cannot be read'**
  String get settingsImportDamagedTitle;

  /// No description provided for @settingsImportDamaged.
  ///
  /// In en, this message translates to:
  /// **'The file is damaged or was not copied completely. Nothing on this device changed.'**
  String get settingsImportDamaged;

  /// No description provided for @settingsImportNewerTitle.
  ///
  /// In en, this message translates to:
  /// **'This file is from a newer Hilody'**
  String get settingsImportNewerTitle;

  /// No description provided for @settingsImportNewer.
  ///
  /// In en, this message translates to:
  /// **'Update Hilody and import it again. Nothing on this device changed.'**
  String get settingsImportNewer;

  /// No description provided for @settingsImportTooLargeTitle.
  ///
  /// In en, this message translates to:
  /// **'The file is too large'**
  String get settingsImportTooLargeTitle;

  /// No description provided for @settingsImportTooLarge.
  ///
  /// In en, this message translates to:
  /// **'A Hilody backup is never over 512 MB. You may have picked the wrong file.'**
  String get settingsImportTooLarge;

  /// No description provided for @settingsImportNoDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open the file picker'**
  String get settingsImportNoDialogTitle;

  /// No description provided for @settingsImportNoDialog.
  ///
  /// In en, this message translates to:
  /// **'Try again. Nothing on this device changed.'**
  String get settingsImportNoDialog;

  /// No description provided for @settingsImportUnreadableTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not read the file'**
  String get settingsImportUnreadableTitle;

  /// No description provided for @settingsImportUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Check the free space and pick it again. Nothing on this device changed.'**
  String get settingsImportUnreadable;

  /// No description provided for @settingsImportNotBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'This is not a Hilody backup'**
  String get settingsImportNotBackupTitle;

  /// No description provided for @settingsImportNotBackup.
  ///
  /// In en, this message translates to:
  /// **'Pick a file whose name starts with hilody-backup.'**
  String get settingsImportNotBackup;

  /// No description provided for @settingsImportFailed.
  ///
  /// In en, this message translates to:
  /// **'The import did not work. Your data is as it was.'**
  String get settingsImportFailed;

  /// No description provided for @settingsImportDone.
  ///
  /// In en, this message translates to:
  /// **'Import finished'**
  String get settingsImportDone;

  /// No description provided for @settingsImportDonePlaylists.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 playlist} other{{n} playlists}}'**
  String settingsImportDonePlaylists(int n);

  /// No description provided for @settingsImportDoneFavorites.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 favorite song} other{{n} favorite songs}}'**
  String settingsImportDoneFavorites(int n);

  /// No description provided for @settingsImportDonePlays.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 play} other{{n} plays}}'**
  String settingsImportDonePlays(int n);

  /// No description provided for @settingsImportNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing new'**
  String get settingsImportNothing;

  /// No description provided for @settingsImportNothingDesc.
  ///
  /// In en, this message translates to:
  /// **'Nothing to add to this device'**
  String get settingsImportNothingDesc;

  /// No description provided for @settingsImportPartial.
  ///
  /// In en, this message translates to:
  /// **'Imported, but not all of it'**
  String get settingsImportPartial;

  /// No description provided for @settingsImportPartialDesc.
  ///
  /// In en, this message translates to:
  /// **'Part of it failed. Import the file again to finish.'**
  String get settingsImportPartialDesc;

  /// No description provided for @settingsImportPending.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 item waiting for its song} other{{n} items waiting for their songs}}'**
  String settingsImportPending(int n);

  /// No description provided for @settingsImportPendingDesc.
  ///
  /// In en, this message translates to:
  /// **'Added when a scan finds the song, or when you add the account again'**
  String get settingsImportPendingDesc;

  /// No description provided for @settingsImportPendingDrop.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get settingsImportPendingDrop;

  /// No description provided for @settingsImportPendingDropLabel.
  ///
  /// In en, this message translates to:
  /// **'Discard waiting items'**
  String get settingsImportPendingDropLabel;

  /// No description provided for @settingsImportPendingDropTitle.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{Discard 1 waiting item?} other{Discard {n} waiting items?}}'**
  String settingsImportPendingDropTitle(int n);

  /// No description provided for @settingsImportPendingDropMessage.
  ///
  /// In en, this message translates to:
  /// **'Plays, Favorites, playlist songs, saved albums and edits still waiting will no longer be added.\n\nImport the backup file again to get them back.'**
  String get settingsImportPendingDropMessage;

  /// No description provided for @settingsImportPendingDropped.
  ///
  /// In en, this message translates to:
  /// **'Waiting items discarded'**
  String get settingsImportPendingDropped;

  /// No description provided for @settingsImportPendingKeepFile.
  ///
  /// In en, this message translates to:
  /// **'Added when a scan finds the song or when you add the account again. Keep this file until nothing is waiting'**
  String get settingsImportPendingKeepFile;

  /// No description provided for @settingsImportInvalid.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 item left out} other{{n} items left out}}'**
  String settingsImportInvalid(int n);

  /// No description provided for @settingsImportInvalidDesc.
  ///
  /// In en, this message translates to:
  /// **'That data in the file is not valid'**
  String get settingsImportInvalidDesc;

  /// No description provided for @settingsImportEditedSongs.
  ///
  /// In en, this message translates to:
  /// **'Songs with edited tags or lyrics'**
  String get settingsImportEditedSongs;

  /// No description provided for @settingsImportCovers.
  ///
  /// In en, this message translates to:
  /// **'Cover images you chose'**
  String get settingsImportCovers;

  /// No description provided for @settingsImportChooseMore.
  ///
  /// In en, this message translates to:
  /// **'Also import'**
  String get settingsImportChooseMore;

  /// No description provided for @settingsImportUseSettings.
  ///
  /// In en, this message translates to:
  /// **'Use the settings in the file'**
  String get settingsImportUseSettings;

  /// No description provided for @settingsImportUseSettingsDesc.
  ///
  /// In en, this message translates to:
  /// **'Replaces the current settings of this device'**
  String get settingsImportUseSettingsDesc;

  /// No description provided for @settingsImportGuides.
  ///
  /// In en, this message translates to:
  /// **'AI instructions and skills'**
  String get settingsImportGuides;

  /// No description provided for @settingsImportGuidesInstructions.
  ///
  /// In en, this message translates to:
  /// **'general AI instructions'**
  String get settingsImportGuidesInstructions;

  /// No description provided for @settingsImportGuidesPrompts.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 prompt} other{{n} prompts}}'**
  String settingsImportGuidesPrompts(int n);

  /// No description provided for @settingsImportGuidesSkills.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 skill} other{{n} skills}}'**
  String settingsImportGuidesSkills(int n);

  /// No description provided for @settingsImportGuidesTrust.
  ///
  /// In en, this message translates to:
  /// **'Turn on only if you trust who made the file'**
  String get settingsImportGuidesTrust;

  /// No description provided for @settingsImportView.
  ///
  /// In en, this message translates to:
  /// **'See instructions, prompts and skills'**
  String get settingsImportView;

  /// No description provided for @settingsImportViewTitle.
  ///
  /// In en, this message translates to:
  /// **'Instructions, prompts and skills in the file'**
  String get settingsImportViewTitle;

  /// No description provided for @settingsImportViewInstructions.
  ///
  /// In en, this message translates to:
  /// **'Instructions'**
  String get settingsImportViewInstructions;

  /// No description provided for @settingsImportViewPrompt.
  ///
  /// In en, this message translates to:
  /// **'Prompt · {name}'**
  String settingsImportViewPrompt(String name);

  /// No description provided for @settingsImportViewSkill.
  ///
  /// In en, this message translates to:
  /// **'Skill · {name}'**
  String settingsImportViewSkill(String name);

  /// No description provided for @settingsImportViewSkillTools.
  ///
  /// In en, this message translates to:
  /// **'Tools: {names}'**
  String settingsImportViewSkillTools(String names);

  /// No description provided for @settingsImportViewSkillNoTools.
  ///
  /// In en, this message translates to:
  /// **'Uses no tools'**
  String get settingsImportViewSkillNoTools;

  /// No description provided for @settingsImportDoneCovers.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 cover image} other{{n} cover images}}'**
  String settingsImportDoneCovers(int n);

  /// No description provided for @settingsImportDoneEdits.
  ///
  /// In en, this message translates to:
  /// **'song edits'**
  String get settingsImportDoneEdits;

  /// No description provided for @settingsImportDoneSettings.
  ///
  /// In en, this message translates to:
  /// **'settings'**
  String get settingsImportDoneSettings;

  /// No description provided for @settingsImportDoneGuides.
  ///
  /// In en, this message translates to:
  /// **'AI instructions and skills'**
  String get settingsImportDoneGuides;

  /// No description provided for @settingsImportPartCovers.
  ///
  /// In en, this message translates to:
  /// **'cover images'**
  String get settingsImportPartCovers;

  /// No description provided for @settingsImportPartSettings.
  ///
  /// In en, this message translates to:
  /// **'settings'**
  String get settingsImportPartSettings;

  /// No description provided for @settingsImportPartGuides.
  ///
  /// In en, this message translates to:
  /// **'AI instructions and skills'**
  String get settingsImportPartGuides;

  /// No description provided for @settingsImportFailedParts.
  ///
  /// In en, this message translates to:
  /// **'Not imported: {parts}. Import the file again to finish'**
  String settingsImportFailedParts(String parts);

  /// No description provided for @settingsImportCoversWaiting.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 cover image was not copied. Scan your music or add the account again, then import this file again} other{{n} cover images were not copied. Scan your music or add the account again, then import this file again}}'**
  String settingsImportCoversWaiting(int n);

  /// No description provided for @settingsImportCoversNoPlaylist.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 cover image of a playlist that is not on this device was left out} other{{n} cover images of playlists that are not on this device were left out}}'**
  String settingsImportCoversNoPlaylist(int n);

  /// No description provided for @settingsImportToAdd.
  ///
  /// In en, this message translates to:
  /// **'For you to add after the import'**
  String get settingsImportToAdd;

  /// No description provided for @settingsImportToAddAccounts.
  ///
  /// In en, this message translates to:
  /// **'Cloud accounts: {names}'**
  String settingsImportToAddAccounts(String names);

  /// No description provided for @settingsImportToAddPlugins.
  ///
  /// In en, this message translates to:
  /// **'Plugins: {names}'**
  String settingsImportToAddPlugins(String names);

  /// No description provided for @settingsImportToAddSkins.
  ///
  /// In en, this message translates to:
  /// **'Skins: {names}'**
  String settingsImportToAddSkins(String names);

  /// No description provided for @settingsImportToAddSkills.
  ///
  /// In en, this message translates to:
  /// **'Skills from a repository: {names}'**
  String settingsImportToAddSkills(String names);

  /// No description provided for @settingsImportToAddRepos.
  ///
  /// In en, this message translates to:
  /// **'Repository: {names}'**
  String settingsImportToAddRepos(String names);

  /// No description provided for @settingsImportToAddReading.
  ///
  /// In en, this message translates to:
  /// **'Choose the AI transliteration plugin again: {names}'**
  String settingsImportToAddReading(String names);

  /// No description provided for @settingsImportToAddTranslation.
  ///
  /// In en, this message translates to:
  /// **'Choose the translation service again: {names}'**
  String settingsImportToAddTranslation(String names);

  /// No description provided for @settingsImportMoreNames.
  ///
  /// In en, this message translates to:
  /// **'{names} and {n} more'**
  String settingsImportMoreNames(String names, int n);

  /// No description provided for @settingsStreamSection.
  ///
  /// In en, this message translates to:
  /// **'Streamed music'**
  String get settingsStreamSection;

  /// No description provided for @settingsStreamListened.
  ///
  /// In en, this message translates to:
  /// **'Music you have streamed'**
  String get settingsStreamListened;

  /// No description provided for @settingsStreamListenedDesc.
  ///
  /// In en, this message translates to:
  /// **'Plays again without using data'**
  String get settingsStreamListenedDesc;

  /// No description provided for @settingsStreamFull.
  ///
  /// In en, this message translates to:
  /// **'The device is almost full, so saving is paused'**
  String get settingsStreamFull;

  /// No description provided for @settingsStreamClear.
  ///
  /// In en, this message translates to:
  /// **'Clear streamed music'**
  String get settingsStreamClear;

  /// No description provided for @settingsStreamClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear streamed music?'**
  String get settingsStreamClearTitle;

  /// No description provided for @settingsStreamClearMessage.
  ///
  /// In en, this message translates to:
  /// **'Playing these songs again will use data. Music you keep offline is not removed.'**
  String get settingsStreamClearMessage;

  /// No description provided for @settingsStreamPreload.
  ///
  /// In en, this message translates to:
  /// **'Download the next song early'**
  String get settingsStreamPreload;

  /// No description provided for @settingsStreamPreloadDesc.
  ///
  /// In en, this message translates to:
  /// **'Only on Wi-Fi.'**
  String get settingsStreamPreloadDesc;

  /// No description provided for @settingsStreamMax.
  ///
  /// In en, this message translates to:
  /// **'Maximum size'**
  String get settingsStreamMax;

  /// No description provided for @settingsStreamMaxCaption.
  ///
  /// In en, this message translates to:
  /// **'When full, the music heard longest ago goes first. 500 MB of the device is always left free.'**
  String get settingsStreamMaxCaption;

  /// No description provided for @settingsStreamMaxCaptionNoReserve.
  ///
  /// In en, this message translates to:
  /// **'When full, the music heard longest ago goes first.'**
  String get settingsStreamMaxCaptionNoReserve;

  /// No description provided for @settingsStreamOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsStreamOff;

  /// No description provided for @settingsStreamOffDesc.
  ///
  /// In en, this message translates to:
  /// **'Streamed music is not saved'**
  String get settingsStreamOffDesc;

  /// No description provided for @settingsStreamLowerTitle.
  ///
  /// In en, this message translates to:
  /// **'Lower to {size}?'**
  String settingsStreamLowerTitle(String size);

  /// No description provided for @settingsStreamLowerMessage.
  ///
  /// In en, this message translates to:
  /// **'About {size} of the music heard longest ago will be removed. Playing it again will use data.'**
  String settingsStreamLowerMessage(String size);

  /// No description provided for @settingsStreamLower.
  ///
  /// In en, this message translates to:
  /// **'Lower'**
  String get settingsStreamLower;

  /// No description provided for @settingsStreamOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop saving streamed music?'**
  String get settingsStreamOffTitle;

  /// No description provided for @settingsStreamOffMessage.
  ///
  /// In en, this message translates to:
  /// **'{size} of saved music will be removed. Playing it again will use data.'**
  String settingsStreamOffMessage(String size);

  /// No description provided for @settingsStreamTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get settingsStreamTurnOff;

  /// No description provided for @sleepTimerHint.
  ///
  /// In en, this message translates to:
  /// **'Tap an item to start right away.'**
  String get sleepTimerHint;

  /// No description provided for @sleepTimerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get sleepTimerCancel;

  /// No description provided for @sleepTimerSectionDuration.
  ///
  /// In en, this message translates to:
  /// **'After a while'**
  String get sleepTimerSectionDuration;

  /// No description provided for @sleepTimerSectionTracks.
  ///
  /// In en, this message translates to:
  /// **'By track'**
  String get sleepTimerSectionTracks;

  /// No description provided for @sleepTimerTileUntil.
  ///
  /// In en, this message translates to:
  /// **'until {time}'**
  String sleepTimerTileUntil(String time);

  /// No description provided for @sleepTimerTileStartLabel.
  ///
  /// In en, this message translates to:
  /// **'Start {duration}, stops at {time}'**
  String sleepTimerTileStartLabel(String duration, String time);

  /// No description provided for @sleepTimerCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom…'**
  String get sleepTimerCustom;

  /// No description provided for @sleepTimerCustomRange.
  ///
  /// In en, this message translates to:
  /// **'{min}–{max} minutes'**
  String sleepTimerCustomRange(int min, int max);

  /// No description provided for @sleepTimerEndOfTrack.
  ///
  /// In en, this message translates to:
  /// **'End of this track'**
  String get sleepTimerEndOfTrack;

  /// No description provided for @sleepTimerEndOfAlbum.
  ///
  /// In en, this message translates to:
  /// **'End of this album'**
  String get sleepTimerEndOfAlbum;

  /// No description provided for @sleepTimerEndOfQueue.
  ///
  /// In en, this message translates to:
  /// **'End of the queue'**
  String get sleepTimerEndOfQueue;

  /// No description provided for @sleepTimerAfterTracks.
  ///
  /// In en, this message translates to:
  /// **'After a number of tracks…'**
  String get sleepTimerAfterTracks;

  /// No description provided for @sleepTimerAfterTracksTitle.
  ///
  /// In en, this message translates to:
  /// **'After a number of tracks'**
  String get sleepTimerAfterTracksTitle;

  /// No description provided for @sleepTimerAfterTracksRange.
  ///
  /// In en, this message translates to:
  /// **'{min}–{max} tracks, this one included'**
  String sleepTimerAfterTracksRange(int min, int max);

  /// No description provided for @sleepTimerNoAlbum.
  ///
  /// In en, this message translates to:
  /// **'This track has no album'**
  String get sleepTimerNoAlbum;

  /// No description provided for @sleepTimerLeftTime.
  ///
  /// In en, this message translates to:
  /// **'{time} left'**
  String sleepTimerLeftTime(String time);

  /// No description provided for @sleepTimerLeftTracks.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 track left} other{{count} tracks left}}'**
  String sleepTimerLeftTracks(int count);

  /// No description provided for @sleepTimerRepeatOneStops.
  ///
  /// In en, this message translates to:
  /// **'Repeating one track · stops after this one'**
  String get sleepTimerRepeatOneStops;

  /// No description provided for @sleepTimerRepeatingOne.
  ///
  /// In en, this message translates to:
  /// **'Repeating one track'**
  String get sleepTimerRepeatingOne;

  /// No description provided for @sleepTimerLeftTracksCapped.
  ///
  /// In en, this message translates to:
  /// **'{count}+ tracks left'**
  String sleepTimerLeftTracksCapped(int count);

  /// No description provided for @sleepTimerLeftTracksDuration.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 track left} other{{count} tracks left}} · {duration}'**
  String sleepTimerLeftTracksDuration(int count, String duration);

  /// No description provided for @sleepTimerRunningWith.
  ///
  /// In en, this message translates to:
  /// **'Running · {status}'**
  String sleepTimerRunningWith(String status);

  /// No description provided for @sleepTimerCustomTitle.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get sleepTimerCustomTitle;

  /// No description provided for @sleepTimerKindLabel.
  ///
  /// In en, this message translates to:
  /// **'Timer type'**
  String get sleepTimerKindLabel;

  /// No description provided for @sleepTimerKindMinutes.
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get sleepTimerKindMinutes;

  /// No description provided for @sleepTimerKindTracks.
  ///
  /// In en, this message translates to:
  /// **'Tracks'**
  String get sleepTimerKindTracks;

  /// No description provided for @sleepTimerFieldMinutes.
  ///
  /// In en, this message translates to:
  /// **'Minutes'**
  String get sleepTimerFieldMinutes;

  /// No description provided for @sleepTimerUnitMinutes.
  ///
  /// In en, this message translates to:
  /// **'minutes'**
  String get sleepTimerUnitMinutes;

  /// No description provided for @sleepTimerUnitMinutesWords.
  ///
  /// In en, this message translates to:
  /// **'minutes · {words}'**
  String sleepTimerUnitMinutesWords(String words);

  /// No description provided for @sleepTimerUnitTracks.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{track} other{tracks}}'**
  String sleepTimerUnitTracks(int count);

  /// No description provided for @sleepTimerStopsAt.
  ///
  /// In en, this message translates to:
  /// **'Stops at {time}'**
  String sleepTimerStopsAt(String time);

  /// No description provided for @sleepTimerStopsAfterTracks.
  ///
  /// In en, this message translates to:
  /// **'Pauses after {count, plural, one{1 track} other{{count} tracks}}, this one included'**
  String sleepTimerStopsAfterTracks(int count);

  /// No description provided for @sleepTimerTracksCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 track} other{{count} tracks}}'**
  String sleepTimerTracksCount(int count);

  /// No description provided for @sleepTimerStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get sleepTimerStart;

  /// No description provided for @sleepTimerMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} minute} other{{count} minutes}}'**
  String sleepTimerMinutes(int count);

  /// No description provided for @sleepTimerHours.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} hour} other{{count} hours}}'**
  String sleepTimerHours(int count);

  /// No description provided for @sleepTimerHoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String sleepTimerHoursMinutes(int hours, int minutes);

  /// No description provided for @sleepTimerHoursMinutesShort.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes}'**
  String sleepTimerHoursMinutesShort(int hours, int minutes);

  /// No description provided for @sleepTimerChipMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String sleepTimerChipMinutes(int minutes);

  /// No description provided for @sleepTimerAddMinutes.
  ///
  /// In en, this message translates to:
  /// **'Add {minutes} minutes'**
  String sleepTimerAddMinutes(int minutes);

  /// No description provided for @sleepTimerRemoveMinutes.
  ///
  /// In en, this message translates to:
  /// **'Take off {minutes} minutes'**
  String sleepTimerRemoveMinutes(int minutes);

  /// No description provided for @sleepTimerRemoveOneMinute.
  ///
  /// In en, this message translates to:
  /// **'Take off 1 minute'**
  String get sleepTimerRemoveOneMinute;

  /// No description provided for @sleepTimerAddTrack.
  ///
  /// In en, this message translates to:
  /// **'Add one track'**
  String get sleepTimerAddTrack;

  /// No description provided for @sleepTimerRemoveTrack.
  ///
  /// In en, this message translates to:
  /// **'Remove one track'**
  String get sleepTimerRemoveTrack;

  /// No description provided for @sleepTimerChipPlusMinutes.
  ///
  /// In en, this message translates to:
  /// **'+{minutes} min'**
  String sleepTimerChipPlusMinutes(int minutes);

  /// No description provided for @sleepTimerChipPlusHour.
  ///
  /// In en, this message translates to:
  /// **'+1 h'**
  String get sleepTimerChipPlusHour;

  /// No description provided for @sleepTimerAddHour.
  ///
  /// In en, this message translates to:
  /// **'Add 1 hour'**
  String get sleepTimerAddHour;

  /// No description provided for @sleepTimerStepMinus.
  ///
  /// In en, this message translates to:
  /// **'−{amount}'**
  String sleepTimerStepMinus(int amount);

  /// No description provided for @sleepTimerStepPlus.
  ///
  /// In en, this message translates to:
  /// **'+{amount}'**
  String sleepTimerStepPlus(int amount);

  /// No description provided for @sleepTimerLabelSleepIn.
  ///
  /// In en, this message translates to:
  /// **'Sleep in'**
  String get sleepTimerLabelSleepIn;

  /// No description provided for @sleepTimerLabelHeld.
  ///
  /// In en, this message translates to:
  /// **'Counting paused'**
  String get sleepTimerLabelHeld;

  /// No description provided for @sleepTimerLabelPauseAfter.
  ///
  /// In en, this message translates to:
  /// **'Pause after'**
  String get sleepTimerLabelPauseAfter;

  /// No description provided for @sleepTimerLabelPauseAtEnd.
  ///
  /// In en, this message translates to:
  /// **'Pause at the end of'**
  String get sleepTimerLabelPauseAtEnd;

  /// No description provided for @sleepTimerWordTrack.
  ///
  /// In en, this message translates to:
  /// **'this track'**
  String get sleepTimerWordTrack;

  /// No description provided for @sleepTimerWordAlbum.
  ///
  /// In en, this message translates to:
  /// **'this album'**
  String get sleepTimerWordAlbum;

  /// No description provided for @sleepTimerWordQueue.
  ///
  /// In en, this message translates to:
  /// **'the queue'**
  String get sleepTimerWordQueue;

  /// No description provided for @sleepTimerRowHeld.
  ///
  /// In en, this message translates to:
  /// **'Counting paused'**
  String get sleepTimerRowHeld;

  /// No description provided for @sleepTimerRowCurrentCounts.
  ///
  /// In en, this message translates to:
  /// **'The current track counts as one'**
  String get sleepTimerRowCurrentCounts;

  /// No description provided for @sleepTimerRowLastTrack.
  ///
  /// In en, this message translates to:
  /// **'this is the last track'**
  String get sleepTimerRowLastTrack;

  /// No description provided for @sleepTimerRowTracksOf.
  ///
  /// In en, this message translates to:
  /// **'{left} / {total}'**
  String sleepTimerRowTracksOf(int left, int total);

  /// No description provided for @sleepTimerRowQueueKept.
  ///
  /// In en, this message translates to:
  /// **'the queue stays'**
  String get sleepTimerRowQueueKept;

  /// No description provided for @sleepTimerPauseCounting.
  ///
  /// In en, this message translates to:
  /// **'Pause counting'**
  String get sleepTimerPauseCounting;

  /// No description provided for @sleepTimerResumeCounting.
  ///
  /// In en, this message translates to:
  /// **'Resume counting'**
  String get sleepTimerResumeCounting;

  /// No description provided for @sleepTimerTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn off timer'**
  String get sleepTimerTurnOff;

  /// No description provided for @sleepTimerChange.
  ///
  /// In en, this message translates to:
  /// **'Change…'**
  String get sleepTimerChange;

  /// No description provided for @sleepTimerStatusMinutes.
  ///
  /// In en, this message translates to:
  /// **'Sleep in {duration}'**
  String sleepTimerStatusMinutes(String duration);

  /// No description provided for @sleepTimerStatusHeld.
  ///
  /// In en, this message translates to:
  /// **'Counting paused · {duration} left'**
  String sleepTimerStatusHeld(String duration);

  /// No description provided for @sleepTimerStatusTracks.
  ///
  /// In en, this message translates to:
  /// **'Pause after {count, plural, one{1 track} other{{count} tracks}}'**
  String sleepTimerStatusTracks(int count);

  /// No description provided for @sleepTimerStatusEndTrack.
  ///
  /// In en, this message translates to:
  /// **'Pause at the end of this track'**
  String get sleepTimerStatusEndTrack;

  /// No description provided for @sleepTimerStatusEndAlbum.
  ///
  /// In en, this message translates to:
  /// **'Pause at the end of this album'**
  String get sleepTimerStatusEndAlbum;

  /// No description provided for @sleepTimerStatusEndQueue.
  ///
  /// In en, this message translates to:
  /// **'Pause at the end of the queue'**
  String get sleepTimerStatusEndQueue;

  /// No description provided for @sleepTimerPillTrack.
  ///
  /// In en, this message translates to:
  /// **'Track'**
  String get sleepTimerPillTrack;

  /// No description provided for @sleepTimerPillAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get sleepTimerPillAlbum;

  /// No description provided for @sleepTimerTileQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue end'**
  String get sleepTimerTileQueue;

  /// No description provided for @sleepTimerKindLeft.
  ///
  /// In en, this message translates to:
  /// **'{kind}, {left}'**
  String sleepTimerKindLeft(String kind, String left);

  /// No description provided for @sleepTimerEntryEndTrack.
  ///
  /// In en, this message translates to:
  /// **'end of this track'**
  String get sleepTimerEntryEndTrack;

  /// No description provided for @sleepTimerEntryEndAlbum.
  ///
  /// In en, this message translates to:
  /// **'end of this album'**
  String get sleepTimerEntryEndAlbum;

  /// No description provided for @sleepTimerEntryEndQueue.
  ///
  /// In en, this message translates to:
  /// **'end of the queue'**
  String get sleepTimerEntryEndQueue;

  /// No description provided for @sleepTimerEntryRunning.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer: {status}'**
  String sleepTimerEntryRunning(String status);

  /// No description provided for @sleepTimerMenuRunning.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer · {status}'**
  String sleepTimerMenuRunning(String status);

  /// No description provided for @sleepTimerHeldSuffix.
  ///
  /// In en, this message translates to:
  /// **'(counting paused)'**
  String get sleepTimerHeldSuffix;

  /// No description provided for @sleepTimerAnnounceStartMinutes.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer set for {duration}, stops at {time}'**
  String sleepTimerAnnounceStartMinutes(String duration, String time);

  /// No description provided for @sleepTimerAnnounceStartTracks.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer set, pausing after {count, plural, one{1 track} other{{count} tracks}}'**
  String sleepTimerAnnounceStartTracks(int count);

  /// No description provided for @sleepTimerAnnounceStartEndTrack.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer set, pausing at the end of this track'**
  String get sleepTimerAnnounceStartEndTrack;

  /// No description provided for @sleepTimerAnnounceStartEndAlbum.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer set, pausing at the end of this album'**
  String get sleepTimerAnnounceStartEndAlbum;

  /// No description provided for @sleepTimerAnnounceStartEndQueue.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer set, pausing at the end of the queue'**
  String get sleepTimerAnnounceStartEndQueue;

  /// No description provided for @sleepTimerAnnounceHeld.
  ///
  /// In en, this message translates to:
  /// **'Counting paused'**
  String get sleepTimerAnnounceHeld;

  /// No description provided for @sleepTimerAnnounceResumed.
  ///
  /// In en, this message translates to:
  /// **'Counting resumed'**
  String get sleepTimerAnnounceResumed;

  /// No description provided for @sleepTimerAnnounceCancelled.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer turned off'**
  String get sleepTimerAnnounceCancelled;

  /// No description provided for @sleepTimerAnnounceExpired.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer ended, playback paused'**
  String get sleepTimerAnnounceExpired;

  /// No description provided for @sleepTimerKindAt.
  ///
  /// In en, this message translates to:
  /// **'At time'**
  String get sleepTimerKindAt;

  /// No description provided for @sleepTimerAtTitle.
  ///
  /// In en, this message translates to:
  /// **'At a time…'**
  String get sleepTimerAtTitle;

  /// No description provided for @sleepTimerAtCaption.
  ///
  /// In en, this message translates to:
  /// **'Set it like an alarm'**
  String get sleepTimerAtCaption;

  /// No description provided for @sleepTimerFieldAt.
  ///
  /// In en, this message translates to:
  /// **'Stop time'**
  String get sleepTimerFieldAt;

  /// No description provided for @sleepTimerToday.
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get sleepTimerToday;

  /// No description provided for @sleepTimerTomorrow.
  ///
  /// In en, this message translates to:
  /// **'tomorrow'**
  String get sleepTimerTomorrow;

  /// No description provided for @sleepTimerPillLeft.
  ///
  /// In en, this message translates to:
  /// **'{duration} left'**
  String sleepTimerPillLeft(String duration);

  /// No description provided for @sleepTimerAtTooFar.
  ///
  /// In en, this message translates to:
  /// **'Only the next 12 hours, up to {time}'**
  String sleepTimerAtTooFar(String time);

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// No description provided for @historyHeroPlays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 play} other{{count} plays}}'**
  String historyHeroPlays(int count);

  /// No description provided for @historyHeroSongsSince.
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, =1{1 song} other{{songs} songs}} · since {date}'**
  String historyHeroSongsSince(int songs, String date);

  /// No description provided for @historyBarCount.
  ///
  /// In en, this message translates to:
  /// **'{year} · {count, plural, =1{1 play} other{{count} plays}}'**
  String historyBarCount(String year, int count);

  /// No description provided for @historyJumpToDay.
  ///
  /// In en, this message translates to:
  /// **'Jump to date'**
  String get historyJumpToDay;

  /// No description provided for @historyYearsLabel.
  ///
  /// In en, this message translates to:
  /// **'Years'**
  String get historyYearsLabel;

  /// No description provided for @historyDayToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get historyDayToday;

  /// No description provided for @historyDayYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get historyDayYesterday;

  /// No description provided for @historyDayPlays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 play} other{{count} plays}}'**
  String historyDayPlays(int count);

  /// No description provided for @historyDayMenuLabel.
  ///
  /// In en, this message translates to:
  /// **'More options for {day}'**
  String historyDayMenuLabel(String day);

  /// No description provided for @historyRowOrdinal.
  ///
  /// In en, this message translates to:
  /// **'{time} · play #{n}'**
  String historyRowOrdinal(String time, int n);

  /// No description provided for @historyRowMissing.
  ///
  /// In en, this message translates to:
  /// **'{time} · can\'t play'**
  String historyRowMissing(String time);

  /// No description provided for @historyMissingTap.
  ///
  /// In en, this message translates to:
  /// **'Can\'t play this song'**
  String get historyMissingTap;

  /// No description provided for @historyRemoved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Removed 1 play} other{Removed {count} plays}}'**
  String historyRemoved(int count);

  /// No description provided for @historyRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not remove the play'**
  String get historyRemoveFailed;

  /// No description provided for @historyWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the change'**
  String get historyWriteFailed;

  /// No description provided for @historyEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'The songs you play will show up here.'**
  String get historyEmptyMessage;

  /// No description provided for @historyRecordingOff.
  ///
  /// In en, this message translates to:
  /// **'Listening history is off. What was recorded stays.'**
  String get historyRecordingOff;

  /// No description provided for @historyRecordingOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get historyRecordingOn;

  /// No description provided for @historyRecordingOnLabel.
  ///
  /// In en, this message translates to:
  /// **'Turn on recording listening history'**
  String get historyRecordingOnLabel;

  /// No description provided for @historyRecordingEnabled.
  ///
  /// In en, this message translates to:
  /// **'Listening history is on'**
  String get historyRecordingEnabled;

  /// No description provided for @historyYearFooter.
  ///
  /// In en, this message translates to:
  /// **'See {year}'**
  String historyYearFooter(String year);

  /// No description provided for @historyPlayFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not play the history'**
  String get historyPlayFailed;

  /// No description provided for @historyMenuMostPlayed.
  ///
  /// In en, this message translates to:
  /// **'Most played'**
  String get historyMenuMostPlayed;

  /// No description provided for @historyMenuClear.
  ///
  /// In en, this message translates to:
  /// **'Clear history…'**
  String get historyMenuClear;

  /// No description provided for @historyMenuPlayDay.
  ///
  /// In en, this message translates to:
  /// **'Play the day'**
  String get historyMenuPlayDay;

  /// No description provided for @historyMenuDeleteDay.
  ///
  /// In en, this message translates to:
  /// **'Remove the day from history'**
  String get historyMenuDeleteDay;

  /// No description provided for @historyMenuTrackHistory.
  ///
  /// In en, this message translates to:
  /// **'History of this song'**
  String get historyMenuTrackHistory;

  /// No description provided for @historyMenuRemovePlay.
  ///
  /// In en, this message translates to:
  /// **'Remove from history'**
  String get historyMenuRemovePlay;

  /// No description provided for @historyNothingToAdd.
  ///
  /// In en, this message translates to:
  /// **'No playable songs to add'**
  String get historyNothingToAdd;

  /// No description provided for @historyMenuExportM3u.
  ///
  /// In en, this message translates to:
  /// **'Export M3U…'**
  String get historyMenuExportM3u;

  /// No description provided for @historyNothingToExport.
  ///
  /// In en, this message translates to:
  /// **'Nothing to export'**
  String get historyNothingToExport;

  /// No description provided for @historyClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear history?'**
  String get historyClearTitle;

  /// No description provided for @historyClearHour.
  ///
  /// In en, this message translates to:
  /// **'Last hour'**
  String get historyClearHour;

  /// No description provided for @historyClearToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get historyClearToday;

  /// No description provided for @historyClearWeek.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get historyClearWeek;

  /// No description provided for @historyClearAll.
  ///
  /// In en, this message translates to:
  /// **'Everything'**
  String get historyClearAll;

  /// No description provided for @historyClearConfirm.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get historyClearConfirm;

  /// No description provided for @historyClearCountFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not count the plays'**
  String get historyClearCountFailed;

  /// No description provided for @historyClearRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get historyClearRetry;

  /// No description provided for @historyClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not clear the history'**
  String get historyClearFailed;

  /// No description provided for @historyCleared.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Removed 1 play} other{Removed {count} plays}}'**
  String historyCleared(int count);

  /// No description provided for @historyDeleteDayTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this day from history?'**
  String get historyDeleteDayTitle;

  /// No description provided for @historyDeleteDayBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 play} other{{count} plays}} on {date} will be removed. This cannot be undone.'**
  String historyDeleteDayBody(int count, String date);

  /// No description provided for @historyFilterHint.
  ///
  /// In en, this message translates to:
  /// **'Filter in {year}'**
  String historyFilterHint(String year);

  /// No description provided for @historyFilterMatches.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 play matches} other{{count} plays match}} · not split by day'**
  String historyFilterMatches(int count);

  /// No description provided for @historyFilterCapped.
  ///
  /// In en, this message translates to:
  /// **'Showing the first {max} plays. Narrow the filter to see more.'**
  String historyFilterCapped(int max);

  /// No description provided for @historyFilterEmpty.
  ///
  /// In en, this message translates to:
  /// **'No plays match “{query}”.'**
  String historyFilterEmpty(String query);

  /// No description provided for @historyMenuMissing.
  ///
  /// In en, this message translates to:
  /// **'Can\'t play'**
  String get historyMenuMissing;

  /// No description provided for @historyTrackEmpty.
  ///
  /// In en, this message translates to:
  /// **'No plays yet'**
  String get historyTrackEmpty;

  /// No description provided for @historyTrackColDay.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get historyTrackColDay;

  /// No description provided for @historyTrackColTime.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get historyTrackColTime;

  /// No description provided for @historyTrackColListened.
  ///
  /// In en, this message translates to:
  /// **'Listened'**
  String get historyTrackColListened;

  /// No description provided for @historyTrackListHeader.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} play, newest first} other{{count} plays, newest first}}'**
  String historyTrackListHeader(int count);

  /// No description provided for @historyTrackRemovePlayLabel.
  ///
  /// In en, this message translates to:
  /// **'Remove the play at {time}, {date}'**
  String historyTrackRemovePlayLabel(String time, String date);

  /// No description provided for @historyTrackSummaryLast.
  ///
  /// In en, this message translates to:
  /// **'Last played: {when}'**
  String historyTrackSummaryLast(String when);

  /// No description provided for @historyTrackSummaryFirst.
  ///
  /// In en, this message translates to:
  /// **'First played: {date}'**
  String historyTrackSummaryFirst(String date);

  /// No description provided for @historyTrackSummaryTotal.
  ///
  /// In en, this message translates to:
  /// **'Listened in total: {duration}'**
  String historyTrackSummaryTotal(String duration);

  /// No description provided for @historyTrackListened.
  ///
  /// In en, this message translates to:
  /// **'listened {duration}'**
  String historyTrackListened(String duration);

  /// No description provided for @historyTrackWhen.
  ///
  /// In en, this message translates to:
  /// **'{day} {time}'**
  String historyTrackWhen(String day, String time);

  /// Caption above the header block of the custom range dialog
  ///
  /// In en, this message translates to:
  /// **'Custom range'**
  String get historyRangeDialogCaption;

  /// Hint in the custom range dialog before the first day is picked
  ///
  /// In en, this message translates to:
  /// **'Pick the start date'**
  String get historyRangePickStart;

  /// Hint in the custom range dialog after the first day is picked
  ///
  /// In en, this message translates to:
  /// **'Pick the end date'**
  String get historyRangePickEnd;

  /// Days picked, shown as the second line of the custom range dialog header
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String historyRangeDays(int count);

  /// Screen reader cue on a day of the custom range calendar that holds plays
  ///
  /// In en, this message translates to:
  /// **'Has listens'**
  String get historyRangeDayHasListens;

  /// Shown in the custom range dialog header until the first day is picked
  ///
  /// In en, this message translates to:
  /// **'Start date'**
  String get historyRangeStartPlaceholder;

  /// Shown in the custom range dialog header until the last day is picked
  ///
  /// In en, this message translates to:
  /// **'End date'**
  String get historyRangeEndPlaceholder;

  /// Save button of the custom range dialog
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get historyRangeSave;

  /// No description provided for @historyMostPlayedRange1Day.
  ///
  /// In en, this message translates to:
  /// **'1 day'**
  String get historyMostPlayedRange1Day;

  /// No description provided for @historyMostPlayedRange7Days.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get historyMostPlayedRange7Days;

  /// No description provided for @historyMostPlayedRange30Days.
  ///
  /// In en, this message translates to:
  /// **'30 days'**
  String get historyMostPlayedRange30Days;

  /// No description provided for @historyMostPlayedRange6Months.
  ///
  /// In en, this message translates to:
  /// **'6 months'**
  String get historyMostPlayedRange6Months;

  /// No description provided for @historyMostPlayedRange1Year.
  ///
  /// In en, this message translates to:
  /// **'1 year'**
  String get historyMostPlayedRange1Year;

  /// No description provided for @historyMostPlayedRangeAll.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get historyMostPlayedRangeAll;

  /// No description provided for @historyMostPlayedRangeCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom…'**
  String get historyMostPlayedRangeCustom;

  /// No description provided for @historyMostPlayedRangesLabel.
  ///
  /// In en, this message translates to:
  /// **'Time range'**
  String get historyMostPlayedRangesLabel;

  /// No description provided for @historyMostPlayedPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous period'**
  String get historyMostPlayedPrevious;

  /// No description provided for @historyMostPlayedNext.
  ///
  /// In en, this message translates to:
  /// **'Next period'**
  String get historyMostPlayedNext;

  /// No description provided for @historyMostPlayedTop.
  ///
  /// In en, this message translates to:
  /// **'Top {count}'**
  String historyMostPlayedTop(int count);

  /// No description provided for @historyMostPlayedLimitCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom…'**
  String get historyMostPlayedLimitCustom;

  /// No description provided for @historyMostPlayedLimitHint.
  ///
  /// In en, this message translates to:
  /// **'From 1 to 1000 songs'**
  String get historyMostPlayedLimitHint;

  /// No description provided for @historyMostPlayedLimitCustomValue.
  ///
  /// In en, this message translates to:
  /// **'Top {count} · from 1 to 1000 songs'**
  String historyMostPlayedLimitCustomValue(int count);

  /// No description provided for @historyMostPlayedLimitTitle.
  ///
  /// In en, this message translates to:
  /// **'Ranked songs'**
  String get historyMostPlayedLimitTitle;

  /// No description provided for @historyMostPlayedLimitField.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get historyMostPlayedLimitField;

  /// No description provided for @historyMostPlayedLimitError.
  ///
  /// In en, this message translates to:
  /// **'Only numbers from 1 to 1000'**
  String get historyMostPlayedLimitError;

  /// No description provided for @historyMostPlayedHeroTotals.
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, =1{1 song} other{{songs} songs}} · {plays, plural, =1{1 play} other{{plays} plays}}'**
  String historyMostPlayedHeroTotals(int songs, int plays);

  /// No description provided for @historyMostPlayedPlays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 play} other{{count} plays}}'**
  String historyMostPlayedPlays(int count);

  /// No description provided for @historyMostPlayedRowMissing.
  ///
  /// In en, this message translates to:
  /// **'{plays} · can\'t play'**
  String historyMostPlayedRowMissing(String plays);

  /// No description provided for @historyMostPlayedEmpty.
  ///
  /// In en, this message translates to:
  /// **'No plays in this range.'**
  String get historyMostPlayedEmpty;

  /// No description provided for @historyMostPlayedPlayFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t play the list'**
  String get historyMostPlayedPlayFailed;

  /// No description provided for @historyMostPlayedMenuPlay.
  ///
  /// In en, this message translates to:
  /// **'Play (by rank)'**
  String get historyMostPlayedMenuPlay;

  /// No description provided for @historyMostPlayedPlaylistName.
  ///
  /// In en, this message translates to:
  /// **'Most played · {range}'**
  String historyMostPlayedPlaylistName(String range);

  /// No description provided for @historyMostPlayedOpenDay.
  ///
  /// In en, this message translates to:
  /// **'Open in Most played'**
  String get historyMostPlayedOpenDay;

  /// No description provided for @homeShelfRecent.
  ///
  /// In en, this message translates to:
  /// **'Recently played'**
  String get homeShelfRecent;

  /// No description provided for @homeShelfAdded.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get homeShelfAdded;

  /// No description provided for @homeShelfMemories.
  ///
  /// In en, this message translates to:
  /// **'Memories'**
  String get homeShelfMemories;

  /// No description provided for @homeShelfAlbums.
  ///
  /// In en, this message translates to:
  /// **'Recent albums'**
  String get homeShelfAlbums;

  /// No description provided for @homeShelfArtists.
  ///
  /// In en, this message translates to:
  /// **'Recent artists'**
  String get homeShelfArtists;

  /// No description provided for @homeWindowDays.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 day} other{{n} days}}'**
  String homeWindowDays(int n);

  /// No description provided for @homeWindowAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get homeWindowAll;

  /// No description provided for @homeWindowGroup.
  ///
  /// In en, this message translates to:
  /// **'Time range'**
  String get homeWindowGroup;

  /// No description provided for @homeWindowCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom…'**
  String get homeWindowCustom;

  /// No description provided for @homeAddedDayMark.
  ///
  /// In en, this message translates to:
  /// **'Songs were added'**
  String get homeAddedDayMark;

  /// No description provided for @homeAddedEmpty.
  ///
  /// In en, this message translates to:
  /// **'No songs were added in this range.'**
  String get homeAddedEmpty;

  /// No description provided for @homeMemoriesEmpty.
  ///
  /// In en, this message translates to:
  /// **'You did not listen to anything around this day last year.'**
  String get homeMemoriesEmpty;

  /// No description provided for @homeAlbumsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No albums from the library listened to yet.'**
  String get homeAlbumsEmpty;

  /// No description provided for @homeArtistsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No artists from the library listened to yet.'**
  String get homeArtistsEmpty;

  /// No description provided for @homeNoPlaysTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen to a few songs to fill Home'**
  String get homeNoPlaysTitle;

  /// No description provided for @homeNoPlaysBody.
  ///
  /// In en, this message translates to:
  /// **'Songs, albums and artists you listen to will show up here.'**
  String get homeNoPlaysBody;

  /// No description provided for @homePermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Hilody can no longer read your music'**
  String get homePermissionTitle;

  /// No description provided for @homePermissionBody.
  ///
  /// In en, this message translates to:
  /// **'It cannot scan or play songs on the device. Turn the Music and audio permission back on.'**
  String get homePermissionBody;

  /// No description provided for @homePermissionLater.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get homePermissionLater;

  /// No description provided for @homePermissionGrant.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get homePermissionGrant;

  /// No description provided for @homePermissionOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open app settings'**
  String get homePermissionOpenSettings;

  /// No description provided for @savedQueueExplain.
  ///
  /// In en, this message translates to:
  /// **'When you play something else, the queue it replaces is kept here (up to 20, the oldest is dropped).'**
  String get savedQueueExplain;

  /// No description provided for @savedQueueEmpty.
  ///
  /// In en, this message translates to:
  /// **'No saved queues yet. When you play something else, the queue it replaces is kept here.'**
  String get savedQueueEmpty;

  /// No description provided for @savedQueueName.
  ///
  /// In en, this message translates to:
  /// **'{day} · {time}'**
  String savedQueueName(String day, String time);

  /// No description provided for @savedQueueExportName.
  ///
  /// In en, this message translates to:
  /// **'Queue {date}'**
  String savedQueueExportName(String date);

  /// No description provided for @savedQueueMissing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song gone} other{{count} songs gone}}'**
  String savedQueueMissing(int count);

  /// No description provided for @savedQueueFromAlbum.
  ///
  /// In en, this message translates to:
  /// **'From album {name}'**
  String savedQueueFromAlbum(String name);

  /// No description provided for @savedQueueFromArtist.
  ///
  /// In en, this message translates to:
  /// **'From artist {name}'**
  String savedQueueFromArtist(String name);

  /// No description provided for @savedQueueFromGenre.
  ///
  /// In en, this message translates to:
  /// **'From genre {name}'**
  String savedQueueFromGenre(String name);

  /// No description provided for @savedQueueFromLanguage.
  ///
  /// In en, this message translates to:
  /// **'From language {name}'**
  String savedQueueFromLanguage(String name);

  /// No description provided for @savedQueueFromFolder.
  ///
  /// In en, this message translates to:
  /// **'From folder {name}'**
  String savedQueueFromFolder(String name);

  /// No description provided for @savedQueueFromPlaylist.
  ///
  /// In en, this message translates to:
  /// **'From playlist {name}'**
  String savedQueueFromPlaylist(String name);

  /// No description provided for @savedQueueFromFavorites.
  ///
  /// In en, this message translates to:
  /// **'From Favorites'**
  String get savedQueueFromFavorites;

  /// No description provided for @savedQueueFromSongs.
  ///
  /// In en, this message translates to:
  /// **'From Songs'**
  String get savedQueueFromSongs;

  /// No description provided for @savedQueueFromSelection.
  ///
  /// In en, this message translates to:
  /// **'From the selected songs'**
  String get savedQueueFromSelection;

  /// No description provided for @savedQueueFromList.
  ///
  /// In en, this message translates to:
  /// **'From {name}'**
  String savedQueueFromList(String name);

  /// No description provided for @savedQueueNoSongs.
  ///
  /// In en, this message translates to:
  /// **'This queue has no songs left.'**
  String get savedQueueNoSongs;

  /// No description provided for @savedQueuePlayRow.
  ///
  /// In en, this message translates to:
  /// **'Play this queue'**
  String get savedQueuePlayRow;

  /// No description provided for @savedQueueBar.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song, in played order} other{{count} songs, in played order}}'**
  String savedQueueBar(int count);

  /// No description provided for @savedQueuePlaying.
  ///
  /// In en, this message translates to:
  /// **'Playing queue {name} ({count, plural, =1{1 song} other{{count} songs}}). The previous queue was saved.'**
  String savedQueuePlaying(String name, int count);

  /// No description provided for @savedQueueNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Queue not found'**
  String get savedQueueNotFoundTitle;

  /// No description provided for @savedQueueNotFoundMessage.
  ///
  /// In en, this message translates to:
  /// **'This queue was deleted, or dropped when there were more than 20.'**
  String get savedQueueNotFoundMessage;

  /// No description provided for @savedQueueMenuPlay.
  ///
  /// In en, this message translates to:
  /// **'Play (replace the current queue)'**
  String get savedQueueMenuPlay;

  /// No description provided for @savedQueueMenuAppend.
  ///
  /// In en, this message translates to:
  /// **'Add to the end of the queue'**
  String get savedQueueMenuAppend;

  /// No description provided for @savedQueueMenuSaveAsPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Save as playlist…'**
  String get savedQueueMenuSaveAsPlaylist;

  /// No description provided for @savedQueueMenuRemoveMissing.
  ///
  /// In en, this message translates to:
  /// **'Remove songs that are gone'**
  String get savedQueueMenuRemoveMissing;

  /// No description provided for @savedQueueMenuDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete this queue'**
  String get savedQueueMenuDelete;

  /// No description provided for @savedQueueDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this queue?'**
  String get savedQueueDeleteTitle;

  /// No description provided for @savedQueueDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'The songs stay in your library.'**
  String get savedQueueDeleteBody;

  /// No description provided for @savedQueueDeleted.
  ///
  /// In en, this message translates to:
  /// **'Queue deleted'**
  String get savedQueueDeleted;

  /// No description provided for @savedQueueDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete the queue'**
  String get savedQueueDeleteFailed;

  /// No description provided for @savedQueueRemovedMissing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Removed 1 song} other{Removed {count} songs}}'**
  String savedQueueRemovedMissing(int count);

  /// No description provided for @savedQueueRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove the missing songs'**
  String get savedQueueRemoveFailed;

  /// No description provided for @savedQueueLivePlaying.
  ///
  /// In en, this message translates to:
  /// **'Playing · {songs}'**
  String savedQueueLivePlaying(String songs);

  /// No description provided for @savedQueueLivePaused.
  ///
  /// In en, this message translates to:
  /// **'Paused · {songs}'**
  String savedQueueLivePaused(String songs);

  /// No description provided for @lyricsLabelTagKaraoke.
  ///
  /// In en, this message translates to:
  /// **'Lyrics in tag · Karaoke'**
  String get lyricsLabelTagKaraoke;

  /// No description provided for @lyricsLabelTagSynced.
  ///
  /// In en, this message translates to:
  /// **'Lyrics in tag · Synced'**
  String get lyricsLabelTagSynced;

  /// No description provided for @lyricsLabelTagPlain.
  ///
  /// In en, this message translates to:
  /// **'Lyrics in tag · Plain'**
  String get lyricsLabelTagPlain;

  /// No description provided for @lyricsLabelLrcKaraoke.
  ///
  /// In en, this message translates to:
  /// **'LRC file · Karaoke'**
  String get lyricsLabelLrcKaraoke;

  /// No description provided for @lyricsLabelLrcSynced.
  ///
  /// In en, this message translates to:
  /// **'LRC file · Synced'**
  String get lyricsLabelLrcSynced;

  /// No description provided for @lyricsLabelLrcPlain.
  ///
  /// In en, this message translates to:
  /// **'LRC file · Plain'**
  String get lyricsLabelLrcPlain;

  /// No description provided for @lyricsLabelOff.
  ///
  /// In en, this message translates to:
  /// **'Lyrics off'**
  String get lyricsLabelOff;

  /// No description provided for @lyricsLabelNone.
  ///
  /// In en, this message translates to:
  /// **'No lyrics'**
  String get lyricsLabelNone;

  /// No description provided for @lyricsPlainNote.
  ///
  /// In en, this message translates to:
  /// **'Plain lyrics, no time marks: they do not scroll by themselves.'**
  String get lyricsPlainNote;

  /// No description provided for @lyricsNoneMessage.
  ///
  /// In en, this message translates to:
  /// **'No lyrics in the file or in an .lrc file next to the song.'**
  String get lyricsNoneMessage;

  /// No description provided for @lyricsOffMessageDesktop.
  ///
  /// In en, this message translates to:
  /// **'Right-click the lyrics button to turn them back on.'**
  String get lyricsOffMessageDesktop;

  /// No description provided for @lyricsOffMessageMobile.
  ///
  /// In en, this message translates to:
  /// **'You chose “Don’t show lyrics” in Lyrics for this song.'**
  String get lyricsOffMessageMobile;

  /// No description provided for @lyricsOffOpenChoice.
  ///
  /// In en, this message translates to:
  /// **'Lyrics for this song'**
  String get lyricsOffOpenChoice;

  /// No description provided for @lyricsBackToLine.
  ///
  /// In en, this message translates to:
  /// **'Back to current line'**
  String get lyricsBackToLine;

  /// No description provided for @lyricsSeekHint.
  ///
  /// In en, this message translates to:
  /// **'Seek to {time}'**
  String lyricsSeekHint(String time);

  /// No description provided for @lyricsChatGapLeft.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s'**
  String lyricsChatGapLeft(int seconds);

  /// No description provided for @lyricsChatAgain.
  ///
  /// In en, this message translates to:
  /// **'Sung again, time {count}'**
  String lyricsChatAgain(int count);

  /// No description provided for @lyricsRouteAgain.
  ///
  /// In en, this message translates to:
  /// **'Sung again, time {count}'**
  String lyricsRouteAgain(int count);

  /// No description provided for @lyricsGapLabel.
  ///
  /// In en, this message translates to:
  /// **'Instrumental break'**
  String get lyricsGapLabel;

  /// No description provided for @lyricsHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get lyricsHide;

  /// No description provided for @lyricsHideLabel.
  ///
  /// In en, this message translates to:
  /// **'Hide lyrics until the next song'**
  String get lyricsHideLabel;

  /// No description provided for @lyricsShowAgain.
  ///
  /// In en, this message translates to:
  /// **'Show lyrics'**
  String get lyricsShowAgain;

  /// No description provided for @lyricsHideRow.
  ///
  /// In en, this message translates to:
  /// **'Hide lyrics'**
  String get lyricsHideRow;

  /// No description provided for @lyricsOpenScreen.
  ///
  /// In en, this message translates to:
  /// **'Open lyrics screen'**
  String get lyricsOpenScreen;

  /// No description provided for @lyricsPlaceRow.
  ///
  /// In en, this message translates to:
  /// **'Lyrics in Now Playing…'**
  String get lyricsPlaceRow;

  /// No description provided for @lyricsStyleSetting.
  ///
  /// In en, this message translates to:
  /// **'Lyrics style'**
  String get lyricsStyleSetting;

  /// No description provided for @lyricsStyleAll.
  ///
  /// In en, this message translates to:
  /// **'All lyrics styles'**
  String get lyricsStyleAll;

  /// No description provided for @lyricsSettingsRomanizeRow.
  ///
  /// In en, this message translates to:
  /// **'Japanese, Chinese and Korean lyrics'**
  String get lyricsSettingsRomanizeRow;

  /// No description provided for @lyricsStyleList.
  ///
  /// In en, this message translates to:
  /// **'List'**
  String get lyricsStyleList;

  /// No description provided for @lyricsStyleListDesc.
  ///
  /// In en, this message translates to:
  /// **'The lines stack as a list and the line being sung lights up.'**
  String get lyricsStyleListDesc;

  /// No description provided for @lyricsStyleChat.
  ///
  /// In en, this message translates to:
  /// **'Two-sided chat'**
  String get lyricsStyleChat;

  /// No description provided for @lyricsStyleChatDesc.
  ///
  /// In en, this message translates to:
  /// **'Each line is a bubble, changing sides with every stanza.'**
  String get lyricsStyleChatDesc;

  /// No description provided for @lyricsStyleRoute.
  ///
  /// In en, this message translates to:
  /// **'Train line'**
  String get lyricsStyleRoute;

  /// No description provided for @lyricsStyleRouteDesc.
  ///
  /// In en, this message translates to:
  /// **'Each line is a station. The train reaches the next one as the next line starts.'**
  String get lyricsStyleRouteDesc;

  /// No description provided for @lyricsStyleDialog.
  ///
  /// In en, this message translates to:
  /// **'Game dialog'**
  String get lyricsStyleDialog;

  /// No description provided for @lyricsStyleDialogDesc.
  ///
  /// In en, this message translates to:
  /// **'Lyrics show in a dialog box, as in a game.'**
  String get lyricsStyleDialogDesc;

  /// No description provided for @lyricsDialogLog.
  ///
  /// In en, this message translates to:
  /// **'Log'**
  String get lyricsDialogLog;

  /// No description provided for @lyricsDialogBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get lyricsDialogBack;

  /// No description provided for @lyricsDialogNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get lyricsDialogNext;

  /// No description provided for @lyricsDialogEnd.
  ///
  /// In en, this message translates to:
  /// **'End of song'**
  String get lyricsDialogEnd;

  /// No description provided for @lyricsDialogReplay.
  ///
  /// In en, this message translates to:
  /// **'sing it again'**
  String get lyricsDialogReplay;

  /// No description provided for @lyricsDialogBoxLabel.
  ///
  /// In en, this message translates to:
  /// **'{name}: {line}'**
  String lyricsDialogBoxLabel(String name, String line);

  /// No description provided for @lyricsStyleHint.
  ///
  /// In en, this message translates to:
  /// **'Show what comes next'**
  String get lyricsStyleHint;

  /// No description provided for @lyricsStyleHintDesc.
  ///
  /// In en, this message translates to:
  /// **'The part not sung yet shows faintly, to sing along.'**
  String get lyricsStyleHintDesc;

  /// No description provided for @lyricsStyleReply.
  ///
  /// In en, this message translates to:
  /// **'Translation as a reply'**
  String get lyricsStyleReply;

  /// No description provided for @lyricsStyleReplyDesc.
  ///
  /// In en, this message translates to:
  /// **'Not used when the translation replaces the line.'**
  String get lyricsStyleReplyDesc;

  /// No description provided for @lyricsStyleUsing.
  ///
  /// In en, this message translates to:
  /// **'Using {name}.'**
  String lyricsStyleUsing(String name);

  /// No description provided for @lyricsHiddenNotice.
  ///
  /// In en, this message translates to:
  /// **'Lyrics hidden until the next song. Reopen in ⋮.'**
  String get lyricsHiddenNotice;

  /// No description provided for @lyricsPlaceHint.
  ///
  /// In en, this message translates to:
  /// **'Only the phone\'s Now Playing changes. The lyrics screen stays as it is.'**
  String get lyricsPlaceHint;

  /// No description provided for @lyricsPlaceSmallScreens.
  ///
  /// In en, this message translates to:
  /// **'On small screens, lyrics show as Card.'**
  String get lyricsPlaceSmallScreens;

  /// No description provided for @lyricsPlaceCard.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get lyricsPlaceCard;

  /// No description provided for @lyricsPlaceCover.
  ///
  /// In en, this message translates to:
  /// **'On the cover'**
  String get lyricsPlaceCover;

  /// No description provided for @lyricsPlaceUnder.
  ///
  /// In en, this message translates to:
  /// **'Under the cover'**
  String get lyricsPlaceUnder;

  /// No description provided for @lyricsPlaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Under the title'**
  String get lyricsPlaceTitle;

  /// No description provided for @lyricsPlaceCardDesc.
  ///
  /// In en, this message translates to:
  /// **'The line being sung and the next, on the card below the buttons'**
  String get lyricsPlaceCardDesc;

  /// No description provided for @lyricsPlaceCoverDesc.
  ///
  /// In en, this message translates to:
  /// **'Tap the cover to see the lyrics'**
  String get lyricsPlaceCoverDesc;

  /// No description provided for @lyricsPlaceUnderDesc.
  ///
  /// In en, this message translates to:
  /// **'One line, centred'**
  String get lyricsPlaceUnderDesc;

  /// No description provided for @lyricsPlaceTitleDesc.
  ///
  /// In en, this message translates to:
  /// **'One line, below the title and artist'**
  String get lyricsPlaceTitleDesc;

  /// No description provided for @lyricsUndoHide.
  ///
  /// In en, this message translates to:
  /// **'Show again'**
  String get lyricsUndoHide;

  /// No description provided for @lyricsCardOpenHint.
  ///
  /// In en, this message translates to:
  /// **'Open the lyrics screen'**
  String get lyricsCardOpenHint;

  /// No description provided for @lyricsCardLabel.
  ///
  /// In en, this message translates to:
  /// **'{title} · {source}'**
  String lyricsCardLabel(String title, String source);

  /// No description provided for @lyricsStatePlain.
  ///
  /// In en, this message translates to:
  /// **'Lyrics don’t follow the song'**
  String get lyricsStatePlain;

  /// No description provided for @lyricsStatePlainAction.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get lyricsStatePlainAction;

  /// No description provided for @lyricsStateNotFound.
  ///
  /// In en, this message translates to:
  /// **'Searched, no lyrics found'**
  String get lyricsStateNotFound;

  /// No description provided for @lyricsStateFindMore.
  ///
  /// In en, this message translates to:
  /// **'Search more'**
  String get lyricsStateFindMore;

  /// No description provided for @lyricsStateNoneLocal.
  ///
  /// In en, this message translates to:
  /// **'No lyrics on this device'**
  String get lyricsStateNoneLocal;

  /// No description provided for @lyricsStateSearchOnline.
  ///
  /// In en, this message translates to:
  /// **'Search online'**
  String get lyricsStateSearchOnline;

  /// No description provided for @lyricsStateNone.
  ///
  /// In en, this message translates to:
  /// **'No lyrics'**
  String get lyricsStateNone;

  /// No description provided for @lyricsStateNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network error while searching'**
  String get lyricsStateNetwork;

  /// No description provided for @lyricsStateNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'Lyrics sources didn’t answer'**
  String get lyricsStateNoAnswer;

  /// No description provided for @lyricsStateRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get lyricsStateRetry;

  /// No description provided for @lyricsStateNeedsConfig.
  ///
  /// In en, this message translates to:
  /// **'Lyrics sources need setup'**
  String get lyricsStateNeedsConfig;

  /// No description provided for @lyricsStateOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get lyricsStateOpenSettings;

  /// No description provided for @lyricsStatePaused.
  ///
  /// In en, this message translates to:
  /// **'Lyrics sources are busy'**
  String get lyricsStatePaused;

  /// No description provided for @lyricsStatePausedUntil.
  ///
  /// In en, this message translates to:
  /// **'{title} · retry at {time}'**
  String lyricsStatePausedUntil(String title, String time);

  /// No description provided for @lyricsStateNoSource.
  ///
  /// In en, this message translates to:
  /// **'No online lyrics source yet'**
  String get lyricsStateNoSource;

  /// No description provided for @lyricsStateInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get lyricsStateInstall;

  /// No description provided for @lyricsStateInstrumental.
  ///
  /// In en, this message translates to:
  /// **'Instrumental song'**
  String get lyricsStateInstrumental;

  /// No description provided for @lyricsStateNotInstrumental.
  ///
  /// In en, this message translates to:
  /// **'Not instrumental?'**
  String get lyricsStateNotInstrumental;

  /// No description provided for @lyricsStateOff.
  ///
  /// In en, this message translates to:
  /// **'Lyrics are off for this song'**
  String get lyricsStateOff;

  /// No description provided for @lyricsStateTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get lyricsStateTurnOn;

  /// No description provided for @lyricsToastTurnedOn.
  ///
  /// In en, this message translates to:
  /// **'Lyrics turned on for this song'**
  String get lyricsToastTurnedOn;

  /// No description provided for @lyricsForTrackTitle.
  ///
  /// In en, this message translates to:
  /// **'Lyrics for this song'**
  String get lyricsForTrackTitle;

  /// No description provided for @lyricsModalClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get lyricsModalClose;

  /// No description provided for @lyricsModalNoneOnDevice.
  ///
  /// In en, this message translates to:
  /// **'No lyrics on this device'**
  String get lyricsModalNoneOnDevice;

  /// No description provided for @lyricsChoiceFile.
  ///
  /// In en, this message translates to:
  /// **'Lyrics in file'**
  String get lyricsChoiceFile;

  /// No description provided for @lyricsChoiceFileNone.
  ///
  /// In en, this message translates to:
  /// **'No lyrics in the file'**
  String get lyricsChoiceFileNone;

  /// No description provided for @lyricsChoiceOff.
  ///
  /// In en, this message translates to:
  /// **'Don’t show lyrics'**
  String get lyricsChoiceOff;

  /// No description provided for @lyricsChoiceSubTagKaraoke.
  ///
  /// In en, this message translates to:
  /// **'In tag · Karaoke'**
  String get lyricsChoiceSubTagKaraoke;

  /// No description provided for @lyricsChoiceSubTagSynced.
  ///
  /// In en, this message translates to:
  /// **'In tag · Synced'**
  String get lyricsChoiceSubTagSynced;

  /// No description provided for @lyricsChoiceSubTagPlain.
  ///
  /// In en, this message translates to:
  /// **'In tag · Plain'**
  String get lyricsChoiceSubTagPlain;

  /// No description provided for @lyricsChoiceSubLrcKaraoke.
  ///
  /// In en, this message translates to:
  /// **'LRC file · Karaoke'**
  String get lyricsChoiceSubLrcKaraoke;

  /// No description provided for @lyricsChoiceSubLrcSynced.
  ///
  /// In en, this message translates to:
  /// **'LRC file · Synced'**
  String get lyricsChoiceSubLrcSynced;

  /// No description provided for @lyricsChoiceSubLrcPlain.
  ///
  /// In en, this message translates to:
  /// **'LRC file · Plain'**
  String get lyricsChoiceSubLrcPlain;

  /// No description provided for @lyricsFindOnline.
  ///
  /// In en, this message translates to:
  /// **'Find lyrics online…'**
  String get lyricsFindOnline;

  /// No description provided for @lyricsFromAudio.
  ///
  /// In en, this message translates to:
  /// **'Create lyrics from audio…'**
  String get lyricsFromAudio;

  /// No description provided for @lyricsFromAudioSub.
  ///
  /// In en, this message translates to:
  /// **'Groq Whisper'**
  String get lyricsFromAudioSub;

  /// No description provided for @lyricsSaveLyrics.
  ///
  /// In en, this message translates to:
  /// **'Save lyrics…'**
  String get lyricsSaveLyrics;

  /// No description provided for @lyricsSourceTooltipDesktop.
  ///
  /// In en, this message translates to:
  /// **'{label} (L)'**
  String lyricsSourceTooltipDesktop(String label);

  /// No description provided for @lyricsSourceToggleHint.
  ///
  /// In en, this message translates to:
  /// **'Right-click: turn this song’s lyrics on or off'**
  String get lyricsSourceToggleHint;

  /// No description provided for @lyricsSettingsModalSettings.
  ///
  /// In en, this message translates to:
  /// **'Lyrics settings'**
  String get lyricsSettingsModalSettings;

  /// No description provided for @lyricsSettingsDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get lyricsSettingsDefault;

  /// No description provided for @lyricsSettingsDisplay.
  ///
  /// In en, this message translates to:
  /// **'Display'**
  String get lyricsSettingsDisplay;

  /// No description provided for @lyricsSettingsFind.
  ///
  /// In en, this message translates to:
  /// **'Find and save'**
  String get lyricsSettingsFind;

  /// No description provided for @lyricsSettingsSources.
  ///
  /// In en, this message translates to:
  /// **'Online sources'**
  String get lyricsSettingsSources;

  /// No description provided for @lyricsSettingsSourcesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No lyrics source installed.'**
  String get lyricsSettingsSourcesEmpty;

  /// No description provided for @lyricsSettingsWhere.
  ///
  /// In en, this message translates to:
  /// **'Where lyrics show'**
  String get lyricsSettingsWhere;

  /// No description provided for @lyricsSettingsTranslation.
  ///
  /// In en, this message translates to:
  /// **'Translation'**
  String get lyricsSettingsTranslation;

  /// No description provided for @lyricsSettingsSpeech.
  ///
  /// In en, this message translates to:
  /// **'Create lyrics from audio'**
  String get lyricsSettingsSpeech;

  /// No description provided for @lyricsSettingsSpeechHint.
  ///
  /// In en, this message translates to:
  /// **'Speech-to-text plugins, used by “Create lyrics from audio…” in Lyrics for this song.'**
  String get lyricsSettingsSpeechHint;

  /// No description provided for @lyricsSettingsFontSize.
  ///
  /// In en, this message translates to:
  /// **'Lyrics text size'**
  String get lyricsSettingsFontSize;

  /// No description provided for @lyricsSettingsFontSizeCaption.
  ///
  /// In en, this message translates to:
  /// **'Applies to the lyrics screen, the Lyrics tab and the lyrics card on small phones.'**
  String get lyricsSettingsFontSizeCaption;

  /// No description provided for @lyricsSettingsSizeSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get lyricsSettingsSizeSmall;

  /// No description provided for @lyricsSettingsSizeMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get lyricsSettingsSizeMedium;

  /// No description provided for @lyricsSettingsSizeLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get lyricsSettingsSizeLarge;

  /// No description provided for @lyricsSettingsAlignLeftStyle.
  ///
  /// In en, this message translates to:
  /// **'This lyrics style always starts at the left.'**
  String get lyricsSettingsAlignLeftStyle;

  /// No description provided for @lyricsSettingsAlignSkin.
  ///
  /// In en, this message translates to:
  /// **'This skin aligns the lyrics itself.'**
  String get lyricsSettingsAlignSkin;

  /// No description provided for @lyricsSettingsAlign.
  ///
  /// In en, this message translates to:
  /// **'Lyrics alignment'**
  String get lyricsSettingsAlign;

  /// No description provided for @lyricsSettingsAlignStyle.
  ///
  /// In en, this message translates to:
  /// **'Follow lyrics style'**
  String get lyricsSettingsAlignStyle;

  /// No description provided for @lyricsSettingsAlignCaption.
  ///
  /// In en, this message translates to:
  /// **'Follow lyrics style: Two-sided chat uses both sides, other styles align left.'**
  String get lyricsSettingsAlignCaption;

  /// No description provided for @lyricsSettingsAlignStart.
  ///
  /// In en, this message translates to:
  /// **'Left'**
  String get lyricsSettingsAlignStart;

  /// No description provided for @lyricsSettingsAlignCenter.
  ///
  /// In en, this message translates to:
  /// **'Center'**
  String get lyricsSettingsAlignCenter;

  /// No description provided for @lyricsSettingsAutoReturn.
  ///
  /// In en, this message translates to:
  /// **'Return to the current line'**
  String get lyricsSettingsAutoReturn;

  /// No description provided for @lyricsSettingsAutoReturnCaption.
  ///
  /// In en, this message translates to:
  /// **'After you scroll the lyrics by hand. Off keeps the lyrics still until you tap “Back to current line”.'**
  String get lyricsSettingsAutoReturnCaption;

  /// No description provided for @lyricsSettingsAutoReturnOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get lyricsSettingsAutoReturnOff;

  /// No description provided for @lyricsSettingsAutoReturn3.
  ///
  /// In en, this message translates to:
  /// **'3 seconds'**
  String get lyricsSettingsAutoReturn3;

  /// No description provided for @lyricsSettingsAutoReturn5.
  ///
  /// In en, this message translates to:
  /// **'5 seconds'**
  String get lyricsSettingsAutoReturn5;

  /// No description provided for @lyricsSettingsAutoReturn10.
  ///
  /// In en, this message translates to:
  /// **'10 seconds'**
  String get lyricsSettingsAutoReturn10;

  /// No description provided for @lyricsSettingsDim.
  ///
  /// In en, this message translates to:
  /// **'Dim the lines not being sung'**
  String get lyricsSettingsDim;

  /// No description provided for @lyricsSettingsDimLight.
  ///
  /// In en, this message translates to:
  /// **'Slightly dimmed'**
  String get lyricsSettingsDimLight;

  /// No description provided for @lyricsSettingsDimStrong.
  ///
  /// In en, this message translates to:
  /// **'Strongly dimmed'**
  String get lyricsSettingsDimStrong;

  /// No description provided for @lyricsSettingsDimOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get lyricsSettingsDimOff;

  /// No description provided for @lyricsSettingsRomanize.
  ///
  /// In en, this message translates to:
  /// **'Transliteration'**
  String get lyricsSettingsRomanize;

  /// No description provided for @lyricsSettingsRomanizeDesc.
  ///
  /// In en, this message translates to:
  /// **'Romaji, Pinyin, Furigana for Japanese, Chinese and Korean lyrics.'**
  String get lyricsSettingsRomanizeDesc;

  /// No description provided for @lyricsSettingsKeepAwake.
  ///
  /// In en, this message translates to:
  /// **'Keep the screen on'**
  String get lyricsSettingsKeepAwake;

  /// No description provided for @lyricsSettingsKeepAwakeDesc.
  ///
  /// In en, this message translates to:
  /// **'The screen stays on while the lyrics screen is open.'**
  String get lyricsSettingsKeepAwakeDesc;

  /// No description provided for @lyricsSettingsAutoFind.
  ///
  /// In en, this message translates to:
  /// **'Find lyrics for songs without any'**
  String get lyricsSettingsAutoFind;

  /// No description provided for @lyricsSettingsAutoFindDesc.
  ///
  /// In en, this message translates to:
  /// **'Searches your installed lyrics sources when a song has no lyrics on this device. With this off, Hilody no longer sends song titles to them by itself.'**
  String get lyricsSettingsAutoFindDesc;

  /// No description provided for @lyricsSettingsLocalFirst.
  ///
  /// In en, this message translates to:
  /// **'Lyrics on this device'**
  String get lyricsSettingsLocalFirst;

  /// No description provided for @lyricsSettingsLocalFirstCaption.
  ///
  /// In en, this message translates to:
  /// **'Synced lyrics always win over plain ones.'**
  String get lyricsSettingsLocalFirstCaption;

  /// No description provided for @lyricsSettingsLocalTag.
  ///
  /// In en, this message translates to:
  /// **'Lyrics in the music file first'**
  String get lyricsSettingsLocalTag;

  /// No description provided for @lyricsSettingsLocalTagSub.
  ///
  /// In en, this message translates to:
  /// **'Then the .lrc file'**
  String get lyricsSettingsLocalTagSub;

  /// No description provided for @lyricsSettingsLocalLrc.
  ///
  /// In en, this message translates to:
  /// **'.lrc file first'**
  String get lyricsSettingsLocalLrc;

  /// No description provided for @lyricsSettingsLocalLrcSub.
  ///
  /// In en, this message translates to:
  /// **'Then the lyrics in the music file'**
  String get lyricsSettingsLocalLrcSub;

  /// No description provided for @lyricsSettingsAutoSave.
  ///
  /// In en, this message translates to:
  /// **'Save found lyrics as .lrc'**
  String get lyricsSettingsAutoSave;

  /// No description provided for @lyricsSettingsAutoSaveDesc.
  ///
  /// In en, this message translates to:
  /// **'Writes an .lrc file next to the song when online lyrics are found.'**
  String get lyricsSettingsAutoSaveDesc;

  /// No description provided for @lyricsSettingsAddSource.
  ///
  /// In en, this message translates to:
  /// **'Add an online lyrics source'**
  String get lyricsSettingsAddSource;

  /// No description provided for @lyricsSettingsFloating.
  ///
  /// In en, this message translates to:
  /// **'Floating lyrics'**
  String get lyricsSettingsFloating;

  /// No description provided for @lyricsSettingsFloatingDesc.
  ///
  /// In en, this message translates to:
  /// **'A small lyrics window that stays above other windows.'**
  String get lyricsSettingsFloatingDesc;

  /// No description provided for @lyricsSettingsLockScreen.
  ///
  /// In en, this message translates to:
  /// **'Lyrics on the lock screen and notification'**
  String get lyricsSettingsLockScreen;

  /// No description provided for @lyricsSettingsLockScreenDesc.
  ///
  /// In en, this message translates to:
  /// **'The line being sung shows in the playback notification and on the lock screen.'**
  String get lyricsSettingsLockScreenDesc;

  /// No description provided for @lyricsSettingsTrService.
  ///
  /// In en, this message translates to:
  /// **'Default translation service'**
  String get lyricsSettingsTrService;

  /// No description provided for @lyricsSettingsTrServiceNone.
  ///
  /// In en, this message translates to:
  /// **'Not chosen'**
  String get lyricsSettingsTrServiceNone;

  /// No description provided for @lyricsSettingsTrTarget.
  ///
  /// In en, this message translates to:
  /// **'Default translation language'**
  String get lyricsSettingsTrTarget;

  /// No description provided for @lyricsSettingsTrAhead.
  ///
  /// In en, this message translates to:
  /// **'Translate ahead'**
  String get lyricsSettingsTrAhead;

  /// No description provided for @lyricsSettingsTrAheadNow.
  ///
  /// In en, this message translates to:
  /// **'Current song only'**
  String get lyricsSettingsTrAheadNow;

  /// No description provided for @lyricsSettingsAddTrService.
  ///
  /// In en, this message translates to:
  /// **'Add a translation service'**
  String get lyricsSettingsAddTrService;

  /// No description provided for @lyricsSettingsTrTargetAppNamed.
  ///
  /// In en, this message translates to:
  /// **'Follows the app language ({name})'**
  String lyricsSettingsTrTargetAppNamed(String name);

  /// No description provided for @lyricsSettingsTrTargetCaption.
  ///
  /// In en, this message translates to:
  /// **'Used for songs that have no language of their own.'**
  String get lyricsSettingsTrTargetCaption;

  /// No description provided for @lyricsSettingsTrSize.
  ///
  /// In en, this message translates to:
  /// **'Translation text size'**
  String get lyricsSettingsTrSize;

  /// No description provided for @lyricsSettingsTrSizeCaption.
  ///
  /// In en, this message translates to:
  /// **'The translation line under the lyrics, or the small original line when the translation replaces it. Applies to the lyrics screen, the Lyrics tab, the line under the cover and the lyrics card.'**
  String get lyricsSettingsTrSizeCaption;

  /// No description provided for @lyricsSettingsTrServiceNeedsConfig.
  ///
  /// In en, this message translates to:
  /// **'Needs setup: {fields}'**
  String lyricsSettingsTrServiceNeedsConfig(String fields);

  /// No description provided for @lyricsSettingsAddSpeech.
  ///
  /// In en, this message translates to:
  /// **'Add a speech-to-text plugin'**
  String get lyricsSettingsAddSpeech;

  /// No description provided for @lyricsSearchingTitle.
  ///
  /// In en, this message translates to:
  /// **'Searching for lyrics…'**
  String get lyricsSearchingTitle;

  /// No description provided for @lyricsSearchingMessage.
  ///
  /// In en, this message translates to:
  /// **'No lyrics on this device yet · searching {count, plural, =1{1 source} other{{count} sources}}.'**
  String lyricsSearchingMessage(int count);

  /// No description provided for @lyricsNoneAutoOffMessage.
  ///
  /// In en, this message translates to:
  /// **'No lyrics in the file or in an .lrc file next to the song. Automatic search is off.'**
  String get lyricsNoneAutoOffMessage;

  /// No description provided for @lyricsFindManually.
  ///
  /// In en, this message translates to:
  /// **'Search manually…'**
  String get lyricsFindManually;

  /// No description provided for @lyricsNotFoundAsked.
  ///
  /// In en, this message translates to:
  /// **'Searched {count, plural, =1{1 source} other{{count} sources}}.'**
  String lyricsNotFoundAsked(int count);

  /// No description provided for @lyricsNoSourceMessage.
  ///
  /// In en, this message translates to:
  /// **'No lyrics on this device and no online lyrics source yet.'**
  String get lyricsNoSourceMessage;

  /// No description provided for @lyricsAddSource.
  ///
  /// In en, this message translates to:
  /// **'Add an online lyrics source'**
  String get lyricsAddSource;

  /// No description provided for @lyricsInstrumentalTitle.
  ///
  /// In en, this message translates to:
  /// **'Instrumental'**
  String get lyricsInstrumentalTitle;

  /// No description provided for @lyricsInstrumentalMessage.
  ///
  /// In en, this message translates to:
  /// **'The lyrics source says this song is instrumental.'**
  String get lyricsInstrumentalMessage;

  /// No description provided for @lyricsInstrumentalFindOnline.
  ///
  /// In en, this message translates to:
  /// **'Not instrumental? Find lyrics online…'**
  String get lyricsInstrumentalFindOnline;

  /// No description provided for @lyricsFailNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network error searching {count, plural, =1{1 source} other{{count} sources}}'**
  String lyricsFailNetwork(int count);

  /// No description provided for @lyricsFailNeedsConfig.
  ///
  /// In en, this message translates to:
  /// **'The sources need setting up'**
  String get lyricsFailNeedsConfig;

  /// No description provided for @lyricsFailNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'The lyrics sources did not answer'**
  String get lyricsFailNoAnswer;

  /// No description provided for @lyricsFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'{reason}.'**
  String lyricsFailedMessage(String reason);

  /// No description provided for @lyricsFailedRetryAt.
  ///
  /// In en, this message translates to:
  /// **'Trying again at {time}.'**
  String lyricsFailedRetryAt(String time);

  /// No description provided for @lyricsFailedMessageRetry.
  ///
  /// In en, this message translates to:
  /// **'{reason} · trying again at {time}.'**
  String lyricsFailedMessageRetry(String reason, String time);

  /// No description provided for @lyricsPausedMessage.
  ///
  /// In en, this message translates to:
  /// **'The lyrics sources are paused until {time}: the server reported too many requests. Hilody searches again then.'**
  String lyricsPausedMessage(String time);

  /// No description provided for @lyricsKindKaraoke.
  ///
  /// In en, this message translates to:
  /// **'Karaoke'**
  String get lyricsKindKaraoke;

  /// No description provided for @lyricsKindSynced.
  ///
  /// In en, this message translates to:
  /// **'Synced'**
  String get lyricsKindSynced;

  /// No description provided for @lyricsKindPlain.
  ///
  /// In en, this message translates to:
  /// **'Plain'**
  String get lyricsKindPlain;

  /// No description provided for @lyricsOnlineLabel.
  ///
  /// In en, this message translates to:
  /// **'{plugin} · {kind}'**
  String lyricsOnlineLabel(String plugin, String kind);

  /// No description provided for @lyricsLabelSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get lyricsLabelSearching;

  /// No description provided for @lyricsLabelFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t find lyrics'**
  String get lyricsLabelFailed;

  /// No description provided for @lyricsLabelPaused.
  ///
  /// In en, this message translates to:
  /// **'Lyrics sources paused'**
  String get lyricsLabelPaused;

  /// No description provided for @lyricsChoiceOnline.
  ///
  /// In en, this message translates to:
  /// **'Online lyrics'**
  String get lyricsChoiceOnline;

  /// No description provided for @lyricsOnlineAuto.
  ///
  /// In en, this message translates to:
  /// **'found automatically'**
  String get lyricsOnlineAuto;

  /// No description provided for @lyricsOnlineKept.
  ///
  /// In en, this message translates to:
  /// **'kept'**
  String get lyricsOnlineKept;

  /// No description provided for @lyricsOnlineRemoved.
  ///
  /// In en, this message translates to:
  /// **'plugin removed'**
  String get lyricsOnlineRemoved;

  /// No description provided for @lyricsOnlineInstrumental.
  ///
  /// In en, this message translates to:
  /// **'Instrumental'**
  String get lyricsOnlineInstrumental;

  /// No description provided for @lyricsStatusSearching.
  ///
  /// In en, this message translates to:
  /// **'No lyrics on this device · searching {count, plural, =1{1 source} other{{count} sources}}'**
  String lyricsStatusSearching(int count);

  /// No description provided for @lyricsStatusNotFound.
  ///
  /// In en, this message translates to:
  /// **'No lyrics found, even in {count, plural, =1{1 source} other{{count} sources}}'**
  String lyricsStatusNotFound(int count);

  /// No description provided for @lyricsStatusAutoOff.
  ///
  /// In en, this message translates to:
  /// **'No lyrics on this device · automatic search is off'**
  String get lyricsStatusAutoOff;

  /// No description provided for @lyricsStatusNoSource.
  ///
  /// In en, this message translates to:
  /// **'No lyrics on this device · no online source yet'**
  String get lyricsStatusNoSource;

  /// No description provided for @lyricsStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t find lyrics · {reason}'**
  String lyricsStatusFailed(String reason);

  /// No description provided for @lyricsStatusFailedRetry.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t find lyrics · {reason} · trying again at {time}'**
  String lyricsStatusFailedRetry(String reason, String time);

  /// No description provided for @lyricsFailShortNetwork.
  ///
  /// In en, this message translates to:
  /// **'network error'**
  String get lyricsFailShortNetwork;

  /// No description provided for @lyricsFailShortNeedsConfig.
  ///
  /// In en, this message translates to:
  /// **'needs setting up'**
  String get lyricsFailShortNeedsConfig;

  /// No description provided for @lyricsFailShortNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'no answer'**
  String get lyricsFailShortNoAnswer;

  /// No description provided for @lyricsStatusPaused.
  ///
  /// In en, this message translates to:
  /// **'The lyrics sources are paused until {time} (the server reported too many requests)'**
  String lyricsStatusPaused(String time);

  /// No description provided for @lyricsFindOnlineSub.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 source} other{{count} sources}}'**
  String lyricsFindOnlineSub(int count);

  /// No description provided for @lyricsAddSourceSub.
  ///
  /// In en, this message translates to:
  /// **'No lyrics plugin installed · open the plugin store'**
  String get lyricsAddSourceSub;

  /// No description provided for @lyricsChoiceReject.
  ///
  /// In en, this message translates to:
  /// **'Wrong song'**
  String get lyricsChoiceReject;

  /// No description provided for @lyricsChoiceKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep this copy'**
  String get lyricsChoiceKeep;

  /// No description provided for @lyricsStatusEnableAuto.
  ///
  /// In en, this message translates to:
  /// **'Turn on auto search'**
  String get lyricsStatusEnableAuto;

  /// No description provided for @lyricsPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose lyrics'**
  String get lyricsPickerTitle;

  /// No description provided for @lyricsPickerBack.
  ///
  /// In en, this message translates to:
  /// **'Back to Lyrics for this song'**
  String get lyricsPickerBack;

  /// No description provided for @lyricsPickerSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Song, artist'**
  String get lyricsPickerSearchHint;

  /// No description provided for @lyricsPickerFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All sources'**
  String get lyricsPickerFilterAll;

  /// No description provided for @lyricsPickerDeltaEqual.
  ///
  /// In en, this message translates to:
  /// **'±0 s'**
  String get lyricsPickerDeltaEqual;

  /// No description provided for @lyricsPickerDeltaEqualTip.
  ///
  /// In en, this message translates to:
  /// **'Same length as the song'**
  String get lyricsPickerDeltaEqualTip;

  /// No description provided for @lyricsPickerDeltaLonger.
  ///
  /// In en, this message translates to:
  /// **'+{seconds} s'**
  String lyricsPickerDeltaLonger(int seconds);

  /// No description provided for @lyricsPickerDeltaShorter.
  ///
  /// In en, this message translates to:
  /// **'−{seconds} s'**
  String lyricsPickerDeltaShorter(int seconds);

  /// No description provided for @lyricsPickerDeltaLongerTip.
  ///
  /// In en, this message translates to:
  /// **'{seconds} seconds longer than the song: may be another version (live, remix…)'**
  String lyricsPickerDeltaLongerTip(int seconds);

  /// No description provided for @lyricsPickerDeltaShorterTip.
  ///
  /// In en, this message translates to:
  /// **'{seconds} seconds shorter than the song: may be another version (live, remix…)'**
  String lyricsPickerDeltaShorterTip(int seconds);

  /// No description provided for @lyricsPickerDeltaLongerNearTip.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s longer than the song'**
  String lyricsPickerDeltaLongerNearTip(int seconds);

  /// No description provided for @lyricsPickerDeltaShorterNearTip.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s shorter than the song'**
  String lyricsPickerDeltaShorterNearTip(int seconds);

  /// No description provided for @lyricsPickerOpenPlugin.
  ///
  /// In en, this message translates to:
  /// **'Open plugin page'**
  String get lyricsPickerOpenPlugin;

  /// No description provided for @lyricsPickerEmptyNotFound.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Nothing found in 1 source} other{Nothing found in {count} sources}}'**
  String lyricsPickerEmptyNotFound(int count);

  /// No description provided for @lyricsPickerPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get lyricsPickerPreview;

  /// No description provided for @lyricsPickerPreviewFrom.
  ///
  /// In en, this message translates to:
  /// **'Preview · {name}'**
  String lyricsPickerPreviewFrom(String name);

  /// No description provided for @lyricsPickerPickOne.
  ///
  /// In en, this message translates to:
  /// **'Choose a result'**
  String get lyricsPickerPickOne;

  /// No description provided for @lyricsPickerPreviewBack.
  ///
  /// In en, this message translates to:
  /// **'Back to the list'**
  String get lyricsPickerPreviewBack;

  /// No description provided for @lyricsPickerPreviewBackLabel.
  ///
  /// In en, this message translates to:
  /// **'Back to the results'**
  String get lyricsPickerPreviewBackLabel;

  /// No description provided for @lyricsPickerPlainNote.
  ///
  /// In en, this message translates to:
  /// **'Plain lyrics, no timestamps'**
  String get lyricsPickerPlainNote;

  /// No description provided for @lyricsPickerPreviewLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading lyrics…'**
  String get lyricsPickerPreviewLoading;

  /// No description provided for @lyricsPickerPreviewFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load the lyrics of this result'**
  String get lyricsPickerPreviewFailed;

  /// No description provided for @lyricsPickerPreviewMissing.
  ///
  /// In en, this message translates to:
  /// **'This result has no lyrics'**
  String get lyricsPickerPreviewMissing;

  /// No description provided for @lyricsPickerPreviewInstrumental.
  ///
  /// In en, this message translates to:
  /// **'Instrumental'**
  String get lyricsPickerPreviewInstrumental;

  /// No description provided for @lyricsPickerFootNote.
  ///
  /// In en, this message translates to:
  /// **'For this song only'**
  String get lyricsPickerFootNote;

  /// No description provided for @lyricsPickerCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get lyricsPickerCancel;

  /// No description provided for @lyricsPickerUse.
  ///
  /// In en, this message translates to:
  /// **'Use these lyrics'**
  String get lyricsPickerUse;

  /// No description provided for @lyricsPickerSourcesTitle.
  ///
  /// In en, this message translates to:
  /// **'Search sources'**
  String get lyricsPickerSourcesTitle;

  /// No description provided for @lyricsPickerSourcesAll.
  ///
  /// In en, this message translates to:
  /// **'All sources'**
  String get lyricsPickerSourcesAll;

  /// No description provided for @lyricsPickerSourcesResults.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 result} other{{count} results}}'**
  String lyricsPickerSourcesResults(int count);

  /// No description provided for @lyricsPickerSourcesNone.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get lyricsPickerSourcesNone;

  /// No description provided for @lyricsPickerClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear the search text'**
  String get lyricsPickerClearSearch;

  /// No description provided for @lyricsKeepFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the lyrics. Try again.'**
  String get lyricsKeepFailed;

  /// No description provided for @lyricsToastKept.
  ///
  /// In en, this message translates to:
  /// **'Kept the {plugin} copy for this song'**
  String lyricsToastKept(String plugin);

  /// No description provided for @lyricsToastRefusedAuto.
  ///
  /// In en, this message translates to:
  /// **'Dropped this copy, searching again…'**
  String get lyricsToastRefusedAuto;

  /// No description provided for @lyricsToastRefusedKept.
  ///
  /// In en, this message translates to:
  /// **'Dropped the kept copy'**
  String get lyricsToastRefusedKept;

  /// No description provided for @lyricsToastChosen.
  ///
  /// In en, this message translates to:
  /// **'Chose the lyrics from {plugin} for this song'**
  String lyricsToastChosen(String plugin);

  /// No description provided for @lyricsSettingsAutoFindNone.
  ///
  /// In en, this message translates to:
  /// **'No lyrics source installed · add one below'**
  String get lyricsSettingsAutoFindNone;

  /// No description provided for @lyricsSettingsSourcesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 source} other{{count} sources}}'**
  String lyricsSettingsSourcesCount(int count);

  /// No description provided for @lyricsSettingsSourcesHint.
  ///
  /// In en, this message translates to:
  /// **'Hilody asks the sources that find lyrics most often first, then picks the best match. Lyrics on this device are still used first. For online songs, the plugin that plays the song is asked too. To remove a source, uninstall it on its plugin page.'**
  String get lyricsSettingsSourcesHint;

  /// No description provided for @lyricsSettingsSourceRepo.
  ///
  /// In en, this message translates to:
  /// **'Plugin · v{version}'**
  String lyricsSettingsSourceRepo(int version);

  /// No description provided for @lyricsSettingsSourceFile.
  ///
  /// In en, this message translates to:
  /// **'Installed from a file · v{version}'**
  String lyricsSettingsSourceFile(int version);

  /// No description provided for @lyricsSettingsSourceLink.
  ///
  /// In en, this message translates to:
  /// **'Installed from a link · v{version}'**
  String lyricsSettingsSourceLink(int version);

  /// No description provided for @lyricsSettingsSourceNeedsConfig.
  ///
  /// In en, this message translates to:
  /// **'Needs setup'**
  String get lyricsSettingsSourceNeedsConfig;

  /// No description provided for @lyricsSettingsSourcePaused.
  ///
  /// In en, this message translates to:
  /// **'Paused until {time}'**
  String lyricsSettingsSourcePaused(String time);

  /// No description provided for @lyricsSettingsSourceBroken.
  ///
  /// In en, this message translates to:
  /// **'Broken package'**
  String get lyricsSettingsSourceBroken;

  /// No description provided for @lyricsInfoGroup.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get lyricsInfoGroup;

  /// No description provided for @lyricsInfoSourceRow.
  ///
  /// In en, this message translates to:
  /// **'Lyrics source'**
  String get lyricsInfoSourceRow;

  /// No description provided for @lyricsInfoSourceTag.
  ///
  /// In en, this message translates to:
  /// **'In the file\'s tags'**
  String get lyricsInfoSourceTag;

  /// No description provided for @lyricsInfoSourceLrc.
  ///
  /// In en, this message translates to:
  /// **'.lrc file next to the song · {name}'**
  String lyricsInfoSourceLrc(String name);

  /// No description provided for @lyricsInfoSourceLrcBare.
  ///
  /// In en, this message translates to:
  /// **'.lrc file next to the song'**
  String get lyricsInfoSourceLrcBare;

  /// No description provided for @lyricsInfoSourceKept.
  ///
  /// In en, this message translates to:
  /// **'Kept online copy · {plugin}'**
  String lyricsInfoSourceKept(String plugin);

  /// No description provided for @lyricsInfoNone.
  ///
  /// In en, this message translates to:
  /// **'No lyrics yet'**
  String get lyricsInfoNone;

  /// No description provided for @lyricsInfoNoneHint.
  ///
  /// In en, this message translates to:
  /// **'Add lyrics from the song menu › Lyrics source'**
  String get lyricsInfoNoneHint;

  /// No description provided for @lyricsInfoLines.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line} other{{count} lines}}'**
  String lyricsInfoLines(int count);

  /// No description provided for @lyricsInfoSeeAll.
  ///
  /// In en, this message translates to:
  /// **'See all lyrics'**
  String get lyricsInfoSeeAll;

  /// No description provided for @lyricsInfoCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy lyrics'**
  String get lyricsInfoCopy;

  /// No description provided for @lyricsInfoCopied.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Lyrics copied (1 line)} other{Lyrics copied ({count} lines)}}'**
  String lyricsInfoCopied(int count);

  /// No description provided for @lyricsInfoShowStamps.
  ///
  /// In en, this message translates to:
  /// **'Show timestamps'**
  String get lyricsInfoShowStamps;

  /// No description provided for @lyricsInfoHideStamps.
  ///
  /// In en, this message translates to:
  /// **'Hide timestamps'**
  String get lyricsInfoHideStamps;

  /// No description provided for @lyricsInfoUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the lyrics'**
  String get lyricsInfoUnreadable;

  /// No description provided for @lyricsTranslationCredit.
  ///
  /// In en, this message translates to:
  /// **'Translated by {by} · {language}'**
  String lyricsTranslationCredit(String by, String language);

  /// No description provided for @lyricsTranslationCreditPartial.
  ///
  /// In en, this message translates to:
  /// **'Translated by {by} · {language} · partial {done}/{total} lines'**
  String lyricsTranslationCreditPartial(
    String by,
    String language,
    int done,
    int total,
  );

  /// No description provided for @lyricsTranslationCreditOther.
  ///
  /// In en, this message translates to:
  /// **'Existing translation from {plugin}'**
  String lyricsTranslationCreditOther(String plugin);

  /// No description provided for @lyricsLangVi.
  ///
  /// In en, this message translates to:
  /// **'Vietnamese'**
  String get lyricsLangVi;

  /// No description provided for @lyricsLangEn.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get lyricsLangEn;

  /// No description provided for @lyricsLangJa.
  ///
  /// In en, this message translates to:
  /// **'Japanese'**
  String get lyricsLangJa;

  /// No description provided for @lyricsLangKo.
  ///
  /// In en, this message translates to:
  /// **'Korean'**
  String get lyricsLangKo;

  /// No description provided for @lyricsLangZhHans.
  ///
  /// In en, this message translates to:
  /// **'Chinese (Simplified)'**
  String get lyricsLangZhHans;

  /// No description provided for @lyricsLangZhHant.
  ///
  /// In en, this message translates to:
  /// **'Chinese (Traditional)'**
  String get lyricsLangZhHant;

  /// No description provided for @lyricsLangFr.
  ///
  /// In en, this message translates to:
  /// **'French'**
  String get lyricsLangFr;

  /// No description provided for @lyricsLangDe.
  ///
  /// In en, this message translates to:
  /// **'German'**
  String get lyricsLangDe;

  /// No description provided for @lyricsLangEs.
  ///
  /// In en, this message translates to:
  /// **'Spanish'**
  String get lyricsLangEs;

  /// No description provided for @lyricsLangIt.
  ///
  /// In en, this message translates to:
  /// **'Italian'**
  String get lyricsLangIt;

  /// No description provided for @lyricsLangRu.
  ///
  /// In en, this message translates to:
  /// **'Russian'**
  String get lyricsLangRu;

  /// No description provided for @lyricsLangPt.
  ///
  /// In en, this message translates to:
  /// **'Portuguese'**
  String get lyricsLangPt;

  /// No description provided for @lyricsLangTh.
  ///
  /// In en, this message translates to:
  /// **'Thai'**
  String get lyricsLangTh;

  /// No description provided for @lyricsLangId.
  ///
  /// In en, this message translates to:
  /// **'Indonesian'**
  String get lyricsLangId;

  /// No description provided for @lyricsLangHi.
  ///
  /// In en, this message translates to:
  /// **'Hindi'**
  String get lyricsLangHi;

  /// No description provided for @lyricsLangAr.
  ///
  /// In en, this message translates to:
  /// **'Arabic'**
  String get lyricsLangAr;

  /// No description provided for @lyricsLangNl.
  ///
  /// In en, this message translates to:
  /// **'Dutch'**
  String get lyricsLangNl;

  /// No description provided for @lyricsLangSv.
  ///
  /// In en, this message translates to:
  /// **'Swedish'**
  String get lyricsLangSv;

  /// No description provided for @lyricsLangPl.
  ///
  /// In en, this message translates to:
  /// **'Polish'**
  String get lyricsLangPl;

  /// No description provided for @lyricsLangTr.
  ///
  /// In en, this message translates to:
  /// **'Turkish'**
  String get lyricsLangTr;

  /// No description provided for @lyricsLangUk.
  ///
  /// In en, this message translates to:
  /// **'Ukrainian'**
  String get lyricsLangUk;

  /// No description provided for @lyricsLangCs.
  ///
  /// In en, this message translates to:
  /// **'Czech'**
  String get lyricsLangCs;

  /// No description provided for @lyricsLangEl.
  ///
  /// In en, this message translates to:
  /// **'Greek'**
  String get lyricsLangEl;

  /// No description provided for @lyricsLangFa.
  ///
  /// In en, this message translates to:
  /// **'Persian'**
  String get lyricsLangFa;

  /// No description provided for @lyricsLangRo.
  ///
  /// In en, this message translates to:
  /// **'Romanian'**
  String get lyricsLangRo;

  /// No description provided for @lyricsLangMs.
  ///
  /// In en, this message translates to:
  /// **'Malay'**
  String get lyricsLangMs;

  /// No description provided for @lyricsLangHe.
  ///
  /// In en, this message translates to:
  /// **'Hebrew'**
  String get lyricsLangHe;

  /// No description provided for @lyricsLangFi.
  ///
  /// In en, this message translates to:
  /// **'Finnish'**
  String get lyricsLangFi;

  /// No description provided for @lyricsLangDa.
  ///
  /// In en, this message translates to:
  /// **'Danish'**
  String get lyricsLangDa;

  /// No description provided for @lyricsLangNo.
  ///
  /// In en, this message translates to:
  /// **'Norwegian'**
  String get lyricsLangNo;

  /// No description provided for @lyricsLangHu.
  ///
  /// In en, this message translates to:
  /// **'Hungarian'**
  String get lyricsLangHu;

  /// No description provided for @lyricsLangCy.
  ///
  /// In en, this message translates to:
  /// **'Welsh'**
  String get lyricsLangCy;

  /// No description provided for @lyricsLangSk.
  ///
  /// In en, this message translates to:
  /// **'Slovak'**
  String get lyricsLangSk;

  /// No description provided for @lyricsLangSq.
  ///
  /// In en, this message translates to:
  /// **'Albanian'**
  String get lyricsLangSq;

  /// No description provided for @lyricsLangHy.
  ///
  /// In en, this message translates to:
  /// **'Armenian'**
  String get lyricsLangHy;

  /// No description provided for @lyricsLangEu.
  ///
  /// In en, this message translates to:
  /// **'Basque'**
  String get lyricsLangEu;

  /// No description provided for @lyricsLangMy.
  ///
  /// In en, this message translates to:
  /// **'Burmese'**
  String get lyricsLangMy;

  /// No description provided for @lyricsLangKa.
  ///
  /// In en, this message translates to:
  /// **'Georgian'**
  String get lyricsLangKa;

  /// No description provided for @lyricsLangIs.
  ///
  /// In en, this message translates to:
  /// **'Icelandic'**
  String get lyricsLangIs;

  /// No description provided for @lyricsLangMk.
  ///
  /// In en, this message translates to:
  /// **'Macedonian'**
  String get lyricsLangMk;

  /// No description provided for @lyricsLangMi.
  ///
  /// In en, this message translates to:
  /// **'Māori'**
  String get lyricsLangMi;

  /// No description provided for @lyricsTranslateTitle.
  ///
  /// In en, this message translates to:
  /// **'Translate lyrics'**
  String get lyricsTranslateTitle;

  /// No description provided for @lyricsTranslateSettings.
  ///
  /// In en, this message translates to:
  /// **'Translation settings'**
  String get lyricsTranslateSettings;

  /// No description provided for @lyricsTranslatePreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get lyricsTranslatePreview;

  /// No description provided for @lyricsTranslateDisplay.
  ///
  /// In en, this message translates to:
  /// **'How the translation shows'**
  String get lyricsTranslateDisplay;

  /// No description provided for @lyricsTranslateDisplayUnder.
  ///
  /// In en, this message translates to:
  /// **'Below line'**
  String get lyricsTranslateDisplayUnder;

  /// No description provided for @lyricsTranslateDisplayReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace line'**
  String get lyricsTranslateDisplayReplace;

  /// No description provided for @lyricsTranslateRetranslate.
  ///
  /// In en, this message translates to:
  /// **'Translate again'**
  String get lyricsTranslateRetranslate;

  /// No description provided for @lyricsTranslateSection.
  ///
  /// In en, this message translates to:
  /// **'Translation'**
  String get lyricsTranslateSection;

  /// No description provided for @lyricsTranslateSourceAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto-detect'**
  String get lyricsTranslateSourceAuto;

  /// No description provided for @lyricsTranslateSourceDetected.
  ///
  /// In en, this message translates to:
  /// **'{language} · detected'**
  String lyricsTranslateSourceDetected(String language);

  /// No description provided for @lyricsTranslateSourceHint.
  ///
  /// In en, this message translates to:
  /// **'Language of the lyrics, detected by the translation service'**
  String get lyricsTranslateSourceHint;

  /// No description provided for @lyricsTranslateSwitch.
  ///
  /// In en, this message translates to:
  /// **'Show translation'**
  String get lyricsTranslateSwitch;

  /// No description provided for @lyricsTranslateTarget.
  ///
  /// In en, this message translates to:
  /// **'Translate into {language}'**
  String lyricsTranslateTarget(String language);

  /// No description provided for @lyricsTranslateNoPluginTitle.
  ///
  /// In en, this message translates to:
  /// **'No translation plugin yet'**
  String get lyricsTranslateNoPluginTitle;

  /// No description provided for @lyricsTranslateNoPluginBody.
  ///
  /// In en, this message translates to:
  /// **'Install a translation plugin from the plugin store to translate lyrics.'**
  String get lyricsTranslateNoPluginBody;

  /// No description provided for @lyricsTranslateOpenStore.
  ///
  /// In en, this message translates to:
  /// **'Open plugin store'**
  String get lyricsTranslateOpenStore;

  /// No description provided for @lyricsTranslateServiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get lyricsTranslateServiceTitle;

  /// No description provided for @lyricsTranslateServiceUnset.
  ///
  /// In en, this message translates to:
  /// **'No service chosen'**
  String get lyricsTranslateServiceUnset;

  /// No description provided for @lyricsTranslateServiceGone.
  ///
  /// In en, this message translates to:
  /// **'The default service was removed, choose another'**
  String get lyricsTranslateServiceGone;

  /// No description provided for @lyricsTranslateServiceScope.
  ///
  /// In en, this message translates to:
  /// **'Default for every song'**
  String get lyricsTranslateServiceScope;

  /// No description provided for @lyricsTranslateAiTag.
  ///
  /// In en, this message translates to:
  /// **'AI'**
  String get lyricsTranslateAiTag;

  /// No description provided for @lyricsTranslateTuneTitle.
  ///
  /// In en, this message translates to:
  /// **'AI tuning'**
  String get lyricsTranslateTuneTitle;

  /// No description provided for @lyricsTranslatePhoneticSection.
  ///
  /// In en, this message translates to:
  /// **'Transliteration'**
  String get lyricsTranslatePhoneticSection;

  /// No description provided for @lyricsTranslatePhoneticLanguageHint.
  ///
  /// In en, this message translates to:
  /// **'Language of the lyrics'**
  String get lyricsTranslatePhoneticLanguageHint;

  /// No description provided for @lyricsTranslatePhoneticForSong.
  ///
  /// In en, this message translates to:
  /// **'Transliteration for this song'**
  String get lyricsTranslatePhoneticForSong;

  /// No description provided for @lyricsTranslatePhoneticBothShort.
  ///
  /// In en, this message translates to:
  /// **'Furigana + Romaji'**
  String get lyricsTranslatePhoneticBothShort;

  /// No description provided for @lyricsTranslatePhoneticFuriganaShort.
  ///
  /// In en, this message translates to:
  /// **'Furigana'**
  String get lyricsTranslatePhoneticFuriganaShort;

  /// No description provided for @lyricsTranslatePhoneticRomajiShort.
  ///
  /// In en, this message translates to:
  /// **'Romaji'**
  String get lyricsTranslatePhoneticRomajiShort;

  /// No description provided for @lyricsTranslatePhoneticPinyinBothShort.
  ///
  /// In en, this message translates to:
  /// **'Above and below'**
  String get lyricsTranslatePhoneticPinyinBothShort;

  /// No description provided for @lyricsTranslatePhoneticOnDevice.
  ///
  /// In en, this message translates to:
  /// **'On device'**
  String get lyricsTranslatePhoneticOnDevice;

  /// No description provided for @lyricsTranslatePhoneticOff.
  ///
  /// In en, this message translates to:
  /// **'Transliteration is off'**
  String get lyricsTranslatePhoneticOff;

  /// No description provided for @lyricsTranslatePhoneticOffDesc.
  ///
  /// In en, this message translates to:
  /// **'Turn it on again in Settings › Lyrics › Transliteration'**
  String get lyricsTranslatePhoneticOffDesc;

  /// No description provided for @lyricsTranslatePhoneticGlobal.
  ///
  /// In en, this message translates to:
  /// **'Default for every song'**
  String get lyricsTranslatePhoneticGlobal;

  /// No description provided for @lyricsTranslatePhoneticPerSong.
  ///
  /// In en, this message translates to:
  /// **'This song only · default: {value}'**
  String lyricsTranslatePhoneticPerSong(String value);

  /// No description provided for @lyricsTranslatePhoneticStyleTitle.
  ///
  /// In en, this message translates to:
  /// **'Transliteration style'**
  String get lyricsTranslatePhoneticStyleTitle;

  /// No description provided for @lyricsTranslatePhoneticSourceTitle.
  ///
  /// In en, this message translates to:
  /// **'Transliteration source'**
  String get lyricsTranslatePhoneticSourceTitle;

  /// No description provided for @lyricsTranslatePhoneticReset.
  ///
  /// In en, this message translates to:
  /// **'Use the default for this song'**
  String get lyricsTranslatePhoneticReset;

  /// No description provided for @lyricsTranslatePhoneticResetDesc.
  ///
  /// In en, this message translates to:
  /// **'Back to {value}'**
  String lyricsTranslatePhoneticResetDesc(String value);

  /// No description provided for @lyricsTranslatePhoneticSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save transliteration choice'**
  String get lyricsTranslatePhoneticSaveFailed;

  /// No description provided for @lyricsTranslateWorking.
  ///
  /// In en, this message translates to:
  /// **'Translating…'**
  String get lyricsTranslateWorking;

  /// No description provided for @lyricsTranslateWorkingCount.
  ///
  /// In en, this message translates to:
  /// **'Translating… {done}/{total} lines'**
  String lyricsTranslateWorkingCount(int done, int total);

  /// No description provided for @lyricsTranslateWorkingAgain.
  ///
  /// In en, this message translates to:
  /// **'Translating again…'**
  String get lyricsTranslateWorkingAgain;

  /// No description provided for @lyricsTranslateWorkingAgainCount.
  ///
  /// In en, this message translates to:
  /// **'Translating again… {done}/{total} lines'**
  String lyricsTranslateWorkingAgainCount(int done, int total);

  /// No description provided for @lyricsTranslateCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get lyricsTranslateCancel;

  /// No description provided for @lyricsTranslateSame.
  ///
  /// In en, this message translates to:
  /// **'The lyrics already are in {language} (per {service})'**
  String lyricsTranslateSame(String language, String service);

  /// No description provided for @lyricsTranslatePartialTitle.
  ///
  /// In en, this message translates to:
  /// **'Only {done}/{total} lines translated'**
  String lyricsTranslatePartialTitle(int done, int total);

  /// No description provided for @lyricsTranslatePartialLine.
  ///
  /// In en, this message translates to:
  /// **'The rest failed: {reason}'**
  String lyricsTranslatePartialLine(String reason);

  /// No description provided for @lyricsTranslatePausedTitle.
  ///
  /// In en, this message translates to:
  /// **'{service} is paused'**
  String lyricsTranslatePausedTitle(String service);

  /// No description provided for @lyricsTranslatePausedLine.
  ///
  /// In en, this message translates to:
  /// **'The server reports too many requests (429) · Hilody translates again after {time}'**
  String lyricsTranslatePausedLine(String time);

  /// No description provided for @lyricsTranslateNetworkTitle.
  ///
  /// In en, this message translates to:
  /// **'Cannot reach {service}'**
  String lyricsTranslateNetworkTitle(String service);

  /// No description provided for @lyricsTranslateNetworkLine.
  ///
  /// In en, this message translates to:
  /// **'Network error or timeout'**
  String get lyricsTranslateNetworkLine;

  /// No description provided for @lyricsTranslateServerTitle.
  ///
  /// In en, this message translates to:
  /// **'{service} has an error'**
  String lyricsTranslateServerTitle(String service);

  /// No description provided for @lyricsTranslateServerLine.
  ///
  /// In en, this message translates to:
  /// **'The service\'s server returned an error'**
  String get lyricsTranslateServerLine;

  /// No description provided for @lyricsTranslateQuotaTitle.
  ///
  /// In en, this message translates to:
  /// **'{service} is out of quota'**
  String lyricsTranslateQuotaTitle(String service);

  /// No description provided for @lyricsTranslateQuotaLine.
  ///
  /// In en, this message translates to:
  /// **'This API key has no translations left · wait for the next period or change service'**
  String get lyricsTranslateQuotaLine;

  /// No description provided for @lyricsTranslateBadKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'{service} reports an error'**
  String lyricsTranslateBadKeyTitle(String service);

  /// No description provided for @lyricsTranslateBadKeyLine.
  ///
  /// In en, this message translates to:
  /// **'The API key is invalid or expired'**
  String get lyricsTranslateBadKeyLine;

  /// No description provided for @lyricsTranslateConfigTitle.
  ///
  /// In en, this message translates to:
  /// **'{service} needs to be set up'**
  String lyricsTranslateConfigTitle(String service);

  /// No description provided for @lyricsTranslateConfigLine.
  ///
  /// In en, this message translates to:
  /// **'Missing: {fields}'**
  String lyricsTranslateConfigLine(String fields);

  /// No description provided for @lyricsTranslateInvalidTitle.
  ///
  /// In en, this message translates to:
  /// **'The translation has the wrong number of lines'**
  String get lyricsTranslateInvalidTitle;

  /// No description provided for @lyricsTranslateInvalidLine.
  ///
  /// In en, this message translates to:
  /// **'{service} returned a different number of lines than the lyrics'**
  String lyricsTranslateInvalidLine(String service);

  /// No description provided for @lyricsTranslateTooLongTitle.
  ///
  /// In en, this message translates to:
  /// **'The lyrics are too long to translate'**
  String get lyricsTranslateTooLongTitle;

  /// No description provided for @lyricsTranslateTooLongLine.
  ///
  /// In en, this message translates to:
  /// **'The lyrics exceed what {service} translates in one run'**
  String lyricsTranslateTooLongLine(String service);

  /// No description provided for @lyricsTranslateUnsupportedTitle.
  ///
  /// In en, this message translates to:
  /// **'{service} does not translate into {language}'**
  String lyricsTranslateUnsupportedTitle(String service, String language);

  /// No description provided for @lyricsTranslateUnsupportedLine.
  ///
  /// In en, this message translates to:
  /// **'Choose another language or change service'**
  String get lyricsTranslateUnsupportedLine;

  /// No description provided for @lyricsTranslateGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'The translation service was removed'**
  String get lyricsTranslateGoneTitle;

  /// No description provided for @lyricsTranslateGoneLine.
  ///
  /// In en, this message translates to:
  /// **'Choose another service to keep translating'**
  String get lyricsTranslateGoneLine;

  /// No description provided for @lyricsTranslateUnsetTitle.
  ///
  /// In en, this message translates to:
  /// **'No translation service chosen'**
  String get lyricsTranslateUnsetTitle;

  /// No description provided for @lyricsTranslateUnsetLine.
  ///
  /// In en, this message translates to:
  /// **'The lyrics are sent only after you choose'**
  String get lyricsTranslateUnsetLine;

  /// No description provided for @lyricsTranslateReasonPaused.
  ///
  /// In en, this message translates to:
  /// **'{service} is paused'**
  String lyricsTranslateReasonPaused(String service);

  /// No description provided for @lyricsTranslateReasonNetwork.
  ///
  /// In en, this message translates to:
  /// **'cannot reach {service}'**
  String lyricsTranslateReasonNetwork(String service);

  /// No description provided for @lyricsTranslateReasonServer.
  ///
  /// In en, this message translates to:
  /// **'{service} has an error'**
  String lyricsTranslateReasonServer(String service);

  /// No description provided for @lyricsTranslateReasonQuota.
  ///
  /// In en, this message translates to:
  /// **'{service} is out of quota'**
  String lyricsTranslateReasonQuota(String service);

  /// No description provided for @lyricsTranslateReasonBadKey.
  ///
  /// In en, this message translates to:
  /// **'the API key is invalid or expired'**
  String get lyricsTranslateReasonBadKey;

  /// No description provided for @lyricsTranslateReasonConfig.
  ///
  /// In en, this message translates to:
  /// **'{service} needs to be set up'**
  String lyricsTranslateReasonConfig(String service);

  /// No description provided for @lyricsTranslateReasonInvalid.
  ///
  /// In en, this message translates to:
  /// **'the translation had the wrong number of lines'**
  String get lyricsTranslateReasonInvalid;

  /// No description provided for @lyricsTranslateReasonTooLong.
  ///
  /// In en, this message translates to:
  /// **'the lyrics are too long to translate'**
  String get lyricsTranslateReasonTooLong;

  /// No description provided for @lyricsTranslateReasonUnsupported.
  ///
  /// In en, this message translates to:
  /// **'{service} does not translate into {language}'**
  String lyricsTranslateReasonUnsupported(String service, String language);

  /// No description provided for @lyricsTranslateReasonGone.
  ///
  /// In en, this message translates to:
  /// **'the service was removed'**
  String get lyricsTranslateReasonGone;

  /// No description provided for @lyricsTranslateReasonNoService.
  ///
  /// In en, this message translates to:
  /// **'no service chosen'**
  String get lyricsTranslateReasonNoService;

  /// No description provided for @lyricsTranslateRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get lyricsTranslateRetry;

  /// No description provided for @lyricsTranslateConfigure.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get lyricsTranslateConfigure;

  /// No description provided for @lyricsTranslateChangeService.
  ///
  /// In en, this message translates to:
  /// **'Change service'**
  String get lyricsTranslateChangeService;

  /// No description provided for @lyricsTranslateChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get lyricsTranslateChoose;

  /// No description provided for @lyricsTranslateBarOtherLine.
  ///
  /// In en, this message translates to:
  /// **'Translate again with {service}'**
  String lyricsTranslateBarOtherLine(String service);

  /// No description provided for @lyricsTranslateBarDiffTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings differ from the translation shown'**
  String get lyricsTranslateBarDiffTitle;

  /// No description provided for @lyricsTranslateDiffNote.
  ///
  /// In en, this message translates to:
  /// **'instruction changed'**
  String get lyricsTranslateDiffNote;

  /// No description provided for @lyricsTranslateDiffVersion.
  ///
  /// In en, this message translates to:
  /// **'plugin updated'**
  String get lyricsTranslateDiffVersion;

  /// No description provided for @lyricsTranslateRetranslated.
  ///
  /// In en, this message translates to:
  /// **'Translated again · {name}'**
  String lyricsTranslateRetranslated(String name);

  /// No description provided for @lyricsTranslateServicePageTitle.
  ///
  /// In en, this message translates to:
  /// **'Translation service'**
  String get lyricsTranslateServicePageTitle;

  /// No description provided for @lyricsTranslateServiceSent.
  ///
  /// In en, this message translates to:
  /// **'Lyrics, song title and artist are sent to the plugin when translating.'**
  String get lyricsTranslateServiceSent;

  /// No description provided for @lyricsTranslateScopeTitle.
  ///
  /// In en, this message translates to:
  /// **'Apply to'**
  String get lyricsTranslateScopeTitle;

  /// No description provided for @lyricsTranslateScopeSong.
  ///
  /// In en, this message translates to:
  /// **'This song'**
  String get lyricsTranslateScopeSong;

  /// No description provided for @lyricsTranslateScopeQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get lyricsTranslateScopeQueue;

  /// No description provided for @lyricsTranslateScopeAll.
  ///
  /// In en, this message translates to:
  /// **'Every song'**
  String get lyricsTranslateScopeAll;

  /// No description provided for @lyricsTranslateScopePro.
  ///
  /// In en, this message translates to:
  /// **'A service of its own for a song or the queue: a Pro feature'**
  String get lyricsTranslateScopePro;

  /// No description provided for @lyricsTranslateServiceSection.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get lyricsTranslateServiceSection;

  /// No description provided for @lyricsTranslateMoreServices.
  ///
  /// In en, this message translates to:
  /// **'Get more translation plugins'**
  String get lyricsTranslateMoreServices;

  /// No description provided for @lyricsTranslateMoreServicesSub.
  ///
  /// In en, this message translates to:
  /// **'Open plugin store'**
  String get lyricsTranslateMoreServicesSub;

  /// No description provided for @lyricsTranslateTargetTitle.
  ///
  /// In en, this message translates to:
  /// **'Translate into'**
  String get lyricsTranslateTargetTitle;

  /// No description provided for @lyricsTranslateTargetApp.
  ///
  /// In en, this message translates to:
  /// **'Follows the app language'**
  String get lyricsTranslateTargetApp;

  /// No description provided for @lyricsTranslateTargetFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the language'**
  String get lyricsTranslateTargetFailed;

  /// No description provided for @lyricsTranslateModelTitle.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get lyricsTranslateModelTitle;

  /// No description provided for @lyricsTranslateStyleTitle.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get lyricsTranslateStyleTitle;

  /// No description provided for @lyricsTranslateStylePickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Translation style'**
  String get lyricsTranslateStylePickerTitle;

  /// No description provided for @lyricsTranslateNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Extra instructions'**
  String get lyricsTranslateNoteTitle;

  /// No description provided for @lyricsTranslateNoteHelper.
  ///
  /// In en, this message translates to:
  /// **'Extra instructions for every song (saved in the settings of {plugin}).'**
  String lyricsTranslateNoteHelper(String plugin);

  /// No description provided for @lyricsTranslateSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search {count} items'**
  String lyricsTranslateSearchHint(int count);

  /// No description provided for @lyricsTranslateDefaultTag.
  ///
  /// In en, this message translates to:
  /// **'default'**
  String get lyricsTranslateDefaultTag;

  /// No description provided for @lyricsTranslateLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get lyricsTranslateLater;

  /// No description provided for @lyricsTranslateDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get lyricsTranslateDone;

  /// No description provided for @lyricsTranslateWriteInvalid.
  ///
  /// In en, this message translates to:
  /// **'The value is not valid'**
  String get lyricsTranslateWriteInvalid;

  /// No description provided for @lyricsTranslateWriteTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The instructions are too long'**
  String get lyricsTranslateWriteTooLarge;

  /// No description provided for @lyricsTranslateWriteUnknown.
  ///
  /// In en, this message translates to:
  /// **'This plugin has no such setting'**
  String get lyricsTranslateWriteUnknown;

  /// No description provided for @lyricsTranslateWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the setting'**
  String get lyricsTranslateWriteFailed;

  /// No description provided for @lyricsTranslateMenuOn.
  ///
  /// In en, this message translates to:
  /// **'Translating into {language}'**
  String lyricsTranslateMenuOn(String language);

  /// No description provided for @lyricsTranslateMenuOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get lyricsTranslateMenuOff;

  /// No description provided for @lyricsTranslateEntryFailed.
  ///
  /// In en, this message translates to:
  /// **'Translation failed'**
  String get lyricsTranslateEntryFailed;

  /// No description provided for @lyricsTranslateEntryNoLyrics.
  ///
  /// In en, this message translates to:
  /// **'No lyrics to translate'**
  String get lyricsTranslateEntryNoLyrics;

  /// No description provided for @lyricsTranslatePillWorking.
  ///
  /// In en, this message translates to:
  /// **'Translating'**
  String get lyricsTranslatePillWorking;

  /// No description provided for @lyricsTranslateToastOn.
  ///
  /// In en, this message translates to:
  /// **'Translation: {language}'**
  String lyricsTranslateToastOn(String language);

  /// No description provided for @lyricsTranslateToastOff.
  ///
  /// In en, this message translates to:
  /// **'Translation off'**
  String get lyricsTranslateToastOff;

  /// No description provided for @lyricsToastLyricsOff.
  ///
  /// In en, this message translates to:
  /// **'Lyrics off for this song'**
  String get lyricsToastLyricsOff;

  /// No description provided for @lyricsToastLyricsOn.
  ///
  /// In en, this message translates to:
  /// **'Lyrics back on for this song'**
  String get lyricsToastLyricsOn;

  /// No description provided for @lyricsTranslateEntryHintDesktop.
  ///
  /// In en, this message translates to:
  /// **'Right-click or T: turn translation on or off'**
  String get lyricsTranslateEntryHintDesktop;

  /// No description provided for @lyricsSourceRowRunning.
  ///
  /// In en, this message translates to:
  /// **'Getting lyrics from {plugin}…'**
  String lyricsSourceRowRunning(String plugin);

  /// No description provided for @lyricsSourceRowMissed.
  ///
  /// In en, this message translates to:
  /// **'No lyrics for this song'**
  String get lyricsSourceRowMissed;

  /// No description provided for @lyricsSourceRowFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t get lyrics · {reason}'**
  String lyricsSourceRowFailed(String reason);

  /// No description provided for @lyricsSourceRowRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get lyricsSourceRowRetry;

  /// No description provided for @lyricsSourceRowNotAsked.
  ///
  /// In en, this message translates to:
  /// **'Not fetched · tap to fetch'**
  String get lyricsSourceRowNotAsked;

  /// No description provided for @lyricsFailShortRateLimited.
  ///
  /// In en, this message translates to:
  /// **'the server reports too many requests'**
  String get lyricsFailShortRateLimited;

  /// No description provided for @lyricsToastFetched.
  ///
  /// In en, this message translates to:
  /// **'Got lyrics from {plugin}'**
  String lyricsToastFetched(String plugin);

  /// No description provided for @lyricsNoSourceMissedMessage.
  ///
  /// In en, this message translates to:
  /// **'{plugin} (the playing source) has no lyrics for this song and no lyrics plugin is installed.'**
  String lyricsNoSourceMissedMessage(String plugin);

  /// No description provided for @lyricsStatusNoSourceMissed.
  ///
  /// In en, this message translates to:
  /// **'{plugin} has no lyrics for this song · no lyrics plugin installed'**
  String lyricsStatusNoSourceMissed(String plugin);

  /// No description provided for @lyricsInstallLyricsPlugin.
  ///
  /// In en, this message translates to:
  /// **'Install a lyrics plugin'**
  String get lyricsInstallLyricsPlugin;

  /// No description provided for @lyricsCreditSource.
  ///
  /// In en, this message translates to:
  /// **'Lyrics: {plugin}'**
  String lyricsCreditSource(String plugin);

  /// No description provided for @lyricsReadingCreditOnDevice.
  ///
  /// In en, this message translates to:
  /// **'Transliterated on device'**
  String get lyricsReadingCreditOnDevice;

  /// No description provided for @lyricsReadingCreditBy.
  ///
  /// In en, this message translates to:
  /// **'Transliterated by {source}'**
  String lyricsReadingCreditBy(String source);

  /// No description provided for @lyricsReadingCreditCombined.
  ///
  /// In en, this message translates to:
  /// **'Transliterated by {plugin} + On device'**
  String lyricsReadingCreditCombined(String plugin);

  /// No description provided for @lyricsReadingDictNoticeJa.
  ///
  /// In en, this message translates to:
  /// **'Kanji has no reading yet: Japanese dictionary not downloaded'**
  String get lyricsReadingDictNoticeJa;

  /// No description provided for @lyricsReadingDictNoticeZh.
  ///
  /// In en, this message translates to:
  /// **'Chinese characters have no reading yet: Chinese dictionary not downloaded'**
  String get lyricsReadingDictNoticeZh;

  /// No description provided for @lyricsReadingDictDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get lyricsReadingDictDismiss;

  /// No description provided for @lyricsReadingDictDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get lyricsReadingDictDownload;

  /// No description provided for @lyricsReadingEnabled.
  ///
  /// In en, this message translates to:
  /// **'On · {source}'**
  String lyricsReadingEnabled(String source);

  /// No description provided for @lyricsReadingOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get lyricsReadingOff;

  /// No description provided for @lyricsReadingShow.
  ///
  /// In en, this message translates to:
  /// **'Show transliteration'**
  String get lyricsReadingShow;

  /// No description provided for @lyricsReadingLanguages.
  ///
  /// In en, this message translates to:
  /// **'By language'**
  String get lyricsReadingLanguages;

  /// No description provided for @lyricsReadingLanguagesHint.
  ///
  /// In en, this message translates to:
  /// **'Applies to all songs. Change one song in Translate lyrics › Transliteration.'**
  String get lyricsReadingLanguagesHint;

  /// No description provided for @lyricsReadingChinese.
  ///
  /// In en, this message translates to:
  /// **'Chinese'**
  String get lyricsReadingChinese;

  /// No description provided for @lyricsReadingJapaneseHint.
  ///
  /// In en, this message translates to:
  /// **'Furigana is small kana above kanji. Romaji is a line in Latin letters below the lyrics.'**
  String get lyricsReadingJapaneseHint;

  /// No description provided for @lyricsReadingBoth.
  ///
  /// In en, this message translates to:
  /// **'Furigana and Romaji'**
  String get lyricsReadingBoth;

  /// No description provided for @lyricsReadingFurigana.
  ///
  /// In en, this message translates to:
  /// **'Furigana only'**
  String get lyricsReadingFurigana;

  /// No description provided for @lyricsReadingRomaji.
  ///
  /// In en, this message translates to:
  /// **'Romaji only'**
  String get lyricsReadingRomaji;

  /// No description provided for @lyricsReadingNone.
  ///
  /// In en, this message translates to:
  /// **'No transliteration'**
  String get lyricsReadingNone;

  /// No description provided for @lyricsReadingPinyinUnder.
  ///
  /// In en, this message translates to:
  /// **'Pinyin below lyrics'**
  String get lyricsReadingPinyinUnder;

  /// No description provided for @lyricsReadingPinyinAbove.
  ///
  /// In en, this message translates to:
  /// **'Pinyin above characters'**
  String get lyricsReadingPinyinAbove;

  /// No description provided for @lyricsReadingPinyinBoth.
  ///
  /// In en, this message translates to:
  /// **'Above characters and below lyrics'**
  String get lyricsReadingPinyinBoth;

  /// No description provided for @lyricsReadingRomaja.
  ///
  /// In en, this message translates to:
  /// **'Romaja below lyrics'**
  String get lyricsReadingRomaja;

  /// No description provided for @lyricsReadingSize.
  ///
  /// In en, this message translates to:
  /// **'Transliteration text size'**
  String get lyricsReadingSize;

  /// No description provided for @lyricsReadingSizeHint.
  ///
  /// In en, this message translates to:
  /// **'Sizes the line below the lyrics and the small text above characters on the lyrics screen, Lyrics tab and lyrics card.'**
  String get lyricsReadingSizeHint;

  /// No description provided for @lyricsReadingSourceSection.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get lyricsReadingSourceSection;

  /// No description provided for @lyricsReadingSource.
  ///
  /// In en, this message translates to:
  /// **'Transliteration source'**
  String get lyricsReadingSource;

  /// No description provided for @lyricsReadingSourceHint.
  ///
  /// In en, this message translates to:
  /// **'When generated on device, lyrics stay on your device.'**
  String get lyricsReadingSourceHint;

  /// No description provided for @lyricsReadingAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get lyricsReadingAuto;

  /// No description provided for @lyricsReadingAutoDesc.
  ///
  /// In en, this message translates to:
  /// **'Use transliteration supplied with plugin lyrics, or generate it on device when missing'**
  String get lyricsReadingAutoDesc;

  /// No description provided for @lyricsReadingLocal.
  ///
  /// In en, this message translates to:
  /// **'On device only'**
  String get lyricsReadingLocal;

  /// No description provided for @lyricsReadingLocalDesc.
  ///
  /// In en, this message translates to:
  /// **'Always generate on device, even when plugin lyrics include transliteration'**
  String get lyricsReadingLocalDesc;

  /// No description provided for @lyricsReadingAi.
  ///
  /// In en, this message translates to:
  /// **'AI plugin'**
  String get lyricsReadingAi;

  /// No description provided for @lyricsReadingDicts.
  ///
  /// In en, this message translates to:
  /// **'On-device dictionaries'**
  String get lyricsReadingDicts;

  /// No description provided for @lyricsReadingDictHint.
  ///
  /// In en, this message translates to:
  /// **'Japanese and Chinese characters need a one-time dictionary download for on-device transliteration. Korean and kana need no dictionary. Download one when Japanese or Chinese lyrics lack transliteration. Hilody prompts you once on the lyrics screen. If you dismiss it, download here when needed.'**
  String get lyricsReadingDictHint;

  /// No description provided for @lyricsReadingDictJa.
  ///
  /// In en, this message translates to:
  /// **'Japanese dictionary'**
  String get lyricsReadingDictJa;

  /// No description provided for @lyricsReadingDictZh.
  ///
  /// In en, this message translates to:
  /// **'Chinese dictionary'**
  String get lyricsReadingDictZh;

  /// No description provided for @lyricsReadingDictKana.
  ///
  /// In en, this message translates to:
  /// **'only kana can be transliterated'**
  String get lyricsReadingDictKana;

  /// No description provided for @lyricsReadingDictChinese.
  ///
  /// In en, this message translates to:
  /// **'Chinese lyrics have no transliteration'**
  String get lyricsReadingDictChinese;

  /// No description provided for @lyricsReadingDictPromptWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting to download the {lang, select, ja{Japanese} other{Chinese}} dictionary…'**
  String lyricsReadingDictPromptWaiting(String lang);

  /// No description provided for @lyricsReadingDictPromptRunning.
  ///
  /// In en, this message translates to:
  /// **'Downloading the {lang, select, ja{Japanese} other{Chinese}} dictionary {percent} %'**
  String lyricsReadingDictPromptRunning(String lang, int percent);

  /// No description provided for @lyricsReadingDictPromptInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing the {lang, select, ja{Japanese} other{Chinese}} dictionary…'**
  String lyricsReadingDictPromptInstalling(String lang);

  /// No description provided for @lyricsReadingDictPromptNetworkError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t download the dictionary. Check your network and try again.'**
  String get lyricsReadingDictPromptNetworkError;

  /// No description provided for @lyricsReadingDictReady.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get lyricsReadingDictReady;

  /// No description provided for @lyricsReadingDictError.
  ///
  /// In en, this message translates to:
  /// **'Dictionary unavailable. Try downloading again.'**
  String get lyricsReadingDictError;

  /// No description provided for @lyricsReadingClear.
  ///
  /// In en, this message translates to:
  /// **'Clear saved transliterations'**
  String get lyricsReadingClear;

  /// No description provided for @lyricsReadingClearDesc.
  ///
  /// In en, this message translates to:
  /// **'On-device and plugin transliterations for lyrics you opened. On-device transliterations regenerate when you open the lyrics. The AI plugin has to be asked again for its own.'**
  String get lyricsReadingClearDesc;

  /// No description provided for @lyricsReadingClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear transliterations?'**
  String get lyricsReadingClearTitle;

  /// No description provided for @lyricsReadingClearMessage.
  ///
  /// In en, this message translates to:
  /// **'Transliterations in lyrics you kept will remain. On-device transliterations regenerate when you open the lyrics. Plugin transliterations only return when you search for lyrics again. AI plugin transliterations need the plugin to be asked again.'**
  String get lyricsReadingClearMessage;

  /// No description provided for @lyricsDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard search results?'**
  String get lyricsDiscardTitle;

  /// No description provided for @lyricsDiscardKeep.
  ///
  /// In en, this message translates to:
  /// **'Stay'**
  String get lyricsDiscardKeep;

  /// No description provided for @lyricsDiscardConfirm.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get lyricsDiscardConfirm;

  /// No description provided for @lyricsReadingAiDesc.
  ///
  /// In en, this message translates to:
  /// **'Lyrics are sent to an AI plugin to transliterate'**
  String get lyricsReadingAiDesc;

  /// No description provided for @lyricsReadingPlugin.
  ///
  /// In en, this message translates to:
  /// **'AI transliteration plugin'**
  String get lyricsReadingPlugin;

  /// No description provided for @lyricsReadingPluginSent.
  ///
  /// In en, this message translates to:
  /// **'The lyrics are sent to this plugin to transliterate them.'**
  String get lyricsReadingPluginSent;

  /// No description provided for @lyricsReadingPluginAdd.
  ///
  /// In en, this message translates to:
  /// **'Add an AI plugin'**
  String get lyricsReadingPluginAdd;

  /// No description provided for @lyricsReadingPluginHint.
  ///
  /// In en, this message translates to:
  /// **'Choose a plugin to transliterate this song. Until then the lyrics use on-device transliteration.'**
  String get lyricsReadingPluginHint;

  /// No description provided for @lyricsReadingUnset.
  ///
  /// In en, this message translates to:
  /// **'No plugin chosen · using on-device transliteration'**
  String get lyricsReadingUnset;

  /// No description provided for @lyricsReadingRunning.
  ///
  /// In en, this message translates to:
  /// **'Transliterating…'**
  String get lyricsReadingRunning;

  /// No description provided for @lyricsReadingNoCantonese.
  ///
  /// In en, this message translates to:
  /// **'The AI plugin can\'t read Cantonese yet'**
  String get lyricsReadingNoCantonese;

  /// No description provided for @lyricsReadingAgain.
  ///
  /// In en, this message translates to:
  /// **'Transliterate again'**
  String get lyricsReadingAgain;

  /// No description provided for @lyricsReadingChangePlugin.
  ///
  /// In en, this message translates to:
  /// **'Change plugin'**
  String get lyricsReadingChangePlugin;

  /// No description provided for @lyricsReadingFailRest.
  ///
  /// In en, this message translates to:
  /// **'{line} · lyrics use on-device transliteration'**
  String lyricsReadingFailRest(String line);

  /// No description provided for @lyricsReadingFailPartial.
  ///
  /// In en, this message translates to:
  /// **'{line} · other lines use on-device transliteration'**
  String lyricsReadingFailPartial(String line);

  /// No description provided for @lyricsReadingPausedLine.
  ///
  /// In en, this message translates to:
  /// **'The server reports too many requests (429) · you can try again after {time}'**
  String lyricsReadingPausedLine(String time);

  /// No description provided for @lyricsReadingQuotaLine.
  ///
  /// In en, this message translates to:
  /// **'This API key has no requests left · wait for the next period or change plugin'**
  String get lyricsReadingQuotaLine;

  /// No description provided for @lyricsReadingInvalidTitle.
  ///
  /// In en, this message translates to:
  /// **'The transliteration cannot be used'**
  String get lyricsReadingInvalidTitle;

  /// No description provided for @lyricsReadingInvalidLine.
  ///
  /// In en, this message translates to:
  /// **'{plugin} returned a transliteration that does not match the lyrics'**
  String lyricsReadingInvalidLine(String plugin);

  /// No description provided for @lyricsReadingTooLongTitle.
  ///
  /// In en, this message translates to:
  /// **'The lyrics are too long to transliterate'**
  String get lyricsReadingTooLongTitle;

  /// No description provided for @lyricsReadingTooLongLine.
  ///
  /// In en, this message translates to:
  /// **'The lyrics exceed what {plugin} transliterates in one run'**
  String lyricsReadingTooLongLine(String plugin);

  /// No description provided for @lyricsReadingUnsupportedTitle.
  ///
  /// In en, this message translates to:
  /// **'{plugin} does not transliterate {language}'**
  String lyricsReadingUnsupportedTitle(String plugin, String language);

  /// No description provided for @lyricsReadingUnsupportedLine.
  ///
  /// In en, this message translates to:
  /// **'Change plugin to transliterate this language'**
  String get lyricsReadingUnsupportedLine;

  /// No description provided for @lyricsReadingDone.
  ///
  /// In en, this message translates to:
  /// **'Transliterated again · {plugin}'**
  String lyricsReadingDone(String plugin);

  /// No description provided for @lyricsReadingBarDiffTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings differ from the transliteration shown'**
  String get lyricsReadingBarDiffTitle;

  /// No description provided for @lyricsReadingBarModel.
  ///
  /// In en, this message translates to:
  /// **'The saved one used {plugin} · {from}, now chosen {to}'**
  String lyricsReadingBarModel(String plugin, String from, String to);

  /// Under the lyrics style grid when the chosen skin cannot be read.
  ///
  /// In en, this message translates to:
  /// **'{skin} cannot be read, so lyrics show as a list. They go back to {skin} once it can be read.'**
  String lyricsStyleUnreadableNote(String skin);

  /// No description provided for @lyricsTranslateNotForAiTitle.
  ///
  /// In en, this message translates to:
  /// **'Cannot translate with AI'**
  String get lyricsTranslateNotForAiTitle;

  /// No description provided for @lyricsReadingNotForAiTitle.
  ///
  /// In en, this message translates to:
  /// **'Cannot add pronunciation with AI'**
  String get lyricsReadingNotForAiTitle;

  /// No description provided for @pluginsStoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugin store'**
  String get pluginsStoreTitle;

  /// No description provided for @pluginsFilterTooltip.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get pluginsFilterTooltip;

  /// No description provided for @pluginsFilterDiffersLabel.
  ///
  /// In en, this message translates to:
  /// **'differs from default'**
  String get pluginsFilterDiffersLabel;

  /// No description provided for @pluginsMenuTooltip.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get pluginsMenuTooltip;

  /// No description provided for @pluginsMenuInstallFile.
  ///
  /// In en, this message translates to:
  /// **'Install from file…'**
  String get pluginsMenuInstallFile;

  /// No description provided for @pluginsMenuInstallLink.
  ///
  /// In en, this message translates to:
  /// **'Install from link…'**
  String get pluginsMenuInstallLink;

  /// No description provided for @pluginsMenuRepositories.
  ///
  /// In en, this message translates to:
  /// **'Repositories ({count})'**
  String pluginsMenuRepositories(int count);

  /// No description provided for @pluginsMenuRefreshAll.
  ///
  /// In en, this message translates to:
  /// **'Refresh all'**
  String get pluginsMenuRefreshAll;

  /// No description provided for @pluginsRefreshingRepos.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Refreshing 1 repository…} other{Refreshing {count} repositories…}}'**
  String pluginsRefreshingRepos(int count);

  /// No description provided for @pluginsRefreshedRepos.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Refreshed 1 repository.} other{Refreshed {count} repositories.}}'**
  String pluginsRefreshedRepos(int count);

  /// No description provided for @pluginsRefreshOffline.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh: no network connection'**
  String get pluginsRefreshOffline;

  /// No description provided for @pluginsRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t refresh any repository.'**
  String get pluginsRefreshFailed;

  /// No description provided for @pluginsMenuLogsDesktop.
  ///
  /// In en, this message translates to:
  /// **'Open log folder'**
  String get pluginsMenuLogsDesktop;

  /// No description provided for @pluginsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search name, author, repository, #type'**
  String get pluginsSearchHint;

  /// No description provided for @pluginsSearchClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get pluginsSearchClear;

  /// No description provided for @pluginsSectionUpdates.
  ///
  /// In en, this message translates to:
  /// **'Updates ({count})'**
  String pluginsSectionUpdates(int count);

  /// No description provided for @pluginsSectionInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed ({count})'**
  String pluginsSectionInstalled(int count);

  /// No description provided for @pluginsSectionAvailable.
  ///
  /// In en, this message translates to:
  /// **'Not installed ({count})'**
  String pluginsSectionAvailable(int count);

  /// No description provided for @pluginsUpdateAll.
  ///
  /// In en, this message translates to:
  /// **'Update all ({count})'**
  String pluginsUpdateAll(int count);

  /// No description provided for @pluginsUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get pluginsUpdate;

  /// No description provided for @pluginsUpdateTooltip.
  ///
  /// In en, this message translates to:
  /// **'Update {name}'**
  String pluginsUpdateTooltip(String name);

  /// No description provided for @pluginsPageSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'The plugin’s settings'**
  String get pluginsPageSettingsTitle;

  /// No description provided for @pluginsPageRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not refresh the list'**
  String get pluginsPageRefreshFailed;

  /// No description provided for @pluginsInstallTooltip.
  ///
  /// In en, this message translates to:
  /// **'Install {name}'**
  String pluginsInstallTooltip(String name);

  /// No description provided for @pluginsRemoveTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String pluginsRemoveTooltip(String name);

  /// No description provided for @pluginsAlertLabel.
  ///
  /// In en, this message translates to:
  /// **'Has a problem'**
  String get pluginsAlertLabel;

  /// No description provided for @pluginsFreeLimit.
  ///
  /// In en, this message translates to:
  /// **'{slot, select, music{The Free edition installs {limit} music source plugins. Remove one to install this.} lyrics{The Free edition installs {limit} lyrics plugins. Remove one to install this.} translation{The Free edition installs {limit} translation plugins. Remove one to install this.} metadata{The Free edition installs {limit} song info plugins. Remove one to install this.} aiChat{The Free edition installs {limit} AI chat plugins. Remove one to install this.} other{The Free edition installs {limit} plugins of this kind. Remove one to install this.}}'**
  String pluginsFreeLimit(String slot, int limit);

  /// No description provided for @pluginsKindLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get pluginsKindLyrics;

  /// No description provided for @pluginsKindTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translation'**
  String get pluginsKindTranslate;

  /// No description provided for @pluginsKindStreaming.
  ///
  /// In en, this message translates to:
  /// **'Music source'**
  String get pluginsKindStreaming;

  /// No description provided for @pluginsKindNounLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics plugin'**
  String get pluginsKindNounLyrics;

  /// No description provided for @pluginsKindNounTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translation plugin'**
  String get pluginsKindNounTranslate;

  /// No description provided for @pluginsKindNounStreaming.
  ///
  /// In en, this message translates to:
  /// **'Music source plugin'**
  String get pluginsKindNounStreaming;

  /// No description provided for @pluginsKindNounAiChat.
  ///
  /// In en, this message translates to:
  /// **'AI plugin'**
  String get pluginsKindNounAiChat;

  /// No description provided for @pluginsKindNounMetadata.
  ///
  /// In en, this message translates to:
  /// **'Metadata plugin'**
  String get pluginsKindNounMetadata;

  /// No description provided for @pluginsKindHelpLyrics.
  ///
  /// In en, this message translates to:
  /// **'Finds lyrics for the song playing, with lines that follow the song.'**
  String get pluginsKindHelpLyrics;

  /// No description provided for @pluginsKindHelpTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translates lyrics into the language you choose.'**
  String get pluginsKindHelpTranslate;

  /// No description provided for @pluginsKindHelpStreaming.
  ///
  /// In en, this message translates to:
  /// **'Searches and plays music from an online service.'**
  String get pluginsKindHelpStreaming;

  /// No description provided for @pluginsKindAiChat.
  ///
  /// In en, this message translates to:
  /// **'AI chat'**
  String get pluginsKindAiChat;

  /// No description provided for @pluginsKindHelpAiChat.
  ///
  /// In en, this message translates to:
  /// **'Connects an AI service you can chat with.'**
  String get pluginsKindHelpAiChat;

  /// No description provided for @pluginsKindWeb.
  ///
  /// In en, this message translates to:
  /// **'Web search'**
  String get pluginsKindWeb;

  /// No description provided for @pluginsKindNounWeb.
  ///
  /// In en, this message translates to:
  /// **'Web search plugin'**
  String get pluginsKindNounWeb;

  /// No description provided for @pluginsKindHelpWeb.
  ///
  /// In en, this message translates to:
  /// **'Connects a web search service for the AI assistant.'**
  String get pluginsKindHelpWeb;

  /// No description provided for @pluginsKindMetadata.
  ///
  /// In en, this message translates to:
  /// **'Metadata'**
  String get pluginsKindMetadata;

  /// No description provided for @pluginsKindHelpMetadata.
  ///
  /// In en, this message translates to:
  /// **'Finds song info to fill in tags.'**
  String get pluginsKindHelpMetadata;

  /// No description provided for @pluginsAuthorUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown author'**
  String get pluginsAuthorUnknown;

  /// No description provided for @pluginsFooterNewer.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 plugin needs a newer Hilody} other{{count} plugins need a newer Hilody}}'**
  String pluginsFooterNewer(int count);

  /// No description provided for @pluginsSandboxNote.
  ///
  /// In en, this message translates to:
  /// **'Plugins run in a sandbox and choose where they connect. Music and covers may load from other servers.'**
  String get pluginsSandboxNote;

  /// No description provided for @pluginsNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No matching plugins.'**
  String get pluginsNoMatch;

  /// No description provided for @pluginsClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get pluginsClearFilters;

  /// No description provided for @pluginsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the plugin list.'**
  String get pluginsLoadFailed;

  /// No description provided for @pluginsNoRepoTitle.
  ///
  /// In en, this message translates to:
  /// **'No repository yet'**
  String get pluginsNoRepoTitle;

  /// No description provided for @pluginsNoRepoBody.
  ///
  /// In en, this message translates to:
  /// **'Hilody has no built-in repository. A repository is a list of plugins (a plugins.json file) published by plugin authors.'**
  String get pluginsNoRepoBody;

  /// No description provided for @pluginsNoRepoStep1.
  ///
  /// In en, this message translates to:
  /// **'Find the address of the plugins.json file of a repository you trust, usually in the author\'s README. It starts with https://.'**
  String get pluginsNoRepoStep1;

  /// No description provided for @pluginsNoRepoStep2.
  ///
  /// In en, this message translates to:
  /// **'Press Add repository, paste the address, then press Add.'**
  String get pluginsNoRepoStep2;

  /// No description provided for @pluginsNoRepoStep3.
  ///
  /// In en, this message translates to:
  /// **'The repository\'s plugins appear here; press Install to read the description before installing.'**
  String get pluginsNoRepoStep3;

  /// No description provided for @pluginsAddRepository.
  ///
  /// In en, this message translates to:
  /// **'Add repository'**
  String get pluginsAddRepository;

  /// No description provided for @pluginsRepoFailedOne.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load {name}: {reason}'**
  String pluginsRepoFailedOne(String name, String reason);

  /// No description provided for @pluginsRepoFailedMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} repositories couldn\'t load}}'**
  String pluginsRepoFailedMany(int count);

  /// No description provided for @pluginsRepoShowingSaved.
  ///
  /// In en, this message translates to:
  /// **'Showing the list saved at {time}.'**
  String pluginsRepoShowingSaved(String time);

  /// No description provided for @pluginsRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get pluginsRetry;

  /// No description provided for @pluginsOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'No network connection'**
  String get pluginsOfflineTitle;

  /// No description provided for @pluginsOfflineBody.
  ///
  /// In en, this message translates to:
  /// **'Showing the list saved last time. Installing and updating need a network.'**
  String get pluginsOfflineBody;

  /// No description provided for @pluginsLoadReasonNetwork.
  ///
  /// In en, this message translates to:
  /// **'network error'**
  String get pluginsLoadReasonNetwork;

  /// No description provided for @pluginsLoadReasonNotFound.
  ///
  /// In en, this message translates to:
  /// **'file not found'**
  String get pluginsLoadReasonNotFound;

  /// No description provided for @pluginsLoadReasonTooLarge.
  ///
  /// In en, this message translates to:
  /// **'file too large'**
  String get pluginsLoadReasonTooLarge;

  /// No description provided for @pluginsLoadReasonInvalid.
  ///
  /// In en, this message translates to:
  /// **'not a valid plugin list'**
  String get pluginsLoadReasonInvalid;

  /// No description provided for @pluginsLoadReasonBlocked.
  ///
  /// In en, this message translates to:
  /// **'address blocked'**
  String get pluginsLoadReasonBlocked;

  /// No description provided for @pluginsLoadReasonStorage.
  ///
  /// In en, this message translates to:
  /// **'could not be saved'**
  String get pluginsLoadReasonStorage;

  /// No description provided for @pluginsFilterTitle.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get pluginsFilterTitle;

  /// No description provided for @pluginsFilterGroupKind.
  ///
  /// In en, this message translates to:
  /// **'Plugin type'**
  String get pluginsFilterGroupKind;

  /// No description provided for @pluginsFilterKindAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get pluginsFilterKindAll;

  /// No description provided for @pluginsFilterGroupState.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get pluginsFilterGroupState;

  /// No description provided for @pluginsFilterGroupLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get pluginsFilterGroupLanguage;

  /// No description provided for @pluginsFilterGroupAuthor.
  ///
  /// In en, this message translates to:
  /// **'Author'**
  String get pluginsFilterGroupAuthor;

  /// No description provided for @pluginsFilterGroupRepository.
  ///
  /// In en, this message translates to:
  /// **'Repository'**
  String get pluginsFilterGroupRepository;

  /// No description provided for @pluginsStateInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get pluginsStateInstalled;

  /// No description provided for @pluginsStateNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Not installed'**
  String get pluginsStateNotInstalled;

  /// No description provided for @pluginsStateUpdatable.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get pluginsStateUpdatable;

  /// No description provided for @pluginsFilterShowing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Showing 1 plugin} other{Showing {count} plugins}}'**
  String pluginsFilterShowing(int count);

  /// No description provided for @pluginsFilterClearAll.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get pluginsFilterClearAll;

  /// No description provided for @pluginsFilterDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get pluginsFilterDone;

  /// No description provided for @pluginsReposTitle.
  ///
  /// In en, this message translates to:
  /// **'Repositories'**
  String get pluginsReposTitle;

  /// No description provided for @pluginsReposRefreshAll.
  ///
  /// In en, this message translates to:
  /// **'Refresh all'**
  String get pluginsReposRefreshAll;

  /// No description provided for @pluginsRepoPluginCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 plugin} other{{count} plugins}}'**
  String pluginsRepoPluginCount(int count);

  /// No description provided for @pluginsRepoSkinCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 skin} other{{count} skins}}'**
  String pluginsRepoSkinCount(int count);

  /// No description provided for @pluginsRepoSkillCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 skill} other{{count} skills}}'**
  String pluginsRepoSkillCount(int count);

  /// No description provided for @pluginsRepoLastError.
  ///
  /// In en, this message translates to:
  /// **'Last load failed: {reason}'**
  String pluginsRepoLastError(String reason);

  /// No description provided for @pluginsRepoRemoveTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove repository {name}'**
  String pluginsRepoRemoveTooltip(String name);

  /// No description provided for @pluginsReposEmpty.
  ///
  /// In en, this message translates to:
  /// **'No repository yet.'**
  String get pluginsReposEmpty;

  /// No description provided for @pluginsReposFooter.
  ///
  /// In en, this message translates to:
  /// **'Removing a repository keeps the plugins installed from it, but they no longer get updates.'**
  String get pluginsReposFooter;

  /// No description provided for @pluginsAddDialogUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get pluginsAddDialogUrlLabel;

  /// No description provided for @pluginsAddDialogUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://…/plugins.json'**
  String get pluginsAddDialogUrlHint;

  /// No description provided for @pluginsAddDialogHelper.
  ///
  /// In en, this message translates to:
  /// **'The address of the repository\'s catalog. Must be https, except for machines on your home network (localhost, 192.168.x…).'**
  String get pluginsAddDialogHelper;

  /// No description provided for @pluginsAddDialogConfirm.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get pluginsAddDialogConfirm;

  /// No description provided for @pluginsAddDialogLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get pluginsAddDialogLoading;

  /// No description provided for @pluginsCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get pluginsCancel;

  /// No description provided for @pluginsAddedRepo.
  ///
  /// In en, this message translates to:
  /// **'Added {name} · {counts}'**
  String pluginsAddedRepo(String counts, String name);

  /// No description provided for @pluginsAddErrNeedsHttps.
  ///
  /// In en, this message translates to:
  /// **'Public addresses need https'**
  String get pluginsAddErrNeedsHttps;

  /// No description provided for @pluginsAddErrInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'Invalid URL'**
  String get pluginsAddErrInvalidUrl;

  /// No description provided for @pluginsAddErrDuplicate.
  ///
  /// In en, this message translates to:
  /// **'This repository is already added'**
  String get pluginsAddErrDuplicate;

  /// No description provided for @pluginsAddErrNetwork.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the list: network error'**
  String get pluginsAddErrNetwork;

  /// No description provided for @pluginsAddErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'No plugin list found at this address'**
  String get pluginsAddErrNotFound;

  /// No description provided for @pluginsAddErrBadFormat.
  ///
  /// In en, this message translates to:
  /// **'The file is not a valid plugin list'**
  String get pluginsAddErrBadFormat;

  /// No description provided for @pluginsAddErrBlocked.
  ///
  /// In en, this message translates to:
  /// **'This address is blocked'**
  String get pluginsAddErrBlocked;

  /// No description provided for @pluginsAddErrBlockedReason.
  ///
  /// In en, this message translates to:
  /// **'This address is blocked: {reason}'**
  String pluginsAddErrBlockedReason(String reason);

  /// No description provided for @pluginsAddErrStorage.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save the repository'**
  String get pluginsAddErrStorage;

  /// No description provided for @pluginsAddressUserInfo.
  ///
  /// In en, this message translates to:
  /// **'the address must not contain a user name or password'**
  String get pluginsAddressUserInfo;

  /// No description provided for @pluginsAddressLocalFromPublic.
  ///
  /// In en, this message translates to:
  /// **'a public repository must not point to a local address'**
  String get pluginsAddressLocalFromPublic;

  /// No description provided for @pluginsAddressRefused.
  ///
  /// In en, this message translates to:
  /// **'this address is not allowed'**
  String get pluginsAddressRefused;

  /// No description provided for @pluginsAddressMixed.
  ///
  /// In en, this message translates to:
  /// **'the domain points to both local and public addresses'**
  String get pluginsAddressMixed;

  /// No description provided for @pluginsAddressLocalNamePublic.
  ///
  /// In en, this message translates to:
  /// **'a local-looking name points to a public address'**
  String get pluginsAddressLocalNamePublic;

  /// No description provided for @pluginsRemoveRepoTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String pluginsRemoveRepoTitle(String name);

  /// No description provided for @pluginsRemoveRepoBody.
  ///
  /// In en, this message translates to:
  /// **'Everything already installed from this repository is kept, but it will no longer get updates.'**
  String get pluginsRemoveRepoBody;

  /// No description provided for @pluginsRemoveRepoConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get pluginsRemoveRepoConfirm;

  /// No description provided for @pluginsRemoveRepoFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove {name}'**
  String pluginsRemoveRepoFailed(String name);

  /// No description provided for @pluginsRootAlertLabel.
  ///
  /// In en, this message translates to:
  /// **'A plugin has a problem'**
  String get pluginsRootAlertLabel;

  /// No description provided for @pluginsPkgClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get pluginsPkgClose;

  /// No description provided for @pluginsPkgCheckingTitle.
  ///
  /// In en, this message translates to:
  /// **'Checking the package…'**
  String get pluginsPkgCheckingTitle;

  /// No description provided for @pluginsPkgChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking file names and scripts'**
  String get pluginsPkgChecking;

  /// No description provided for @pluginsPkgInstallTitle.
  ///
  /// In en, this message translates to:
  /// **'Install {name}?'**
  String pluginsPkgInstallTitle(String name);

  /// No description provided for @pluginsPkgUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Update {name}'**
  String pluginsPkgUpdateTitle(String name);

  /// No description provided for @pluginsPkgInstallSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{kind} · version {version} · {author}'**
  String pluginsPkgInstallSubtitle(String kind, int version, String author);

  /// No description provided for @pluginsPkgUpdateSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{kind} · {author}'**
  String pluginsPkgUpdateSubtitle(String kind, String author);

  /// No description provided for @pluginsPkgAuthorDeclared.
  ///
  /// In en, this message translates to:
  /// **'{author} (self-declared)'**
  String pluginsPkgAuthorDeclared(String author);

  /// No description provided for @pluginsPkgFromRepo.
  ///
  /// In en, this message translates to:
  /// **'From repository {name}'**
  String pluginsPkgFromRepo(String name);

  /// No description provided for @pluginsPkgFromFile.
  ///
  /// In en, this message translates to:
  /// **'From file {name} · {size}'**
  String pluginsPkgFromFile(String name, String size);

  /// No description provided for @pluginsPkgFromLink.
  ///
  /// In en, this message translates to:
  /// **'From link'**
  String get pluginsPkgFromLink;

  /// No description provided for @pluginsPkgConsentInstall.
  ///
  /// In en, this message translates to:
  /// **'The plugin chooses where it sends data. Only install plugins you trust.'**
  String get pluginsPkgConsentInstall;

  /// No description provided for @pluginsPkgMetadataSends.
  ///
  /// In en, this message translates to:
  /// **'When you search for a song\'s info, its title and artist are sent to the plugin\'s service. Your music files and music list stay on your device.'**
  String get pluginsPkgMetadataSends;

  /// No description provided for @pluginsPkgViewOnlySends.
  ///
  /// In en, this message translates to:
  /// **'Song titles and artists are sent to your installed playing sources when you play.'**
  String get pluginsPkgViewOnlySends;

  /// No description provided for @pluginsPkgFacts.
  ///
  /// In en, this message translates to:
  /// **'Static facts'**
  String get pluginsPkgFacts;

  /// No description provided for @pluginsPkgFactsUpdate.
  ///
  /// In en, this message translates to:
  /// **'Static facts · compared with the installed version'**
  String get pluginsPkgFactsUpdate;

  /// No description provided for @pluginsFactsHint.
  ///
  /// In en, this message translates to:
  /// **'Hilody reads these from the package itself; an AI cannot change them. A plugin can still put together other addresses while it runs.'**
  String get pluginsFactsHint;

  /// No description provided for @pluginsFactsHosts.
  ///
  /// In en, this message translates to:
  /// **'Addresses seen in the code'**
  String get pluginsFactsHosts;

  /// No description provided for @pluginsFactsForeignHost.
  ///
  /// In en, this message translates to:
  /// **'{host} (has letters outside a–z)'**
  String pluginsFactsForeignHost(String host);

  /// No description provided for @pluginsFactsApis.
  ///
  /// In en, this message translates to:
  /// **'Hilody API used'**
  String get pluginsFactsApis;

  /// No description provided for @pluginsFactsWebSession.
  ///
  /// In en, this message translates to:
  /// **'signed-in web session'**
  String get pluginsFactsWebSession;

  /// No description provided for @pluginsFactsEval.
  ///
  /// In en, this message translates to:
  /// **'eval / new Function / dynamic import'**
  String get pluginsFactsEval;

  /// No description provided for @pluginsFactsEvalBlocked.
  ///
  /// In en, this message translates to:
  /// **'Blocked when it runs'**
  String get pluginsFactsEvalBlocked;

  /// No description provided for @pluginsFactsSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get pluginsFactsSize;

  /// No description provided for @pluginsFactsSizeLine.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}} · {size}'**
  String pluginsFactsSizeLine(int count, String size);

  /// No description provided for @pluginsFactsPlain.
  ///
  /// In en, this message translates to:
  /// **'not minified or scrambled'**
  String get pluginsFactsPlain;

  /// No description provided for @pluginsFactsScrambled.
  ///
  /// In en, this message translates to:
  /// **'minified or scrambled'**
  String get pluginsFactsScrambled;

  /// No description provided for @pluginsFactsHardToRead.
  ///
  /// In en, this message translates to:
  /// **'Hard to read'**
  String get pluginsFactsHardToRead;

  /// No description provided for @pluginsFactsAi.
  ///
  /// In en, this message translates to:
  /// **'Comments aimed at an AI'**
  String get pluginsFactsAi;

  /// No description provided for @pluginsFactsFiles.
  ///
  /// In en, this message translates to:
  /// **'Files changed since the installed version'**
  String get pluginsFactsFiles;

  /// No description provided for @pluginsFactsFileAdded.
  ///
  /// In en, this message translates to:
  /// **'{file} (new)'**
  String pluginsFactsFileAdded(String file);

  /// No description provided for @pluginsFactsFileRemoved.
  ///
  /// In en, this message translates to:
  /// **'{file} (removed)'**
  String pluginsFactsFileRemoved(String file);

  /// No description provided for @pluginsFactsNewHosts.
  ///
  /// In en, this message translates to:
  /// **'New addresses'**
  String get pluginsFactsNewHosts;

  /// No description provided for @pluginsFactsNewApis.
  ///
  /// In en, this message translates to:
  /// **'New permissions'**
  String get pluginsFactsNewApis;

  /// No description provided for @pluginsFactsMore.
  ///
  /// In en, this message translates to:
  /// **'Show {count} more'**
  String pluginsFactsMore(int count);

  /// No description provided for @pluginsFactsLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get pluginsFactsLess;

  /// No description provided for @pluginsFactsRest.
  ///
  /// In en, this message translates to:
  /// **'and {count} more'**
  String pluginsFactsRest(int count);

  /// No description provided for @pluginsFactsHashHeld.
  ///
  /// In en, this message translates to:
  /// **'What was checked is the package about to be installed (sha256 {hash}), not its repo.'**
  String pluginsFactsHashHeld(String hash);

  /// No description provided for @pluginsFactsHashInstalled.
  ///
  /// In en, this message translates to:
  /// **'What was checked is the installed package (sha256 {hash}), not its repo.'**
  String pluginsFactsHashInstalled(String hash);

  /// No description provided for @pluginsFactsReading.
  ///
  /// In en, this message translates to:
  /// **'Reading the package…'**
  String get pluginsFactsReading;

  /// No description provided for @pluginsFactsUnreadable.
  ///
  /// In en, this message translates to:
  /// **'The package cannot be read'**
  String get pluginsFactsUnreadable;

  /// No description provided for @pluginsFactsNoCompare.
  ///
  /// In en, this message translates to:
  /// **'The installed version cannot be read, so there is nothing to compare with.'**
  String get pluginsFactsNoCompare;

  /// No description provided for @pluginsFactsNoFlags.
  ///
  /// In en, this message translates to:
  /// **'{files} · no flags'**
  String pluginsFactsNoFlags(String files);

  /// No description provided for @pluginsFactsFlags.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 flag} other{{count} flags}}: {list}'**
  String pluginsFactsFlags(int count, String list);

  /// No description provided for @pluginsFactsFlagAi.
  ///
  /// In en, this message translates to:
  /// **'comments aimed at an AI'**
  String get pluginsFactsFlagAi;

  /// No description provided for @pluginsFactsFlagHard.
  ///
  /// In en, this message translates to:
  /// **'code hard to read'**
  String get pluginsFactsFlagHard;

  /// No description provided for @pluginsFactsInstalled.
  ///
  /// In en, this message translates to:
  /// **'{name} · version {version} · installed package'**
  String pluginsFactsInstalled(String name, int version);

  /// No description provided for @pluginsPkgAskAi.
  ///
  /// In en, this message translates to:
  /// **'Ask AI about this plugin'**
  String get pluginsPkgAskAi;

  /// No description provided for @pluginsPkgAskAiUpdate.
  ///
  /// In en, this message translates to:
  /// **'Ask AI what the new version changes'**
  String get pluginsPkgAskAiUpdate;

  /// No description provided for @pluginsPkgLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get pluginsPkgLater;

  /// No description provided for @pluginsPkgInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get pluginsPkgInstall;

  /// No description provided for @pluginsPkgUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get pluginsPkgUpdate;

  /// No description provided for @pluginsPkgInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get pluginsPkgInstalling;

  /// No description provided for @pluginsPkgUpdating.
  ///
  /// In en, this message translates to:
  /// **'Updating…'**
  String get pluginsPkgUpdating;

  /// No description provided for @pluginsPkgInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed {name}'**
  String pluginsPkgInstalled(String name);

  /// No description provided for @pluginsPkgUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated {name} to version {version}'**
  String pluginsPkgUpdated(String name, int version);

  /// No description provided for @pluginsPkgErrDownload.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t download the plugin package: {reason}'**
  String pluginsPkgErrDownload(String reason);

  /// No description provided for @pluginsPkgErrFile.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the file: {reason}'**
  String pluginsPkgErrFile(String reason);

  /// No description provided for @pluginsPkgNothingNetwork.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again. Nothing has been installed.'**
  String get pluginsPkgNothingNetwork;

  /// No description provided for @pluginsPkgNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing has been installed.'**
  String get pluginsPkgNothing;

  /// No description provided for @pluginsPkgReasonNetwork.
  ///
  /// In en, this message translates to:
  /// **'network error'**
  String get pluginsPkgReasonNetwork;

  /// No description provided for @pluginsPkgReasonTimeout.
  ///
  /// In en, this message translates to:
  /// **'timed out'**
  String get pluginsPkgReasonTimeout;

  /// No description provided for @pluginsPkgReasonStatus.
  ///
  /// In en, this message translates to:
  /// **'the server answered {status}'**
  String pluginsPkgReasonStatus(int status);

  /// No description provided for @pluginsPkgReasonTooLarge.
  ///
  /// In en, this message translates to:
  /// **'the package is too large'**
  String get pluginsPkgReasonTooLarge;

  /// No description provided for @pluginsPkgReasonBlocked.
  ///
  /// In en, this message translates to:
  /// **'the address is blocked'**
  String get pluginsPkgReasonBlocked;

  /// No description provided for @pluginsPkgReasonInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'invalid URL'**
  String get pluginsPkgReasonInvalidUrl;

  /// No description provided for @pluginsPkgReasonCancelled.
  ///
  /// In en, this message translates to:
  /// **'cancelled'**
  String get pluginsPkgReasonCancelled;

  /// No description provided for @pluginsPkgReasonNotZip.
  ///
  /// In en, this message translates to:
  /// **'not a .zip file'**
  String get pluginsPkgReasonNotZip;

  /// No description provided for @pluginsPkgReasonFileLarge.
  ///
  /// In en, this message translates to:
  /// **'the file is too large'**
  String get pluginsPkgReasonFileLarge;

  /// No description provided for @pluginsPkgReasonUnreadable.
  ///
  /// In en, this message translates to:
  /// **'it can’t be read'**
  String get pluginsPkgReasonUnreadable;

  /// No description provided for @pluginsPkgReasonFileSlow.
  ///
  /// In en, this message translates to:
  /// **'the file provider did not answer in time'**
  String get pluginsPkgReasonFileSlow;

  /// No description provided for @pluginsPkgErrGone.
  ///
  /// In en, this message translates to:
  /// **'This plugin is no longer in its repository’s list.'**
  String get pluginsPkgErrGone;

  /// No description provided for @pluginsPkgErrUnexpected.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong while checking the package. Nothing has been installed.'**
  String get pluginsPkgErrUnexpected;

  /// No description provided for @pluginsPkgErrWrite.
  ///
  /// In en, this message translates to:
  /// **'The plugin could not be saved on this device. Nothing has changed.'**
  String get pluginsPkgErrWrite;

  /// No description provided for @pluginsPkgNoticeStale.
  ///
  /// In en, this message translates to:
  /// **'The plugin changed while you were looking. Hilody checked the package again: review it before installing.'**
  String get pluginsPkgNoticeStale;

  /// No description provided for @pluginsPkgNoticeExpired.
  ///
  /// In en, this message translates to:
  /// **'The package waited too long, so Hilody checked it again.'**
  String get pluginsPkgNoticeExpired;

  /// No description provided for @pluginsPkgProTitle.
  ///
  /// In en, this message translates to:
  /// **'Needs Hilody Pro'**
  String get pluginsPkgProTitle;

  /// No description provided for @pluginsPkgFilePickerFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open the file picker.'**
  String get pluginsPkgFilePickerFailed;

  /// No description provided for @pluginsProblemTitle.
  ///
  /// In en, this message translates to:
  /// **'Can’t install'**
  String get pluginsProblemTitle;

  /// No description provided for @pluginsProblemFileBody.
  ///
  /// In en, this message translates to:
  /// **'The file {name} isn’t a valid plugin.'**
  String pluginsProblemFileBody(String name);

  /// No description provided for @pluginsProblemPluginBody.
  ///
  /// In en, this message translates to:
  /// **'{name} can’t be installed.'**
  String pluginsProblemPluginBody(String name);

  /// No description provided for @pluginsProblemReasons.
  ///
  /// In en, this message translates to:
  /// **'Reasons'**
  String get pluginsProblemReasons;

  /// No description provided for @pluginsProblemNewerTitle.
  ///
  /// In en, this message translates to:
  /// **'Needs a newer Hilody'**
  String get pluginsProblemNewerTitle;

  /// No description provided for @pluginsProblemNewerBody.
  ///
  /// In en, this message translates to:
  /// **'{name} uses a newer plugin API than this Hilody supports. Update Hilody, then install it again.'**
  String pluginsProblemNewerBody(String name);

  /// No description provided for @pluginsProblemNewerBodyVersion.
  ///
  /// In en, this message translates to:
  /// **'{name} uses a newer plugin API than this Hilody supports (apiVersion {version}, this version supports up to {max}). Update Hilody, then install it again.'**
  String pluginsProblemNewerBodyVersion(String name, String version, int max);

  /// No description provided for @pluginsReasonTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The package, or an entry in it, is too large'**
  String get pluginsReasonTooLarge;

  /// No description provided for @pluginsReasonNotZip.
  ///
  /// In en, this message translates to:
  /// **'The file isn’t a readable zip package'**
  String get pluginsReasonNotZip;

  /// No description provided for @pluginsReasonUnsafeEntry.
  ///
  /// In en, this message translates to:
  /// **'The package has an unsafe entry name ({detail})'**
  String pluginsReasonUnsafeEntry(String detail);

  /// No description provided for @pluginsReasonTooManyEntries.
  ///
  /// In en, this message translates to:
  /// **'The package has too many files'**
  String get pluginsReasonTooManyEntries;

  /// No description provided for @pluginsReasonMissingManifest.
  ///
  /// In en, this message translates to:
  /// **'plugin.json not found at the top of the package'**
  String get pluginsReasonMissingManifest;

  /// No description provided for @pluginsReasonInvalidManifest.
  ///
  /// In en, this message translates to:
  /// **'“{detail}” in plugin.json is not valid'**
  String pluginsReasonInvalidManifest(String detail);

  /// No description provided for @pluginsReasonInvalidManifestPlain.
  ///
  /// In en, this message translates to:
  /// **'plugin.json is not valid'**
  String get pluginsReasonInvalidManifestPlain;

  /// No description provided for @pluginsReasonUnknownFormat.
  ///
  /// In en, this message translates to:
  /// **'{detail}: this kind of field is not supported'**
  String pluginsReasonUnknownFormat(String detail);

  /// No description provided for @pluginsReasonNeedsNewerApp.
  ///
  /// In en, this message translates to:
  /// **'Needs a newer Hilody: the plugin uses a newer plugin API than this version supports'**
  String get pluginsReasonNeedsNewerApp;

  /// No description provided for @pluginsReasonMissingScript.
  ///
  /// In en, this message translates to:
  /// **'src/{detail} not found in the package'**
  String pluginsReasonMissingScript(String detail);

  /// No description provided for @pluginsReasonScriptNotUtf8.
  ///
  /// In en, this message translates to:
  /// **'Script {detail} is not valid UTF-8'**
  String pluginsReasonScriptNotUtf8(String detail);

  /// No description provided for @pluginsReasonScriptError.
  ///
  /// In en, this message translates to:
  /// **'Script {detail} has an error'**
  String pluginsReasonScriptError(String detail);

  /// No description provided for @pluginsReasonScriptErrorLine.
  ///
  /// In en, this message translates to:
  /// **'Script {detail} has an error at line {line}'**
  String pluginsReasonScriptErrorLine(String detail, int line);

  /// No description provided for @pluginsReasonCheckUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Hilody can’t check scripts right now (the plugin runtime did not load), so it can’t tell whether the package is valid'**
  String get pluginsReasonCheckUnavailable;

  /// No description provided for @pluginsReasonSameVersion.
  ///
  /// In en, this message translates to:
  /// **'This package is the same version as the installed one.'**
  String get pluginsReasonSameVersion;

  /// No description provided for @pluginsReasonOlderVersion.
  ///
  /// In en, this message translates to:
  /// **'This package is older than the installed version, so it can’t be used.'**
  String get pluginsReasonOlderVersion;

  /// No description provided for @pluginsReasonKindChange.
  ///
  /// In en, this message translates to:
  /// **'This package is another kind of plugin than the installed one, or no longer plays music like it, so it can’t be used. Remove the plugin, then install the new one.'**
  String get pluginsReasonKindChange;

  /// No description provided for @pluginsReasonOtherOrigin.
  ///
  /// In en, this message translates to:
  /// **'This plugin is already installed from {source}. A package from another place can’t replace it: remove the installed plugin, then install again.'**
  String pluginsReasonOtherOrigin(String source);

  /// No description provided for @pluginsOriginRepo.
  ///
  /// In en, this message translates to:
  /// **'repository {url}'**
  String pluginsOriginRepo(String url);

  /// No description provided for @pluginsOriginFile.
  ///
  /// In en, this message translates to:
  /// **'file {name}'**
  String pluginsOriginFile(String name);

  /// No description provided for @pluginsOriginLink.
  ///
  /// In en, this message translates to:
  /// **'a link'**
  String get pluginsOriginLink;

  /// No description provided for @pluginsOriginOther.
  ///
  /// In en, this message translates to:
  /// **'another source'**
  String get pluginsOriginOther;

  /// No description provided for @pluginsMismatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Package doesn’t match the list'**
  String get pluginsMismatchTitle;

  /// No description provided for @pluginsMismatchBody.
  ///
  /// In en, this message translates to:
  /// **'{name} · Repository: {repo}'**
  String pluginsMismatchBody(String name, String repo);

  /// No description provided for @pluginsMismatchDiffs.
  ///
  /// In en, this message translates to:
  /// **'Differences'**
  String get pluginsMismatchDiffs;

  /// No description provided for @pluginsMismatchKind.
  ///
  /// In en, this message translates to:
  /// **'The plugin type of the package differs from the list'**
  String get pluginsMismatchKind;

  /// No description provided for @pluginsMismatchVersion.
  ///
  /// In en, this message translates to:
  /// **'The version of the package differs from the list'**
  String get pluginsMismatchVersion;

  /// No description provided for @pluginsMismatchSha.
  ///
  /// In en, this message translates to:
  /// **'The checksum (sha256) of the package differs from the list'**
  String get pluginsMismatchSha;

  /// No description provided for @pluginsMismatchSize.
  ///
  /// In en, this message translates to:
  /// **'The size of the package differs from the list'**
  String get pluginsMismatchSize;

  /// No description provided for @pluginsMismatchHint.
  ///
  /// In en, this message translates to:
  /// **'This usually happens when the repository was just updated and its cache has not caught up. Refresh the list and try again in a few minutes. If it still differs, tell the repository owner.'**
  String get pluginsMismatchHint;

  /// No description provided for @pluginsMismatchRetry.
  ///
  /// In en, this message translates to:
  /// **'Refresh and try again'**
  String get pluginsMismatchRetry;

  /// No description provided for @pluginsLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Install from link'**
  String get pluginsLinkTitle;

  /// No description provided for @pluginsLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Link to the .zip package'**
  String get pluginsLinkLabel;

  /// No description provided for @pluginsLinkHint.
  ///
  /// In en, this message translates to:
  /// **'https://…/plugin.zip'**
  String get pluginsLinkHint;

  /// No description provided for @pluginsLinkHelper.
  ///
  /// In en, this message translates to:
  /// **'Hilody downloads the package and checks it, then shows the install screen. Nothing is installed until you tap Install.'**
  String get pluginsLinkHelper;

  /// No description provided for @pluginsLinkHelperCatalog.
  ///
  /// In en, this message translates to:
  /// **'This is a plugin list (plugins.json), not a package. Add it as a repository?'**
  String get pluginsLinkHelperCatalog;

  /// No description provided for @pluginsLinkErrInvalid.
  ///
  /// In en, this message translates to:
  /// **'Invalid URL'**
  String get pluginsLinkErrInvalid;

  /// No description provided for @pluginsLinkContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get pluginsLinkContinue;

  /// No description provided for @pluginsLinkAddRepo.
  ///
  /// In en, this message translates to:
  /// **'Add repository'**
  String get pluginsLinkAddRepo;

  /// No description provided for @pluginsUpdateAllRunning.
  ///
  /// In en, this message translates to:
  /// **'Updating {done} / {total}…'**
  String pluginsUpdateAllRunning(int done, int total);

  /// No description provided for @pluginsUpdateFailedLine.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t update: {reason}'**
  String pluginsUpdateFailedLine(String reason);

  /// No description provided for @pluginsUpdateReasonProblems.
  ///
  /// In en, this message translates to:
  /// **'the new package is not valid'**
  String get pluginsUpdateReasonProblems;

  /// No description provided for @pluginsUpdateReasonKind.
  ///
  /// In en, this message translates to:
  /// **'the new version is another kind or no longer plays music; remove the plugin, then install it'**
  String get pluginsUpdateReasonKind;

  /// No description provided for @pluginsUpdateReasonGone.
  ///
  /// In en, this message translates to:
  /// **'the plugin or its repository is gone'**
  String get pluginsUpdateReasonGone;

  /// No description provided for @pluginsUpdateReasonNoNewer.
  ///
  /// In en, this message translates to:
  /// **'no newer version'**
  String get pluginsUpdateReasonNoNewer;

  /// No description provided for @pluginsUpdateReasonStorage.
  ///
  /// In en, this message translates to:
  /// **'it could not be saved on this device'**
  String get pluginsUpdateReasonStorage;

  /// No description provided for @pluginsUpdateReasonPro.
  ///
  /// In en, this message translates to:
  /// **'needs Hilody Pro'**
  String get pluginsUpdateReasonPro;

  /// No description provided for @pluginsUpdateReasonOther.
  ///
  /// In en, this message translates to:
  /// **'something went wrong'**
  String get pluginsUpdateReasonOther;

  /// No description provided for @pluginsUpdateAllUpdated.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Updated 1 plugin} other{Updated {count} plugins}}'**
  String pluginsUpdateAllUpdated(int count);

  /// No description provided for @pluginsUpdateAllFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 could not be updated} other{{count} could not be updated}}'**
  String pluginsUpdateAllFailed(int count);

  /// No description provided for @pluginsRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String pluginsRemoveTitle(String name);

  /// No description provided for @pluginsRemoveBy.
  ///
  /// In en, this message translates to:
  /// **'{author} · version {version}'**
  String pluginsRemoveBy(String author, int version);

  /// No description provided for @pluginsRemoveWillDelete.
  ///
  /// In en, this message translates to:
  /// **'Will be removed'**
  String get pluginsRemoveWillDelete;

  /// No description provided for @pluginsRemoveCode.
  ///
  /// In en, this message translates to:
  /// **'The plugin’s code'**
  String get pluginsRemoveCode;

  /// No description provided for @pluginsRemoveSettings.
  ///
  /// In en, this message translates to:
  /// **'The plugin’s settings'**
  String get pluginsRemoveSettings;

  /// No description provided for @pluginsRemoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get pluginsRemoveConfirm;

  /// No description provided for @pluginsRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed {name}'**
  String pluginsRemoved(String name);

  /// No description provided for @pluginsRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t remove {name}'**
  String pluginsRemoveFailed(String name);

  /// No description provided for @pluginsPkgLoadingTitle.
  ///
  /// In en, this message translates to:
  /// **'Install plugin'**
  String get pluginsPkgLoadingTitle;

  /// No description provided for @pluginsUpdatedNoVersion.
  ///
  /// In en, this message translates to:
  /// **'Updated {name}'**
  String pluginsUpdatedNoVersion(String name);

  /// No description provided for @pluginsPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugin details'**
  String get pluginsPageTitle;

  /// No description provided for @pluginsPageLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the plugin list'**
  String get pluginsPageLoadFailed;

  /// No description provided for @pluginsPageGone.
  ///
  /// In en, this message translates to:
  /// **'This plugin is no longer installed.'**
  String get pluginsPageGone;

  /// No description provided for @pluginsPageToStore.
  ///
  /// In en, this message translates to:
  /// **'Back to the plugin store'**
  String get pluginsPageToStore;

  /// No description provided for @pluginsPageByline.
  ///
  /// In en, this message translates to:
  /// **'{author} · version {version}'**
  String pluginsPageByline(String author, int version);

  /// No description provided for @pluginsPageUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'New version {version}'**
  String pluginsPageUpdateTitle(int version);

  /// No description provided for @pluginsPageUpdateBusy.
  ///
  /// In en, this message translates to:
  /// **'Working'**
  String get pluginsPageUpdateBusy;

  /// No description provided for @pluginsPageRefreshList.
  ///
  /// In en, this message translates to:
  /// **'Refresh the list'**
  String get pluginsPageRefreshList;

  /// No description provided for @pluginsPageNeedsConfigTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} needs to be set up'**
  String pluginsPageNeedsConfigTitle(String name);

  /// No description provided for @pluginsPageNeedsConfigBody.
  ///
  /// In en, this message translates to:
  /// **'The plugin can’t run until it has: {fields}.'**
  String pluginsPageNeedsConfigBody(String fields);

  /// No description provided for @pluginsPageOpenConfig.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get pluginsPageOpenConfig;

  /// No description provided for @pluginsPageBrokenTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the plugin’s package'**
  String get pluginsPageBrokenTitle;

  /// No description provided for @pluginsPageBrokenBody.
  ///
  /// In en, this message translates to:
  /// **'The plugin’s folder is missing or damaged, so it doesn’t run. Reinstalling keeps its settings and data.'**
  String get pluginsPageBrokenBody;

  /// No description provided for @pluginsPageBrokenBodyFile.
  ///
  /// In en, this message translates to:
  /// **'The plugin’s folder is missing or damaged, so it doesn’t run. This plugin was installed from a file: remove it and install the file again.'**
  String get pluginsPageBrokenBodyFile;

  /// No description provided for @pluginsPageReinstall.
  ///
  /// In en, this message translates to:
  /// **'Reinstall'**
  String get pluginsPageReinstall;

  /// No description provided for @pluginsPageReinstalled.
  ///
  /// In en, this message translates to:
  /// **'Reinstalled {name}'**
  String pluginsPageReinstalled(String name);

  /// No description provided for @pluginsPageReinstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t reinstall: {reason}'**
  String pluginsPageReinstallFailed(String reason);

  /// No description provided for @pluginsPageDetails.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get pluginsPageDetails;

  /// No description provided for @pluginsPageDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get pluginsPageDescription;

  /// No description provided for @pluginsRemoveKeepTranslations.
  ///
  /// In en, this message translates to:
  /// **'Saved translations, until you choose “Delete saved translations”'**
  String get pluginsRemoveKeepTranslations;

  /// No description provided for @pluginsRemoveKeepSongInfo.
  ///
  /// In en, this message translates to:
  /// **'Information filled in and saved to songs'**
  String get pluginsRemoveKeepSongInfo;

  /// No description provided for @pluginsPageConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get pluginsPageConnection;

  /// No description provided for @pluginsPageAbilities.
  ///
  /// In en, this message translates to:
  /// **'What this plugin does'**
  String get pluginsPageAbilities;

  /// No description provided for @pluginsAbilityViewOnly.
  ///
  /// In en, this message translates to:
  /// **'View only'**
  String get pluginsAbilityViewOnly;

  /// No description provided for @pluginsAbilitySearchMusic.
  ///
  /// In en, this message translates to:
  /// **'Search music'**
  String get pluginsAbilitySearchMusic;

  /// No description provided for @pluginsAbilityDiscover.
  ///
  /// In en, this message translates to:
  /// **'Discover page'**
  String get pluginsAbilityDiscover;

  /// No description provided for @pluginsAbilityRadio.
  ///
  /// In en, this message translates to:
  /// **'Radio'**
  String get pluginsAbilityRadio;

  /// No description provided for @pluginsAbilitySourceLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics of songs from this source'**
  String get pluginsAbilitySourceLyrics;

  /// No description provided for @pluginsAbilityFindLyrics.
  ///
  /// In en, this message translates to:
  /// **'Find lyrics'**
  String get pluginsAbilityFindLyrics;

  /// No description provided for @pluginsAbilitySynced.
  ///
  /// In en, this message translates to:
  /// **'Line by line'**
  String get pluginsAbilitySynced;

  /// No description provided for @pluginsAbilityWordTimed.
  ///
  /// In en, this message translates to:
  /// **'Word by word (karaoke)'**
  String get pluginsAbilityWordTimed;

  /// No description provided for @pluginsAbilityTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translate lyrics'**
  String get pluginsAbilityTranslate;

  /// No description provided for @pluginsAbilityTranslateAi.
  ///
  /// In en, this message translates to:
  /// **'Translate lyrics with AI'**
  String get pluginsAbilityTranslateAi;

  /// No description provided for @pluginsAbilityRomanizeAi.
  ///
  /// In en, this message translates to:
  /// **'Transliterate lyrics with AI'**
  String get pluginsAbilityRomanizeAi;

  /// No description provided for @pluginsAbilityMetadata.
  ///
  /// In en, this message translates to:
  /// **'Finds song info to fill in tags'**
  String get pluginsAbilityMetadata;

  /// No description provided for @pluginsAbilityAiChat.
  ///
  /// In en, this message translates to:
  /// **'Connects an AI service you can chat with'**
  String get pluginsAbilityAiChat;

  /// No description provided for @pluginsAbilityWeb.
  ///
  /// In en, this message translates to:
  /// **'Searches the web for the AI assistant'**
  String get pluginsAbilityWeb;

  /// No description provided for @pluginsPageData.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get pluginsPageData;

  /// No description provided for @pluginsPageOwnStorage.
  ///
  /// In en, this message translates to:
  /// **'Plugin’s own storage'**
  String get pluginsPageOwnStorage;

  /// No description provided for @pluginsPageSavedLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics saved from this source'**
  String get pluginsPageSavedLyrics;

  /// No description provided for @pluginsPageTrackCache.
  ///
  /// In en, this message translates to:
  /// **'Track and cover cache'**
  String get pluginsPageTrackCache;

  /// No description provided for @pluginsPageLog.
  ///
  /// In en, this message translates to:
  /// **'Log'**
  String get pluginsPageLog;

  /// No description provided for @pluginsPageOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get pluginsPageOpen;

  /// No description provided for @pluginsPageBadgeAi.
  ///
  /// In en, this message translates to:
  /// **'AI'**
  String get pluginsPageBadgeAi;

  /// No description provided for @pluginsRepoAddressCopied.
  ///
  /// In en, this message translates to:
  /// **'Repository address copied'**
  String get pluginsRepoAddressCopied;

  /// No description provided for @pluginsRepoCopyAddress.
  ///
  /// In en, this message translates to:
  /// **'Copy address'**
  String get pluginsRepoCopyAddress;

  /// No description provided for @pluginsCfgReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the plugin’s settings'**
  String get pluginsCfgReadFailed;

  /// No description provided for @pluginsCfgRequired.
  ///
  /// In en, this message translates to:
  /// **'This setting is required'**
  String get pluginsCfgRequired;

  /// No description provided for @pluginsCfgNotNumber.
  ///
  /// In en, this message translates to:
  /// **'Enter a number'**
  String get pluginsCfgNotNumber;

  /// No description provided for @pluginsCfgNotInteger.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number'**
  String get pluginsCfgNotInteger;

  /// No description provided for @pluginsCfgMin.
  ///
  /// In en, this message translates to:
  /// **'Must be {min} or more'**
  String pluginsCfgMin(String min);

  /// No description provided for @pluginsCfgMax.
  ///
  /// In en, this message translates to:
  /// **'Must be {max} or less'**
  String pluginsCfgMax(String max);

  /// No description provided for @pluginsCfgMinLength.
  ///
  /// In en, this message translates to:
  /// **'Enter at least {n} characters'**
  String pluginsCfgMinLength(String n);

  /// No description provided for @pluginsCfgMaxLength.
  ///
  /// In en, this message translates to:
  /// **'Enter at most {n} characters'**
  String pluginsCfgMaxLength(String n);

  /// No description provided for @pluginsCfgBadUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter an https address, or http for a device on your home network'**
  String get pluginsCfgBadUrl;

  /// No description provided for @pluginsCfgTooFew.
  ///
  /// In en, this message translates to:
  /// **'Choose or add at least {n} items'**
  String pluginsCfgTooFew(String n);

  /// No description provided for @pluginsCfgTooMany.
  ///
  /// In en, this message translates to:
  /// **'At most {n} items'**
  String pluginsCfgTooMany(String n);

  /// No description provided for @pluginsCfgBadItem.
  ///
  /// In en, this message translates to:
  /// **'One of the items is not valid'**
  String get pluginsCfgBadItem;

  /// No description provided for @pluginsCfgBadName.
  ///
  /// In en, this message translates to:
  /// **'Enter a name of 1 to 100 characters with no space at either end'**
  String get pluginsCfgBadName;

  /// No description provided for @pluginsCfgDuplicateName.
  ///
  /// In en, this message translates to:
  /// **'Another row already uses this name'**
  String get pluginsCfgDuplicateName;

  /// No description provided for @pluginsCfgRefusedValue.
  ///
  /// In en, this message translates to:
  /// **'This setting doesn’t accept that value.'**
  String get pluginsCfgRefusedValue;

  /// No description provided for @pluginsCfgRefusedTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The plugin’s settings are too large to save.'**
  String get pluginsCfgRefusedTooLarge;

  /// No description provided for @pluginsCfgRefusedGone.
  ///
  /// In en, this message translates to:
  /// **'This setting no longer exists. The plugin may have been removed or changed.'**
  String get pluginsCfgRefusedGone;

  /// No description provided for @pluginsCfgRefusedOther.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t save the setting (try again later)'**
  String get pluginsCfgRefusedOther;

  /// No description provided for @pluginsCfgNotChosen.
  ///
  /// In en, this message translates to:
  /// **'Not chosen'**
  String get pluginsCfgNotChosen;

  /// No description provided for @pluginsCfgNoModel.
  ///
  /// In en, this message translates to:
  /// **'No model'**
  String get pluginsCfgNoModel;

  /// No description provided for @pluginsCfgOwnTag.
  ///
  /// In en, this message translates to:
  /// **'Added by you'**
  String get pluginsCfgOwnTag;

  /// No description provided for @pluginsCfgRemoveModel.
  ///
  /// In en, this message translates to:
  /// **'Remove this model'**
  String get pluginsCfgRemoveModel;

  /// No description provided for @pluginsCfgAddModel.
  ///
  /// In en, this message translates to:
  /// **'Add model…'**
  String get pluginsCfgAddModel;

  /// No description provided for @pluginsCfgAddModelTitle.
  ///
  /// In en, this message translates to:
  /// **'Add model'**
  String get pluginsCfgAddModelTitle;

  /// No description provided for @pluginsCfgModelNameHint.
  ///
  /// In en, this message translates to:
  /// **'Model name, exactly as the server expects it'**
  String get pluginsCfgModelNameHint;

  /// No description provided for @pluginsCfgModelNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Note (optional), for example: Ollama at home'**
  String get pluginsCfgModelNoteHint;

  /// No description provided for @pluginsCfgAddAndChoose.
  ///
  /// In en, this message translates to:
  /// **'Add and choose'**
  String get pluginsCfgAddAndChoose;

  /// No description provided for @pluginsCfgMaxChosen.
  ///
  /// In en, this message translates to:
  /// **'At most {n}'**
  String pluginsCfgMaxChosen(String n);

  /// No description provided for @pluginsCfgAddRow.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get pluginsCfgAddRow;

  /// No description provided for @pluginsCfgRemoveRow.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get pluginsCfgRemoveRow;

  /// No description provided for @pluginsCfgNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get pluginsCfgNameLabel;

  /// No description provided for @pluginsCfgValueLabel.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get pluginsCfgValueLabel;

  /// No description provided for @pluginsCfgStepDown.
  ///
  /// In en, this message translates to:
  /// **'Decrease by {step}'**
  String pluginsCfgStepDown(String step);

  /// No description provided for @pluginsCfgStepUp.
  ///
  /// In en, this message translates to:
  /// **'Increase by {step}'**
  String pluginsCfgStepUp(String step);

  /// No description provided for @pluginsDataStorageValue.
  ///
  /// In en, this message translates to:
  /// **'{used} KB / {quota} KB'**
  String pluginsDataStorageValue(int used, int quota);

  /// No description provided for @pluginsDataClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get pluginsDataClear;

  /// No description provided for @pluginsDataClearStorageTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear the plugin’s own storage'**
  String get pluginsDataClearStorageTooltip;

  /// No description provided for @pluginsDataClearLyricsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Clear the lyrics saved from this source'**
  String get pluginsDataClearLyricsTooltip;

  /// No description provided for @pluginsDataClearStorageTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear the plugin’s own storage?'**
  String get pluginsDataClearStorageTitle;

  /// No description provided for @pluginsDataClearStorageBody.
  ///
  /// In en, this message translates to:
  /// **'The plugin may need to sign in or be set up again.'**
  String get pluginsDataClearStorageBody;

  /// No description provided for @pluginsDataStorageCleared.
  ///
  /// In en, this message translates to:
  /// **'Own storage cleared'**
  String get pluginsDataStorageCleared;

  /// No description provided for @pluginsDataSavedLyricsValue.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} · {size}'**
  String pluginsDataSavedLyricsValue(int count, String size);

  /// No description provided for @pluginsDataSavedLyricsNone.
  ///
  /// In en, this message translates to:
  /// **'None yet'**
  String get pluginsDataSavedLyricsNone;

  /// No description provided for @pluginsDataClearLyricsTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear the lyrics saved from this source?'**
  String get pluginsDataClearLyricsTitle;

  /// No description provided for @pluginsDataClearLyricsBody.
  ///
  /// In en, this message translates to:
  /// **'Lyrics saved from this source will be deleted. Pinned lyrics and .lrc files are kept.'**
  String get pluginsDataClearLyricsBody;

  /// No description provided for @pluginsDataLyricsCleared.
  ///
  /// In en, this message translates to:
  /// **'Saved lyrics cleared'**
  String get pluginsDataLyricsCleared;

  /// No description provided for @pluginsDataClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t clear the data'**
  String get pluginsDataClearFailed;

  /// No description provided for @pluginsDataLogSummary.
  ///
  /// In en, this message translates to:
  /// **'{errors, plural, =1{1 error today} other{{errors} errors today}} · {total, plural, =1{1 entry} other{{total} entries}}'**
  String pluginsDataLogSummary(int errors, int total);

  /// No description provided for @pluginsDataLogNoErrors.
  ///
  /// In en, this message translates to:
  /// **'No errors'**
  String get pluginsDataLogNoErrors;

  /// No description provided for @pluginsPausedTitle.
  ///
  /// In en, this message translates to:
  /// **'Paused for {minutes, plural, =1{1 minute} other{{minutes} minutes}}: the server says too many requests (429)'**
  String pluginsPausedTitle(int minutes);

  /// No description provided for @pluginsPausedBody.
  ///
  /// In en, this message translates to:
  /// **'Hilody asks this source again after {time}. Other sources still search as usual.'**
  String pluginsPausedBody(String time);

  /// No description provided for @pluginsLogsTitle.
  ///
  /// In en, this message translates to:
  /// **'Log'**
  String get pluginsLogsTitle;

  /// No description provided for @pluginsLogsFilterLabel.
  ///
  /// In en, this message translates to:
  /// **'Filter the log'**
  String get pluginsLogsFilterLabel;

  /// No description provided for @pluginsLogsAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get pluginsLogsAll;

  /// No description provided for @pluginsLogsErrors.
  ///
  /// In en, this message translates to:
  /// **'Errors'**
  String get pluginsLogsErrors;

  /// No description provided for @pluginsLogsCaption.
  ///
  /// In en, this message translates to:
  /// **'Every time the plugin fails or writes to the console. Hilody hides the settings values, own storage and tokens it knows of. A plugin can still write other information: look before you share.'**
  String get pluginsLogsCaption;

  /// No description provided for @pluginsLogsFooter.
  ///
  /// In en, this message translates to:
  /// **'Kept for the last 7 days (at most 1 MB per plugin). File: {path}'**
  String pluginsLogsFooter(String path);

  /// No description provided for @pluginsLogsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No entries yet'**
  String get pluginsLogsEmpty;

  /// No description provided for @pluginsLogsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the log'**
  String get pluginsLogsLoadFailed;

  /// No description provided for @pluginsLogsOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open the log folder'**
  String get pluginsLogsOpenFolder;

  /// No description provided for @pluginsLogsOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open the log folder'**
  String get pluginsLogsOpenFailed;

  /// No description provided for @pluginsLogsShareSoon.
  ///
  /// In en, this message translates to:
  /// **'Share · {soon}'**
  String pluginsLogsShareSoon(String soon);

  /// No description provided for @pluginsLogsClear.
  ///
  /// In en, this message translates to:
  /// **'Clear the log'**
  String get pluginsLogsClear;

  /// No description provided for @pluginsLogsClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear the plugin’s log?'**
  String get pluginsLogsClearTitle;

  /// No description provided for @pluginsLogsClearBody.
  ///
  /// In en, this message translates to:
  /// **'The log entries of {name} will be deleted. The plugin is not affected.'**
  String pluginsLogsClearBody(String name);

  /// No description provided for @pluginsLogsCleared.
  ///
  /// In en, this message translates to:
  /// **'Log cleared'**
  String get pluginsLogsCleared;

  /// No description provided for @pluginsLogsJobTarget.
  ///
  /// In en, this message translates to:
  /// **'{job} · {target}'**
  String pluginsLogsJobTarget(String job, String target);

  /// No description provided for @pluginsLogsResultOk.
  ///
  /// In en, this message translates to:
  /// **'Console output only'**
  String get pluginsLogsResultOk;

  /// No description provided for @pluginsLogsResultError.
  ///
  /// In en, this message translates to:
  /// **'Error: {reason}'**
  String pluginsLogsResultError(String reason);

  /// No description provided for @pluginsLogsResultErrorWith.
  ///
  /// In en, this message translates to:
  /// **'Error: {reason} · {message}'**
  String pluginsLogsResultErrorWith(String reason, String message);

  /// No description provided for @pluginsLogsKindRateLimited.
  ///
  /// In en, this message translates to:
  /// **'too many requests (429)'**
  String get pluginsLogsKindRateLimited;

  /// No description provided for @pluginsLogsKindInvalidResponse.
  ///
  /// In en, this message translates to:
  /// **'invalid response'**
  String get pluginsLogsKindInvalidResponse;

  /// No description provided for @pluginsLogsKindServer.
  ///
  /// In en, this message translates to:
  /// **'server error'**
  String get pluginsLogsKindServer;

  /// No description provided for @pluginsLogsKindAuth.
  ///
  /// In en, this message translates to:
  /// **'sign-in needed or wrong key'**
  String get pluginsLogsKindAuth;

  /// No description provided for @pluginsLogsKindQuota.
  ///
  /// In en, this message translates to:
  /// **'quota used up'**
  String get pluginsLogsKindQuota;

  /// No description provided for @pluginsLogsKindTimeout.
  ///
  /// In en, this message translates to:
  /// **'timed out'**
  String get pluginsLogsKindTimeout;

  /// No description provided for @pluginsLogsKindMemory.
  ///
  /// In en, this message translates to:
  /// **'out of memory'**
  String get pluginsLogsKindMemory;

  /// No description provided for @pluginsLogsKindStack.
  ///
  /// In en, this message translates to:
  /// **'code nested too deep'**
  String get pluginsLogsKindStack;

  /// No description provided for @pluginsLogsKindOutputTooLarge.
  ///
  /// In en, this message translates to:
  /// **'result too large'**
  String get pluginsLogsKindOutputTooLarge;

  /// No description provided for @pluginsLogsKindInternal.
  ///
  /// In en, this message translates to:
  /// **'internal error'**
  String get pluginsLogsKindInternal;

  /// No description provided for @pluginsLogsKindNetwork.
  ///
  /// In en, this message translates to:
  /// **'network error'**
  String get pluginsLogsKindNetwork;

  /// No description provided for @pluginsLogsKindTls.
  ///
  /// In en, this message translates to:
  /// **'secure connection failed'**
  String get pluginsLogsKindTls;

  /// No description provided for @pluginsLogsKindUnavailable.
  ///
  /// In en, this message translates to:
  /// **'no longer on the source'**
  String get pluginsLogsKindUnavailable;

  /// No description provided for @pluginsLogsKindUnsupported.
  ///
  /// In en, this message translates to:
  /// **'not supported'**
  String get pluginsLogsKindUnsupported;

  /// No description provided for @pluginsLogsKindOther.
  ///
  /// In en, this message translates to:
  /// **'{kind}'**
  String pluginsLogsKindOther(String kind);

  /// No description provided for @pluginsRemoveStorage.
  ///
  /// In en, this message translates to:
  /// **'Own storage ({size} KB)'**
  String pluginsRemoveStorage(int size);

  /// No description provided for @pluginsRemoveLog.
  ///
  /// In en, this message translates to:
  /// **'The plugin’s log'**
  String get pluginsRemoveLog;

  /// No description provided for @pluginsRemoveKeepLyrics.
  ///
  /// In en, this message translates to:
  /// **'Saved lyrics of {count, plural, =1{1 song} other{{count} songs}} and pinned lyrics from this source'**
  String pluginsRemoveKeepLyrics(int count);

  /// No description provided for @pluginsRemoveKeepPinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned lyrics from this source (if any)'**
  String get pluginsRemoveKeepPinned;

  /// No description provided for @pluginsRemoveKeepLrc.
  ///
  /// In en, this message translates to:
  /// **'The .lrc files written next to songs'**
  String get pluginsRemoveKeepLrc;

  /// No description provided for @pluginsRemoveKeepSongsAgain.
  ///
  /// In en, this message translates to:
  /// **'Songs of this source in playlists, Favorites and history (they cannot play until it is installed again)'**
  String get pluginsRemoveKeepSongsAgain;

  /// No description provided for @pluginsRemoveKeepSongs.
  ///
  /// In en, this message translates to:
  /// **'Songs of this source in playlists, Favorites and history (they no longer play, even after installing from a file again)'**
  String get pluginsRemoveKeepSongs;

  /// No description provided for @pluginsRemoveKeepCovers.
  ///
  /// In en, this message translates to:
  /// **'Covers already downloaded for those songs'**
  String get pluginsRemoveKeepCovers;

  /// No description provided for @pluginsRemoveKeep.
  ///
  /// In en, this message translates to:
  /// **'Kept'**
  String get pluginsRemoveKeep;

  /// No description provided for @pluginsPageConnectionRow.
  ///
  /// In en, this message translates to:
  /// **'Requests at once, spacing'**
  String get pluginsPageConnectionRow;

  /// No description provided for @pluginsReasonSeekbarCode.
  ///
  /// In en, this message translates to:
  /// **'{detail}: a skin cannot contain code'**
  String pluginsReasonSeekbarCode(String detail);

  /// No description provided for @pluginsReasonAssetMissing.
  ///
  /// In en, this message translates to:
  /// **'{detail}: the package does not contain this file'**
  String pluginsReasonAssetMissing(String detail);

  /// No description provided for @pluginsReasonAssetFormat.
  ///
  /// In en, this message translates to:
  /// **'{detail}: not a valid PNG or WebP image'**
  String pluginsReasonAssetFormat(String detail);

  /// No description provided for @pluginsReasonAssetAnimated.
  ///
  /// In en, this message translates to:
  /// **'{detail}: animated images are not supported, use a still image'**
  String pluginsReasonAssetAnimated(String detail);

  /// No description provided for @pluginsReasonAssetExtension.
  ///
  /// In en, this message translates to:
  /// **'{detail}: the file extension does not match the image'**
  String pluginsReasonAssetExtension(String detail);

  /// No description provided for @pluginsReasonAssetSize.
  ///
  /// In en, this message translates to:
  /// **'{detail}: the image is too large, at most {max} px on each side'**
  String pluginsReasonAssetSize(String detail, int max);

  /// No description provided for @pluginsReasonAssetSizeOver.
  ///
  /// In en, this message translates to:
  /// **'{detail}: the image is {width} × {height} px, at most {max} px on each side'**
  String pluginsReasonAssetSizeOver(
    String detail,
    int width,
    int height,
    int max,
  );

  /// No description provided for @pluginsReasonAssetSizeZero.
  ///
  /// In en, this message translates to:
  /// **'{detail}: the image has a side of 0 px'**
  String pluginsReasonAssetSizeZero(String detail);

  /// No description provided for @pluginsReasonAssetPair.
  ///
  /// In en, this message translates to:
  /// **'The two pictures of the scene must be the same size.'**
  String get pluginsReasonAssetPair;

  /// No description provided for @pluginsReasonAssetFrames.
  ///
  /// In en, this message translates to:
  /// **'{detail}: the image width does not divide by its number of frames'**
  String pluginsReasonAssetFrames(String detail);

  /// No description provided for @pluginsReasonThumbTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Seek bar thumb is at most {max} × {max} (package declares {width} × {height})'**
  String pluginsReasonThumbTooLarge(int max, String width, String height);

  /// No description provided for @pluginsReasonAssetOther.
  ///
  /// In en, this message translates to:
  /// **'{detail}: the image cannot be used'**
  String pluginsReasonAssetOther(String detail);

  /// No description provided for @pluginsReasonAssetLottie.
  ///
  /// In en, this message translates to:
  /// **'{detail}: this Lottie file {reason, select, format{is not valid Lottie JSON or is over 256 KB} depth{is nested more than 32 levels deep} nodes{has more than 20,000 values} frameRate{needs a frame rate of 1 to 60} duration{must run 1 to 300 frames} canvas{needs a width and height of 1 to 1024} threeD{uses 3D layers, which are not supported} assets{uses images, precompositions, fonts or text, which are not supported} layers{must have 1 to 20 layers} layerType{uses a layer type that is not supported (only shape and null layers)} matte{uses mattes, which are not supported} effects{uses layer effects, which are not supported} expression{uses expressions, which are not supported} shape{uses a shape type that is not supported (repeaters and merges included)} starPoints{has a star with more than 64 points} layerIndex{needs unique whole-number layer indexes} parent{has a layer whose parent does not exist} parentCycle{has layers that are each other\'s parent} recolor{names more than 8 recolor groups, or a group it does not have} paused{has a paused frame outside the animation} slots{uses slots, which are not supported} dash{uses dashed strokes, which are not supported} gradient{has a gradient with more than 16 stops} key{has a setting this app does not know} number{has a number that is too large} easing{has a keyframe easing that is too extreme, or more than 64 different easings} decode{could not be read as a Lottie animation} other{breaks a limit}}'**
  String pluginsReasonAssetLottie(String detail, String reason);

  /// No description provided for @pluginsRemoveSeekBars.
  ///
  /// In en, this message translates to:
  /// **'Seek bar goes back to Bars.'**
  String get pluginsRemoveSeekBars;

  /// No description provided for @pluginsRemoveSeekStar.
  ///
  /// In en, this message translates to:
  /// **'★ goes back to Flat bar.'**
  String get pluginsRemoveSeekStar;

  /// No description provided for @pluginsDataSavedLyricsMisses.
  ///
  /// In en, this message translates to:
  /// **'None yet · {count, plural, =1{1 song} other{{count} songs}} without lyrics'**
  String pluginsDataSavedLyricsMisses(int count);

  /// No description provided for @pluginsSuggestTitle.
  ///
  /// In en, this message translates to:
  /// **'Suggested'**
  String get pluginsSuggestTitle;

  /// No description provided for @pluginsSuggestCaption.
  ///
  /// In en, this message translates to:
  /// **'Hilody only suggests. It never adds a repository by itself.'**
  String get pluginsSuggestCaption;

  /// No description provided for @pluginsSuggestByHilody.
  ///
  /// In en, this message translates to:
  /// **'By Hilody'**
  String get pluginsSuggestByHilody;

  /// No description provided for @pluginsSuggestThirdParty.
  ///
  /// In en, this message translates to:
  /// **'Third party'**
  String get pluginsSuggestThirdParty;

  /// No description provided for @pluginsSuggestPlugins.
  ///
  /// In en, this message translates to:
  /// **'plugins'**
  String get pluginsSuggestPlugins;

  /// No description provided for @pluginsSuggestSkins.
  ///
  /// In en, this message translates to:
  /// **'skins'**
  String get pluginsSuggestSkins;

  /// No description provided for @pluginsSuggestSkills.
  ///
  /// In en, this message translates to:
  /// **'skills'**
  String get pluginsSuggestSkills;

  /// No description provided for @pluginsSuggestAdd.
  ///
  /// In en, this message translates to:
  /// **'Add repository {name}'**
  String pluginsSuggestAdd(String name);

  /// No description provided for @pluginsNoRepoWithPlugins.
  ///
  /// In en, this message translates to:
  /// **'No repository with plugins yet'**
  String get pluginsNoRepoWithPlugins;

  /// No description provided for @pluginsWebClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get pluginsWebClose;

  /// No description provided for @pluginsWebReload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get pluginsWebReload;

  /// No description provided for @pluginsWebStop.
  ///
  /// In en, this message translates to:
  /// **'Stop loading'**
  String get pluginsWebStop;

  /// No description provided for @pluginsWebAddress.
  ///
  /// In en, this message translates to:
  /// **'Page address'**
  String get pluginsWebAddress;

  /// No description provided for @pluginsWebAddressTap.
  ///
  /// In en, this message translates to:
  /// **'Page address: {url}, tap to edit'**
  String pluginsWebAddressTap(String url);

  /// No description provided for @pluginsWebLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading the page'**
  String get pluginsWebLoading;

  /// No description provided for @pluginsWebBadAddress.
  ///
  /// In en, this message translates to:
  /// **'Not a valid address'**
  String get pluginsWebBadAddress;

  /// No description provided for @pluginsWebHttpsOnly.
  ///
  /// In en, this message translates to:
  /// **'Hilody opens https pages only'**
  String get pluginsWebHttpsOnly;

  /// No description provided for @pluginsWebBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get pluginsWebBack;

  /// No description provided for @pluginsWebFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Can’t open the page'**
  String get pluginsWebFailedTitle;

  /// No description provided for @pluginsWebFailedBody.
  ///
  /// In en, this message translates to:
  /// **'{host} is not answering. Try again later, or open it in the browser.'**
  String pluginsWebFailedBody(String host);

  /// No description provided for @pluginsWebOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'No network.'**
  String get pluginsWebOfflineTitle;

  /// No description provided for @pluginsWebOfflineBody.
  ///
  /// In en, this message translates to:
  /// **'Web pages need a network. Music on this device still plays from the Library.'**
  String get pluginsWebOfflineBody;

  /// No description provided for @pluginsWebUnsafeTitle.
  ///
  /// In en, this message translates to:
  /// **'Connection is not secure'**
  String get pluginsWebUnsafeTitle;

  /// No description provided for @pluginsWebUnsafeBody.
  ///
  /// In en, this message translates to:
  /// **'The certificate of {host} is not valid, so Hilody does not open this page.'**
  String pluginsWebUnsafeBody(String host);

  /// No description provided for @pluginsWebUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'Android System WebView is missing or turned off on this device.'**
  String get pluginsWebUnavailableBody;

  /// No description provided for @pluginsWebOpenBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get pluginsWebOpenBrowser;

  /// No description provided for @pluginsWebOpenBrowserFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open the browser'**
  String get pluginsWebOpenBrowserFailed;

  /// No description provided for @pluginsWebPageGone.
  ///
  /// In en, this message translates to:
  /// **'The web page hit an error and was closed'**
  String get pluginsWebPageGone;

  /// No description provided for @pluginsWebDialogBlock.
  ///
  /// In en, this message translates to:
  /// **'Block dialogs'**
  String get pluginsWebDialogBlock;

  /// No description provided for @pluginsWebDialogClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get pluginsWebDialogClose;

  /// No description provided for @pluginsWebDialogAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get pluginsWebDialogAccept;

  /// No description provided for @pluginsWebDownloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Open in browser?'**
  String get pluginsWebDownloadTitle;

  /// No description provided for @pluginsWebDownloadBody.
  ///
  /// In en, this message translates to:
  /// **'Hilody does not download files in the app. Open the download link from {host} in the browser.'**
  String pluginsWebDownloadBody(String host);

  /// No description provided for @pluginsWebMenu.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get pluginsWebMenu;

  /// No description provided for @pluginsWebCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get pluginsWebCopyLink;

  /// No description provided for @pluginsWebLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get pluginsWebLinkCopied;

  /// No description provided for @pluginsWebShare.
  ///
  /// In en, this message translates to:
  /// **'Share link'**
  String get pluginsWebShare;

  /// No description provided for @pluginsWebClear.
  ///
  /// In en, this message translates to:
  /// **'Clear website data'**
  String get pluginsWebClear;

  /// No description provided for @pluginsWebClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear website data?'**
  String get pluginsWebClearTitle;

  /// No description provided for @pluginsWebClearBody.
  ///
  /// In en, this message translates to:
  /// **'Removes the cookies and sign-in data of every page opened in Hilody. You will be signed out of those sites. Music and plugin settings do not change.'**
  String get pluginsWebClearBody;

  /// No description provided for @pluginsWebClearConfirm.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get pluginsWebClearConfirm;

  /// No description provided for @pluginsWebCleared.
  ///
  /// In en, this message translates to:
  /// **'Website data cleared'**
  String get pluginsWebCleared;

  /// No description provided for @pluginsWebClearFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t clear website data'**
  String get pluginsWebClearFailed;

  /// No description provided for @pluginsWebOpenInHilody.
  ///
  /// In en, this message translates to:
  /// **'Open in Hilody'**
  String get pluginsWebOpenInHilody;

  /// No description provided for @pluginsWebCannotOpen.
  ///
  /// In en, this message translates to:
  /// **'Hilody cannot open this page'**
  String get pluginsWebCannotOpen;

  /// No description provided for @pluginsWebSourceLocked.
  ///
  /// In en, this message translates to:
  /// **'This source is locked in the Free version'**
  String get pluginsWebSourceLocked;

  /// No description provided for @pluginsWebPickTitle.
  ///
  /// In en, this message translates to:
  /// **'Open with which plugin?'**
  String get pluginsWebPickTitle;

  /// No description provided for @pluginsWebPickCaption.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} installed plugin takes this link} other{{count} installed plugins take this link}}'**
  String pluginsWebPickCaption(int count);

  /// No description provided for @pluginsWebOpenInApp.
  ///
  /// In en, this message translates to:
  /// **'Open in app'**
  String get pluginsWebOpenInApp;

  /// No description provided for @pluginsWebSession.
  ///
  /// In en, this message translates to:
  /// **'Use the signed-in account'**
  String get pluginsWebSession;

  /// No description provided for @pluginsWebSessionHost.
  ///
  /// In en, this message translates to:
  /// **'Uses the cookies of {host}'**
  String pluginsWebSessionHost(String host);

  /// No description provided for @pluginsCookie.
  ///
  /// In en, this message translates to:
  /// **'Cookie'**
  String get pluginsCookie;

  /// No description provided for @pluginsCookieCount.
  ///
  /// In en, this message translates to:
  /// **'{host} · {count, plural, =1{1 cookie} other{{count} cookies}}'**
  String pluginsCookieCount(String host, int count);

  /// No description provided for @pluginsCookieNone.
  ///
  /// In en, this message translates to:
  /// **'{host} · None yet'**
  String pluginsCookieNone(String host);

  /// No description provided for @pluginsCookieHint.
  ///
  /// In en, this message translates to:
  /// **'name=value; name=value'**
  String get pluginsCookieHint;

  /// No description provided for @pluginsCookieFormat.
  ///
  /// In en, this message translates to:
  /// **'Use name=value, separated by ;'**
  String get pluginsCookieFormat;

  /// No description provided for @pluginsCookieClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get pluginsCookieClearAll;

  /// No description provided for @pluginsCookieSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get pluginsCookieSave;

  /// No description provided for @pluginsCookieClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear all cookies?'**
  String get pluginsCookieClearTitle;

  /// No description provided for @pluginsCookieClearBody.
  ///
  /// In en, this message translates to:
  /// **'You may be signed out of {host}.'**
  String pluginsCookieClearBody(String host);

  /// No description provided for @pluginsCookieFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t change every cookie'**
  String get pluginsCookieFailed;

  /// No description provided for @pluginsCookieReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the cookies'**
  String get pluginsCookieReadFailed;

  /// No description provided for @pluginsWebForward.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get pluginsWebForward;

  /// No description provided for @pluginsWebShowBars.
  ///
  /// In en, this message translates to:
  /// **'Show the toolbar, {host}'**
  String pluginsWebShowBars(String host);

  /// No description provided for @pluginsWebShareFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open the share sheet'**
  String get pluginsWebShareFailed;

  /// No description provided for @pluginsWebMinimise.
  ///
  /// In en, this message translates to:
  /// **'Minimise'**
  String get pluginsWebMinimise;

  /// No description provided for @pluginsWebTapReload.
  ///
  /// In en, this message translates to:
  /// **'Tap to reload'**
  String get pluginsWebTapReload;

  /// No description provided for @pluginsWebClosePage.
  ///
  /// In en, this message translates to:
  /// **'Close the web page'**
  String get pluginsWebClosePage;

  /// Title of the block of fonts shipped with the app.
  ///
  /// In en, this message translates to:
  /// **'Built in'**
  String get fontsBuiltInTitle;

  /// Note about the whole Built in block, shown behind the info icon.
  ///
  /// In en, this message translates to:
  /// **'Chinese, Korean and Japanese characters and emoji always use the system font.'**
  String get fontsBuiltInHint;

  /// Soft suffix after the name of the default font.
  ///
  /// In en, this message translates to:
  /// **' · default'**
  String get fontsDefaultSuffix;

  /// Name of the font entry that follows the operating system font.
  ///
  /// In en, this message translates to:
  /// **'System font'**
  String get fontsSystemFont;

  /// Snack bar after the font was switched.
  ///
  /// In en, this message translates to:
  /// **'Font changed'**
  String get fontsChanged;

  /// Snack bar when a chosen font could not be loaded; the old font stays.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t use the font {name}.'**
  String fontsUseFailed(String name);

  /// Title of the block of fonts that can be downloaded.
  ///
  /// In en, this message translates to:
  /// **'Online fonts'**
  String get fontsCatalogTitle;

  /// Note about the whole online fonts block, shown behind the info icon.
  ///
  /// In en, this message translates to:
  /// **'Download once, then use without a connection.'**
  String get fontsCatalogHint;

  /// Label of the button that downloads a font.
  ///
  /// In en, this message translates to:
  /// **'Download {name}'**
  String fontsDownloadTooltip(String name);

  /// Label of the button that deletes a downloaded font.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}'**
  String fontsDeleteTooltip(String name);

  /// Snack bar after a font finished downloading; it is not applied.
  ///
  /// In en, this message translates to:
  /// **'Font downloaded'**
  String get fontsDownloaded;

  /// Snack bar after a downloaded font was deleted.
  ///
  /// In en, this message translates to:
  /// **'Font deleted (you can download it again)'**
  String get fontsDeleted;

  /// Snack bar when a font download failed; nothing was installed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t download the font {name}. Check your connection and try again.'**
  String fontsDownloadFailed(String name);

  /// Title of the block of fonts the user imported.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get fontsCustomTitle;

  /// Note about the whole custom fonts block, shown behind the info icon.
  ///
  /// In en, this message translates to:
  /// **'Fonts you import from a .ttf or .otf file.'**
  String get fontsCustomHint;

  /// Row that starts importing a font (mobile).
  ///
  /// In en, this message translates to:
  /// **'Import font'**
  String get fontsImportRow;

  /// Row that starts importing a font (desktop, opens a file dialog).
  ///
  /// In en, this message translates to:
  /// **'Import font…'**
  String get fontsImportRowDialog;

  /// Title of the dialog before the file picker.
  ///
  /// In en, this message translates to:
  /// **'Import font'**
  String get fontsImportTitle;

  /// Body of the import dialog.
  ///
  /// In en, this message translates to:
  /// **'Only import fonts you have the right to use. Hilody copies the .ttf / .otf file into the app\'s data folder.'**
  String get fontsImportBody;

  /// Button of the import dialog that opens the file picker.
  ///
  /// In en, this message translates to:
  /// **'Choose file…'**
  String get fontsImportPick;

  /// Snack bar after a font was imported; it is not applied.
  ///
  /// In en, this message translates to:
  /// **'Imported “{name}” · tap to use'**
  String fontsImported(String name);

  /// Snack bar when the picked font file is over the size limit.
  ///
  /// In en, this message translates to:
  /// **'The font file is too large (20 MB at most).'**
  String get fontsImportTooLarge;

  /// Snack bar when the picked file is not a usable font or cannot be read.
  ///
  /// In en, this message translates to:
  /// **'This file is not a .ttf or .otf font.'**
  String get fontsImportInvalid;

  /// Name of the file type in the system dialog that picks a font.
  ///
  /// In en, this message translates to:
  /// **'Fonts'**
  String get fontsImportFileTypes;

  /// Title of the confirmation before deleting an imported font.
  ///
  /// In en, this message translates to:
  /// **'Delete the font “{name}”?'**
  String fontsRemoveTitle(String name);

  /// Body of the delete confirmation.
  ///
  /// In en, this message translates to:
  /// **'The imported font file is deleted from Hilody. To use it again you have to import it again.'**
  String get fontsRemoveBody;

  /// Destructive button of the delete confirmation.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get fontsRemoveConfirm;

  /// Snack bar after an imported font was deleted.
  ///
  /// In en, this message translates to:
  /// **'Font deleted'**
  String get fontsRemoved;

  /// Snack bar when a font could not be removed from disk.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete the font {name}'**
  String fontsDeleteFailed(String name);

  /// Name of the play context when the AI assistant starts a queue.
  ///
  /// In en, this message translates to:
  /// **'AI assistant'**
  String get aiChatPlayContextLabel;

  /// Title of a conversation that has no name yet, and the menu row that starts one.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get aiChatNewTitle;

  /// Short label of an error card button that starts a new conversation.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get aiChatActionNewChat;

  /// Tooltip of the ⋮ button of the chat header.
  ///
  /// In en, this message translates to:
  /// **'Chat options'**
  String get aiChatMenuTooltip;

  /// Menu row that opens the list of past conversations.
  ///
  /// In en, this message translates to:
  /// **'Chat history'**
  String get aiChatMenuHistory;

  /// Menu row that renames the open conversation; also the tooltip of its title.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get aiChatMenuRename;

  /// Menu row that deletes the open conversation.
  ///
  /// In en, this message translates to:
  /// **'Delete this conversation'**
  String get aiChatMenuDelete;

  /// Menu row that opens the AI settings page.
  ///
  /// In en, this message translates to:
  /// **'AI settings'**
  String get aiChatMenuSettings;

  /// Label of the name field while renaming.
  ///
  /// In en, this message translates to:
  /// **'Conversation name'**
  String get aiChatRenameField;

  /// Tooltip of the button that saves the new name.
  ///
  /// In en, this message translates to:
  /// **'Save name'**
  String get aiChatRenameSave;

  /// Closes the minimised chat for good: its close button and the card's.
  ///
  /// In en, this message translates to:
  /// **'Close chat'**
  String get aiChatCloseMobile;

  /// Tooltip of the button that leaves the phone chat and keeps it in the round button.
  ///
  /// In en, this message translates to:
  /// **'Minimise'**
  String get aiChatMinimise;

  /// Tooltip of the button that closes the chat panel on desktop.
  ///
  /// In en, this message translates to:
  /// **'Close panel (Ctrl+J)'**
  String get aiChatClosePanel;

  /// Title of the confirm dialog before a conversation is deleted.
  ///
  /// In en, this message translates to:
  /// **'Delete this conversation?'**
  String get aiChatDeleteTitle;

  /// Body of the confirm dialog before a conversation is deleted.
  ///
  /// In en, this message translates to:
  /// **'Its messages and attached images are removed from this device. This cannot be undone.'**
  String get aiChatDeleteBody;

  /// Confirm button of the delete dialog.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get aiChatDeleteConfirm;

  /// Toast shown after a conversation was deleted.
  ///
  /// In en, this message translates to:
  /// **'Conversation deleted'**
  String get aiChatDeleted;

  /// Greeting of an empty conversation.
  ///
  /// In en, this message translates to:
  /// **'What do you want to ask about your music?'**
  String get aiChatEmptyTitle;

  /// Line under the greeting of an empty conversation.
  ///
  /// In en, this message translates to:
  /// **'The AI can read your library, the playing song, lyrics and the queue through the tools you turn on in Settings.'**
  String get aiChatEmptyBody;

  /// Heading shown when no AI chat plugin is installed.
  ///
  /// In en, this message translates to:
  /// **'Choose an AI service'**
  String get aiChatGuideTitle;

  /// Line under the heading shown when no AI chat plugin is installed.
  ///
  /// In en, this message translates to:
  /// **'Hilody has no AI server of its own. You use your own service; data goes straight to it.'**
  String get aiChatGuideBody;

  /// Title of the cloud option of the no-plugin guide.
  ///
  /// In en, this message translates to:
  /// **'Cloud service'**
  String get aiChatGuideCloudTitle;

  /// Description of the cloud option of the no-plugin guide.
  ///
  /// In en, this message translates to:
  /// **'Install an AI plugin, then enter your API key (kept in the plugin\'s settings).'**
  String get aiChatGuideCloudBody;

  /// Button that opens the plugin store on the AI chat plugins.
  ///
  /// In en, this message translates to:
  /// **'Open the AI plugin store'**
  String get aiChatGuideCloudAction;

  /// Short label of the button that opens the AI plugin store.
  ///
  /// In en, this message translates to:
  /// **'Open store'**
  String get aiChatGuideCloudActionShort;

  /// Consent line at the foot of the no-plugin guide.
  ///
  /// In en, this message translates to:
  /// **'Installing a plugin lets it choose where it sends data. The chat does not ask again.'**
  String get aiChatGuideFoot;

  /// Tooltip of the copy button under a message.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get aiChatCopy;

  /// Line under an answer that was stopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get aiChatStopped;

  /// Screen-reader status of the three dots shown while an answer streams.
  ///
  /// In en, this message translates to:
  /// **'Answering'**
  String get aiChatAnswering;

  /// Title of a tool card while the tool runs. {name} is the tool's name.
  ///
  /// In en, this message translates to:
  /// **'Running: {name}'**
  String aiChatToolRunning(String name);

  /// Heading of the arguments in an open tool card.
  ///
  /// In en, this message translates to:
  /// **'Parameters'**
  String get aiChatToolParams;

  /// Heading of the result in an open tool card.
  ///
  /// In en, this message translates to:
  /// **'Result'**
  String get aiChatToolResult;

  /// Divider written when the conversation moves to another plugin and model.
  ///
  /// In en, this message translates to:
  /// **'From here on: {plugin} · {model}'**
  String aiChatPluginSwitch(String plugin, String model);

  /// Divider written when the conversation moves to another plugin and no model is known.
  ///
  /// In en, this message translates to:
  /// **'From here on: {plugin}'**
  String aiChatPluginSwitchNoModel(String plugin);

  /// Tooltip of the round button that scrolls the chat to the newest message.
  ///
  /// In en, this message translates to:
  /// **'Jump to the end'**
  String get aiChatJumpToEnd;

  /// Notice shown in place of the messages when reading them failed.
  ///
  /// In en, this message translates to:
  /// **'Could not load this conversation.'**
  String get aiChatMessagesError;

  /// Action of the notice shown when the messages could not be read.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get aiChatMessagesRetry;

  /// Tooltip of the ⋮ button of a song row in an answer.
  ///
  /// In en, this message translates to:
  /// **'Song menu'**
  String get aiChatTrackMenu;

  /// Name of the play_tracks tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Play songs'**
  String get aiChatToolPlayTracks;

  /// Name of the queue_tracks tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Add to queue'**
  String get aiChatToolQueueTracks;

  /// Name of the remove_from_queue tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Remove from queue'**
  String get aiChatToolRemoveFromQueue;

  /// Name of the list_playlists tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'List playlists'**
  String get aiChatToolListPlaylists;

  /// Name of the get_playlist_tracks tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Playlist songs'**
  String get aiChatToolGetPlaylistTracks;

  /// Name of the get_lyrics tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get aiChatToolGetLyrics;

  /// Name of the get_listening_stats tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Listening stats'**
  String get aiChatToolGetListeningStats;

  /// Name of the create_playlist tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Create playlist'**
  String get aiChatToolCreatePlaylist;

  /// Name of the add_to_playlist tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get aiChatToolAddToPlaylist;

  /// Name of the remove_from_playlist tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Remove from playlist'**
  String get aiChatToolRemoveFromPlaylist;

  /// Name of the get_now_playing tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get aiChatToolGetNowPlaying;

  /// Name of the get_queue tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get aiChatToolGetQueue;

  /// Header of a tool card whose result is a list: rows shown out of the total.
  ///
  /// In en, this message translates to:
  /// **'{shown} / {total} songs'**
  String aiChatToolSummaryList(int shown, int total);

  /// Same, when more rows exist than were returned.
  ///
  /// In en, this message translates to:
  /// **'{shown} / {total} songs · the AI can look further'**
  String aiChatToolSummaryListMore(int shown, int total);

  /// Header of a tool card whose list result has no total.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 song} other{{n} songs}}'**
  String aiChatToolSummaryCount(int n);

  /// Header of a tool card whose list result is not songs (playlists, for one): rows shown out of the total.
  ///
  /// In en, this message translates to:
  /// **'{shown} / {total} items'**
  String aiChatToolSummaryItems(int shown, int total);

  /// Same, when more rows exist than were returned.
  ///
  /// In en, this message translates to:
  /// **'{shown} / {total} items · the AI can look further'**
  String aiChatToolSummaryItemsMore(int shown, int total);

  /// Header of a tool card whose list result is not songs and has no total.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 item} other{{n} items}}'**
  String aiChatToolSummaryItemsCount(int n);

  /// Header of the library overview tool card: counts of songs, albums and artists.
  ///
  /// In en, this message translates to:
  /// **'{songs, plural, =1{1 song} other{{songs} songs}} · {albums, plural, =1{1 album} other{{albums} albums}} · {artists, plural, =1{1 artist} other{{artists} artists}}'**
  String aiChatToolSummaryOverview(int songs, int albums, int artists);

  /// Header of a tool card whose result is a JSON object with no dedicated summary.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get aiChatToolSummaryDone;

  /// Name of the search_library tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Search the library'**
  String get aiChatToolSearchLibrary;

  /// Name of the get_library_overview tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Library overview'**
  String get aiChatToolGetLibraryOverview;

  /// Name of the get_track_info tool on a tool card.
  ///
  /// In en, this message translates to:
  /// **'Song info'**
  String get aiChatToolGetTrackInfo;

  /// Screen-reader label of the message field.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get aiChatComposerLabel;

  /// Placeholder of the message field.
  ///
  /// In en, this message translates to:
  /// **'Ask about your music… (@ song, / skill)'**
  String get aiChatComposerHint;

  /// Spoken name of the "@" list.
  ///
  /// In en, this message translates to:
  /// **'Choose context'**
  String get aiChatMentionListLabel;

  /// Title of the "@" list.
  ///
  /// In en, this message translates to:
  /// **'Context'**
  String get aiChatMentionListTitle;

  /// Title of the "@" list while it filters.
  ///
  /// In en, this message translates to:
  /// **'Context · “@{query}”'**
  String aiChatMentionListTitleQuery(String query);

  /// The "@" list with nothing to offer.
  ///
  /// In en, this message translates to:
  /// **'Play a song, open an album or select a few songs to bring them in here.'**
  String get aiChatMentionEmpty;

  /// Second line of a row of the "@" list.
  ///
  /// In en, this message translates to:
  /// **'Now playing · {title}'**
  String aiChatMentionNowPlaying(String title);

  /// Second line of the selected songs in the "@" list.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} song selected} other{{count} songs selected}}'**
  String aiChatMentionSelected(int count);

  /// Second line of the open page in the "@" list.
  ///
  /// In en, this message translates to:
  /// **'Open album'**
  String get aiChatMentionAlbum;

  /// Second line of the open page in the "@" list.
  ///
  /// In en, this message translates to:
  /// **'Open artist'**
  String get aiChatMentionArtist;

  /// Second line of the open page in the "@" list.
  ///
  /// In en, this message translates to:
  /// **'Open genre'**
  String get aiChatMentionGenre;

  /// Second line of the open page in the "@" list.
  ///
  /// In en, this message translates to:
  /// **'Open language'**
  String get aiChatMentionLanguage;

  /// Second line of the open page in the "@" list.
  ///
  /// In en, this message translates to:
  /// **'Open playlist'**
  String get aiChatMentionPlaylist;

  /// Placeholder of the message field while the chat's plugin is gone.
  ///
  /// In en, this message translates to:
  /// **'Choose a plugin to continue…'**
  String get aiChatComposerHintLocked;

  /// Tooltip and label of the send button.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get aiChatSend;

  /// Tooltip and label of the stop button while the model answers.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get aiChatStop;

  /// Tooltip of the stop button while a tool runs.
  ///
  /// In en, this message translates to:
  /// **'Stop (the running tool finishes, later ones do not run)'**
  String get aiChatStopTools;

  /// Tooltip of the plugin button when the chat's plugin was uninstalled.
  ///
  /// In en, this message translates to:
  /// **'Plugin removed · choose another'**
  String get aiChatPluginGone;

  /// Screen-reader label of the permission button.
  ///
  /// In en, this message translates to:
  /// **'Permission: {mode}'**
  String aiChatPermissionLabel(String mode);

  /// Name of the read-only permission.
  ///
  /// In en, this message translates to:
  /// **'Read only'**
  String get aiChatPermissionReadOnly;

  /// Name of the ask-first permission.
  ///
  /// In en, this message translates to:
  /// **'Ask first'**
  String get aiChatPermissionAsk;

  /// Name of the automatic permission.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get aiChatPermissionAuto;

  /// Description of the read-only permission.
  ///
  /// In en, this message translates to:
  /// **'Reads and suggests, never changes data'**
  String get aiChatPermissionReadOnlyHint;

  /// Description of the ask-first permission.
  ///
  /// In en, this message translates to:
  /// **'Asks before changing anything'**
  String get aiChatPermissionAskHint;

  /// Description of the automatic permission.
  ///
  /// In en, this message translates to:
  /// **'Makes changes without asking'**
  String get aiChatPermissionAutoHint;

  /// Text of the model button while no model is chosen.
  ///
  /// In en, this message translates to:
  /// **'Choose a model'**
  String get aiChatModelNeeded;

  /// Tag of a model the user added.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get aiChatModelCustom;

  /// Capability tag: the model reads images.
  ///
  /// In en, this message translates to:
  /// **'Images'**
  String get aiChatCapVision;

  /// Capability tag: the model can use tools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get aiChatCapTools;

  /// Spoken form of a capability the model lacks.
  ///
  /// In en, this message translates to:
  /// **'{cap}: unavailable'**
  String aiChatCapUnavailable(String cap);

  /// No description provided for @aiChatOptionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Options for this chat'**
  String get aiChatOptionsTitle;

  /// No description provided for @aiChatOptionsModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get aiChatOptionsModel;

  /// No description provided for @aiChatOptionsPickService.
  ///
  /// In en, this message translates to:
  /// **'Choose an AI service'**
  String get aiChatOptionsPickService;

  /// Title of the plugin picker in the composer.
  ///
  /// In en, this message translates to:
  /// **'AI service'**
  String get aiChatPluginPickerTitle;

  /// Title of the model picker in the composer. {plugin} is the plugin's name.
  ///
  /// In en, this message translates to:
  /// **'Model · {plugin}'**
  String aiChatModelPickerTitle(String plugin);

  /// Caption under the model picker title.
  ///
  /// In en, this message translates to:
  /// **'Applies from the next message.'**
  String get aiChatModelPickerCaption;

  /// Caption under the plugin picker.
  ///
  /// In en, this message translates to:
  /// **'Applies from the next message. History stays as it is.'**
  String get aiChatPluginPickerCaption;

  /// Footer button of the plugin picker; opens the plugin store.
  ///
  /// In en, this message translates to:
  /// **'Add an AI service…'**
  String get aiChatPluginPickerAdd;

  /// State line of a ready plugin that uses an API key.
  ///
  /// In en, this message translates to:
  /// **'API key set'**
  String get aiChatPluginHasKey;

  /// State line of a ready plugin without an API key.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get aiChatPluginReady;

  /// State line of a plugin with no API key.
  ///
  /// In en, this message translates to:
  /// **'Needs an API key'**
  String get aiChatPluginNeedsKey;

  /// State line of a plugin with no model.
  ///
  /// In en, this message translates to:
  /// **'No model chosen'**
  String get aiChatPluginNeedsModel;

  /// State line of a plugin with required settings empty.
  ///
  /// In en, this message translates to:
  /// **'Needs setup'**
  String get aiChatPluginNeedsConfig;

  /// Label of the × of a note above the message field.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get aiChatNoticeDismiss;

  /// Button of a note: opens the plugin's settings page.
  ///
  /// In en, this message translates to:
  /// **'Open plugin settings'**
  String get aiChatActionOpenPluginSettings;

  /// Button of a note: opens the model picker.
  ///
  /// In en, this message translates to:
  /// **'Choose a model'**
  String get aiChatActionPickModel;

  /// Button of a note: opens the plugin picker.
  ///
  /// In en, this message translates to:
  /// **'Choose a plugin'**
  String get aiChatActionPickPlugin;

  /// Button of a note: opens the lyrics search for the playing song.
  ///
  /// In en, this message translates to:
  /// **'Find lyrics for this song'**
  String get aiChatActionFindLyrics;

  /// Button of a note: sends the shortened values.
  ///
  /// In en, this message translates to:
  /// **'Send the short version'**
  String get aiChatActionSendShort;

  /// Note when the chat's plugin has no API key.
  ///
  /// In en, this message translates to:
  /// **'{plugin} needs an API key'**
  String aiChatNoticeNeedsKey(String plugin);

  /// Note when no model is chosen.
  ///
  /// In en, this message translates to:
  /// **'No model chosen'**
  String get aiChatNoticeNeedsModel;

  /// Note when required settings of the plugin are empty; {fields} are their names.
  ///
  /// In en, this message translates to:
  /// **'Fill in {fields}'**
  String aiChatNoticeNeedsConfig(String fields);

  /// Note when the chat's plugin was uninstalled.
  ///
  /// In en, this message translates to:
  /// **'This chat\'s plugin was removed'**
  String get aiChatNoticeRemoved;

  /// Note when the chat's plugin was removed and installed again.
  ///
  /// In en, this message translates to:
  /// **'This chat\'s plugin was installed again'**
  String get aiChatNoticeReinstalled;

  /// Note when a variable needs lyrics the song does not have.
  ///
  /// In en, this message translates to:
  /// **'The playing song has no lyrics'**
  String get aiChatNoticeMissingLyrics;

  /// Note when a variable needs a playing song and none plays.
  ///
  /// In en, this message translates to:
  /// **'Nothing is playing'**
  String get aiChatNoticeMissingPlaying;

  /// Note when the queue variable has no queue.
  ///
  /// In en, this message translates to:
  /// **'The queue is empty'**
  String get aiChatNoticeMissingQueue;

  /// Note when a variable's tool group is off.
  ///
  /// In en, this message translates to:
  /// **'“{group}” is off'**
  String aiChatNoticeGroupOff(String group);

  /// Note when the input blank of a prompt was left in the message.
  ///
  /// In en, this message translates to:
  /// **'Type something in {variable}'**
  String aiChatNoticeLeftoverInput(String variable);

  /// Note when an attached chip has no data now.
  ///
  /// In en, this message translates to:
  /// **'Could not get the data of {chip}'**
  String aiChatNoticeChipUnavailable(String chip);

  /// Note when a filled value is over the model's limit.
  ///
  /// In en, this message translates to:
  /// **'The content is too long to send'**
  String get aiChatNoticeOversize;

  /// Note when the queue is over the model's limit; {count} is the number of songs in it.
  ///
  /// In en, this message translates to:
  /// **'The queue is too long to send'**
  String get aiChatNoticeOversizeQueue;

  /// Button of a note: sends the queue shortened to {count} songs around the playing one.
  ///
  /// In en, this message translates to:
  /// **'Send only {count} songs'**
  String aiChatActionSendShortQueue(int count);

  /// Note when storing the message failed.
  ///
  /// In en, this message translates to:
  /// **'The message was not saved'**
  String get aiChatNoticeSendFailed;

  /// Context chip: the playing song.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get aiChatChipNowPlaying;

  /// Context chip: the playing song, with its title.
  ///
  /// In en, this message translates to:
  /// **'Now playing: {title}'**
  String aiChatChipNowPlayingNamed(String title);

  /// Context chip of a song without a name.
  ///
  /// In en, this message translates to:
  /// **'Song'**
  String get aiChatChipSong;

  /// Context chip: several songs.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} song} other{{count} songs}}'**
  String aiChatChipSongs(int count);

  /// Context chip: an album.
  ///
  /// In en, this message translates to:
  /// **'Album: {label}'**
  String aiChatChipAlbum(String label);

  /// Context chip: an artist.
  ///
  /// In en, this message translates to:
  /// **'Artist: {label}'**
  String aiChatChipArtist(String label);

  /// Context chip: a genre.
  ///
  /// In en, this message translates to:
  /// **'Genre: {label}'**
  String aiChatChipGenre(String label);

  /// Context chip: a language.
  ///
  /// In en, this message translates to:
  /// **'Language: {label}'**
  String aiChatChipLanguage(String label);

  /// Context chip: a playlist.
  ///
  /// In en, this message translates to:
  /// **'Playlist: {label}'**
  String aiChatChipPlaylist(String label);

  /// Name of the now-playing tool group in a note.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get aiChatGroupNowPlaying;

  /// Name of the song-info tool group in a note.
  ///
  /// In en, this message translates to:
  /// **'Song info'**
  String get aiChatGroupTrackInfo;

  /// Name of the playlists tool group in a note.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get aiChatGroupPlaylists;

  /// Name of the lyrics tool group in a note.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get aiChatGroupLyrics;

  /// Name of the queue tool group in a note.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get aiChatGroupQueue;

  /// Screen-reader label of the variable list.
  ///
  /// In en, this message translates to:
  /// **'Insert a variable'**
  String get aiChatVarListLabel;

  /// Heading of the variable list shown after typing {{.
  ///
  /// In en, this message translates to:
  /// **'Insert a variable · the app fills it when you send'**
  String get aiChatVarListTitle;

  /// Screen-reader label of the group of prompt chips.
  ///
  /// In en, this message translates to:
  /// **'Saved prompts'**
  String get aiChatPromptsLabel;

  /// Reason under a prompt chip that needs a playing song.
  ///
  /// In en, this message translates to:
  /// **'Nothing is playing'**
  String get aiChatPromptNoPlaying;

  /// Reason under a prompt chip that needs the queue.
  ///
  /// In en, this message translates to:
  /// **'The queue is empty'**
  String get aiChatPromptEmptyQueue;

  /// Button of a confirmation card.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get aiChatCardAllow;

  /// Button of a confirmation card.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get aiChatCardDeny;

  /// Button of a done card: opens the playlist.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get aiChatCardView;

  /// Button of a done card.
  ///
  /// In en, this message translates to:
  /// **'Open queue'**
  String get aiChatCardOpenQueue;

  /// Button of a done card whose call replaced the queue.
  ///
  /// In en, this message translates to:
  /// **'Play the old queue again'**
  String get aiChatCardReplayQueue;

  /// Short label of the button that plays the replaced queue again.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get aiChatCardReplayQueueShort;

  /// Locked retry button, under a minute left.
  ///
  /// In en, this message translates to:
  /// **'Try again in {seconds, plural, =1{1 second} other{{seconds} seconds}}'**
  String aiChatCardRetryIn(int seconds);

  /// Locked retry button, whole minutes left.
  ///
  /// In en, this message translates to:
  /// **'Try again in {minutes, plural, =1{1 minute} other{{minutes} minutes}}'**
  String aiChatCardRetryInMinutes(int minutes);

  /// Locked retry button, minutes and seconds left.
  ///
  /// In en, this message translates to:
  /// **'Try again in {minutes} min {seconds} s'**
  String aiChatCardRetryInMinutesSeconds(int minutes, int seconds);

  /// Locked retry button, an hour or more left; {time} is the clock time.
  ///
  /// In en, this message translates to:
  /// **'Try again at {time}'**
  String aiChatCardRetryAt(String time);

  /// Said once to screen readers when the retry countdown ends.
  ///
  /// In en, this message translates to:
  /// **'You can try again now'**
  String get aiChatCardCanRetry;

  /// Fold row of the songs a done card added.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} added'**
  String aiChatCardAddedFold(int count);

  /// Fold row of the songs a done card removed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} removed'**
  String aiChatCardRemovedFold(int count);

  /// Fold row of the queue a play call replaced.
  ///
  /// In en, this message translates to:
  /// **'Old queue · {count, plural, =1{1 song} other{{count} songs}}'**
  String aiChatCardOldQueueFold(int count);

  /// Button that shows the rest of a short song list.
  ///
  /// In en, this message translates to:
  /// **'+{count, plural, =1{1 song} other{{count} songs}}'**
  String aiChatCardMoreTracks(int count);

  /// Accessible name of a song list in a card.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String aiChatCardTrackList(int count);

  /// Second line of a song row whose song is gone.
  ///
  /// In en, this message translates to:
  /// **'No longer in the library'**
  String get aiChatCardTrackGone;

  /// What a create_playlist call does.
  ///
  /// In en, this message translates to:
  /// **'create playlist “{name}” · {count, plural, =1{1 song} other{{count} songs}}'**
  String aiChatActCreatePlaylist(String name, int count);

  /// What an add_to_playlist call does, playlist name unknown.
  ///
  /// In en, this message translates to:
  /// **'add {count, plural, =1{1 song} other{{count} songs}} to a playlist'**
  String aiChatActAddToPlaylist(int count);

  /// What an add_to_playlist call does.
  ///
  /// In en, this message translates to:
  /// **'add {count, plural, =1{1 song} other{{count} songs}} to playlist “{name}”'**
  String aiChatActAddToPlaylistNamed(String name, int count);

  /// What a remove_from_playlist call does, playlist name unknown.
  ///
  /// In en, this message translates to:
  /// **'remove {count, plural, =1{1 song} other{{count} songs}} from a playlist'**
  String aiChatActRemoveFromPlaylist(int count);

  /// What a remove_from_playlist call does.
  ///
  /// In en, this message translates to:
  /// **'remove {count, plural, =1{1 song} other{{count} songs}} from playlist “{name}”'**
  String aiChatActRemoveFromPlaylistNamed(String name, int count);

  /// What a play_tracks call does.
  ///
  /// In en, this message translates to:
  /// **'play {count, plural, =1{1 song} other{{count} songs}}'**
  String aiChatActPlay(int count);

  /// What a queue_tracks call does.
  ///
  /// In en, this message translates to:
  /// **'add {count, plural, =1{1 song} other{{count} songs}} to the queue'**
  String aiChatActQueue(int count);

  /// What a remove_from_queue call does.
  ///
  /// In en, this message translates to:
  /// **'remove {count, plural, =1{1 song} other{{count} songs}} from the queue'**
  String aiChatActRemoveFromQueue(int count);

  /// Tool group shown in a done card.
  ///
  /// In en, this message translates to:
  /// **'Playback control'**
  String get aiChatGroupPlay;

  /// Tool group shown in a done card.
  ///
  /// In en, this message translates to:
  /// **'Queue edits'**
  String get aiChatGroupQueueEdit;

  /// Tool group shown in a done card.
  ///
  /// In en, this message translates to:
  /// **'Playlist creation'**
  String get aiChatGroupPlaylistCreate;

  /// Tool group shown in a done card.
  ///
  /// In en, this message translates to:
  /// **'Playlist edits'**
  String get aiChatGroupPlaylistEdit;

  /// Second line of a confirmation card.
  ///
  /// In en, this message translates to:
  /// **'{tool} · needs your OK'**
  String aiChatCardNeedsAllow(String tool);

  /// Start of the second line of a done card after a confirmation.
  ///
  /// In en, this message translates to:
  /// **'You allowed it'**
  String get aiChatCardAllowedByUser;

  /// Start of the second line of a done card made in Auto mode.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get aiChatCardAutomatic;

  /// Title of a done card.
  ///
  /// In en, this message translates to:
  /// **'Done: {action}'**
  String aiChatCardDoneTitle(String action);

  /// Part of a done card's second line after play_tracks.
  ///
  /// In en, this message translates to:
  /// **'the old queue was replaced'**
  String get aiChatCardOldQueueReplaced;

  /// Part of a done card's second line after a removal.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} already gone from the queue'**
  String aiChatCardGoneFromQueue(int count);

  /// Part of a done card's second line after a removal.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} already gone from the playlist'**
  String aiChatCardGoneFromPlaylist(int count);

  /// Part of a done card's second line when ids were not songs.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}} not in the library'**
  String aiChatCardNotInLibrary(int count);

  /// Title of a card the user declined.
  ///
  /// In en, this message translates to:
  /// **'Declined'**
  String get aiChatCardDenied;

  /// Title of a card left open when the user wrote again.
  ///
  /// In en, this message translates to:
  /// **'Declined (you sent another message)'**
  String get aiChatCardDeniedByNewMessage;

  /// Title of a card Hilody refused to run after the user allowed it.
  ///
  /// In en, this message translates to:
  /// **'Declined: no longer allowed'**
  String get aiChatCardDeniedNotAllowed;

  /// Title of a confirmation card that waited too long.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get aiChatCardExpired;

  /// Title of a call that did not run after Stop.
  ///
  /// In en, this message translates to:
  /// **'Not run: you stopped it'**
  String get aiChatCardSkippedStopped;

  /// Title of a call that did not run.
  ///
  /// In en, this message translates to:
  /// **'Not run'**
  String get aiChatCardSkipped;

  /// Second line of a card whose call did not run.
  ///
  /// In en, this message translates to:
  /// **'{action} · nothing changed'**
  String aiChatCardNothingChanged(String action);

  /// Reason line of an expired card.
  ///
  /// In en, this message translates to:
  /// **'The card waited over 24 hours. Ask the AI again if you still want it.'**
  String get aiChatCardExpiredWhy;

  /// Reason line of a card refused after the user allowed it.
  ///
  /// In en, this message translates to:
  /// **'You switched this chat to Read-only before this ran.'**
  String get aiChatCardWhyReadOnly;

  /// Reason line of a card refused after the user allowed it.
  ///
  /// In en, this message translates to:
  /// **'You turned this tool group off before this ran.'**
  String get aiChatCardWhyGroupOff;

  /// Reason line of a card refused after the user allowed it.
  ///
  /// In en, this message translates to:
  /// **'This chat\'s plugin changed before this ran.'**
  String get aiChatCardWhyPluginChanged;

  /// Reason line of a card refused after the user allowed it.
  ///
  /// In en, this message translates to:
  /// **'This chat\'s model changed before this ran.'**
  String get aiChatCardWhyModelChanged;

  /// Reason line of a card refused after the user allowed it.
  ///
  /// In en, this message translates to:
  /// **'This changed after you allowed it, so Hilody did not run it.'**
  String get aiChatCardWhyChangedAfterAllow;

  /// No description provided for @aiChatCardWhyNotAsked.
  ///
  /// In en, this message translates to:
  /// **'Your message did not ask for this tool.'**
  String get aiChatCardWhyNotAsked;

  /// Reason line of a card refused after the user allowed it.
  ///
  /// In en, this message translates to:
  /// **'This is no longer allowed to run.'**
  String get aiChatCardWhyNotAllowed;

  /// Reason line of a call skipped because the chat grew too large.
  ///
  /// In en, this message translates to:
  /// **'This chat grew too long to send.'**
  String get aiChatCardWhyTooLarge;

  /// Reason line of a call skipped because of the item limit.
  ///
  /// In en, this message translates to:
  /// **'The AI reached its change limit for this message.'**
  String get aiChatCardWhyLimit;

  /// Reason line of a call skipped after an earlier action in the same turn was interrupted.
  ///
  /// In en, this message translates to:
  /// **'An earlier action in this turn was interrupted.'**
  String get aiChatCardWhyInterrupted;

  /// Reason line of an allowed call skipped because Hilody closed before it started.
  ///
  /// In en, this message translates to:
  /// **'This turn was interrupted when Hilody closed.'**
  String get aiChatCardWhyClosed;

  /// Title of a card whose write was cut off.
  ///
  /// In en, this message translates to:
  /// **'Result unknown: {action}'**
  String aiChatCardUnknownTitle(String action);

  /// First sentence of the unknown-result card.
  ///
  /// In en, this message translates to:
  /// **'Hilody was closed while this was running, so it is not known whether it finished.'**
  String get aiChatCardUnknownClosed;

  /// First sentence of the unknown-result card.
  ///
  /// In en, this message translates to:
  /// **'This took too long, so it is not known whether it finished.'**
  String get aiChatCardUnknownTimedOut;

  /// First sentence of the unknown-result card when interrupted while Hilody stayed open.
  ///
  /// In en, this message translates to:
  /// **'This action was interrupted, so it is not known whether it finished.'**
  String get aiChatCardUnknownInterrupted;

  /// Last sentence of the unknown-result card for a queue change.
  ///
  /// In en, this message translates to:
  /// **'Check the queue before asking the AI to do it again.'**
  String get aiChatCardLookQueue;

  /// Last sentence of the unknown-result card for a playlist change.
  ///
  /// In en, this message translates to:
  /// **'Check the playlist before asking the AI to do it again.'**
  String get aiChatCardLookPlaylist;

  /// Title of the item-cap card.
  ///
  /// In en, this message translates to:
  /// **'The AI reached its change limit for this message'**
  String get aiChatCardLimitTitle;

  /// Body of the item-cap card.
  ///
  /// In en, this message translates to:
  /// **'One message may remove at most {removed, plural, =1{1 song} other{{removed} songs}} and add at most {added, plural, =1{1 song} other{{added} songs}}. Send a new message to continue.'**
  String aiChatCardLimitBody(int removed, int added);

  /// Body of the item-cap card naming the call that did not run.
  ///
  /// In en, this message translates to:
  /// **'One message may remove at most {removed, plural, =1{1 song} other{{removed} songs}} and add at most {added, plural, =1{1 song} other{{added} songs}}. “{action}” did not run. Send a new message to continue.'**
  String aiChatCardLimitBodyAction(int removed, int added, String action);

  /// Name used when the chat's plugin is not installed any more.
  ///
  /// In en, this message translates to:
  /// **'Plugin'**
  String get aiChatErrPluginFallback;

  /// Title of the network error card. It names no host.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the server'**
  String get aiChatErrNetworkTitle;

  /// No description provided for @aiChatErrNetworkBody.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again. Your message is still here.'**
  String get aiChatErrNetworkBody;

  /// Title of the rate-limit card.
  ///
  /// In en, this message translates to:
  /// **'{plugin} is limiting requests'**
  String aiChatErrRateTitle(String plugin);

  /// No description provided for @aiChatErrRateBody.
  ///
  /// In en, this message translates to:
  /// **'The plugin reported error 429 (too many requests). When the countdown ends, tap Try again; Hilody never resends on its own.'**
  String get aiChatErrRateBody;

  /// No description provided for @aiChatErrRateBodyNoClock.
  ///
  /// In en, this message translates to:
  /// **'The plugin reported error 429 (too many requests). Wait a moment, then tap Try again; Hilody never resends on its own.'**
  String get aiChatErrRateBodyNoClock;

  /// No description provided for @aiChatErrBusyTitle.
  ///
  /// In en, this message translates to:
  /// **'The previous turn has not stopped yet'**
  String get aiChatErrBusyTitle;

  /// No description provided for @aiChatErrBusyBody.
  ///
  /// In en, this message translates to:
  /// **'Hilody is still finishing the previous answer. Try again in a moment.'**
  String get aiChatErrBusyBody;

  /// No description provided for @aiChatErrBusyStuckTitle.
  ///
  /// In en, this message translates to:
  /// **'The previous turn still has not stopped'**
  String get aiChatErrBusyStuckTitle;

  /// No description provided for @aiChatErrBusyStuckBody.
  ///
  /// In en, this message translates to:
  /// **'Tried 3 times and the previous turn has not ended. Restart Hilody and try again.'**
  String get aiChatErrBusyStuckBody;

  /// No description provided for @aiChatErrKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'{plugin} did not accept the API key'**
  String aiChatErrKeyTitle(String plugin);

  /// No description provided for @aiChatErrKeyBody.
  ///
  /// In en, this message translates to:
  /// **'The API key is wrong or was revoked. Fix it in the plugin\'s settings, then try again.'**
  String get aiChatErrKeyBody;

  /// No description provided for @aiChatErrQuotaTitle.
  ///
  /// In en, this message translates to:
  /// **'The {plugin} account is out of quota'**
  String aiChatErrQuotaTitle(String plugin);

  /// No description provided for @aiChatErrQuotaBody.
  ///
  /// In en, this message translates to:
  /// **'Top up or change your plan on the provider\'s site, then try again.'**
  String get aiChatErrQuotaBody;

  /// No description provided for @aiChatErrConfigTitle.
  ///
  /// In en, this message translates to:
  /// **'The settings of {plugin} are incomplete'**
  String aiChatErrConfigTitle(String plugin);

  /// No description provided for @aiChatErrConfigBody.
  ///
  /// In en, this message translates to:
  /// **'The plugin says a setting is missing. Open its settings, fill it in and try again.'**
  String get aiChatErrConfigBody;

  /// No description provided for @aiChatErrModelGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Model no longer available: {model}'**
  String aiChatErrModelGoneTitle(String model);

  /// No description provided for @aiChatErrModelGoneTitleNoModel.
  ///
  /// In en, this message translates to:
  /// **'Model no longer available'**
  String get aiChatErrModelGoneTitleNoModel;

  /// No description provided for @aiChatErrModelGoneBody.
  ///
  /// In en, this message translates to:
  /// **'{plugin} no longer has this model. Pick another model, then try again.'**
  String aiChatErrModelGoneBody(String plugin);

  /// No description provided for @aiChatErrContextTitle.
  ///
  /// In en, this message translates to:
  /// **'This conversation is too long for this model'**
  String get aiChatErrContextTitle;

  /// No description provided for @aiChatErrContextBody.
  ///
  /// In en, this message translates to:
  /// **'{model} cannot take more. Start a new conversation to go on; this one stays readable.'**
  String aiChatErrContextBody(String model);

  /// No description provided for @aiChatErrTooLargeTitle.
  ///
  /// In en, this message translates to:
  /// **'This conversation is too long to send'**
  String get aiChatErrTooLargeTitle;

  /// No description provided for @aiChatErrTooLargeBody.
  ///
  /// In en, this message translates to:
  /// **'Hilody shortened the older turns and it is still over the send limit. Start a new conversation, or send a shorter message.'**
  String get aiChatErrTooLargeBody;

  /// No description provided for @aiChatErrBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'The model will not answer this request'**
  String get aiChatErrBlockedTitle;

  /// No description provided for @aiChatErrBlockedBody.
  ///
  /// In en, this message translates to:
  /// **'{model} refused (the provider\'s reason). Rephrase it, or change the model in the input box.'**
  String aiChatErrBlockedBody(String model);

  /// No description provided for @aiChatErrEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'The model gave no answer'**
  String get aiChatErrEmptyTitle;

  /// No description provided for @aiChatErrEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'{model} returned an empty answer. Try again, or change the model in the input box.'**
  String aiChatErrEmptyBody(String model);

  /// No description provided for @aiChatErrGenericTitle.
  ///
  /// In en, this message translates to:
  /// **'{plugin} ran into an error'**
  String aiChatErrGenericTitle(String plugin);

  /// No description provided for @aiChatErrGenericBody.
  ///
  /// In en, this message translates to:
  /// **'The service reported an error (code: {code}). Try again in a few minutes.'**
  String aiChatErrGenericBody(String code);

  /// No description provided for @aiChatErrHostTitle.
  ///
  /// In en, this message translates to:
  /// **'The plugin is not allowed to call this address'**
  String get aiChatErrHostTitle;

  /// No description provided for @aiChatErrHostBody.
  ///
  /// In en, this message translates to:
  /// **'A public address must use https. http works only for a device on your home network.'**
  String get aiChatErrHostBody;

  /// No description provided for @aiChatErrUpdatedTitle.
  ///
  /// In en, this message translates to:
  /// **'The plugin was just updated'**
  String get aiChatErrUpdatedTitle;

  /// No description provided for @aiChatErrUpdatedBody.
  ///
  /// In en, this message translates to:
  /// **'{plugin} was updated during the answer, so this turn stopped. What was received stays above.'**
  String aiChatErrUpdatedBody(String plugin);

  /// No description provided for @aiChatErrRemovedTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugin removed'**
  String get aiChatErrRemovedTitle;

  /// No description provided for @aiChatErrRemovedBody.
  ///
  /// In en, this message translates to:
  /// **'{plugin} was removed during the answer. Pick another plugin to go on.'**
  String aiChatErrRemovedBody(String plugin);

  /// No description provided for @aiChatErrBrokenTitle.
  ///
  /// In en, this message translates to:
  /// **'The plugin is broken and needs reinstalling'**
  String get aiChatErrBrokenTitle;

  /// No description provided for @aiChatErrBrokenBody.
  ///
  /// In en, this message translates to:
  /// **'The package of {plugin} cannot be read. Open the plugin page to reinstall it.'**
  String aiChatErrBrokenBody(String plugin);

  /// No description provided for @aiChatErrTimeoutTitle.
  ///
  /// In en, this message translates to:
  /// **'Timed out'**
  String get aiChatErrTimeoutTitle;

  /// No description provided for @aiChatErrTimeoutBody.
  ///
  /// In en, this message translates to:
  /// **'{plugin} sent nothing more, so this turn stopped. What was received stays above.'**
  String aiChatErrTimeoutBody(String plugin);

  /// No description provided for @aiChatErrCrashTitle.
  ///
  /// In en, this message translates to:
  /// **'The plugin ran into an error'**
  String get aiChatErrCrashTitle;

  /// No description provided for @aiChatErrCrashBody.
  ///
  /// In en, this message translates to:
  /// **'{plugin} stopped midway because of an error inside the plugin. Try again; if it repeats, check the plugin\'s log.'**
  String aiChatErrCrashBody(String plugin);

  /// No description provided for @aiChatErrCutOffTitle.
  ///
  /// In en, this message translates to:
  /// **'The answer was cut off when Hilody closed'**
  String get aiChatErrCutOffTitle;

  /// No description provided for @aiChatErrCutOffBody.
  ///
  /// In en, this message translates to:
  /// **'What was received stays above. Hilody does not resend when it opens; tap Try again to let the AI go on.'**
  String get aiChatErrCutOffBody;

  /// No description provided for @aiChatErrCutOffBodyEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing of the answer had arrived when Hilody closed. Hilody does not resend when it opens; tap Try again to let the AI answer.'**
  String get aiChatErrCutOffBodyEmpty;

  /// No description provided for @aiChatErrCutOffBodyActions.
  ///
  /// In en, this message translates to:
  /// **'The remaining actions did not run. Hilody does not resend when it opens; tap Try again to let the AI go on.'**
  String get aiChatErrCutOffBodyActions;

  /// No description provided for @aiChatErrSaveFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Hilody could not save the result of the last action'**
  String get aiChatErrSaveFailedTitle;

  /// No description provided for @aiChatErrSaveFailedBody.
  ///
  /// In en, this message translates to:
  /// **'The remaining actions did not run. Tap Try again to let the AI go on.'**
  String get aiChatErrSaveFailedBody;

  /// No description provided for @aiChatErrStopSaveFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Hilody could not save the Stop'**
  String get aiChatErrStopSaveFailedTitle;

  /// No description provided for @aiChatErrStopSaveFailedBody.
  ///
  /// In en, this message translates to:
  /// **'The remaining actions did not run. Tap Try again to save it again.'**
  String get aiChatErrStopSaveFailedBody;

  /// Button of the broken-plugin error card.
  ///
  /// In en, this message translates to:
  /// **'Open plugin'**
  String get aiChatActionOpenPlugin;

  /// Button of the model-not-found error card: opens the model picker.
  ///
  /// In en, this message translates to:
  /// **'Change model'**
  String get aiChatActionChangeModel;

  /// Title of the history page.
  ///
  /// In en, this message translates to:
  /// **'Chat history'**
  String get aiChatHistoryTitle;

  /// Tooltip of the back button of the history page in the desktop panel.
  ///
  /// In en, this message translates to:
  /// **'Back to the open conversation'**
  String get aiChatHistoryBackPanel;

  /// Tooltip of the back button of the history page on the phone.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get aiChatHistoryBackPage;

  /// Hint and label of the search field of the history page.
  ///
  /// In en, this message translates to:
  /// **'Search conversations'**
  String get aiChatHistorySearch;

  /// Group heading of the history list.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get aiChatHistoryToday;

  /// Group heading of the history list.
  ///
  /// In en, this message translates to:
  /// **'Past 7 days'**
  String get aiChatHistoryWeek;

  /// Group heading of the history list.
  ///
  /// In en, this message translates to:
  /// **'Older'**
  String get aiChatHistoryOlder;

  /// Shown in the error colour on a history row whose plugin is no longer installed.
  ///
  /// In en, this message translates to:
  /// **'plugin removed'**
  String get aiChatHistoryPluginRemoved;

  /// Shown when the history search finds nothing.
  ///
  /// In en, this message translates to:
  /// **'No conversation matches “{query}”.'**
  String aiChatHistoryNoMatch(String query);

  /// Tooltip of the ⋮ button of a history row.
  ///
  /// In en, this message translates to:
  /// **'Options for {title}'**
  String aiChatHistoryRowOptions(String title);

  /// No description provided for @aiChatToolListSources.
  ///
  /// In en, this message translates to:
  /// **'Online music sources'**
  String get aiChatToolListSources;

  /// No description provided for @aiChatToolSearchSource.
  ///
  /// In en, this message translates to:
  /// **'Search online sources'**
  String get aiChatToolSearchSource;

  /// No description provided for @aiChatToolSearchSourceOn.
  ///
  /// In en, this message translates to:
  /// **'Search on {source}'**
  String aiChatToolSearchSourceOn(String source);

  /// No description provided for @aiChatToolSearchSourceRunning.
  ///
  /// In en, this message translates to:
  /// **'Searching online sources…'**
  String get aiChatToolSearchSourceRunning;

  /// No description provided for @aiChatToolSearchSourceRunningOn.
  ///
  /// In en, this message translates to:
  /// **'Searching {source}…'**
  String aiChatToolSearchSourceRunningOn(String source);

  /// No description provided for @aiChatToolBrowseSource.
  ///
  /// In en, this message translates to:
  /// **'Browse online source'**
  String get aiChatToolBrowseSource;

  /// No description provided for @aiChatToolBrowseSourceOn.
  ///
  /// In en, this message translates to:
  /// **'Browse {source}'**
  String aiChatToolBrowseSourceOn(String source);

  /// No description provided for @aiChatToolBrowseAlbum.
  ///
  /// In en, this message translates to:
  /// **'Online album'**
  String get aiChatToolBrowseAlbum;

  /// No description provided for @aiChatToolBrowseAlbumOn.
  ///
  /// In en, this message translates to:
  /// **'Album on {source}'**
  String aiChatToolBrowseAlbumOn(String source);

  /// No description provided for @aiChatToolBrowseArtist.
  ///
  /// In en, this message translates to:
  /// **'Online artist'**
  String get aiChatToolBrowseArtist;

  /// No description provided for @aiChatToolBrowseArtistOn.
  ///
  /// In en, this message translates to:
  /// **'Artist on {source}'**
  String aiChatToolBrowseArtistOn(String source);

  /// No description provided for @aiChatToolBrowsePlaylist.
  ///
  /// In en, this message translates to:
  /// **'Online playlist'**
  String get aiChatToolBrowsePlaylist;

  /// No description provided for @aiChatToolBrowsePlaylistOn.
  ///
  /// In en, this message translates to:
  /// **'Playlist on {source}'**
  String aiChatToolBrowsePlaylistOn(String source);

  /// No description provided for @aiChatToolBrowseHome.
  ///
  /// In en, this message translates to:
  /// **'Online source home'**
  String get aiChatToolBrowseHome;

  /// No description provided for @aiChatToolBrowseHomeOn.
  ///
  /// In en, this message translates to:
  /// **'Home on {source}'**
  String aiChatToolBrowseHomeOn(String source);

  /// No description provided for @aiChatToolBrowseGenres.
  ///
  /// In en, this message translates to:
  /// **'Online genres'**
  String get aiChatToolBrowseGenres;

  /// No description provided for @aiChatToolBrowseGenresOn.
  ///
  /// In en, this message translates to:
  /// **'Genres on {source}'**
  String aiChatToolBrowseGenresOn(String source);

  /// No description provided for @aiChatToolBrowseGenre.
  ///
  /// In en, this message translates to:
  /// **'{genre} genre'**
  String aiChatToolBrowseGenre(String genre);

  /// No description provided for @aiChatToolBrowseGenreOn.
  ///
  /// In en, this message translates to:
  /// **'Genre {genre} on {source}'**
  String aiChatToolBrowseGenreOn(String genre, String source);

  /// No description provided for @aiChatToolBrowseTab.
  ///
  /// In en, this message translates to:
  /// **'Online source section'**
  String get aiChatToolBrowseTab;

  /// No description provided for @aiChatToolBrowseTabOn.
  ///
  /// In en, this message translates to:
  /// **'Section on {source}'**
  String aiChatToolBrowseTabOn(String source);

  /// No description provided for @aiChatToolBrowseRelated.
  ///
  /// In en, this message translates to:
  /// **'Online related songs'**
  String get aiChatToolBrowseRelated;

  /// No description provided for @aiChatToolBrowseRelatedOn.
  ///
  /// In en, this message translates to:
  /// **'Related songs on {source}'**
  String aiChatToolBrowseRelatedOn(String source);

  /// No description provided for @aiChatSourceSummarySources.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 source} other{{n} sources}}'**
  String aiChatSourceSummarySources(int n);

  /// No description provided for @aiChatSourceSummarySourcesCurrent.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 source} other{{n} sources}} · using {source}'**
  String aiChatSourceSummarySourcesCurrent(int n, String source);

  /// No description provided for @aiChatSourceSummaryAlbums.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 album} other{{n} albums}}'**
  String aiChatSourceSummaryAlbums(int n);

  /// No description provided for @aiChatSourceSummaryArtists.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 artist} other{{n} artists}}'**
  String aiChatSourceSummaryArtists(int n);

  /// No description provided for @aiChatSourceSummaryPlaylists.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 playlist} other{{n} playlists}}'**
  String aiChatSourceSummaryPlaylists(int n);

  /// No description provided for @aiChatSourceSummaryGenres.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 genre} other{{n} genres}}'**
  String aiChatSourceSummaryGenres(int n);

  /// No description provided for @aiChatSourceSummarySections.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 section} other{{n} sections}}'**
  String aiChatSourceSummarySections(int n);

  /// No description provided for @aiChatSourceSummaryNextPage.
  ///
  /// In en, this message translates to:
  /// **'next page'**
  String get aiChatSourceSummaryNextPage;

  /// No description provided for @aiChatSourceNoResults.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get aiChatSourceNoResults;

  /// No description provided for @aiChatSourceNoSources.
  ///
  /// In en, this message translates to:
  /// **'No sources installed'**
  String get aiChatSourceNoSources;

  /// No description provided for @aiChatSourceStateInUse.
  ///
  /// In en, this message translates to:
  /// **'in use'**
  String get aiChatSourceStateInUse;

  /// No description provided for @aiChatSourceStateReady.
  ///
  /// In en, this message translates to:
  /// **'ready'**
  String get aiChatSourceStateReady;

  /// No description provided for @aiChatSourceStateLocked.
  ///
  /// In en, this message translates to:
  /// **'locked'**
  String get aiChatSourceStateLocked;

  /// No description provided for @aiChatSourceStatePaused.
  ///
  /// In en, this message translates to:
  /// **'paused'**
  String get aiChatSourceStatePaused;

  /// No description provided for @aiChatSourceStateNeedsSetup.
  ///
  /// In en, this message translates to:
  /// **'needs setup'**
  String get aiChatSourceStateNeedsSetup;

  /// No description provided for @aiChatSourceStateBroken.
  ///
  /// In en, this message translates to:
  /// **'broken'**
  String get aiChatSourceStateBroken;

  /// No description provided for @aiChatSourceHeadingSongs.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get aiChatSourceHeadingSongs;

  /// No description provided for @aiChatSourceHeadingAlbums.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get aiChatSourceHeadingAlbums;

  /// No description provided for @aiChatSourceHeadingArtistAlbums.
  ///
  /// In en, this message translates to:
  /// **'Albums by this artist'**
  String get aiChatSourceHeadingArtistAlbums;

  /// No description provided for @aiChatSourceHeadingPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get aiChatSourceHeadingPlaylists;

  /// No description provided for @aiChatSourceHeadingArtists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get aiChatSourceHeadingArtists;

  /// No description provided for @aiChatSourceHeadingCollections.
  ///
  /// In en, this message translates to:
  /// **'Albums, artists, playlists'**
  String get aiChatSourceHeadingCollections;

  /// No description provided for @aiChatSourceHeadingGenres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get aiChatSourceHeadingGenres;

  /// No description provided for @aiChatSourceHeadingSections.
  ///
  /// In en, this message translates to:
  /// **'Sections'**
  String get aiChatSourceHeadingSections;

  /// No description provided for @aiChatSourceKindAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get aiChatSourceKindAlbum;

  /// No description provided for @aiChatSourceKindArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get aiChatSourceKindArtist;

  /// No description provided for @aiChatSourceKindPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get aiChatSourceKindPlaylist;

  /// No description provided for @aiChatSourceFallbackName.
  ///
  /// In en, this message translates to:
  /// **'Online source'**
  String get aiChatSourceFallbackName;

  /// No description provided for @aiChatSourceErrLocked.
  ///
  /// In en, this message translates to:
  /// **'{source} is locked (Free allows 2 sources)'**
  String aiChatSourceErrLocked(String source);

  /// No description provided for @aiChatSourceErrPausedSeconds.
  ///
  /// In en, this message translates to:
  /// **'{source} is paused, try again in {seconds, plural, =1{1 second} other{{seconds} seconds}}'**
  String aiChatSourceErrPausedSeconds(String source, int seconds);

  /// No description provided for @aiChatSourceErrPaused.
  ///
  /// In en, this message translates to:
  /// **'{source} is paused'**
  String aiChatSourceErrPaused(String source);

  /// No description provided for @aiChatSourceErrNeedsSetup.
  ///
  /// In en, this message translates to:
  /// **'{source} needs setup before use'**
  String aiChatSourceErrNeedsSetup(String source);

  /// No description provided for @aiChatSourceErrBroken.
  ///
  /// In en, this message translates to:
  /// **'{source} is broken and cannot run'**
  String aiChatSourceErrBroken(String source);

  /// No description provided for @aiChatSourceErrRefInvalid.
  ///
  /// In en, this message translates to:
  /// **'Item reference is not from a prior result'**
  String get aiChatSourceErrRefInvalid;

  /// No description provided for @aiChatSourceErrRefAlbumInvalid.
  ///
  /// In en, this message translates to:
  /// **'Album reference is not from a prior result'**
  String get aiChatSourceErrRefAlbumInvalid;

  /// No description provided for @aiChatSourceErrRefArtistInvalid.
  ///
  /// In en, this message translates to:
  /// **'Artist reference is not from a prior result'**
  String get aiChatSourceErrRefArtistInvalid;

  /// No description provided for @aiChatSourceErrRefPlaylistInvalid.
  ///
  /// In en, this message translates to:
  /// **'Playlist reference is not from a prior result'**
  String get aiChatSourceErrRefPlaylistInvalid;

  /// No description provided for @aiChatSourceErrRefGenreInvalid.
  ///
  /// In en, this message translates to:
  /// **'Genre reference is not from a prior result'**
  String get aiChatSourceErrRefGenreInvalid;

  /// No description provided for @aiChatSourceErrRefTabInvalid.
  ///
  /// In en, this message translates to:
  /// **'Section reference is not from a prior result'**
  String get aiChatSourceErrRefTabInvalid;

  /// No description provided for @aiChatSourceErrTurnLimit.
  ///
  /// In en, this message translates to:
  /// **'Reached the limit of {count} online source calls for this message'**
  String aiChatSourceErrTurnLimit(int count);

  /// No description provided for @aiChatSourceErrSourceLimit.
  ///
  /// In en, this message translates to:
  /// **'Reached the limit of {count} calls to {source} for this message'**
  String aiChatSourceErrSourceLimit(int count, String source);

  /// No description provided for @aiChatSourceErrNetwork.
  ///
  /// In en, this message translates to:
  /// **'Could not connect to {source}'**
  String aiChatSourceErrNetwork(String source);

  /// No description provided for @aiChatSourceErrTimeout.
  ///
  /// In en, this message translates to:
  /// **'{source} did not reply after {seconds, plural, =1{1 second} other{{seconds} seconds}}'**
  String aiChatSourceErrTimeout(String source, int seconds);

  /// Header of a tool card that hit the general tool timeout.
  ///
  /// In en, this message translates to:
  /// **'Timed out after {seconds, plural, =1{1 second} other{{seconds} seconds}}'**
  String aiChatToolErrTimeout(int seconds);

  /// No description provided for @aiChatSourceErrStopped.
  ///
  /// In en, this message translates to:
  /// **'You stopped it'**
  String get aiChatSourceErrStopped;

  /// No description provided for @aiChatSourceErrBusy.
  ///
  /// In en, this message translates to:
  /// **'{source} is busy, try again later'**
  String aiChatSourceErrBusy(String source);

  /// No description provided for @aiChatSourceErrServer.
  ///
  /// In en, this message translates to:
  /// **'{source} ran into an error'**
  String aiChatSourceErrServer(String source);

  /// No description provided for @aiChatSourceErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'Not found (online results expire after a day)'**
  String get aiChatSourceErrNotFound;

  /// No description provided for @aiChatSourceErrUnsupported.
  ///
  /// In en, this message translates to:
  /// **'{source} does not support this page'**
  String aiChatSourceErrUnsupported(String source);

  /// No description provided for @aiChatSourceErrUnknown.
  ///
  /// In en, this message translates to:
  /// **'This source is not installed'**
  String get aiChatSourceErrUnknown;

  /// No description provided for @aiChatSourceErrNoSource.
  ///
  /// In en, this message translates to:
  /// **'No online music source is installed'**
  String get aiChatSourceErrNoSource;

  /// No description provided for @aiChatSourceErrAmbiguous.
  ///
  /// In en, this message translates to:
  /// **'This name matches several sources'**
  String get aiChatSourceErrAmbiguous;

  /// No description provided for @aiChatSourceErrChanged.
  ///
  /// In en, this message translates to:
  /// **'The source just changed, try again'**
  String get aiChatSourceErrChanged;

  /// No description provided for @aiChatSourceErrStartFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not run the source'**
  String get aiChatSourceErrStartFailed;

  /// No description provided for @aiChatSourceErrNotReady.
  ///
  /// In en, this message translates to:
  /// **'This source can\'t be used now'**
  String get aiChatSourceErrNotReady;

  /// No description provided for @aiChatSourceErrGeneric.
  ///
  /// In en, this message translates to:
  /// **'Could not use the source'**
  String get aiChatSourceErrGeneric;

  /// Accessible name of a mixed collection list in a source tool card.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 item} other{{n} items}}'**
  String aiChatSourceCollectionList(int n);

  /// No description provided for @aiChatSentNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing sent'**
  String get aiChatSentNothing;

  /// No description provided for @aiChatSentHostsMore.
  ///
  /// In en, this message translates to:
  /// **'and other hosts'**
  String get aiChatSentHostsMore;

  /// No description provided for @aiChatSentNextPage.
  ///
  /// In en, this message translates to:
  /// **'{what} (next page)'**
  String aiChatSentNextPage(String what);

  /// No description provided for @aiChatSentQuery.
  ///
  /// In en, this message translates to:
  /// **'“{query}”'**
  String aiChatSentQuery(String query);

  /// No description provided for @aiChatSentAlbumNamed.
  ///
  /// In en, this message translates to:
  /// **'album id for “{title}”'**
  String aiChatSentAlbumNamed(String title);

  /// No description provided for @aiChatSentAlbum.
  ///
  /// In en, this message translates to:
  /// **'an album id'**
  String get aiChatSentAlbum;

  /// No description provided for @aiChatSentArtistNamed.
  ///
  /// In en, this message translates to:
  /// **'artist id for “{title}”'**
  String aiChatSentArtistNamed(String title);

  /// No description provided for @aiChatSentArtist.
  ///
  /// In en, this message translates to:
  /// **'an artist id'**
  String get aiChatSentArtist;

  /// No description provided for @aiChatSentPlaylistNamed.
  ///
  /// In en, this message translates to:
  /// **'playlist id for “{title}”'**
  String aiChatSentPlaylistNamed(String title);

  /// No description provided for @aiChatSentPlaylist.
  ///
  /// In en, this message translates to:
  /// **'a playlist id'**
  String get aiChatSentPlaylist;

  /// No description provided for @aiChatSentTrackNamed.
  ///
  /// In en, this message translates to:
  /// **'song id for “{title}”'**
  String aiChatSentTrackNamed(String title);

  /// No description provided for @aiChatSentTrack.
  ///
  /// In en, this message translates to:
  /// **'a song id'**
  String get aiChatSentTrack;

  /// No description provided for @aiChatSentGenreNamed.
  ///
  /// In en, this message translates to:
  /// **'genre “{title}”'**
  String aiChatSentGenreNamed(String title);

  /// No description provided for @aiChatSentGenre.
  ///
  /// In en, this message translates to:
  /// **'a genre'**
  String get aiChatSentGenre;

  /// No description provided for @aiChatSentTabNamed.
  ///
  /// In en, this message translates to:
  /// **'section “{title}”'**
  String aiChatSentTabNamed(String title);

  /// No description provided for @aiChatSentTab.
  ///
  /// In en, this message translates to:
  /// **'a section'**
  String get aiChatSentTab;

  /// No description provided for @aiChatSentItemNamed.
  ///
  /// In en, this message translates to:
  /// **'item “{title}”'**
  String aiChatSentItemNamed(String title);

  /// No description provided for @aiChatSentRequest.
  ///
  /// In en, this message translates to:
  /// **'a request'**
  String get aiChatSentRequest;

  /// No description provided for @aiChatSentDone.
  ///
  /// In en, this message translates to:
  /// **'Sent {what} to {source}'**
  String aiChatSentDone(String what, String source);

  /// No description provided for @aiChatSentRunning.
  ///
  /// In en, this message translates to:
  /// **'Sending {what} to {source}'**
  String aiChatSentRunning(String what, String source);

  /// No description provided for @aiChatSentMaybe.
  ///
  /// In en, this message translates to:
  /// **'May have sent {what} to {source}'**
  String aiChatSentMaybe(String what, String source);

  /// No description provided for @aiChatSentHomeDone.
  ///
  /// In en, this message translates to:
  /// **'Opened {source} home'**
  String aiChatSentHomeDone(String source);

  /// No description provided for @aiChatSentHomeRunning.
  ///
  /// In en, this message translates to:
  /// **'Opening {source} home'**
  String aiChatSentHomeRunning(String source);

  /// No description provided for @aiChatSentHomeMaybe.
  ///
  /// In en, this message translates to:
  /// **'May have opened {source} home'**
  String aiChatSentHomeMaybe(String source);

  /// No description provided for @aiChatSentGenresDone.
  ///
  /// In en, this message translates to:
  /// **'Opened {source} genres'**
  String aiChatSentGenresDone(String source);

  /// No description provided for @aiChatSentGenresRunning.
  ///
  /// In en, this message translates to:
  /// **'Opening {source} genres'**
  String aiChatSentGenresRunning(String source);

  /// No description provided for @aiChatSentGenresMaybe.
  ///
  /// In en, this message translates to:
  /// **'May have opened {source} genres'**
  String aiChatSentGenresMaybe(String source);

  /// No description provided for @aiChatSentSourceFallback.
  ///
  /// In en, this message translates to:
  /// **'online source'**
  String get aiChatSentSourceFallback;

  /// No description provided for @aiChatCardUnknownReadClosed.
  ///
  /// In en, this message translates to:
  /// **'Hilody was closed while this was running.'**
  String get aiChatCardUnknownReadClosed;

  /// No description provided for @aiChatCardOnlineToLibrary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 online song will be added to your Library} other{{count} online songs will be added to your Library}}'**
  String aiChatCardOnlineToLibrary(int count);

  /// No description provided for @aiChatCardAutoAfterSource.
  ///
  /// In en, this message translates to:
  /// **'Because the AI just read results from an online source.'**
  String get aiChatCardAutoAfterSource;

  /// No description provided for @aiChatCardAutoAfterWeb.
  ///
  /// In en, this message translates to:
  /// **'Because the AI just read web pages.'**
  String get aiChatCardAutoAfterWeb;

  /// No description provided for @aiChatCardAutoAfterEarlierRead.
  ///
  /// In en, this message translates to:
  /// **'Because this chat has read content from outside the app.'**
  String get aiChatCardAutoAfterEarlierRead;

  /// No description provided for @aiChatSkillManage.
  ///
  /// In en, this message translates to:
  /// **'Manage skills'**
  String get aiChatSkillManage;

  /// No description provided for @aiChatSkillStore.
  ///
  /// In en, this message translates to:
  /// **'Find in the store'**
  String get aiChatSkillStore;

  /// No description provided for @aiChatSkillBroken.
  ///
  /// In en, this message translates to:
  /// **'Bad variable · fix it in Settings'**
  String get aiChatSkillBroken;

  /// No description provided for @aiChatSkillListLabel.
  ///
  /// In en, this message translates to:
  /// **'Choose a skill'**
  String get aiChatSkillListLabel;

  /// No description provided for @aiChatSkillListTitle.
  ///
  /// In en, this message translates to:
  /// **'Skill'**
  String get aiChatSkillListTitle;

  /// No description provided for @aiChatSkillListTitleQuery.
  ///
  /// In en, this message translates to:
  /// **'Skill · “/{query}”'**
  String aiChatSkillListTitleQuery(String query);

  /// No description provided for @aiChatSkillKeyHint.
  ///
  /// In en, this message translates to:
  /// **'↑ ↓ select · Enter use · Esc close'**
  String get aiChatSkillKeyHint;

  /// No description provided for @aiChatSkillKeyHintSend.
  ///
  /// In en, this message translates to:
  /// **'Enter sends as a message · Esc close'**
  String get aiChatSkillKeyHintSend;

  /// No description provided for @aiChatSkillNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No skill matches “/{query}”.'**
  String aiChatSkillNoMatch(String query);

  /// No description provided for @aiChatSkillUsed.
  ///
  /// In en, this message translates to:
  /// **'Skill used: {name}'**
  String aiChatSkillUsed(String name);

  /// No description provided for @aiChatNoticeMissingValue.
  ///
  /// In en, this message translates to:
  /// **'The playing song has no {variable}'**
  String aiChatNoticeMissingValue(String variable);

  /// No description provided for @aiChatNoticeMissingUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The AI cannot read the playing song'**
  String get aiChatNoticeMissingUnavailable;

  /// No description provided for @aiChatNoticeChipNotForAi.
  ///
  /// In en, this message translates to:
  /// **'This source does not let the AI use its data'**
  String get aiChatNoticeChipNotForAi;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'The skill is too long to send'**
  String get aiChatNoticeSkillTooLarge;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Enter key'**
  String get aiChatActionEnterKey;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Enter the API key of {plugin}'**
  String aiChatActionEnterKeyFor(String plugin);

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Choose a model for {plugin}'**
  String aiChatActionPickModelFor(String plugin);

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get aiChatActionOpenSettings;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Open the settings of {plugin}'**
  String aiChatActionOpenSettingsOf(String plugin);

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'This skill needs a fix'**
  String get aiChatNoticeSkillNeedsFix;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Open the skill settings'**
  String get aiChatActionOpenSkillSettings;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Open the AI tool settings'**
  String get aiChatActionOpenToolSettings;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Choose another plugin'**
  String get aiChatActionPickOtherPlugin;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Find lyrics'**
  String get aiChatActionFindLyricsShort;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Send {count} songs'**
  String aiChatActionSendCount(int count);

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Send shorter'**
  String get aiChatActionSendTrimmed;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Send again'**
  String get aiChatActionResend;

  /// Chat notice card.
  ///
  /// In en, this message translates to:
  /// **'Send the message again'**
  String get aiChatActionResendMessage;

  /// No description provided for @aiSetServicesTitle.
  ///
  /// In en, this message translates to:
  /// **'AI services'**
  String get aiSetServicesTitle;

  /// No description provided for @aiSetServicesHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a service to open its plugin settings (API key, default model). New chats use the service you picked last in the chat.'**
  String get aiSetServicesHint;

  /// No description provided for @aiSetServicesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No AI service installed. AI chat needs an AI plugin and your own API key.'**
  String get aiSetServicesEmpty;

  /// No description provided for @aiSetServiceAdd.
  ///
  /// In en, this message translates to:
  /// **'Add AI service'**
  String get aiSetServiceAdd;

  /// No description provided for @aiSetServiceModelLastUsed.
  ///
  /// In en, this message translates to:
  /// **'{model} · last used'**
  String aiSetServiceModelLastUsed(String model);

  /// No description provided for @aiSetServiceLastUsed.
  ///
  /// In en, this message translates to:
  /// **'Last used'**
  String get aiSetServiceLastUsed;

  /// No description provided for @aiSetServiceNeedsKey.
  ///
  /// In en, this message translates to:
  /// **'Needs API key'**
  String get aiSetServiceNeedsKey;

  /// No description provided for @aiSetServiceNeedsConfig.
  ///
  /// In en, this message translates to:
  /// **'Needs setup: {fields}'**
  String aiSetServiceNeedsConfig(String fields);

  /// No description provided for @aiSetServicesGone.
  ///
  /// In en, this message translates to:
  /// **'The service you used last ({removed}) was removed. New chats use {next} until you pick another service in the chat.'**
  String aiSetServicesGone(String removed, String next);

  /// No description provided for @aiSetPermTitle.
  ///
  /// In en, this message translates to:
  /// **'Permission'**
  String get aiSetPermTitle;

  /// No description provided for @aiSetPermRow.
  ///
  /// In en, this message translates to:
  /// **'Default permission for new chats'**
  String get aiSetPermRow;

  /// No description provided for @aiSetPermCaption.
  ///
  /// In en, this message translates to:
  /// **'Each chat keeps its own permission and you can change it at once in the input box.'**
  String get aiSetPermCaption;

  /// No description provided for @aiSetPermReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Read only'**
  String get aiSetPermReadOnly;

  /// No description provided for @aiSetPermReadOnlyDesc.
  ///
  /// In en, this message translates to:
  /// **'Reads and suggests, never changes data'**
  String get aiSetPermReadOnlyDesc;

  /// No description provided for @aiSetPermAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask first'**
  String get aiSetPermAsk;

  /// No description provided for @aiSetPermAskDesc.
  ///
  /// In en, this message translates to:
  /// **'Asks before changing anything · default'**
  String get aiSetPermAskDesc;

  /// No description provided for @aiSetPermAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get aiSetPermAuto;

  /// No description provided for @aiSetPermAutoDesc.
  ///
  /// In en, this message translates to:
  /// **'Makes changes without asking'**
  String get aiSetPermAutoDesc;

  /// No description provided for @aiSetInstructionsTitle.
  ///
  /// In en, this message translates to:
  /// **'General instructions'**
  String get aiSetInstructionsTitle;

  /// No description provided for @aiSetInstructionsHint.
  ///
  /// In en, this message translates to:
  /// **'Sent with every chat, to every AI service.'**
  String get aiSetInstructionsHint;

  /// No description provided for @aiSetInstructionsPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'For example: answer in English, keep it short'**
  String get aiSetInstructionsPlaceholder;

  /// No description provided for @aiSetToolsTitle.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get aiSetToolsTitle;

  /// No description provided for @aiSetToolsHint.
  ///
  /// In en, this message translates to:
  /// **'The AI fetches data through the tools that are on. With a tool off, it does not fetch that data by itself.'**
  String get aiSetToolsHint;

  /// No description provided for @aiSetToolsState.
  ///
  /// In en, this message translates to:
  /// **'{on} of {total} on'**
  String aiSetToolsState(int on, int total);

  /// No description provided for @aiSetPromptsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} prompt} other{{count} prompts}}'**
  String aiSetPromptsCount(int count);

  /// No description provided for @aiSetPromptsNone.
  ///
  /// In en, this message translates to:
  /// **'No prompts'**
  String get aiSetPromptsNone;

  /// No description provided for @aiSetPromptsToFix.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} to fix}}'**
  String aiSetPromptsToFix(int count);

  /// No description provided for @aiSetPromptsAlert.
  ///
  /// In en, this message translates to:
  /// **'A prompt needs fixing'**
  String get aiSetPromptsAlert;

  /// No description provided for @aiSetToolsGroupRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get aiSetToolsGroupRead;

  /// No description provided for @aiSetToolsGroupWrite.
  ///
  /// In en, this message translates to:
  /// **'Edits data · follows the chat permission'**
  String get aiSetToolsGroupWrite;

  /// No description provided for @aiSetToolsStatsLocked.
  ///
  /// In en, this message translates to:
  /// **'Turn on “Record listening history” in Playback first'**
  String get aiSetToolsStatsLocked;

  /// No description provided for @aiSetToolNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get aiSetToolNowPlaying;

  /// No description provided for @aiSetToolNowPlayingDesc.
  ///
  /// In en, this message translates to:
  /// **'Title, artist, album · variables {variables}'**
  String aiSetToolNowPlayingDesc(String variables);

  /// No description provided for @aiSetToolQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get aiSetToolQueue;

  /// No description provided for @aiSetToolQueueDesc.
  ///
  /// In en, this message translates to:
  /// **'Up to 50 songs around the playing one · variable {variables}'**
  String aiSetToolQueueDesc(String variables);

  /// No description provided for @aiSetToolLibrarySearch.
  ///
  /// In en, this message translates to:
  /// **'Search the library'**
  String get aiSetToolLibrarySearch;

  /// No description provided for @aiSetToolLibrarySearchDesc.
  ///
  /// In en, this message translates to:
  /// **'Up to 50 results at a time, the AI can ask for more'**
  String get aiSetToolLibrarySearchDesc;

  /// No description provided for @aiSetToolLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get aiSetToolLyrics;

  /// No description provided for @aiSetToolLyricsDesc.
  ///
  /// In en, this message translates to:
  /// **'Plain text, no timestamps · variable {variables}'**
  String aiSetToolLyricsDesc(String variables);

  /// No description provided for @aiSetToolTrackInfo.
  ///
  /// In en, this message translates to:
  /// **'Song info'**
  String get aiSetToolTrackInfo;

  /// No description provided for @aiSetToolTrackInfoDesc.
  ///
  /// In en, this message translates to:
  /// **'Song tags, album, the selected songs · Album and N selected songs cards'**
  String get aiSetToolTrackInfoDesc;

  /// No description provided for @aiSetToolListeningStats.
  ///
  /// In en, this message translates to:
  /// **'Listening stats'**
  String get aiSetToolListeningStats;

  /// No description provided for @aiSetToolListeningStatsDesc.
  ///
  /// In en, this message translates to:
  /// **'History, most played'**
  String get aiSetToolListeningStatsDesc;

  /// No description provided for @aiSetToolPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Playlist list'**
  String get aiSetToolPlaylists;

  /// No description provided for @aiSetToolPlaylistsDesc.
  ///
  /// In en, this message translates to:
  /// **'Names, song counts and the songs in each playlist'**
  String get aiSetToolPlaylistsDesc;

  /// No description provided for @aiSetToolOnlineSources.
  ///
  /// In en, this message translates to:
  /// **'Online music sources'**
  String get aiSetToolOnlineSources;

  /// No description provided for @aiSetToolOnlineSourcesDesc.
  ///
  /// In en, this message translates to:
  /// **'Search and browse music on sources you installed. Search queries are sent to that source, along with your account if signed in.'**
  String get aiSetToolOnlineSourcesDesc;

  /// No description provided for @aiSetToolWebSearch.
  ///
  /// In en, this message translates to:
  /// **'Web search'**
  String get aiSetToolWebSearch;

  /// No description provided for @aiSetToolWebSearchDesc.
  ///
  /// In en, this message translates to:
  /// **'Search the web. Search queries are sent to the web search service you installed.'**
  String get aiSetToolWebSearchDesc;

  /// No description provided for @aiSetToolPlayControl.
  ///
  /// In en, this message translates to:
  /// **'Playback control'**
  String get aiSetToolPlayControl;

  /// No description provided for @aiSetToolPlayControlDesc.
  ///
  /// In en, this message translates to:
  /// **'Play a song'**
  String get aiSetToolPlayControlDesc;

  /// No description provided for @aiSetToolQueueEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit queue'**
  String get aiSetToolQueueEdit;

  /// No description provided for @aiSetToolQueueEditDesc.
  ///
  /// In en, this message translates to:
  /// **'Add, remove'**
  String get aiSetToolQueueEditDesc;

  /// No description provided for @aiSetToolPlaylistCreate.
  ///
  /// In en, this message translates to:
  /// **'Create playlist'**
  String get aiSetToolPlaylistCreate;

  /// No description provided for @aiSetToolPlaylistEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit playlist'**
  String get aiSetToolPlaylistEdit;

  /// No description provided for @aiSetToolPlaylistEditDesc.
  ///
  /// In en, this message translates to:
  /// **'Add, remove songs'**
  String get aiSetToolPlaylistEditDesc;

  /// No description provided for @aiSetVarBypassTitle.
  ///
  /// In en, this message translates to:
  /// **'Send variables even when a tool is off'**
  String get aiSetVarBypassTitle;

  /// No description provided for @aiSetVarBypassDesc.
  ///
  /// In en, this message translates to:
  /// **'Variables and context cards you send yourself still insert data (lyrics, queue, now playing…) even if its tool is off. A tool that is off then only stops the AI from fetching the data by itself.'**
  String get aiSetVarBypassDesc;

  /// No description provided for @aiSetAutoTitleDefault.
  ///
  /// In en, this message translates to:
  /// **'Turn on Automatic for new chats?'**
  String get aiSetAutoTitleDefault;

  /// No description provided for @aiSetAutoTitleConversation.
  ///
  /// In en, this message translates to:
  /// **'Turn on Automatic for this chat?'**
  String get aiSetAutoTitleConversation;

  /// No description provided for @aiSetAutoBody.
  ///
  /// In en, this message translates to:
  /// **'The AI will create and edit playlists, edit the queue and control playback without asking again. Every change still shows as a “Done” card. There is no undo.'**
  String get aiSetAutoBody;

  /// No description provided for @aiSetAutoShowAgain.
  ///
  /// In en, this message translates to:
  /// **'Show this again next time'**
  String get aiSetAutoShowAgain;

  /// No description provided for @aiSetAutoConfirm.
  ///
  /// In en, this message translates to:
  /// **'Turn on Automatic'**
  String get aiSetAutoConfirm;

  /// No description provided for @aiSetAutoToastDefault.
  ///
  /// In en, this message translates to:
  /// **'New chats: Automatic'**
  String get aiSetAutoToastDefault;

  /// No description provided for @aiSetAutoToastConversation.
  ///
  /// In en, this message translates to:
  /// **'This chat: Automatic'**
  String get aiSetAutoToastConversation;

  /// No description provided for @aiSetAutoToastDefaultQuiet.
  ///
  /// In en, this message translates to:
  /// **'New chats: Automatic · will not ask next time (turn it back on in the Confirmation box block)'**
  String get aiSetAutoToastDefaultQuiet;

  /// No description provided for @aiSetAutoToastConversationQuiet.
  ///
  /// In en, this message translates to:
  /// **'This chat: Automatic · will not ask next time (turn it back on in Settings › AI chat)'**
  String get aiSetAutoToastConversationQuiet;

  /// No description provided for @aiSetTemplateExplainLyricsLabel.
  ///
  /// In en, this message translates to:
  /// **'Explain the lyrics'**
  String get aiSetTemplateExplainLyricsLabel;

  /// No description provided for @aiSetTemplateExplainLyricsBody.
  ///
  /// In en, this message translates to:
  /// **'Explain the lyrics of {nowPlaying}: {lyrics}'**
  String aiSetTemplateExplainLyricsBody(String lyrics, String nowPlaying);

  /// No description provided for @aiSetTemplateSimilarSongsLabel.
  ///
  /// In en, this message translates to:
  /// **'Similar songs in my library'**
  String get aiSetTemplateSimilarSongsLabel;

  /// No description provided for @aiSetTemplateSimilarSongsBody.
  ///
  /// In en, this message translates to:
  /// **'Find songs in my library like {nowPlaying}'**
  String aiSetTemplateSimilarSongsBody(String nowPlaying);

  /// No description provided for @aiSetTemplateMoodPlaylistLabel.
  ///
  /// In en, this message translates to:
  /// **'Playlist for a mood'**
  String get aiSetTemplateMoodPlaylistLabel;

  /// No description provided for @aiSetTemplateMoodPlaylistBody.
  ///
  /// In en, this message translates to:
  /// **'Create a playlist for this mood: {input}'**
  String aiSetTemplateMoodPlaylistBody(String input);

  /// No description provided for @aiSetTemplateSongStoryLabel.
  ///
  /// In en, this message translates to:
  /// **'About this song'**
  String get aiSetTemplateSongStoryLabel;

  /// No description provided for @aiSetTemplateSongStoryBody.
  ///
  /// In en, this message translates to:
  /// **'Tell me about {nowPlaying}'**
  String aiSetTemplateSongStoryBody(String nowPlaying);

  /// No description provided for @aiSetTemplateTranslateLyricsLabel.
  ///
  /// In en, this message translates to:
  /// **'Translate the lyrics'**
  String get aiSetTemplateTranslateLyricsLabel;

  /// No description provided for @aiSetTemplateTranslateLyricsBody.
  ///
  /// In en, this message translates to:
  /// **'Translate the lyrics of {nowPlaying} into English: {lyrics}'**
  String aiSetTemplateTranslateLyricsBody(String lyrics, String nowPlaying);

  /// No description provided for @aiSetTemplateTasteSummaryLabel.
  ///
  /// In en, this message translates to:
  /// **'Summarise my listening'**
  String get aiSetTemplateTasteSummaryLabel;

  /// No description provided for @aiSetTemplateTasteSummaryBody.
  ///
  /// In en, this message translates to:
  /// **'Summarise my listening habits this month'**
  String get aiSetTemplateTasteSummaryBody;

  /// No description provided for @aiSetVarNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now playing: title and artist'**
  String get aiSetVarNowPlaying;

  /// No description provided for @aiSetVarTitle.
  ///
  /// In en, this message translates to:
  /// **'Title of the playing song'**
  String get aiSetVarTitle;

  /// No description provided for @aiSetVarArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist of the playing song'**
  String get aiSetVarArtist;

  /// No description provided for @aiSetVarAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album of the playing song'**
  String get aiSetVarAlbum;

  /// No description provided for @aiSetVarLyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics of the playing song, plain text'**
  String get aiSetVarLyrics;

  /// No description provided for @aiSetVarQueue.
  ///
  /// In en, this message translates to:
  /// **'The queue, up to 50 songs around the playing one'**
  String get aiSetVarQueue;

  /// No description provided for @aiSetVarInput.
  ///
  /// In en, this message translates to:
  /// **'Where you type next: tapping the chip only fills the prompt into the box, with the cursor here'**
  String get aiSetVarInput;

  /// No description provided for @aiSetPromptsTitle.
  ///
  /// In en, this message translates to:
  /// **'Prompt templates'**
  String get aiSetPromptsTitle;

  /// No description provided for @aiSetPromptsHint.
  ///
  /// In en, this message translates to:
  /// **'Shown as chips on the input, in this order. Tap a row to edit.'**
  String get aiSetPromptsHint;

  /// No description provided for @aiSetPromptDrag.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder'**
  String get aiSetPromptDrag;

  /// No description provided for @aiSetPromptSwitch.
  ///
  /// In en, this message translates to:
  /// **'Show “{label}” on the input'**
  String aiSetPromptSwitch(String label);

  /// No description provided for @aiSetPromptTap.
  ///
  /// In en, this message translates to:
  /// **'{label}, open to edit'**
  String aiSetPromptTap(String label);

  /// No description provided for @aiSetPromptBadLine.
  ///
  /// In en, this message translates to:
  /// **'Variable {variable} no longer exists · tap to edit'**
  String aiSetPromptBadLine(String variable);

  /// No description provided for @aiSetPromptsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No prompts yet: the chat input has no prompt chips. Add a prompt, or restore the built-in ones.'**
  String get aiSetPromptsEmpty;

  /// No description provided for @aiSetPromptAdd.
  ///
  /// In en, this message translates to:
  /// **'Add prompt'**
  String get aiSetPromptAdd;

  /// No description provided for @aiSetPromptRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore default prompts'**
  String get aiSetPromptRestore;

  /// No description provided for @aiSetPromptRestoreDesc.
  ///
  /// In en, this message translates to:
  /// **'Only adds back built-in prompts you deleted; edited and your own prompts stay'**
  String get aiSetPromptRestoreDesc;

  /// No description provided for @aiSetPromptRestored.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Added back {count} built-in prompt} other{Added back {count} built-in prompts}}'**
  String aiSetPromptRestored(int count);

  /// No description provided for @aiSetPromptRestoredNone.
  ///
  /// In en, this message translates to:
  /// **'No built-in prompt was deleted'**
  String get aiSetPromptRestoredNone;

  /// No description provided for @aiSetHistTitle.
  ///
  /// In en, this message translates to:
  /// **'Chat history'**
  String get aiSetHistTitle;

  /// No description provided for @aiSetHistLoading.
  ///
  /// In en, this message translates to:
  /// **'Reading chat history…'**
  String get aiSetHistLoading;

  /// No description provided for @aiSetHistErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not read chat history'**
  String get aiSetHistErrorTitle;

  /// No description provided for @aiSetHistErrorDesc.
  ///
  /// In en, this message translates to:
  /// **'The count and size are not available. Delete all still works.'**
  String get aiSetHistErrorDesc;

  /// No description provided for @aiSetHistRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get aiSetHistRetry;

  /// No description provided for @aiSetHistCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} conversation · {size} MB} other{{count} conversations · {size} MB}}'**
  String aiSetHistCount(int count, String size);

  /// No description provided for @aiSetHistNone.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet'**
  String get aiSetHistNone;

  /// No description provided for @aiSetHistWhere.
  ///
  /// In en, this message translates to:
  /// **'Stored on this device'**
  String get aiSetHistWhere;

  /// No description provided for @aiSetHistClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete all conversations'**
  String get aiSetHistClearTitle;

  /// No description provided for @aiSetHistClearDesc.
  ///
  /// In en, this message translates to:
  /// **'Prompt templates, skills and settings stay. Cannot be undone'**
  String get aiSetHistClearDesc;

  /// No description provided for @aiSetHistDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete all conversations?'**
  String get aiSetHistDialogTitle;

  /// No description provided for @aiSetHistDialogWhat.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} AI conversation} other{{count} AI conversations}}'**
  String aiSetHistDialogWhat(int count);

  /// No description provided for @aiSetHistDialogWhatAll.
  ///
  /// In en, this message translates to:
  /// **'Every AI conversation'**
  String get aiSetHistDialogWhatAll;

  /// No description provided for @aiSetHistDialogRemoved.
  ///
  /// In en, this message translates to:
  /// **'{what} will be deleted from this device.'**
  String aiSetHistDialogRemoved(String what);

  /// No description provided for @aiSetHistDialogStop.
  ///
  /// In en, this message translates to:
  /// **'The answer in progress will stop.'**
  String get aiSetHistDialogStop;

  /// No description provided for @aiSetHistDialogLogs.
  ///
  /// In en, this message translates to:
  /// **'The run logs of the AI services are deleted too. Prompt templates, skills and settings stay.'**
  String get aiSetHistDialogLogs;

  /// No description provided for @aiSetHistDialogUndo.
  ///
  /// In en, this message translates to:
  /// **'Cannot be undone.'**
  String get aiSetHistDialogUndo;

  /// No description provided for @aiSetHistDialogConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete all'**
  String get aiSetHistDialogConfirm;

  /// No description provided for @aiSetHistCleared.
  ///
  /// In en, this message translates to:
  /// **'All conversations deleted'**
  String get aiSetHistCleared;

  /// No description provided for @aiSetConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirmation box'**
  String get aiSetConfirmTitle;

  /// No description provided for @aiSetConfirmRow.
  ///
  /// In en, this message translates to:
  /// **'Ask before turning on Automatic'**
  String get aiSetConfirmRow;

  /// No description provided for @aiSetConfirmDesc.
  ///
  /// In en, this message translates to:
  /// **'You turned this box off in the chat: choosing Automatic turns it on at once, without asking. Turn it back on to be asked every time.'**
  String get aiSetConfirmDesc;

  /// No description provided for @aiSetConfirmOn.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get aiSetConfirmOn;

  /// No description provided for @aiSetConfirmToast.
  ///
  /// In en, this message translates to:
  /// **'Choosing Automatic in the chat will ask again'**
  String get aiSetConfirmToast;

  /// No description provided for @aiSetRemoveKeepChats.
  ///
  /// In en, this message translates to:
  /// **'Chats that used this plugin (readable; pick another plugin to continue)'**
  String get aiSetRemoveKeepChats;

  /// No description provided for @aiSetEdTitleEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit prompt'**
  String get aiSetEdTitleEdit;

  /// No description provided for @aiSetEdTitleNew.
  ///
  /// In en, this message translates to:
  /// **'New prompt'**
  String get aiSetEdTitleNew;

  /// No description provided for @aiSetEdLabel.
  ///
  /// In en, this message translates to:
  /// **'Label'**
  String get aiSetEdLabel;

  /// No description provided for @aiSetEdLabelPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'e.g. Explain the lyrics'**
  String get aiSetEdLabelPlaceholder;

  /// No description provided for @aiSetEdLabelHelp.
  ///
  /// In en, this message translates to:
  /// **'Text on the chip in the chat input'**
  String get aiSetEdLabelHelp;

  /// No description provided for @aiSetEdBodyTitle.
  ///
  /// In en, this message translates to:
  /// **'Prompt'**
  String get aiSetEdBodyTitle;

  /// No description provided for @aiSetEdBodyHint.
  ///
  /// In en, this message translates to:
  /// **'Hilody fills in variables when sending; with no data it sends nothing and the text stays in the box. {input} is where you type next: tapping a chip with {input} only fills the prompt into the box, with the cursor there. There are no custom variables.'**
  String aiSetEdBodyHint(String input);

  /// No description provided for @aiSetEdBodyPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'e.g. Explain the lyrics of {nowPlaying}: {lyrics}'**
  String aiSetEdBodyPlaceholder(String nowPlaying, String lyrics);

  /// No description provided for @aiSetEdBodyHelp.
  ///
  /// In en, this message translates to:
  /// **'Sent as your own message when you tap the chip in the chat input.'**
  String get aiSetEdBodyHelp;

  /// No description provided for @aiSetEdVars.
  ///
  /// In en, this message translates to:
  /// **'Insert variable'**
  String get aiSetEdVars;

  /// No description provided for @aiSetEdUnknown.
  ///
  /// In en, this message translates to:
  /// **'Variable {names} does not exist. You can use: {allowed}'**
  String aiSetEdUnknown(String names, String allowed);

  /// No description provided for @aiSetEdGroupOff.
  ///
  /// In en, this message translates to:
  /// **'{names} needs the {groups} tool, which is off. You can still save; tapping the chip will not send it until the tool is back on, or turn on “{setting}”.'**
  String aiSetEdGroupOff(String names, String groups, String setting);

  /// No description provided for @aiSetEdGroupOffBypass.
  ///
  /// In en, this message translates to:
  /// **'{names}: the {groups} tool is off, but the variable is still sent because “{setting}” is on.'**
  String aiSetEdGroupOffBypass(String names, String groups, String setting);

  /// No description provided for @aiSetEdPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get aiSetEdPreviewTitle;

  /// No description provided for @aiSetEdPreviewHint.
  ///
  /// In en, this message translates to:
  /// **'Filled with sample data (the song Blinding Lights), not the playing song. When you tap the chip, Hilody fills in the real data when sending.'**
  String get aiSetEdPreviewHint;

  /// No description provided for @aiSetEdPreviewEmpty.
  ///
  /// In en, this message translates to:
  /// **'Type the prompt above to preview it.'**
  String get aiSetEdPreviewEmpty;

  /// No description provided for @aiSetEdPreviewUnknown.
  ///
  /// In en, this message translates to:
  /// **'No such variable'**
  String get aiSetEdPreviewUnknown;

  /// No description provided for @aiSetEdPreviewOff.
  ///
  /// In en, this message translates to:
  /// **'{variable} · the “{group}” tool is off'**
  String aiSetEdPreviewOff(String variable, String group);

  /// No description provided for @aiSetEdSampleNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Blinding Lights · The Weeknd'**
  String get aiSetEdSampleNowPlaying;

  /// No description provided for @aiSetEdSampleTitle.
  ///
  /// In en, this message translates to:
  /// **'Blinding Lights'**
  String get aiSetEdSampleTitle;

  /// No description provided for @aiSetEdSampleArtist.
  ///
  /// In en, this message translates to:
  /// **'The Weeknd'**
  String get aiSetEdSampleArtist;

  /// No description provided for @aiSetEdSampleAlbum.
  ///
  /// In en, this message translates to:
  /// **'After Hours'**
  String get aiSetEdSampleAlbum;

  /// No description provided for @aiSetEdSampleLyrics.
  ///
  /// In en, this message translates to:
  /// **'‹lyrics of Blinding Lights · 42 lines›'**
  String get aiSetEdSampleLyrics;

  /// No description provided for @aiSetEdSampleQueue.
  ///
  /// In en, this message translates to:
  /// **'‹queue · 12 songs›'**
  String get aiSetEdSampleQueue;

  /// No description provided for @aiSetEdSampleInput.
  ///
  /// In en, this message translates to:
  /// **'‹what you type›'**
  String get aiSetEdSampleInput;

  /// No description provided for @aiSetEdDeleteRow.
  ///
  /// In en, this message translates to:
  /// **'Delete prompt'**
  String get aiSetEdDeleteRow;

  /// No description provided for @aiSetEdDeleteBuiltinDesc.
  ///
  /// In en, this message translates to:
  /// **'Built-in prompt: “{restore}” adds the original back'**
  String aiSetEdDeleteBuiltinDesc(String restore);

  /// No description provided for @aiSetEdDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete the prompt “{label}”?'**
  String aiSetEdDeleteTitle(String label);

  /// No description provided for @aiSetEdDeleteBodyBuiltin.
  ///
  /// In en, this message translates to:
  /// **'This is a built-in prompt: “{restore}” adds the original back, but your edits are lost.'**
  String aiSetEdDeleteBodyBuiltin(String restore);

  /// No description provided for @aiSetEdDeleteBodyCustom.
  ///
  /// In en, this message translates to:
  /// **'The chip of this prompt disappears from the chat input. This cannot be undone.'**
  String get aiSetEdDeleteBodyCustom;

  /// No description provided for @aiSetEdDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get aiSetEdDeleteConfirm;

  /// No description provided for @aiSetEdDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted “{label}”'**
  String aiSetEdDeleted(String label);

  /// No description provided for @aiSetEdSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved “{label}”'**
  String aiSetEdSaved(String label);

  /// No description provided for @aiSetEdCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get aiSetEdCancel;

  /// No description provided for @aiSetEdSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get aiSetEdSave;

  /// No description provided for @aiSetEdDiscardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get aiSetEdDiscardTitle;

  /// No description provided for @aiSetEdDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'The changes to this prompt are not saved.'**
  String get aiSetEdDiscardBody;

  /// No description provided for @aiSetEdDiscardKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get aiSetEdDiscardKeep;

  /// No description provided for @aiSetEdDiscardConfirm.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get aiSetEdDiscardConfirm;

  /// No description provided for @aiSetSkillsTitle.
  ///
  /// In en, this message translates to:
  /// **'Skills'**
  String get aiSetSkillsTitle;

  /// No description provided for @aiSetSkillsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 skill} other{{count} skills}}'**
  String aiSetSkillsCount(int count);

  /// No description provided for @aiSetSkillsNone.
  ///
  /// In en, this message translates to:
  /// **'No skills'**
  String get aiSetSkillsNone;

  /// No description provided for @aiSetSkillsToFix.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} to fix}}'**
  String aiSetSkillsToFix(int count);

  /// No description provided for @aiSetSkillsAlert.
  ///
  /// In en, this message translates to:
  /// **'A skill needs fixing'**
  String get aiSetSkillsAlert;

  /// No description provided for @aiSetSkillsSection.
  ///
  /// In en, this message translates to:
  /// **'Your skills'**
  String get aiSetSkillsSection;

  /// No description provided for @aiSetSkillsSectionHint.
  ///
  /// In en, this message translates to:
  /// **'Instructions you reuse: type “/” at the start of the chat input to pick one. Unlike a prompt template, which is sent as your own message, a skill tells the AI what to do and which tools it may use. The switch turns a skill on or off; a skill that is off is not in the “/” list.'**
  String get aiSetSkillsSectionHint;

  /// No description provided for @aiSetSkillsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No skills yet.'**
  String get aiSetSkillsEmpty;

  /// No description provided for @aiSetSkillsLoading.
  ///
  /// In en, this message translates to:
  /// **'Reading skills…'**
  String get aiSetSkillsLoading;

  /// No description provided for @aiSetSkillsError.
  ///
  /// In en, this message translates to:
  /// **'Could not read the skills'**
  String get aiSetSkillsError;

  /// No description provided for @aiSetSkillsRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get aiSetSkillsRetry;

  /// No description provided for @aiSetSkillAdd.
  ///
  /// In en, this message translates to:
  /// **'New skill'**
  String get aiSetSkillAdd;

  /// No description provided for @aiSetSkillSwitch.
  ///
  /// In en, this message translates to:
  /// **'Turn on skill “{name}”'**
  String aiSetSkillSwitch(String name);

  /// No description provided for @aiSetSkillTap.
  ///
  /// In en, this message translates to:
  /// **'{name}, tap to edit'**
  String aiSetSkillTap(String name);

  /// No description provided for @aiSetSkillMore.
  ///
  /// In en, this message translates to:
  /// **'Options for {name}'**
  String aiSetSkillMore(String name);

  /// No description provided for @aiSetSkillBadLine.
  ///
  /// In en, this message translates to:
  /// **'Variable {variable} does not exist · tap to fix'**
  String aiSetSkillBadLine(String variable);

  /// No description provided for @aiSetSkillDamagedLine.
  ///
  /// In en, this message translates to:
  /// **'Damaged tool list · tap to fix'**
  String get aiSetSkillDamagedLine;

  /// No description provided for @aiSetSkillEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get aiSetSkillEdit;

  /// No description provided for @aiSetSkillDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get aiSetSkillDuplicate;

  /// No description provided for @aiSetSkillDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete the skill “{name}”?'**
  String aiSetSkillDeleteTitle(String name);

  /// No description provided for @aiSetSkillDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Messages that used this skill still show its name. This cannot be undone.'**
  String get aiSetSkillDeleteBody;

  /// No description provided for @aiSetSkillDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted “{name}”'**
  String aiSetSkillDeleted(String name);

  /// No description provided for @aiSetSkillStale.
  ///
  /// In en, this message translates to:
  /// **'This skill was changed somewhere else'**
  String get aiSetSkillStale;

  /// No description provided for @aiSetSkillWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'The change could not be saved'**
  String get aiSetSkillWriteFailed;

  /// No description provided for @aiSetSkillEdTitleEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit skill'**
  String get aiSetSkillEdTitleEdit;

  /// No description provided for @aiSetSkillEdTitleNew.
  ///
  /// In en, this message translates to:
  /// **'New skill'**
  String get aiSetSkillEdTitleNew;

  /// No description provided for @aiSetSkillName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get aiSetSkillName;

  /// No description provided for @aiSetSkillNamePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'e.g. Running playlist'**
  String get aiSetSkillNamePlaceholder;

  /// No description provided for @aiSetSkillNameHelp.
  ///
  /// In en, this message translates to:
  /// **'Shown in the “/” list and on messages'**
  String get aiSetSkillNameHelp;

  /// No description provided for @aiSetSkillNameTaken.
  ///
  /// In en, this message translates to:
  /// **'A skill named “{name}” already exists. Pick another name.'**
  String aiSetSkillNameTaken(String name);

  /// No description provided for @aiSetSkillDesc.
  ///
  /// In en, this message translates to:
  /// **'Short description'**
  String get aiSetSkillDesc;

  /// No description provided for @aiSetSkillDescPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'One line: what this skill does'**
  String get aiSetSkillDescPlaceholder;

  /// No description provided for @aiSetSkillDescHelp.
  ///
  /// In en, this message translates to:
  /// **'Second line in the “/” list'**
  String get aiSetSkillDescHelp;

  /// No description provided for @aiSetSkillInsTitle.
  ///
  /// In en, this message translates to:
  /// **'Instructions for the AI'**
  String get aiSetSkillInsTitle;

  /// No description provided for @aiSetSkillInsSectionHint.
  ///
  /// In en, this message translates to:
  /// **'What the AI is told, sent with your message when you pick the skill. Hilody fills variables when sending; if one has no data, nothing is sent and the input says why. No custom variables and no {input}.'**
  String aiSetSkillInsSectionHint(String input);

  /// No description provided for @aiSetSkillIns.
  ///
  /// In en, this message translates to:
  /// **'Instructions'**
  String get aiSetSkillIns;

  /// No description provided for @aiSetSkillInsPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'e.g. When I describe a run, find 10 fast songs in my library…'**
  String get aiSetSkillInsPlaceholder;

  /// No description provided for @aiSetSkillInsHelp.
  ///
  /// In en, this message translates to:
  /// **'Sent with your message when you pick this skill. Hilody fills variables when sending.'**
  String get aiSetSkillInsHelp;

  /// No description provided for @aiSetSkillInputVar.
  ///
  /// In en, this message translates to:
  /// **'{input} works in prompt templates only, not in a skill. You can use: {allowed}'**
  String aiSetSkillInputVar(String input, String allowed);

  /// No description provided for @aiSetSkillGroupOff.
  ///
  /// In en, this message translates to:
  /// **'{names} needs the tool {groups}, which is off. You can still save, but the skill cannot be sent until the tool is on again (skills ignore “{setting}”).'**
  String aiSetSkillGroupOff(String names, String groups, String setting);

  /// No description provided for @aiSetSkillToolsTitle.
  ///
  /// In en, this message translates to:
  /// **'Tools the skill may use'**
  String get aiSetSkillToolsTitle;

  /// No description provided for @aiSetSkillToolsSectionHint.
  ///
  /// In en, this message translates to:
  /// **'This can only narrow: a tool turned off in Settings stays off, and every change still follows the chat permission.'**
  String get aiSetSkillToolsSectionHint;

  /// No description provided for @aiSetSkillToolsAll.
  ///
  /// In en, this message translates to:
  /// **'Every tool that is on'**
  String get aiSetSkillToolsAll;

  /// No description provided for @aiSetSkillToolsAllDesc.
  ///
  /// In en, this message translates to:
  /// **'Follows Settings › AI chat › Tools'**
  String get aiSetSkillToolsAllDesc;

  /// No description provided for @aiSetSkillToolsPick.
  ///
  /// In en, this message translates to:
  /// **'Only the tools chosen below'**
  String get aiSetSkillToolsPick;

  /// No description provided for @aiSetSkillToolsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 tool} other{{count} tools}}'**
  String aiSetSkillToolsCount(int count);

  /// No description provided for @aiSetSkillToolsNone.
  ///
  /// In en, this message translates to:
  /// **'This skill uses no tool'**
  String get aiSetSkillToolsNone;

  /// No description provided for @aiSetSkillToolsGroupLabel.
  ///
  /// In en, this message translates to:
  /// **'Chosen tools'**
  String get aiSetSkillToolsGroupLabel;

  /// No description provided for @aiSetSkillToolRead.
  ///
  /// In en, this message translates to:
  /// **'Read only'**
  String get aiSetSkillToolRead;

  /// No description provided for @aiSetSkillToolWrite.
  ///
  /// In en, this message translates to:
  /// **'Edits data'**
  String get aiSetSkillToolWrite;

  /// No description provided for @aiSetSkillToolOff.
  ///
  /// In en, this message translates to:
  /// **'Off in Settings · the skill cannot use it yet'**
  String get aiSetSkillToolOff;

  /// No description provided for @aiSetSkillToolPart.
  ///
  /// In en, this message translates to:
  /// **'{chosen} / {total} tools'**
  String aiSetSkillToolPart(int chosen, int total);

  /// No description provided for @aiSetSkillToolUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not in Hilody'**
  String get aiSetSkillToolUnknown;

  /// No description provided for @aiSetSkillToolRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from the skill'**
  String aiSetSkillToolRemove(String name);

  /// No description provided for @aiSetSkillToolsDamaged.
  ///
  /// In en, this message translates to:
  /// **'The stored tool list of this skill is damaged, so the skill uses no tool. Choose again, then Save.'**
  String get aiSetSkillToolsDamaged;

  /// No description provided for @aiSetSkillToolsTooMany.
  ///
  /// In en, this message translates to:
  /// **'At most {max} tool names. Remove some to save.'**
  String aiSetSkillToolsTooMany(int max);

  /// No description provided for @aiSetSkillDeleteRow.
  ///
  /// In en, this message translates to:
  /// **'Delete skill'**
  String get aiSetSkillDeleteRow;

  /// No description provided for @aiSetSkillCopySuffix.
  ///
  /// In en, this message translates to:
  /// **'(copy)'**
  String get aiSetSkillCopySuffix;

  /// No description provided for @aiSetSkillSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved “{name}” · type “/” in the chat to use it'**
  String aiSetSkillSaved(String name);

  /// No description provided for @aiSetSkillDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'The changes to this skill are not saved.'**
  String get aiSetSkillDiscardBody;

  /// No description provided for @aiSetSkillSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The skill could not be saved'**
  String get aiSetSkillSaveFailed;

  /// No description provided for @aiSetSkillGone.
  ///
  /// In en, this message translates to:
  /// **'This skill was deleted somewhere else. Use “Duplicate” to save what you typed as a new skill.'**
  String get aiSetSkillGone;

  /// No description provided for @aiSetSkillReloadBody.
  ///
  /// In en, this message translates to:
  /// **'Loading the stored skill drops what you changed.'**
  String get aiSetSkillReloadBody;

  /// No description provided for @aiSetSkillReload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get aiSetSkillReload;

  /// No description provided for @aiSetSkillReloadKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get aiSetSkillReloadKeep;

  /// No description provided for @aiSetSkillImport.
  ///
  /// In en, this message translates to:
  /// **'Import from a file (.md, .zip)…'**
  String get aiSetSkillImport;

  /// No description provided for @aiSetSkillImpFileType.
  ///
  /// In en, this message translates to:
  /// **'Skill files'**
  String get aiSetSkillImpFileType;

  /// No description provided for @aiSetSkillImpTitle.
  ///
  /// In en, this message translates to:
  /// **'Import the skill “{name}”?'**
  String aiSetSkillImpTitle(String name);

  /// No description provided for @aiSetSkillImpFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get aiSetSkillImpFile;

  /// No description provided for @aiSetSkillImpDesc.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get aiSetSkillImpDesc;

  /// No description provided for @aiSetSkillImpNoDesc.
  ///
  /// In en, this message translates to:
  /// **'No description'**
  String get aiSetSkillImpNoDesc;

  /// No description provided for @aiSetSkillImpCut.
  ///
  /// In en, this message translates to:
  /// **'The description in the file is longer than 1,024 characters, so it was cut.'**
  String get aiSetSkillImpCut;

  /// No description provided for @aiSetSkillImpInsBox.
  ///
  /// In en, this message translates to:
  /// **'Skill instructions'**
  String get aiSetSkillImpInsBox;

  /// No description provided for @aiSetSkillImpIns.
  ///
  /// In en, this message translates to:
  /// **'Instructions'**
  String get aiSetSkillImpIns;

  /// No description provided for @aiSetSkillImpVars.
  ///
  /// In en, this message translates to:
  /// **'Variables in the instructions'**
  String get aiSetSkillImpVars;

  /// No description provided for @aiSetSkillImpNoVars.
  ///
  /// In en, this message translates to:
  /// **'No variables'**
  String get aiSetSkillImpNoVars;

  /// No description provided for @aiSetSkillImpVarOff.
  ///
  /// In en, this message translates to:
  /// **'tool is off'**
  String get aiSetSkillImpVarOff;

  /// No description provided for @aiSetSkillImpVarBad.
  ///
  /// In en, this message translates to:
  /// **'not in Hilody: the skill is imported with a broken variable'**
  String get aiSetSkillImpVarBad;

  /// No description provided for @aiSetSkillImpVarInput.
  ///
  /// In en, this message translates to:
  /// **'works in prompt templates only: the skill is imported with a broken variable'**
  String get aiSetSkillImpVarInput;

  /// No description provided for @aiSetSkillImpTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get aiSetSkillImpTools;

  /// No description provided for @aiSetSkillImpAllTools.
  ///
  /// In en, this message translates to:
  /// **'Every tool that is on (the file has no allowed-tools line)'**
  String get aiSetSkillImpAllTools;

  /// No description provided for @aiSetSkillImpUnknownCount.
  ///
  /// In en, this message translates to:
  /// **'{count} names not in Hilody'**
  String aiSetSkillImpUnknownCount(int count);

  /// No description provided for @aiSetSkillImpUnknownTools.
  ///
  /// In en, this message translates to:
  /// **'{names} · not in Hilody'**
  String aiSetSkillImpUnknownTools(String names);

  /// No description provided for @aiSetSkillImpNoTool.
  ///
  /// In en, this message translates to:
  /// **'This skill cannot use any tool yet. Choose tools in the editor.'**
  String get aiSetSkillImpNoTool;

  /// No description provided for @aiSetSkillImpRenamed.
  ///
  /// In en, this message translates to:
  /// **'A skill named “{name}” already exists, so the name got “{suffix}”.'**
  String aiSetSkillImpRenamed(String name, String suffix);

  /// No description provided for @aiSetSkillImpInvisible.
  ///
  /// In en, this message translates to:
  /// **'Hidden characters in the file were removed.'**
  String get aiSetSkillImpInvisible;

  /// No description provided for @aiSetSkillImpNote.
  ///
  /// In en, this message translates to:
  /// **'Instructions only tell the AI what to do; every change still follows the chat permission.'**
  String get aiSetSkillImpNote;

  /// No description provided for @aiSetSkillImpConfirm.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get aiSetSkillImpConfirm;

  /// No description provided for @aiSetSkillImpDone.
  ///
  /// In en, this message translates to:
  /// **'Imported “{name}”'**
  String aiSetSkillImpDone(String name);

  /// No description provided for @aiSetSkillImpErrTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not import the skill'**
  String get aiSetSkillImpErrTitle;

  /// No description provided for @aiSetSkillImpErrNotMd.
  ///
  /// In en, this message translates to:
  /// **'“{file}” is not an .md or .zip file.'**
  String aiSetSkillImpErrNotMd(String file);

  /// No description provided for @aiSetSkillImpErrRead.
  ///
  /// In en, this message translates to:
  /// **'Could not read “{file}”.'**
  String aiSetSkillImpErrRead(String file);

  /// No description provided for @aiSetSkillImpErrBig.
  ///
  /// In en, this message translates to:
  /// **'“{file}” is larger than 64 KB, so Hilody does not read it.'**
  String aiSetSkillImpErrBig(String file);

  /// No description provided for @aiSetSkillImpIgnored.
  ///
  /// In en, this message translates to:
  /// **'The zip holds {count, plural, one{{count} other file} other{{count} other files}}. Hilody reads only SKILL.md, so nothing else is imported.'**
  String aiSetSkillImpIgnored(int count);

  /// No description provided for @aiSetSkillImpErrCode.
  ///
  /// In en, this message translates to:
  /// **'“{file}” holds code ({entry}). A skill is only instructions and runs no code. If this is a plugin, install it in Settings › Plugins.'**
  String aiSetSkillImpErrCode(String file, String entry);

  /// No description provided for @aiSetSkillImpErrNoMd.
  ///
  /// In en, this message translates to:
  /// **'“{file}” has no SKILL.md at the top or in a single folder.'**
  String aiSetSkillImpErrNoMd(String file);

  /// No description provided for @aiSetSkillImpErrZipBig.
  ///
  /// In en, this message translates to:
  /// **'“{file}” is too large: at most 1 MB, and SKILL.md at most 64 KB.'**
  String aiSetSkillImpErrZipBig(String file);

  /// No description provided for @aiSetSkillImpErrZip.
  ///
  /// In en, this message translates to:
  /// **'Could not read the zip “{file}”.'**
  String aiSetSkillImpErrZip(String file);

  /// No description provided for @aiSetSkillImpErrUtf8.
  ///
  /// In en, this message translates to:
  /// **'“{file}” is not UTF-8 text, so Hilody cannot read it.'**
  String aiSetSkillImpErrUtf8(String file);

  /// No description provided for @aiSetSkillImpErrFront.
  ///
  /// In en, this message translates to:
  /// **'“{file}” does not have the header of a SKILL.md file: two “---” lines with name and description between them.'**
  String aiSetSkillImpErrFront(String file);

  /// No description provided for @aiSetSkillImpErrLine.
  ///
  /// In en, this message translates to:
  /// **'The header of “{file}” cannot be read (line {line}).'**
  String aiSetSkillImpErrLine(String file, int line);

  /// No description provided for @aiSetSkillImpErrMissing.
  ///
  /// In en, this message translates to:
  /// **'“{file}” has no name or description in its header.'**
  String aiSetSkillImpErrMissing(String file);

  /// No description provided for @aiSetSkillImpErrEmpty.
  ///
  /// In en, this message translates to:
  /// **'“{file}” has no instructions.'**
  String aiSetSkillImpErrEmpty(String file);

  /// No description provided for @aiSetSkillImpErrLong.
  ///
  /// In en, this message translates to:
  /// **'The instructions in the file are {count} characters long, over the limit of 8,000 characters for a skill. Shorten the file, then import it again.'**
  String aiSetSkillImpErrLong(String count);

  /// No description provided for @aiSetSkillImpErrTaken.
  ///
  /// In en, this message translates to:
  /// **'A skill with this name was added meanwhile. Import the file again.'**
  String get aiSetSkillImpErrTaken;

  /// No description provided for @aiSetSkillImpErrPicker.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file dialog.'**
  String get aiSetSkillImpErrPicker;

  /// No description provided for @aiSetSkillImpErrOther.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. The skill was not imported.'**
  String get aiSetSkillImpErrOther;

  /// No description provided for @aiSetSkillExport.
  ///
  /// In en, this message translates to:
  /// **'Export to a file…'**
  String get aiSetSkillExport;

  /// No description provided for @aiSetSkillExpReplaceTitle.
  ///
  /// In en, this message translates to:
  /// **'Replace “{name}”?'**
  String aiSetSkillExpReplaceTitle(String name);

  /// No description provided for @aiSetSkillExpReplaceBody.
  ///
  /// In en, this message translates to:
  /// **'This file is already in the folder you chose. Its old content will be lost.'**
  String get aiSetSkillExpReplaceBody;

  /// No description provided for @aiSetSkillExpReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get aiSetSkillExpReplace;

  /// No description provided for @aiSetSkillExpDone.
  ///
  /// In en, this message translates to:
  /// **'Exported “{name}”'**
  String aiSetSkillExpDone(String name);

  /// No description provided for @aiSetSkillExpErrWrite.
  ///
  /// In en, this message translates to:
  /// **'Could not export “{name}”: cannot write to this folder'**
  String aiSetSkillExpErrWrite(String name);

  /// No description provided for @aiSetSkillExpErrPicker.
  ///
  /// In en, this message translates to:
  /// **'Could not export “{name}”: the file dialog did not open'**
  String aiSetSkillExpErrPicker(String name);

  /// No description provided for @aiSetSkillExpErrTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not export the skill'**
  String get aiSetSkillExpErrTitle;

  /// No description provided for @aiSetSkillExpErrOther.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. “{name}” was not exported.'**
  String aiSetSkillExpErrOther(String name);

  /// No description provided for @aiSetStoreByline.
  ///
  /// In en, this message translates to:
  /// **'version {version}'**
  String aiSetStoreByline(int version);

  /// No description provided for @aiSetStoreFrom.
  ///
  /// In en, this message translates to:
  /// **'From {repository}'**
  String aiSetStoreFrom(String repository);

  /// No description provided for @aiSetStoreToolsTitle.
  ///
  /// In en, this message translates to:
  /// **'Tools it uses'**
  String get aiSetStoreToolsTitle;

  /// No description provided for @aiSetStoreToolOnline.
  ///
  /// In en, this message translates to:
  /// **'Read only · sends search words to your enabled music sources'**
  String get aiSetStoreToolOnline;

  /// No description provided for @aiSetStoreDataTitle.
  ///
  /// In en, this message translates to:
  /// **'Data sent along'**
  String get aiSetStoreDataTitle;

  /// No description provided for @aiSetStoreShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get aiSetStoreShowAll;

  /// No description provided for @aiSetStoreFoot.
  ///
  /// In en, this message translates to:
  /// **'The author’s words, sent with your message when you pick this skill. Every change still follows the conversation’s permissions.'**
  String get aiSetStoreFoot;

  /// No description provided for @aiSetStoreInstall.
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get aiSetStoreInstall;

  /// No description provided for @aiSetStoreInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get aiSetStoreInstalling;

  /// No description provided for @aiSetStoreUpdating.
  ///
  /// In en, this message translates to:
  /// **'Updating…'**
  String get aiSetStoreUpdating;

  /// No description provided for @aiSetStoreLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading the skill'**
  String get aiSetStoreLoading;

  /// No description provided for @aiSetStoreLoadNetwork.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t download the skill’s instructions.'**
  String get aiSetStoreLoadNetwork;

  /// No description provided for @aiSetStoreLoadFile.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t get the right skill file from this repository. Try again later, or tell the publisher.'**
  String get aiSetStoreLoadFile;

  /// No description provided for @aiSetStoreLoadUnusable.
  ///
  /// In en, this message translates to:
  /// **'Hilody can’t use this skill. It may need a newer Hilody, or the file is broken.'**
  String get aiSetStoreLoadUnusable;

  /// No description provided for @aiSetStoreLoadStorage.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on this device, so the skill couldn’t be read.'**
  String get aiSetStoreLoadStorage;

  /// No description provided for @aiSetStoreSlash.
  ///
  /// In en, this message translates to:
  /// **'Use in chat'**
  String get aiSetStoreSlash;

  /// No description provided for @aiSetStoreRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove skill'**
  String get aiSetStoreRemove;

  /// No description provided for @aiSetStoreCopy.
  ///
  /// In en, this message translates to:
  /// **'Make a copy to edit'**
  String get aiSetStoreCopy;

  /// No description provided for @aiSetStoreRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove “{name}”?'**
  String aiSetStoreRemoveTitle(String name);

  /// No description provided for @aiSetStoreRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'The skill is deleted from this device. Messages that used it still show its name; copies you made to edit are kept.'**
  String get aiSetStoreRemoveBody;

  /// No description provided for @aiSetStoreRemoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get aiSetStoreRemoveConfirm;

  /// No description provided for @aiSetStoreReviewTitle.
  ///
  /// In en, this message translates to:
  /// **'The new version changes:'**
  String get aiSetStoreReviewTitle;

  /// No description provided for @aiSetStoreReviewTools.
  ///
  /// In en, this message translates to:
  /// **'Uses more tools: {items}'**
  String aiSetStoreReviewTools(String items);

  /// No description provided for @aiSetStoreReviewData.
  ///
  /// In en, this message translates to:
  /// **'Sends more data: {items}'**
  String aiSetStoreReviewData(String items);

  /// No description provided for @aiSetStoreReviewInstructions.
  ///
  /// In en, this message translates to:
  /// **'The instructions for the AI changed.'**
  String get aiSetStoreReviewInstructions;

  /// No description provided for @aiSetStoreReviewMore.
  ///
  /// In en, this message translates to:
  /// **'and {count} more'**
  String aiSetStoreReviewMore(int count);

  /// No description provided for @aiSetStoreInstalled.
  ///
  /// In en, this message translates to:
  /// **'Installed “{name}” · type “/” in chat to use it'**
  String aiSetStoreInstalled(String name);

  /// No description provided for @aiSetStoreUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated “{name}”.'**
  String aiSetStoreUpdated(String name);

  /// No description provided for @aiSetStoreRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed “{name}”.'**
  String aiSetStoreRemoved(String name);

  /// No description provided for @aiSetStoreUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t update “{name}”: {reason}'**
  String aiSetStoreUpdateFailed(String name, String reason);

  /// No description provided for @aiSetStoreReasonFile.
  ///
  /// In en, this message translates to:
  /// **'couldn’t get the right file from the repository'**
  String get aiSetStoreReasonFile;

  /// No description provided for @aiSetStoreReasonUnusable.
  ///
  /// In en, this message translates to:
  /// **'Hilody can’t use this new version'**
  String get aiSetStoreReasonUnusable;

  /// No description provided for @aiSetStoreInstallFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t install “{name}”: couldn’t save'**
  String aiSetStoreInstallFailed(String name);

  /// No description provided for @aiSetStoreRemoveFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t remove “{name}”.'**
  String aiSetStoreRemoveFailed(String name);

  /// No description provided for @aiSetStoreGone.
  ///
  /// In en, this message translates to:
  /// **'“{name}” just changed or is no longer there.'**
  String aiSetStoreGone(String name);

  /// No description provided for @aiSetStoreLatest.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is already the latest version.'**
  String aiSetStoreLatest(String name);

  /// No description provided for @aiSetStoreTitle.
  ///
  /// In en, this message translates to:
  /// **'Skill store'**
  String get aiSetStoreTitle;

  /// No description provided for @aiSetStoreSection.
  ///
  /// In en, this message translates to:
  /// **'From the store'**
  String get aiSetStoreSection;

  /// No description provided for @aiSetStoreButton.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get aiSetStoreButton;

  /// No description provided for @aiSetStoreSectionEmpty.
  ///
  /// In en, this message translates to:
  /// **'No skills installed from the store.'**
  String get aiSetStoreSectionEmpty;

  /// No description provided for @aiSetStoreRowNew.
  ///
  /// In en, this message translates to:
  /// **'New version'**
  String get aiSetStoreRowNew;

  /// No description provided for @aiSetStoreSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search name, description, author'**
  String get aiSetStoreSearchHint;

  /// No description provided for @aiSetStoreNewer.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 skill needs a newer Hilody} other{{count} skills need a newer Hilody}}'**
  String aiSetStoreNewer(int count);

  /// No description provided for @aiSetStoreNote.
  ///
  /// In en, this message translates to:
  /// **'A skill is only instructions for the AI and runs no code. Every change still follows the permissions of the chat.'**
  String get aiSetStoreNote;

  /// No description provided for @aiSetStoreNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No matching skills.'**
  String get aiSetStoreNoMatch;

  /// No description provided for @aiSetStoreOffline.
  ///
  /// In en, this message translates to:
  /// **'No network. Showing installed skills only.'**
  String get aiSetStoreOffline;

  /// No description provided for @aiSetStoreListFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the skill list.'**
  String get aiSetStoreListFailed;

  /// No description provided for @aiSetStoreFilterTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get aiSetStoreFilterTools;

  /// No description provided for @aiSetStoreShowing.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Showing 1 skill} other{Showing {count} skills}}'**
  String aiSetStoreShowing(int count);

  /// No description provided for @aiSetStoreNoRepoWithSkills.
  ///
  /// In en, this message translates to:
  /// **'No repository has skills yet'**
  String get aiSetStoreNoRepoWithSkills;

  /// No description provided for @aiSetStoreNoRepoBody.
  ///
  /// In en, this message translates to:
  /// **'Skills come from repositories: lists of skills published by their makers. Add a repository you trust.'**
  String get aiSetStoreNoRepoBody;

  /// No description provided for @aiSetStoreNoRepoBodySuggest.
  ///
  /// In en, this message translates to:
  /// **'Skills come from repositories: lists of skills published by their makers. Add a repository you trust, or add the suggestion below.'**
  String get aiSetStoreNoRepoBodySuggest;

  /// No description provided for @aiSetStoreReposFooter.
  ///
  /// In en, this message translates to:
  /// **'This page is shared with the plugin store and the skin store. Removing a repository keeps everything installed from it, but it gets no more updates.'**
  String get aiSetStoreReposFooter;

  /// No description provided for @aiSetStoreAllDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Updated 1 skill} other{Updated {count} skills}}'**
  String aiSetStoreAllDone(int count);

  /// No description provided for @aiSetStoreAllDoneAlone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Updated 1 skill.} other{Updated {count} skills.}}'**
  String aiSetStoreAllDoneAlone(int count);

  /// No description provided for @aiSetStoreAllReview.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 needs review before updating} other{{count} need review before updating}}'**
  String aiSetStoreAllReview(int count);

  /// No description provided for @aiSetStoreAllFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 skill failed} other{{count} skills failed}}'**
  String aiSetStoreAllFailed(int count);

  /// No description provided for @onlineTitle.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get onlineTitle;

  /// No description provided for @onlineSearchTooltip.
  ///
  /// In en, this message translates to:
  /// **'Search {source} or paste a link'**
  String onlineSearchTooltip(String source);

  /// No description provided for @onlineNoSourceTitle.
  ///
  /// In en, this message translates to:
  /// **'No online sources yet.'**
  String get onlineNoSourceTitle;

  /// No description provided for @onlineNoSourceMessage.
  ///
  /// In en, this message translates to:
  /// **'Install a music source plugin to search and play music online.'**
  String get onlineNoSourceMessage;

  /// No description provided for @onlineAddSource.
  ///
  /// In en, this message translates to:
  /// **'Add a music source'**
  String get onlineAddSource;

  /// No description provided for @onlineOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'No network.'**
  String get onlineOfflineTitle;

  /// No description provided for @onlineOfflineMessage.
  ///
  /// In en, this message translates to:
  /// **'Online needs a network. Music on this device still plays from Library.'**
  String get onlineOfflineMessage;

  /// No description provided for @onlineRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get onlineRetry;

  /// No description provided for @onlineRetryIn.
  ///
  /// In en, this message translates to:
  /// **'Retry in {time}'**
  String onlineRetryIn(String time);

  /// No description provided for @onlineServerDownTitle.
  ///
  /// In en, this message translates to:
  /// **'Could not reach {source}.'**
  String onlineServerDownTitle(String source);

  /// No description provided for @onlineServerDownMessage.
  ///
  /// In en, this message translates to:
  /// **'The source\'s server is not answering. Try again in a few minutes.'**
  String get onlineServerDownMessage;

  /// No description provided for @onlineInsecureTitle.
  ///
  /// In en, this message translates to:
  /// **'No secure connection to {source}.'**
  String onlineInsecureTitle(String source);

  /// No description provided for @onlineInsecureMessage.
  ///
  /// In en, this message translates to:
  /// **'The source\'s server could not be verified. Try again later.'**
  String get onlineInsecureMessage;

  /// No description provided for @onlineBusyTitle.
  ///
  /// In en, this message translates to:
  /// **'{source} is busy.'**
  String onlineBusyTitle(String source);

  /// No description provided for @onlineBusyMessage.
  ///
  /// In en, this message translates to:
  /// **'The source is doing something else, such as opening a song. Try again.'**
  String get onlineBusyMessage;

  /// No description provided for @onlineNeedsConfigTitle.
  ///
  /// In en, this message translates to:
  /// **'Needs setting up: {field}'**
  String onlineNeedsConfigTitle(String field);

  /// No description provided for @onlineNeedsConfigMessage.
  ///
  /// In en, this message translates to:
  /// **'{source} needs this field before it can load anything.'**
  String onlineNeedsConfigMessage(String source);

  /// No description provided for @onlineAuthRefusedMessage.
  ///
  /// In en, this message translates to:
  /// **'{source} did not accept the saved sign-in or key. Open the plugin page to fix it.'**
  String onlineAuthRefusedMessage(String source);

  /// No description provided for @onlineOpenPluginSettings.
  ///
  /// In en, this message translates to:
  /// **'Open plugin settings'**
  String get onlineOpenPluginSettings;

  /// No description provided for @onlineRateLimitedTitle.
  ///
  /// In en, this message translates to:
  /// **'Paused for {length}: the server reported too many requests (429)'**
  String onlineRateLimitedTitle(String length);

  /// No description provided for @onlineRateLimitedMessage.
  ///
  /// In en, this message translates to:
  /// **'Showing what was loaded before.'**
  String get onlineRateLimitedMessage;

  /// No description provided for @onlineInvalidDataTitle.
  ///
  /// In en, this message translates to:
  /// **'{source} returned data Hilody cannot read'**
  String onlineInvalidDataTitle(String source);

  /// No description provided for @onlineInvalidDataMessage.
  ///
  /// In en, this message translates to:
  /// **'The source\'s site may have changed. A plugin update usually fixes this.'**
  String get onlineInvalidDataMessage;

  /// No description provided for @onlineCheckUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get onlineCheckUpdates;

  /// No description provided for @onlineSearchPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Search {source}'**
  String onlineSearchPlaceholder(String source);

  /// No description provided for @onlineSearchFieldLabel.
  ///
  /// In en, this message translates to:
  /// **'Search online'**
  String get onlineSearchFieldLabel;

  /// No description provided for @onlineClearText.
  ///
  /// In en, this message translates to:
  /// **'Clear text'**
  String get onlineClearText;

  /// No description provided for @onlineClearTextEsc.
  ///
  /// In en, this message translates to:
  /// **'Clear text (Esc)'**
  String get onlineClearTextEsc;

  /// No description provided for @onlineRecentTitle.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get onlineRecentTitle;

  /// No description provided for @onlineRecentEmpty.
  ///
  /// In en, this message translates to:
  /// **'Search {source}.'**
  String onlineRecentEmpty(String source);

  /// No description provided for @onlineRecentFillTooltip.
  ///
  /// In en, this message translates to:
  /// **'Fill the search box'**
  String get onlineRecentFillTooltip;

  /// No description provided for @onlineRecentFillLabel.
  ///
  /// In en, this message translates to:
  /// **'Fill “{query}” into the search box'**
  String onlineRecentFillLabel(String query);

  /// No description provided for @onlineRecentRemoveTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove from history'**
  String get onlineRecentRemoveTooltip;

  /// No description provided for @onlineRecentRemoveLabel.
  ///
  /// In en, this message translates to:
  /// **'Remove “{query}” from history'**
  String onlineRecentRemoveLabel(String query);

  /// No description provided for @onlineRecentRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed “{query}” from search history'**
  String onlineRecentRemoved(String query);

  /// No description provided for @onlineEnterToSearch.
  ///
  /// In en, this message translates to:
  /// **'Press Enter to search'**
  String get onlineEnterToSearch;

  /// No description provided for @onlineClearAll.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get onlineClearAll;

  /// No description provided for @onlineClearAllTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear all recent searches?'**
  String get onlineClearAllTitle;

  /// No description provided for @onlineClearAllBody.
  ///
  /// In en, this message translates to:
  /// **'The search history on this device will be deleted.'**
  String get onlineClearAllBody;

  /// No description provided for @onlineResultsTitle.
  ///
  /// In en, this message translates to:
  /// **'Results for “{query}”'**
  String onlineResultsTitle(String query);

  /// No description provided for @onlineTopResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Top result'**
  String get onlineTopResultTitle;

  /// No description provided for @onlineKindSong.
  ///
  /// In en, this message translates to:
  /// **'Song'**
  String get onlineKindSong;

  /// No description provided for @onlineKindAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get onlineKindAlbum;

  /// No description provided for @onlineKindPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get onlineKindPlaylist;

  /// No description provided for @onlineKindArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get onlineKindArtist;

  /// No description provided for @onlinePlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get onlinePlay;

  /// No description provided for @onlineLoadingMore.
  ///
  /// In en, this message translates to:
  /// **'Loading more…'**
  String get onlineLoadingMore;

  /// No description provided for @onlineNoResults.
  ///
  /// In en, this message translates to:
  /// **'{source} has no results for “{query}”.'**
  String onlineNoResults(String source, String query);

  /// No description provided for @onlineNoResultsHint.
  ///
  /// In en, this message translates to:
  /// **'Try other keywords, or search another source.'**
  String get onlineNoResultsHint;

  /// No description provided for @onlineLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get onlineLoading;

  /// No description provided for @onlineRateLimitedNoTime.
  ///
  /// In en, this message translates to:
  /// **'The server reported too many requests (429)'**
  String get onlineRateLimitedNoTime;

  /// No description provided for @onlineRateMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute} other{{count} minutes}}'**
  String onlineRateMinutes(int count);

  /// No description provided for @onlineRateSeconds.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 second} other{{count} seconds}}'**
  String onlineRateSeconds(int count);

  /// No description provided for @onlineRetryReady.
  ///
  /// In en, this message translates to:
  /// **'You can retry now'**
  String get onlineRetryReady;

  /// No description provided for @onlineSourcesTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get onlineSourcesTitle;

  /// No description provided for @onlineSourcesCount.
  ///
  /// In en, this message translates to:
  /// **'· {count}'**
  String onlineSourcesCount(int count);

  /// No description provided for @onlineSourcesStore.
  ///
  /// In en, this message translates to:
  /// **'Open plugin store'**
  String get onlineSourcesStore;

  /// No description provided for @onlineSourcesClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get onlineSourcesClose;

  /// No description provided for @onlineSourcesFilterHint.
  ///
  /// In en, this message translates to:
  /// **'Search plugins'**
  String get onlineSourcesFilterHint;

  /// No description provided for @onlineSourcesChips.
  ///
  /// In en, this message translates to:
  /// **'Plugin type'**
  String get onlineSourcesChips;

  /// No description provided for @onlineSourcesChipMusic.
  ///
  /// In en, this message translates to:
  /// **'Music sources'**
  String get onlineSourcesChipMusic;

  /// No description provided for @onlineSourcesChipCloud.
  ///
  /// In en, this message translates to:
  /// **'Cloud'**
  String get onlineSourcesChipCloud;

  /// No description provided for @onlineSourcesInUse.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get onlineSourcesInUse;

  /// No description provided for @onlineSourcesUsedToday.
  ///
  /// In en, this message translates to:
  /// **'Used today'**
  String get onlineSourcesUsedToday;

  /// No description provided for @onlineSourcesUsedYesterday.
  ///
  /// In en, this message translates to:
  /// **'Used yesterday'**
  String get onlineSourcesUsedYesterday;

  /// No description provided for @onlineSourcesUsedDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, other{Used {n} days ago}}'**
  String onlineSourcesUsedDaysAgo(int n);

  /// No description provided for @onlineSourcesCapHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get onlineSourcesCapHome;

  /// No description provided for @onlineSourcesCapGenre.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get onlineSourcesCapGenre;

  /// No description provided for @onlineSourcesCapSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get onlineSourcesCapSearch;

  /// No description provided for @onlineSourcesCapLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get onlineSourcesCapLink;

  /// No description provided for @onlineSourcesCapSearchLink.
  ///
  /// In en, this message translates to:
  /// **'Search and open links only'**
  String get onlineSourcesCapSearchLink;

  /// No description provided for @onlineSourcesCapSearchOnly.
  ///
  /// In en, this message translates to:
  /// **'Search only'**
  String get onlineSourcesCapSearchOnly;

  /// No description provided for @onlineSourcesSettings.
  ///
  /// In en, this message translates to:
  /// **'{name} settings'**
  String onlineSourcesSettings(String name);

  /// No description provided for @onlineSourcesWeb.
  ///
  /// In en, this message translates to:
  /// **'Open website'**
  String get onlineSourcesWeb;

  /// No description provided for @onlineSourcesWebOf.
  ///
  /// In en, this message translates to:
  /// **'Open the website of {name}'**
  String onlineSourcesWebOf(String name);

  /// No description provided for @onlineSourcesSwitchAccount.
  ///
  /// In en, this message translates to:
  /// **'Switch {kind} account'**
  String onlineSourcesSwitchAccount(String kind);

  /// No description provided for @onlineSourcesPin.
  ///
  /// In en, this message translates to:
  /// **'Pin to top'**
  String get onlineSourcesPin;

  /// No description provided for @onlineSourcesMenuPin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get onlineSourcesMenuPin;

  /// No description provided for @onlineSourcesUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get onlineSourcesUnpin;

  /// No description provided for @onlineSourcesLockedHint.
  ///
  /// In en, this message translates to:
  /// **'Needs Hilody Pro'**
  String get onlineSourcesLockedHint;

  /// No description provided for @onlineSourcesViewOnly.
  ///
  /// In en, this message translates to:
  /// **'view only'**
  String get onlineSourcesViewOnly;

  /// No description provided for @onlineSourcesFreeLineViewOnly.
  ///
  /// In en, this message translates to:
  /// **'The Free version uses {limit} music sources, not counting view-only ones. Pro has no limit.'**
  String onlineSourcesFreeLineViewOnly(int limit);

  /// No description provided for @onlineSourcesFreeLine.
  ///
  /// In en, this message translates to:
  /// **'The Free version uses {limit} music sources. Pro has no limit.'**
  String onlineSourcesFreeLine(int limit);

  /// No description provided for @onlineSourcesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No music sources yet.'**
  String get onlineSourcesEmpty;

  /// No description provided for @onlineSourcesNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No source matches “{query}”.'**
  String onlineSourcesNoMatch(String query);

  /// No description provided for @onlineSourcesCloudNoMatch.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches “{query}”.'**
  String onlineSourcesCloudNoMatch(String query);

  /// No description provided for @onlineSourcesSoon.
  ///
  /// In en, this message translates to:
  /// **'{desc} · Coming soon'**
  String onlineSourcesSoon(String desc);

  /// No description provided for @onlineSourcesCloudDrive.
  ///
  /// In en, this message translates to:
  /// **'Google Drive'**
  String get onlineSourcesCloudDrive;

  /// No description provided for @onlineSourcesCloudDriveDesc.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google'**
  String get onlineSourcesCloudDriveDesc;

  /// No description provided for @onlineSourcesCloudDropbox.
  ///
  /// In en, this message translates to:
  /// **'Dropbox'**
  String get onlineSourcesCloudDropbox;

  /// No description provided for @onlineSourcesCloudDropboxDesc.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Dropbox'**
  String get onlineSourcesCloudDropboxDesc;

  /// No description provided for @onlineSourcesCloudOnedrive.
  ///
  /// In en, this message translates to:
  /// **'OneDrive'**
  String get onlineSourcesCloudOnedrive;

  /// No description provided for @onlineSourcesCloudOnedriveDesc.
  ///
  /// In en, this message translates to:
  /// **'Sign in with Microsoft'**
  String get onlineSourcesCloudOnedriveDesc;

  /// No description provided for @onlineSourcesButton.
  ///
  /// In en, this message translates to:
  /// **'Plugin: {source}'**
  String onlineSourcesButton(String source);

  /// No description provided for @onlineSourcesButtonNone.
  ///
  /// In en, this message translates to:
  /// **'Plugin: no source yet'**
  String get onlineSourcesButtonNone;

  /// No description provided for @onlineDiscoverTab.
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get onlineDiscoverTab;

  /// No description provided for @onlineTabFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load “{tab}”.'**
  String onlineTabFailedTitle(String tab);

  /// No description provided for @onlineTabFailedMessage.
  ///
  /// In en, this message translates to:
  /// **'{source} did not answer for this tab. The other tabs still work.'**
  String onlineTabFailedMessage(String source);

  /// No description provided for @onlineTabRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t refresh “{tab}”.'**
  String onlineTabRefreshFailed(String tab);

  /// No description provided for @onlineNextPageFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load the next page.'**
  String get onlineNextPageFailed;

  /// No description provided for @onlineSectionFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load “{section}”.'**
  String onlineSectionFailedTitle(String section);

  /// No description provided for @onlineSectionFailedUntitled.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load this section.'**
  String get onlineSectionFailedUntitled;

  /// No description provided for @onlineSeeAllOf.
  ///
  /// In en, this message translates to:
  /// **'See all: {title}'**
  String onlineSeeAllOf(String title);

  /// No description provided for @onlineSeeOnlyKind.
  ///
  /// In en, this message translates to:
  /// **'Only {title}'**
  String onlineSeeOnlyKind(String title);

  /// No description provided for @onlineEndOfList.
  ///
  /// In en, this message translates to:
  /// **'End of list'**
  String get onlineEndOfList;

  /// No description provided for @onlineTopSongsTitle.
  ///
  /// In en, this message translates to:
  /// **'Top songs'**
  String get onlineTopSongsTitle;

  /// No description provided for @onlineDetailSongCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String onlineDetailSongCount(int count);

  /// No description provided for @onlineManySongs.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1+ song} other{{count}+ songs}}'**
  String onlineManySongs(int count);

  /// No description provided for @onlineTabEmpty.
  ///
  /// In en, this message translates to:
  /// **'This tab has nothing yet.'**
  String get onlineTabEmpty;

  /// No description provided for @onlineTabsBackTooltip.
  ///
  /// In en, this message translates to:
  /// **'Previous tab'**
  String get onlineTabsBackTooltip;

  /// No description provided for @onlineTabsForwardTooltip.
  ///
  /// In en, this message translates to:
  /// **'Next tab'**
  String get onlineTabsForwardTooltip;

  /// No description provided for @onlineTabsScrollBack.
  ///
  /// In en, this message translates to:
  /// **'Scroll tabs back'**
  String get onlineTabsScrollBack;

  /// No description provided for @onlineTabsScrollForward.
  ///
  /// In en, this message translates to:
  /// **'Scroll tabs forward'**
  String get onlineTabsScrollForward;

  /// No description provided for @onlineAddTo.
  ///
  /// In en, this message translates to:
  /// **'Add to…'**
  String get onlineAddTo;

  /// No description provided for @onlinePageRadio.
  ///
  /// In en, this message translates to:
  /// **'Start radio'**
  String get onlinePageRadio;

  /// No description provided for @onlinePageRadioHint.
  ///
  /// In en, this message translates to:
  /// **'Songs like “{title}” on {source}'**
  String onlinePageRadioHint(String title, String source);

  /// No description provided for @onlineArtistShuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get onlineArtistShuffle;

  /// No description provided for @onlineMenuCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get onlineMenuCopyLink;

  /// No description provided for @onlineMenuLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get onlineMenuLinkCopied;

  /// No description provided for @onlineSourceLine.
  ///
  /// In en, this message translates to:
  /// **'From {source} · {source} plugin'**
  String onlineSourceLine(String source);

  /// No description provided for @onlinePlaysCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 play} other{{count} plays}}'**
  String onlinePlaysCount(int count);

  /// No description provided for @onlineStartRadio.
  ///
  /// In en, this message translates to:
  /// **'Start radio from this song'**
  String get onlineStartRadio;

  /// No description provided for @onlineStartRadioHint.
  ///
  /// In en, this message translates to:
  /// **'Songs like this one on {source}'**
  String onlineStartRadioHint(String source);

  /// No description provided for @onlineAddToQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get onlineAddToQueue;

  /// No description provided for @onlineAddToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get onlineAddToLibrary;

  /// No description provided for @onlineAddToLibrarySavedHint.
  ///
  /// In en, this message translates to:
  /// **'Saved · tap to remove from library'**
  String get onlineAddToLibrarySavedHint;

  /// No description provided for @onlineAddToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Your playlist…'**
  String get onlineAddToPlaylist;

  /// No description provided for @onlineSaveAsNewPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Save as new playlist'**
  String get onlineSaveAsNewPlaylist;

  /// No description provided for @onlineSaveAsPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Save as playlist'**
  String get onlineSaveAsPlaylist;

  /// No description provided for @onlineSaveHint.
  ///
  /// In en, this message translates to:
  /// **'Copy the songs into one of your playlists'**
  String get onlineSaveHint;

  /// No description provided for @onlineFavoriteAdded.
  ///
  /// In en, this message translates to:
  /// **'Added to Favorites'**
  String get onlineFavoriteAdded;

  /// No description provided for @onlineFavoriteRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed from Favorites'**
  String get onlineFavoriteRemoved;

  /// No description provided for @onlineSaveBody.
  ///
  /// In en, this message translates to:
  /// **'Hilody loads every page of “{name}” on {source} before saving.'**
  String onlineSaveBody(String name, String source);

  /// No description provided for @onlineSaveProgress.
  ///
  /// In en, this message translates to:
  /// **'Loading {loaded} / {total} songs'**
  String onlineSaveProgress(int loaded, int total);

  /// No description provided for @onlineSaveProgressUnknown.
  ///
  /// In en, this message translates to:
  /// **'Loading {loaded} songs'**
  String onlineSaveProgressUnknown(int loaded);

  /// No description provided for @onlineSaveStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped at {loaded} / {total} songs'**
  String onlineSaveStopped(int loaded, int total);

  /// No description provided for @onlineSaveStoppedUnknown.
  ///
  /// In en, this message translates to:
  /// **'Stopped at {loaded} songs'**
  String onlineSaveStoppedUnknown(int loaded);

  /// No description provided for @onlineSaveCap.
  ///
  /// In en, this message translates to:
  /// **'The playlist has {total} songs: Hilody saves the first {cap}.'**
  String onlineSaveCap(int total, int cap);

  /// No description provided for @onlineSaveRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Could not load everything: {source} reported too many requests (429). Nothing was saved.'**
  String onlineSaveRateLimited(String source);

  /// No description provided for @onlineSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load everything: {source} did not answer. Nothing was saved.'**
  String onlineSaveFailed(String source);

  /// No description provided for @onlineSaveBarLabel.
  ///
  /// In en, this message translates to:
  /// **'Loading songs'**
  String get onlineSaveBarLabel;

  /// No description provided for @onlineSaveCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get onlineSaveCancel;

  /// No description provided for @onlineSaveClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get onlineSaveClose;

  /// No description provided for @onlineSaveCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled. Nothing was saved.'**
  String get onlineSaveCancelled;

  /// No description provided for @onlineSaveNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing was saved'**
  String get onlineSaveNothing;

  /// No description provided for @onlineAddToLibraryBody.
  ///
  /// In en, this message translates to:
  /// **'Hilody loads every page of “{name}” on {source} before adding to library.'**
  String onlineAddToLibraryBody(String name, String source);

  /// No description provided for @onlineAddToLibraryCap.
  ///
  /// In en, this message translates to:
  /// **'The playlist has {total} songs: Hilody adds the first {cap}.'**
  String onlineAddToLibraryCap(int total, int cap);

  /// No description provided for @onlineAddToLibraryRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Could not load everything: {source} reported too many requests (429). Nothing was added.'**
  String onlineAddToLibraryRateLimited(String source);

  /// No description provided for @onlineAddToLibraryFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load everything: {source} did not answer. Nothing was added.'**
  String onlineAddToLibraryFailed(String source);

  /// No description provided for @onlineAddToLibraryCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled. Nothing was added.'**
  String get onlineAddToLibraryCancelled;

  /// No description provided for @onlineAddToLibraryNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing was added'**
  String get onlineAddToLibraryNothing;

  /// No description provided for @onlineSaveUndone.
  ///
  /// In en, this message translates to:
  /// **'Deleted the playlist you just saved'**
  String get onlineSaveUndone;

  /// No description provided for @onlineSavedCapped.
  ///
  /// In en, this message translates to:
  /// **'Saved the first {cap} songs as playlist “{name}” (up to {cap} songs per save).'**
  String onlineSavedCapped(String name, int cap);

  /// No description provided for @onlineSavedCutShort.
  ///
  /// In en, this message translates to:
  /// **'Saved {count, plural, =1{1 song} other{{count} songs}} to “{name}”. The source has more, but they could not be loaded.'**
  String onlineSavedCutShort(String name, int count);

  /// No description provided for @onlineSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved “{name}” as a playlist ({count, plural, =1{1 song} other{{count} songs}})'**
  String onlineSaved(String name, int count);

  /// No description provided for @onlineSaveFallbackName.
  ///
  /// In en, this message translates to:
  /// **'{kind} · {source}'**
  String onlineSaveFallbackName(String kind, String source);

  /// No description provided for @onlineDetailGone.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is no longer on {source}.'**
  String onlineDetailGone(String name, String source);

  /// No description provided for @onlineDetailRestricted.
  ///
  /// In en, this message translates to:
  /// **'{source} won’t let you open “{name}”.'**
  String onlineDetailRestricted(String name, String source);

  /// No description provided for @onlineLinkRestricted.
  ///
  /// In en, this message translates to:
  /// **'{source} won’t let you open this link.'**
  String onlineLinkRestricted(String source);

  /// No description provided for @onlineRestrictedHint.
  ///
  /// In en, this message translates to:
  /// **'It may be limited by region or a paid plan.'**
  String get onlineRestrictedHint;

  /// No description provided for @onlineDetailLive.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is live now.'**
  String onlineDetailLive(String name);

  /// No description provided for @onlineLinkLive.
  ///
  /// In en, this message translates to:
  /// **'This link is live now.'**
  String get onlineLinkLive;

  /// No description provided for @onlineLiveHint.
  ///
  /// In en, this message translates to:
  /// **'Hilody can’t play live streams yet.'**
  String get onlineLiveHint;

  /// No description provided for @onlineDetailEmpty.
  ///
  /// In en, this message translates to:
  /// **'This page has no content yet.'**
  String get onlineDetailEmpty;

  /// No description provided for @onlineGenresTitle.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get onlineGenresTitle;

  /// No description provided for @onlineFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get onlineFilterAll;

  /// No description provided for @onlineFiltersLabel.
  ///
  /// In en, this message translates to:
  /// **'Filters of {source}'**
  String onlineFiltersLabel(String source);

  /// No description provided for @onlineOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Open link'**
  String get onlineOpenLink;

  /// No description provided for @onlineFromLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'From link'**
  String get onlineFromLinkTitle;

  /// No description provided for @onlineLinkNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No source can open this link.'**
  String get onlineLinkNoMatch;

  /// No description provided for @onlineLinkNoMatchHint.
  ///
  /// In en, this message translates to:
  /// **'Install the music source plugin of that site, then paste the link again.'**
  String get onlineLinkNoMatchHint;

  /// No description provided for @onlineLinkGone.
  ///
  /// In en, this message translates to:
  /// **'This link is no longer on {source}.'**
  String onlineLinkGone(String source);

  /// No description provided for @onlineFindInStore.
  ///
  /// In en, this message translates to:
  /// **'Find in the plugin store'**
  String get onlineFindInStore;

  /// No description provided for @onlineFromLinkLine.
  ///
  /// In en, this message translates to:
  /// **'{source} · {link}'**
  String onlineFromLinkLine(String source, String link);

  /// No description provided for @onlineMenuBarNoFavoriteAll.
  ///
  /// In en, this message translates to:
  /// **'Open the page to like each song'**
  String get onlineMenuBarNoFavoriteAll;

  /// No description provided for @onlinePageBarNoFavoriteAll.
  ///
  /// In en, this message translates to:
  /// **'Tap ♥ on each song on this page'**
  String get onlinePageBarNoFavoriteAll;

  /// No description provided for @onlineMenuBarLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading songs'**
  String get onlineMenuBarLoading;

  /// No description provided for @onlineMatchSkippedUnsure.
  ///
  /// In en, this message translates to:
  /// **'Skipped “{title}”: not sure it\'s the right one'**
  String onlineMatchSkippedUnsure(String title);

  /// No description provided for @onlineMatchSkippedMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Skipped 1 song} other{Skipped {count} songs}}'**
  String onlineMatchSkippedMany(int count);

  /// No description provided for @onlineMatchListStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped: 5 songs in a row couldn\'t be played'**
  String get onlineMatchListStopped;

  /// No description provided for @onlineMatchChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose version'**
  String get onlineMatchChoose;

  /// No description provided for @onlineMatchChange.
  ///
  /// In en, this message translates to:
  /// **'Change version'**
  String get onlineMatchChange;

  /// No description provided for @onlineMatchFinding.
  ///
  /// In en, this message translates to:
  /// **'Looking for a playable version…'**
  String get onlineMatchFinding;

  /// No description provided for @onlineMatchFrom.
  ///
  /// In en, this message translates to:
  /// **'Playing from {source}'**
  String onlineMatchFrom(String source);

  /// No description provided for @onlineMatchFromLibrary.
  ///
  /// In en, this message translates to:
  /// **'Playing from the copy in Library'**
  String get onlineMatchFromLibrary;

  /// No description provided for @onlineMatchUnsure.
  ///
  /// In en, this message translates to:
  /// **'Not sure it\'s the right one · tap to choose'**
  String get onlineMatchUnsure;

  /// No description provided for @onlineMatchNone.
  ///
  /// In en, this message translates to:
  /// **'No playable version found'**
  String get onlineMatchNone;

  /// No description provided for @onlineMatchNoneBody.
  ///
  /// In en, this message translates to:
  /// **'No playable version found at all.'**
  String get onlineMatchNoneBody;

  /// No description provided for @onlineMatchOtherVersions.
  ///
  /// In en, this message translates to:
  /// **'May be another version'**
  String get onlineMatchOtherVersions;

  /// No description provided for @onlineMatchNoPlayerTitle.
  ///
  /// In en, this message translates to:
  /// **'No playing source yet'**
  String get onlineMatchNoPlayerTitle;

  /// No description provided for @onlineMatchNoPlayerBody.
  ///
  /// In en, this message translates to:
  /// **'{source} only shows songs. Add a source that can play them.'**
  String onlineMatchNoPlayerBody(String source);

  /// No description provided for @onlineMatchGetSource.
  ///
  /// In en, this message translates to:
  /// **'Get source'**
  String get onlineMatchGetSource;

  /// No description provided for @onlineMatchLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get onlineMatchLater;

  /// No description provided for @onlineMatchCaptionPick.
  ///
  /// In en, this message translates to:
  /// **'Not sure which one is right. Pick one and Hilody plays it next time.'**
  String get onlineMatchCaptionPick;

  /// No description provided for @onlineMatchCaptionChange.
  ///
  /// In en, this message translates to:
  /// **'Hilody remembers the version you pick for this song.'**
  String get onlineMatchCaptionChange;

  /// No description provided for @onlineMatchCaptionNone.
  ///
  /// In en, this message translates to:
  /// **'Edit the song name and search again, or add a music source.'**
  String get onlineMatchCaptionNone;

  /// No description provided for @onlineMatchSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search another version'**
  String get onlineMatchSearchHint;

  /// No description provided for @onlineMatchSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching {sources}…'**
  String onlineMatchSearching(String sources);

  /// No description provided for @onlineMatchNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'{source} didn\'t answer'**
  String onlineMatchNoAnswer(String source);

  /// No description provided for @onlineMatchNote.
  ///
  /// In en, this message translates to:
  /// **'{source} is only for browsing. Tap a song and Hilody looks for it in your Library and other sources, then plays it.'**
  String onlineMatchNote(String source);

  /// No description provided for @onlineMatchNoteClose.
  ///
  /// In en, this message translates to:
  /// **'Close note'**
  String get onlineMatchNoteClose;

  /// No description provided for @onlineMatchFavoriteAdded.
  ///
  /// In en, this message translates to:
  /// **'Added to Favorites · {from}'**
  String onlineMatchFavoriteAdded(String from);

  /// No description provided for @onlineMatchLibraryCopy.
  ///
  /// In en, this message translates to:
  /// **'the Library copy'**
  String get onlineMatchLibraryCopy;

  /// No description provided for @onlineMatchChooseRow.
  ///
  /// In en, this message translates to:
  /// **'Choose version…'**
  String get onlineMatchChooseRow;

  /// No description provided for @onlineMatchChangeRow.
  ///
  /// In en, this message translates to:
  /// **'Change version…'**
  String get onlineMatchChangeRow;

  /// No description provided for @onlineMatchInUse.
  ///
  /// In en, this message translates to:
  /// **'Using {from}'**
  String onlineMatchInUse(String from);

  /// No description provided for @onlineMatchLookHint.
  ///
  /// In en, this message translates to:
  /// **'Find this song on a source that plays'**
  String get onlineMatchLookHint;

  /// No description provided for @onlineMatchHeadFrom.
  ///
  /// In en, this message translates to:
  /// **'{source} · playing from {from}'**
  String onlineMatchHeadFrom(String source, String from);

  /// No description provided for @onlineMatchTakeLive.
  ///
  /// In en, this message translates to:
  /// **'Live version'**
  String get onlineMatchTakeLive;

  /// No description provided for @onlineOtherSourceRow.
  ///
  /// In en, this message translates to:
  /// **'Listen on another source…'**
  String get onlineOtherSourceRow;

  /// No description provided for @onlineOtherSource.
  ///
  /// In en, this message translates to:
  /// **'Other source'**
  String get onlineOtherSource;

  /// No description provided for @onlineOtherSourceRead.
  ///
  /// In en, this message translates to:
  /// **'Listen on another source'**
  String get onlineOtherSourceRead;

  /// No description provided for @onlineOtherSourceOnce.
  ///
  /// In en, this message translates to:
  /// **'Only changes this play. The original stays as it is.'**
  String get onlineOtherSourceOnce;

  /// No description provided for @onlineOtherSourceNone.
  ///
  /// In en, this message translates to:
  /// **'Not found on other sources.'**
  String get onlineOtherSourceNone;

  /// No description provided for @onlineMatchProgress.
  ///
  /// In en, this message translates to:
  /// **'Checked {done} of {total} songs'**
  String onlineMatchProgress(int done, int total);

  /// No description provided for @onlineMatchBarLabel.
  ///
  /// In en, this message translates to:
  /// **'Looking for playable versions'**
  String get onlineMatchBarLabel;

  /// No description provided for @onlineMatchResting.
  ///
  /// In en, this message translates to:
  /// **'The playing source is limiting searches. Try again later.'**
  String get onlineMatchResting;

  /// No description provided for @onlineMatchSaved.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Saved 1 song.} other{Saved {count} songs.}}'**
  String onlineMatchSaved(int count);

  /// No description provided for @onlineMatchSkipped.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song has no playable version.} other{{count} songs have no playable version.}}'**
  String onlineMatchSkipped(int count);

  /// No description provided for @onlineMatchCapped.
  ///
  /// In en, this message translates to:
  /// **'Only the first {cap} songs were taken.'**
  String onlineMatchCapped(int cap);

  /// No description provided for @onlineMatchBody.
  ///
  /// In en, this message translates to:
  /// **'Hilody looks for a playable version of each song in “{name}”. Songs it can’t find or isn’t sure about are skipped.'**
  String onlineMatchBody(String name);

  /// No description provided for @onlineMatchWaiting.
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{The source asks to wait. Searching again in about 1 minute.} other{The source asks to wait. Searching again in about {minutes} minutes.}}'**
  String onlineMatchWaiting(int minutes);

  /// No description provided for @onlineMatchSourceError.
  ///
  /// In en, this message translates to:
  /// **'The playing source isn’t working. Try again later.'**
  String get onlineMatchSourceError;

  /// No description provided for @onlineMatchSourcesUnread.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read the list of playing sources. Try again later.'**
  String get onlineMatchSourcesUnread;

  /// No description provided for @onlineMatchUnreached.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song couldn’t be searched because of a source error.} other{{count} songs couldn’t be searched because of a source error.}}'**
  String onlineMatchUnreached(int count);

  /// No description provided for @cloudTitle.
  ///
  /// In en, this message translates to:
  /// **'Cloud'**
  String get cloudTitle;

  /// No description provided for @cloudConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect to a server'**
  String get cloudConnect;

  /// No description provided for @cloudChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose your server type.'**
  String get cloudChoose;

  /// No description provided for @cloudAccounts.
  ///
  /// In en, this message translates to:
  /// **'Accounts · {n}'**
  String cloudAccounts(Object n);

  /// No description provided for @cloudEmpty.
  ///
  /// In en, this message translates to:
  /// **'No {kind} accounts yet.'**
  String cloudEmpty(Object kind);

  /// No description provided for @cloudAdd.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get cloudAdd;

  /// No description provided for @cloudEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit account'**
  String get cloudEdit;

  /// No description provided for @cloudOnline.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get cloudOnline;

  /// No description provided for @cloudOffline.
  ///
  /// In en, this message translates to:
  /// **'Can’t connect'**
  String get cloudOffline;

  /// No description provided for @cloudLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get cloudLogin;

  /// No description provided for @cloudLoginHint.
  ///
  /// In en, this message translates to:
  /// **'The server rejected the saved password. Enter your new password below and select Check and save.'**
  String get cloudLoginHint;

  /// No description provided for @cloudReconnect.
  ///
  /// In en, this message translates to:
  /// **'Make sure the server is running and on the same network. Songs in your library will play once you reconnect.'**
  String get cloudReconnect;

  /// No description provided for @cloudKeyringTitle.
  ///
  /// In en, this message translates to:
  /// **'Can’t open this device’s keyring'**
  String get cloudKeyringTitle;

  /// No description provided for @cloudKeyringMessage.
  ///
  /// In en, this message translates to:
  /// **'Hilody couldn’t read the saved sign-in, so it can’t open this account. The account and the songs in your library are still there.'**
  String get cloudKeyringMessage;

  /// No description provided for @cloudKeyringBroken.
  ///
  /// In en, this message translates to:
  /// **'If the keyring is broken for good, sign in again.'**
  String get cloudKeyringBroken;

  /// No description provided for @cloudSignInAgain.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get cloudSignInAgain;

  /// No description provided for @cloudSongs.
  ///
  /// In en, this message translates to:
  /// **'{n} songs'**
  String cloudSongs(Object n);

  /// No description provided for @cloudSynced.
  ///
  /// In en, this message translates to:
  /// **'Synced {time}'**
  String cloudSynced(Object time);

  /// No description provided for @cloudMinutes.
  ///
  /// In en, this message translates to:
  /// **'{n} minutes ago'**
  String cloudMinutes(Object n);

  /// No description provided for @cloudHours.
  ///
  /// In en, this message translates to:
  /// **'{n} hours ago'**
  String cloudHours(Object n);

  /// No description provided for @cloudDays.
  ///
  /// In en, this message translates to:
  /// **'{n} days ago'**
  String cloudDays(Object n);

  /// No description provided for @cloudNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get cloudNow;

  /// No description provided for @cloudListing.
  ///
  /// In en, this message translates to:
  /// **'Listing files'**
  String get cloudListing;

  /// No description provided for @cloudReading.
  ///
  /// In en, this message translates to:
  /// **'Reading tags'**
  String get cloudReading;

  /// No description provided for @cloudPaused.
  ///
  /// In en, this message translates to:
  /// **'Tag reading paused'**
  String get cloudPaused;

  /// No description provided for @cloudStop.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get cloudStop;

  /// No description provided for @cloudResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get cloudResume;

  /// No description provided for @cloudWait.
  ///
  /// In en, this message translates to:
  /// **'Waiting for Wi-Fi to read tags ({songs})'**
  String cloudWait(Object songs);

  /// No description provided for @cloudBusy.
  ///
  /// In en, this message translates to:
  /// **'Server busy, try again later'**
  String get cloudBusy;

  /// No description provided for @cloudNoFolders.
  ///
  /// In en, this message translates to:
  /// **'No folders in the library yet'**
  String get cloudNoFolders;

  /// No description provided for @cloudChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get cloudChecking;

  /// No description provided for @cloudRescan.
  ///
  /// In en, this message translates to:
  /// **'Full rescan'**
  String get cloudRescan;

  /// No description provided for @cloudRescanDetail.
  ///
  /// In en, this message translates to:
  /// **'Use this when Hilody misses music copied directly to the server drive.'**
  String get cloudRescanDetail;

  /// No description provided for @cloudCell.
  ///
  /// In en, this message translates to:
  /// **'Rescan using mobile data?'**
  String get cloudCell;

  /// No description provided for @cloudCellDetail.
  ///
  /// In en, this message translates to:
  /// **'Hilody will list all library folders on {name} (about {n} files). No music will be downloaded.'**
  String cloudCellDetail(Object n, Object name);

  /// No description provided for @cloudWifi.
  ///
  /// In en, this message translates to:
  /// **'Wait for Wi-Fi'**
  String get cloudWifi;

  /// No description provided for @cloudScanNow.
  ///
  /// In en, this message translates to:
  /// **'Scan now'**
  String get cloudScanNow;

  /// No description provided for @cloudDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get cloudDelete;

  /// No description provided for @cloudDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete account “{name}”?'**
  String cloudDeleteTitle(Object name);

  /// No description provided for @cloudLeaving.
  ///
  /// In en, this message translates to:
  /// **'{n} songs leave the library'**
  String cloudLeaving(Object n);

  /// No description provided for @cloudSavedLeaving.
  ///
  /// In en, this message translates to:
  /// **'{n} songs added to the library will be removed'**
  String cloudSavedLeaving(Object n);

  /// No description provided for @cloudRetained.
  ///
  /// In en, this message translates to:
  /// **'Liked songs and songs in playlists stay dimmed until you add this account again. History keeps song titles.'**
  String get cloudRetained;

  /// No description provided for @cloudNone.
  ///
  /// In en, this message translates to:
  /// **'There are no songs from this account in the library.'**
  String get cloudNone;

  /// No description provided for @cloudSafe.
  ///
  /// In en, this message translates to:
  /// **'Data on the server won’t be deleted.'**
  String get cloudSafe;

  /// No description provided for @cloudDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted “{name}”'**
  String cloudDeleted(Object name);

  /// No description provided for @cloudSessionLeft.
  ///
  /// In en, this message translates to:
  /// **'A session may be left. Check the service’s list of devices.'**
  String get cloudSessionLeft;

  /// No description provided for @cloudPick.
  ///
  /// In en, this message translates to:
  /// **'Choose a music folder'**
  String get cloudPick;

  /// No description provided for @cloudCaption.
  ///
  /// In en, this message translates to:
  /// **'Hilody scans this folder and all its subfolders on {name} into your library.'**
  String cloudCaption(Object name);

  /// No description provided for @cloudSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get cloudSkip;

  /// No description provided for @cloudUse.
  ///
  /// In en, this message translates to:
  /// **'Use this folder'**
  String get cloudUse;

  /// No description provided for @cloudLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get cloudLoading;

  /// No description provided for @cloudLoadError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load this folder.'**
  String get cloudLoadError;

  /// No description provided for @cloudLoadDetail.
  ///
  /// In en, this message translates to:
  /// **'The server didn’t respond. Check your connection and try again.'**
  String get cloudLoadDetail;

  /// No description provided for @cloudNoChildren.
  ///
  /// In en, this message translates to:
  /// **'No subfolders. You can still use this folder if it contains music.'**
  String get cloudNoChildren;

  /// No description provided for @cloudIncluded.
  ///
  /// In en, this message translates to:
  /// **'Already in library'**
  String get cloudIncluded;

  /// No description provided for @cloudVia.
  ///
  /// In en, this message translates to:
  /// **'Already in library (via {name})'**
  String cloudVia(Object name);

  /// No description provided for @cloudAll.
  ///
  /// In en, this message translates to:
  /// **'Already in library (whole account)'**
  String get cloudAll;

  /// No description provided for @cloudFolderAdded.
  ///
  /// In en, this message translates to:
  /// **'Added “{name}” to library · listing files'**
  String cloudFolderAdded(Object name);

  /// No description provided for @cloudSkipped.
  ///
  /// In en, this message translates to:
  /// **'No folders added to the library · browse them on the {kind} page'**
  String cloudSkipped(String kind);

  /// No description provided for @cloudHint.
  ///
  /// In en, this message translates to:
  /// **'Applies to every account with folders in the Library. Add and edit accounts under Online › Cloud.'**
  String get cloudHint;

  /// No description provided for @cloudMobile.
  ///
  /// In en, this message translates to:
  /// **'Use mobile data'**
  String get cloudMobile;

  /// No description provided for @cloudMobileHint.
  ///
  /// In en, this message translates to:
  /// **'When off, tag reading and automatic rescans wait for Wi-Fi.'**
  String get cloudMobileHint;

  /// No description provided for @cloudInterval.
  ///
  /// In en, this message translates to:
  /// **'Periodic full rescan'**
  String get cloudInterval;

  /// No description provided for @cloudIntervalHint.
  ///
  /// In en, this message translates to:
  /// **'From time to time Hilody checks the whole song list of these accounts for deleted or moved songs. Between full scans it only checks for changes.'**
  String get cloudIntervalHint;

  /// No description provided for @cloudIntervalWifi.
  ///
  /// In en, this message translates to:
  /// **'Scans wait for Wi-Fi unless Use mobile data is on.'**
  String get cloudIntervalWifi;

  /// No description provided for @cloudLaunch.
  ///
  /// In en, this message translates to:
  /// **'Every app launch'**
  String get cloudLaunch;

  /// No description provided for @cloudQuarter.
  ///
  /// In en, this message translates to:
  /// **'15 minutes'**
  String get cloudQuarter;

  /// No description provided for @cloudHour.
  ///
  /// In en, this message translates to:
  /// **'1 hour'**
  String get cloudHour;

  /// No description provided for @cloudSix.
  ///
  /// In en, this message translates to:
  /// **'6 hours'**
  String get cloudSix;

  /// No description provided for @cloudDay.
  ///
  /// In en, this message translates to:
  /// **'1 day'**
  String get cloudDay;

  /// No description provided for @cloudWeek.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get cloudWeek;

  /// No description provided for @cloudDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get cloudDefault;

  /// No description provided for @cloudRemoved.
  ///
  /// In en, this message translates to:
  /// **'Account deleted · {name}'**
  String cloudRemoved(Object name);

  /// No description provided for @cloudRemovedTap.
  ///
  /// In en, this message translates to:
  /// **'{name} was deleted'**
  String cloudRemovedTap(Object name);

  /// No description provided for @cloudReAdd.
  ///
  /// In en, this message translates to:
  /// **'Add again'**
  String get cloudReAdd;

  /// No description provided for @cloudSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get cloudSignIn;

  /// No description provided for @cloudNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network required'**
  String get cloudNetwork;

  /// No description provided for @cloudGone.
  ///
  /// In en, this message translates to:
  /// **'No longer on {name}'**
  String cloudGone(Object name);

  /// No description provided for @cloudUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Not supported in this version · {name}'**
  String cloudUnsupported(Object name);

  /// No description provided for @cloudUnsupportedTap.
  ///
  /// In en, this message translates to:
  /// **'This version of Hilody doesn’t support the account “{name}”.'**
  String cloudUnsupportedTap(Object name);

  /// No description provided for @cloudUnsupportedKind.
  ///
  /// In en, this message translates to:
  /// **'This version of Hilody doesn’t support this type of account.'**
  String get cloudUnsupportedKind;

  /// No description provided for @cloudNeedsProTap.
  ///
  /// In en, this message translates to:
  /// **'The account “{name}” needs Hilody Pro.'**
  String cloudNeedsProTap(Object name);

  /// No description provided for @cloudTags.
  ///
  /// In en, this message translates to:
  /// **'Tags not read yet'**
  String get cloudTags;

  /// No description provided for @cloudTrackId.
  ///
  /// In en, this message translates to:
  /// **'Song ID'**
  String get cloudTrackId;

  /// No description provided for @cloudTagsHint.
  ///
  /// In en, this message translates to:
  /// **'The title comes from the file name. Artist, album, cover and duration appear after Hilody reads the file tags on {name}.'**
  String cloudTagsHint(Object name);

  /// No description provided for @cloudAccountCount.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 account} other{{n} accounts}}'**
  String cloudAccountCount(int n);

  /// No description provided for @cloudSourceButton.
  ///
  /// In en, this message translates to:
  /// **'Source: {kind}'**
  String cloudSourceButton(String kind);

  /// No description provided for @cloudSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search on {account}'**
  String cloudSearchHint(String account);

  /// No description provided for @cloudSearchFolderHint.
  ///
  /// In en, this message translates to:
  /// **'Search in {folder}'**
  String cloudSearchFolderHint(String folder);

  /// No description provided for @cloudSearchFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'In {folder}'**
  String cloudSearchFolderTitle(String folder);

  /// No description provided for @cloudSearchNoAnswerTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t reach the server'**
  String get cloudSearchNoAnswerTitle;

  /// No description provided for @cloudSearchNoAnswerMessage.
  ///
  /// In en, this message translates to:
  /// **'These are already known.'**
  String get cloudSearchNoAnswerMessage;

  /// No description provided for @cloudSearchClear.
  ///
  /// In en, this message translates to:
  /// **'Clear text'**
  String get cloudSearchClear;

  /// No description provided for @cloudAccountButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'{kind} accounts: viewing {account}. Switch account'**
  String cloudAccountButtonLabel(String kind, String account);

  /// No description provided for @cloudAccountSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'{kind} accounts'**
  String cloudAccountSheetTitle(String kind);

  /// No description provided for @cloudManageAccounts.
  ///
  /// In en, this message translates to:
  /// **'Manage accounts ({n})'**
  String cloudManageAccounts(int n);

  /// No description provided for @cloudFolderKeepTooMany.
  ///
  /// In en, this message translates to:
  /// **'This folder has more than 1,000 songs. Add it to the library and keep it from there.'**
  String get cloudFolderKeepTooMany;

  /// No description provided for @cloudFolderKeepTooManyFolders.
  ///
  /// In en, this message translates to:
  /// **'This folder has too many subfolders. Add it to the library and keep it from there.'**
  String get cloudFolderKeepTooManyFolders;

  /// No description provided for @cloudKeepReading.
  ///
  /// In en, this message translates to:
  /// **'Reading the song list…'**
  String get cloudKeepReading;

  /// No description provided for @cloudOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'No internet connection.'**
  String get cloudOfflineTitle;

  /// No description provided for @cloudOfflineMessage.
  ///
  /// In en, this message translates to:
  /// **'Cloud needs a network connection. Music on this device still plays in Library.'**
  String get cloudOfflineMessage;

  /// No description provided for @cloudAccountNeedsLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'{account} needs you to sign in again.'**
  String cloudAccountNeedsLoginTitle(String account);

  /// No description provided for @cloudAccountNeedsLoginMessage.
  ///
  /// In en, this message translates to:
  /// **'The server rejected the saved password (you may have changed it).'**
  String get cloudAccountNeedsLoginMessage;

  /// No description provided for @cloudAccountUnreachableTitle.
  ///
  /// In en, this message translates to:
  /// **'Can’t connect to {account}.'**
  String cloudAccountUnreachableTitle(String account);

  /// No description provided for @cloudAccountUnreachableMessage.
  ///
  /// In en, this message translates to:
  /// **'Make sure the server is running and on the same network as this device.'**
  String get cloudAccountUnreachableMessage;

  /// No description provided for @cloudNoAnswerTitle.
  ///
  /// In en, this message translates to:
  /// **'{source} hasn\'t answered.'**
  String cloudNoAnswerTitle(String source);

  /// No description provided for @cloudNoAnswerMessage.
  ///
  /// In en, this message translates to:
  /// **'The app will try again.'**
  String get cloudNoAnswerMessage;

  /// No description provided for @cloudServerBusyTitle.
  ///
  /// In en, this message translates to:
  /// **'{account} is busy'**
  String cloudServerBusyTitle(String account);

  /// No description provided for @cloudServerBusyLibraryMessage.
  ///
  /// In en, this message translates to:
  /// **'The server is scanning its library. Newly added songs may not appear yet.'**
  String get cloudServerBusyLibraryMessage;

  /// No description provided for @cloudServerBusyFolderMessage.
  ///
  /// In en, this message translates to:
  /// **'The server is scanning its library.'**
  String get cloudServerBusyFolderMessage;

  /// No description provided for @cloudTabNewest.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get cloudTabNewest;

  /// No description provided for @cloudEmptyAlbums.
  ///
  /// In en, this message translates to:
  /// **'No albums on {account} yet.'**
  String cloudEmptyAlbums(String account);

  /// No description provided for @cloudEmptyArtists.
  ///
  /// In en, this message translates to:
  /// **'No artists on {account} yet.'**
  String cloudEmptyArtists(String account);

  /// No description provided for @cloudEmptyPlaylists.
  ///
  /// In en, this message translates to:
  /// **'No playlists on {account} yet.'**
  String cloudEmptyPlaylists(String account);

  /// No description provided for @cloudSearchEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No results for “{query}”.'**
  String cloudSearchEmptyTitle(String query);

  /// No description provided for @cloudSearchEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Searched on {account}.'**
  String cloudSearchEmptyMessage(String account);

  /// No description provided for @cloudFolderFileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}'**
  String cloudFolderFileCount(int count);

  /// No description provided for @cloudFolderCountEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty'**
  String get cloudFolderCountEmpty;

  /// No description provided for @cloudFolderEmpty.
  ///
  /// In en, this message translates to:
  /// **'This folder is empty.'**
  String get cloudFolderEmpty;

  /// No description provided for @cloudFolderLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading folder'**
  String get cloudFolderLoading;

  /// No description provided for @cloudFolderLoadErrorDetail.
  ///
  /// In en, this message translates to:
  /// **'{account} didn’t respond. Check your connection and try again.'**
  String cloudFolderLoadErrorDetail(String account);

  /// No description provided for @cloudSearchFoldersAndFiles.
  ///
  /// In en, this message translates to:
  /// **'Folders and files'**
  String get cloudSearchFoldersAndFiles;

  /// No description provided for @cloudFolderMenuAdd.
  ///
  /// In en, this message translates to:
  /// **'Add to library'**
  String get cloudFolderMenuAdd;

  /// No description provided for @cloudFolderMenuAddDesc.
  ///
  /// In en, this message translates to:
  /// **'Scan this folder and all its subfolders'**
  String get cloudFolderMenuAddDesc;

  /// No description provided for @cloudFolderMenuRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get cloudFolderMenuRemove;

  /// No description provided for @cloudFolderMenuRemoveDesc.
  ///
  /// In en, this message translates to:
  /// **'Files on the server won’t be deleted'**
  String get cloudFolderMenuRemoveDesc;

  /// No description provided for @cloudFolderAddedScanning.
  ///
  /// In en, this message translates to:
  /// **'Added “{name}” to library · scanning'**
  String cloudFolderAddedScanning(String name);

  /// No description provided for @cloudFolderRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove “{name}” from the library?'**
  String cloudFolderRemoveTitle(String name);

  /// No description provided for @cloudFolderRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'Songs in this folder leave the library. Liked songs and songs in playlists stay in the library. History keeps song titles.'**
  String get cloudFolderRemoveBody;

  /// No description provided for @cloudFolderRemoveDetail.
  ///
  /// In en, this message translates to:
  /// **'Files on {account} won’t be deleted; you can still browse this folder in Online.'**
  String cloudFolderRemoveDetail(String account);

  /// No description provided for @cloudFolderRemoveConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove folder'**
  String get cloudFolderRemoveConfirm;

  /// No description provided for @cloudFolderRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed “{name}” from the library'**
  String cloudFolderRemoved(String name);

  /// No description provided for @cloudFolderUndoStale.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t undo because library folders changed'**
  String get cloudFolderUndoStale;

  /// No description provided for @cloudWholeAccount.
  ///
  /// In en, this message translates to:
  /// **'Whole account'**
  String get cloudWholeAccount;

  /// No description provided for @cloudLibraryEmpty.
  ///
  /// In en, this message translates to:
  /// **'No folders in the library yet. Add one here, or use ⋮ › Add to library on a folder on the {kind} page.'**
  String cloudLibraryEmpty(String kind);

  /// No description provided for @cloudFolderRemoveTooltip.
  ///
  /// In en, this message translates to:
  /// **'Remove from library: {name}'**
  String cloudFolderRemoveTooltip(String name);

  /// No description provided for @cloudRootFolder.
  ///
  /// In en, this message translates to:
  /// **'Root folder'**
  String get cloudRootFolder;

  /// No description provided for @cloudUnsupportedAccounts.
  ///
  /// In en, this message translates to:
  /// **'Unsupported accounts'**
  String get cloudUnsupportedAccounts;

  /// No description provided for @cloudUnsupportedAccount.
  ///
  /// In en, this message translates to:
  /// **'Unsupported account'**
  String get cloudUnsupportedAccount;

  /// No description provided for @cloudUnsupportedListIntro.
  ///
  /// In en, this message translates to:
  /// **'This version of Hilody doesn’t support the types of account below. Their songs are kept.'**
  String get cloudUnsupportedListIntro;

  /// No description provided for @cloudUnsupportedIntro.
  ///
  /// In en, this message translates to:
  /// **'This version of Hilody doesn’t support this type of account. Its songs are kept. The sign-in details stay on this device until you delete the account.'**
  String get cloudUnsupportedIntro;

  /// No description provided for @cloudStoredKind.
  ///
  /// In en, this message translates to:
  /// **'Type: {kind}'**
  String cloudStoredKind(String kind);

  /// No description provided for @cloudDeleting.
  ///
  /// In en, this message translates to:
  /// **'Deleting…'**
  String get cloudDeleting;

  /// No description provided for @cloudRetainedUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Liked songs and songs in playlists stay, dimmed. History keeps song titles.'**
  String get cloudRetainedUnsupported;

  /// No description provided for @cloudLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} needs Hilody Pro.'**
  String cloudLockedTitle(String name);

  /// No description provided for @cloudLockedNoAccount.
  ///
  /// In en, this message translates to:
  /// **'With Pro you can listen to music from {name}. Already have Pro? Sign in under Settings › Account.'**
  String cloudLockedNoAccount(String name);

  /// No description provided for @cloudLockedMessage.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Hilody under Settings › Account to go on. Downloaded songs stay on this device but cannot play yet. Your {name} accounts and the songs in your Library stay.'**
  String cloudLockedMessage(String name);

  /// No description provided for @cloudLockedOutTitle.
  ///
  /// In en, this message translates to:
  /// **'{name} needs Hilody Pro. This device has no Pro now.'**
  String cloudLockedOutTitle(String name);

  /// No description provided for @cloudLockedLapsedTitle.
  ///
  /// In en, this message translates to:
  /// **'Hilody has not been able to check Pro again for 30 days.'**
  String get cloudLockedLapsedTitle;

  /// No description provided for @cloudLockedLapsedNoAccount.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet and open Hilody again to go on.'**
  String get cloudLockedLapsedNoAccount;

  /// No description provided for @cloudLockedLapsedMessage.
  ///
  /// In en, this message translates to:
  /// **'Connect to the internet and open Hilody again to go on, without signing in to {name} again. Downloaded songs still play. Your {name} accounts and the songs in your Library stay.'**
  String cloudLockedLapsedMessage(String name);

  /// No description provided for @cloudPagingStalled.
  ///
  /// In en, this message translates to:
  /// **'There’s more to load.'**
  String get cloudPagingStalled;

  /// No description provided for @cloudPagingStalledEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing found yet, but there’s more to load.'**
  String get cloudPagingStalledEmpty;

  /// No description provided for @cloudPagingReadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get cloudPagingReadMore;

  /// Text button at the right of the seek bar style section heading that opens the skin store.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get skinsStoreButton;

  /// Label on the dashed card at the end of the style grid when no skins are installed.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get skinsAddCardLabel;

  /// Accessible label for the dashed Add card that opens the skin store.
  ///
  /// In en, this message translates to:
  /// **'Add skins from the store'**
  String get skinsAddCardSemantics;

  /// Second line on an installed skin card when a newer version is available.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get skinsStateHasUpdate;

  /// Second line on the skin card currently picked while random skin per track is on.
  ///
  /// In en, this message translates to:
  /// **'Showing on this track'**
  String get skinsStateShowingOnTrack;

  /// Second line on an installed skin card when its package or assets cannot be read.
  ///
  /// In en, this message translates to:
  /// **'Cannot be read'**
  String get skinsStateUnreadable;

  /// Title of the random skin per track switch on the seek bar skins page.
  ///
  /// In en, this message translates to:
  /// **'Random skin per track'**
  String get skinsRandomSwitchTitle;

  /// Subtitle of the random skin per track switch when built-in styles are excluded and at least 2 readable skins are installed.
  ///
  /// In en, this message translates to:
  /// **'Each track shows a different skin.'**
  String get skinsRandomSwitchSubtitle;

  /// Subtitle of the random skin per track switch when built-in styles are included.
  ///
  /// In en, this message translates to:
  /// **'Each track shows a different style, built-in ones included.'**
  String get skinsRandomSwitchSubtitleBuiltins;

  /// Subtitle of the disabled random skin per track switch when built-in styles are excluded and fewer than 2 readable skins are installed.
  ///
  /// In en, this message translates to:
  /// **'Needs at least 2 installed skins.'**
  String get skinsRandomSwitchNeedTwo;

  /// Title of the sub-switch under random skin per track that includes built-in seek bar styles in the random pool.
  ///
  /// In en, this message translates to:
  /// **'Include built-in styles'**
  String get skinsRandomIncludeBuiltinsTitle;

  /// Snack bar shown when turning off built-in styles also turns random mode off because fewer than 2 readable skins remain.
  ///
  /// In en, this message translates to:
  /// **'Random skin turned off with fewer than 2 readable skins left.'**
  String get skinsRandomTurnedOffNeedTwo;

  /// Snack bar after choosing a seek bar style or skin.
  ///
  /// In en, this message translates to:
  /// **'Using {style}.'**
  String skinsSeekBarUsing(String style);

  /// Snack bar after choosing a seek bar style or skin while random skin per track was on.
  ///
  /// In en, this message translates to:
  /// **'Using {style}. Random skin turned off.'**
  String skinsSeekBarUsingRandomOff(String style);

  /// Notice under the seek bar preview when the chosen skin cannot be read.
  ///
  /// In en, this message translates to:
  /// **'{skin} cannot be read, so Bars is used. When the skin can be read again, the bar goes back to {skin}.'**
  String skinsSeekBarNoticeUnreadable(String skin);

  /// Explanation shown at the top of the fallback style picker on the skins seek bar page.
  ///
  /// In en, this message translates to:
  /// **'While a track has no waveform, wave styles (Bars, Dots, Line, Mirror and skins built on them) are replaced by this style. The style you chose does not change.'**
  String get skinsSeekBarFallbackPickerCaption;

  /// Subtitle of an installed skin row in the fallback style picker.
  ///
  /// In en, this message translates to:
  /// **'Skin · based on {base}'**
  String skinsSeekBarFallbackSub(String base);

  /// Kind of a scene seek bar skin, in its subline.
  ///
  /// In en, this message translates to:
  /// **'Scene'**
  String get skinsSeekBarBaseScene;

  /// Customise sheet of a scene seek bar skin.
  ///
  /// In en, this message translates to:
  /// **'This skin is drawn with pictures, so there is nothing to customise.'**
  String get skinsSeekBarSceneNoTuning;

  /// Origin subline in a skin's customise sheet when the skin has no author.
  ///
  /// In en, this message translates to:
  /// **'Skin · based on {base}'**
  String skinsSeekBarSubline(String base);

  /// Origin subline in a skin's customise sheet with its base style and author.
  ///
  /// In en, this message translates to:
  /// **'Skin · based on {base} · {author}'**
  String skinsSeekBarSublineBy(String base, String author);

  /// Tooltip of the reset icon in a skin's customise sheet.
  ///
  /// In en, this message translates to:
  /// **'Reset {style} to the skin\'s'**
  String skinsSeekBarResetTooltip(String style);

  /// Snack bar after resetting a skin's customisation back to the skin's values.
  ///
  /// In en, this message translates to:
  /// **'{style} set to the skin\'s.'**
  String skinsSeekBarResetDone(String style);

  /// Segmented option keeping the colours declared by the skin.
  ///
  /// In en, this message translates to:
  /// **'The skin\'s'**
  String get skinsSeekBarColourOwn;

  /// Description under the Colour row when the skin keeps its own colours.
  ///
  /// In en, this message translates to:
  /// **'The Color section at the bottom of the page does not change this skin.'**
  String get skinsSeekBarColourOwnDesc;

  /// Tooltip and accessible label of the delete icon button in a skin's customise sheet.
  ///
  /// In en, this message translates to:
  /// **'Remove skin'**
  String get skinsSeekBarRemove;

  /// No description provided for @skinsSeekBarRemoveNamed.
  ///
  /// In en, this message translates to:
  /// **'Remove skin {style}'**
  String skinsSeekBarRemoveNamed(String style);

  /// No description provided for @skinsSeekBarUnreadableDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Cannot read “{style}”'**
  String skinsSeekBarUnreadableDialogTitle(String style);

  /// No description provided for @skinsSeekBarUnreadableClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get skinsSeekBarUnreadableClose;

  /// No description provided for @skinsSeekBarUnreadableTitle.
  ///
  /// In en, this message translates to:
  /// **'The skin cannot be read.'**
  String get skinsSeekBarUnreadableTitle;

  /// Value chip shown on the locked Thumb row when a skin provides an image thumb.
  ///
  /// In en, this message translates to:
  /// **'Skin image'**
  String get skinsSeekBarLockedImage;

  /// Value chip shown on the locked Thumb row when a skin provides a Lottie thumb.
  ///
  /// In en, this message translates to:
  /// **'Skin Lottie'**
  String get skinsSeekBarLockedLottie;

  /// Notice body when an installed skin's manifest or runtime assets failed to read or decode.
  ///
  /// In en, this message translates to:
  /// **'skin.json or its assets cannot be read.'**
  String get skinsSeekBarUnreadableBroken;

  /// Notice body when a store-installed skin's package folder is missing.
  ///
  /// In en, this message translates to:
  /// **'The skin\'s package is no longer on this device. Install it again from the skin store.'**
  String get skinsSeekBarUnreadablePackageMissing;

  /// Notice body when a file-installed skin's package folder is missing.
  ///
  /// In en, this message translates to:
  /// **'The skin\'s package is no longer on this device. Pick the package file again to install it.'**
  String get skinsSeekBarUnreadableReinstall;

  /// Body paragraph in an unreadable skin's sheet while that skin is the stored choice.
  ///
  /// In en, this message translates to:
  /// **'The seek bar is using Bars instead. Your choice of {skin} is kept: when the skin can be read again, the bar goes back to it.'**
  String skinsSeekBarUnreadableHeld(String skin);

  /// Body paragraph in an unreadable skin's sheet while another style is chosen.
  ///
  /// In en, this message translates to:
  /// **'This skin cannot be used until it can be read again.'**
  String get skinsSeekBarUnreadableNotUsable;

  /// Page title of the skin store.
  ///
  /// In en, this message translates to:
  /// **'Skin store'**
  String get skinsStoreTitle;

  /// Placeholder text of the pinned search field in the skin store.
  ///
  /// In en, this message translates to:
  /// **'Search by name, author, repository'**
  String get skinsSearchHint;

  /// Tooltip of the clear button in the skin store search field.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get skinsSearchClear;

  /// Tooltip of the filter icon button in the skin store header.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get skinsFilterTooltip;

  /// Accessible label when the skin store filter differs from default.
  ///
  /// In en, this message translates to:
  /// **'Filter, active'**
  String get skinsFilterDiffersLabel;

  /// Tooltip of the overflow menu button in the skin store header.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get skinsMenuTooltip;

  /// Overflow menu item in the skin store to pick and preview a local .zip skin.
  ///
  /// In en, this message translates to:
  /// **'Install from .zip file…'**
  String get skinsMenuInstallFile;

  /// Heading for the Updates section of the skin store.
  ///
  /// In en, this message translates to:
  /// **'Updates ({count})'**
  String skinsSectionUpdates(int count);

  /// Heading for the Installed section of the skin store.
  ///
  /// In en, this message translates to:
  /// **'Installed ({count})'**
  String skinsSectionInstalled(int count);

  /// Heading for the Not installed section of the skin store.
  ///
  /// In en, this message translates to:
  /// **'Available ({count})'**
  String skinsSectionNotInstalled(int count);

  /// Action button on the Updates section of the skin store.
  ///
  /// In en, this message translates to:
  /// **'Update all ({count})'**
  String skinsUpdateAll(int count);

  /// Footer explanation at the bottom of the skin store.
  ///
  /// In en, this message translates to:
  /// **'Skins are data only (skin.json and images), with no code. List previews come from the package; the app does not render them.'**
  String get skinsFooterNote;

  /// Footer line counting catalog skins that require a newer version of Hilody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 skin needs a newer Hilody} other{{count} skins need a newer Hilody}}'**
  String skinsFooterNewer(int count);

  /// Empty message when search or filter matches no skins.
  ///
  /// In en, this message translates to:
  /// **'No matching skins.'**
  String get skinsNoMatch;

  /// Error notice when reading the skin store fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the skin list.'**
  String get skinsLoadFailed;

  /// Offline notice in the skin store when repositories cannot be reached.
  ///
  /// In en, this message translates to:
  /// **'No network connection. Showing installed skins only.'**
  String get skinsOfflineBanner;

  /// Status line on a skin store card when that skin is currently selected.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get skinsInUse;

  /// Attribution shown on a skin card and in Preview for non-Hilody repositories.
  ///
  /// In en, this message translates to:
  /// **'From {repo}'**
  String skinsFromRepo(String repo);

  /// Tooltip of the update icon button on a skin store card.
  ///
  /// In en, this message translates to:
  /// **'Update {name}'**
  String skinsCardUpdateTooltip(String name);

  /// Tooltip of the delete icon button on a skin store card.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String skinsCardRemoveTooltip(String name);

  /// Tooltip of the install icon button on a skin store card.
  ///
  /// In en, this message translates to:
  /// **'Install {name}'**
  String skinsCardInstallTooltip(String name);

  /// Accessible label for a skin store card.
  ///
  /// In en, this message translates to:
  /// **'{name}, {state}. Preview'**
  String skinsCardSemantics(String name, String state);

  /// Filter chip and state label for installed skins.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get skinsStateInstalled;

  /// Filter chip and state label for not-installed skins.
  ///
  /// In en, this message translates to:
  /// **'Not installed'**
  String get skinsStateNotInstalled;

  /// Filter chip and state label for skins with an update available.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get skinsStateUpdatable;

  /// Group heading in the skin store filter modal.
  ///
  /// In en, this message translates to:
  /// **'Skin type'**
  String get skinsFilterGroupKind;

  /// Skin type filter chip for seek bar skins.
  ///
  /// In en, this message translates to:
  /// **'Seek bar'**
  String get skinsFilterKindSeekbar;

  /// Footer count in the skin store filter modal.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Showing 1 skin} other{Showing {count} skins}}'**
  String skinsFilterShowing(int count);

  /// Reset button in the skin store filter modal.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get skinsFilterReset;

  /// Explanation shown when the skin store has no skin repositories.
  ///
  /// In en, this message translates to:
  /// **'Skins come from repositories: lists published by skin makers. Add a repository you trust, or add the suggestion below.'**
  String get skinsNoRepoBody;

  /// Page title of the skin preview screen.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get skinsPreviewTitle;

  /// Error caption in Preview when an uninstalled skin fails to download.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load the skin to preview.'**
  String get skinsPreviewLoadFailed;

  /// Source metadata line in Preview when opened from a local .zip file.
  ///
  /// In en, this message translates to:
  /// **'From file {file}'**
  String skinsPreviewFromFile(String file);

  /// Version segment in Preview metadata line.
  ///
  /// In en, this message translates to:
  /// **'v{version}'**
  String skinsPreviewMetaVersion(int version);

  /// Primary action button in Preview for an uninstalled skin.
  ///
  /// In en, this message translates to:
  /// **'Install and use'**
  String get skinsPreviewInstallAndUse;

  /// Screen reader label of the spinner over a skin preview while its pictures are still being read
  ///
  /// In en, this message translates to:
  /// **'Loading the skin…'**
  String get skinsPreviewLoading;

  /// Primary action button label while installing a skin from Preview.
  ///
  /// In en, this message translates to:
  /// **'Installing…'**
  String get skinsPreviewInstalling;

  /// Primary action button in Preview for an installed skin that is not in use.
  ///
  /// In en, this message translates to:
  /// **'Use'**
  String get skinsPreviewUse;

  /// Primary action button in Preview when an installed skin has a newer catalog version.
  ///
  /// In en, this message translates to:
  /// **'Update to v{version}'**
  String skinsPreviewUpdateTo(int version);

  /// Action button label while updating a skin from Preview.
  ///
  /// In en, this message translates to:
  /// **'Updating…'**
  String get skinsPreviewUpdating;

  /// Disabled primary button in Preview when the skin is already in use.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get skinsPreviewInUse;

  /// Accessible group label for the Light / Dark segmented control in Preview.
  ///
  /// In en, this message translates to:
  /// **'Preview theme'**
  String get skinsPreviewThemeLabel;

  /// Light theme segment in Preview.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get skinsPreviewThemeLight;

  /// Dark theme segment in Preview.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get skinsPreviewThemeDark;

  /// Accessible group label for the waveform availability segmented control in Preview.
  ///
  /// In en, this message translates to:
  /// **'Waveform'**
  String get skinsPreviewWaveLabel;

  /// Segment showing the sample waveform in Preview.
  ///
  /// In en, this message translates to:
  /// **'With waveform'**
  String get skinsPreviewWaveYes;

  /// Segment simulating a track with no waveform in Preview.
  ///
  /// In en, this message translates to:
  /// **'None yet'**
  String get skinsPreviewWaveNo;

  /// Tooltip of the button that expands the Preview stage to full screen.
  ///
  /// In en, this message translates to:
  /// **'Full screen'**
  String get skinsPreviewFullscreen;

  /// Tooltip of the button that restores the Preview panel from full screen.
  ///
  /// In en, this message translates to:
  /// **'Exit full screen'**
  String get skinsPreviewExitFullscreen;

  /// Tooltip of the previous track button in the sample Now Playing preview.
  ///
  /// In en, this message translates to:
  /// **'Previous sample track'**
  String get skinsPreviewPrevTrack;

  /// Tooltip of the next track button in the sample Now Playing preview.
  ///
  /// In en, this message translates to:
  /// **'Next sample track'**
  String get skinsPreviewNextTrack;

  /// Warning summary row and sheet title in Preview.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 invalid value in skin.json} other{{count} invalid values in skin.json}}'**
  String skinsWarningsLine(int count);

  /// Action word at the end of the warnings row in Preview.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get skinsWarningsView;

  /// Introductory paragraph inside the warnings sheet/panel.
  ///
  /// In en, this message translates to:
  /// **'The app uses a fallback for each line; the skin can still be previewed and installed.'**
  String get skinsWarningsIntro;

  /// Overflow line when there are more than 20 skin.json warnings.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{and 1 more} other{and {count} more}}'**
  String skinsWarningsMore(int count);

  /// Localized skin.json warning for a missing key.
  ///
  /// In en, this message translates to:
  /// **'{path}: missing value, {fallback}'**
  String skinsWarnMissing(String path, String fallback);

  /// Localized skin.json warning for an empty string.
  ///
  /// In en, this message translates to:
  /// **'{path}: empty value, {fallback}'**
  String skinsWarnEmpty(String path, String fallback);

  /// Localized skin.json warning when a text field exceeded its rune cap.
  ///
  /// In en, this message translates to:
  /// **'{path}: {length} characters long, trimmed to {limit}'**
  String skinsWarnTruncated(String path, int length, int limit);

  /// Localized skin.json warning for a JSON value of the wrong type.
  ///
  /// In en, this message translates to:
  /// **'{path}: wrong type (expected {expected}), {fallback}'**
  String skinsWarnWrongType(String path, String expected, String fallback);

  /// Localized skin.json warning for a number outside its valid bounds.
  ///
  /// In en, this message translates to:
  /// **'{path}: out of range ({min}–{max}), {fallback}'**
  String skinsWarnOutOfRange(
    String path,
    String min,
    String max,
    String fallback,
  );

  /// Localized skin.json warning when a min/max pair has min > max.
  ///
  /// In en, this message translates to:
  /// **'{path}: reversed range, {fallback}'**
  String skinsWarnReversedRange(String path, String fallback);

  /// Localized skin.json warning for an unrecognized enum value.
  ///
  /// In en, this message translates to:
  /// **'{path}: unknown value, {fallback}'**
  String skinsWarnUnknownValue(String path, String fallback);

  /// Localized skin.json warning for a key that needs another key, or does not go with one.
  ///
  /// In en, this message translates to:
  /// **'{path}: does not work with the other keys of this skin, left out'**
  String skinsWarnWrongCombination(String path);

  /// Localized skin.json warning for a colour that does not read on its ground.
  ///
  /// In en, this message translates to:
  /// **'{path}: hard to read, {fallback}'**
  String skinsWarnLowContrast(String path, String fallback);

  /// Localized skin.json warning for an invalid hex/role colour value.
  ///
  /// In en, this message translates to:
  /// **'{path}: not a valid colour, {fallback}'**
  String skinsWarnInvalidColor(String path, String fallback);

  /// Localized skin.json warning for an invalid preview or asset path.
  ///
  /// In en, this message translates to:
  /// **'{path}: invalid path, {fallback}'**
  String skinsWarnInvalidPath(String path, String fallback);

  /// Localized skin.json warning when a broken optional part (thumb, emitter or a whole skin part) was dropped.
  ///
  /// In en, this message translates to:
  /// **'{path}: invalid, dropped {part}'**
  String skinsWarnDroppedPart(String path, String part);

  /// Localized skin.json warning when a whole skin part needs a newer app and was left out.
  ///
  /// In en, this message translates to:
  /// **'{path}: needs a newer app, dropped {part}'**
  String skinsWarnUnsupportedPart(String path, String part);

  /// Localized warning when a declared preview image is missing from the zip.
  ///
  /// In en, this message translates to:
  /// **'{path}: preview image not found in package, {fallback}'**
  String skinsWarnPreviewNotFound(String path, String fallback);

  /// Localized warning when a preview image exceeds the byte limit.
  ///
  /// In en, this message translates to:
  /// **'{path}: image exceeds {limit} KB, {fallback}'**
  String skinsWarnPreviewTooLarge(String path, int limit, String fallback);

  /// Localized warning when a preview image entry cannot be inflated.
  ///
  /// In en, this message translates to:
  /// **'{path}: preview image unreadable, {fallback}'**
  String skinsWarnPreviewUnreadable(String path, String fallback);

  /// Localized warning when a preview image header is invalid.
  ///
  /// In en, this message translates to:
  /// **'{path}: not a valid PNG/WebP image, {fallback}'**
  String skinsWarnPreviewInvalidFormat(String path, String fallback);

  /// Localized warning when a preview image is animated.
  ///
  /// In en, this message translates to:
  /// **'{path}: animated preview image is not supported, {fallback}'**
  String skinsWarnPreviewAnimated(String path, String fallback);

  /// Localized warning when a preview image extension mismatches its format.
  ///
  /// In en, this message translates to:
  /// **'{path}: file extension does not match image format, {fallback}'**
  String skinsWarnPreviewWrongExtension(String path, String fallback);

  /// Localized warning when a preview image side exceeds the maximum pixel limit.
  ///
  /// In en, this message translates to:
  /// **'{path}: image size {width}×{height} exceeds {limit} px, {fallback}'**
  String skinsWarnPreviewDimTooLarge(
    String path,
    int width,
    int height,
    int limit,
    String fallback,
  );

  /// Localized warning when a preview image has non-standard dimensions.
  ///
  /// In en, this message translates to:
  /// **'{path}: image size {width}×{height} (expected {expectedWidth}×{expectedHeight}), {fallback}'**
  String skinsWarnPreviewDimUnexpected(
    String path,
    int width,
    int height,
    int expectedWidth,
    int expectedHeight,
    String fallback,
  );

  /// Expected type name for a JSON string in skin.json warnings.
  ///
  /// In en, this message translates to:
  /// **'text'**
  String get skinsWarnTypeString;

  /// Expected type name for a JSON number in skin.json warnings.
  ///
  /// In en, this message translates to:
  /// **'number'**
  String get skinsWarnTypeNumber;

  /// Expected type name for a JSON integer in skin.json warnings.
  ///
  /// In en, this message translates to:
  /// **'integer'**
  String get skinsWarnTypeInteger;

  /// Expected type name for a JSON boolean in skin.json warnings.
  ///
  /// In en, this message translates to:
  /// **'boolean'**
  String get skinsWarnTypeBoolean;

  /// Expected type name for a JSON object in skin.json warnings.
  ///
  /// In en, this message translates to:
  /// **'object'**
  String get skinsWarnTypeObject;

  /// Expected type name for a 2-number array in skin.json warnings.
  ///
  /// In en, this message translates to:
  /// **'number pair'**
  String get skinsWarnTypeNumberPair;

  /// Expected type name for a preview spec in skin.json warnings.
  ///
  /// In en, this message translates to:
  /// **'preview image'**
  String get skinsWarnTypePreviewSpec;

  /// Expected type name for a paused frame value in skin.json warnings.
  ///
  /// In en, this message translates to:
  /// **'paused frame'**
  String get skinsWarnTypePausedFrame;

  /// Fallback phrase naming a concrete safe replacement value.
  ///
  /// In en, this message translates to:
  /// **'using {value}'**
  String skinsWarnFallbackValue(String value);

  /// Fallback phrase when an optional text field is left empty.
  ///
  /// In en, this message translates to:
  /// **'left empty'**
  String get skinsWarnFallbackEmpty;

  /// Fallback phrase when a preview image is replaced by an empty tile.
  ///
  /// In en, this message translates to:
  /// **'showing empty tile'**
  String get skinsWarnFallbackEmptyPreview;

  /// Fallback phrase when a preview image is centre-cropped.
  ///
  /// In en, this message translates to:
  /// **'centre-cropped to fit'**
  String get skinsWarnFallbackCenterCrop;

  /// Fallback phrase when the default value is used.
  ///
  /// In en, this message translates to:
  /// **'using default'**
  String get skinsWarnFallbackDefault;

  /// Fallback phrase when an optional part is dropped.
  ///
  /// In en, this message translates to:
  /// **'dropped'**
  String get skinsWarnFallbackDropped;

  /// Title of the problem dialog when a skin package cannot be installed.
  ///
  /// In en, this message translates to:
  /// **'Can\'t install skin'**
  String get skinsProblemTitle;

  /// Introductory line in the problem dialog for an invalid local skin .zip file.
  ///
  /// In en, this message translates to:
  /// **'{file} is not a valid skin package.'**
  String skinsProblemFileBody(String file);

  /// Introductory line in the problem dialog for a catalog skin that cannot be installed.
  ///
  /// In en, this message translates to:
  /// **'{skin} can\'t be installed.'**
  String skinsProblemSkinBody(String skin);

  /// Body of the dialog when a skin requires a newer app version or schema.
  ///
  /// In en, this message translates to:
  /// **'{skin} requires a newer version of Hilody.'**
  String skinsProblemNewerBody(String skin);

  /// Reason line when a skin zip is missing skin.json.
  ///
  /// In en, this message translates to:
  /// **'The package has no skin.json.'**
  String get skinsReasonMissingManifest;

  /// Reason line when SKINDEC failed to decode an image or Lottie asset.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t decode {asset} ({reason}).'**
  String skinsReasonDecodeFailed(String asset, String reason);

  /// Reason line when installing a skin that is already installed from a different origin.
  ///
  /// In en, this message translates to:
  /// **'This skin is already installed from another source. Remove it first.'**
  String get skinsReasonOtherOrigin;

  /// Reason line when a skin package has the same version as the installed one.
  ///
  /// In en, this message translates to:
  /// **'This skin is already installed at the same version.'**
  String get skinsReasonSameVersion;

  /// Reason line when a skin package is older than the installed version.
  ///
  /// In en, this message translates to:
  /// **'This package is older than the installed version.'**
  String get skinsReasonOlderVersion;

  /// Reason line when reading a local skin file fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the skin package file.'**
  String get skinsReasonFileReadFailed;

  /// Reason line when a local skin zip exceeds 1 MB.
  ///
  /// In en, this message translates to:
  /// **'The skin package file is too large (max 1 MB).'**
  String get skinsReasonFileTooLarge;

  /// Reason line when reading a local skin file times out.
  ///
  /// In en, this message translates to:
  /// **'Reading the skin package file timed out.'**
  String get skinsReasonFileTimedOut;

  /// Body of the mismatch dialog when a downloaded skin zip differs from its catalog entry.
  ///
  /// In en, this message translates to:
  /// **'The package for {skin} downloaded from {repo} does not match the repository catalog.'**
  String skinsMismatchBody(String skin, String repo);

  /// Mismatch field label for skin id.
  ///
  /// In en, this message translates to:
  /// **'Skin id'**
  String get skinsMismatchFieldId;

  /// Mismatch field label for skin schema version.
  ///
  /// In en, this message translates to:
  /// **'Schema version'**
  String get skinsMismatchFieldSchema;

  /// Mismatch field label for skin parts.
  ///
  /// In en, this message translates to:
  /// **'Skin parts'**
  String get skinsMismatchFieldParts;

  /// SnackBar after updating a skin.
  ///
  /// In en, this message translates to:
  /// **'Updated {name}.'**
  String skinsUpdated(String name);

  /// SnackBar when updating a skin fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update {name}: {reason}'**
  String skinsUpdateFailed(String name, String reason);

  /// SnackBar summary for updated skins in Update all.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Updated 1 skin.} other{Updated {count} skins.}}'**
  String skinsUpdateAllDone(int count);

  /// SnackBar summary segment for failed skin updates in Update all.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 skin failed} other{{count} skins failed}}'**
  String skinsUpdateAllFailed(int count);

  /// Title of the confirmation dialog to remove an installed skin.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String skinsRemoveTitle(String name);

  /// Body of the confirmation dialog to remove an installed skin.
  ///
  /// In en, this message translates to:
  /// **'The skin will be removed from this device.'**
  String get skinsRemoveBody;

  /// Extra warning in the remove skin dialog when random mode is on and removing the skin leaves fewer than 2 readable skins.
  ///
  /// In en, this message translates to:
  /// **'Random skin will turn off with fewer than 2 readable skins left.'**
  String get skinsRemoveRandomOff;

  /// Confirm button label in the remove skin dialog.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get skinsRemoveConfirm;

  /// SnackBar after removing a skin.
  ///
  /// In en, this message translates to:
  /// **'Removed {name}.'**
  String skinsRemoved(String name);

  /// SnackBar after removing a skin that was in use or fallback.
  ///
  /// In en, this message translates to:
  /// **'Removed {name}. {note}'**
  String skinsRemovedNote(String name, String note);

  /// SnackBar when removing a skin fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t remove {name}.'**
  String skinsRemoveFailed(String name);

  /// Footer note on the shared Repositories page when opened from the skin store.
  ///
  /// In en, this message translates to:
  /// **'Shared with the plugin store. Removing a repository keeps plugins and skins installed from it, but they no longer get updates.'**
  String get skinsReposFooter;

  /// Button in Preview that exports light and dark 800x320 preview PNGs in a .zip file.
  ///
  /// In en, this message translates to:
  /// **'Export preview images'**
  String get skinsPreviewExport;

  /// SnackBar after saving exported skin preview images.
  ///
  /// In en, this message translates to:
  /// **'Saved {name}'**
  String skinsPreviewExportSaved(String name);

  /// SnackBar when exporting skin preview images fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t export the preview images.'**
  String get skinsPreviewExportFailed;

  /// SnackBar when a skin cannot be exported because one of its assets failed to decode.
  ///
  /// In en, this message translates to:
  /// **'This skin has a broken file ({asset}), so it can\'t be exported.'**
  String skinsPreviewExportBrokenAsset(String asset);

  /// No description provided for @skinsNoRepoWithSkins.
  ///
  /// In en, this message translates to:
  /// **'No repository with skins yet'**
  String get skinsNoRepoWithSkins;

  /// No description provided for @skinsNoRepoBodyAlone.
  ///
  /// In en, this message translates to:
  /// **'Skins come from repositories: lists published by skin makers. Add a repository you trust.'**
  String get skinsNoRepoBodyAlone;

  /// Remove skin dialog: what the lyrics style becomes.
  ///
  /// In en, this message translates to:
  /// **'Lyrics go back to {style}.'**
  String skinsRemoveLyrics(String style);

  /// Body of the remove dialog of a skin with both parts.
  ///
  /// In en, this message translates to:
  /// **'The skin will be removed from this device, lyrics and seek bar.'**
  String get skinsRemoveBodyBoth;

  /// Skin type filter chip for lyrics skins.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get skinsFilterKindLyrics;

  /// Card of the chosen lyrics skin that cannot be read.
  ///
  /// In en, this message translates to:
  /// **'Cannot be read · waiting'**
  String get skinsStateWaiting;

  /// Accessible label of the original / translated switch in the lyrics skin preview.
  ///
  /// In en, this message translates to:
  /// **'Sample lyrics'**
  String get skinsPreviewTextLabel;

  /// Lyrics skin preview: show the lines alone.
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get skinsPreviewTextOriginal;

  /// Lyrics skin preview: show a sample translation.
  ///
  /// In en, this message translates to:
  /// **'Translated'**
  String get skinsPreviewTextTranslated;

  /// Card of a skin with both parts.
  ///
  /// In en, this message translates to:
  /// **'Lyrics + seek bar'**
  String get skinsBothParts;

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Use the whole set'**
  String get skinsPreviewUseSet;

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Install and use the set'**
  String get skinsPreviewInstallAndUseSet;

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Using the whole set'**
  String get skinsPreviewSetInUse;

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Lyrics only'**
  String get skinsPreviewOnlyLyrics;

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Seek bar only'**
  String get skinsPreviewOnlySeekbar;

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Using the lyrics part.'**
  String get skinsPreviewLyricsInUse;

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Using the seek bar part.'**
  String get skinsPreviewSeekbarInUse;

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Using the whole “{name}” set.'**
  String skinsUsingSet(String name);

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Using the whole “{name}” set. Random skin turned off.'**
  String skinsUsingSetRandomOff(String name);

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Using the lyrics of “{name}”.'**
  String skinsUsingLyricsOfSet(String name);

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Using the seek bar of “{name}”.'**
  String skinsUsingSeekbarOfSet(String name);

  /// Skin preview: buttons and snack bars of a package with lyrics and a seek bar.
  ///
  /// In en, this message translates to:
  /// **'Using the seek bar of “{name}”. Random skin turned off.'**
  String skinsUsingSeekbarOfSetRandomOff(String name);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'vi'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'vi':
      return AppLocalizationsVi();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
