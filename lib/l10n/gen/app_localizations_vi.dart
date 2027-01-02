// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class AppLocalizationsVi extends AppLocalizations {
  AppLocalizationsVi([String locale = 'vi']) : super(locale);

  @override
  String get navHome => 'Trang chủ';

  @override
  String get navLibrary => 'Thư viện';

  @override
  String get navPlaylists => 'Playlist';

  @override
  String get navSearch => 'Tìm kiếm';

  @override
  String get navOnline => 'Trực tuyến';

  @override
  String get navSettings => 'Cài đặt';

  @override
  String get emptyHome => 'Chưa có gì ở đây. Nhạc của bạn sẽ hiện ở đây.';

  @override
  String get emptySearch => 'Tìm trong nhạc của bạn.';

  @override
  String get proBadge => 'Pro';

  @override
  String get tooltipToggleSidebar => 'Hiện hoặc ẩn thanh bên';

  @override
  String get tooltipBack => 'Quay lại';

  @override
  String get tooltipForward => 'Tiến tới';

  @override
  String get tooltipHome => 'Trang chủ';

  @override
  String get appComingSoon => 'Sắp có';

  @override
  String get appKeymap => 'Phím tắt';

  @override
  String get appAiChat => 'Trò chuyện AI';

  @override
  String get appSearch => 'Tìm kiếm';

  @override
  String get appRescan => 'Quét lại thư viện';

  @override
  String appSidebarThemeTip(String current, String next) {
    return 'Chủ đề: $current · bấm để đổi sang $next';
  }

  @override
  String get appSidebarSleepNoTrack => 'Hẹn giờ ngủ, chưa có bài đang phát';

  @override
  String get appDbRefusedNewerTitle => 'Dữ liệu thuộc phiên bản Hilody mới hơn';

  @override
  String get appDbRefusedIncompatibleTitle =>
      'Dữ liệu không tương thích với phiên bản Hilody này';

  @override
  String get appDbRefusedNewerBody =>
      'Cơ sở dữ liệu này được tạo bởi phiên bản Hilody mới hơn nên phiên bản này không thể mở. Hãy cập nhật Hilody lên bản mới nhất để giữ nguyên dữ liệu, hoặc xoá cơ sở dữ liệu hiện tại để bắt đầu lại.';

  @override
  String get appDbRefusedIncompatibleBody =>
      'Cơ sở dữ liệu này không tương thích với phiên bản Hilody này nên không thể mở an toàn. Hãy cập nhật Hilody lên phiên bản phù hợp, hoặc xoá cơ sở dữ liệu hiện tại để bắt đầu lại.';

  @override
  String get appDbRefusedDeleteAction => 'Xoá dữ liệu và bắt đầu lại';

  @override
  String get appDbRefusedConfirmTitle => 'Xoá dữ liệu và bắt đầu lại?';

  @override
  String get appDbRefusedConfirmBody =>
      'Thao tác này sẽ xoá dữ liệu thư viện đã quét, playlist, lịch sử, cài đặt lưu trong cơ sở dữ liệu, cùng toàn bộ plugin và skin đã cài của Hilody, rồi khởi động lại. Các tệp nhạc trên thiết bị sẽ không bị ảnh hưởng.';

  @override
  String get appDbRefusedConfirmCopies =>
      'Nhạc đã giữ để nghe offline cũng bị xoá.';

  @override
  String get appDbRefusedConfirmButton => 'Xoá và bắt đầu lại';

  @override
  String get appDbRefusedCancelButton => 'Huỷ';

  @override
  String get appDbRefusedDeleteFailed =>
      'Không thể xoá các tệp cơ sở dữ liệu. Hãy thử lại hoặc kiểm tra quyền truy cập tệp.';

  @override
  String get appDbRefusedTechTitle => 'Chi tiết kỹ thuật';

  @override
  String get appDbRefusedCopyButton => 'Sao chép';

  @override
  String get appDbRefusedCopied => 'Đã sao chép chi tiết kỹ thuật.';

  @override
  String get downloadWaiting => 'Đang chờ…';

  @override
  String get downloadUnknown => 'Đang tải…';

  @override
  String downloadPercent(int percent) {
    return 'Đang tải $percent %';
  }

  @override
  String downloadRunning(int percent, String amount) {
    return 'Đang tải $percent % · $amount';
  }

  @override
  String get downloadInstalling => 'Đang cài…';

  @override
  String downloadInstallingNamed(String name) {
    return 'Đang cài $name';
  }

  @override
  String downloadCancel(String name) {
    return 'Huỷ tải $name';
  }

  @override
  String downloadRetry(String name) {
    return 'Thử lại $name';
  }

  @override
  String get downloadFailed => 'Không tải được. Kiểm tra mạng rồi thử lại.';

  @override
  String get searchFieldHint => 'Tìm bài hát, album, nghệ sĩ';

  @override
  String get searchFieldLabel => 'Tìm trong nhạc của bạn';

  @override
  String get searchAll => 'Tất cả';

  @override
  String get searchPlaceTitle => 'Tìm ở đâu';

  @override
  String searchPlaceButton(String name) {
    return 'Nơi tìm: $name';
  }

  @override
  String get searchPlaceLibraryLine => 'Nhạc trong máy và nhạc đã thêm';

  @override
  String searchPlaceAsk(String query, String source) {
    return 'Tìm “$query” trên $source';
  }

  @override
  String get searchSourceOfflineMessage =>
      'Chọn Thư viện để tìm nhạc trong máy.';

  @override
  String searchSourceNoResults(String query, String source) {
    return 'Không tìm thấy “$query” trên $source.';
  }

  @override
  String get searchSourceNoResultsHint =>
      'Thử từ khoá khác, hoặc chọn nơi tìm khác.';

  @override
  String searchEverywhereLine(int count) {
    return 'Thư viện và $count nguồn nhạc';
  }

  @override
  String get searchEverywhereAllKinds => 'Thư viện, nguồn nhạc và đám mây';

  @override
  String get searchEverywhereCloudLine => 'Thư viện và đám mây';

  @override
  String get searchPlaceKinds => 'Loại nguồn';

  @override
  String get searchPlaceResults => 'Kết quả';

  @override
  String get searchPlaceFilterHint => 'Tìm nguồn';

  @override
  String get searchPlacePinned => 'Đã ghim';

  @override
  String get searchScopeLabel => 'Nguồn để tìm';

  @override
  String searchEverywhereAsk(String query) {
    return 'Tìm “$query” ở mọi nơi';
  }

  @override
  String searchEverywhereNoResults(String query) {
    return 'Không tìm thấy “$query” ở nơi nào.';
  }

  @override
  String get searchEverywhereSearching => 'Đang tìm';

  @override
  String get searchEverywhereNothing => 'Không có kết quả nào.';

  @override
  String get searchEverywhereHidden =>
      'Có nguồn gặp lỗi. Bỏ chọn “Có kết quả” để xem.';

  @override
  String get searchOnlyResults => 'Có kết quả';

  @override
  String get searchPlaceNoAnswer => 'Không trả lời';

  @override
  String get searchPlaceNothing => 'Không có kết quả';

  @override
  String searchPlaceRetry(String source) {
    return 'Thử lại $source';
  }

  @override
  String searchMorePlaces(int count) {
    return 'Xem thêm $count nguồn';
  }

  @override
  String searchPlacesFailed(int count) {
    return '$count nguồn không trả lời';
  }

  @override
  String searchNoResults(String query) {
    return 'Không tìm thấy “$query”.';
  }

  @override
  String get searchNoResultsHint => 'Thử bớt từ hoặc gõ ngắn hơn.';

  @override
  String get searchFailed => 'Không tìm được';

  @override
  String get searchAlbumsFailed => 'Không tìm được album';

  @override
  String get searchArtistsFailed => 'Không tìm được nghệ sĩ';

  @override
  String searchSongsCapped(int shown, int total) {
    return 'Đang hiện $shown bài đầu trong $total bài của Thư viện. Thêm từ để thu hẹp kết quả.';
  }

  @override
  String searchAlbumsCapped(int shown, int total) {
    return 'Đang hiện $shown album đầu trong $total album. Thêm từ để thu hẹp kết quả.';
  }

  @override
  String searchArtistsCapped(int shown, int total) {
    return 'Đang hiện $shown nghệ sĩ đầu trong $total nghệ sĩ. Thêm từ để thu hẹp kết quả.';
  }

  @override
  String appMinimisedLabel(String name) {
    return '$name, đang thu nhỏ';
  }

  @override
  String appMinimisedLabelDetail(String name, String detail) {
    return '$name, $detail, đang thu nhỏ';
  }

  @override
  String get appMinimisedShowCards => 'Xem thẻ';

  @override
  String appMinimisedOpen(int count) {
    return '$count mục đang mở';
  }

  @override
  String appMinimisedCount(int count) {
    return '$count mục đang thu nhỏ';
  }

  @override
  String get appMinimisedCloseAll => 'Đóng tất cả';

  @override
  String appMinimisedCloseAllTitle(int count) {
    return 'Đóng cả $count mục?';
  }

  @override
  String get appMinimisedCloseAllWeb =>
      'Chữ đang gõ dở trong trang sẽ mất. Bạn vẫn đăng nhập.';

  @override
  String get appMinimisedAnswering => 'Đang trả lời';

  @override
  String get appMinimisedNeedsUser => 'Cần cho phép';

  @override
  String get appMinimisedAnswered => 'Đã trả lời';

  @override
  String get appMinimisedFailed => 'Có lỗi';

  @override
  String appMinimisedCountDetail(String name, String detail, int count) {
    return '$name, $detail, $count mục đang thu nhỏ';
  }

  @override
  String get appMinimisedNeedsUserAnnounce => 'Trò chuyện AI cần bạn cho phép';

  @override
  String get scanSetupWelcomeTitle => 'Chào mừng đến Hilody';

  @override
  String get scanSetupWelcomeSubtitle =>
      'Thiết lập vài thứ cơ bản. Đổi lại được trong Cài đặt bất cứ lúc nào.';

  @override
  String get scanSetupPermissionsTitle => 'Quyền truy cập';

  @override
  String get scanSetupPermissionAudioTitle => 'Nhạc và âm thanh';

  @override
  String get scanSetupPermissionAudioSubtitle =>
      'Tìm và phát bài trong máy, đọc lời .lrc';

  @override
  String get scanSetupPermissionImagesTitle => 'Ảnh và video';

  @override
  String get scanSetupPermissionImagesSubtitle =>
      'Chỉ để đọc ảnh bìa (cover.jpg) trong thư mục nhạc. Hilody không xem ảnh hay video của bạn.';

  @override
  String get scanSetupPermissionAllowedLabel => 'Đã cấp';

  @override
  String get scanSetupPermissionMissingLabel => 'Chưa cấp';

  @override
  String get scanSetupPermissionsGranted => 'Đã cấp đủ quyền';

  @override
  String get scanSetupPermissionsGrantedDesc =>
      'Nhạc và âm thanh · Ảnh và video';

  @override
  String get scanSetupGrant => 'Cấp quyền';

  @override
  String get scanSetupGrantMissing => 'Cấp quyền còn thiếu';

  @override
  String get scanSetupOpenAppSettings => 'Mở cài đặt ứng dụng';

  @override
  String get scanSetupPermissionNote =>
      'Cần cả hai quyền để tiếp tục. Hilody không xin quyền “Truy cập mọi tệp”.';

  @override
  String get scanSetupPermissionBlockedNote =>
      'Quyền đã bị từ chối nhiều lần nên Android không hỏi lại. Bật cả hai quyền trong Cài đặt › Ứng dụng › Hilody › Quyền, rồi quay lại đây.';

  @override
  String get scanSetupAudioDenied => 'Cần quyền nhạc để tìm bài trong máy.';

  @override
  String get scanSetupImagesDenied =>
      'Cần quyền ảnh để đọc ảnh bìa trong thư mục.';

  @override
  String get scanSetupImagesLimited =>
      'Chọn một phần ảnh không đọc được cover.jpg: cần “Cho phép tất cả”.';

  @override
  String get scanSetupAppearanceTitle => 'Giao diện';

  @override
  String get scanSetupThemeLabel => 'Chủ đề';

  @override
  String get scanSetupLanguageLabel => 'Ngôn ngữ';

  @override
  String get scanSetupThemeSystem => 'Theo hệ thống';

  @override
  String get scanSetupThemeDark => 'Tối';

  @override
  String get scanSetupThemeLight => 'Sáng';

  @override
  String get scanSetupLanguageVietnamese => 'Tiếng Việt';

  @override
  String get scanSetupLanguageEnglish => 'English';

  @override
  String get scanSetupTabsTitle => 'Tab trong Thư viện';

  @override
  String get scanSetupTabsHint =>
      'Bật tab muốn hiện, kéo để sắp xếp. Ít nhất 1 tab.';

  @override
  String scanSetupTabShow(String tab) {
    return 'Hiện tab $tab';
  }

  @override
  String get scanSetupTabDrag => 'Kéo để sắp xếp';

  @override
  String get scanSetupTabLocked => 'Phải còn ít nhất một tab';

  @override
  String get scanSetupFoldersTitle => 'Thư mục nhạc';

  @override
  String get scanSetupFoldersHint =>
      'Hilody quét các thư mục này và mọi thư mục con.';

  @override
  String scanSetupFoldersHintCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Hilody quét các thư mục này · khoảng $countString bài';
  }

  @override
  String get scanSetupFoldersNeedPermission =>
      'Cấp quyền nhạc để thấy các thư mục có nhạc.';

  @override
  String get scanSetupFoldersEmpty => 'Chưa chọn thư mục nào.';

  @override
  String get scanSetupFoldersNoSystemMusic =>
      'Không tìm thấy thư mục Nhạc của hệ thống. Thêm thư mục chứa nhạc của bạn.';

  @override
  String get scanSetupAddFolder => 'Thêm thư mục';

  @override
  String get scanSetupAddFolderDialog => 'Thêm thư mục…';

  @override
  String get scanSetupFolderSuggested => 'Gợi ý';

  @override
  String scanSetupFolderRemove(String name) {
    return 'Bỏ $name';
  }

  @override
  String scanSetupFolderSongs(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài';
  }

  @override
  String get scanSetupFolderPickerTitle => 'Thêm thư mục nhạc';

  @override
  String get scanSetupFolderPickerHint =>
      'Các thư mục có nhạc mà Android tìm thấy. Nhạc vừa chép vào máy có thể chưa có ở đây cho tới khi Android quét lại.';

  @override
  String get scanSetupFolderSheetLoading => 'Đang tìm thư mục có nhạc…';

  @override
  String get scanSetupNoMusicTitle => 'Android chưa thấy bài nhạc nào';

  @override
  String get scanSetupNoMusicBody =>
      'Nhạc vừa chép vào máy thường chưa hiện cho tới khi Android quét lại.';

  @override
  String get scanSetupNoMusicCard =>
      'Android chưa thấy bài nhạc nào trong máy. Nhạc vừa chép vào thường chưa hiện cho tới khi Android quét lại.';

  @override
  String get scanSetupRescan => 'Quét lại';

  @override
  String get scanSetupRescanRow => 'Không thấy thư mục của bạn? Quét lại';

  @override
  String get scanSetupRescanning => 'Đang quét lại…';

  @override
  String get scanSetupRescanningBody =>
      'Android đang tìm nhạc trong các thư mục của bộ nhớ trong và thẻ nhớ (Music, Download trước).';

  @override
  String get scanSetupRescanningSheetNote =>
      'Đóng sheet thì Android vẫn quét tiếp.';

  @override
  String scanSetupRescanDone(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã quét lại · Android thấy $countString bài.';
  }

  @override
  String get scanSetupStillNoMusicTitle => 'Vẫn chưa thấy bài nhạc nào';

  @override
  String get scanSetupStillNoMusicBody =>
      'Android đã quét lại nhưng không thấy tệp nhạc.';

  @override
  String get scanSetupStillNoMusicTipShared =>
      'Nhạc phải nằm trong bộ nhớ chung (ví dụ Music, Download), không nằm trong Android › data của ứng dụng khác.';

  @override
  String get scanSetupStillNoMusicTipRestart =>
      'Khởi động lại điện thoại để Android quét lại toàn bộ bộ nhớ, rồi mở lại Hilody.';

  @override
  String get scanSetupStillNoMusicCard => 'Android vẫn chưa thấy bài nhạc nào.';

  @override
  String get scanSetupRescanFailed => 'Không quét lại được.';

  @override
  String get scanSetupFolderListFailedTitle =>
      'Không tải được danh sách thư mục';

  @override
  String get scanSetupFolderListFailedBody =>
      'Android không trả lời kịp hoặc báo lỗi.';

  @override
  String get scanSetupExclusionSheetLoading => 'Đang tìm thư mục con…';

  @override
  String get scanSetupExclusionListFailed =>
      'Không tải được danh sách thư mục con';

  @override
  String get scanSetupSheetCancel => 'Huỷ';

  @override
  String get scanSetupExclusionsTitle => 'Loại trừ';

  @override
  String get scanSetupExclusionsHint =>
      'Bỏ qua các thư mục con này khi quét (nhạc chuông, ghi âm…).';

  @override
  String get scanSetupExclusionsEmpty => 'Không loại trừ thư mục nào.';

  @override
  String get scanSetupAddExclusion => 'Thêm thư mục loại trừ';

  @override
  String get scanSetupAddExclusionDialog => 'Thêm thư mục loại trừ…';

  @override
  String scanSetupRefusedAlreadyChosen(String folder) {
    return '“$folder” đã được chọn.';
  }

  @override
  String scanSetupRefusedInside(String folder, String root) {
    return '“$folder” đã nằm trong “$root”.';
  }

  @override
  String scanSetupRefusedContains(String folder, String root) {
    return '“$folder” chứa “$root” đã chọn.';
  }

  @override
  String scanSetupRefusedTooBroad(String folder) {
    return '“$folder” quá rộng để quét.';
  }

  @override
  String scanSetupRefusedNotFolder(String folder) {
    return '“$folder” không phải thư mục.';
  }

  @override
  String scanSetupRefusedOutside(String folder) {
    return '“$folder” không nằm trong thư mục nhạc nào.';
  }

  @override
  String scanSetupRefusedAlreadyExcluded(String folder) {
    return '“$folder” đã được loại trừ.';
  }

  @override
  String get scanSetupWriteFailed => 'Không lưu được thay đổi này. Thử lại.';

  @override
  String get scanSetupNext => 'Tiếp tục';

  @override
  String get scanSetupNextDisabled => 'Thêm ít nhất một thư mục nhạc';

  @override
  String get scanSetupNextBusy => 'Đang hoàn tất…';

  @override
  String get scanSetupLoadFailed => 'Không tải được mục này.';

  @override
  String get scanSetupRetry => 'Thử lại';

  @override
  String get scanVolumeICloudDrive => 'iCloud Drive';

  @override
  String get scanVolumeInternal => 'Bộ nhớ trong';

  @override
  String get scanVolumeSdCard => 'Thẻ nhớ';

  @override
  String get scanVolumeUsb => 'USB';

  @override
  String get scanHomeScanning => 'Đang quét thư viện';

  @override
  String scanHomeProgress(int done, int total) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String doneString = doneNumberFormat.format(done);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Đọc tag và ảnh bìa · $doneString / $totalString bài';
  }

  @override
  String scanHomeAdded(int added) {
    final intl.NumberFormat addedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String addedString = addedNumberFormat.format(added);

    return 'Đã thêm $addedString bài';
  }

  @override
  String scanHomeAddedDetail(int albums, int artists) {
    final intl.NumberFormat albumsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String albumsString = albumsNumberFormat.format(albums);
    final intl.NumberFormat artistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String artistsString = artistsNumberFormat.format(artists);

    return '$albumsString album · $artistsString nghệ sĩ';
  }

  @override
  String get scanHomeNoTracks => 'Không tìm thấy bài nào';

  @override
  String get scanHomeChangeFolders => 'Đổi thư mục';

  @override
  String get scanHomeNoTracksDetail =>
      'Thêm thư mục khác hoặc bỏ bớt thư mục loại trừ';

  @override
  String get scanHomeFailed => 'Không quét được thư viện';

  @override
  String get scanHomeFailedDetail =>
      'Không đọc được thư mục nhạc. Kiểm tra quyền truy cập rồi thử lại.';

  @override
  String get scanHomeRetry => 'Thử lại';

  @override
  String get scanFolderPickerExcludeTitle => 'Chọn thư mục loại trừ';

  @override
  String get scanFolderPickerExcludeCaption =>
      'Bài trong thư mục bạn chọn và mọi thư mục con của nó sẽ không hiện trong thư viện. Tệp vẫn giữ nguyên.';

  @override
  String scanFolderPickerExcludeThis(String name) {
    return 'Loại trừ “$name”';
  }

  @override
  String get scanFolderPickerExcludeRoot => 'Loại trừ thư mục này';

  @override
  String get scanFolderPickerUseThis => 'Dùng thư mục này';

  @override
  String get scanFolderPickerAlreadyMusic => 'Đã là thư mục nhạc';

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
      other: '$songsString bài · $foldersString thư mục',
      zero: '$foldersString thư mục',
    );
    String _temp1 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$_temp0',
      zero: '$songsString bài',
    );
    return 'Đã là thư mục nhạc · $_temp1';
  }

  @override
  String get scanFolderPickerInsideMusic => 'Đã có trong thư mục nhạc';

  @override
  String scanFolderPickerContainsMusic(String name) {
    return 'Chứa thư mục nhạc “$name”';
  }

  @override
  String get scanFolderPickerExcluded => 'Đã loại trừ';

  @override
  String get scanFolderPickerEmpty => 'Không có thư mục con.';

  @override
  String get scanFolderPickerLoading => 'Đang tải thư mục…';

  @override
  String get scanFolderPickerFailed => 'Không tải được thư mục';

  @override
  String get scanFolderPickerUpHint => 'Lên thư mục cha';

  @override
  String scanFolderPickerLevelLabel(String title, String path) {
    return '$title, trong $path';
  }

  @override
  String get scanFolderPickerStorage => 'Bộ nhớ';

  @override
  String get playbackNavQueue => 'Hàng đợi';

  @override
  String get playbackPlay => 'Phát';

  @override
  String get playbackPause => 'Tạm dừng';

  @override
  String get playbackPauseLoading => 'Tạm dừng, đang tải';

  @override
  String get playbackLoadingText => 'Đang tải…';

  @override
  String get playbackOpenSongInfo => 'Mở Thông tin bài';

  @override
  String get playbackRowLoading => 'đang tải';

  @override
  String playbackAnnounceLoading(String title) {
    return 'Đang tải $title';
  }

  @override
  String get playbackNext => 'Bài tiếp';

  @override
  String get playbackPrevious => 'Bài trước';

  @override
  String get playbackShuffle => 'Trộn bài';

  @override
  String get playbackRepeatOff => 'Dừng ở cuối';

  @override
  String get playbackRepeatOne => 'Lặp bài này';

  @override
  String playbackRepeatTimes(int count) {
    return 'Lặp bài này thêm $count lần';
  }

  @override
  String get playbackRepeatAll => 'Lặp cả hàng đợi';

  @override
  String get playbackRepeatAllShuffled => 'Lặp cả hàng đợi, trộn lại mỗi lượt';

  @override
  String get playbackRepeatFewer => 'Bớt một lần';

  @override
  String get playbackRepeatMore => 'Thêm một lần';

  @override
  String get playbackFavoriteAdd => 'Thêm vào yêu thích';

  @override
  String get playbackFavoriteRemove => 'Bỏ khỏi yêu thích';

  @override
  String get playbackSleepTimer => 'Hẹn giờ ngủ';

  @override
  String get playbackLyrics => 'Lời bài';

  @override
  String get playbackVolume => 'Âm lượng';

  @override
  String get playbackMute => 'Tắt tiếng';

  @override
  String get playbackUnmute => 'Bật tiếng';

  @override
  String get playbackExpand => 'Mở Now Playing';

  @override
  String get playbackOpenNowPlaying => 'Mở Now Playing';

  @override
  String get playbackPlayer => 'Trình phát';

  @override
  String get playbackSeek => 'Vị trí phát';

  @override
  String get playbackSeekCancel => 'Thả để huỷ';

  @override
  String playbackPositionValue(String position, String duration) {
    return '$position trên $duration';
  }

  @override
  String playbackNoticeSkipped(String title) {
    return 'Bỏ qua “$title”: tệp không còn';
  }

  @override
  String playbackNoticeSkippedMany(String title, String others) {
    return 'Bỏ qua “$title” và $others bài nữa: tệp không còn';
  }

  @override
  String playbackNoticeFailed(String title) {
    return 'Không phát được “$title”';
  }

  @override
  String get playbackStopAndClear => 'Dừng phát';

  @override
  String get playbackBubbleShow => 'Hiện trình phát';

  @override
  String get playbackBubbleChangeStyle => 'Đổi kiểu';

  @override
  String get playbackSwitchToBubble => 'Đổi sang bong bóng';

  @override
  String get playbackStoppedAnnouncement => 'Đã dừng phát';

  @override
  String get playbackNoticeFirstTrack => 'Đây là bài đầu';

  @override
  String get playbackNoticeQueueEnd => 'Hết hàng đợi';

  @override
  String get playbackNoticeQueueEmpty => 'Hàng đợi trống';

  @override
  String get playbackNoticeFocusDenied =>
      'Không phát được: ứng dụng khác đang dùng âm thanh';

  @override
  String get playbackNoticeRepeatOff => 'Lặp: tắt';

  @override
  String get playbackNoticeRepeatAll => 'Lặp: cả hàng đợi';

  @override
  String get playbackNoticeRepeatOne => 'Lặp: bài này';

  @override
  String get playbackNoticeRepeatDropped => 'Bài đã chuyển, chưa đặt lặp';

  @override
  String get playbackNoticeRepeatThis => 'Lặp bài này';

  @override
  String get playbackRepeatAllModes => 'Mọi chế độ lặp…';

  @override
  String get playbackSidebarOpen => 'Menu';

  @override
  String get playbackSidebarClose => 'Đóng menu';

  @override
  String playbackQueueMobileCounts(int position, int total, String remaining) {
    final intl.NumberFormat positionNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String positionString = positionNumberFormat.format(position);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$positionString/$totalString · còn $remaining';
  }

  @override
  String playbackRemainingHoursMinutes(int hours, int minutes) {
    return '$hours giờ $minutes phút';
  }

  @override
  String playbackRemainingMinutes(int minutes) {
    return '$minutes phút';
  }

  @override
  String get playbackRemainingUnderMinute => 'dưới 1 phút';

  @override
  String get playbackMore => 'Thêm';

  @override
  String get playbackNowPlaying => 'Đang phát';

  @override
  String get playbackMinimize => 'Thu nhỏ';

  @override
  String get playbackQueueSelectMany => 'Chọn nhiều';

  @override
  String get playbackQueueAddTracks => 'Thêm bài';

  @override
  String get playbackQueueCleanup => 'Dọn dẹp';

  @override
  String get playbackQueueSavePlaylist => 'Lưu thành playlist';

  @override
  String get playbackQueueCleanupTitle => 'Bỏ khỏi hàng đợi';

  @override
  String get playbackCleanupDuplicates => 'Bài hát trùng lặp';

  @override
  String get playbackCleanupBefore => 'Bài trước đó';

  @override
  String get playbackCleanupAfter => 'Bài sau đó';

  @override
  String get playbackCleanupAll => 'Tất cả (trừ bài đang phát)';

  @override
  String get playbackQueueLocate => 'Về bài đang phát';

  @override
  String get playbackQueueReorder => 'Kéo để đổi thứ tự';

  @override
  String playbackQueueRemovedOne(String title) {
    return 'Đã bỏ “$title”';
  }

  @override
  String playbackQueueRemovedMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã bỏ $countString bài';
  }

  @override
  String get playbackUndo => 'Hoàn tác';

  @override
  String get playbackRowFileMissing => 'Không tìm thấy tệp';

  @override
  String get playbackRowFileUnreadable => 'Chưa đọc được tệp';

  @override
  String playbackRowSourceNoAnswer(String source) {
    return '$source chưa trả lời';
  }

  @override
  String get playbackRowInsecure =>
      'Không tạo được kết nối bảo mật tới nguồn này';

  @override
  String get playbackRowRemoved => 'Đã loại khỏi thư viện';

  @override
  String get playbackRowNoPermission => 'Thiếu quyền đọc nhạc';

  @override
  String get playbackRowPlay => 'Phát bài này';

  @override
  String get playbackRowMoveUpNext => 'Đưa lên tiếp theo';

  @override
  String get playbackRowAlreadyNext => 'Đã ở ngay tiếp theo';

  @override
  String get playbackAskAi => 'Hỏi AI';

  @override
  String get playbackRemoveFromQueue => 'Bỏ khỏi hàng đợi';

  @override
  String get playbackQueueStale => 'Bài này không còn trong hàng đợi';

  @override
  String get playbackPickArtist => 'Chọn nghệ sĩ';

  @override
  String get playbackLyricsCard => 'Lời bài hát';

  @override
  String get playbackAddToPlaylist => 'Thêm vào playlist';

  @override
  String get playbackLyricsSource => 'Nguồn lời bài';

  @override
  String get playbackTranslateLyrics => 'Dịch lời…';

  @override
  String playbackInfoSampleRate(String khz) {
    return '$khz kHz';
  }

  @override
  String playbackInfoBitrate(int kbps) {
    return '$kbps kbps';
  }

  @override
  String get playbackViewSplit => 'Chia đôi';

  @override
  String get playbackViewLyricsOnly => 'Chỉ lời';

  @override
  String get playbackViewCoverOnly => 'Chỉ bìa';

  @override
  String playbackViewSwitchTooltip(String mode) {
    return '$mode (V)';
  }

  @override
  String get playbackViewBackToSplit => 'Về Chia đôi';

  @override
  String get playbackTranslate => 'Dịch';

  @override
  String get playbackTabLyrics => 'Lời bài';

  @override
  String get playbackPanelClose => 'Đóng khung';

  @override
  String playbackQueuePanelCounts(int total, String remaining) {
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$totalString bài · còn $remaining';
  }

  @override
  String playbackQueuePanelShort(int total) {
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$totalString bài';
  }

  @override
  String playbackQueuePlayingAt(int position) {
    final intl.NumberFormat positionNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String positionString = positionNumberFormat.format(position);

    return 'Đang phát bài $positionString';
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
  String get playbackQueueEmpty => 'Hàng đợi trống';

  @override
  String get playbackNoticeRetry => 'Thử lại';

  @override
  String get playbackNoticeOpenSettings => 'Mở cài đặt';

  @override
  String playbackNoticeFailedLink(String title, String source, String code) {
    return 'Không phát được “$title”: $source không trả link phát ($code)';
  }

  @override
  String playbackNoticeFailedFormat(String title, String source) {
    return 'Không phát được “$title”: Hilody chưa phát được định dạng của $source';
  }

  @override
  String playbackNoticeFailedSecure(String title, String source) {
    return 'Không phát được “$title”: không tạo được kết nối bảo mật tới $source';
  }

  @override
  String playbackNoticeFailedGone(String title, String source) {
    return 'Bỏ qua “$title”: không còn trên $source';
  }

  @override
  String playbackNoticeFailedGoneMany(
    String title,
    String others,
    String source,
  ) {
    return 'Bỏ qua “$title” và $others bài nữa: không còn trên $source';
  }

  @override
  String playbackNoticeFailedRestricted(String title, String source) {
    return 'Bỏ qua “$title”: $source không cho bạn nghe bài này';
  }

  @override
  String playbackNoticeFailedRestrictedMany(
    String title,
    String others,
    String source,
  ) {
    return 'Bỏ qua “$title” và $others bài nữa: $source không cho bạn nghe';
  }

  @override
  String playbackNoticeStoppedRestricted(String title, String source) {
    return '$source không cho bạn nghe “$title”. Có thể do vùng hoặc gói trả phí.';
  }

  @override
  String playbackRowRestricted(String source) {
    return '$source không cho nghe';
  }

  @override
  String playbackNoticeFailedLive(String title) {
    return 'Bỏ qua “$title”: đang phát trực tiếp, Hilody chưa phát được';
  }

  @override
  String playbackNoticeFailedLiveMany(String title, String others) {
    return 'Bỏ qua “$title” và $others bài nữa: đang phát trực tiếp, Hilody chưa phát được';
  }

  @override
  String playbackNoticeStoppedLive(String title) {
    return '“$title” đang phát trực tiếp: Hilody chưa phát được.';
  }

  @override
  String get playbackRowLive => 'Trực tiếp: chưa phát được';

  @override
  String playbackNoticeFailedCode(String title, String code) {
    return 'Không phát được “$title” ($code)';
  }

  @override
  String get playbackNoticePausedOffline =>
      'Không có mạng: chưa phát được bài trực tuyến';

  @override
  String playbackNoticePausedRateLimited(
    String source,
    String length,
    String time,
  ) {
    return '$source tạm dừng $length (429). Phát tiếp được sau $time.';
  }

  @override
  String playbackNoticePauseEnded(String source) {
    return '$source đã hết tạm dừng.';
  }

  @override
  String playbackNoticePauseMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n phút',
    );
    return '$_temp0';
  }

  @override
  String playbackNoticePauseSeconds(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n giây',
    );
    return '$_temp0';
  }

  @override
  String playbackNoticePausedNeedsConfig(String source) {
    return '$source cần cấu hình trước khi phát.';
  }

  @override
  String playbackNoticePausedBusy(String source) {
    return '$source chưa trả lời: tạm dừng ở bài này.';
  }

  @override
  String playbackNoticeSourceSlow(String source) {
    return '$source trả lời chậm, vẫn đang tải…';
  }

  @override
  String playbackNoticeSkippedUnreadable(String title) {
    return 'Bỏ qua “$title”: Hilody chưa đọc được tệp';
  }

  @override
  String playbackNoticeSkippedUnreadableMany(String title, String others) {
    return 'Bỏ qua “$title” và $others bài nữa: Hilody chưa đọc được tệp';
  }

  @override
  String get playbackNoticeNextSong => 'Bài kế';

  @override
  String get playbackNoticeRescan => 'Quét lại';

  @override
  String playbackNoticeStoppedMissing(String title) {
    return 'Không tìm thấy tệp của “$title”.';
  }

  @override
  String playbackNoticeStoppedUnreadable(String title) {
    return 'Hilody chưa đọc được tệp “$title”.';
  }

  @override
  String playbackNoticeStoppedGone(String title, String source) {
    return '“$title” không còn trên $source.';
  }

  @override
  String playbackNoticeStoppedRemoved(String title) {
    return '“$title” đã được loại khỏi thư viện.';
  }

  @override
  String get playbackNoticeStoppedNoPermission =>
      'Hilody không còn quyền đọc nhạc.';

  @override
  String get playbackNoticeGrant => 'Cấp quyền';

  @override
  String get playbackNoticeStoppedRow =>
      '3 bài liền không phát được: đã tạm dừng.';

  @override
  String get playbackNoticeStoppedRowMissing =>
      '3 bài liền không tìm thấy tệp: đã tạm dừng.';

  @override
  String playbackNoticeSkippedRemoved(String title) {
    return 'Bỏ qua “$title”: plugin đã gỡ';
  }

  @override
  String playbackNoticeSkippedRemovedMany(String title, String others) {
    return 'Bỏ qua “$title” và $others bài nữa: plugin đã gỡ';
  }

  @override
  String playbackNoticeSkippedLocked(String title) {
    return 'Bỏ qua “$title”: không phát được';
  }

  @override
  String playbackNoticeSkippedLockedMany(String title, String others) {
    return 'Bỏ qua “$title” và $others bài nữa: không phát được';
  }

  @override
  String playbackNoticeSkippedOffline(String title) {
    return 'Bỏ qua “$title”: không có mạng';
  }

  @override
  String playbackNoticeSkippedOfflineMany(String title, String others) {
    return 'Bỏ qua “$title” và $others bài nữa: không có mạng';
  }

  @override
  String get playbackSoundTitle => 'Âm thanh';

  @override
  String playbackSoundSystemVolume(int percent) {
    return 'Âm lượng hệ thống $percent %';
  }

  @override
  String playbackSoundSystemVolumeSemantic(int percent) {
    return 'Âm lượng hệ thống $percent %, mở bảng âm lượng của máy';
  }

  @override
  String playbackVolumeLevel(int percent) {
    return 'Âm lượng $percent %';
  }

  @override
  String get playbackVolumeMuted => 'Âm lượng tắt tiếng';

  @override
  String get playbackVolumeOwn => 'Âm lượng của Hilody';

  @override
  String get playbackSongSpeed => 'Chỉ cho bài này';

  @override
  String playbackOtherSongsSpeed(String speed) {
    return 'Các bài khác: $speed';
  }

  @override
  String get playbackSoundSpeed => 'Tốc độ';

  @override
  String get playbackSpeedSlider => 'Tốc độ phát';

  @override
  String get playbackSpeedSlower => 'Chậm hơn 0,05';

  @override
  String get playbackSpeedFaster => 'Nhanh hơn 0,05';

  @override
  String playbackSpeedTapToType(String speed) {
    return 'Tốc độ $speed, chạm để nhập số';
  }

  @override
  String get playbackSpeedField => 'Tốc độ, từ 0,5 đến 2';

  @override
  String get playbackSoundOutput => 'Đầu ra';

  @override
  String get playbackOutputSpeaker => 'Loa điện thoại';

  @override
  String get playbackOutputWired => 'Tai nghe có dây';

  @override
  String get playbackOutputBluetooth => 'Bluetooth';

  @override
  String get playbackOutputUsb => 'USB';

  @override
  String get playbackOutputHdmi => 'HDMI';

  @override
  String get playbackOutputOther => 'Đầu ra âm thanh';

  @override
  String playbackOutputSemantic(String name) {
    return 'Đầu ra: $name. Mở bảng chọn đầu ra của hệ thống';
  }

  @override
  String get playbackOutputOpenFailed => 'Không mở được bảng chọn đầu ra.';

  @override
  String playbackSoundReplayGain(String mode) {
    return 'ReplayGain · $mode';
  }

  @override
  String get playbackSoundOpen => 'Mở Âm thanh';

  @override
  String playbackSoundOpenSpeed(String speed) {
    return 'Mở Âm thanh, tốc độ $speed';
  }

  @override
  String get playbackDeckInfo => 'Thông tin bài';

  @override
  String get playbackDeckNext => 'Bài tiếp theo';

  @override
  String playbackDeckPlays(int count) {
    return 'đã nghe $count lần';
  }

  @override
  String get playbackDeckReshuffle => 'Trộn lại từ đầu';

  @override
  String get playbackDeckPreviousPage => 'Trang trước';

  @override
  String get playbackDeckNextPage => 'Trang sau';

  @override
  String playbackDeckNextLeft(int count) {
    return 'Tiếp theo · còn $count bài';
  }

  @override
  String get playbackEqTitle => 'Bộ cân bằng';

  @override
  String playbackEqEntry(String value) {
    return 'Bộ cân bằng · $value';
  }

  @override
  String get playbackEqOff => 'Tắt';

  @override
  String get playbackEqEdited => 'Đã chỉnh';

  @override
  String get playbackEqInUse => 'Đang dùng';

  @override
  String get playbackEqOriginal => 'Đang nghe bản gốc';

  @override
  String get playbackEqCompare => 'Giữ để nghe bản gốc';

  @override
  String get playbackEqReset => 'Đặt lại';

  @override
  String get playbackEqResetDone => 'Đã đặt lại về Phẳng';

  @override
  String get playbackEqUndo => 'Hoàn tác';

  @override
  String get playbackEqZoneBass => 'Âm trầm';

  @override
  String get playbackEqZoneMid => 'Âm trung';

  @override
  String get playbackEqZoneTreble => 'Âm cao';

  @override
  String get playbackEqBands => '10 dải tần';

  @override
  String playbackEqDb(String value) {
    return '$value dB';
  }

  @override
  String get playbackEqStepDown => 'Giảm 0,5 dB';

  @override
  String get playbackEqStepUp => 'Tăng 0,5 dB';

  @override
  String get playbackEqQuick => 'Chỉnh nhanh';

  @override
  String get playbackEqQuickHint =>
      'Kéo núm sang phải để tăng, sang trái để giảm. Nhấn đúp để về 0.';

  @override
  String get playbackEqPresets => 'Preset';

  @override
  String get playbackEqSaveShort => 'Lưu…';

  @override
  String get playbackEqMore => 'Thêm';

  @override
  String get playbackEqSaveAs => 'Lưu thành preset…';

  @override
  String get playbackEqRename => 'Đổi tên…';

  @override
  String get playbackEqDelete => 'Xoá preset';

  @override
  String get playbackEqSaveTitle => 'Lưu preset';

  @override
  String get playbackEqRenameTitle => 'Đổi tên preset';

  @override
  String get playbackEqName => 'Tên';

  @override
  String get playbackEqNameTaken => 'Đã có preset tên này';

  @override
  String get playbackEqSave => 'Lưu';

  @override
  String playbackEqDeleted(String name) {
    return 'Đã xoá “$name”';
  }

  @override
  String get playbackEqAutoVolume => 'Tự giảm âm lượng';

  @override
  String playbackEqAutoVolumeDesc(String state) {
    return 'Để không vỡ tiếng khi tăng dải tần. $state.';
  }

  @override
  String playbackEqReducing(String db) {
    return 'Đang giảm $db dB';
  }

  @override
  String get playbackEqNoReduction => 'Chưa cần giảm';

  @override
  String get playbackEqAutoOff => 'Đang tắt';

  @override
  String get playbackEqPresetFlat => 'Phẳng';

  @override
  String get playbackEqPresetBass => 'Tăng trầm';

  @override
  String get playbackEqPresetTreble => 'Tăng cao';

  @override
  String get playbackEqPresetVocal => 'Giọng hát';

  @override
  String get playbackEqPresetPop => 'Pop';

  @override
  String get playbackEqPresetRock => 'Rock';

  @override
  String get playbackEqPresetEdm => 'Điện tử';

  @override
  String get playbackEqPresetJazz => 'Jazz';

  @override
  String get playbackEqPresetClassic => 'Cổ điển';

  @override
  String get playbackEqPresetNight => 'Nghe đêm';

  @override
  String get playbackEqHeadphones => 'Chỉnh theo tai nghe';

  @override
  String get playbackEqHeadphonesDesc =>
      'Chọn kiểu tai nghe, app tự đặt 10 dải cho cân';

  @override
  String get playbackEqHeadphonesIntro =>
      'App đặt 10 dải để bù chỗ thừa, chỗ thiếu của tai nghe. Dữ liệu đo: AutoEq.';

  @override
  String get playbackEqHeadphonesSearch => 'Tìm tai nghe';

  @override
  String get playbackEqHeadphonesLoading => 'Đang tải danh sách tai nghe…';

  @override
  String get playbackEqHeadphonesOffline =>
      'Cần mạng để tải danh sách tai nghe.';

  @override
  String playbackEqHeadphonesNone(String query) {
    return 'Không có “$query”. Thử tên ngắn hơn, hoặc chọn một preset.';
  }

  @override
  String get playbackEqHeadphonesInEar => 'Trong tai';

  @override
  String get playbackEqHeadphonesOverEar => 'Chụp tai';

  @override
  String get playbackEqHeadphonesEarbud => 'Nhét tai';

  @override
  String get playbackEqHeadphonesFetching => 'Đang tải số…';

  @override
  String get playbackEqHeadphonesFailed =>
      'Không tải được số của tai nghe này.';

  @override
  String get playbackEqHeadphonesRetry => 'Thử lại';

  @override
  String get playbackNoticePausedSilence => 'Đã tạm dừng vì tắt tiếng';

  @override
  String get playbackNoticeSettings => 'Cài đặt';

  @override
  String get libraryTabSongs => 'Bài hát';

  @override
  String get libraryTabAlbums => 'Album';

  @override
  String get libraryShelfSeeAll => 'Xem tất cả';

  @override
  String get libraryTabArtists => 'Nghệ sĩ';

  @override
  String get libraryTabGenres => 'Thể loại';

  @override
  String get libraryTabLanguages => 'Ngôn ngữ';

  @override
  String get libraryTabFolders => 'Thư mục';

  @override
  String get libraryTabOffline => 'Offline';

  @override
  String get libraryNavFavorites => 'Yêu thích';

  @override
  String get libraryNavHistory => 'Lịch sử';

  @override
  String get libraryNavMostPlayed => 'Phát nhiều nhất';

  @override
  String librarySongCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài',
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
      other: '$countString album',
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
      other: '$countString nghệ sĩ',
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
      other: '$countString thể loại',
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
      other: '$countString ngôn ngữ',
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
      other: '$countString thư mục',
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
  String get libraryUnitSongs => 'bài';

  @override
  String get libraryUnitAlbums => 'album';

  @override
  String get libraryUnitArtists => 'nghệ sĩ';

  @override
  String get libraryUnitGenres => 'thể loại';

  @override
  String get libraryUnitLanguages => 'ngôn ngữ';

  @override
  String get libraryUnitFolders => 'thư mục';

  @override
  String get libraryUnitMusicFolders => 'thư mục nhạc';

  @override
  String get libraryPlayAll => 'Phát';

  @override
  String get libraryShuffle => 'Phát ngẫu nhiên';

  @override
  String get libraryPlayAlbum => 'Phát cả album';

  @override
  String get libraryPlayArtist => 'Phát mọi bài';

  @override
  String get libraryFilter => 'Lọc';

  @override
  String get libraryFilterClose => 'Đóng ô lọc';

  @override
  String get libraryFilterSongsHint => 'Lọc bài hát';

  @override
  String get libraryFilterAlbumsHint => 'Lọc album';

  @override
  String get libraryFilterArtistsHint => 'Lọc nghệ sĩ';

  @override
  String get libraryFilterGenresHint => 'Lọc thể loại';

  @override
  String get libraryFilterLanguagesHint => 'Lọc ngôn ngữ';

  @override
  String get libraryFilterFoldersHint => 'Lọc trong thư mục này';

  @override
  String get libraryOrderTooltip => 'Sắp xếp';

  @override
  String get libraryOrderAscText => 'A → Z';

  @override
  String get libraryOrderDescText => 'Z → A';

  @override
  String get libraryOrderAscNumber => 'Tăng dần';

  @override
  String get libraryOrderDescNumber => 'Giảm dần';

  @override
  String get librarySortDialogTitle => 'Sắp xếp theo';

  @override
  String get librarySortChosen => 'Đã chọn';

  @override
  String get librarySortNotChosen => 'Chưa chọn';

  @override
  String get librarySortReset => 'Đặt lại';

  @override
  String get librarySortDone => 'Xong';

  @override
  String get libraryOrderReverse => 'Đảo thứ tự';

  @override
  String librarySortDragHint(String label) {
    return 'Kéo để đổi thứ tự $label';
  }

  @override
  String librarySortFlipTooltip(String word) {
    return 'Đổi chiều: $word';
  }

  @override
  String librarySortFlipSemantics(String label, String word) {
    return '$label: $word, bấm để đổi chiều';
  }

  @override
  String librarySortRemove(String label) {
    return 'Bỏ $label';
  }

  @override
  String librarySortAdd(String label) {
    return 'Thêm $label';
  }

  @override
  String get libraryOrderOldFirst => 'Cũ trước';

  @override
  String get libraryOrderNewFirst => 'Mới trước';

  @override
  String get libraryOrderFirstToLast => 'Đầu → cuối';

  @override
  String get libraryOrderLastToFirst => 'Cuối → đầu';

  @override
  String librarySortMore(String label, int count) {
    return '$label +$count';
  }

  @override
  String get librarySortAdvanced => 'Nâng cao…';

  @override
  String get librarySortTitle => 'Tên';

  @override
  String get librarySortArtist => 'Nghệ sĩ';

  @override
  String get librarySortAlbum => 'Album';

  @override
  String get librarySortYear => 'Năm';

  @override
  String get librarySortDateAdded => 'Ngày thêm';

  @override
  String get librarySortPlayCount => 'Lượt nghe';

  @override
  String get librarySortDuration => 'Thời lượng';

  @override
  String get librarySortTrackCount => 'Số bài';

  @override
  String get librarySortAlbumCount => 'Số album';

  @override
  String get librarySortTrackNumber => 'Số thứ tự';

  @override
  String get librarySortName => 'Tên';

  @override
  String get librarySortDateModified => 'Ngày sửa';

  @override
  String get librarySortPlaylistOrder => 'Thứ tự playlist';

  @override
  String get libraryViewGrid => 'Chế độ lưới';

  @override
  String get libraryViewList => 'Chế độ danh sách';

  @override
  String get libraryViewTree => 'Chế độ cây thư mục';

  @override
  String get libraryViewFlat => 'Chế độ liệt kê';

  @override
  String get libraryScanning => 'Đang quét…';

  @override
  String libraryScanningTags(int done, int total) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String doneString = doneNumberFormat.format(done);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Đang quét · $doneString / $totalString bài';
  }

  @override
  String libraryScanningTagsCount(int done) {
    final intl.NumberFormat doneNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String doneString = doneNumberFormat.format(done);

    return 'Đang quét · $doneString bài';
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

    return 'Đang lấy ảnh bìa · $doneString / $totalString';
  }

  @override
  String get libraryScanningCoversStart => 'Đang lấy ảnh bìa…';

  @override
  String get libraryEmptyTitle => 'Thư viện trống';

  @override
  String get libraryEmptyMessage =>
      'Không có bài nào trong các thư mục đã chọn.';

  @override
  String get libraryChooseFolders => 'Chọn thư mục nhạc';

  @override
  String get libraryPlayFailed => 'Không phát được';

  @override
  String get libraryNothingToPlay => 'Không có bài để phát';

  @override
  String get libraryLoadFailed => 'Không tải được danh sách';

  @override
  String get libraryNowPlaying => 'Đang phát';

  @override
  String get libraryFavoriteAdd => 'Thêm vào Yêu thích';

  @override
  String get libraryFavoriteRemove => 'Bỏ khỏi Yêu thích';

  @override
  String get libraryFavoriteFailed => 'Không đổi được Yêu thích';

  @override
  String get libraryFavoriteLabel => 'Yêu thích';

  @override
  String libraryDurationMinutes(int minutes) {
    return '$minutes phút';
  }

  @override
  String libraryDurationHours(int hours) {
    return '$hours giờ';
  }

  @override
  String librarySelectionCleared(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã bỏ chọn $countString bài',
    );
    return '$_temp0';
  }

  @override
  String get librarySelectionGone => 'Các bài đã chọn không còn trong thư viện';

  @override
  String libraryDurationHoursMinutes(int hours, int minutes) {
    return '$hours giờ $minutes phút';
  }

  @override
  String libraryAlbumStats(int songs, int minutes) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);

    return '$songsString bài • $minutes phút';
  }

  @override
  String get libraryLanguageUnknown => 'Chưa rõ';

  @override
  String get libraryLanguagesNote =>
      'Lấy từ tag ngôn ngữ của bài; bài không có tag thì Hilody tự nhận diện. Đổi trong Cài đặt › Thư viện.';

  @override
  String get libraryFoldersAll => 'Tất cả thư mục';

  @override
  String get libraryFoldersHidden => 'Các cấp bị ẩn';

  @override
  String get libraryGoToFolder => 'Đi tới thư mục';

  @override
  String get libraryVolumeInternal => 'Bộ nhớ trong';

  @override
  String get libraryVolumeSdCard => 'Thẻ SD';

  @override
  String get libraryVolumeUsb => 'Ổ USB';

  @override
  String libraryFolderCounts(int songs, int folders) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);
    final intl.NumberFormat foldersNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String foldersString = foldersNumberFormat.format(folders);

    return '$songsString bài · $foldersString thư mục';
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
      other: '$songsString bài · $foldersString thư mục',
      zero: '$foldersString thư mục',
    );
    String _temp1 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: '$_temp0',
      zero: '$songsString bài',
    );
    return '$_temp1';
  }

  @override
  String libraryMusicFolderCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString thư mục nhạc',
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
      other: '$foldersString thư mục · $songsString bài',
      zero: '$songsString bài',
    );
    String _temp1 = intl.Intl.pluralLogic(
      songs,
      locale: localeName,
      other: '$_temp0',
      zero: '$foldersString thư mục',
    );
    return '$_temp1';
  }

  @override
  String libraryFolderHeaderLabel(String name, String parent) {
    return '$name, trong $parent';
  }

  @override
  String get libraryFolderHeaderUpHint => 'Lên thư mục cha';

  @override
  String libraryFolderMenuNote(int songs, String duration) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);

    return '$songsString bài • $duration';
  }

  @override
  String get libraryFolderNoSubfolders => 'Không có thư mục con';

  @override
  String get libraryFolderNoMatch =>
      'Không có thư mục hay bài nào khớp trong thư mục này.';

  @override
  String get libraryFoldersNoMatch => 'Không có thư mục nào khớp.';

  @override
  String get libraryFolderSearchAll => 'Tìm trong mọi thư mục';

  @override
  String libraryMenuExcludeNamed(String name) {
    return 'Loại trừ “$name” khỏi thư viện';
  }

  @override
  String libraryFolderSongsHeader(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Bài trong thư mục này · $countString';
  }

  @override
  String libraryFlatSongsHeader(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài trong thư mục này (không gồm thư mục con)';
  }

  @override
  String get libraryOfflineNoteTitle => 'Không có mạng';

  @override
  String libraryOfflineNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài trực tuyến hiện mờ, phát được khi có mạng lại.';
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

    return '$keptString bài offline vẫn nghe được. $countString bài trực tuyến hiện mờ, phát được khi có mạng lại.';
  }

  @override
  String get libraryRetry => 'Thử lại';

  @override
  String get libraryPermissionMissing => 'Thiếu quyền đọc nhạc';

  @override
  String get libraryGrantPermission => 'Cấp quyền';

  @override
  String get libraryNotFoundTitle => 'Không tìm thấy';

  @override
  String get libraryNotFoundMessage => 'Mục này không còn trong thư viện.';

  @override
  String get libraryPlay => 'Phát';

  @override
  String get libraryAppearsIn => 'Xuất hiện trong';

  @override
  String libraryAlbumsOf(String name) {
    return 'Album · $name';
  }

  @override
  String libraryArtistsOf(String name) {
    return 'Nghệ sĩ · $name';
  }

  @override
  String libraryAppearsInOf(String name) {
    return 'Xuất hiện trong · $name';
  }

  @override
  String libraryAppearsInAlbumCount(int count) {
    return 'Xuất hiện trong $count album';
  }

  @override
  String get libraryLanguageNoTag => 'Không có tag ngôn ngữ';

  @override
  String get libraryShowMore => 'Xem thêm';

  @override
  String get libraryShowLess => 'Thu gọn';

  @override
  String get libraryLanguageUnknownNote =>
      'Các bài này không có tag ngôn ngữ và Hilody không nhận diện được (thường là nhạc không lời). Thêm tag ngôn ngữ trong Sửa thông tin bài, hoặc đổi cách nhận diện trong Cài đặt › Thư viện.';

  @override
  String get libraryMenuGoTo => 'Đi tới';

  @override
  String get libraryMenuGoAlbum => 'Đi tới album';

  @override
  String get libraryMenuGoArtist => 'Đi tới nghệ sĩ';

  @override
  String get libraryMenuGoAlbumArtist => 'Đi tới nghệ sĩ album';

  @override
  String get libraryMenuGoGenre => 'Đi tới thể loại';

  @override
  String get libraryMenuGoLanguage => 'Đi tới ngôn ngữ';

  @override
  String get libraryMenuGoFolder => 'Đi tới thư mục';

  @override
  String get libraryMenuKindAlbum => 'Album';

  @override
  String get libraryMenuKindArtist => 'Nghệ sĩ';

  @override
  String get libraryMenuKindAlbumArtist => 'Nghệ sĩ album';

  @override
  String get libraryMenuKindFolder => 'Thư mục';

  @override
  String get libraryMenuKindGenre => 'Thể loại';

  @override
  String get libraryMenuKindLanguage => 'Ngôn ngữ';

  @override
  String get libraryMenuKindComposer => 'Nhạc sĩ';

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
      other: '$countString nghệ sĩ album',
    );
    return '$_temp0';
  }

  @override
  String get libraryMenuArtistAlbums => 'Album của nghệ sĩ';

  @override
  String get libraryMenuReveal => 'Mở trong trình quản lý tệp';

  @override
  String get libraryMenuNoAlbum => 'Không có album';

  @override
  String get libraryMenuUntitledAlbum => 'Album không tên';

  @override
  String get libraryMenuNoArtist => 'Không có nghệ sĩ';

  @override
  String libraryMenuAppearsCount(int count) {
    return 'xuất hiện trong $count';
  }

  @override
  String get libraryMenuCopy => 'Sao chép';

  @override
  String libraryMenuCopyItem(String what) {
    return 'Sao chép $what';
  }

  @override
  String get libraryMenuCopyFieldArtistTitle => 'Nghệ sĩ – Tên bài';

  @override
  String get libraryMenuCopyFieldTitle => 'Tên bài';

  @override
  String get libraryMenuCopyFieldArtist => 'Nghệ sĩ';

  @override
  String get libraryMenuCopyFieldAlbum => 'Album';

  @override
  String get libraryMenuCopyFieldFilePath => 'Đường dẫn tệp';

  @override
  String get libraryMenuCopyFieldFolderPath => 'Đường dẫn thư mục';

  @override
  String get libraryMenuCopyFieldPath => 'Đường dẫn';

  @override
  String get libraryMenuCopyFieldLink => 'Link';

  @override
  String libraryMenuCopyFieldLinkSource(String source) {
    return 'Link $source';
  }

  @override
  String get libraryMenuCopyFieldAlbumName => 'Tên album';

  @override
  String get libraryMenuCopyFieldArtistAlbum => 'Nghệ sĩ – Album';

  @override
  String get libraryMenuCopyFieldArtistName => 'Tên nghệ sĩ';

  @override
  String get libraryMenuCopyFieldPlaylistName => 'Tên playlist';

  @override
  String get libraryMenuCopyFieldFolderName => 'Tên thư mục';

  @override
  String get libraryMenuCopyFieldGenreName => 'Tên thể loại';

  @override
  String get libraryMenuCopyFieldLanguageName => 'Tên ngôn ngữ';

  @override
  String get libraryMenuCopyFieldComposerName => 'Tên nhạc sĩ';

  @override
  String get libraryMenuCopied => 'Đã chép';

  @override
  String get libraryMenuBarShuffle => 'Ngẫu nhiên';

  @override
  String get libraryMenuBarSleepTimer => 'Hẹn giờ';

  @override
  String get libraryMenuBarLyrics => 'Lời';

  @override
  String get libraryMenuBarNext => 'Tiếp theo';

  @override
  String get libraryMenuBarQueueEnd => 'Cuối hàng';

  @override
  String get libraryMenuAddToQueueEnd => 'Thêm vào cuối hàng đợi';

  @override
  String get libraryMenuBarUnfavoriteAll => 'Bỏ thích tất cả';

  @override
  String get libraryMenuBarPlaylist => 'Playlist';

  @override
  String get libraryMenuBarNoFavoriteFolder => 'Chưa có cho thư mục';

  @override
  String get libraryMenuBarAlreadyFavorites => 'Đã ở Yêu thích';

  @override
  String get libraryMenuBarStatusUnknown => 'Chưa đọc được trạng thái';

  @override
  String get libraryMenuAddToPlaylist => 'Thêm vào playlist…';

  @override
  String get libraryMenuFavoriteAll => 'Thêm tất cả vào Yêu thích';

  @override
  String get libraryMenuEditSong => 'Sửa thông tin bài';

  @override
  String get libraryMenuEditAlbum => 'Sửa thông tin album';

  @override
  String get libraryMenuSelect => 'Chọn';

  @override
  String get libraryMenuDeselect => 'Bỏ chọn';

  @override
  String get libraryMenuAskAiSong => 'Hỏi AI về bài này';

  @override
  String get libraryMenuAskAiAlbum => 'Hỏi AI về album này';

  @override
  String get libraryMenuAskAiArtist => 'Hỏi AI về nghệ sĩ này';

  @override
  String get libraryMenuAskAiSongs => 'Hỏi AI về các bài này';

  @override
  String get libraryMenuAdvanced => 'Nâng cao';

  @override
  String get libraryMenuHide => 'Loại khỏi thư viện';

  @override
  String get libraryMenuHideNote =>
      'Giữ nguyên tệp; bỏ loại trong Cài đặt › Thư viện';

  @override
  String get libraryMenuDeleteFiles => 'Xoá tệp khỏi thiết bị';

  @override
  String get libraryMenuMoveToTrash => 'Chuyển tệp vào Thùng rác';

  @override
  String libraryMenuFileCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString tệp',
    );
    return '$_temp0';
  }

  @override
  String get libraryMenuCopyPath => 'Sao chép đường dẫn';

  @override
  String get libraryMenuExclude => 'Loại trừ khỏi thư viện';

  @override
  String get libraryMenuExcludeNote =>
      'Giữ nguyên tệp; bỏ loại trong Cài đặt › Thư viện › Loại trừ';

  @override
  String get libraryMenuIncludesSubfolders => 'Gồm thư mục con';

  @override
  String get libraryMenuPlayDirect => 'Chỉ phát bài trong thư mục này';

  @override
  String libraryMenuPlayDirectNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài',
    );
    return '$_temp0, không gồm thư mục con';
  }

  @override
  String libraryMenuSelectionTitle(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài đã chọn',
    );
    return '$_temp0';
  }

  @override
  String get libraryMenuMore => 'Tùy chọn khác';

  @override
  String get libraryMenuBack => 'Quay lại';

  @override
  String get libraryMenuPlayNext => 'Phát tiếp theo';

  @override
  String get libraryMenuPlayingNext => 'Sẽ phát tiếp theo';

  @override
  String get libraryMenuQueued => 'Đã thêm vào hàng đợi';

  @override
  String get libraryMenuQueueFailed => 'Không đổi được hàng đợi';

  @override
  String libraryMenuExcluded(String name) {
    return 'Đã loại trừ “$name” khỏi thư viện';
  }

  @override
  String get libraryMenuUndo => 'Hoàn tác';

  @override
  String get libraryMenuExcludeFailed => 'Không loại trừ được thư mục';

  @override
  String get libraryMenuUndoFailed => 'Không hoàn tác được';

  @override
  String get libraryMenuRevealFailed => 'Không mở được trình quản lý tệp';

  @override
  String get libraryMenuLoadFailed => 'Không mở được menu';

  @override
  String get libraryMenuSongInfo => 'Thông tin bài';

  @override
  String libraryMenuPluginGone(String source) {
    return 'Plugin đã gỡ · $source';
  }

  @override
  String get libraryInfoFormat => 'Định dạng';

  @override
  String get libraryInfoBitrate => 'Bitrate';

  @override
  String get libraryInfoSampleRate => 'Tần số lấy mẫu';

  @override
  String libraryInfoSampleRateValue(String khz) {
    return '$khz kHz';
  }

  @override
  String get libraryInfoBitDepth => 'Độ sâu bit';

  @override
  String libraryInfoBitDepthValue(int bits) {
    return '$bits-bit';
  }

  @override
  String get libraryInfoSize => 'Kích thước';

  @override
  String get libraryInfoPath => 'Đường dẫn';

  @override
  String get libraryInfoPlayCount => 'Số lần nghe';

  @override
  String get libraryInfoUnknown => 'Không rõ';

  @override
  String get libraryInfoGroupTags => 'Thẻ';

  @override
  String get libraryInfoGroupAudio => 'Âm thanh';

  @override
  String get libraryInfoGroupFile => 'Tệp';

  @override
  String get libraryInfoGroupYou => 'Của bạn';

  @override
  String get libraryInfoTitle => 'Tiêu đề';

  @override
  String get libraryInfoArtist => 'Nghệ sĩ';

  @override
  String get libraryInfoAlbum => 'Album';

  @override
  String get libraryInfoAlbumArtist => 'Nghệ sĩ album';

  @override
  String get libraryInfoGenre => 'Thể loại';

  @override
  String get libraryInfoComposer => 'Nhà soạn nhạc';

  @override
  String get libraryInfoReleased => 'Ngày phát hành';

  @override
  String get libraryInfoTrackNo => 'Số bài';

  @override
  String get libraryInfoDisc => 'Đĩa';

  @override
  String get libraryInfoLanguage => 'Ngôn ngữ';

  @override
  String get libraryInfoComment => 'Bình luận';

  @override
  String get libraryInfoDescription => 'Mô tả';

  @override
  String get libraryInfoDuration => 'Thời lượng';

  @override
  String get libraryInfoCodec => 'Codec';

  @override
  String get libraryInfoChannels => 'Kênh';

  @override
  String get libraryInfoReplayGain => 'ReplayGain';

  @override
  String libraryInfoReplayGainTrack(String gain) {
    return 'Bài $gain dB';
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
  String get libraryInfoMusicFolder => 'Thư mục nhạc';

  @override
  String get libraryInfoModified => 'Ngày sửa tệp';

  @override
  String get libraryInfoAdded => 'Ngày thêm';

  @override
  String get libraryInfoFavorite => 'Yêu thích';

  @override
  String get libraryInfoRating => 'Đánh giá';

  @override
  String get libraryInfoSkips => 'Bỏ qua';

  @override
  String get libraryInfoFirstPlayed => 'Nghe lần đầu';

  @override
  String get libraryInfoLastPlayed => 'Nghe gần nhất';

  @override
  String get libraryInfoNeverPlayed => 'Chưa nghe lần nào';

  @override
  String get libraryInfoFavoriteOn => 'Đã thích';

  @override
  String get libraryInfoFavoriteOff => 'Chưa thích';

  @override
  String get libraryInfoUnknownArtist => 'Không rõ nghệ sĩ';

  @override
  String get libraryInfoAutoDetected => 'tự nhận';

  @override
  String get libraryInfoThisYear => 'năm nay';

  @override
  String get libraryInfoMono => 'Mono';

  @override
  String get libraryInfoStereo => 'Stereo';

  @override
  String libraryInfoYearsAgo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count năm trước',
    );
    return '$_temp0';
  }

  @override
  String libraryInfoChannelCount(int count) {
    return '$count kênh';
  }

  @override
  String libraryInfoTimes(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lần',
    );
    return '$_temp0';
  }

  @override
  String libraryInfoBitrateAverage(int kbps) {
    return '$kbps kbps (trung bình)';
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
      other: 'Hiện $count trường trống',
    );
    return '$_temp0';
  }

  @override
  String get libraryInfoHideEmpty => 'Ẩn trường trống';

  @override
  String get libraryInfoNoEmpty => 'Không có trường trống';

  @override
  String libraryInfoEmptyBadge(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count trường trống',
    );
    return '$_temp0';
  }

  @override
  String get libraryInfoMissingTitle => 'Không tìm thấy tệp';

  @override
  String get libraryInfoEditedTooltip => 'Đã sửa trong Hilody · mở để sửa';

  @override
  String libraryInfoEditedSpoken(String label) {
    return '$label đã sửa trong Hilody, mở để sửa';
  }

  @override
  String libraryInfoMissingBody(String date) {
    return 'Mất từ $date. Bài vẫn trong thư viện với thông tin lần đọc cuối; sẽ có lại khi tệp quay về và quét lại.';
  }

  @override
  String get libraryInfoMissingBodyNoDate =>
      'Bài vẫn trong thư viện với thông tin lần đọc cuối; sẽ có lại khi tệp quay về và quét lại.';

  @override
  String get libraryInfoScanErrorTitle => 'Không đọc được thẻ';

  @override
  String get libraryInfoScanErrorBody =>
      'Tệp hỏng hoặc có định dạng Hilody chưa đọc được thẻ.';

  @override
  String get libraryInfoTaglessTitle => 'Tệp này thiếu hầu hết thẻ';

  @override
  String get libraryInfoTaglessBody =>
      'Không có nghệ sĩ, album, thể loại, năm. Tiêu đề lấy từ tên tệp. Sửa thẻ ở menu bài › Sửa thông tin bài.';

  @override
  String libraryInfoCopied(String value) {
    return 'Đã chép: $value';
  }

  @override
  String libraryInfoGoArtist(String name) {
    return 'Mở trang nghệ sĩ $name';
  }

  @override
  String libraryInfoGoAlbum(String name) {
    return 'Mở trang album $name';
  }

  @override
  String libraryInfoGoGenre(String name) {
    return 'Mở trang thể loại $name';
  }

  @override
  String libraryInfoGoLanguage(String name) {
    return 'Mở trang ngôn ngữ $name';
  }

  @override
  String get libraryInfoMore => 'Tùy chọn khác';

  @override
  String get libraryInfoClose => 'Đóng';

  @override
  String get libraryInfoLoadFailed => 'Không đọc được thông tin bài';

  @override
  String get libraryInfoGroupSource => 'Nguồn';

  @override
  String get libraryInfoSourcePlugin => 'Plugin';

  @override
  String get libraryInfoSourceLink => 'Liên kết';

  @override
  String get libraryInfoSourceCode => 'Mã bài';

  @override
  String libraryInfoGoPlugin(String name) {
    return 'Mở trang plugin $name';
  }

  @override
  String libraryInfoOpenOn(String source) {
    return 'Mở trên $source';
  }

  @override
  String get libraryInfoOpenLinkFailed => 'Không mở được link';

  @override
  String libraryInfoSourceGoneTitle(String source) {
    return 'Plugin $source đã gỡ';
  }

  @override
  String get libraryInfoSourceGoneBody =>
      'Bài vẫn trong playlist, Yêu thích và Lịch sử với thông tin đã lưu.';

  @override
  String libraryInfoSourceGoneReinstall(String source) {
    return 'Cài lại $source để phát bài này.';
  }

  @override
  String get libraryInfoSourceGoneReinstallBare =>
      'Cài lại plugin để phát bài này.';

  @override
  String get libraryPanelLabel => 'Các bài đã chọn';

  @override
  String get libraryPanelClear => 'Bỏ chọn tất cả';

  @override
  String get libraryPanelPlayAll => 'Phát tất cả bài đã chọn';

  @override
  String get libraryPanelEdit => 'Sửa thông tin';

  @override
  String get libraryPanelAddToPlaylist => 'Thêm vào playlist…';

  @override
  String get libraryPanelMore => 'Tùy chọn cho các bài đã chọn';

  @override
  String get libraryPanelSelectAll => 'Chọn tất cả bài ở màn này';

  @override
  String get libraryPanelExpand => 'Mở danh sách đã chọn';

  @override
  String get libraryPanelCollapse => 'Thu gọn';

  @override
  String get libraryPanelReorder => 'Kéo để đổi thứ tự phát';

  @override
  String get libraryMenuCopyFailed => 'Không sao chép được';

  @override
  String get libraryActionFailed => 'Không thực hiện được thao tác';

  @override
  String get libraryRowPluginGone => 'Plugin đã gỡ';

  @override
  String get libraryRowCannotPlay => 'Không phát được';

  @override
  String libraryRowPluginGoneTap(String source) {
    return 'Plugin $source đã gỡ.';
  }

  @override
  String get libraryRowPluginGoneTapBare => 'Plugin đã gỡ.';

  @override
  String libraryRowSourceNoteCannotPlay(String source) {
    return 'Nguồn: $source, không phát được';
  }

  @override
  String libraryRowSourceNote(String source) {
    return 'Nguồn: $source';
  }

  @override
  String libraryGroupDurationBelow(int min) {
    return '< $min phút';
  }

  @override
  String libraryGroupDurationBetween(int from, int to) {
    return '$from–$to phút';
  }

  @override
  String libraryGroupDurationFrom(int min) {
    return '≥ $min phút';
  }

  @override
  String libraryGroupPlaysAtLeast(int n) {
    return '$n+ lượt';
  }

  @override
  String libraryGroupPlaysRange(int from, int to) {
    return '$from–$to lượt';
  }

  @override
  String get libraryGroupPlaysNone => 'Chưa nghe';

  @override
  String libraryGroupCountAtLeast(int n) {
    return '$n+';
  }

  @override
  String libraryGroupCountRange(int from, int to) {
    return '$from–$to';
  }

  @override
  String get libraryGroupNoAlbum => 'Không có album';

  @override
  String libraryGroupDisc(int n) {
    return 'Đĩa $n';
  }

  @override
  String get libraryJumpTitle => 'Nhảy tới';

  @override
  String libraryJumpSubtitle(String sort, int count, String unit) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Sắp theo $sort · $countString $unit';
  }

  @override
  String get libraryFastScrollLabel => 'Cuộn nhanh';

  @override
  String libraryTypeAheadFound(String what, String prefix) {
    return 'Nhảy tới $what: $prefix';
  }

  @override
  String libraryTypeAheadNone(String what, String prefix) {
    return 'Không có $what bắt đầu bằng $prefix';
  }

  @override
  String get libraryTypeAheadSongTitle => 'tên bài';

  @override
  String get libraryUnitItems => 'mục';

  @override
  String libraryItemCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString mục',
    );
    return '$_temp0';
  }

  @override
  String get libraryVariousArtists => 'Nhiều nghệ sĩ';

  @override
  String get librarySinglesAndEps => 'Đĩa đơn & EP';

  @override
  String librarySinglesOf(String name) {
    return 'Đĩa đơn & EP · $name';
  }

  @override
  String librarySingleEpCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString đĩa đơn & EP',
    );
    return '$_temp0';
  }

  @override
  String get libraryReleaseSingle => 'Đĩa đơn';

  @override
  String get libraryReleaseEp => 'EP';

  @override
  String get libraryArtistRoleTooltip => 'Chọn vai trò nghệ sĩ';

  @override
  String libraryArtistRoleLabel(String role) {
    return 'Vai trò: $role';
  }

  @override
  String get libraryRoleArtist => 'Nghệ sĩ';

  @override
  String get libraryRoleAlbumArtist => 'Nghệ sĩ album';

  @override
  String get libraryRoleComposer => 'Nhà soạn nhạc';

  @override
  String libraryAlbumArtistCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString nghệ sĩ album',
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
      other: '$countString nhà soạn nhạc',
    );
    return '$_temp0';
  }

  @override
  String get libraryUnitAlbumArtists => 'nghệ sĩ album';

  @override
  String get libraryUnitComposers => 'nhà soạn nhạc';

  @override
  String get libraryMenuGoComposer => 'Đi tới nhà soạn nhạc';

  @override
  String libraryInfoGoComposer(String name) {
    return 'Mở trang nhà soạn nhạc $name';
  }

  @override
  String libraryHideOne(String title) {
    return 'Đã loại “$title” khỏi thư viện';
  }

  @override
  String libraryHideMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã loại $countString bài khỏi thư viện';
  }

  @override
  String get libraryHideFailed => 'Không loại được bài';

  @override
  String get libraryMenuAddToLibrary => 'Thêm vào thư viện';

  @override
  String get libraryMenuRemoveFromLibrary => 'Bỏ khỏi thư viện';

  @override
  String libraryMenuOnlineSongsNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài trực tuyến',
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

    return '$localString bài trong máy: giữ tệp · $remoteString bài trực tuyến: bỏ hẳn';
  }

  @override
  String get libraryRemoveTitleOne => 'Bỏ khỏi thư viện?';

  @override
  String libraryRemoveTitleMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Bỏ $countString bài khỏi thư viện?',
    );
    return '$_temp0';
  }

  @override
  String libraryRemoveBodyOne(String title) {
    return '“$title” sẽ không còn trong Thư viện.';
  }

  @override
  String libraryRemoveBodyGroup(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài của “$name” sẽ không còn trong Thư viện.',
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
      other: '$countString bài sẽ không còn trong Thư viện.',
    );
    return '$_temp0';
  }

  @override
  String get libraryRemoveLossOneBoth =>
      'Bài cũng bị bỏ khỏi Yêu thích và playlist, nhưng vẫn còn trong Lịch sử.';

  @override
  String get libraryRemoveLossOnePlaylist =>
      'Bài cũng bị bỏ khỏi playlist, nhưng vẫn còn trong Lịch sử.';

  @override
  String get libraryRemoveLossOneFavorite =>
      'Bài cũng bị bỏ khỏi Yêu thích, nhưng vẫn còn trong Lịch sử.';

  @override
  String libraryRemoveLossManyBoth(int favorites, int playlists) {
    final intl.NumberFormat favoritesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String favoritesString = favoritesNumberFormat.format(favorites);
    final intl.NumberFormat playlistsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playlistsString = playlistsNumberFormat.format(playlists);

    return '$favoritesString bài cũng bị bỏ khỏi Yêu thích, $playlistsString bài bị bỏ khỏi playlist; các bài vẫn còn trong Lịch sử.';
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
          '$favoritesString bài cũng bị bỏ khỏi Yêu thích; các bài vẫn còn trong Lịch sử.',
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
          '$playlistsString bài cũng bị bỏ khỏi playlist; các bài vẫn còn trong Lịch sử.',
    );
    return '$_temp0';
  }

  @override
  String get libraryRemoveSavedOne =>
      'Bài cũng rời album / playlist đã lưu và không tự thêm lại.';

  @override
  String libraryRemoveSavedMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$countString bài cũng rời album / playlist đã lưu và không tự thêm lại.',
    );
    return '$_temp0';
  }

  @override
  String libraryRemoveLossAndSavedOne(String kind) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'both': 'Yêu thích và playlist',
      'playlist': 'playlist',
      'other': 'Yêu thích',
    });
    return 'Bài cũng bị bỏ khỏi $_temp0, nhưng vẫn còn trong Lịch sử, và rời album / playlist đã lưu (không tự thêm lại).';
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

    String _temp0 = intl.Intl.selectLogic(kind, {
      'both':
          '$favoritesString bài cũng bị bỏ khỏi Yêu thích, $playlistsString bài bị bỏ khỏi playlist; các bài vẫn còn trong Lịch sử',
      'playlist':
          '$playlistsString bài cũng bị bỏ khỏi playlist; các bài vẫn còn trong Lịch sử',
      'other':
          '$favoritesString bài cũng bị bỏ khỏi Yêu thích; các bài vẫn còn trong Lịch sử',
    });
    return '$_temp0, và $savedString bài rời album / playlist đã lưu (không tự thêm lại).';
  }

  @override
  String libraryRemoveConfirmMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Bỏ $countString bài',
    );
    return '$_temp0';
  }

  @override
  String get libraryAddedToLibrary => 'Đã thêm vào thư viện';

  @override
  String libraryAddedManyToLibrary(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã thêm $countString bài vào thư viện',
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
      other: 'Đã thêm $addedString bài ($alreadyString bài đã có)',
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
      other: 'Đã thêm $countString bài của “$name” vào thư viện',
    );
    return '$_temp0';
  }

  @override
  String libraryAddedCappedToLibrary(String name, int cap) {
    final intl.NumberFormat capNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String capString = capNumberFormat.format(cap);

    return 'Đã thêm $capString bài đầu của “$name” vào thư viện (tối đa $capString bài mỗi lần).';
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
          'Đã thêm $countString bài vào thư viện (tối đa $capString bài mỗi lần).',
    );
    return '$_temp0';
  }

  @override
  String get libraryUnsaveStayNote =>
      'Bài đã ♥, trong playlist hoặc thêm riêng vẫn ở lại.';

  @override
  String get libraryAddToLibraryFailed => 'Không thêm được bài vào thư viện';

  @override
  String libraryRemovedOne(String title) {
    return 'Đã bỏ “$title” khỏi thư viện';
  }

  @override
  String libraryRemovedMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã bỏ $countString bài khỏi thư viện',
    );
    return '$_temp0';
  }

  @override
  String get libraryRemoveFailed => 'Không bỏ được bài khỏi thư viện';

  @override
  String libraryMixedHideTitle(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Loại $countString bài khỏi thư viện?',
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
          '$countString bài trong máy vào Đã loại; tệp giữ nguyên, đưa lại được ở Cài đặt › Thư viện › Đã loại.',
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
      other: '$countString bài trực tuyến bị bỏ khỏi Thư viện.',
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

    return '$favoritesString bài cũng bị bỏ khỏi Yêu thích, $playlistsString bài bị bỏ khỏi playlist.';
  }

  @override
  String libraryMixedLossFavorite(int favorites) {
    final intl.NumberFormat favoritesNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String favoritesString = favoritesNumberFormat.format(favorites);

    String _temp0 = intl.Intl.pluralLogic(
      favorites,
      locale: localeName,
      other: '$favoritesString bài cũng bị bỏ khỏi Yêu thích.',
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
      other: '$playlistsString bài cũng bị bỏ khỏi playlist.',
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

    String _temp0 = intl.Intl.selectLogic(kind, {
      'both':
          '$favoritesString bài cũng bị bỏ khỏi Yêu thích, $playlistsString bài bị bỏ khỏi playlist',
      'playlist': '$playlistsString bài cũng bị bỏ khỏi playlist',
      'other': '$favoritesString bài cũng bị bỏ khỏi Yêu thích',
    });
    return '$_temp0, và $savedString bài rời album / playlist đã lưu (không tự thêm lại).';
  }

  @override
  String libraryMixedHideConfirm(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Loại $countString bài',
    );
    return '$_temp0';
  }

  @override
  String get libraryUnfavoriteTitleOne => 'Bỏ khỏi Yêu thích?';

  @override
  String libraryUnfavoriteTitleMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Bỏ $countString bài khỏi Yêu thích?',
    );
    return '$_temp0';
  }

  @override
  String libraryUnfavoriteBodyOne(String title) {
    return '“$title” sẽ không còn trong Yêu thích.';
  }

  @override
  String libraryUnfavoriteBodyMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài sẽ không còn trong Yêu thích.',
    );
    return '$_temp0';
  }

  @override
  String get libraryUnfavoriteAlsoRemoveOne => 'Bỏ luôn khỏi thư viện';

  @override
  String libraryUnfavoriteAlsoRemoveMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Bỏ luôn $countString bài trực tuyến khỏi thư viện',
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
      other: 'Đã bỏ $countString bài khỏi Yêu thích',
    );
    return '$_temp0';
  }

  @override
  String libraryUnfavoritedAndRemovedOne(String title) {
    return 'Đã bỏ “$title” khỏi Yêu thích và thư viện';
  }

  @override
  String libraryUnfavoritedAndRemovedMany(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã bỏ $countString bài khỏi Yêu thích và thư viện',
    );
    return '$_temp0';
  }

  @override
  String get libraryFavoriteAddedWithLibrary =>
      'Đã thêm vào Yêu thích và Thư viện';

  @override
  String get libraryAiNotForSong => 'Nguồn này không cho dùng với AI';

  @override
  String get libraryAiNotForSongs => 'Nguồn các bài này không cho dùng với AI';

  @override
  String get librarySourceRetrying => 'Đang thử lại';

  @override
  String librarySourceBusyUntil(String time) {
    return 'Đang bận · thử lại lúc $time';
  }

  @override
  String librarySourcesSearching(int count) {
    return 'Đang tìm ở $count nguồn nữa';
  }

  @override
  String get playlistFavoritesName => 'Yêu thích';

  @override
  String get playlistDefaultName => 'Playlist mới';

  @override
  String playlistCopyName(String name) {
    return '$name (bản sao)';
  }

  @override
  String playlistFavoritesCopyName(String date) {
    return 'Yêu thích ($date)';
  }

  @override
  String get playlistYours => 'Playlist của bạn';

  @override
  String playlistCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString playlist';
  }

  @override
  String playlistTrackCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài',
      zero: 'Trống',
    );
    return '$_temp0';
  }

  @override
  String playlistEditedOn(String date) {
    return 'Sửa $date';
  }

  @override
  String get playlistFilterHint => 'Lọc playlist';

  @override
  String get playlistFilterNoMatch => 'Không có playlist nào khớp.';

  @override
  String get playlistsEmptyTitle => 'Chưa có playlist';

  @override
  String get playlistsEmptyMessage =>
      'Tạo playlist để giữ bài theo thứ tự của riêng bạn, hoặc nhập một tệp M3U.';

  @override
  String get playlistCreateAction => 'Tạo playlist';

  @override
  String get playlistImportM3uAction => 'Nhập tệp M3U…';

  @override
  String get playlistHubStats => 'Thống kê';

  @override
  String get playlistFabOpen => 'Tạo';

  @override
  String get playlistFabClose => 'Đóng';

  @override
  String get playlistFabNew => 'Playlist mới';

  @override
  String get playlistFabImport => 'Nhập tệp M3U';

  @override
  String get playlistFabSmart => 'Smart playlist';

  @override
  String get playlistFilterSongsNoMatch => 'Không có bài nào khớp.';

  @override
  String get playlistDragHandle => 'Kéo để đổi thứ tự';

  @override
  String get playlistNotInLibrary => 'Không có trong thư viện';

  @override
  String playlistUnavailableNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài không có trong thư viện: hiện mờ và được bỏ qua khi phát.';
  }

  @override
  String playlistRemoveUnavailableAction(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Bỏ $countString bài';
  }

  @override
  String get playlistEmptyTitle => 'Playlist trống';

  @override
  String get playlistEmptyMessage =>
      'Thêm bài từ menu của bất kỳ bài, album hay nghệ sĩ nào (Thêm vào playlist…), hoặc chọn nhiều bài rồi thêm một lần.';

  @override
  String get playlistFavoritesEmptyTitle => 'Chưa có bài yêu thích';

  @override
  String get playlistFavoritesEmptyMessage =>
      'Bấm [icon] trên một bài để thêm vào đây.';

  @override
  String get playlistFavoritesEmptyIconLabel => 'yêu thích';

  @override
  String get playlistNotFoundTitle => 'Không tìm thấy playlist';

  @override
  String get playlistNotFoundMessage => 'Có thể nó đã bị xoá.';

  @override
  String get playlistSaveFailed => 'Không lưu được playlist';

  @override
  String get playlistMenuGoTo => 'Đi tới playlist';

  @override
  String get playlistMenuGoToFavorites => 'Đi tới Yêu thích';

  @override
  String get playlistMenuAskAi => 'Hỏi AI về playlist này';

  @override
  String get playlistMenuEdit => 'Sửa playlist';

  @override
  String get playlistMenuEditHint => 'Đổi tên, mô tả và ảnh bìa.';

  @override
  String get playlistMenuChangeCover => 'Đổi ảnh playlist';

  @override
  String get playlistMenuDelete => 'Xoá playlist';

  @override
  String get playlistMenuDeleteHint => 'Tệp nhạc giữ nguyên';

  @override
  String get playlistMenuDuplicate => 'Nhân bản playlist';

  @override
  String get playlistMenuExportM3u => 'Xuất tệp M3U…';

  @override
  String get playlistMenuExportM3uHint => 'Đường dẫn tuyệt đối';

  @override
  String get playlistMenuExportM3uRelative => 'Xuất M3U, đường dẫn tương đối…';

  @override
  String get playlistMenuExportM3uRelativeHint =>
      'Để tệp .m3u8 cạnh thư mục nhạc: chép cả thư mục sang máy khác vẫn mở được.';

  @override
  String get playlistMenuRemoveDuplicates => 'Bỏ bài trùng';

  @override
  String playlistMenuRemoveDuplicatesHint(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài lặp lại · giữ lần đầu';
  }

  @override
  String get playlistMenuRemoveUnavailable => 'Bỏ bài không còn tệp';

  @override
  String playlistMenuRemoveUnavailableHint(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài không có trong thư viện';
  }

  @override
  String get playlistMenuSaveAs => 'Lưu thành playlist';

  @override
  String get playlistMenuClearFavorites => 'Bỏ hết khỏi Yêu thích';

  @override
  String playlistMenuClearFavoritesHint(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài · tệp nhạc giữ nguyên';
  }

  @override
  String get playlistMenuMove => 'Dời chỗ';

  @override
  String get playlistMenuMoveUp => 'Lên một bậc';

  @override
  String get playlistMenuMoveDown => 'Xuống một bậc';

  @override
  String get playlistMenuRemoveEntry => 'Bỏ khỏi playlist';

  @override
  String get playlistMenuRemoveFavorite => 'Bỏ khỏi Yêu thích';

  @override
  String playlistRemovedEntry(String title) {
    return 'Đã bỏ “$title”';
  }

  @override
  String playlistRemovedFavorite(String title) {
    return 'Đã bỏ “$title” khỏi Yêu thích';
  }

  @override
  String playlistRemovedDuplicates(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã bỏ $countString bài trùng';
  }

  @override
  String playlistRemovedUnavailable(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã bỏ $countString bài không còn tệp';
  }

  @override
  String get playlistClearedFavorites => 'Đã bỏ hết khỏi Yêu thích';

  @override
  String get playlistSaved => 'Đã lưu playlist';

  @override
  String playlistDuplicated(String name) {
    return 'Đã tạo “$name”';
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
      other: ', bỏ qua $skippedString',
      zero: '',
    );
    return 'Đã thêm $addedString bài vào Yêu thích$_temp0';
  }

  @override
  String get playlistCreateTitle => 'Playlist mới';

  @override
  String get playlistCreateConfirm => 'Tạo';

  @override
  String get playlistEditTitle => 'Sửa playlist';

  @override
  String get playlistNameLabel => 'Tên';

  @override
  String get playlistDescriptionLabel => 'Mô tả';

  @override
  String get playlistDescriptionHint => 'Thêm mô tả (không bắt buộc)';

  @override
  String get playlistNameEmpty => 'Tên không được để trống';

  @override
  String get playlistNameTooLong => 'Quá dài';

  @override
  String get playlistDescriptionTooLong => 'Quá dài';

  @override
  String get playlistCoverChoose => 'Đổi ảnh bìa…';

  @override
  String get playlistCoverAuto => 'Bìa tự động';

  @override
  String get playlistCoverUsingAuto => 'Đang dùng bìa tự động';

  @override
  String get playlistCoverAutoHint =>
      'Bìa tự động ghép bìa của 4 album đầu trong playlist.';

  @override
  String playlistDeleteTitle(String name) {
    return 'Xoá “$name”?';
  }

  @override
  String playlistDeleteBody(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Playlist có $countString bài. Các bài vẫn ở trong thư viện.';
  }

  @override
  String get playlistDeleteConfirm => 'Xoá';

  @override
  String get playlistClearFavoritesTitle => 'Bỏ hết khỏi Yêu thích?';

  @override
  String playlistClearFavoritesBody(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài sẽ bỏ khỏi Yêu thích. Các bài vẫn ở trong thư viện.';
  }

  @override
  String get playlistClearFavoritesConfirm => 'Bỏ hết';

  @override
  String get playlistCancel => 'Huỷ';

  @override
  String get playlistSave => 'Lưu';

  @override
  String get playlistClose => 'Đóng';

  @override
  String get playlistConfirm => 'Xác nhận';

  @override
  String get playlistPickerTitle => 'Thêm vào playlist';

  @override
  String playlistPickerSubtitle(int songs, String source) {
    final intl.NumberFormat songsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String songsString = songsNumberFormat.format(songs);

    return '$songsString bài · $source';
  }

  @override
  String playlistPickerFrom(String name) {
    return 'từ $name';
  }

  @override
  String playlistPickerSelectedSongs(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài đã chọn';
  }

  @override
  String get playlistPickerFavoritesHint => 'Bài đã có được bỏ qua.';

  @override
  String get playlistPickerNew => 'Playlist mới…';

  @override
  String get playlistPickerNewConfirm => 'Thêm vào danh sách';

  @override
  String get playlistPickerNewBadge => 'Mới';

  @override
  String get playlistPickerNewHint => 'Tạo khi bấm Thêm';

  @override
  String playlistPickerEmpty(String button) {
    return 'Chưa có playlist nào. Bấm “$button” ở trên để tạo.';
  }

  @override
  String get playlistPickerHasThis => 'đã có bài này';

  @override
  String playlistPickerHasSome(int have, int total) {
    final intl.NumberFormat haveNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String haveString = haveNumberFormat.format(have);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'đã có $haveString / $totalString bài';
  }

  @override
  String get playlistPickerNoneSelected => 'Chọn một hoặc nhiều playlist';

  @override
  String playlistPickerSelected(int count) {
    return '$count đã chọn';
  }

  @override
  String get playlistPickerAdd => 'Thêm vào';

  @override
  String get playlistAlreadyTitle => 'Đã có trong playlist';

  @override
  String get playlistAlreadySkip => 'Chỉ thêm bài chưa có';

  @override
  String get playlistAlreadySkipHint => 'Bài đã có giữ nguyên';

  @override
  String get playlistAlreadyMove => 'Thêm tất cả, bỏ bản cũ';

  @override
  String get playlistAlreadyMoveHint => 'Bài đã có chuyển xuống cuối';

  @override
  String get playlistAlreadyAll => 'Thêm tất cả';

  @override
  String get playlistAlreadyAllHint => 'Bài đã có sẽ lặp lại';

  @override
  String get playlistAlreadyAppliesToAll => 'Lựa chọn áp dụng cho tất cả.';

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
      newPlaylists,
      locale: localeName,
      other: ' ($newPlaylists mới)',
      zero: '',
    );
    String _temp1 = intl.Intl.pluralLogic(
      skipped,
      locale: localeName,
      other: ', bỏ qua $skippedString',
      zero: '',
    );
    return 'Đã thêm $songsString bài vào $playlists playlist$_temp0$_temp1';
  }

  @override
  String playlistAddedGone(int count) {
    return '$count playlist đã bị xoá trong lúc đó';
  }

  @override
  String get playlistAddFailed => 'Không thêm được vào playlist';

  @override
  String get playlistM3uFileTypes => 'Tệp playlist';

  @override
  String playlistM3uImported(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã nhập $countString bài vào $name';
  }

  @override
  String get playlistM3uReportTitle => 'Đã nhập playlist';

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

    return 'Đã thêm $addedString / $totalString dòng của $file vào playlist “$name”.';
  }

  @override
  String playlistM3uReportNotInLibrary(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài chưa có trong thư viện: sẽ hiện ra sau lần quét thư viện tới.';
  }

  @override
  String playlistM3uReportUnresolved(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString dòng không phải tệp nhạc trong máy hoặc nằm ngoài các thư mục nhạc (thêm thư mục đó trong Cài đặt › Thư viện):';
  }

  @override
  String playlistM3uReportSkipped(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString dòng là tệp mà thư viện bỏ qua khi quét (nằm trong thư mục ẩn, hoặc ngắn hơn 30 giây khi bật “Bỏ qua bài ngắn” trong Cài đặt › Thư viện):';
  }

  @override
  String playlistM3uReportNoBase(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString dòng dùng đường dẫn tương đối, nhưng tệp playlist không nằm trong bộ nhớ trong nên không biết chúng bắt đầu từ thư mục nào. Chép tệp playlist vào cạnh thư mục nhạc rồi nhập lại:';
  }

  @override
  String get playlistM3uAllOutside =>
      'Các bài của playlist này nằm ngoài các thư mục nhạc. Thêm thư mục đó trong Cài đặt › Thư viện rồi nhập lại. Chưa nhập gì.';

  @override
  String playlistM3uReportLine(int line, String text) {
    return 'Dòng $line: $text';
  }

  @override
  String playlistM3uReportMore(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'và $countString dòng nữa';
  }

  @override
  String get playlistM3uOpenPlaylist => 'Mở playlist';

  @override
  String get playlistM3uNothingFound =>
      'Không tìm thấy tệp nhạc nào của playlist này trong máy. Chưa nhập gì.';

  @override
  String get playlistM3uTooLarge => 'Tệp quá lớn, không phải playlist.';

  @override
  String get playlistM3uReadFailed => 'Không đọc được tệp.';

  @override
  String playlistM3uExported(int count, String file) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã lưu $countString bài vào $file';
  }

  @override
  String playlistM3uReplaceTitle(String file) {
    return 'Thay tệp $file?';
  }

  @override
  String get playlistM3uExportFailed => 'Không lưu được tệp.';

  @override
  String get playlistDiscardTitle => 'Bỏ lựa chọn?';

  @override
  String get playlistDiscardKeep => 'Chọn tiếp';

  @override
  String get playlistDiscardConfirm => 'Bỏ';

  @override
  String get plScreensFavoritesLine => 'Bài bạn bấm';

  @override
  String get plScreensFavoritesLineSemantics => 'Bài bạn bấm yêu thích';

  @override
  String plScreensDeleted(String name) {
    return 'Đã xoá “$name”';
  }

  @override
  String get plScreensDeleteFailed => 'Không xoá được playlist';

  @override
  String plScreensCharCount(int count, int max) {
    return '$count / $max';
  }

  @override
  String get plScreensCoverFailed => 'Không đổi được ảnh bìa';

  @override
  String get plScreensDuplicateCopyCover => 'Chép cả ảnh bìa tự chọn';

  @override
  String get plScreensDuplicateConfirm => 'Nhân bản';

  @override
  String get plScreensPlay => 'Phát playlist';

  @override
  String get plScreensEditList => 'Sửa danh sách';

  @override
  String get plScreensEditDone => 'Xong';

  @override
  String plScreensEditBarLead(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài · Thứ tự playlist';
  }

  @override
  String get plScreensUnitPlaylists => 'playlist';

  @override
  String plAddMovedSuffix(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: ', bỏ $countString bản cũ',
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
      other: ', bỏ qua $countString',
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
      other: '$countString bài đã có trong “$name”.',
    );
    return '$_temp0';
  }

  @override
  String plAddAlreadyInMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Một số bài đã có trong $count playlist.',
    );
    return '$_temp0';
  }

  @override
  String plAddDefaultNameNumbered(int count) {
    return 'Playlist mới $count';
  }

  @override
  String plAddAddedToOne(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài',
    );
    return 'Đã thêm $_temp0 vào “$name”';
  }

  @override
  String plAddAddedToOneWithLibrary(int count, String name) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã thêm $countString bài vào “$name” và Thư viện',
      one: 'Đã thêm vào “$name” và Thư viện',
    );
    return '$_temp0';
  }

  @override
  String plAddNothingNewOne(String name) {
    return 'Mọi bài đã có trong “$name”';
  }

  @override
  String plAddNothingNewMany(int count) {
    return 'Mọi bài đã có trong $count playlist';
  }

  @override
  String get plAddSourceQueue => 'từ hàng đợi';

  @override
  String plAddDroppedSuffix(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: ', $countString bài không còn trong thư viện',
    );
    return '$_temp0';
  }

  @override
  String get plAddSongsGone => 'Các bài này không còn trong thư viện';

  @override
  String get plAddTimedOut => 'Mất quá nhiều thời gian. Thử lại.';

  @override
  String get plAddNotConfirmed =>
      'Chưa xác nhận được việc thêm bài. Hãy xem lại playlist.';

  @override
  String m3uImportProgressTitle(String file) {
    return 'Đang nhập $file';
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

    return '$doneString / $totalString dòng';
  }

  @override
  String get m3uImportFailed => 'Không nhập được tệp.';

  @override
  String m3uReportTruncated(int max) {
    final intl.NumberFormat maxNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String maxString = maxNumberFormat.format(max);

    return 'Tệp có nhiều dòng hơn giới hạn, nên chỉ đọc $maxString dòng đầu.';
  }

  @override
  String m3uExportedSkipped(int count, String file, int skipped) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);
    final intl.NumberFormat skippedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String skippedString = skippedNumberFormat.format(skipped);

    return 'Đã lưu $countString bài vào $file, bỏ qua $skippedString bài không có tệp trong máy';
  }

  @override
  String get m3uExportFolderUnknown =>
      'Không ghi được đường dẫn tương đối vì không biết thư mục của tệp. Lưu tệp vào bộ nhớ trong, hoặc xuất với đường dẫn tuyệt đối.';

  @override
  String get m3uExportReplace => 'Thay thế';

  @override
  String m3uReportNotIndexed(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString dòng là tệp có trong máy nhưng Android chưa đưa vào kho nhạc nên thư viện không thấy. Vào Cài đặt › Thư viện › Thư mục nhạc › Thêm thư mục, bấm “Không thấy thư mục của bạn? Quét lại”, rồi nhập lại:';
  }

  @override
  String get m3uImportNotIndexed =>
      'Android chưa đưa các tệp nhạc của playlist này vào kho nhạc nên thư viện không thấy. Vào Cài đặt › Thư viện › Thư mục nhạc › Thêm thư mục, bấm “Không thấy thư mục của bạn? Quét lại”, rồi nhập lại. Chưa nhập gì.';

  @override
  String get coverDialogTitle => 'Ảnh bìa';

  @override
  String get coverEditAlbumTooltip => 'Sửa ảnh bìa album';

  @override
  String get coverEditArtistTooltip => 'Đặt ảnh nghệ sĩ';

  @override
  String get coverAutoTitle => 'Tự động';

  @override
  String get coverAutoSubtitleAlbum => 'Bìa trong tệp nhạc';

  @override
  String get coverAutoSubtitleArtist => 'Bìa album đầu tiên';

  @override
  String get coverAutoSubtitlePlaylist => 'Ghép bìa 4 album đầu';

  @override
  String get coverCurrentTitle => 'Ảnh đang dùng';

  @override
  String get coverCurrentSubtitle => 'Đã chọn trước đây';

  @override
  String get coverGroupArtistAlbums => 'Bìa album của nghệ sĩ';

  @override
  String get coverGroupPlaylistAlbums => 'Bìa album trong playlist';

  @override
  String coverMoreAlbums(int count) {
    return 'Xem thêm $count album';
  }

  @override
  String get coverAlbumSubtitle => 'Bìa album';

  @override
  String coverAlbumSubtitleYear(int year) {
    return 'Bìa album · $year';
  }

  @override
  String get coverPick => 'Chọn ảnh từ máy…';

  @override
  String get coverPickedReading => 'Đang đọc ảnh…';

  @override
  String coverPickedSubtitle(int width, int height) {
    return 'Từ máy · $width × $height';
  }

  @override
  String get coverPickedGeneratedName => 'Ảnh từ máy';

  @override
  String get coverPanHint => 'Kéo ảnh để chọn phần hiện (ảnh được cắt vuông)';

  @override
  String coverSmallImage(int width, int height) {
    return 'Ảnh nhỏ ($width × $height px): có thể bị mờ ở Now Playing và trang chi tiết. Vẫn lưu được.';
  }

  @override
  String get coverHintResetAlbum =>
      'Lưu: bỏ ảnh riêng, dùng lại bìa trong tệp nhạc';

  @override
  String get coverHintResetArtist => 'Lưu: bỏ ảnh riêng, dùng lại ảnh tự động';

  @override
  String get coverHintResetPlaylist =>
      'Lưu: bỏ ảnh riêng, dùng lại bìa tự động';

  @override
  String get coverHintCopied =>
      'Ảnh được chép vào dữ liệu của Hilody; tệp gốc và tag không đổi';

  @override
  String get coverScopeAlbum => 'Áp dụng cho album ở mọi nơi';

  @override
  String get coverScopeArtist => 'Ảnh của nghệ sĩ ở mọi nơi';

  @override
  String get coverScopePlaylist => 'Chỉ playlist này';

  @override
  String get coverScopeForm =>
      'Lưu cùng các thay đổi khác khi bấm Lưu ở Sửa playlist';

  @override
  String get coverCancel => 'Huỷ';

  @override
  String get coverSave => 'Lưu';

  @override
  String get coverChoose => 'Chọn';

  @override
  String get coverDropHere => 'Thả ảnh vào đây';

  @override
  String get coverChanged => 'Đã đổi ảnh bìa';

  @override
  String get coverResetDone => 'Đã dùng lại bìa tự động';

  @override
  String get coverUndo => 'Hoàn tác';

  @override
  String get coverUndoFailed => 'Không hoàn tác được';

  @override
  String get coverErrorFormat =>
      'Không dùng được ảnh này (chỉ hỗ trợ JPEG, PNG, WebP)';

  @override
  String get coverErrorRead => 'Không đọc được tệp ảnh. Thử lại sau.';

  @override
  String get coverLinuxDialogLabel => 'Ảnh';

  @override
  String get tagEditTitle => 'Sửa thông tin bài';

  @override
  String get tagEditTitleAlbum => 'Sửa thông tin album';

  @override
  String tagEditTitleMany(int count) {
    return 'Sửa $count bài';
  }

  @override
  String tagEditSubtitleMany(int count) {
    return '$count bài đã chọn';
  }

  @override
  String tagEditSubtitleAlbum(Object album, int count) {
    return '$album · $count bài';
  }

  @override
  String tagEditSongs(int count) {
    return '$count bài';
  }

  @override
  String get tagEditSave => 'Lưu';

  @override
  String get tagEditSaving => 'Đang lưu';

  @override
  String get tagEditSavingStatus => 'Đang lưu…';

  @override
  String get tagEditSaveShortcut => 'Lưu (Ctrl+S)';

  @override
  String get tagEditCancel => 'Huỷ';

  @override
  String get tagEditBack => 'Quay lại';

  @override
  String get tagEditNothing => 'Không còn bài nào sửa được.';

  @override
  String get tagEditLoadFailed => 'Không mở được màn sửa thông tin.';

  @override
  String tagEditSkipped(int count, Object reasons) {
    return 'Bỏ qua $count bài: $reasons';
  }

  @override
  String tagEditSkipMissing(int count) {
    return '$count bài không tìm thấy tệp';
  }

  @override
  String tagEditSkipOutside(int count) {
    return '$count bài chưa ở Thư viện';
  }

  @override
  String tagEditSkipGone(int count) {
    return '$count bài không còn trong thư viện';
  }

  @override
  String tagEditSkipUnreadable(int count) {
    return '$count bài có chỗ sửa không đọc được';
  }

  @override
  String get tagEditGroupSong => 'Bài';

  @override
  String get tagEditGroupAlbum => 'Album';

  @override
  String get tagEditGroupClass => 'Phân loại';

  @override
  String get tagEditGroupFile => 'Tệp';

  @override
  String get tagEditGroupSource => 'Nguồn';

  @override
  String tagEditGroupSongs(Object count) {
    return 'Các bài ($count)';
  }

  @override
  String get tagEditFieldTitle => 'Tên bài';

  @override
  String get tagEditFieldArtist => 'Nghệ sĩ';

  @override
  String get tagEditFieldComposer => 'Nhà soạn nhạc';

  @override
  String get tagEditFieldAlbum => 'Album';

  @override
  String get tagEditFieldAlbumArtist => 'Nghệ sĩ album';

  @override
  String get tagEditFieldYear => 'Năm';

  @override
  String get tagEditFieldTrack => 'Bài số';

  @override
  String get tagEditFieldDisc => 'Đĩa số';

  @override
  String get tagEditFieldTrackTotal => 'Tổng số bài';

  @override
  String get tagEditFieldDiscTotal => 'Tổng số đĩa';

  @override
  String get tagEditTotal => 'Tổng';

  @override
  String get tagEditFieldGenre => 'Thể loại';

  @override
  String get tagEditFieldLanguage => 'Ngôn ngữ';

  @override
  String get tagEditFieldComment => 'Bình luận';

  @override
  String get tagEditFieldDescription => 'Mô tả';

  @override
  String get tagEditMultiple => 'Nhiều giá trị';

  @override
  String get tagEditChanged => '(đã thay đổi)';

  @override
  String get tagEditUndoSource => 'Trả về giá trị gốc';

  @override
  String get tagEditUndoKeep => 'Giữ giá trị đã sửa';

  @override
  String get tagEditUndoEach => 'Giữ giá trị riêng của từng bài';

  @override
  String get tagEditUndo => 'Trả lại giá trị cũ';

  @override
  String tagEditWriteTo(int count) {
    return 'Ghi vào $count bài';
  }

  @override
  String tagEditClearIn(int count) {
    return 'Sẽ xoá ở $count bài';
  }

  @override
  String get tagEditKeepEach => 'Giữ giá trị riêng của từng bài';

  @override
  String get tagEditTitleHint => 'Để trống: Hilody hiện tên tệp';

  @override
  String get tagEditAlbumArtistHint =>
      'Để trống: album đứng tên nghệ sĩ của bài';

  @override
  String tagEditOriginFile(Object value) {
    return 'Trong tệp: $value';
  }

  @override
  String tagEditOriginCloud(Object source, Object value) {
    return 'Trên $source: $value';
  }

  @override
  String tagEditOriginPlugin(Object source, Object value) {
    return 'Từ $source: $value';
  }

  @override
  String tagEditOriginMixed(Object value) {
    return 'Gốc: $value';
  }

  @override
  String get tagEditOriginMany => 'nhiều giá trị';

  @override
  String get tagEditOriginEmpty => '(trống)';

  @override
  String get tagEditErrorDate => 'Nhập năm (2017) hoặc ngày (2017-05-12)';

  @override
  String get tagEditErrorNumber => 'Chỉ nhập số từ 1 đến 999';

  @override
  String tagEditErrorOverTrack(Object total) {
    return 'Số bài lớn hơn tổng ($total)';
  }

  @override
  String tagEditErrorOverDisc(Object total) {
    return 'Số đĩa lớn hơn tổng ($total)';
  }

  @override
  String get tagEditErrorTooLong => 'Mô tả quá dài';

  @override
  String tagEditSplitArtists(int count) {
    return 'Hiện thành $count nghệ sĩ';
  }

  @override
  String tagEditSplitAlbumArtists(int count) {
    return 'Hiện thành $count nghệ sĩ album';
  }

  @override
  String tagEditSplitComposers(int count) {
    return 'Hiện thành $count nhà soạn nhạc';
  }

  @override
  String tagEditSplitGenres(int count) {
    return 'Hiện thành $count thể loại';
  }

  @override
  String get tagEditSeparators => 'Dấu tách';

  @override
  String tagEditSplitNote(String marks) {
    String _temp0 = intl.Intl.selectLogic(marks, {
      'comma': 'Dấu “,” không tách tên. Thêm dấu trong Cài đặt nếu cần.',
      'amp': 'Dấu “&” không tách tên (tên nhóm như “Simon & Garfunkel” giữ nguyên). Thêm dấu trong Cài đặt nếu cần.',
      'other': 'Dấu “,” và “&” không tách tên (tên nhóm như “Simon & Garfunkel” giữ nguyên). Thêm dấu trong Cài đặt nếu cần.',
    });
    return '$_temp0';
  }

  @override
  String get tagEditInLibraryArtist => 'Nghệ sĩ trong thư viện';

  @override
  String get tagEditInLibraryAlbumArtist => 'Nghệ sĩ album trong thư viện';

  @override
  String get tagEditInLibraryComposer => 'Nhà soạn nhạc trong thư viện';

  @override
  String get tagEditInLibraryAlbum => 'Album trong thư viện';

  @override
  String get tagEditInLibraryGenre => 'Thể loại trong thư viện';

  @override
  String get tagEditTopArtist => 'Nghệ sĩ nhiều bài nhất';

  @override
  String get tagEditTopAlbumArtist => 'Nghệ sĩ album nhiều bài nhất';

  @override
  String get tagEditTopComposer => 'Nhà soạn nhạc nhiều bài nhất';

  @override
  String get tagEditTopAlbum => 'Album nhiều bài nhất';

  @override
  String get tagEditTopGenre => 'Thể loại nhiều bài nhất';

  @override
  String get tagEditLangUnset => 'Không đặt';

  @override
  String tagEditLangGuess(Object language) {
    return 'Hilody đoán: $language';
  }

  @override
  String get tagEditLangUnsetSub => 'Hilody tự nhận diện từ tên bài và lời';

  @override
  String tagEditLangUnsetGuessSub(Object language) {
    return 'Hilody tự nhận diện (đang đoán: $language)';
  }

  @override
  String get tagEditLangNone => 'Không lời';

  @override
  String get tagEditLangNoneSub =>
      'zxx · nhạc không lời, không đoán ngôn ngữ nữa';

  @override
  String get tagEditLangKeep => 'Giữ ngôn ngữ riêng của từng bài';

  @override
  String tagEditNoteMany(Object count) {
    return 'Lưu trong Hilody cho $count bài. Ô “Nhiều giá trị” giữ nguyên giá trị riêng của từng bài; chỉ ô bạn sửa được lưu.';
  }

  @override
  String tagEditNoteAlbum(Object count) {
    return 'Lưu trong Hilody cho cả $count bài của album. Ô “Nhiều giá trị” giữ nguyên giá trị riêng của từng bài; chỉ ô bạn sửa được lưu.';
  }

  @override
  String tagEditNoteUnread(Object source) {
    return 'Đang chờ đọc thông tin từ $source';
  }

  @override
  String get tagEditNoteUnreadBody =>
      'Tên bài lấy từ tên tệp. Bạn vẫn sửa được; ô bạn sửa giữ nguyên khi Hilody đọc xong.';

  @override
  String get tagEditNoCover => 'Chưa có ảnh bìa';

  @override
  String get tagEditFootFiles => 'Lưu trong Hilody. Tệp nhạc không đổi.';

  @override
  String tagEditFootPlugin(Object source) {
    return 'Lưu trong Hilody. Bài trên $source không đổi.';
  }

  @override
  String get tagEditStatusClean => 'Chưa có thay đổi';

  @override
  String tagEditStatusDirty(Object count) {
    return 'Đã sửa $count mục · lưu trong Hilody · Ctrl+S';
  }

  @override
  String tagEditStatusDirtyMany(Object count, Object songs) {
    return 'Đã sửa $count mục · lưu cho $songs bài · Ctrl+S';
  }

  @override
  String tagEditStatusErrors(int count) {
    return 'Sửa $count ô báo lỗi trước khi lưu';
  }

  @override
  String get tagEditDiscardTitle => 'Bỏ các thay đổi?';

  @override
  String tagEditDiscardBody(int count) {
    return 'Bạn đã sửa $count mục. Các thay đổi này chưa được lưu.';
  }

  @override
  String get tagEditDiscardKeep => 'Tiếp tục sửa';

  @override
  String get tagEditDiscardConfirm => 'Bỏ thay đổi';

  @override
  String get tagEditFailedTitle => 'Không lưu được';

  @override
  String get tagEditFailedBody =>
      'Hilody gặp lỗi khi lưu nên chưa đổi gì. Các ô bạn sửa vẫn còn.';

  @override
  String tagEditFailedBodyMany(Object count) {
    return 'Hilody gặp lỗi khi lưu nên chưa đổi bài nào trong $count bài. Các ô bạn sửa vẫn còn.';
  }

  @override
  String get tagEditClose => 'Đóng';

  @override
  String get tagEditRetry => 'Thử lại';

  @override
  String get tagEditSaved => 'Đã lưu thông tin bài';

  @override
  String tagEditSavedMany(Object count) {
    return 'Đã lưu thông tin $count bài';
  }

  @override
  String tagEditMerged(Object album, int count) {
    return 'Đã lưu · Bài đã gộp vào album có sẵn “$album” ($count bài)';
  }

  @override
  String tagEditMergedMany(Object songs, Object album, int count) {
    return 'Đã lưu · $songs bài đã gộp vào album có sẵn “$album” ($count bài)';
  }

  @override
  String tagEditCoverMoved(Object message) {
    return '$message · Bìa riêng của album đi theo tên mới';
  }

  @override
  String tagEditCoverKept(Object message) {
    return '$message · Album tách thành 2; bìa riêng giữ ở tên cũ';
  }

  @override
  String get tagEditSavedNone => 'Không lưu được bài nào';

  @override
  String tagEditUnchanged(int count) {
    return '$count bài không đổi';
  }

  @override
  String tagEditMergedPart(int songs, Object album, int count) {
    return '$songs bài đã gộp vào album có sẵn “$album” ($count bài)';
  }

  @override
  String tagEditMergedTotal(int songs, int albums) {
    return '$songs bài gộp vào $albums album có sẵn';
  }

  @override
  String get tagEditAlbumPickTitle => 'Chọn album';

  @override
  String tagEditAlbumPickBody(Object count, Object album) {
    return 'Thư viện có $count album tên “$album”. Chọn album để gộp bài vào.';
  }

  @override
  String tagEditAlbumPickBodyMany(Object count, Object album, Object songs) {
    return 'Thư viện có $count album tên “$album”. Chọn album để gộp $songs bài vào.';
  }

  @override
  String get tagEditAlbumOwn => 'Album khác cùng tên';

  @override
  String get tagEditAlbumOwnSub => 'Bài thành một album riêng, không gộp';

  @override
  String tagEditAlbumOwnSubMany(Object count) {
    return '$count bài thành một album riêng, không gộp';
  }

  @override
  String get tagEditRowPlugin => 'Plugin';

  @override
  String get tagEditRowSongCode => 'Mã bài';

  @override
  String get tagEditRowSource => 'Nguồn';

  @override
  String get tagEditRowPath => 'Đường dẫn';

  @override
  String get tagEditRowFormat => 'Định dạng';

  @override
  String get tagEditRowBitrate => 'Bitrate';

  @override
  String get tagEditRowSampleRate => 'Tần số lấy mẫu';

  @override
  String get tagEditRowBitDepth => 'Độ sâu bit';

  @override
  String get tagEditRowSize => 'Kích thước';

  @override
  String get tagEditRowFile => 'Tệp';

  @override
  String get tagEditUnknown => 'Không rõ';

  @override
  String get tagEditCopyPath => 'Sao chép đường dẫn';

  @override
  String get tagEditCopied => 'Đã chép đường dẫn';

  @override
  String get tagEditLookupButton => 'Tìm thông tin';

  @override
  String get tagEditLookupTitle => 'Tìm thông tin bài';

  @override
  String get tagEditLookupRetry => 'Thử lại';

  @override
  String get tagEditLookupClose => 'Đóng';

  @override
  String get tagEditLookupNeedTitle => 'Nhập tên bài để tìm.';

  @override
  String get tagEditLookupOther => 'Kết quả khác';

  @override
  String get tagEditLookupNone =>
      'Không thấy bài này. Sửa tên bài hoặc nghệ sĩ rồi tìm lại.';

  @override
  String tagEditLookupRemoved(String source) {
    return 'Plugin $source đã bị gỡ.';
  }

  @override
  String get tagEditLookupSearching => 'Đang tìm…';

  @override
  String get tagEditLookupOtherVersion => 'Có thể là bản khác';

  @override
  String get tagEditLookupMore => 'Tìm thấy thêm';

  @override
  String tagEditLookupTrack(String number) {
    return 'bài $number';
  }

  @override
  String get tagEditLookupOffline => 'Không có kết nối mạng.';

  @override
  String get tagEditLookupBusyShort => 'Đang bận';

  @override
  String get tagEditLookupFailedShort => 'Không tìm được';

  @override
  String tagEditLookupFilled(String source) {
    return 'Đã điền từ $source, chưa lưu';
  }

  @override
  String tagEditLookupFilledCleared(String source, String fields) {
    return 'Đã điền từ $source, chưa lưu, đã xoá $fields';
  }

  @override
  String get tagEditLookupSame => 'Thông tin đã giống';

  @override
  String get settingsAbout => 'Giới thiệu';

  @override
  String get settingsNativeVersions => 'Thư viện native';

  @override
  String get settingsSaveFailed =>
      'Không lưu được cài đặt. Thay đổi chỉ giữ tới khi đóng app.';

  @override
  String get settingsRootAppearance => 'Giao diện';

  @override
  String get settingsRootAppearanceDesc =>
      'Chủ đề, ngôn ngữ, màu, chữ, thanh tua, kiểu lời, tab';

  @override
  String get settingsRootLibrary => 'Thư viện';

  @override
  String get settingsRootLibraryDesc => 'Thư mục nhạc, quét, tách nghệ sĩ';

  @override
  String get settingsRootLibraryMissingPermission => ' · thiếu quyền nhạc';

  @override
  String get settingsRootPlayback => 'Phát nhạc';

  @override
  String get settingsRootPlaybackDesc =>
      'Liền mạch, âm thanh, ReplayGain, lịch sử nghe';

  @override
  String get settingsRootLyrics => 'Lời bài';

  @override
  String get settingsRootLyricsDesc =>
      'Phiên âm, tìm và lưu lời, nguồn lời, dịch';

  @override
  String get settingsRootPlugins => 'Plugin';

  @override
  String get settingsRootPluginsDesc => 'Plugin đã cài, kho plugin, cập nhật';

  @override
  String get settingsRootAi => 'Trò chuyện AI';

  @override
  String get settingsRootAiDesc =>
      'Dịch vụ AI, quyền, công cụ, skill, prompt, lịch sử';

  @override
  String get settingsRootIntegrations => 'Tích hợp';

  @override
  String get settingsRootIntegrationsDescDesktop =>
      'Máy chủ MCP, web server trong mạng LAN';

  @override
  String get settingsRootIntegrationsDescMobile => 'Web server trong mạng LAN';

  @override
  String get settingsRootData => 'Dữ liệu và bộ nhớ';

  @override
  String get settingsRootDataDesc => 'Bộ nhớ đệm, sao lưu';

  @override
  String get settingsRootAdvanced => 'Nâng cao';

  @override
  String get settingsRootAdvancedDesc => 'Nhật ký, quyền riêng tư, đặt lại';

  @override
  String get settingsRootPro => 'Hilody Pro';

  @override
  String get settingsRootProFreeDesc =>
      'Mua một lần · đồng bộ, nhiều nguồn, thống kê nâng cao…';

  @override
  String get settingsRootProActive => 'Đã kích hoạt · cảm ơn bạn';

  @override
  String get settingsRootAboutDesc => 'Giấy phép, thư viện native';

  @override
  String get settingsAppearanceColorMotionTitle => 'Màu và chuyển động';

  @override
  String get settingsAppearanceColor => 'Màu';

  @override
  String get settingsAppearanceColorDesc =>
      'Màu của nút, mục đang chọn và nền Now Playing.';

  @override
  String get settingsAppearanceColorSourceGroup => 'Nguồn màu';

  @override
  String get settingsAppearanceColorImage => 'Theo ảnh';

  @override
  String get settingsAppearanceColorCustom => 'Tự chọn';

  @override
  String get settingsAppearanceColorImageGroup => 'Lấy màu từ';

  @override
  String get settingsAppearanceColorCover => 'Ảnh bìa';

  @override
  String get settingsAppearanceColorWallpaper => 'Hình nền máy';

  @override
  String get settingsAppearanceColorFromCover => 'Theo ảnh bìa';

  @override
  String get settingsAppearanceColorFromWallpaper => 'Theo hình nền máy';

  @override
  String get settingsAppearanceColorNoTrack => 'Chưa phát bài · màu mặc định';

  @override
  String get settingsAppearanceColorWallpaperAndroid => 'Màu Material You';

  @override
  String get settingsAppearanceColorWallpaperAccent => 'Màu nhấn của hệ thống';

  @override
  String get settingsAppearanceColorWallpaperNeedsAndroid12 =>
      'Cần Android 12 trở lên';

  @override
  String get settingsAppearanceColorWallpaperUnsupported =>
      'Hệ thống không cung cấp màu';

  @override
  String get settingsAppearanceColorImageNote =>
      'Chưa phát bài hoặc không lấy được màu thì dùng màu mặc định của Hilody.';

  @override
  String get settingsAppearanceColorLight => 'Sáng';

  @override
  String get settingsAppearanceColorDark => 'Tối';

  @override
  String get settingsAppearanceColorFollowsLight => 'Theo màu Sáng';

  @override
  String get settingsAppearanceColorSeparateDark => 'Màu riêng cho theme tối';

  @override
  String get settingsAppearanceColorToneNote =>
      'Màu được chỉnh đậm hay nhạt theo theme để luôn dễ đọc.';

  @override
  String get settingsAppearanceColorDialogLight => 'Màu · Sáng';

  @override
  String get settingsAppearanceColorDialogDark => 'Màu · Tối';

  @override
  String get settingsAppearancePureBlack => 'Nền đen tuyền';

  @override
  String get settingsAppearanceMotion => 'Hiệu ứng chuyển động';

  @override
  String get settingsAppearanceTextTitle => 'Chữ';

  @override
  String get settingsAppearanceFont => 'Phông chữ';

  @override
  String get settingsAppearanceTextSize => 'Cỡ chữ';

  @override
  String get settingsAppearanceDisplayTitle => 'Hiển thị';

  @override
  String get settingsCoverHint =>
      'Chỉ đổi màn Đang phát trên điện thoại. Mini player, danh sách và thông báo giữ bìa vuông. Bài không có ảnh bìa vẫn giữ kiểu, với ảnh mặc định.';

  @override
  String get settingsCoverSquare => 'Vuông';

  @override
  String get settingsCoverSquareDesc => 'Ảnh bo góc ở giữa';

  @override
  String get settingsCoverBleed => 'Tràn viền';

  @override
  String get settingsCoverBleedDesc => 'Tới mép màn, mờ dần vào nền';

  @override
  String get settingsCoverArc => 'Cong';

  @override
  String get settingsCoverArcDesc => 'Mép dưới cong, thanh tua chạy theo mép';

  @override
  String get settingsCoverDisc => 'Đĩa';

  @override
  String get settingsCoverDiscDesc => 'Bìa album, đĩa than quay ở sau';

  @override
  String get settingsCoverTurntable => 'Mâm đĩa';

  @override
  String get settingsCoverTurntableDesc => 'Đĩa lớn phía trên, cần đĩa để tua';

  @override
  String get settingsAppearanceSeekBar => 'Thanh tua';

  @override
  String get settingsSmallPlayer => 'Trình phát nhỏ';

  @override
  String get settingsSmallPlayerKind => 'Kiểu';

  @override
  String get settingsSmallPlayerCard => 'Thẻ';

  @override
  String get settingsSmallPlayerBubble => 'Bong bóng';

  @override
  String get settingsSmallPlayerGestures => 'Thao tác';

  @override
  String get settingsSmallPlayerHint =>
      'Giữ bìa: đổi số nút, rồi đổi sang thẻ. Giữ bìa của thẻ để về bong bóng.\n\nChạm bìa: mở Đang phát.\n\nKéo: đặt ở đâu cũng được, thả ra thì về cạnh gần nhất.\n\nĐẩy vào cạnh: ẩn ngay. Chạm để hiện lại.\n\n✕: dừng phát và xoá hàng đợi.';

  @override
  String get settingsSmallPlayerButtons => 'Nút';

  @override
  String get settingsSmallPlayerButtonsNone => 'Phát, đóng';

  @override
  String get settingsSmallPlayerButtonsNext => 'Phát, bài tiếp, đóng';

  @override
  String get settingsSmallPlayerButtonsBoth =>
      'Bài trước, phát, bài tiếp, đóng';

  @override
  String get settingsSmallPlayerHideAfter => 'Tự nép sau';

  @override
  String settingsSmallPlayerSeconds(int count) {
    return '$count giây';
  }

  @override
  String get settingsSmallPlayerNever => 'Không';

  @override
  String get settingsSmallPlayerFade => 'Độ mờ khi nép';

  @override
  String get settingsSmallPlayerTurn => 'Xoay bìa khi phát';

  @override
  String get settingsSmallPlayerTurnTucked => 'Xoay cả khi nép';

  @override
  String get settingsSmallPlayerTurnTuckedDesc => 'Tốn pin hơn';

  @override
  String get settingsNowPlaying => 'Now Playing';

  @override
  String get settingsNowPlayingCover => 'Bìa';

  @override
  String get settingsNowPlayingLyrics => 'Lời';

  @override
  String settingsNowPlayingValue(String cover, String lyrics) {
    return 'Bìa: $cover · Lời: $lyrics';
  }

  @override
  String settingsStripPosition(String name, int index, int count) {
    return '$name, $index trên $count';
  }

  @override
  String get settingsStripBack => 'Cuộn sang trái';

  @override
  String get settingsStripForward => 'Cuộn sang phải';

  @override
  String get settingsSeekBarAllTitle => 'Tất cả kiểu thanh tua';

  @override
  String get settingsAppearanceWindowFrame => 'Khung cửa sổ của hệ thống';

  @override
  String get settingsSeekBarStyleBars => 'Vạch';

  @override
  String get settingsSeekBarStyleDots => 'Chấm';

  @override
  String get settingsSeekBarStyleLine => 'Đường';

  @override
  String get settingsSeekBarStyleMirror => 'Phản chiếu';

  @override
  String get settingsSeekBarStyleSquiggle => 'Lượn';

  @override
  String get settingsSeekBarStyleStrands => 'Sợi sóng';

  @override
  String get settingsSeekBarFlat => 'Thanh phẳng';

  @override
  String get settingsSeekBarStyleBarsCaption => 'Mặc định, gọn và dễ đọc';

  @override
  String get settingsSeekBarStyleDotsCaption => 'Cột chấm như đèn LED';

  @override
  String get settingsSeekBarStyleLineCaption =>
      'Đường bao mềm mọc từ đường nền';

  @override
  String get settingsSeekBarStyleMirrorCaption =>
      'Sóng phía trên, bóng mờ phía dưới';

  @override
  String get settingsSeekBarStyleSquiggleCaption =>
      'Đường lượn trôi khi phát, phẳng khi dừng';

  @override
  String get settingsSeekBarStyleStrandsCaption =>
      'Nhiều sợi sóng đan xen, uốn theo nhạc hoặc trôi đều';

  @override
  String get settingsSeekBarFlatCaption => 'Mọi bài, không cần dạng sóng';

  @override
  String get settingsSeekBarPreviewHint =>
      'Chạm hoặc kéo để thử tua · kéo lên để huỷ';

  @override
  String get settingsSeekBarStylesTitle => 'Kiểu thanh tua';

  @override
  String get settingsSeekBarStylesHint =>
      'Dùng ở Now Playing và màn lời. Mini player và thanh phát nhạc giữ thanh phẳng.\n\nChạm để dùng ngay. Chạm giữ một kiểu để dùng và mở Tuỳ chỉnh của kiểu đó.';

  @override
  String get settingsSeekBarFallbackMark => 'Kiểu dự phòng';

  @override
  String settingsSeekBarCardSelectedHint(String style) {
    return '$style, đang dùng. Chạm để tuỳ chỉnh';
  }

  @override
  String get settingsSeekBarFallbackRowTitle => 'Khi bài chưa có dạng sóng';

  @override
  String settingsSeekBarFallbackRowValue(String style) {
    return 'Dùng ★ $style';
  }

  @override
  String get settingsSeekBarFallbackPickerTitle => 'Kiểu dự phòng ★';

  @override
  String get settingsSeekBarFallbackNoWave => 'Không cần dạng sóng';

  @override
  String get settingsSeekBarCustomiseClose => 'Đóng';

  @override
  String get settingsSeekBarDescBars => 'Vạch đứng vẽ từ dạng sóng của bài.';

  @override
  String get settingsSeekBarDescDots => 'Cột chấm vẽ từ dạng sóng của bài.';

  @override
  String get settingsSeekBarDescLine =>
      'Đường bao mềm vẽ từ dạng sóng của bài.';

  @override
  String get settingsSeekBarDescMirror =>
      'Vạch dựng trên đường nền, có bóng phản chiếu bên dưới.';

  @override
  String get settingsSeekBarDescSquiggle =>
      'Sóng lượn chạy theo bài, không cần dạng sóng.';

  @override
  String get settingsSeekBarDescStrands =>
      'Nhiều sợi sóng sin đan xen theo biên độ bài hát; tự trôi đều khi chưa có dạng sóng.';

  @override
  String get settingsSeekBarDescFlat =>
      'Thanh thẳng quen thuộc, không cần dạng sóng.';

  @override
  String settingsSeekBarResetTooltip(String style) {
    return 'Đặt lại $style về mặc định';
  }

  @override
  String settingsSeekBarResetDone(String style) {
    return 'Đã đặt $style về mặc định.';
  }

  @override
  String get settingsSeekBarRowStroke => 'Nét';

  @override
  String get settingsSeekBarOptSolid => 'Liền';

  @override
  String get settingsSeekBarOptDots => 'Chấm';

  @override
  String get settingsSeekBarOptDashes => 'Đoạn';

  @override
  String get settingsSeekBarTune => 'Tuỳ chỉnh';

  @override
  String settingsSeekBarTuneFor(String style) {
    return 'Tuỳ chỉnh $style';
  }

  @override
  String get settingsSeekBarNoticeReduceMotion =>
      'Giảm chuyển động đang bật: hiệu ứng và con trỏ động đứng yên, thanh tua vẫn chạy theo bài.';

  @override
  String settingsSeekBarNoticeNoWave(String fallback, String style) {
    return 'Bài này chưa có dạng sóng nên đang hiện kiểu dự phòng ★ $fallback. $style sẽ hiện ở bài có dạng sóng.';
  }

  @override
  String settingsSeekBarNoticeSampleWave(String style) {
    return 'Đang xem bằng dạng sóng mẫu. Bài này chưa có dạng sóng nên khi phát sẽ hiện ★ $style.';
  }

  @override
  String get settingsSeekBarColourTitle => 'Màu';

  @override
  String get settingsSeekBarColourHint =>
      'Dùng chung cho mọi kiểu, trừ skin đang giữ màu riêng.';

  @override
  String get settingsSeekBarColourReset => 'Đặt lại màu: Màu app · Một màu';

  @override
  String get settingsSeekBarColourResetDone => 'Đã đặt lại màu.';

  @override
  String get settingsSeekBarColourUndo => 'Hoàn tác';

  @override
  String get settingsSeekBarFillTitle => 'Kiểu tô';

  @override
  String get settingsSeekBarFillSolid => 'Một màu';

  @override
  String get settingsSeekBarFillGradient => 'Chuyển màu';

  @override
  String get settingsSeekBarFillHeight => 'Theo độ cao';

  @override
  String get settingsSeekBarFillHeightDesc =>
      'Vạch thấp mang màu thấp, vạch cao mang màu cao.';

  @override
  String get settingsSeekBarFillHeightStrands =>
      'Sợi sóng pha màu từ Thấp sang Cao giữa các sợi.';

  @override
  String settingsSeekBarFillHeightFlat(String style) {
    return '$style không có độ cao nên đang tô như Chuyển màu.';
  }

  @override
  String get settingsSeekBarBoxColour => 'Màu';

  @override
  String get settingsSeekBarBoxStart => 'Đầu';

  @override
  String get settingsSeekBarBoxEnd => 'Cuối';

  @override
  String get settingsSeekBarBoxLow => 'Thấp';

  @override
  String get settingsSeekBarBoxHigh => 'Cao';

  @override
  String get settingsSeekBarDialogColour => 'Màu';

  @override
  String get settingsSeekBarDialogStart => 'Màu đầu';

  @override
  String get settingsSeekBarDialogEnd => 'Màu cuối';

  @override
  String get settingsSeekBarDialogLow => 'Màu thấp';

  @override
  String get settingsSeekBarDialogHigh => 'Màu cao';

  @override
  String get settingsSeekBarColourFromApp => 'Màu app · Theo ảnh bìa';

  @override
  String get settingsSeekBarColourFromAppWallpaper =>
      'Màu app · Theo hình nền máy';

  @override
  String get settingsSeekBarColourFromAppCustom => 'Màu app · Tự chọn';

  @override
  String get settingsSeekBarColourNoteLighter =>
      'Màu tự chọn được chỉnh sáng hơn để đọc rõ trên nền tối.';

  @override
  String get settingsSeekBarColourNoteDarker =>
      'Màu tự chọn được chỉnh tối hơn để đọc rõ trên nền sáng.';

  @override
  String get settingsSeekBarColourNoteTheme =>
      'Màu tự chọn được chỉnh đậm hay nhạt theo theme để luôn dễ đọc.';

  @override
  String get settingsColourPickerSuggestions => 'Gợi ý';

  @override
  String get settingsColourPickerApp => 'Màu app';

  @override
  String get settingsColourPickerCover => 'Bìa';

  @override
  String get settingsColourPickerWallpaper => 'Hình nền';

  @override
  String get settingsColourPickerWheel => 'Vòng sắc độ và độ đậm nhạt';

  @override
  String get settingsColourPickerCode => 'Mã màu';

  @override
  String get settingsColourPickerCodeIncomplete =>
      'Mã chưa đủ 6 ký tự: màu chưa đổi.';

  @override
  String get settingsColourPickerCancel => 'Huỷ';

  @override
  String get settingsColourPickerChoose => 'Chọn';

  @override
  String get settingsSeekBarDriftNote => 'Bài chưa có dạng sóng thì trôi đều.';

  @override
  String get settingsSeekBarRowDensity => 'Mật độ';

  @override
  String get settingsSeekBarRowRest => 'Phần chưa phát';

  @override
  String get settingsSeekBarRowFeedback => 'Phản hồi khi tua';

  @override
  String get settingsSeekBarRowAmplitude => 'Độ cao sóng';

  @override
  String get settingsSeekBarRowStrandCount => 'Số sợi';

  @override
  String get settingsSeekBarOptStrandsTwo => '2';

  @override
  String get settingsSeekBarOptStrandsThree => '3';

  @override
  String get settingsSeekBarOptStrandsFour => '4';

  @override
  String get settingsSeekBarRowWavelength => 'Độ dài sóng';

  @override
  String get settingsSeekBarRowMotion => 'Chuyển động';

  @override
  String get settingsSeekBarRowThumb => 'Con trỏ';

  @override
  String get settingsSeekBarRowThickness => 'Độ dày';

  @override
  String get settingsSeekBarRowEffect => 'Hiệu ứng khi phát';

  @override
  String get settingsSeekBarOptLoose => 'Thưa';

  @override
  String get settingsSeekBarOptMid => 'Vừa';

  @override
  String get settingsSeekBarOptThick => 'Dày';

  @override
  String get settingsSeekBarOptDense => 'Dày';

  @override
  String get settingsSeekBarOptLow => 'Thấp';

  @override
  String get settingsSeekBarOptHigh => 'Cao';

  @override
  String get settingsSeekBarOptShort => 'Ngắn';

  @override
  String get settingsSeekBarOptLong => 'Dài';

  @override
  String get settingsSeekBarOptThin => 'Mảnh';

  @override
  String get settingsSeekBarOptDim => 'Mờ';

  @override
  String get settingsSeekBarOptOutline => 'Viền';

  @override
  String get settingsSeekBarOptHidden => 'Ẩn';

  @override
  String get settingsSeekBarOptJelly => 'Jelly';

  @override
  String get settingsSeekBarOptLens => 'Phóng to';

  @override
  String get settingsSeekBarOptOff => 'Tắt';

  @override
  String get settingsSeekBarOptDrift => 'Trôi đều';

  @override
  String get settingsSeekBarOptMusic => 'Theo nhạc';

  @override
  String get settingsSeekBarOptStill => 'Đứng yên';

  @override
  String get settingsSeekBarOptThumbBar => 'Vạch';

  @override
  String get settingsSeekBarOptThumbDot => 'Tròn';

  @override
  String get settingsSeekBarOptThumbNone => 'Không';

  @override
  String get settingsSeekBarOptShine => 'Vệt sáng';

  @override
  String get settingsSeekBarOptComet => 'Sao chổi';

  @override
  String get settingsSeekBarOptSparks => 'Hạt';

  @override
  String get settingsAboutEditionFree => 'Bản miễn phí';

  @override
  String get settingsAboutEditionPro => 'Hilody Pro';

  @override
  String get settingsAboutLicenses => 'Giấy phép mã nguồn mở';

  @override
  String settingsPercent(int percent) {
    return '$percent %';
  }

  @override
  String get settingsAboutLicense => 'Giấy phép';

  @override
  String get settingsPlaybackBlockPlay => 'Phát';

  @override
  String get settingsPlaybackBlockSound => 'Âm thanh';

  @override
  String get settingsPlaybackBlockHistory => 'Lịch sử nghe';

  @override
  String get settingsPlaybackGapless => 'Phát liền mạch';

  @override
  String get settingsPlaybackGaplessDesc => 'Áp dụng từ bài sau';

  @override
  String get settingsPlaybackFadeIn => 'Tăng dần âm lượng khi phát';

  @override
  String get settingsPlaybackFadeOut => 'Giảm dần âm lượng khi tạm dừng';

  @override
  String settingsPlaybackFadeMs(int ms) {
    return '$ms ms';
  }

  @override
  String get settingsPlaybackFadeSecond => '1 giây';

  @override
  String get settingsPlaybackPauseAtSilence => 'Tạm dừng khi âm lượng về 0';

  @override
  String get settingsPlaybackPauseAtSilenceDesc => 'Cả khi tắt tiếng.';

  @override
  String get settingsPlaybackResumeAfterSilence =>
      'Tự phát tiếp khi tăng âm lượng';

  @override
  String get settingsPlaybackResumeAfterSilenceNever => 'Không';

  @override
  String get settingsPlaybackResumeAfterSilenceAlways => 'Luôn';

  @override
  String settingsPlaybackResumeAfterSilenceMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n phút',
    );
    return '$_temp0';
  }

  @override
  String get settingsPlaybackResumeAfterSilenceHour => '1 giờ';

  @override
  String get settingsPlaybackCrossfade => 'Chuyển bài mờ dần';

  @override
  String get settingsPlaybackCrossfadeDesc =>
      'Crossfade: bài cũ nhỏ dần trong khi bài mới to dần.';

  @override
  String get settingsPlaybackOutputDevice => 'Thiết bị đầu ra';

  @override
  String get settingsPlaybackReplayGain => 'ReplayGain';

  @override
  String get settingsPlaybackPreamp => 'Tăng thêm';

  @override
  String get settingsPlaybackClipping => 'Chống méo tiếng';

  @override
  String get settingsPlaybackClippingDesc =>
      'Giảm mức khi tăng thêm làm vỡ tiếng.';

  @override
  String get settingsPlaybackReplayGainCaption =>
      'Cân âm lượng giữa các bài theo tag ReplayGain của tệp.';

  @override
  String get settingsPlaybackReplayGainTrack => 'Theo bài';

  @override
  String get settingsPlaybackReplayGainTrackDesc => 'Mỗi bài to như nhau';

  @override
  String get settingsPlaybackReplayGainAlbum => 'Theo album';

  @override
  String get settingsPlaybackReplayGainAlbumDesc =>
      'Giữ độ to nhỏ giữa các bài trong album';

  @override
  String get settingsPlaybackReplayGainAuto => 'Tự động';

  @override
  String get settingsPlaybackReplayGainAutoDesc =>
      'Theo album khi các bài cùng album phát liền nhau, còn lại theo bài';

  @override
  String get settingsPlaybackPreampCaption => 'Cộng thêm vào mức ReplayGain.';

  @override
  String get settingsPlaybackPreampDefault => 'Mặc định';

  @override
  String get settingsPlaybackOff => 'Tắt';

  @override
  String get settingsPlaybackAuto => 'Tự động';

  @override
  String get settingsPlaybackPreviousButton => 'Nút Bài trước';

  @override
  String get settingsPlaybackPreviousAlways => 'Luôn về bài trước';

  @override
  String get settingsPlaybackPreviousAlwaysDesc => 'Mặc định';

  @override
  String get settingsPlaybackPreviousRestart => 'Quá 3 giây thì về đầu bài';

  @override
  String get settingsPlaybackPreviousRestartDesc =>
      'Bấm trong 3 giây đầu bài thì về bài trước';

  @override
  String get settingsPlaybackHistory => 'Ghi lịch sử nghe';

  @override
  String get settingsPlaybackHistoryDesc =>
      'Dùng cho Lịch sử, Phát nhiều nhất, Nghe tiếp.';

  @override
  String get settingsPlaybackHistoryOff => 'Lịch sử đã ghi vẫn giữ';

  @override
  String get settingsPlaybackListenRule => 'Tính một lượt nghe sau';

  @override
  String get settingsPlaybackListenCaption =>
      'Bài được tính một lượt nghe khi tới mốc nào trước. Mặc định 4 phút hoặc 50 %.';

  @override
  String get settingsPlaybackListenNoTime => 'Không dùng';

  @override
  String get settingsPlaybackListenEndLabel => 'Hết bài';

  @override
  String settingsPlaybackListenTimeLive(String duration) {
    return 'Sau $duration nghe';
  }

  @override
  String get settingsPlaybackListenNoTimeLive => 'Không tính theo thời gian';

  @override
  String settingsPlaybackListenPercentLive(int percent) {
    return 'hoặc khi nghe $percent % bài';
  }

  @override
  String get settingsPlaybackListenEndLive => 'hoặc khi nghe hết bài';

  @override
  String settingsPlaybackListenTimeOrPercent(String duration, int percent) {
    return '$duration hoặc $percent %';
  }

  @override
  String settingsPlaybackListenTimeOrEnd(String duration) {
    return '$duration hoặc hết bài';
  }

  @override
  String get settingsPlaybackListenEnd => 'Nghe hết bài';

  @override
  String settingsPlaybackListenPercentOnly(int percent) {
    return '$percent % bài';
  }

  @override
  String settingsDurationSeconds(int seconds) {
    return '$seconds giây';
  }

  @override
  String settingsDurationMinutes(int minutes) {
    return '$minutes phút';
  }

  @override
  String settingsDurationMinutesSeconds(int minutes, int seconds) {
    return '$minutes phút $seconds giây';
  }

  @override
  String get settingsAppearancePureBlackDesc =>
      'Nền đen hẳn khi chủ đề Tối, hợp với màn OLED.';

  @override
  String get settingsAppearanceMotionDesc =>
      'Tắt thì trang và sheet hiện ngay, không trượt.';

  @override
  String get settingsAppearanceWindowFrameDesc =>
      'Dùng thanh tiêu đề và viền cửa sổ của hệ thống thay cho thanh của Hilody.';

  @override
  String get settingsAppearanceWindowFrameApply =>
      'Áp dụng sau khi mở lại Hilody';

  @override
  String get settingsAppearanceTextSizeDefault => 'Mặc định';

  @override
  String settingsSectionHintTooltip(String section) {
    return 'Giải thích $section';
  }

  @override
  String settingsLibraryTracksCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài',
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
      other: '$countString album',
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
      other: '$countString nghệ sĩ',
    );
    return '$_temp0';
  }

  @override
  String settingsLibraryLastScan(String time, int added) {
    final intl.NumberFormat addedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String addedString = addedNumberFormat.format(added);

    return 'Quét lần cuối $time · thêm $addedString bài';
  }

  @override
  String get settingsLibraryBlockScan => 'Quét';

  @override
  String get settingsLibraryBlockOrganise => 'Sắp xếp';

  @override
  String get settingsLibraryBlockRemoved => 'Đã loại';

  @override
  String settingsLibraryFoldersEstimate(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Khoảng $countString bài';
  }

  @override
  String get settingsLibraryMinDuration => 'Bỏ qua tệp ngắn hơn';

  @override
  String get settingsLibraryMinDurationCaption =>
      'Nhạc chuông, âm báo, đoạn ghi âm ngắn. Áp dụng ở lần quét sau.';

  @override
  String get settingsLibraryMinSize => 'Bỏ qua tệp nhỏ hơn';

  @override
  String get settingsLibraryMinSizeCaption =>
      'Tính theo dung lượng tệp. Áp dụng ở lần quét sau.';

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
  String get settingsLibraryFormats => 'Định dạng được quét';

  @override
  String get settingsLibraryFormatsCaption =>
      'Bỏ chọn để không quét định dạng đó. Cần giữ ít nhất một.';

  @override
  String get settingsLibraryFormatsKeepOne => 'cần giữ ít nhất một';

  @override
  String get settingsLibraryFormatsAll => 'Tất cả';

  @override
  String get settingsLibraryFormatsSelectAll => 'Chọn tất cả';

  @override
  String settingsCountOfTotal(int n, int total) {
    return '$n / $total';
  }

  @override
  String get settingsLibraryDedupName => 'Gộp bài trùng tên tệp';

  @override
  String get settingsLibraryDedupNameDesc =>
      'Tệp cùng tên ở các thư mục khác nhau chỉ hiện một bài, bản chất lượng cao nhất. Tệp không bị xoá.';

  @override
  String get settingsLibraryNomedia => 'Bỏ qua thư mục có tệp .nomedia';

  @override
  String get settingsLibraryNomediaDesc =>
      'Như Android: thư mục có .nomedia không được quét.';

  @override
  String get settingsLibraryWatch => 'Tự cập nhật khi thư mục thay đổi';

  @override
  String get settingsLibraryWatchDesc =>
      'Thấy tệp mới ngay, không cần quét lại.';

  @override
  String get settingsLibraryRulesApplyLater => 'Áp dụng ở lần quét sau';

  @override
  String get settingsLibraryRescanning => 'Đang quét lại thư viện ở nền';

  @override
  String get settingsLibraryMergeFolders =>
      'Gộp thư mục chỉ có một thư mục con';

  @override
  String get settingsLibraryMergeFoldersDesc =>
      'Tab Thư mục: đi thẳng xuống thư mục con duy nhất.';

  @override
  String get settingsLibraryAlbumGrouping => 'Gom nhóm album';

  @override
  String get settingsLibraryRemoved => 'Đã loại khỏi thư viện';

  @override
  String get settingsLibraryTabsHintMobile =>
      'Bật tab muốn hiện, kéo để sắp xếp. Ít nhất 1 tab. Tab là hàng tab con ở đầu Thư viện.';

  @override
  String get settingsLibraryTabsHintDesktop =>
      'Bật tab muốn hiện, kéo để sắp xếp. Ít nhất 1 tab. Tab là các mục Thư viện ở thanh bên.';

  @override
  String settingsLibraryRemoveFolderTitle(String name) {
    return 'Bỏ thư mục “$name”?';
  }

  @override
  String get settingsLibraryRemoveFolderBody =>
      'Các bài trong thư mục này sẽ rời thư viện (playlist giữ chỗ, đánh dấu mất tệp).\n\nTệp trong máy không bị xoá.';

  @override
  String settingsLibraryRemoveFolderBodyCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài trong thư mục này sẽ rời thư viện (playlist giữ chỗ, đánh dấu mất tệp).\n\nTệp trong máy không bị xoá.';
  }

  @override
  String get settingsLibraryRemoveFolderConfirm => 'Bỏ thư mục';

  @override
  String settingsLibraryFolderRemoved(String name) {
    return 'Đã bỏ “$name”';
  }

  @override
  String settingsLibraryFolderRemovedCount(String name, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã bỏ “$name” · $countString bài rời thư viện';
  }

  @override
  String get settingsLibraryLastFolderTitle => 'Không bỏ được thư mục cuối';

  @override
  String settingsLibraryLastFolderBody(String name) {
    return 'Thư viện cần ít nhất một thư mục nhạc. Thêm thư mục khác trước, rồi bỏ “$name”.';
  }

  @override
  String settingsLibraryExclusionRemoved(String name) {
    return 'Thôi loại trừ “$name” · đang quét lại';
  }

  @override
  String get settingsLibraryArtistSplit => 'Tách nghệ sĩ';

  @override
  String settingsLibrarySeparatorCount(int count) {
    return '$count dấu tách';
  }

  @override
  String get settingsArtistSplitIntro =>
      'Một bài nhiều nghệ sĩ: Hilody tách tên theo các dấu này.';

  @override
  String get settingsArtistSplitExample => 'Ví dụ';

  @override
  String get settingsArtistSplitExampleNote =>
      'Thêm , hoặc & thì mọi tên có dấu đó sẽ bị tách — nhớ đưa tên nhóm (vd. “Earth, Wind & Fire”) vào Không tách.';

  @override
  String get settingsArtistSplitSeparators => 'Dấu tách';

  @override
  String get settingsArtistSplitSeparatorsHint =>
      'Dấu cách hiện là ␣. Thay đổi áp dụng ngay, thư viện cập nhật ở nền.';

  @override
  String get settingsArtistSplitKeep => 'Không tách';

  @override
  String get settingsArtistSplitKeepHint =>
      'Tên giữ nguyên là một nghệ sĩ dù có chứa dấu tách.';

  @override
  String get settingsArtistSplitSeparatorInput => 'Thêm dấu tách, vd. “ x ”';

  @override
  String get settingsArtistSplitKeepInput =>
      'Tên nhóm giữ nguyên, vd. “Earth, Wind & Fire”';

  @override
  String get settingsArtistSplitAdd => 'Thêm';

  @override
  String settingsArtistSplitRemove(String value) {
    return 'Bỏ $value';
  }

  @override
  String get settingsArtistSplitNoSeparators =>
      'Không có dấu tách nào: tên nghệ sĩ giữ nguyên.';

  @override
  String get settingsArtistSplitErrEmpty => 'Chưa nhập gì';

  @override
  String get settingsArtistSplitErrDuplicate => 'Đã có trong danh sách';

  @override
  String settingsArtistSplitErrTooLong(int max) {
    return 'Tối đa $max ký tự';
  }

  @override
  String settingsArtistSplitErrFull(int max) {
    return 'Tối đa $max mục';
  }

  @override
  String get settingsArtistSplitReset => 'Khôi phục mặc định';

  @override
  String get settingsArtistSplitResetIsDefault => 'Đang là mặc định';

  @override
  String settingsArtistSplitResetTo(int count, String names) {
    return '$count dấu tách, “$names”';
  }

  @override
  String get settingsArtistSplitResetTitle => 'Khôi phục dấu tách mặc định?';

  @override
  String get settingsArtistSplitResetBody =>
      'Danh sách dấu tách và tên không tách về như lúc cài. Thư viện cập nhật ở nền.';

  @override
  String get settingsArtistSplitResetConfirm => 'Khôi phục';

  @override
  String settingsArtistSplitAdded(String value) {
    return 'Đã thêm “$value”';
  }

  @override
  String settingsArtistSplitAddedGroup(String value) {
    return 'Đã thêm “$value” · thêm tên nhóm có dấu này vào Không tách';
  }

  @override
  String settingsArtistSplitRemoved(String value) {
    return 'Đã bỏ “$value”';
  }

  @override
  String get settingsArtistSplitRestored => 'Đã khôi phục mặc định';

  @override
  String get settingsLibraryLanguageSource => 'Nguồn ngôn ngữ';

  @override
  String get settingsLibraryLanguageSourceCaption =>
      'Cách Hilody biết bài hát thuộc ngôn ngữ nào (tab Ngôn ngữ).';

  @override
  String get settingsLibraryNumberStyle => 'Kiểu số thứ tự';

  @override
  String get settingsLibraryNumberStyleCaption =>
      'Áp dụng cho trang album, playlist và bảng xếp hạng.';

  @override
  String get settingsLibraryNumberStyleOnCover => 'Trên bìa';

  @override
  String get settingsLibraryNumberStyleColumn => 'Cột số, không bìa';

  @override
  String get settingsLibraryLanguageBoth => 'Tag, rồi tự nhận diện';

  @override
  String get settingsLibraryLanguageBothDesc =>
      'Dùng tag ngôn ngữ nếu tệp có, không có thì đoán từ tên bài và lời';

  @override
  String get settingsLibraryLanguageTag => 'Chỉ tag';

  @override
  String get settingsLibraryLanguageTagDesc => 'Bài không có tag vào “Chưa rõ”';

  @override
  String get settingsLibraryLanguageDetected => 'Chỉ tự nhận diện';

  @override
  String get settingsLibraryLanguageDetectedDesc =>
      'Bỏ qua tag ngôn ngữ của tệp';

  @override
  String settingsSeekBarFallbackRowValueBroken(String style, String plugin) {
    return 'Dùng ★ $style ($plugin không đọc được)';
  }

  @override
  String get settingsSeekBarSheetColourRow => 'Màu';

  @override
  String get settingsSeekBarColourMine => 'Màu của tôi';

  @override
  String get settingsSeekBarColourMineDesc => 'Theo mục Màu ở cuối trang.';

  @override
  String settingsLibraryExcludedRescanning(String name) {
    return 'Đã loại trừ “$name” · đang quét lại';
  }

  @override
  String settingsLibraryAddedRescanning(String name) {
    return 'Đã thêm “$name” · đang quét lại';
  }

  @override
  String get settingsLibraryExcludedUndo => 'Hoàn tác';

  @override
  String get settingsPlaybackOwnVolume => 'Âm lượng riêng cho Hilody';

  @override
  String get settingsPlaybackOwnVolumeDesc =>
      'Chỉnh mịn hơn và không đổi âm lượng của app khác. Nút âm lượng của máy vẫn chỉnh âm lượng hệ thống.';

  @override
  String get settingsLibraryGenreSplit => 'Tách thể loại';

  @override
  String get settingsGenreSplitIntro =>
      'Một bài nhiều thể loại: Hilody tách theo các dấu này.';

  @override
  String get settingsGenreSplitExampleNote =>
      'Thêm & thì mọi thể loại có dấu đó sẽ bị tách — nhớ đưa tên ghép (vd. “R&B/Soul”, “Drum & Bass”) vào Không tách.';

  @override
  String get settingsGenreSplitKeepHint =>
      'Thể loại giữ nguyên dù có chứa dấu tách.';

  @override
  String get settingsGenreSplitSeparatorInput => 'Thêm dấu tách, vd. “ · ”';

  @override
  String get settingsGenreSplitKeepInput =>
      'Thể loại giữ nguyên, vd. “R&B/Soul”';

  @override
  String get settingsGenreSplitNoSeparators =>
      'Không có dấu tách nào: thể loại giữ nguyên.';

  @override
  String settingsGenreSplitResetTo(int separators, int keep) {
    return '$separators dấu tách, $keep thể loại giữ nguyên';
  }

  @override
  String get settingsGenreSplitResetTitle =>
      'Khôi phục luật tách thể loại mặc định?';

  @override
  String get settingsGenreSplitResetBody =>
      'Danh sách dấu tách và thể loại giữ nguyên về như lúc cài. Thư viện cập nhật ở nền.';

  @override
  String settingsGenreSplitAddedGroup(String value) {
    return 'Đã thêm “$value” · thêm tên thể loại ghép có dấu này vào Không tách';
  }

  @override
  String settingsSplitShowMore(int count) {
    return 'Xem thêm (còn $count mục)';
  }

  @override
  String get settingsSplitShowLess => 'Thu gọn';

  @override
  String get settingsSplitMenuTooltip => 'Tùy chọn khác';

  @override
  String get settingsSplitMenuExport => 'Xuất ra file';

  @override
  String get settingsSplitMenuExportDesc => 'Lưu danh sách ra tệp .json';

  @override
  String get settingsSplitMenuImport => 'Nhập từ file';

  @override
  String get settingsSplitMenuImportDesc =>
      'Chọn tệp .json (Thay thế hoặc Gộp)';

  @override
  String get settingsSplitMenuRestoreDeleted => 'Khôi phục mặc định đã xoá';

  @override
  String get settingsSplitMenuRestoreDeletedDesc =>
      'Thêm lại mục mặc định bị xoá, giữ mục của bạn';

  @override
  String get settingsSplitMenuClearAll => 'Xoá hết';

  @override
  String get settingsSplitMenuClearAllDesc =>
      'Xoá toàn bộ dấu tách và Không tách';

  @override
  String get settingsSplitJsonFileTypes => 'Tệp JSON';

  @override
  String settingsSplitExported(String fileName) {
    return 'Đã xuất $fileName';
  }

  @override
  String get settingsSplitExportFailed => 'Không xuất được luật tách';

  @override
  String get settingsSplitImportArtistTitle => 'Nhập luật tách nghệ sĩ';

  @override
  String get settingsSplitImportGenreTitle => 'Nhập luật tách thể loại';

  @override
  String settingsSplitImportFile(String fileName) {
    return 'Tệp: $fileName';
  }

  @override
  String get settingsSplitImportMerge => 'Gộp';

  @override
  String get settingsSplitImportMergeDesc =>
      'Thêm mục mới vào danh sách hiện tại, không xoá mục đang có';

  @override
  String get settingsSplitImportReplace => 'Thay thế toàn bộ';

  @override
  String get settingsSplitImportReplaceDesc =>
      'Xoá danh sách hiện tại rồi thay bằng tệp nhập';

  @override
  String settingsSplitImportPreviewMerge(int added, int existing, int dropped) {
    return '+$added mới · $existing đã có · $dropped bị bỏ';
  }

  @override
  String settingsSplitImportPreviewReplace(int total, int dropped) {
    return 'Thay bằng $total mục · $dropped bị bỏ';
  }

  @override
  String get settingsSplitImportLimitsNote =>
      'Mục rỗng, quá dài hoặc vượt giới hạn (64 / 1.000) được bỏ qua.';

  @override
  String settingsSplitImportSingleCharWarning(String chars) {
    return 'Cảnh báo: dấu tách một ký tự ($chars) có thể tách giữa từ.';
  }

  @override
  String get settingsSplitImportApply => 'Áp dụng';

  @override
  String get settingsSplitImported =>
      'Đã nhập luật tách · thư viện cập nhật ở nền';

  @override
  String get settingsSplitImportTooLarge => 'Tệp quá lớn (tối đa 1 MB)';

  @override
  String get settingsSplitImportInvalid =>
      'Không phải tệp luật tách hợp lệ của Hilody';

  @override
  String get settingsSplitImportEmptySection =>
      'Tệp không có luật nào cho trang này';

  @override
  String get settingsSplitImportFailed => 'Không đọc được tệp đã chọn';

  @override
  String settingsSplitRestoredDeleted(int count) {
    return 'Đã khôi phục $count mục mặc định bị xoá';
  }

  @override
  String get settingsSplitNoDeletedDefaults =>
      'Không có mục mặc định nào bị xoá';

  @override
  String get settingsSplitClearArtistTitle => 'Xoá hết luật tách nghệ sĩ?';

  @override
  String get settingsSplitClearArtistBody =>
      'Toàn bộ dấu tách và danh sách Không tách sẽ bị xoá. Khi không có dấu tách, tên nghệ sĩ sẽ giữ nguyên như trong tag.\n\nCó thể bấm Hoàn tác ngay sau đó; thư viện chỉ quét lại sau khi thanh thông báo đóng.';

  @override
  String get settingsSplitClearGenreTitle => 'Xoá hết luật tách thể loại?';

  @override
  String get settingsSplitClearGenreBody =>
      'Toàn bộ dấu tách và danh sách Không tách sẽ bị xoá. Khi không có dấu tách, thể loại sẽ giữ nguyên như trong tag.\n\nCó thể bấm Hoàn tác ngay sau đó; thư viện chỉ quét lại sau khi thanh thông báo đóng.';

  @override
  String get settingsSplitClearConfirm => 'Xoá hết';

  @override
  String get settingsSplitCleared => 'Đã xoá hết luật tách';

  @override
  String get settingsSplitUndo => 'Hoàn tác';

  @override
  String get settingsAlbumGroupingValueArtist => 'Nghệ sĩ album';

  @override
  String get settingsAlbumGroupingValueYear => 'Năm';

  @override
  String get settingsAlbumGroupingValueArtistYear => 'Nghệ sĩ album · Năm';

  @override
  String get settingsAlbumGroupingValueTitleOnly => 'Chỉ tên album';

  @override
  String get settingsAlbumGroupingIntro =>
      'Bài cùng tên album là một album. Bật thêm điều kiện bên dưới để tách các bản phát hành cùng tên.';

  @override
  String get settingsAlbumGroupingSection => 'Điều kiện tách';

  @override
  String get settingsAlbumGroupingSectionHint =>
      'Mã nhận diện MusicBrainz trong tag luôn được dùng tự động nếu có. Đổi cài đặt áp dụng ngay ở nền — không cần đọc lại tag từ tệp.';

  @override
  String get settingsAlbumGroupingByArtist => 'Tách theo nghệ sĩ album';

  @override
  String get settingsAlbumGroupingByArtistDesc =>
      'Tách album cùng tên nhưng khác nghệ sĩ album. Album thiếu nghệ sĩ album mà có nhiều ca sĩ cùng thư mục vẫn gom thành Nhiều nghệ sĩ.';

  @override
  String get settingsAlbumGroupingByYear => 'Tách theo năm';

  @override
  String get settingsAlbumGroupingByYearDesc =>
      'Tách album cùng tên phát hành vào các năm khác nhau (vd. bản gốc và bản tái bản).';

  @override
  String get settingsAlbumGroupingRegroup => 'Cập nhật lại nhóm album';

  @override
  String get settingsAlbumGroupingRegroupDesc =>
      'Gom lại album từ dữ liệu đã có, không đọc lại tag';

  @override
  String get settingsAlbumGroupingUpdated =>
      'Đã đổi cách nhóm album · thư viện cập nhật ở nền';

  @override
  String get settingsAlbumGroupingRegrouping =>
      'Đang cập nhật lại nhóm album ở nền (không đọc lại tag)';

  @override
  String get settingsLibraryRemovedNone => 'Không có';

  @override
  String get settingsLibraryRemovedIntro =>
      'Các bài này không hiện trong thư viện, kể cả sau khi quét lại. Tệp vẫn còn trong máy.';

  @override
  String get settingsLibraryRemovedEmpty =>
      'Không có bài nào bị loại. Loại bài bằng menu ⋮ › Loại khỏi thư viện.';

  @override
  String get settingsLibraryRemovedRestore => 'Đưa lại';

  @override
  String settingsLibraryRemovedRestoreLabel(String title) {
    return 'Đưa lại “$title”';
  }

  @override
  String get settingsLibraryRemovedRestoreAll => 'Đưa lại tất cả';

  @override
  String settingsLibraryRemovedRestoreAllNote(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString bài về lại thư viện';
  }

  @override
  String settingsLibraryRemovedRestored(String title) {
    return '“$title” đã về lại thư viện';
  }

  @override
  String get settingsLibraryRemovedRestoredAll => 'Đã đưa lại mọi bài';

  @override
  String get settingsLibraryRemovedRestoreFailed => 'Không đưa lại được bài';

  @override
  String get settingsDataTitle => 'Dữ liệu';

  @override
  String get settingsDataMeasuring => 'Đang tính…';

  @override
  String get settingsDataClearing => 'Đang xoá…';

  @override
  String get settingsDataClear => 'Xoá';

  @override
  String get settingsDataCleared => 'Đã xoá';

  @override
  String get settingsDataError => 'Chưa xoá hết. Thử lại.';

  @override
  String get settingsDataUnknown => 'Không đọc được dung lượng';

  @override
  String get settingsSongSources => 'Nguồn thông tin bài';

  @override
  String get settingsSongSourcesHint =>
      'Khi tìm thông tin bài, Hilody hỏi mọi nguồn đã cài, bạn chọn kết quả đúng. Muốn bỏ một nguồn thì gỡ ở trang plugin của nó.';

  @override
  String get settingsSongSourcesEmpty =>
      'Chưa cài plugin nào tìm được thông tin bài.';

  @override
  String get settingsSongSourceAdd => 'Thêm nguồn thông tin bài';

  @override
  String settingsSourcesCountProblems(int count, int problems) {
    return '$count nguồn · $problems cần xem';
  }

  @override
  String settingsSourcesShowAll(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Xem tất cả $count nguồn',
    );
    return '$_temp0';
  }

  @override
  String get settingsSourcesShowLess => 'Thu gọn';

  @override
  String get settingsSourcesLoading => 'Đang đọc plugin đã cài…';

  @override
  String get settingsDataCacheSection => 'Bộ nhớ đệm';

  @override
  String get settingsDataCacheHint =>
      'Xoá được, Hilody tạo hoặc tải lại khi cần. Riêng từ điển, bạn tự tải lại trong cài đặt Lời bài.';

  @override
  String get settingsDataReadings => 'Bản phiên âm';

  @override
  String get settingsDataReadingsDesc =>
      'Bản trên máy được tạo lại khi hiện lời';

  @override
  String get settingsDataReadingsMessage =>
      'Phiên âm trên máy được tạo lại khi hiện lời. Bản từ plugin chỉ có lại khi tìm lại lời, bản do AI tạo có thể tốn phí.';

  @override
  String get settingsDataWaveforms => 'Dạng sóng';

  @override
  String get settingsDataWaveformsDesc => 'Tạo lại khi phát';

  @override
  String get settingsDataWaveformsClear => 'Xoá dạng sóng';

  @override
  String get settingsDataWaveformsTitle => 'Xoá dạng sóng?';

  @override
  String get settingsDataWaveformsMessage =>
      'Dạng sóng của mỗi bài được tạo lại khi phát.';

  @override
  String get settingsDataLyrics => 'Lời bài đã tải';

  @override
  String get settingsDataLyricsDesc => 'Lời bạn đã chọn giữ không bị xoá';

  @override
  String get settingsDataLyricsClear => 'Xoá lời bài đã tải';

  @override
  String get settingsDataLyricsTitle => 'Xoá lời bài đã tải?';

  @override
  String get settingsDataLyricsMessage =>
      'Lời được tìm lại khi bạn mở bài. Lời bạn đã chọn giữ không mất.';

  @override
  String get settingsDataTranslations => 'Bản dịch lời';

  @override
  String get settingsDataTranslationsDesc => 'Dịch lại có thể tốn lượt gọi AI';

  @override
  String get settingsDataTranslationsClear => 'Xoá bản dịch lời';

  @override
  String get settingsDataTranslationsTitle => 'Xoá bản dịch lời?';

  @override
  String get settingsDataTranslationsMessage =>
      'Bài đã dịch phải dịch lại. Nếu dùng dịch vụ AI, việc đó có thể tốn phí.';

  @override
  String get settingsDataLogs => 'Nhật ký plugin';

  @override
  String get settingsDataLogsDesc => 'Dùng khi báo lỗi plugin';

  @override
  String get settingsDataLogsClear => 'Xoá nhật ký plugin';

  @override
  String get settingsDataLogsTitle => 'Xoá nhật ký plugin?';

  @override
  String get settingsDataLogsMessage =>
      'Lần chạy trước của plugin sẽ không còn trong nhật ký.';

  @override
  String get settingsDataDictionaries => 'Từ điển đã tải';

  @override
  String get settingsDataDictionariesDesc => 'Dùng để phiên âm trên máy';

  @override
  String get settingsDataDictionariesClear => 'Xoá từ điển đã tải';

  @override
  String get settingsDataDictionariesTitle => 'Xoá từ điển đã tải?';

  @override
  String get settingsDataDictionariesMessage =>
      'Phiên âm cần từ điển sẽ tạm không có, tới khi bạn tải lại trong cài đặt Lời bài.';

  @override
  String get settingsDataCovers => 'Ảnh bìa trích từ nhạc';

  @override
  String get settingsDataCoversDesc => 'Tạo hoặc tải lại khi cần';

  @override
  String get settingsDataCoversScanning =>
      'Đang quét, chờ quét xong mới xoá được';

  @override
  String get settingsDataCoversClear => 'Xoá ảnh bìa trích từ nhạc';

  @override
  String get settingsDataCoversTitle => 'Xoá ảnh bìa trích từ nhạc?';

  @override
  String get settingsDataCoversMessage =>
      'Bìa của nhạc trong máy được tạo lại ngay bằng một lượt quét. Bìa của nhạc đám mây tải lại qua mạng khi cần.';

  @override
  String get settingsDataOnlineCovers => 'Ảnh bìa trực tuyến';

  @override
  String get settingsDataOnlineCoversDesc => 'Tải lại khi cần';

  @override
  String get settingsDataOnlineCoversKept =>
      'Ảnh đang dùng trong app được giữ lại. Mở lại app rồi xoá nốt.';

  @override
  String get settingsDataOnlineCoversClear => 'Xoá ảnh bìa trực tuyến';

  @override
  String get settingsDataOnlineCoversTitle => 'Xoá ảnh bìa trực tuyến?';

  @override
  String get settingsDataOnlineCoversMessage =>
      'Bìa của bài trực tuyến được tải lại khi bạn mở tới. Bìa của plugin đã gỡ chỉ có lại khi cài lại plugin đó.';

  @override
  String get settingsDataYoursSection => 'Dữ liệu của bạn';

  @override
  String get settingsDataYoursHint => 'Do bạn tạo hoặc giữ lại, xoá là mất.';

  @override
  String get settingsDataCustomCovers => 'Ảnh bìa tự chọn';

  @override
  String get settingsDataCustomCoversDesc => 'Ảnh của album, nghệ sĩ, playlist';

  @override
  String get settingsDataCustomCoversClear => 'Xoá ảnh bìa tự chọn';

  @override
  String get settingsDataCustomCoversTitle => 'Xoá ảnh bìa tự chọn?';

  @override
  String get settingsDataCustomCoversMessage =>
      'Ảnh bạn chọn cho album, nghệ sĩ, playlist sẽ mất, bìa tự động hiện lại. Không hoàn tác được.';

  @override
  String get settingsDataLibrary => 'Thư viện, playlist, lịch sử nghe';

  @override
  String get settingsDataLibraryDesc => 'Không xoá ở đây';

  @override
  String get settingsDataTotal => 'Tổng';

  @override
  String get settingsDataEstimate => 'Ước tính';

  @override
  String get settingsDataEstimateOffline =>
      'Ước tính. Nhạc giữ offline xem ở Thư viện › Offline';

  @override
  String get settingsDataFilesSection => 'Tệp nhạc';

  @override
  String get settingsUnreadableTitle => 'Tệp đọc lỗi';

  @override
  String settingsUnreadableCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString tệp',
      zero: 'Không có tệp nào',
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
      other: '$countString thư mục không vào được',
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
      other: 'Những tệp này vẫn ở nguyên chỗ cũ. Thay tệp hỏng rồi quét lại.',
      one: 'Tệp này vẫn ở nguyên chỗ cũ. Thay tệp hỏng rồi quét lại.',
    );
    return '$_temp0';
  }

  @override
  String get settingsUnreadableRescan => 'Quét lại';

  @override
  String get settingsUnreadableScanning => 'Đang quét lại';

  @override
  String get settingsUnreadableScanningDesc =>
      'Danh sách cập nhật khi quét xong';

  @override
  String get settingsUnreadableNone => 'Mọi tệp nhạc đều đọc được.';

  @override
  String get settingsUnreadableFolders => 'Không vào được thư mục';

  @override
  String get settingsUnreadableFoldersHint =>
      'Bài trong đó giữ nguyên như lần quét trước.';

  @override
  String get settingsUnreadableBroken => 'Tệp hỏng hoặc chưa chép xong';

  @override
  String get settingsUnreadableBrokenHint =>
      'Không đọc được thông tin trong tệp nên bài có thể thiếu tên, ca sĩ, album.';

  @override
  String get settingsUnreadableCover => 'Không đọc được ảnh bìa';

  @override
  String get settingsUnreadableCoverHint => 'Bài vẫn phát bình thường.';

  @override
  String get settingsUnreadableTransient => 'Lỗi tạm thời ở lần quét vừa rồi';

  @override
  String get settingsUnreadableTransientHint =>
      'Hilody tự thử lại ở lần quét sau.';

  @override
  String settingsUnreadableSkipped(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$countString tệp khác chưa đọc được lần này, thông tin cũ được giữ',
    );
    return '$_temp0';
  }

  @override
  String settingsUnreadableMore(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Xem thêm (còn $countString tệp)';
  }

  @override
  String settingsUnreadableGroup(String title, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$title · $countString';
  }

  @override
  String get settingsBackupSection => 'Sao lưu';

  @override
  String get settingsBackupExport => 'Xuất ra tệp';

  @override
  String get settingsBackupExportDesc =>
      'Playlist, lịch sử nghe, chỉnh sửa và cài đặt vào một tệp';

  @override
  String get settingsBackupChoose => 'Chọn phần để xuất';

  @override
  String get settingsBackupPlaylists => 'Playlist và Yêu thích';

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

    return '$playlistsString playlist, $favoritesString bài yêu thích, $savedString album và playlist trực tuyến đã lưu, $libraryString bài trực tuyến trong Thư viện';
  }

  @override
  String get settingsBackupHistory => 'Lịch sử nghe';

  @override
  String settingsBackupHistoryCount(int plays) {
    final intl.NumberFormat playsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String playsString = playsNumberFormat.format(plays);

    return '$playsString lượt';
  }

  @override
  String get settingsBackupEdits => 'Chỉnh sửa của tôi';

  @override
  String get settingsBackupEditsDesc =>
      'Tag, lời, ảnh bìa tự chọn, bài đã loại';

  @override
  String get settingsBackupSettings => 'Cài đặt';

  @override
  String get settingsBackupSettingsDesc =>
      'Cài đặt app, chỉ dẫn và skill AI, danh sách plugin và tài khoản';

  @override
  String get settingsBackupCountFailed => 'Không đếm được';

  @override
  String get settingsBackupContents =>
      'Tệp có tên bài hát. Bài đám mây kèm địa chỉ máy chủ và tên đăng nhập. Nhạc trong máy kèm đường dẫn thư mục.';

  @override
  String get settingsBackupSettingsContents =>
      'Cài đặt kèm địa chỉ máy chủ, tên đăng nhập của các tài khoản đám mây, địa chỉ kho và chỉ dẫn AI bạn đã viết.';

  @override
  String get settingsBackupNoAudio => 'Không gồm tệp nhạc và nhạc giữ offline.';

  @override
  String get settingsBackupStart => 'Xuất…';

  @override
  String get settingsBackupRunning => 'Đang xuất';

  @override
  String get settingsBackupWriting => 'Đang ghi tệp';

  @override
  String get settingsBackupCancel => 'Huỷ';

  @override
  String get settingsBackupCancelled => 'Đã huỷ, không có tệp nào được lưu';

  @override
  String get settingsBackupSaved => 'Đã lưu bản sao lưu';

  @override
  String settingsBackupDropped(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return 'Bỏ qua $nString mục không đọc được.';
  }

  @override
  String get settingsBackupDone => 'Xong';

  @override
  String get settingsBackupError => 'Không xuất được. Thử lại.';

  @override
  String get settingsBackupWriteError =>
      'Không ghi được tệp vào chỗ đã chọn. Chọn chỗ khác rồi xuất lại.';

  @override
  String get settingsBackupSpaceError =>
      'Máy không đủ chỗ trống để xuất. Giải phóng bớt rồi thử lại.';

  @override
  String settingsBackupBrokenError(String file) {
    return 'Tệp ở chỗ đã chọn bị hỏng. Hãy xoá $file rồi xuất lại.';
  }

  @override
  String get settingsBackupTooLargeError =>
      'Bản sao lưu lớn hơn 512 MB nên chưa xuất được. Bỏ bớt một phần rồi xuất lại.';

  @override
  String get settingsImport => 'Nhập từ tệp';

  @override
  String get settingsImportDesc => 'Gộp vào dữ liệu đang có, không xoá gì';

  @override
  String get settingsImportReading => 'Đang đọc tệp';

  @override
  String get settingsImportRunning => 'Đang nhập';

  @override
  String get settingsImportKeepUsing => 'Bạn vẫn nghe nhạc và dùng app được';

  @override
  String settingsImportCreated(String date) {
    return 'Tạo ngày $date';
  }

  @override
  String get settingsImportHolds => 'Có trong tệp';

  @override
  String get settingsImportPlaylists => 'Playlist';

  @override
  String get settingsImportFavorites => 'Bài yêu thích';

  @override
  String get settingsImportPlays => 'Lượt nghe';

  @override
  String get settingsImportNote =>
      'Nhập là gộp thêm: không xoá gì trên máy, nhập lại cùng tệp không bị trùng.';

  @override
  String get settingsImportStart => 'Nhập';

  @override
  String get settingsImportWaitExport => 'Đang xuất, xong rồi mới nhập được.';

  @override
  String get settingsBackupWaitImport => 'Đang nhập, xong rồi mới xuất được.';

  @override
  String get settingsImportChooseOther => 'Chọn tệp khác';

  @override
  String get settingsImportDamagedTitle => 'Không đọc được tệp này';

  @override
  String get settingsImportDamaged =>
      'Tệp bị hỏng hoặc chép chưa xong. Dữ liệu trên máy không đổi.';

  @override
  String get settingsImportNewerTitle => 'Tệp này từ bản Hilody mới hơn';

  @override
  String get settingsImportNewer =>
      'Cập nhật Hilody rồi nhập lại. Dữ liệu trên máy không đổi.';

  @override
  String get settingsImportTooLargeTitle => 'Tệp quá lớn';

  @override
  String get settingsImportTooLarge =>
      'Bản sao lưu của Hilody không lớn hơn 512 MB. Có thể bạn đã chọn nhầm tệp.';

  @override
  String get settingsImportNoDialogTitle => 'Không mở được hộp chọn tệp';

  @override
  String get settingsImportNoDialog => 'Thử lại. Dữ liệu trên máy không đổi.';

  @override
  String get settingsImportUnreadableTitle => 'Không đọc được tệp';

  @override
  String get settingsImportUnreadable =>
      'Kiểm tra chỗ trống rồi chọn lại. Dữ liệu trên máy không đổi.';

  @override
  String get settingsImportNotBackupTitle =>
      'Đây không phải bản sao lưu của Hilody';

  @override
  String get settingsImportNotBackup =>
      'Chọn tệp có tên bắt đầu bằng hilody-backup.';

  @override
  String get settingsImportFailed =>
      'Nhập không thành công. Dữ liệu trên máy vẫn như trước.';

  @override
  String get settingsImportDone => 'Đã nhập xong';

  @override
  String settingsImportDonePlaylists(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString playlist';
  }

  @override
  String settingsImportDoneFavorites(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString bài yêu thích';
  }

  @override
  String settingsImportDonePlays(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString lượt nghe';
  }

  @override
  String get settingsImportNothing => 'Không có gì mới';

  @override
  String get settingsImportNothingDesc => 'Không có gì cần thêm vào máy';

  @override
  String get settingsImportPartial => 'Đã nhập, còn một phần chưa xong';

  @override
  String get settingsImportPartialDesc =>
      'Một phần lỗi, nhập lại tệp để làm nốt';

  @override
  String settingsImportPending(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString mục đang chờ bài';
  }

  @override
  String get settingsImportPendingDesc =>
      'Tự gắn vào khi quét thấy bài, hoặc khi bạn thêm lại tài khoản';

  @override
  String get settingsImportPendingDrop => 'Bỏ';

  @override
  String get settingsImportPendingDropLabel => 'Bỏ mục đang chờ';

  @override
  String settingsImportPendingDropTitle(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return 'Bỏ $nString mục đang chờ?';
  }

  @override
  String get settingsImportPendingDropMessage =>
      'Lượt nghe, bài yêu thích, bài trong playlist, album đã lưu và chỉnh sửa còn đang chờ sẽ không được gắn vào nữa.\n\nMuốn lấy lại thì nhập tệp sao lưu lần nữa.';

  @override
  String get settingsImportPendingDropped => 'Đã bỏ mục đang chờ';

  @override
  String get settingsImportPendingKeepFile =>
      'Tự gắn vào khi quét thấy bài hoặc khi bạn thêm lại tài khoản. Giữ tệp này tới khi hết mục chờ';

  @override
  String settingsImportInvalid(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString mục bị bỏ qua';
  }

  @override
  String get settingsImportInvalidDesc => 'Dữ liệu trong tệp không hợp lệ';

  @override
  String get settingsImportEditedSongs => 'Bài đã sửa tag, lời';

  @override
  String get settingsImportCovers => 'Ảnh bìa tự chọn';

  @override
  String get settingsImportChooseMore => 'Chọn thêm';

  @override
  String get settingsImportUseSettings => 'Dùng cài đặt trong tệp';

  @override
  String get settingsImportUseSettingsDesc =>
      'Thay cài đặt hiện tại của máy này';

  @override
  String get settingsImportGuides => 'Chỉ dẫn và skill AI';

  @override
  String get settingsImportGuidesInstructions => 'có chỉ dẫn chung cho AI';

  @override
  String settingsImportGuidesPrompts(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString prompt';
  }

  @override
  String settingsImportGuidesSkills(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString skill';
  }

  @override
  String get settingsImportGuidesTrust => 'Chỉ bật khi bạn tin người tạo tệp';

  @override
  String get settingsImportView => 'Xem chỉ dẫn, prompt và skill';

  @override
  String get settingsImportViewTitle => 'Chỉ dẫn, prompt và skill trong tệp';

  @override
  String get settingsImportViewInstructions => 'Chỉ dẫn';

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
    return 'Công cụ: $names';
  }

  @override
  String get settingsImportViewSkillNoTools => 'Không dùng công cụ nào';

  @override
  String settingsImportDoneCovers(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString ảnh bìa';
  }

  @override
  String get settingsImportDoneEdits => 'chỉnh sửa bài hát';

  @override
  String get settingsImportDoneSettings => 'cài đặt';

  @override
  String get settingsImportDoneGuides => 'chỉ dẫn và skill AI';

  @override
  String get settingsImportPartCovers => 'ảnh bìa';

  @override
  String get settingsImportPartSettings => 'cài đặt';

  @override
  String get settingsImportPartGuides => 'chỉ dẫn và skill AI';

  @override
  String settingsImportFailedParts(String parts) {
    return 'Chưa nhập được: $parts. Nhập lại tệp để làm nốt';
  }

  @override
  String settingsImportCoversWaiting(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString ảnh bìa tự chọn chưa chép được. Quét nhạc hoặc thêm lại tài khoản xong thì nhập lại tệp này';
  }

  @override
  String settingsImportCoversNoPlaylist(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString ảnh bìa của playlist không có trên máy bị bỏ qua';
  }

  @override
  String get settingsImportToAdd => 'Bạn tự thêm sau khi nhập';

  @override
  String settingsImportToAddAccounts(String names) {
    return 'Tài khoản đám mây: $names';
  }

  @override
  String settingsImportToAddPlugins(String names) {
    return 'Plugin: $names';
  }

  @override
  String settingsImportToAddSkins(String names) {
    return 'Skin: $names';
  }

  @override
  String settingsImportToAddSkills(String names) {
    return 'Skill từ repository: $names';
  }

  @override
  String settingsImportToAddRepos(String names) {
    return 'Repository: $names';
  }

  @override
  String settingsImportToAddReading(String names) {
    return 'Chọn lại plugin AI phiên âm: $names';
  }

  @override
  String settingsImportToAddTranslation(String names) {
    return 'Chọn lại dịch vụ dịch: $names';
  }

  @override
  String settingsImportMoreNames(String names, int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$names và $nString mục khác';
  }

  @override
  String get settingsStreamSection => 'Nhạc nghe trực tuyến';

  @override
  String get settingsStreamListened => 'Nhạc đã nghe trực tuyến';

  @override
  String get settingsStreamListenedDesc => 'Nghe lại không tốn mạng';

  @override
  String get settingsStreamFull => 'Máy sắp hết chỗ nên tạm ngừng lưu thêm';

  @override
  String get settingsStreamClear => 'Xoá nhạc đã nghe trực tuyến';

  @override
  String get settingsStreamClearTitle => 'Xoá nhạc đã nghe trực tuyến?';

  @override
  String get settingsStreamClearMessage =>
      'Nghe lại những bài này sẽ tốn mạng. Nhạc bạn giữ offline không bị xoá.';

  @override
  String get settingsStreamPreload => 'Tải trước bài kế';

  @override
  String get settingsStreamPreloadDesc => 'Chỉ khi có Wi-Fi.';

  @override
  String get settingsStreamMax => 'Dung lượng tối đa';

  @override
  String get settingsStreamMaxCaption =>
      'Đầy thì nhạc nghe lâu nhất bị xoá trước. Máy luôn được chừa 500 MB trống.';

  @override
  String get settingsStreamMaxCaptionNoReserve =>
      'Đầy thì nhạc nghe lâu nhất bị xoá trước.';

  @override
  String get settingsStreamOff => 'Tắt';

  @override
  String get settingsStreamOffDesc => 'Không lưu nhạc nghe trực tuyến';

  @override
  String settingsStreamLowerTitle(String size) {
    return 'Giảm còn $size?';
  }

  @override
  String settingsStreamLowerMessage(String size) {
    return 'Khoảng $size nhạc nghe lâu nhất sẽ bị xoá. Nghe lại những bài đó sẽ tốn mạng.';
  }

  @override
  String get settingsStreamLower => 'Giảm';

  @override
  String get settingsStreamOffTitle => 'Tắt lưu nhạc trực tuyến?';

  @override
  String settingsStreamOffMessage(String size) {
    return '$size nhạc đã lưu sẽ bị xoá. Nghe lại những bài đó sẽ tốn mạng.';
  }

  @override
  String get settingsStreamTurnOff => 'Tắt';

  @override
  String get sleepTimerHint => 'Chạm một mục là bắt đầu ngay.';

  @override
  String get sleepTimerCancel => 'Huỷ';

  @override
  String get sleepTimerSectionDuration => 'Sau một khoảng';

  @override
  String get sleepTimerSectionTracks => 'Theo bài';

  @override
  String sleepTimerTileUntil(String time) {
    return 'đến $time';
  }

  @override
  String sleepTimerTileStartLabel(String duration, String time) {
    return 'Bắt đầu $duration, dừng lúc $time';
  }

  @override
  String get sleepTimerCustom => 'Tuỳ chỉnh…';

  @override
  String sleepTimerCustomRange(int min, int max) {
    return '$min–$max phút';
  }

  @override
  String get sleepTimerEndOfTrack => 'Hết bài này';

  @override
  String get sleepTimerEndOfAlbum => 'Hết album này';

  @override
  String get sleepTimerEndOfQueue => 'Hết hàng đợi';

  @override
  String get sleepTimerAfterTracks => 'Sau số bài…';

  @override
  String get sleepTimerAfterTracksTitle => 'Sau số bài';

  @override
  String sleepTimerAfterTracksRange(int min, int max) {
    return '$min–$max bài, tính cả bài này';
  }

  @override
  String get sleepTimerNoAlbum => 'Bài này không có album';

  @override
  String sleepTimerLeftTime(String time) {
    return 'còn $time';
  }

  @override
  String sleepTimerLeftTracks(int count) {
    return 'còn $count bài';
  }

  @override
  String get sleepTimerRepeatOneStops => 'Đang lặp một bài · dừng sau bài này';

  @override
  String get sleepTimerRepeatingOne => 'Đang lặp một bài';

  @override
  String sleepTimerLeftTracksCapped(int count) {
    return 'còn $count+ bài';
  }

  @override
  String sleepTimerLeftTracksDuration(int count, String duration) {
    return 'còn $count bài · $duration';
  }

  @override
  String sleepTimerRunningWith(String status) {
    return 'Đang chạy · $status';
  }

  @override
  String get sleepTimerCustomTitle => 'Tuỳ chỉnh';

  @override
  String get sleepTimerKindLabel => 'Kiểu hẹn giờ';

  @override
  String get sleepTimerKindMinutes => 'Phút';

  @override
  String get sleepTimerKindTracks => 'Số bài';

  @override
  String get sleepTimerFieldMinutes => 'Số phút';

  @override
  String get sleepTimerUnitMinutes => 'phút';

  @override
  String sleepTimerUnitMinutesWords(String words) {
    return 'phút · $words';
  }

  @override
  String sleepTimerUnitTracks(int count) {
    return 'bài';
  }

  @override
  String sleepTimerStopsAt(String time) {
    return 'Dừng lúc $time';
  }

  @override
  String sleepTimerStopsAfterTracks(int count) {
    return 'Tạm dừng sau $count bài, tính cả bài này';
  }

  @override
  String sleepTimerTracksCount(int count) {
    return '$count bài';
  }

  @override
  String get sleepTimerStart => 'Bắt đầu';

  @override
  String sleepTimerMinutes(int count) {
    return '$count phút';
  }

  @override
  String sleepTimerHours(int count) {
    return '$count giờ';
  }

  @override
  String sleepTimerHoursMinutes(int hours, int minutes) {
    return '$hours giờ $minutes phút';
  }

  @override
  String sleepTimerHoursMinutesShort(int hours, int minutes) {
    return '$hours giờ $minutes';
  }

  @override
  String sleepTimerChipMinutes(int minutes) {
    return '$minutes ph';
  }

  @override
  String sleepTimerAddMinutes(int minutes) {
    return 'Thêm $minutes phút';
  }

  @override
  String sleepTimerRemoveMinutes(int minutes) {
    return 'Bớt $minutes phút';
  }

  @override
  String get sleepTimerRemoveOneMinute => 'Bớt 1 phút';

  @override
  String get sleepTimerAddTrack => 'Thêm một bài';

  @override
  String get sleepTimerRemoveTrack => 'Bớt một bài';

  @override
  String sleepTimerChipPlusMinutes(int minutes) {
    return '+$minutes ph';
  }

  @override
  String get sleepTimerChipPlusHour => '+1 giờ';

  @override
  String get sleepTimerAddHour => 'Thêm 1 giờ';

  @override
  String sleepTimerStepMinus(int amount) {
    return '−$amount';
  }

  @override
  String sleepTimerStepPlus(int amount) {
    return '+$amount';
  }

  @override
  String get sleepTimerLabelSleepIn => 'Ngủ sau';

  @override
  String get sleepTimerLabelHeld => 'Tạm dừng đếm';

  @override
  String get sleepTimerLabelPauseAfter => 'Tạm dừng sau';

  @override
  String get sleepTimerLabelPauseAtEnd => 'Tạm dừng khi hết';

  @override
  String get sleepTimerWordTrack => 'bài này';

  @override
  String get sleepTimerWordAlbum => 'album này';

  @override
  String get sleepTimerWordQueue => 'hàng đợi';

  @override
  String get sleepTimerRowHeld => 'Đã tạm dừng đếm';

  @override
  String get sleepTimerRowCurrentCounts => 'Bài đang phát tính là một';

  @override
  String get sleepTimerRowLastTrack => 'bài này là bài cuối';

  @override
  String sleepTimerRowTracksOf(int left, int total) {
    return '$left / $total';
  }

  @override
  String get sleepTimerRowQueueKept => 'hàng đợi vẫn giữ';

  @override
  String get sleepTimerPauseCounting => 'Tạm dừng đếm';

  @override
  String get sleepTimerResumeCounting => 'Tiếp tục đếm';

  @override
  String get sleepTimerTurnOff => 'Tắt hẹn giờ';

  @override
  String get sleepTimerChange => 'Đổi…';

  @override
  String sleepTimerStatusMinutes(String duration) {
    return 'Ngủ sau $duration';
  }

  @override
  String sleepTimerStatusHeld(String duration) {
    return 'Tạm dừng đếm · còn $duration';
  }

  @override
  String sleepTimerStatusTracks(int count) {
    return 'Tạm dừng sau $count bài';
  }

  @override
  String get sleepTimerStatusEndTrack => 'Tạm dừng khi hết bài này';

  @override
  String get sleepTimerStatusEndAlbum => 'Tạm dừng khi hết album này';

  @override
  String get sleepTimerStatusEndQueue => 'Tạm dừng khi hết hàng đợi';

  @override
  String get sleepTimerPillTrack => 'Bài';

  @override
  String get sleepTimerPillAlbum => 'Album';

  @override
  String get sleepTimerTileQueue => 'Cuối hàng';

  @override
  String sleepTimerKindLeft(String kind, String left) {
    return '$kind, $left';
  }

  @override
  String get sleepTimerEntryEndTrack => 'hết bài này';

  @override
  String get sleepTimerEntryEndAlbum => 'hết album này';

  @override
  String get sleepTimerEntryEndQueue => 'hết hàng đợi';

  @override
  String sleepTimerEntryRunning(String status) {
    return 'Hẹn giờ ngủ: $status';
  }

  @override
  String sleepTimerMenuRunning(String status) {
    return 'Hẹn giờ ngủ · $status';
  }

  @override
  String get sleepTimerHeldSuffix => '(tạm dừng đếm)';

  @override
  String sleepTimerAnnounceStartMinutes(String duration, String time) {
    return 'Đã hẹn giờ ngủ $duration, dừng lúc $time';
  }

  @override
  String sleepTimerAnnounceStartTracks(int count) {
    return 'Đã hẹn giờ ngủ, tạm dừng sau $count bài';
  }

  @override
  String get sleepTimerAnnounceStartEndTrack =>
      'Đã hẹn giờ ngủ, tạm dừng khi hết bài này';

  @override
  String get sleepTimerAnnounceStartEndAlbum =>
      'Đã hẹn giờ ngủ, tạm dừng khi hết album này';

  @override
  String get sleepTimerAnnounceStartEndQueue =>
      'Đã hẹn giờ ngủ, tạm dừng khi hết hàng đợi';

  @override
  String get sleepTimerAnnounceHeld => 'Đã tạm dừng đếm';

  @override
  String get sleepTimerAnnounceResumed => 'Đã tiếp tục đếm';

  @override
  String get sleepTimerAnnounceCancelled => 'Đã tắt hẹn giờ ngủ';

  @override
  String get sleepTimerAnnounceExpired =>
      'Hẹn giờ ngủ đã hết, nhạc đã tạm dừng';

  @override
  String get sleepTimerKindAt => 'Vào lúc';

  @override
  String get sleepTimerAtTitle => 'Vào lúc…';

  @override
  String get sleepTimerAtCaption => 'Đặt giờ tắt như báo thức';

  @override
  String get sleepTimerFieldAt => 'Giờ tắt';

  @override
  String get sleepTimerToday => 'hôm nay';

  @override
  String get sleepTimerTomorrow => 'ngày mai';

  @override
  String sleepTimerPillLeft(String duration) {
    return 'Còn $duration';
  }

  @override
  String sleepTimerAtTooFar(String time) {
    return 'Chỉ hẹn được trong 12 giờ tới, đến $time';
  }

  @override
  String get historyTitle => 'Lịch sử';

  @override
  String historyHeroPlays(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lượt nghe',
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
      other: '$songsString bài',
    );
    return '$_temp0 · từ $date';
  }

  @override
  String historyBarCount(String year, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lượt nghe',
    );
    return '$year · $_temp0';
  }

  @override
  String get historyJumpToDay => 'Nhảy tới ngày';

  @override
  String get historyYearsLabel => 'Năm';

  @override
  String get historyDayToday => 'Hôm nay';

  @override
  String get historyDayYesterday => 'Hôm qua';

  @override
  String historyDayPlays(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lượt',
    );
    return '$_temp0';
  }

  @override
  String historyDayMenuLabel(String day) {
    return 'Thêm: $day';
  }

  @override
  String historyRowOrdinal(String time, int n) {
    return '$time · lần thứ $n';
  }

  @override
  String historyRowMissing(String time) {
    return '$time · không phát được';
  }

  @override
  String get historyMissingTap => 'Không phát được bài này';

  @override
  String historyRemoved(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã xoá $countString lượt nghe',
    );
    return '$_temp0';
  }

  @override
  String get historyRemoveFailed => 'Không xoá được lượt nghe';

  @override
  String get historyWriteFailed => 'Không lưu được thay đổi';

  @override
  String get historyEmptyMessage => 'Bài hát bạn đã phát sẽ hiện ở đây.';

  @override
  String get historyRecordingOff =>
      'Đang tắt ghi lịch sử nghe. Những gì đã ghi vẫn còn.';

  @override
  String get historyRecordingOn => 'Bật';

  @override
  String get historyRecordingOnLabel => 'Bật ghi lịch sử nghe';

  @override
  String get historyRecordingEnabled => 'Đã bật ghi lịch sử nghe';

  @override
  String historyYearFooter(String year) {
    return 'Xem năm $year';
  }

  @override
  String get historyPlayFailed => 'Không phát được lịch sử';

  @override
  String get historyMenuMostPlayed => 'Phát nhiều nhất';

  @override
  String get historyMenuClear => 'Xoá lịch sử…';

  @override
  String get historyMenuPlayDay => 'Phát cả ngày';

  @override
  String get historyMenuDeleteDay => 'Xoá ngày khỏi lịch sử';

  @override
  String get historyMenuTrackHistory => 'Lịch sử bài này';

  @override
  String get historyMenuRemovePlay => 'Xoá khỏi lịch sử';

  @override
  String get historyNothingToAdd => 'Không có bài phát được để thêm';

  @override
  String get historyMenuExportM3u => 'Xuất M3U…';

  @override
  String get historyNothingToExport => 'Không có bài nào để xuất';

  @override
  String get historyClearTitle => 'Xoá lịch sử?';

  @override
  String get historyClearHour => 'Giờ qua';

  @override
  String get historyClearToday => 'Hôm nay';

  @override
  String get historyClearWeek => '7 ngày qua';

  @override
  String get historyClearAll => 'Toàn bộ';

  @override
  String get historyClearConfirm => 'Xoá';

  @override
  String get historyClearCountFailed => 'Không đếm được số lượt nghe';

  @override
  String get historyClearRetry => 'Thử lại';

  @override
  String get historyClearFailed => 'Không xoá được lịch sử';

  @override
  String historyCleared(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã xoá $countString lượt nghe',
    );
    return '$_temp0';
  }

  @override
  String get historyDeleteDayTitle => 'Xoá ngày này khỏi lịch sử?';

  @override
  String historyDeleteDayBody(int count, String date) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lượt nghe',
    );
    return '$_temp0 của ngày $date sẽ bị xoá. Không thể hoàn tác.';
  }

  @override
  String historyFilterHint(String year) {
    return 'Lọc trong $year';
  }

  @override
  String historyFilterMatches(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lượt khớp',
    );
    return '$_temp0 · không chia theo ngày';
  }

  @override
  String historyFilterCapped(int max) {
    final intl.NumberFormat maxNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String maxString = maxNumberFormat.format(max);

    return 'Chỉ hiện $maxString lượt đầu. Thu hẹp từ khoá để thấy thêm.';
  }

  @override
  String historyFilterEmpty(String query) {
    return 'Không có lượt nghe nào khớp “$query”.';
  }

  @override
  String get historyMenuMissing => 'Không phát được';

  @override
  String get historyTrackEmpty => 'Chưa có lượt nghe nào';

  @override
  String get historyTrackColDay => 'Ngày';

  @override
  String get historyTrackColTime => 'Giờ';

  @override
  String get historyTrackColListened => 'Đã nghe';

  @override
  String historyTrackListHeader(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lượt nghe, mới nhất trước',
    );
    return '$_temp0';
  }

  @override
  String historyTrackRemovePlayLabel(String time, String date) {
    return 'Xoá lượt nghe lúc $time, $date';
  }

  @override
  String historyTrackSummaryLast(String when) {
    return 'Lần cuối: $when';
  }

  @override
  String historyTrackSummaryFirst(String date) {
    return 'Lần đầu: $date';
  }

  @override
  String historyTrackSummaryTotal(String duration) {
    return 'Đã nghe tổng: $duration';
  }

  @override
  String historyTrackListened(String duration) {
    return 'đã nghe $duration';
  }

  @override
  String historyTrackWhen(String day, String time) {
    return '$day $time';
  }

  @override
  String get historyRangeDialogCaption => 'Khoảng tuỳ chọn';

  @override
  String get historyRangePickStart => 'Chọn ngày bắt đầu';

  @override
  String get historyRangePickEnd => 'Chọn ngày kết thúc';

  @override
  String historyRangeDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ngày',
    );
    return '$_temp0';
  }

  @override
  String get historyRangeDayHasListens => 'Có lượt nghe';

  @override
  String get historyRangeStartPlaceholder => 'Ngày bắt đầu';

  @override
  String get historyRangeEndPlaceholder => 'Ngày kết thúc';

  @override
  String get historyRangeSave => 'Lưu';

  @override
  String get historyMostPlayedRange1Day => '1 ngày';

  @override
  String get historyMostPlayedRange7Days => '7 ngày';

  @override
  String get historyMostPlayedRange30Days => '30 ngày';

  @override
  String get historyMostPlayedRange6Months => '6 tháng';

  @override
  String get historyMostPlayedRange1Year => '1 năm';

  @override
  String get historyMostPlayedRangeAll => 'Tất cả';

  @override
  String get historyMostPlayedRangeCustom => 'Tuỳ chọn…';

  @override
  String get historyMostPlayedRangesLabel => 'Khoảng thời gian';

  @override
  String get historyMostPlayedPrevious => 'Kỳ trước';

  @override
  String get historyMostPlayedNext => 'Kỳ sau';

  @override
  String historyMostPlayedTop(int count) {
    return 'Top $count';
  }

  @override
  String get historyMostPlayedLimitCustom => 'Tuỳ chọn…';

  @override
  String get historyMostPlayedLimitHint => 'Từ 1 đến 1000 bài';

  @override
  String historyMostPlayedLimitCustomValue(int count) {
    return 'Top $count · từ 1 đến 1000 bài';
  }

  @override
  String get historyMostPlayedLimitTitle => 'Số bài xếp hạng';

  @override
  String get historyMostPlayedLimitField => 'Số bài';

  @override
  String get historyMostPlayedLimitError => 'Chỉ nhận số từ 1 đến 1000';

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
      other: '$songsString bài',
    );
    String _temp1 = intl.Intl.pluralLogic(
      plays,
      locale: localeName,
      other: '$playsString lượt nghe',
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
      other: '$countString lượt',
    );
    return '$_temp0';
  }

  @override
  String historyMostPlayedRowMissing(String plays) {
    return '$plays · không phát được';
  }

  @override
  String get historyMostPlayedEmpty => 'Không có lượt nghe trong khoảng này.';

  @override
  String get historyMostPlayedPlayFailed => 'Không phát được danh sách';

  @override
  String get historyMostPlayedMenuPlay => 'Phát (theo thứ hạng)';

  @override
  String historyMostPlayedPlaylistName(String range) {
    return 'Nghe nhiều nhất · $range';
  }

  @override
  String get historyMostPlayedOpenDay => 'Mở trong Phát nhiều nhất';

  @override
  String get homeShelfRecent => 'Nghe gần đây';

  @override
  String get homeShelfAdded => 'Mới thêm';

  @override
  String get homeShelfMemories => 'Kí ức';

  @override
  String get homeShelfAlbums => 'Album gần đây';

  @override
  String get homeShelfArtists => 'Nghệ sĩ gần đây';

  @override
  String homeWindowDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ngày',
    );
    return '$_temp0';
  }

  @override
  String get homeWindowAll => 'Tất cả';

  @override
  String get homeWindowGroup => 'Khoảng thời gian';

  @override
  String get homeWindowCustom => 'Tuỳ chọn…';

  @override
  String get homeAddedDayMark => 'Có bài mới thêm';

  @override
  String get homeAddedEmpty => 'Không có bài nào được thêm trong khoảng này.';

  @override
  String get homeMemoriesEmpty => 'Ngày này năm ngoái bạn chưa nghe bài nào.';

  @override
  String get homeAlbumsEmpty => 'Chưa nghe album nào trong thư viện.';

  @override
  String get homeArtistsEmpty => 'Chưa nghe nghệ sĩ nào trong thư viện.';

  @override
  String get homeNoPlaysTitle => 'Nghe vài bài để Trang chủ đầy lên';

  @override
  String get homeNoPlaysBody =>
      'Bài, album và nghệ sĩ bạn nghe gần đây sẽ hiện ở đây.';

  @override
  String get homePermissionTitle => 'Hilody không còn quyền đọc nhạc';

  @override
  String get homePermissionBody =>
      'Không quét và không phát được bài trong máy. Bật lại quyền Nhạc và âm thanh.';

  @override
  String get homePermissionLater => 'Để sau';

  @override
  String get homePermissionGrant => 'Cấp quyền';

  @override
  String get homePermissionOpenSettings => 'Mở cài đặt ứng dụng';

  @override
  String get savedQueueExplain =>
      'Khi bạn phát thứ khác, hàng đợi bị thay được giữ ở đây (tối đa 20, cũ nhất bị bỏ).';

  @override
  String get savedQueueEmpty =>
      'Chưa có hàng đợi nào được lưu. Khi bạn phát thứ khác, hàng đợi bị thay sẽ được giữ ở đây.';

  @override
  String savedQueueName(String day, String time) {
    return '$day · $time';
  }

  @override
  String savedQueueExportName(String date) {
    return 'Hàng đợi $date';
  }

  @override
  String savedQueueMissing(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài không còn',
    );
    return '$_temp0';
  }

  @override
  String savedQueueFromAlbum(String name) {
    return 'Từ album $name';
  }

  @override
  String savedQueueFromArtist(String name) {
    return 'Từ nghệ sĩ $name';
  }

  @override
  String savedQueueFromGenre(String name) {
    return 'Từ thể loại $name';
  }

  @override
  String savedQueueFromLanguage(String name) {
    return 'Từ ngôn ngữ $name';
  }

  @override
  String savedQueueFromFolder(String name) {
    return 'Từ thư mục $name';
  }

  @override
  String savedQueueFromPlaylist(String name) {
    return 'Từ playlist $name';
  }

  @override
  String get savedQueueFromFavorites => 'Từ Yêu thích';

  @override
  String get savedQueueFromSongs => 'Từ Bài hát';

  @override
  String get savedQueueFromSelection => 'Từ các bài đã chọn';

  @override
  String savedQueueFromList(String name) {
    return 'Từ $name';
  }

  @override
  String get savedQueueNoSongs => 'Hàng đợi này không còn bài nào.';

  @override
  String get savedQueuePlayRow => 'Phát hàng đợi này';

  @override
  String savedQueueBar(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài, theo thứ tự đã phát',
    );
    return '$_temp0';
  }

  @override
  String savedQueuePlaying(String name, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đang phát hàng đợi $name ($countString bài). Hàng đợi cũ đã được lưu.';
  }

  @override
  String get savedQueueNotFoundTitle => 'Không tìm thấy hàng đợi';

  @override
  String get savedQueueNotFoundMessage =>
      'Hàng đợi này đã bị xoá, hoặc bị bỏ khi có hơn 20 hàng đợi.';

  @override
  String get savedQueueMenuPlay => 'Phát (thay hàng đợi hiện tại)';

  @override
  String get savedQueueMenuAppend => 'Thêm vào cuối hàng đợi';

  @override
  String get savedQueueMenuSaveAsPlaylist => 'Lưu thành playlist…';

  @override
  String get savedQueueMenuRemoveMissing => 'Bỏ các bài không còn';

  @override
  String get savedQueueMenuDelete => 'Xoá hàng đợi này';

  @override
  String get savedQueueDeleteTitle => 'Xoá hàng đợi này?';

  @override
  String get savedQueueDeleteBody => 'Các bài vẫn còn trong thư viện.';

  @override
  String get savedQueueDeleted => 'Đã xoá hàng đợi';

  @override
  String get savedQueueDeleteFailed => 'Không xoá được hàng đợi';

  @override
  String savedQueueRemovedMissing(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã bỏ $countString bài',
    );
    return '$_temp0';
  }

  @override
  String get savedQueueRemoveFailed => 'Không bỏ được các bài không còn';

  @override
  String savedQueueLivePlaying(String songs) {
    return 'Đang phát · $songs';
  }

  @override
  String savedQueueLivePaused(String songs) {
    return 'Tạm dừng · $songs';
  }

  @override
  String get lyricsLabelTagKaraoke => 'Lời trong tag · Karaoke';

  @override
  String get lyricsLabelTagSynced => 'Lời trong tag · Đồng bộ';

  @override
  String get lyricsLabelTagPlain => 'Lời trong tag · Thường';

  @override
  String get lyricsLabelLrcKaraoke => 'Tệp .lrc · Karaoke';

  @override
  String get lyricsLabelLrcSynced => 'Tệp .lrc · Đồng bộ';

  @override
  String get lyricsLabelLrcPlain => 'Tệp .lrc · Thường';

  @override
  String get lyricsLabelOff => 'Tắt lời';

  @override
  String get lyricsLabelNone => 'Không có lời';

  @override
  String get lyricsPlainNote =>
      'Lời thường, không có mốc thời gian: không tự cuộn.';

  @override
  String get lyricsNoneMessage =>
      'Không có lời trong tệp hay tệp .lrc cạnh bài.';

  @override
  String get lyricsOffMessageDesktop => 'Chuột phải nút lời để bật lại nhanh.';

  @override
  String get lyricsOffMessageMobile =>
      'Bạn chọn “Không hiện lời” trong Lời cho bài này.';

  @override
  String get lyricsOffOpenChoice => 'Lời cho bài này';

  @override
  String get lyricsBackToLine => 'Về dòng đang hát';

  @override
  String lyricsSeekHint(String time) {
    return 'Tua tới $time';
  }

  @override
  String lyricsChatGapLeft(int seconds) {
    return '$seconds giây';
  }

  @override
  String lyricsChatAgain(int count) {
    return 'Hát lại lần $count';
  }

  @override
  String lyricsRouteAgain(int count) {
    return 'Qua lần $count';
  }

  @override
  String get lyricsGapLabel => 'Khoảng nhạc không lời';

  @override
  String get lyricsHide => 'Ẩn';

  @override
  String get lyricsHideLabel => 'Ẩn lời tới bài sau';

  @override
  String get lyricsShowAgain => 'Xem lời';

  @override
  String get lyricsHideRow => 'Ẩn lời';

  @override
  String get lyricsOpenScreen => 'Mở màn lời';

  @override
  String get lyricsPlaceRow => 'Lời ở Đang phát…';

  @override
  String get lyricsStyleSetting => 'Kiểu lời';

  @override
  String get lyricsStyleAll => 'Tất cả kiểu lời';

  @override
  String get lyricsSettingsRomanizeRow => 'Lời tiếng Nhật, Trung, Hàn';

  @override
  String get lyricsStyleList => 'Danh sách';

  @override
  String get lyricsStyleListDesc =>
      'Các câu xếp thành danh sách, câu đang hát sáng lên.';

  @override
  String get lyricsStyleChat => 'Chat hai phía';

  @override
  String get lyricsStyleChatDesc =>
      'Mỗi câu một bong bóng, đổi phía theo từng khổ.';

  @override
  String get lyricsStyleRoute => 'Tuyến tàu';

  @override
  String get lyricsStyleRouteDesc =>
      'Mỗi câu một ga. Tàu tới ga sau đúng lúc câu sau bắt đầu.';

  @override
  String get lyricsStyleDialog => 'Hộp thoại game';

  @override
  String get lyricsStyleDialogDesc =>
      'Lời hiện trong khung thoại, như đang chơi game.';

  @override
  String get lyricsDialogLog => 'Nhật ký';

  @override
  String get lyricsDialogBack => 'Quay lại';

  @override
  String get lyricsDialogNext => 'Câu sau';

  @override
  String get lyricsDialogEnd => 'Hết bài';

  @override
  String get lyricsDialogReplay => 'hát lại';

  @override
  String lyricsDialogBoxLabel(String name, String line) {
    return '$name: $line';
  }

  @override
  String get lyricsStyleHint => 'Gợi ý trước';

  @override
  String get lyricsStyleHintDesc => 'Phần chưa hát hiện mờ để hát theo.';

  @override
  String get lyricsStyleReply => 'Câu dịch là tin trả lời';

  @override
  String get lyricsStyleReplyDesc =>
      'Không áp dụng khi bản dịch đang ở kiểu Thay dòng.';

  @override
  String lyricsStyleUsing(String name) {
    return 'Đang dùng $name.';
  }

  @override
  String get lyricsHiddenNotice => 'Đã ẩn lời tới bài sau. Mở lại ở ⋮.';

  @override
  String get lyricsPlaceHint =>
      'Chỉ đổi màn Đang phát trên điện thoại. Màn lời bài hát không đổi.';

  @override
  String get lyricsPlaceSmallScreens =>
      'Trên máy màn nhỏ, lời tự hiện thành Thẻ.';

  @override
  String get lyricsPlaceCard => 'Thẻ';

  @override
  String get lyricsPlaceCover => 'Trên bìa';

  @override
  String get lyricsPlaceUnder => 'Dưới bìa';

  @override
  String get lyricsPlaceTitle => 'Dưới tên';

  @override
  String get lyricsPlaceCardDesc =>
      'Câu đang hát và câu sau, trong thẻ dưới các nút';

  @override
  String get lyricsPlaceCoverDesc => 'Chạm bìa để xem lời';

  @override
  String get lyricsPlaceUnderDesc => 'Một câu, căn giữa';

  @override
  String get lyricsPlaceTitleDesc => 'Một câu, sau tên bài';

  @override
  String get lyricsUndoHide => 'Hiện lại';

  @override
  String get lyricsCardOpenHint => 'Mở màn lời';

  @override
  String lyricsCardLabel(String title, String source) {
    return '$title · $source';
  }

  @override
  String get lyricsStatePlain => 'Lời không chạy theo bài';

  @override
  String get lyricsStatePlainAction => 'Xem cả lời';

  @override
  String get lyricsStateNotFound => 'Đã tìm, không thấy lời';

  @override
  String get lyricsStateFindMore => 'Tìm thêm';

  @override
  String get lyricsStateNoneLocal => 'Chưa có lời trong máy';

  @override
  String get lyricsStateSearchOnline => 'Tìm trực tuyến';

  @override
  String get lyricsStateNone => 'Không có lời';

  @override
  String get lyricsStateNetwork => 'Lỗi mạng khi tìm lời';

  @override
  String get lyricsStateNoAnswer => 'Nguồn lời không trả lời';

  @override
  String get lyricsStateRetry => 'Thử lại';

  @override
  String get lyricsStateNeedsConfig => 'Nguồn lời cần cấu hình';

  @override
  String get lyricsStateOpenSettings => 'Mở cài đặt';

  @override
  String get lyricsStatePaused => 'Nguồn lời đang bận';

  @override
  String lyricsStatePausedUntil(String title, String time) {
    return '$title · thử lại $time';
  }

  @override
  String get lyricsStateNoSource => 'Chưa cài nguồn lời trực tuyến';

  @override
  String get lyricsStateInstall => 'Cài';

  @override
  String get lyricsStateInstrumental => 'Bài nhạc không lời';

  @override
  String get lyricsStateNotInstrumental => 'Không phải?';

  @override
  String get lyricsStateOff => 'Đã tắt lời cho bài này';

  @override
  String get lyricsStateTurnOn => 'Bật';

  @override
  String get lyricsToastTurnedOn => 'Đã bật lời cho bài này';

  @override
  String get lyricsForTrackTitle => 'Lời cho bài này';

  @override
  String get lyricsModalClose => 'Đóng';

  @override
  String get lyricsModalNoneOnDevice => 'Không có lời trên máy';

  @override
  String get lyricsChoiceFile => 'Lời trong file';

  @override
  String get lyricsChoiceFileNone => 'Không có lời trong file';

  @override
  String get lyricsChoiceOff => 'Không hiện lời';

  @override
  String get lyricsChoiceSubTagKaraoke => 'Trong tag · Karaoke';

  @override
  String get lyricsChoiceSubTagSynced => 'Trong tag · Đồng bộ';

  @override
  String get lyricsChoiceSubTagPlain => 'Trong tag · Thường';

  @override
  String get lyricsChoiceSubLrcKaraoke => 'Tệp .lrc · Karaoke';

  @override
  String get lyricsChoiceSubLrcSynced => 'Tệp .lrc · Đồng bộ';

  @override
  String get lyricsChoiceSubLrcPlain => 'Tệp .lrc · Thường';

  @override
  String get lyricsFindOnline => 'Tìm lời trực tuyến…';

  @override
  String get lyricsFromAudio => 'Tạo lời từ âm thanh…';

  @override
  String get lyricsFromAudioSub => 'Groq Whisper';

  @override
  String get lyricsSaveLyrics => 'Lưu lời…';

  @override
  String lyricsSourceTooltipDesktop(String label) {
    return '$label (L)';
  }

  @override
  String get lyricsSourceToggleHint => 'Chuột phải: bật/tắt lời bài này';

  @override
  String get lyricsSettingsModalSettings => 'Cài đặt lời bài';

  @override
  String get lyricsSettingsDefault => 'Mặc định';

  @override
  String get lyricsSettingsDisplay => 'Hiển thị lời';

  @override
  String get lyricsSettingsFind => 'Tìm và lưu lời';

  @override
  String get lyricsSettingsSources => 'Nguồn lời trực tuyến';

  @override
  String get lyricsSettingsSourcesEmpty => 'Chưa cài nguồn lời nào.';

  @override
  String get lyricsSettingsWhere => 'Nơi hiện lời';

  @override
  String get lyricsSettingsTranslation => 'Dịch lời';

  @override
  String get lyricsSettingsSpeech => 'Tạo lời từ âm thanh';

  @override
  String get lyricsSettingsSpeechHint =>
      'Plugin chuyển giọng nói thành chữ, dùng cho “Tạo lời từ âm thanh…” trong Lời cho bài này.';

  @override
  String get lyricsSettingsFontSize => 'Cỡ chữ lời';

  @override
  String get lyricsSettingsFontSizeCaption =>
      'Áp cho màn lời, tab Lời bài và thẻ lời trên máy màn nhỏ.';

  @override
  String get lyricsSettingsSizeSmall => 'Nhỏ';

  @override
  String get lyricsSettingsSizeMedium => 'Vừa';

  @override
  String get lyricsSettingsSizeLarge => 'Lớn';

  @override
  String get lyricsSettingsAlignLeftStyle => 'Kiểu lời này luôn căn trái.';

  @override
  String get lyricsSettingsAlignSkin => 'Skin này tự căn lời.';

  @override
  String get lyricsSettingsAlign => 'Căn lời';

  @override
  String get lyricsSettingsAlignStyle => 'Theo kiểu lời';

  @override
  String get lyricsSettingsAlignCaption =>
      'Theo kiểu lời: Chat hai phía đứng hai bên, các kiểu khác căn trái.';

  @override
  String get lyricsSettingsAlignStart => 'Trái';

  @override
  String get lyricsSettingsAlignCenter => 'Giữa';

  @override
  String get lyricsSettingsAutoReturn => 'Tự về dòng đang hát';

  @override
  String get lyricsSettingsAutoReturnCaption =>
      'Sau khi bạn cuộn lời bằng tay. Tắt thì lời đứng yên tới khi bạn bấm “Về dòng đang hát”.';

  @override
  String get lyricsSettingsAutoReturnOff => 'Tắt';

  @override
  String get lyricsSettingsAutoReturn3 => '3 giây';

  @override
  String get lyricsSettingsAutoReturn5 => '5 giây';

  @override
  String get lyricsSettingsAutoReturn10 => '10 giây';

  @override
  String get lyricsSettingsDim => 'Làm mờ dòng không hát';

  @override
  String get lyricsSettingsDimLight => 'Mờ nhẹ';

  @override
  String get lyricsSettingsDimStrong => 'Mờ nhiều';

  @override
  String get lyricsSettingsDimOff => 'Tắt';

  @override
  String get lyricsSettingsRomanize => 'Phiên âm';

  @override
  String get lyricsSettingsRomanizeDesc =>
      'Romaji, Pinyin, Furigana cho lời tiếng Nhật, Trung, Hàn.';

  @override
  String get lyricsSettingsKeepAwake => 'Giữ màn hình sáng';

  @override
  String get lyricsSettingsKeepAwakeDesc =>
      'Màn hình không tắt khi đang mở màn lời.';

  @override
  String get lyricsSettingsAutoFind => 'Tự tìm lời khi bài không có lời';

  @override
  String get lyricsSettingsAutoFindDesc =>
      'Tìm ở các nguồn lời đã cài khi bài không có lời trong máy. Tắt mục này thì Hilody không tự gửi tên bài đến nguồn lời nữa.';

  @override
  String get lyricsSettingsLocalFirst => 'Lời trong máy';

  @override
  String get lyricsSettingsLocalFirstCaption =>
      'Lời đồng bộ luôn được chọn trước lời thường.';

  @override
  String get lyricsSettingsLocalTag => 'Lời trong tệp nhạc trước';

  @override
  String get lyricsSettingsLocalTagSub => 'Rồi tới tệp .lrc';

  @override
  String get lyricsSettingsLocalLrc => 'Tệp .lrc trước';

  @override
  String get lyricsSettingsLocalLrcSub => 'Rồi tới lời trong tệp nhạc';

  @override
  String get lyricsSettingsAutoSave => 'Tự lưu lời tìm được thành .lrc';

  @override
  String get lyricsSettingsAutoSaveDesc =>
      'Ghi tệp .lrc cạnh bài khi tìm được lời trực tuyến.';

  @override
  String get lyricsSettingsAddSource => 'Thêm nguồn lời trực tuyến';

  @override
  String get lyricsSettingsFloating => 'Lời nổi trên màn hình';

  @override
  String get lyricsSettingsFloatingDesc =>
      'Cửa sổ lời nhỏ luôn nằm trên các cửa sổ khác.';

  @override
  String get lyricsSettingsLockScreen => 'Lời trên màn khoá và thông báo';

  @override
  String get lyricsSettingsLockScreenDesc =>
      'Dòng đang hát hiện trong thông báo phát nhạc và trên màn khoá.';

  @override
  String get lyricsSettingsTrService => 'Dịch vụ dịch mặc định';

  @override
  String get lyricsSettingsTrServiceNone => 'Chưa chọn';

  @override
  String get lyricsSettingsTrTarget => 'Ngôn ngữ dịch mặc định';

  @override
  String get lyricsSettingsTrAhead => 'Dịch trước';

  @override
  String get lyricsSettingsTrAheadNow => 'Chỉ bài đang phát';

  @override
  String get lyricsSettingsAddTrService => 'Thêm dịch vụ dịch';

  @override
  String lyricsSettingsTrTargetAppNamed(String name) {
    return 'Theo ngôn ngữ ứng dụng ($name)';
  }

  @override
  String get lyricsSettingsTrTargetCaption =>
      'Dùng cho những bài chưa chọn ngôn ngữ riêng.';

  @override
  String get lyricsSettingsTrSize => 'Cỡ chữ bản dịch';

  @override
  String get lyricsSettingsTrSizeCaption =>
      'Dòng dịch dưới lời, hoặc dòng lời gốc nhỏ khi Thay dòng. Áp cho màn lời, tab Lời bài, dòng lời dưới bìa và thẻ lời.';

  @override
  String lyricsSettingsTrServiceNeedsConfig(String fields) {
    return 'Cần cấu hình: $fields';
  }

  @override
  String get lyricsSettingsAddSpeech => 'Thêm plugin chuyển giọng nói';

  @override
  String get lyricsSearchingTitle => 'Đang tìm lời…';

  @override
  String lyricsSearchingMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Bài này chưa có lời trong máy · đang tìm ở $count nguồn.',
    );
    return '$_temp0';
  }

  @override
  String get lyricsNoneAutoOffMessage =>
      'Không có lời trong tệp hay tệp .lrc cạnh bài. Tự tìm đang tắt.';

  @override
  String get lyricsFindManually => 'Tìm thủ công…';

  @override
  String lyricsNotFoundAsked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã tìm ở $count nguồn.',
    );
    return '$_temp0';
  }

  @override
  String get lyricsNoSourceMessage =>
      'Bài này không có lời trong máy và chưa có nguồn lời trực tuyến.';

  @override
  String get lyricsAddSource => 'Thêm nguồn lời trực tuyến';

  @override
  String get lyricsInstrumentalTitle => 'Nhạc không lời';

  @override
  String get lyricsInstrumentalMessage =>
      'Nguồn lời ghi bài này là nhạc không lời.';

  @override
  String get lyricsInstrumentalFindOnline => 'Không phải? Tìm lời trực tuyến…';

  @override
  String lyricsFailNetwork(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Lỗi mạng khi tìm ở $count nguồn',
    );
    return '$_temp0';
  }

  @override
  String get lyricsFailNeedsConfig => 'Các nguồn cần cấu hình';

  @override
  String get lyricsFailNoAnswer => 'Nguồn lời không trả lời';

  @override
  String lyricsFailedMessage(String reason) {
    return '$reason.';
  }

  @override
  String lyricsFailedRetryAt(String time) {
    return 'Tự thử lại lúc $time.';
  }

  @override
  String lyricsFailedMessageRetry(String reason, String time) {
    return '$reason · tự thử lại lúc $time.';
  }

  @override
  String lyricsPausedMessage(String time) {
    return 'Các nguồn lời đang tạm dừng tới $time: máy chủ báo quá nhiều yêu cầu. Tới giờ đó Hilody tự tìm lại.';
  }

  @override
  String get lyricsKindKaraoke => 'Karaoke';

  @override
  String get lyricsKindSynced => 'Đồng bộ';

  @override
  String get lyricsKindPlain => 'Thường';

  @override
  String lyricsOnlineLabel(String plugin, String kind) {
    return '$plugin · $kind';
  }

  @override
  String get lyricsLabelSearching => 'Đang tìm…';

  @override
  String get lyricsLabelFailed => 'Chưa tìm được lời';

  @override
  String get lyricsLabelPaused => 'Nguồn lời tạm dừng';

  @override
  String get lyricsChoiceOnline => 'Bản trực tuyến';

  @override
  String get lyricsOnlineAuto => 'tự tìm';

  @override
  String get lyricsOnlineKept => 'đã giữ';

  @override
  String get lyricsOnlineRemoved => 'plugin đã gỡ';

  @override
  String get lyricsOnlineInstrumental => 'Nhạc không lời';

  @override
  String lyricsStatusSearching(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Không có lời trên máy · đang tìm ở $count nguồn',
    );
    return '$_temp0';
  }

  @override
  String lyricsStatusNotFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Không tìm thấy lời, kể cả ở $count nguồn',
    );
    return '$_temp0';
  }

  @override
  String get lyricsStatusAutoOff => 'Không có lời trên máy · tự tìm đang tắt';

  @override
  String get lyricsStatusNoSource =>
      'Không có lời trên máy · chưa có nguồn trực tuyến';

  @override
  String lyricsStatusFailed(String reason) {
    return 'Chưa tìm được lời · $reason';
  }

  @override
  String lyricsStatusFailedRetry(String reason, String time) {
    return 'Chưa tìm được lời · $reason · thử lại lúc $time';
  }

  @override
  String get lyricsFailShortNetwork => 'lỗi mạng';

  @override
  String get lyricsFailShortNeedsConfig => 'cần cấu hình';

  @override
  String get lyricsFailShortNoAnswer => 'nguồn không trả lời';

  @override
  String lyricsStatusPaused(String time) {
    return 'Các nguồn lời đang tạm dừng tới $time (máy chủ báo quá nhiều yêu cầu)';
  }

  @override
  String lyricsFindOnlineSub(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count nguồn',
    );
    return '$_temp0';
  }

  @override
  String get lyricsAddSourceSub => 'Chưa cài plugin lời nào · mở kho plugin';

  @override
  String get lyricsChoiceReject => 'Không đúng bài';

  @override
  String get lyricsChoiceKeep => 'Giữ bản này';

  @override
  String get lyricsStatusEnableAuto => 'Bật tự tìm';

  @override
  String get lyricsPickerTitle => 'Chọn lời';

  @override
  String get lyricsPickerBack => 'Về Lời cho bài này';

  @override
  String get lyricsPickerSearchHint => 'Tên bài hát, nghệ sĩ';

  @override
  String get lyricsPickerFilterAll => 'Tất cả nguồn';

  @override
  String get lyricsPickerDeltaEqual => '±0 s';

  @override
  String get lyricsPickerDeltaEqualTip => 'Bằng thời lượng bài';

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
    return 'Dài hơn bài $seconds giây: có thể là bản khác (live, remix…)';
  }

  @override
  String lyricsPickerDeltaShorterTip(int seconds) {
    return 'Ngắn hơn bài $seconds giây: có thể là bản khác (live, remix…)';
  }

  @override
  String lyricsPickerDeltaLongerNearTip(int seconds) {
    return 'Dài hơn bài $seconds giây';
  }

  @override
  String lyricsPickerDeltaShorterNearTip(int seconds) {
    return 'Ngắn hơn bài $seconds giây';
  }

  @override
  String get lyricsPickerOpenPlugin => 'Mở trang plugin';

  @override
  String lyricsPickerEmptyNotFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Không tìm thấy trong $count nguồn',
    );
    return '$_temp0';
  }

  @override
  String get lyricsPickerPreview => 'Xem trước';

  @override
  String lyricsPickerPreviewFrom(String name) {
    return 'Xem trước · $name';
  }

  @override
  String get lyricsPickerPickOne => 'Chọn một kết quả';

  @override
  String get lyricsPickerPreviewBack => 'Về danh sách';

  @override
  String get lyricsPickerPreviewBackLabel => 'Về danh sách kết quả';

  @override
  String get lyricsPickerPlainNote => 'Lời thường, không có mốc thời gian';

  @override
  String get lyricsPickerPreviewLoading => 'Đang tải lời…';

  @override
  String get lyricsPickerPreviewFailed => 'Không tải được lời của kết quả này';

  @override
  String get lyricsPickerPreviewMissing => 'Kết quả này không có lời';

  @override
  String get lyricsPickerPreviewInstrumental => 'Bài không lời';

  @override
  String get lyricsPickerFootNote => 'Chỉ áp dụng cho bài này';

  @override
  String get lyricsPickerCancel => 'Huỷ';

  @override
  String get lyricsPickerUse => 'Dùng lời này';

  @override
  String get lyricsPickerSourcesTitle => 'Nguồn tìm kiếm';

  @override
  String get lyricsPickerSourcesAll => 'Tất cả nguồn';

  @override
  String lyricsPickerSourcesResults(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count kết quả',
    );
    return '$_temp0';
  }

  @override
  String get lyricsPickerSourcesNone => 'Không có kết quả';

  @override
  String get lyricsPickerClearSearch => 'Xoá chữ trong ô tìm';

  @override
  String get lyricsKeepFailed => 'Không lưu được lời. Thử lại sau.';

  @override
  String lyricsToastKept(String plugin) {
    return 'Đã giữ bản $plugin cho bài này';
  }

  @override
  String get lyricsToastRefusedAuto => 'Đã bỏ bản này, đang tìm lại…';

  @override
  String get lyricsToastRefusedKept => 'Đã bỏ bản đã giữ';

  @override
  String lyricsToastChosen(String plugin) {
    return 'Đã chọn lời từ $plugin cho bài này';
  }

  @override
  String get lyricsSettingsAutoFindNone =>
      'Chưa cài nguồn lời nào · thêm ở dưới';

  @override
  String lyricsSettingsSourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count nguồn',
    );
    return '$_temp0';
  }

  @override
  String get lyricsSettingsSourcesHint =>
      'Hilody hỏi trước các nguồn hay tìm được lời, rồi chọn bản khớp nhất. Lời trong máy vẫn được dùng trước. Bài trực tuyến: plugin đang phát bài cũng được hỏi. Muốn bỏ một nguồn thì gỡ ở trang plugin của nó.';

  @override
  String lyricsSettingsSourceRepo(int version) {
    return 'Plugin · bản $version';
  }

  @override
  String lyricsSettingsSourceFile(int version) {
    return 'Cài từ tệp · bản $version';
  }

  @override
  String lyricsSettingsSourceLink(int version) {
    return 'Cài từ đường dẫn · bản $version';
  }

  @override
  String get lyricsSettingsSourceNeedsConfig => 'Cần cấu hình';

  @override
  String lyricsSettingsSourcePaused(String time) {
    return 'Tạm dừng tới $time';
  }

  @override
  String get lyricsSettingsSourceBroken => 'Gói hỏng';

  @override
  String get lyricsInfoGroup => 'Lời bài hát';

  @override
  String get lyricsInfoSourceRow => 'Nguồn lời';

  @override
  String get lyricsInfoSourceTag => 'Trong tag của tệp';

  @override
  String lyricsInfoSourceLrc(String name) {
    return 'Tệp .lrc cạnh bài · $name';
  }

  @override
  String get lyricsInfoSourceLrcBare => 'Tệp .lrc cạnh bài';

  @override
  String lyricsInfoSourceKept(String plugin) {
    return 'Bản trực tuyến đã giữ · $plugin';
  }

  @override
  String get lyricsInfoNone => 'Chưa có lời';

  @override
  String get lyricsInfoNoneHint => 'Thêm lời ở menu bài › Nguồn lời bài';

  @override
  String lyricsInfoLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dòng',
    );
    return '$_temp0';
  }

  @override
  String get lyricsInfoSeeAll => 'Xem cả lời';

  @override
  String get lyricsInfoCopy => 'Chép lời';

  @override
  String lyricsInfoCopied(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã chép lời ($count dòng)',
    );
    return '$_temp0';
  }

  @override
  String get lyricsInfoShowStamps => 'Hiện mốc thời gian';

  @override
  String get lyricsInfoHideStamps => 'Ẩn mốc thời gian';

  @override
  String get lyricsInfoUnreadable => 'Không đọc được lời';

  @override
  String lyricsTranslationCredit(String by, String language) {
    return 'Dịch bởi $by · $language';
  }

  @override
  String lyricsTranslationCreditPartial(
    String by,
    String language,
    int done,
    int total,
  ) {
    return 'Dịch bởi $by · $language · dịch dở $done/$total dòng';
  }

  @override
  String lyricsTranslationCreditOther(String plugin) {
    return 'Bản có sẵn của $plugin';
  }

  @override
  String get lyricsLangVi => 'Tiếng Việt';

  @override
  String get lyricsLangEn => 'Tiếng Anh';

  @override
  String get lyricsLangJa => 'Tiếng Nhật';

  @override
  String get lyricsLangKo => 'Tiếng Hàn';

  @override
  String get lyricsLangZhHans => 'Tiếng Trung (giản thể)';

  @override
  String get lyricsLangZhHant => 'Tiếng Trung (phồn thể)';

  @override
  String get lyricsLangFr => 'Tiếng Pháp';

  @override
  String get lyricsLangDe => 'Tiếng Đức';

  @override
  String get lyricsLangEs => 'Tiếng Tây Ban Nha';

  @override
  String get lyricsLangIt => 'Tiếng Ý';

  @override
  String get lyricsLangRu => 'Tiếng Nga';

  @override
  String get lyricsLangPt => 'Tiếng Bồ Đào Nha';

  @override
  String get lyricsLangTh => 'Tiếng Thái';

  @override
  String get lyricsLangId => 'Tiếng Indonesia';

  @override
  String get lyricsLangHi => 'Tiếng Hindi';

  @override
  String get lyricsLangAr => 'Tiếng Ả Rập';

  @override
  String get lyricsLangNl => 'Tiếng Hà Lan';

  @override
  String get lyricsLangSv => 'Tiếng Thụy Điển';

  @override
  String get lyricsLangPl => 'Tiếng Ba Lan';

  @override
  String get lyricsLangTr => 'Tiếng Thổ Nhĩ Kỳ';

  @override
  String get lyricsLangUk => 'Tiếng Ukraina';

  @override
  String get lyricsLangCs => 'Tiếng Séc';

  @override
  String get lyricsLangEl => 'Tiếng Hy Lạp';

  @override
  String get lyricsLangFa => 'Tiếng Ba Tư';

  @override
  String get lyricsLangRo => 'Tiếng Romania';

  @override
  String get lyricsLangMs => 'Tiếng Mã Lai';

  @override
  String get lyricsLangHe => 'Tiếng Do Thái';

  @override
  String get lyricsLangFi => 'Tiếng Phần Lan';

  @override
  String get lyricsLangDa => 'Tiếng Đan Mạch';

  @override
  String get lyricsLangNo => 'Tiếng Na Uy';

  @override
  String get lyricsLangHu => 'Tiếng Hungary';

  @override
  String get lyricsLangCy => 'Tiếng Wales';

  @override
  String get lyricsLangSk => 'Tiếng Slovakia';

  @override
  String get lyricsLangSq => 'Tiếng Albania';

  @override
  String get lyricsLangHy => 'Tiếng Armenia';

  @override
  String get lyricsLangEu => 'Tiếng Basque';

  @override
  String get lyricsLangMy => 'Tiếng Myanmar';

  @override
  String get lyricsLangKa => 'Tiếng Gruzia';

  @override
  String get lyricsLangIs => 'Tiếng Iceland';

  @override
  String get lyricsLangMk => 'Tiếng Macedonia';

  @override
  String get lyricsLangMi => 'Tiếng Māori';

  @override
  String get lyricsTranslateTitle => 'Dịch lời';

  @override
  String get lyricsTranslateSettings => 'Cài đặt dịch';

  @override
  String get lyricsTranslatePreview => 'Xem trước';

  @override
  String get lyricsTranslateDisplay => 'Cách hiện bản dịch';

  @override
  String get lyricsTranslateDisplayUnder => 'Dưới dòng';

  @override
  String get lyricsTranslateDisplayReplace => 'Thay dòng';

  @override
  String get lyricsTranslateRetranslate => 'Dịch lại';

  @override
  String get lyricsTranslateSection => 'Bản dịch';

  @override
  String get lyricsTranslateSourceAuto => 'Tự nhận';

  @override
  String lyricsTranslateSourceDetected(String language) {
    return '$language · tự nhận';
  }

  @override
  String get lyricsTranslateSourceHint =>
      'Ngôn ngữ của lời, do dịch vụ dịch nhận ra';

  @override
  String get lyricsTranslateSwitch => 'Bật bản dịch';

  @override
  String lyricsTranslateTarget(String language) {
    return 'Dịch sang $language';
  }

  @override
  String get lyricsTranslateNoPluginTitle => 'Chưa có plugin dịch';

  @override
  String get lyricsTranslateNoPluginBody =>
      'Cài một plugin dịch từ kho plugin để dịch lời bài hát.';

  @override
  String get lyricsTranslateOpenStore => 'Mở kho plugin';

  @override
  String get lyricsTranslateServiceTitle => 'Dịch vụ';

  @override
  String get lyricsTranslateServiceUnset => 'Chưa chọn dịch vụ';

  @override
  String get lyricsTranslateServiceGone =>
      'Dịch vụ mặc định đã bị gỡ, chọn dịch vụ khác';

  @override
  String get lyricsTranslateServiceScope => 'Mặc định cho mọi bài';

  @override
  String get lyricsTranslateAiTag => 'AI';

  @override
  String get lyricsTranslateTuneTitle => 'Tinh chỉnh AI';

  @override
  String get lyricsTranslatePhoneticSection => 'Phiên âm';

  @override
  String get lyricsTranslatePhoneticLanguageHint => 'Ngôn ngữ của lời';

  @override
  String get lyricsTranslatePhoneticForSong => 'Phiên âm cho bài này';

  @override
  String get lyricsTranslatePhoneticBothShort => 'Furigana + Romaji';

  @override
  String get lyricsTranslatePhoneticFuriganaShort => 'Furigana';

  @override
  String get lyricsTranslatePhoneticRomajiShort => 'Romaji';

  @override
  String get lyricsTranslatePhoneticPinyinBothShort => 'Trên chữ và dưới lời';

  @override
  String get lyricsTranslatePhoneticOnDevice => 'Trên máy';

  @override
  String get lyricsTranslatePhoneticOff => 'Phiên âm đang tắt';

  @override
  String get lyricsTranslatePhoneticOffDesc =>
      'Bật lại trong Cài đặt › Lời bài › Phiên âm';

  @override
  String get lyricsTranslatePhoneticGlobal => 'Mặc định cho mọi bài';

  @override
  String lyricsTranslatePhoneticPerSong(String value) {
    return 'Riêng bài này · mặc định: $value';
  }

  @override
  String get lyricsTranslatePhoneticStyleTitle => 'Kiểu phiên âm';

  @override
  String get lyricsTranslatePhoneticSourceTitle => 'Nguồn phiên âm';

  @override
  String get lyricsTranslatePhoneticReset => 'Dùng lại mặc định cho bài này';

  @override
  String lyricsTranslatePhoneticResetDesc(String value) {
    return 'Về $value';
  }

  @override
  String get lyricsTranslatePhoneticSaveFailed =>
      'Không lưu được lựa chọn phiên âm';

  @override
  String get lyricsTranslateWorking => 'Đang dịch…';

  @override
  String lyricsTranslateWorkingCount(int done, int total) {
    return 'Đang dịch… $done/$total dòng';
  }

  @override
  String get lyricsTranslateWorkingAgain => 'Đang dịch lại…';

  @override
  String lyricsTranslateWorkingAgainCount(int done, int total) {
    return 'Đang dịch lại… $done/$total dòng';
  }

  @override
  String get lyricsTranslateCancel => 'Huỷ';

  @override
  String lyricsTranslateSame(String language, String service) {
    return 'Lời bài hát đã là $language (theo $service)';
  }

  @override
  String lyricsTranslatePartialTitle(int done, int total) {
    return 'Mới dịch được $done/$total dòng';
  }

  @override
  String lyricsTranslatePartialLine(String reason) {
    return 'Phần còn lại lỗi: $reason';
  }

  @override
  String lyricsTranslatePausedTitle(String service) {
    return '$service đang tạm dừng';
  }

  @override
  String lyricsTranslatePausedLine(String time) {
    return 'Máy chủ báo quá nhiều yêu cầu (429) · Hilody dịch lại sau $time';
  }

  @override
  String lyricsTranslateNetworkTitle(String service) {
    return 'Không kết nối được tới $service';
  }

  @override
  String get lyricsTranslateNetworkLine => 'Lỗi mạng hoặc hết thời gian chờ';

  @override
  String lyricsTranslateServerTitle(String service) {
    return '$service đang lỗi';
  }

  @override
  String get lyricsTranslateServerLine => 'Máy chủ của dịch vụ trả lỗi';

  @override
  String lyricsTranslateQuotaTitle(String service) {
    return '$service đã hết hạn mức';
  }

  @override
  String get lyricsTranslateQuotaLine =>
      'Hết lượt dịch của API key này · đợi kỳ sau hoặc đổi dịch vụ';

  @override
  String lyricsTranslateBadKeyTitle(String service) {
    return '$service báo lỗi';
  }

  @override
  String get lyricsTranslateBadKeyLine =>
      'API key không hợp lệ hoặc đã hết hạn';

  @override
  String lyricsTranslateConfigTitle(String service) {
    return '$service cần được cấu hình';
  }

  @override
  String lyricsTranslateConfigLine(String fields) {
    return 'Thiếu: $fields';
  }

  @override
  String get lyricsTranslateInvalidTitle => 'Bản dịch lệch số dòng';

  @override
  String lyricsTranslateInvalidLine(String service) {
    return '$service trả về số dòng không khớp với lời';
  }

  @override
  String get lyricsTranslateTooLongTitle => 'Lời quá dài để dịch';

  @override
  String lyricsTranslateTooLongLine(String service) {
    return 'Lời bài vượt giới hạn một lần dịch của $service';
  }

  @override
  String lyricsTranslateUnsupportedTitle(String service, String language) {
    return '$service không dịch sang $language';
  }

  @override
  String get lyricsTranslateUnsupportedLine =>
      'Chọn ngôn ngữ khác hoặc đổi dịch vụ';

  @override
  String get lyricsTranslateGoneTitle => 'Dịch vụ dịch đã bị gỡ';

  @override
  String get lyricsTranslateGoneLine => 'Chọn dịch vụ khác để dịch tiếp';

  @override
  String get lyricsTranslateUnsetTitle => 'Chưa chọn dịch vụ dịch';

  @override
  String get lyricsTranslateUnsetLine =>
      'Lời bài hát chỉ được gửi đi sau khi bạn chọn';

  @override
  String lyricsTranslateReasonPaused(String service) {
    return '$service đang tạm dừng';
  }

  @override
  String lyricsTranslateReasonNetwork(String service) {
    return 'không kết nối được tới $service';
  }

  @override
  String lyricsTranslateReasonServer(String service) {
    return '$service đang lỗi';
  }

  @override
  String lyricsTranslateReasonQuota(String service) {
    return '$service đã hết hạn mức';
  }

  @override
  String get lyricsTranslateReasonBadKey =>
      'API key không hợp lệ hoặc đã hết hạn';

  @override
  String lyricsTranslateReasonConfig(String service) {
    return '$service cần được cấu hình';
  }

  @override
  String get lyricsTranslateReasonInvalid => 'bản dịch lệch số dòng';

  @override
  String get lyricsTranslateReasonTooLong => 'lời quá dài để dịch';

  @override
  String lyricsTranslateReasonUnsupported(String service, String language) {
    return '$service không dịch sang $language';
  }

  @override
  String get lyricsTranslateReasonGone => 'dịch vụ đã bị gỡ';

  @override
  String get lyricsTranslateReasonNoService => 'chưa chọn dịch vụ';

  @override
  String get lyricsTranslateRetry => 'Thử lại';

  @override
  String get lyricsTranslateConfigure => 'Cấu hình';

  @override
  String get lyricsTranslateChangeService => 'Đổi dịch vụ';

  @override
  String get lyricsTranslateChoose => 'Chọn';

  @override
  String lyricsTranslateBarOtherLine(String service) {
    return 'Dịch lại bằng $service';
  }

  @override
  String get lyricsTranslateBarDiffTitle => 'Lựa chọn khác bản đang hiện';

  @override
  String get lyricsTranslateDiffNote => 'đổi lời dặn';

  @override
  String get lyricsTranslateDiffVersion => 'plugin đã cập nhật';

  @override
  String lyricsTranslateRetranslated(String name) {
    return 'Đã dịch lại · $name';
  }

  @override
  String get lyricsTranslateServicePageTitle => 'Dịch vụ dịch';

  @override
  String get lyricsTranslateServiceSent =>
      'Lời, tên bài và nghệ sĩ được gửi tới plugin khi dịch.';

  @override
  String get lyricsTranslateScopeTitle => 'Áp dụng cho';

  @override
  String get lyricsTranslateScopeSong => 'Bài này';

  @override
  String get lyricsTranslateScopeQueue => 'Hàng đợi';

  @override
  String get lyricsTranslateScopeAll => 'Mọi bài';

  @override
  String get lyricsTranslateScopePro =>
      'Chọn dịch vụ riêng cho bài hoặc hàng đợi: tính năng Pro';

  @override
  String get lyricsTranslateServiceSection => 'Dịch vụ';

  @override
  String get lyricsTranslateMoreServices => 'Tải thêm plugin dịch';

  @override
  String get lyricsTranslateMoreServicesSub => 'Mở kho plugin';

  @override
  String get lyricsTranslateTargetTitle => 'Dịch sang';

  @override
  String get lyricsTranslateTargetApp => 'Theo ngôn ngữ ứng dụng';

  @override
  String get lyricsTranslateTargetFailed => 'Không lưu được ngôn ngữ';

  @override
  String get lyricsTranslateModelTitle => 'Model';

  @override
  String get lyricsTranslateStyleTitle => 'Phong cách';

  @override
  String get lyricsTranslateStylePickerTitle => 'Phong cách dịch';

  @override
  String get lyricsTranslateNoteTitle => 'Lời dặn thêm';

  @override
  String lyricsTranslateNoteHelper(String plugin) {
    return 'Lời dặn thêm cho mọi bài (lưu vào cài đặt của $plugin).';
  }

  @override
  String lyricsTranslateSearchHint(int count) {
    return 'Tìm trong $count mục';
  }

  @override
  String get lyricsTranslateDefaultTag => 'mặc định';

  @override
  String get lyricsTranslateLater => 'Để sau';

  @override
  String get lyricsTranslateDone => 'Xong';

  @override
  String get lyricsTranslateWriteInvalid => 'Giá trị không hợp lệ';

  @override
  String get lyricsTranslateWriteTooLarge => 'Lời dặn quá dài';

  @override
  String get lyricsTranslateWriteUnknown => 'Plugin này không có ô này';

  @override
  String get lyricsTranslateWriteFailed => 'Không lưu được cài đặt';

  @override
  String lyricsTranslateMenuOn(String language) {
    return 'Đang dịch sang $language';
  }

  @override
  String get lyricsTranslateMenuOff => 'Đang tắt';

  @override
  String get lyricsTranslateEntryFailed => 'Dịch lỗi';

  @override
  String get lyricsTranslateEntryNoLyrics => 'Chưa có lời để dịch';

  @override
  String get lyricsTranslatePillWorking => 'Đang dịch';

  @override
  String lyricsTranslateToastOn(String language) {
    return 'Bản dịch: $language';
  }

  @override
  String get lyricsTranslateToastOff => 'Đã tắt bản dịch';

  @override
  String get lyricsToastLyricsOff => 'Đã tắt lời bài này';

  @override
  String get lyricsToastLyricsOn => 'Đã bật lại lời bài này';

  @override
  String get lyricsTranslateEntryHintDesktop =>
      'Chuột phải hoặc T: bật hoặc tắt bản dịch';

  @override
  String lyricsSourceRowRunning(String plugin) {
    return 'Đang lấy lời từ $plugin…';
  }

  @override
  String get lyricsSourceRowMissed => 'Không có lời cho bài này';

  @override
  String lyricsSourceRowFailed(String reason) {
    return 'Không lấy được lời · $reason';
  }

  @override
  String get lyricsSourceRowRetry => 'Thử lại';

  @override
  String get lyricsSourceRowNotAsked => 'Chưa lấy · bấm để lấy';

  @override
  String get lyricsFailShortRateLimited => 'máy chủ báo quá nhiều yêu cầu';

  @override
  String lyricsToastFetched(String plugin) {
    return 'Đã lấy lời từ $plugin';
  }

  @override
  String lyricsNoSourceMissedMessage(String plugin) {
    return '$plugin (nguồn đang phát) không có lời cho bài này và chưa cài plugin lời nào.';
  }

  @override
  String lyricsStatusNoSourceMissed(String plugin) {
    return '$plugin không có lời cho bài này · chưa cài plugin lời';
  }

  @override
  String get lyricsInstallLyricsPlugin => 'Cài plugin lời bài';

  @override
  String lyricsCreditSource(String plugin) {
    return 'Lời: $plugin';
  }

  @override
  String get lyricsReadingCreditOnDevice => 'Phiên âm trên máy';

  @override
  String lyricsReadingCreditBy(String source) {
    return 'Phiên âm bởi $source';
  }

  @override
  String lyricsReadingCreditCombined(String plugin) {
    return 'Phiên âm bởi $plugin + Trên máy';
  }

  @override
  String get lyricsReadingDictNoticeJa =>
      'Chữ Hán chưa có phiên âm: chưa tải từ điển tiếng Nhật';

  @override
  String get lyricsReadingDictNoticeZh =>
      'Chữ Hán chưa có phiên âm: chưa tải từ điển tiếng Trung';

  @override
  String get lyricsReadingDictDismiss => 'Bỏ qua';

  @override
  String get lyricsReadingDictDownload => 'Tải';

  @override
  String lyricsReadingEnabled(String source) {
    return 'Bật · $source';
  }

  @override
  String get lyricsReadingOff => 'Tắt';

  @override
  String get lyricsReadingShow => 'Hiện phiên âm';

  @override
  String get lyricsReadingLanguages => 'Theo ngôn ngữ';

  @override
  String get lyricsReadingLanguagesHint =>
      'Áp cho mọi bài. Chỉnh riêng một bài trong Dịch lời › Phiên âm.';

  @override
  String get lyricsReadingChinese => 'Tiếng Trung';

  @override
  String get lyricsReadingJapaneseHint =>
      'Furigana: chữ kana nhỏ trên chữ Hán. Romaji: dòng chữ Latin dưới lời.';

  @override
  String get lyricsReadingBoth => 'Furigana và Romaji';

  @override
  String get lyricsReadingFurigana => 'Chỉ Furigana';

  @override
  String get lyricsReadingRomaji => 'Chỉ Romaji';

  @override
  String get lyricsReadingNone => 'Không phiên âm';

  @override
  String get lyricsReadingPinyinUnder => 'Pinyin dưới lời';

  @override
  String get lyricsReadingPinyinAbove => 'Pinyin trên chữ';

  @override
  String get lyricsReadingPinyinBoth => 'Trên chữ và dưới lời';

  @override
  String get lyricsReadingRomaja => 'Romaja dưới lời';

  @override
  String get lyricsReadingSize => 'Cỡ chữ phiên âm';

  @override
  String get lyricsReadingSizeHint =>
      'Dòng phiên âm dưới lời và chữ nhỏ trên chữ Hán. Áp cho màn lời, tab Lời bài và thẻ lời.';

  @override
  String get lyricsReadingSourceSection => 'Nguồn';

  @override
  String get lyricsReadingSource => 'Nguồn phiên âm';

  @override
  String get lyricsReadingSourceHint =>
      'Tạo trên máy thì lời không được gửi đi đâu.';

  @override
  String get lyricsReadingAuto => 'Tự động';

  @override
  String get lyricsReadingAutoDesc =>
      'Dùng phiên âm đi kèm lời từ plugin, không có thì tạo trên máy';

  @override
  String get lyricsReadingLocal => 'Chỉ trên máy';

  @override
  String get lyricsReadingLocalDesc =>
      'Luôn tạo trên máy, kể cả khi lời từ plugin đã có phiên âm';

  @override
  String get lyricsReadingAi => 'Plugin AI';

  @override
  String get lyricsReadingDicts => 'Từ điển trên máy';

  @override
  String get lyricsReadingDictHint =>
      'Phiên âm tiếng Nhật và tiếng Trung trên máy cần từ điển để đọc chữ Hán, tải một lần. Tiếng Hàn và chữ kana không cần từ điển. Cần tải khi bạn nghe bài tiếng Nhật hoặc tiếng Trung mà lời chưa có phiên âm đi kèm. Hilody nhắc một lần ở màn lời; bỏ qua thì tải ở đây khi cần.';

  @override
  String get lyricsReadingDictJa => 'Từ điển tiếng Nhật';

  @override
  String get lyricsReadingDictZh => 'Từ điển tiếng Trung';

  @override
  String get lyricsReadingDictKana => 'chỉ phiên âm được phần kana';

  @override
  String get lyricsReadingDictChinese => 'lời tiếng Trung chưa có phiên âm';

  @override
  String lyricsReadingDictPromptWaiting(String lang) {
    String _temp0 = intl.Intl.selectLogic(lang, {
      'ja': 'tiếng Nhật',
      'other': 'tiếng Trung',
    });
    return 'Đang chờ tải từ điển $_temp0…';
  }

  @override
  String lyricsReadingDictPromptRunning(String lang, int percent) {
    String _temp0 = intl.Intl.selectLogic(lang, {
      'ja': 'tiếng Nhật',
      'other': 'tiếng Trung',
    });
    return 'Đang tải từ điển $_temp0 $percent %';
  }

  @override
  String lyricsReadingDictPromptInstalling(String lang) {
    String _temp0 = intl.Intl.selectLogic(lang, {
      'ja': 'tiếng Nhật',
      'other': 'tiếng Trung',
    });
    return 'Đang cài từ điển $_temp0…';
  }

  @override
  String get lyricsReadingDictPromptNetworkError =>
      'Không tải được từ điển. Kiểm tra mạng rồi thử lại.';

  @override
  String get lyricsReadingDictReady => 'Đã tải';

  @override
  String get lyricsReadingDictError => 'Không dùng được từ điển. Hãy tải lại.';

  @override
  String get lyricsReadingClear => 'Xoá bản phiên âm đã lưu';

  @override
  String get lyricsReadingClearDesc =>
      'Phiên âm của các bài đã mở lời, trên máy và từ plugin. Phiên âm trên máy tạo lại khi mở lời. Bản của plugin AI phải gọi lại plugin.';

  @override
  String get lyricsReadingClearTitle => 'Xoá bản phiên âm?';

  @override
  String get lyricsReadingClearMessage =>
      'Bản lời đã giữ vẫn còn phiên âm. Phiên âm trên máy tạo lại khi mở lời. Phiên âm từ plugin chỉ có lại khi tìm lại lời. Bản của plugin AI phải gọi lại plugin.';

  @override
  String get lyricsDiscardTitle => 'Bỏ kết quả tìm?';

  @override
  String get lyricsDiscardKeep => 'Ở lại';

  @override
  String get lyricsDiscardConfirm => 'Bỏ';

  @override
  String get lyricsReadingAiDesc => 'Lời được gửi tới plugin AI khi phiên âm';

  @override
  String get lyricsReadingPlugin => 'Plugin AI phiên âm';

  @override
  String get lyricsReadingPluginSent =>
      'Lời bài được gửi tới plugin này khi phiên âm.';

  @override
  String get lyricsReadingPluginAdd => 'Thêm plugin AI';

  @override
  String get lyricsReadingPluginHint =>
      'Chọn plugin để phiên âm bài này. Tới lúc đó lời dùng phiên âm trên máy.';

  @override
  String get lyricsReadingUnset =>
      'Chưa chọn plugin · đang dùng phiên âm trên máy';

  @override
  String get lyricsReadingRunning => 'Đang phiên âm…';

  @override
  String get lyricsReadingNoCantonese => 'Plugin AI chưa phiên âm tiếng Quảng';

  @override
  String get lyricsReadingAgain => 'Phiên âm lại';

  @override
  String get lyricsReadingChangePlugin => 'Đổi plugin';

  @override
  String lyricsReadingFailRest(String line) {
    return '$line · lời dùng phiên âm trên máy';
  }

  @override
  String lyricsReadingFailPartial(String line) {
    return '$line · dòng còn lại dùng phiên âm trên máy';
  }

  @override
  String lyricsReadingPausedLine(String time) {
    return 'Máy chủ báo quá nhiều yêu cầu (429) · thử lại được sau $time';
  }

  @override
  String get lyricsReadingQuotaLine =>
      'Hết lượt gọi của API key này · đợi kỳ sau hoặc đổi plugin';

  @override
  String get lyricsReadingInvalidTitle => 'Phiên âm không dùng được';

  @override
  String lyricsReadingInvalidLine(String plugin) {
    return '$plugin trả về phiên âm không khớp với lời';
  }

  @override
  String get lyricsReadingTooLongTitle => 'Lời quá dài để phiên âm';

  @override
  String lyricsReadingTooLongLine(String plugin) {
    return 'Lời bài vượt giới hạn một lần phiên âm của $plugin';
  }

  @override
  String lyricsReadingUnsupportedTitle(String plugin, String language) {
    return '$plugin không phiên âm $language';
  }

  @override
  String get lyricsReadingUnsupportedLine => 'Đổi plugin để phiên âm tiếng này';

  @override
  String lyricsReadingDone(String plugin) {
    return 'Đã phiên âm lại · $plugin';
  }

  @override
  String get lyricsReadingBarDiffTitle => 'Lựa chọn khác bản đang hiện';

  @override
  String lyricsReadingBarModel(String plugin, String from, String to) {
    return 'Bản đã lưu dùng $plugin · $from, đang chọn $to';
  }

  @override
  String lyricsStyleUnreadableNote(String skin) {
    return '$skin không đọc được nên lời đang hiện kiểu Danh sách. Khi skin đọc lại được, lời tự quay về $skin.';
  }

  @override
  String get lyricsTranslateNotForAiTitle => 'Không dịch bằng AI được';

  @override
  String get lyricsReadingNotForAiTitle => 'Không phiên âm bằng AI được';

  @override
  String get pluginsStoreTitle => 'Kho plugin';

  @override
  String get pluginsFilterTooltip => 'Lọc';

  @override
  String get pluginsFilterDiffersLabel => 'đang lọc khác mặc định';

  @override
  String get pluginsMenuTooltip => 'Tùy chọn khác';

  @override
  String get pluginsMenuInstallFile => 'Cài từ tệp…';

  @override
  String get pluginsMenuInstallLink => 'Cài từ đường dẫn…';

  @override
  String pluginsMenuRepositories(int count) {
    return 'Repository ($count)';
  }

  @override
  String get pluginsMenuRefreshAll => 'Làm mới tất cả';

  @override
  String pluginsRefreshingRepos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đang làm mới $count repository…',
    );
    return '$_temp0';
  }

  @override
  String pluginsRefreshedRepos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã làm mới $count repository.',
    );
    return '$_temp0';
  }

  @override
  String get pluginsRefreshOffline =>
      'Không làm mới được: không có kết nối mạng';

  @override
  String get pluginsRefreshFailed => 'Không làm mới được repository nào.';

  @override
  String get pluginsMenuLogsDesktop => 'Mở thư mục nhật ký';

  @override
  String get pluginsSearchHint => 'Tìm tên, tác giả, repository, #loại';

  @override
  String get pluginsSearchClear => 'Xoá';

  @override
  String pluginsSectionUpdates(int count) {
    return 'Cập nhật ($count)';
  }

  @override
  String pluginsSectionInstalled(int count) {
    return 'Đã cài ($count)';
  }

  @override
  String pluginsSectionAvailable(int count) {
    return 'Chưa cài ($count)';
  }

  @override
  String pluginsUpdateAll(int count) {
    return 'Cập nhật tất cả ($count)';
  }

  @override
  String get pluginsUpdate => 'Cập nhật';

  @override
  String pluginsUpdateTooltip(String name) {
    return 'Cập nhật $name';
  }

  @override
  String get pluginsPageSettingsTitle => 'Cài đặt của plugin';

  @override
  String get pluginsPageRefreshFailed => 'Không làm mới được danh sách';

  @override
  String pluginsInstallTooltip(String name) {
    return 'Cài $name';
  }

  @override
  String pluginsRemoveTooltip(String name) {
    return 'Gỡ $name';
  }

  @override
  String get pluginsAlertLabel => 'Có lỗi';

  @override
  String pluginsFreeLimit(String slot, int limit) {
    String _temp0 = intl.Intl.selectLogic(slot, {
      'music':
          'Bản Free cài được $limit plugin nguồn nhạc. Gỡ một plugin để cài plugin này.',
      'lyrics':
          'Bản Free cài được $limit plugin lời bài. Gỡ một plugin để cài plugin này.',
      'translation':
          'Bản Free cài được $limit plugin dịch lời. Gỡ một plugin để cài plugin này.',
      'metadata':
          'Bản Free cài được $limit plugin thông tin bài. Gỡ một plugin để cài plugin này.',
      'aiChat':
          'Bản Free cài được $limit plugin trò chuyện AI. Gỡ một plugin để cài plugin này.',
      'other':
          'Bản Free cài được $limit plugin loại này. Gỡ một plugin để cài plugin này.',
    });
    return '$_temp0';
  }

  @override
  String get pluginsKindLyrics => 'Lời bài';

  @override
  String get pluginsKindTranslate => 'Dịch';

  @override
  String get pluginsKindStreaming => 'Nguồn nhạc';

  @override
  String get pluginsKindNounLyrics => 'Plugin lời bài';

  @override
  String get pluginsKindNounTranslate => 'Plugin dịch';

  @override
  String get pluginsKindNounStreaming => 'Plugin nguồn nhạc';

  @override
  String get pluginsKindNounAiChat => 'Plugin AI';

  @override
  String get pluginsKindNounMetadata => 'Plugin metadata';

  @override
  String get pluginsKindHelpLyrics =>
      'Tìm lời cho bài đang nghe, có lời chạy theo dòng.';

  @override
  String get pluginsKindHelpTranslate => 'Dịch lời bài sang ngôn ngữ bạn chọn.';

  @override
  String get pluginsKindHelpStreaming =>
      'Tìm và phát nhạc từ một dịch vụ trực tuyến.';

  @override
  String get pluginsKindAiChat => 'Trò chuyện AI';

  @override
  String get pluginsKindHelpAiChat => 'Kết nối một dịch vụ AI để trò chuyện.';

  @override
  String get pluginsKindWeb => 'Tìm web';

  @override
  String get pluginsKindNounWeb => 'Plugin tìm web';

  @override
  String get pluginsKindHelpWeb => 'Kết nối một dịch vụ tìm web cho Trợ lý AI.';

  @override
  String get pluginsKindMetadata => 'Metadata';

  @override
  String get pluginsKindHelpMetadata =>
      'Tìm thông tin bài hát để điền vào tag.';

  @override
  String get pluginsAuthorUnknown => 'Không rõ tác giả';

  @override
  String pluginsFooterNewer(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugin cần Hilody mới hơn',
    );
    return '$_temp0';
  }

  @override
  String get pluginsSandboxNote =>
      'Plugin chạy trong hộp cát và tự chọn nơi nó kết nối. Nhạc và ảnh bìa có thể tải từ máy chủ khác.';

  @override
  String get pluginsNoMatch => 'Không có plugin khớp.';

  @override
  String get pluginsClearFilters => 'Xoá bộ lọc';

  @override
  String get pluginsLoadFailed => 'Không đọc được danh sách plugin.';

  @override
  String get pluginsNoRepoTitle => 'Chưa có repository nào';

  @override
  String get pluginsNoRepoBody =>
      'Hilody không có sẵn repository nào. Repository là một danh sách plugin (tệp plugins.json) do người viết plugin đăng.';

  @override
  String get pluginsNoRepoStep1 =>
      'Tìm địa chỉ tệp plugins.json của repository bạn tin, thường ghi trong trang giới thiệu (README) của người viết plugin. Địa chỉ bắt đầu bằng https://.';

  @override
  String get pluginsNoRepoStep2 =>
      'Bấm Thêm repository, dán địa chỉ, rồi bấm Thêm.';

  @override
  String get pluginsNoRepoStep3 =>
      'Plugin của repository hiện ở đây; bấm Cài để xem mô tả trước khi cài.';

  @override
  String get pluginsAddRepository => 'Thêm repository';

  @override
  String pluginsRepoFailedOne(String name, String reason) {
    return 'Không tải được $name: $reason';
  }

  @override
  String pluginsRepoFailedMany(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count repository không tải được',
    );
    return '$_temp0';
  }

  @override
  String pluginsRepoShowingSaved(String time) {
    return 'Đang hiện danh sách lưu lúc $time.';
  }

  @override
  String get pluginsRetry => 'Thử lại';

  @override
  String get pluginsOfflineTitle => 'Không có kết nối mạng';

  @override
  String get pluginsOfflineBody =>
      'Đang hiện danh sách lưu lần trước. Cài và cập nhật cần mạng.';

  @override
  String get pluginsLoadReasonNetwork => 'lỗi mạng';

  @override
  String get pluginsLoadReasonNotFound => 'không tìm thấy tệp';

  @override
  String get pluginsLoadReasonTooLarge => 'file quá lớn';

  @override
  String get pluginsLoadReasonInvalid => 'không phải danh sách plugin hợp lệ';

  @override
  String get pluginsLoadReasonBlocked => 'địa chỉ bị chặn';

  @override
  String get pluginsLoadReasonStorage => 'không lưu được';

  @override
  String get pluginsFilterTitle => 'Lọc';

  @override
  String get pluginsFilterGroupKind => 'Loại plugin';

  @override
  String get pluginsFilterKindAll => 'Tất cả';

  @override
  String get pluginsFilterGroupState => 'Trạng thái';

  @override
  String get pluginsFilterGroupLanguage => 'Ngôn ngữ';

  @override
  String get pluginsFilterGroupAuthor => 'Tác giả';

  @override
  String get pluginsFilterGroupRepository => 'Repository';

  @override
  String get pluginsStateInstalled => 'Đã cài';

  @override
  String get pluginsStateNotInstalled => 'Chưa cài';

  @override
  String get pluginsStateUpdatable => 'Có bản cập nhật';

  @override
  String pluginsFilterShowing(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hiện $count plugin',
    );
    return '$_temp0';
  }

  @override
  String get pluginsFilterClearAll => 'Đặt lại';

  @override
  String get pluginsFilterDone => 'Xong';

  @override
  String get pluginsReposTitle => 'Repository';

  @override
  String get pluginsReposRefreshAll => 'Làm mới tất cả';

  @override
  String pluginsRepoPluginCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugin',
    );
    return '$_temp0';
  }

  @override
  String pluginsRepoSkinCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skin',
    );
    return '$_temp0';
  }

  @override
  String pluginsRepoSkillCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skill',
    );
    return '$_temp0';
  }

  @override
  String pluginsRepoLastError(String reason) {
    return 'Lần tải gần nhất bị lỗi: $reason';
  }

  @override
  String pluginsRepoRemoveTooltip(String name) {
    return 'Gỡ repository $name';
  }

  @override
  String get pluginsReposEmpty => 'Chưa có repository nào.';

  @override
  String get pluginsReposFooter =>
      'Gỡ một repository thì plugin đã cài từ đó vẫn giữ, nhưng không nhận cập nhật nữa.';

  @override
  String get pluginsAddDialogUrlLabel => 'URL';

  @override
  String get pluginsAddDialogUrlHint => 'https://…/plugins.json';

  @override
  String get pluginsAddDialogHelper =>
      'Địa chỉ danh mục của repository. Phải là https, trừ máy trong mạng nhà (localhost, 192.168.x…).';

  @override
  String get pluginsAddDialogConfirm => 'Thêm';

  @override
  String get pluginsAddDialogLoading => 'Đang tải…';

  @override
  String get pluginsCancel => 'Huỷ';

  @override
  String pluginsAddedRepo(String counts, String name) {
    return 'Đã thêm $name · $counts';
  }

  @override
  String get pluginsAddErrNeedsHttps => 'Địa chỉ công khai cần https';

  @override
  String get pluginsAddErrInvalidUrl => 'URL không hợp lệ';

  @override
  String get pluginsAddErrDuplicate => 'Repository này đã được thêm';

  @override
  String get pluginsAddErrNetwork => 'Không tải được danh sách: lỗi mạng';

  @override
  String get pluginsAddErrNotFound =>
      'Không thấy danh sách plugin ở địa chỉ này';

  @override
  String get pluginsAddErrBadFormat =>
      'File không phải danh sách plugin hợp lệ';

  @override
  String get pluginsAddErrBlocked => 'Địa chỉ này bị chặn';

  @override
  String pluginsAddErrBlockedReason(String reason) {
    return 'Địa chỉ này bị chặn: $reason';
  }

  @override
  String get pluginsAddErrStorage => 'Không lưu được repository';

  @override
  String get pluginsAddressUserInfo =>
      'địa chỉ không được chứa tên người dùng hay mật khẩu';

  @override
  String get pluginsAddressLocalFromPublic =>
      'repository công khai không được trỏ tới địa chỉ cục bộ';

  @override
  String get pluginsAddressRefused => 'địa chỉ này không được phép truy cập';

  @override
  String get pluginsAddressMixed =>
      'tên miền trỏ tới cả địa chỉ cục bộ và công khai';

  @override
  String get pluginsAddressLocalNamePublic =>
      'tên trông như cục bộ lại trỏ tới địa chỉ công khai';

  @override
  String pluginsRemoveRepoTitle(String name) {
    return 'Gỡ $name?';
  }

  @override
  String get pluginsRemoveRepoBody =>
      'Những gì đã cài từ repository này vẫn được giữ, nhưng sẽ không còn nhận cập nhật.';

  @override
  String get pluginsRemoveRepoConfirm => 'Gỡ';

  @override
  String pluginsRemoveRepoFailed(String name) {
    return 'Không gỡ được $name';
  }

  @override
  String get pluginsRootAlertLabel => 'Có plugin lỗi';

  @override
  String get pluginsPkgClose => 'Đóng';

  @override
  String get pluginsPkgCheckingTitle => 'Đang kiểm gói…';

  @override
  String get pluginsPkgChecking => 'Kiểm tên tệp và script';

  @override
  String pluginsPkgInstallTitle(String name) {
    return 'Cài $name?';
  }

  @override
  String pluginsPkgUpdateTitle(String name) {
    return 'Cập nhật $name';
  }

  @override
  String pluginsPkgInstallSubtitle(String kind, int version, String author) {
    return '$kind · bản $version · $author';
  }

  @override
  String pluginsPkgUpdateSubtitle(String kind, String author) {
    return '$kind · $author';
  }

  @override
  String pluginsPkgAuthorDeclared(String author) {
    return '$author (tự khai báo)';
  }

  @override
  String pluginsPkgFromRepo(String name) {
    return 'Từ repository $name';
  }

  @override
  String pluginsPkgFromFile(String name, String size) {
    return 'Từ tệp $name · $size';
  }

  @override
  String get pluginsPkgFromLink => 'Từ đường dẫn';

  @override
  String get pluginsPkgConsentInstall =>
      'Plugin tự chọn nơi gửi dữ liệu. Chỉ cài plugin bạn tin.';

  @override
  String get pluginsPkgMetadataSends =>
      'Khi bạn bấm tìm thông tin cho một bài, tên bài và nghệ sĩ được gửi tới dịch vụ của plugin. Tệp nhạc và danh sách nhạc ở lại trong máy.';

  @override
  String get pluginsPkgViewOnlySends =>
      'Tên bài và nghệ sĩ được gửi tới các nguồn phát đã cài khi bạn phát.';

  @override
  String get pluginsPkgFacts => 'Dữ kiện tĩnh';

  @override
  String get pluginsPkgFactsUpdate => 'Dữ kiện tĩnh · so với bản đang cài';

  @override
  String get pluginsFactsHint =>
      'Hilody tự đọc từ gói, AI không sửa được. Plugin vẫn có thể ghép địa chỉ khác lúc chạy.';

  @override
  String get pluginsFactsHosts => 'Địa chỉ thấy trong mã';

  @override
  String pluginsFactsForeignHost(String host) {
    return '$host (có chữ ngoài a–z)';
  }

  @override
  String get pluginsFactsApis => 'API của Hilody dùng tới';

  @override
  String get pluginsFactsWebSession => 'phiên đăng nhập web';

  @override
  String get pluginsFactsEval => 'eval / new Function / import động';

  @override
  String get pluginsFactsEvalBlocked => 'Bị chặn khi chạy';

  @override
  String get pluginsFactsSize => 'Kích thước';

  @override
  String pluginsFactsSizeLine(int count, String size) {
    return '$count tệp · $size';
  }

  @override
  String get pluginsFactsPlain => 'không minify, không rối';

  @override
  String get pluginsFactsScrambled => 'mã minify hoặc rối';

  @override
  String get pluginsFactsHardToRead => 'Khó đọc';

  @override
  String get pluginsFactsAi => 'Câu nhắm vào AI trong comment';

  @override
  String get pluginsFactsFiles => 'Tệp đổi so với bản đang cài';

  @override
  String pluginsFactsFileAdded(String file) {
    return '$file (mới)';
  }

  @override
  String pluginsFactsFileRemoved(String file) {
    return '$file (đã bỏ)';
  }

  @override
  String get pluginsFactsNewHosts => 'Địa chỉ mới';

  @override
  String get pluginsFactsNewApis => 'Quyền mới';

  @override
  String pluginsFactsMore(int count) {
    return 'Xem thêm $count';
  }

  @override
  String get pluginsFactsLess => 'Thu gọn';

  @override
  String pluginsFactsRest(int count) {
    return 'và $count mục nữa';
  }

  @override
  String pluginsFactsHashHeld(String hash) {
    return 'Nội dung được kiểm tra là gói sắp cài (sha256 $hash), không phải repo.';
  }

  @override
  String pluginsFactsHashInstalled(String hash) {
    return 'Nội dung được kiểm tra là gói đang cài (sha256 $hash), không phải repo.';
  }

  @override
  String get pluginsFactsReading => 'Đang đọc gói…';

  @override
  String get pluginsFactsUnreadable => 'Không đọc được gói';

  @override
  String get pluginsFactsNoCompare =>
      'Không đọc được bản đang cài nên không so được.';

  @override
  String pluginsFactsNoFlags(String files) {
    return '$files · không có cờ';
  }

  @override
  String pluginsFactsFlags(int count, String list) {
    return '$count cờ: $list';
  }

  @override
  String get pluginsFactsFlagAi => 'câu nhắm vào AI';

  @override
  String get pluginsFactsFlagHard => 'mã khó đọc';

  @override
  String pluginsFactsInstalled(String name, int version) {
    return '$name · bản $version · gói đang cài';
  }

  @override
  String get pluginsPkgAskAi => 'Hỏi AI về plugin này';

  @override
  String get pluginsPkgAskAiUpdate => 'Hỏi AI xem bản mới đổi gì';

  @override
  String get pluginsPkgLater => 'Để sau';

  @override
  String get pluginsPkgInstall => 'Cài';

  @override
  String get pluginsPkgUpdate => 'Cập nhật';

  @override
  String get pluginsPkgInstalling => 'Đang cài…';

  @override
  String get pluginsPkgUpdating => 'Đang cập nhật…';

  @override
  String pluginsPkgInstalled(String name) {
    return 'Đã cài $name';
  }

  @override
  String pluginsPkgUpdated(String name, int version) {
    return 'Đã cập nhật $name lên bản $version';
  }

  @override
  String pluginsPkgErrDownload(String reason) {
    return 'Không tải được gói plugin: $reason';
  }

  @override
  String pluginsPkgErrFile(String reason) {
    return 'Không đọc được tệp: $reason';
  }

  @override
  String get pluginsPkgNothingNetwork =>
      'Kiểm tra kết nối rồi thử lại. Chưa có gì được cài.';

  @override
  String get pluginsPkgNothing => 'Chưa có gì được cài.';

  @override
  String get pluginsPkgReasonNetwork => 'lỗi mạng';

  @override
  String get pluginsPkgReasonTimeout => 'hết thời gian chờ';

  @override
  String pluginsPkgReasonStatus(int status) {
    return 'máy chủ trả lời $status';
  }

  @override
  String get pluginsPkgReasonTooLarge => 'gói quá lớn';

  @override
  String get pluginsPkgReasonBlocked => 'địa chỉ bị chặn';

  @override
  String get pluginsPkgReasonInvalidUrl => 'URL không hợp lệ';

  @override
  String get pluginsPkgReasonCancelled => 'đã huỷ';

  @override
  String get pluginsPkgReasonNotZip => 'không phải tệp .zip';

  @override
  String get pluginsPkgReasonFileLarge => 'tệp quá lớn';

  @override
  String get pluginsPkgReasonUnreadable => 'không đọc được';

  @override
  String get pluginsPkgReasonFileSlow => 'nơi lưu tệp không trả lời kịp';

  @override
  String get pluginsPkgErrGone =>
      'Plugin này không còn trong danh sách của repository.';

  @override
  String get pluginsPkgErrUnexpected =>
      'Có lỗi khi kiểm gói. Chưa có gì được cài.';

  @override
  String get pluginsPkgErrWrite =>
      'Không ghi được plugin vào máy. Chưa có gì thay đổi.';

  @override
  String get pluginsPkgNoticeStale =>
      'Plugin đã thay đổi trong lúc bạn xem. Hilody đã kiểm lại gói: hãy xem lại trước khi cài.';

  @override
  String get pluginsPkgNoticeExpired =>
      'Gói chờ quá lâu nên Hilody đã kiểm lại.';

  @override
  String get pluginsPkgProTitle => 'Cần Hilody Pro';

  @override
  String get pluginsPkgFilePickerFailed => 'Không mở được hộp chọn tệp.';

  @override
  String get pluginsProblemTitle => 'Không cài được';

  @override
  String pluginsProblemFileBody(String name) {
    return 'Tệp $name không phải plugin hợp lệ.';
  }

  @override
  String pluginsProblemPluginBody(String name) {
    return 'Không cài được $name.';
  }

  @override
  String get pluginsProblemReasons => 'Lý do';

  @override
  String get pluginsProblemNewerTitle => 'Cần Hilody mới hơn';

  @override
  String pluginsProblemNewerBody(String name) {
    return '$name dùng API plugin mới hơn bản Hilody này hỗ trợ. Hãy cập nhật Hilody rồi cài lại.';
  }

  @override
  String pluginsProblemNewerBodyVersion(String name, String version, int max) {
    return '$name dùng API plugin mới hơn bản Hilody này hỗ trợ (apiVersion $version, bản này hỗ trợ tới $max). Hãy cập nhật Hilody rồi cài lại.';
  }

  @override
  String get pluginsReasonTooLarge => 'Gói, hoặc một mục trong gói, quá lớn';

  @override
  String get pluginsReasonNotZip => 'File không phải gói zip đọc được';

  @override
  String pluginsReasonUnsafeEntry(String detail) {
    return 'Gói có tên mục không an toàn ($detail)';
  }

  @override
  String get pluginsReasonTooManyEntries => 'Gói có quá nhiều file';

  @override
  String get pluginsReasonMissingManifest => 'Không thấy plugin.json ở đầu gói';

  @override
  String pluginsReasonInvalidManifest(String detail) {
    return 'Mục “$detail” trong plugin.json không hợp lệ';
  }

  @override
  String get pluginsReasonInvalidManifestPlain => 'plugin.json không hợp lệ';

  @override
  String pluginsReasonUnknownFormat(String detail) {
    return '$detail: kiểu ô này không được hỗ trợ';
  }

  @override
  String get pluginsReasonNeedsNewerApp =>
      'Cần Hilody mới hơn: plugin dùng API plugin mới hơn bản này hỗ trợ';

  @override
  String pluginsReasonMissingScript(String detail) {
    return 'Không thấy src/$detail trong gói';
  }

  @override
  String pluginsReasonScriptNotUtf8(String detail) {
    return 'Script $detail không phải UTF-8';
  }

  @override
  String pluginsReasonScriptError(String detail) {
    return 'Script $detail bị lỗi';
  }

  @override
  String pluginsReasonScriptErrorLine(String detail, int line) {
    return 'Script $detail bị lỗi ở dòng $line';
  }

  @override
  String get pluginsReasonCheckUnavailable =>
      'Hilody chưa kiểm tra được script lúc này (thành phần chạy plugin không tải được) nên chưa biết gói có hợp lệ không';

  @override
  String get pluginsReasonSameVersion =>
      'Gói này cùng phiên bản với bản đã cài.';

  @override
  String get pluginsReasonOlderVersion =>
      'Gói này cũ hơn bản đã cài nên không được dùng.';

  @override
  String get pluginsReasonKindChange =>
      'Gói này thuộc loại plugin khác với bản đã cài, hoặc không còn phát nhạc như bản đó, nên không được dùng. Hãy gỡ plugin rồi cài bản mới.';

  @override
  String pluginsReasonOtherOrigin(String source) {
    return 'Plugin này đã được cài từ $source. Gói từ nơi khác không thay được nó: hãy gỡ plugin đã cài rồi cài lại.';
  }

  @override
  String pluginsOriginRepo(String url) {
    return 'repository $url';
  }

  @override
  String pluginsOriginFile(String name) {
    return 'tệp $name';
  }

  @override
  String get pluginsOriginLink => 'một đường dẫn';

  @override
  String get pluginsOriginOther => 'một nguồn khác';

  @override
  String get pluginsMismatchTitle => 'Gói không khớp danh sách';

  @override
  String pluginsMismatchBody(String name, String repo) {
    return '$name · Repository: $repo';
  }

  @override
  String get pluginsMismatchDiffs => 'Điểm khác biệt';

  @override
  String get pluginsMismatchKind => 'Loại plugin của gói khác với danh sách';

  @override
  String get pluginsMismatchVersion => 'Phiên bản của gói khác với danh sách';

  @override
  String get pluginsMismatchSha => 'Mã sha256 của gói khác với danh sách';

  @override
  String get pluginsMismatchSize => 'Kích thước của gói khác với danh sách';

  @override
  String get pluginsMismatchHint =>
      'Thường do repository vừa được cập nhật và cache chưa kịp đổi. Hãy làm mới danh sách rồi thử lại sau vài phút. Nếu vẫn khác, hãy báo cho chủ repository.';

  @override
  String get pluginsMismatchRetry => 'Làm mới rồi thử lại';

  @override
  String get pluginsLinkTitle => 'Cài từ đường dẫn';

  @override
  String get pluginsLinkLabel => 'Đường dẫn tới gói .zip';

  @override
  String get pluginsLinkHint => 'https://…/plugin.zip';

  @override
  String get pluginsLinkHelper =>
      'Hilody tải gói, kiểm rồi hiện màn cài; chưa cài gì cho tới khi bạn bấm Cài.';

  @override
  String get pluginsLinkHelperCatalog =>
      'Đây là danh sách plugin (plugins.json), không phải gói. Thêm nó làm repository?';

  @override
  String get pluginsLinkErrInvalid => 'URL không hợp lệ';

  @override
  String get pluginsLinkContinue => 'Tiếp tục';

  @override
  String get pluginsLinkAddRepo => 'Thêm repository';

  @override
  String pluginsUpdateAllRunning(int done, int total) {
    return 'Đang cập nhật $done / $total…';
  }

  @override
  String pluginsUpdateFailedLine(String reason) {
    return 'Không cập nhật được: $reason';
  }

  @override
  String get pluginsUpdateReasonProblems => 'gói mới không hợp lệ';

  @override
  String get pluginsUpdateReasonKind =>
      'bản mới khác loại hoặc không còn phát nhạc, hãy gỡ rồi cài lại';

  @override
  String get pluginsUpdateReasonGone => 'plugin hoặc repository không còn';

  @override
  String get pluginsUpdateReasonNoNewer => 'chưa có bản mới hơn';

  @override
  String get pluginsUpdateReasonStorage => 'không ghi được vào máy';

  @override
  String get pluginsUpdateReasonPro => 'cần Hilody Pro';

  @override
  String get pluginsUpdateReasonOther => 'có lỗi xảy ra';

  @override
  String pluginsUpdateAllUpdated(int count) {
    return 'Đã cập nhật $count plugin';
  }

  @override
  String pluginsUpdateAllFailed(int count) {
    return '$count bản không cập nhật được';
  }

  @override
  String pluginsRemoveTitle(String name) {
    return 'Gỡ “$name”?';
  }

  @override
  String pluginsRemoveBy(String author, int version) {
    return '$author · bản $version';
  }

  @override
  String get pluginsRemoveWillDelete => 'Sẽ bị xoá';

  @override
  String get pluginsRemoveCode => 'Code của plugin';

  @override
  String get pluginsRemoveSettings => 'Cài đặt của plugin';

  @override
  String get pluginsRemoveConfirm => 'Gỡ';

  @override
  String pluginsRemoved(String name) {
    return 'Đã gỡ “$name”';
  }

  @override
  String pluginsRemoveFailed(String name) {
    return 'Không gỡ được $name';
  }

  @override
  String get pluginsPkgLoadingTitle => 'Cài plugin';

  @override
  String pluginsUpdatedNoVersion(String name) {
    return 'Đã cập nhật $name';
  }

  @override
  String get pluginsPageTitle => 'Chi tiết plugin';

  @override
  String get pluginsPageLoadFailed => 'Không đọc được danh sách plugin';

  @override
  String get pluginsPageGone => 'Plugin này không còn được cài.';

  @override
  String get pluginsPageToStore => 'Về Kho plugin';

  @override
  String pluginsPageByline(String author, int version) {
    return '$author · bản $version';
  }

  @override
  String pluginsPageUpdateTitle(int version) {
    return 'Có bản mới bản $version';
  }

  @override
  String get pluginsPageUpdateBusy => 'Đang xử lý';

  @override
  String get pluginsPageRefreshList => 'Làm mới danh sách';

  @override
  String pluginsPageNeedsConfigTitle(String name) {
    return '$name cần được cấu hình';
  }

  @override
  String pluginsPageNeedsConfigBody(String fields) {
    return 'Plugin chưa chạy được tới khi có: $fields.';
  }

  @override
  String get pluginsPageOpenConfig => 'Mở cấu hình';

  @override
  String get pluginsPageBrokenTitle => 'Không đọc được gói của plugin';

  @override
  String get pluginsPageBrokenBody =>
      'Thư mục của plugin bị thiếu hoặc hỏng nên plugin không chạy. Cài lại giữ nguyên cài đặt và dữ liệu.';

  @override
  String get pluginsPageBrokenBodyFile =>
      'Thư mục của plugin bị thiếu hoặc hỏng nên plugin không chạy. Plugin này cài từ file: hãy gỡ rồi cài file mới.';

  @override
  String get pluginsPageReinstall => 'Cài lại';

  @override
  String pluginsPageReinstalled(String name) {
    return 'Đã cài lại $name';
  }

  @override
  String pluginsPageReinstallFailed(String reason) {
    return 'Không cài lại được: $reason';
  }

  @override
  String get pluginsPageDetails => 'Chi tiết';

  @override
  String get pluginsPageDescription => 'Mô tả';

  @override
  String get pluginsRemoveKeepTranslations =>
      'Bản dịch đã lưu, cho đến khi bạn chọn Xoá các bản dịch đã lưu';

  @override
  String get pluginsRemoveKeepSongInfo => 'Thông tin đã điền và lưu vào bài';

  @override
  String get pluginsPageConnection => 'Kết nối';

  @override
  String get pluginsPageAbilities => 'Plugin này làm được';

  @override
  String get pluginsAbilityViewOnly => 'Chỉ xem';

  @override
  String get pluginsAbilitySearchMusic => 'Tìm nhạc';

  @override
  String get pluginsAbilityDiscover => 'Trang khám phá';

  @override
  String get pluginsAbilityRadio => 'Radio';

  @override
  String get pluginsAbilitySourceLyrics => 'Lời của bài từ nguồn này';

  @override
  String get pluginsAbilityFindLyrics => 'Tìm lời';

  @override
  String get pluginsAbilitySynced => 'Theo câu';

  @override
  String get pluginsAbilityWordTimed => 'Theo chữ (karaoke)';

  @override
  String get pluginsAbilityTranslate => 'Dịch lời';

  @override
  String get pluginsAbilityTranslateAi => 'Dịch lời bằng AI';

  @override
  String get pluginsAbilityRomanizeAi => 'Phiên âm lời bằng AI';

  @override
  String get pluginsAbilityMetadata => 'Tìm thông tin bài hát để điền vào tag';

  @override
  String get pluginsAbilityAiChat => 'Kết nối một dịch vụ AI để trò chuyện';

  @override
  String get pluginsAbilityWeb => 'Tìm trên web cho Trợ lý AI';

  @override
  String get pluginsPageData => 'Dữ liệu';

  @override
  String get pluginsPageOwnStorage => 'Bộ nhớ riêng của plugin';

  @override
  String get pluginsPageSavedLyrics => 'Lời đã lưu từ nguồn này';

  @override
  String get pluginsPageTrackCache => 'Cache bài và ảnh bìa';

  @override
  String get pluginsPageLog => 'Nhật ký';

  @override
  String get pluginsPageOpen => 'Mở';

  @override
  String get pluginsPageBadgeAi => 'AI';

  @override
  String get pluginsRepoAddressCopied => 'Đã chép địa chỉ repository';

  @override
  String get pluginsRepoCopyAddress => 'Chép địa chỉ';

  @override
  String get pluginsCfgReadFailed => 'Không đọc được cài đặt của plugin';

  @override
  String get pluginsCfgRequired => 'Cài đặt này là bắt buộc';

  @override
  String get pluginsCfgNotNumber => 'Nhập một số';

  @override
  String get pluginsCfgNotInteger => 'Nhập một số nguyên';

  @override
  String pluginsCfgMin(String min) {
    return 'Phải từ $min trở lên';
  }

  @override
  String pluginsCfgMax(String max) {
    return 'Phải từ $max trở xuống';
  }

  @override
  String pluginsCfgMinLength(String n) {
    return 'Nhập ít nhất $n ký tự';
  }

  @override
  String pluginsCfgMaxLength(String n) {
    return 'Nhập tối đa $n ký tự';
  }

  @override
  String get pluginsCfgBadUrl =>
      'Nhập địa chỉ https, hoặc http của máy trong mạng nhà';

  @override
  String pluginsCfgTooFew(String n) {
    return 'Chọn hoặc thêm ít nhất $n mục';
  }

  @override
  String pluginsCfgTooMany(String n) {
    return 'Chỉ được tối đa $n mục';
  }

  @override
  String get pluginsCfgBadItem => 'Một trong các mục không hợp lệ';

  @override
  String get pluginsCfgBadName =>
      'Nhập tên dài 1 đến 100 ký tự, không có khoảng trắng ở hai đầu';

  @override
  String get pluginsCfgDuplicateName => 'Một dòng khác đã dùng tên này';

  @override
  String get pluginsCfgRefusedValue => 'Cài đặt này không nhận giá trị đó.';

  @override
  String get pluginsCfgRefusedTooLarge =>
      'Cài đặt của plugin quá lớn, không lưu được.';

  @override
  String get pluginsCfgRefusedGone =>
      'Cài đặt này không còn nữa. Plugin có thể đã bị gỡ hoặc đổi.';

  @override
  String get pluginsCfgRefusedOther => 'Không lưu được cài đặt (thử lại sau)';

  @override
  String get pluginsCfgNotChosen => 'Chưa chọn';

  @override
  String get pluginsCfgNoModel => 'Chưa có model';

  @override
  String get pluginsCfgOwnTag => 'Tự thêm';

  @override
  String get pluginsCfgRemoveModel => 'Xoá model này';

  @override
  String get pluginsCfgAddModel => 'Thêm model…';

  @override
  String get pluginsCfgAddModelTitle => 'Thêm model';

  @override
  String get pluginsCfgModelNameHint => 'Tên model, đúng như máy chủ yêu cầu';

  @override
  String get pluginsCfgModelNoteHint =>
      'Ghi chú (tuỳ chọn), ví dụ: Ollama máy nhà';

  @override
  String get pluginsCfgAddAndChoose => 'Thêm và chọn';

  @override
  String pluginsCfgMaxChosen(String n) {
    return 'Tối đa $n';
  }

  @override
  String get pluginsCfgAddRow => 'Thêm';

  @override
  String get pluginsCfgRemoveRow => 'Xoá';

  @override
  String get pluginsCfgNameLabel => 'Tên';

  @override
  String get pluginsCfgValueLabel => 'Giá trị';

  @override
  String pluginsCfgStepDown(String step) {
    return 'Giảm $step';
  }

  @override
  String pluginsCfgStepUp(String step) {
    return 'Tăng $step';
  }

  @override
  String pluginsDataStorageValue(int used, int quota) {
    return '$used KB / $quota KB';
  }

  @override
  String get pluginsDataClear => 'Xoá';

  @override
  String get pluginsDataClearStorageTooltip => 'Xoá bộ nhớ riêng của plugin';

  @override
  String get pluginsDataClearLyricsTooltip => 'Xoá lời đã lưu từ nguồn này';

  @override
  String get pluginsDataClearStorageTitle => 'Xoá bộ nhớ riêng của plugin?';

  @override
  String get pluginsDataClearStorageBody =>
      'Plugin có thể phải đăng nhập hoặc thiết lập lại.';

  @override
  String get pluginsDataStorageCleared => 'Đã xoá bộ nhớ riêng';

  @override
  String pluginsDataSavedLyricsValue(int count, String size) {
    return '$count bài · $size';
  }

  @override
  String get pluginsDataSavedLyricsNone => 'Chưa có';

  @override
  String get pluginsDataClearLyricsTitle => 'Xoá lời đã lưu từ nguồn này?';

  @override
  String get pluginsDataClearLyricsBody =>
      'Lời đã lưu từ nguồn này sẽ bị xoá. Lời đã ghim và file .lrc vẫn giữ.';

  @override
  String get pluginsDataLyricsCleared => 'Đã xoá lời đã lưu';

  @override
  String get pluginsDataClearFailed => 'Không xoá được dữ liệu';

  @override
  String pluginsDataLogSummary(int errors, int total) {
    return '$errors lỗi hôm nay · $total mục';
  }

  @override
  String get pluginsDataLogNoErrors => 'Không có lỗi';

  @override
  String pluginsPausedTitle(int minutes) {
    return 'Tạm dừng $minutes phút: máy chủ báo quá nhiều yêu cầu (429)';
  }

  @override
  String pluginsPausedBody(String time) {
    return 'Hilody hỏi lại nguồn này sau $time. Các nguồn khác vẫn tìm bình thường.';
  }

  @override
  String get pluginsLogsTitle => 'Nhật ký';

  @override
  String get pluginsLogsFilterLabel => 'Lọc nhật ký';

  @override
  String get pluginsLogsAll => 'Tất cả';

  @override
  String get pluginsLogsErrors => 'Lỗi';

  @override
  String get pluginsLogsCaption =>
      'Mỗi lần plugin chạy lỗi hoặc ghi ra console. Hilody che giá trị cài đặt, bộ nhớ riêng và token mà nó biết. Plugin vẫn có thể tự ghi thông tin khác: xem lại trước khi chia sẻ.';

  @override
  String pluginsLogsFooter(String path) {
    return 'Giữ 7 ngày gần nhất (tối đa 1 MB mỗi plugin). Tệp: $path';
  }

  @override
  String get pluginsLogsEmpty => 'Chưa có mục nào';

  @override
  String get pluginsLogsLoadFailed => 'Không đọc được nhật ký';

  @override
  String get pluginsLogsOpenFolder => 'Mở thư mục log';

  @override
  String get pluginsLogsOpenFailed => 'Không mở được thư mục log';

  @override
  String pluginsLogsShareSoon(String soon) {
    return 'Chia sẻ · $soon';
  }

  @override
  String get pluginsLogsClear => 'Xoá nhật ký';

  @override
  String get pluginsLogsClearTitle => 'Xoá nhật ký của plugin?';

  @override
  String pluginsLogsClearBody(String name) {
    return 'Các mục nhật ký của $name bị xoá. Không ảnh hưởng tới plugin.';
  }

  @override
  String get pluginsLogsCleared => 'Đã xoá nhật ký';

  @override
  String pluginsLogsJobTarget(String job, String target) {
    return '$job · $target';
  }

  @override
  String get pluginsLogsResultOk => 'Chỉ ghi ra console';

  @override
  String pluginsLogsResultError(String reason) {
    return 'Lỗi: $reason';
  }

  @override
  String pluginsLogsResultErrorWith(String reason, String message) {
    return 'Lỗi: $reason · $message';
  }

  @override
  String get pluginsLogsKindRateLimited => 'quá nhiều yêu cầu (429)';

  @override
  String get pluginsLogsKindInvalidResponse => 'dữ liệu trả về không hợp lệ';

  @override
  String get pluginsLogsKindServer => 'máy chủ lỗi';

  @override
  String get pluginsLogsKindAuth => 'cần đăng nhập hoặc key sai';

  @override
  String get pluginsLogsKindQuota => 'hết hạn mức';

  @override
  String get pluginsLogsKindTimeout => 'hết thời gian chờ';

  @override
  String get pluginsLogsKindMemory => 'hết bộ nhớ';

  @override
  String get pluginsLogsKindStack => 'mã lặp quá sâu';

  @override
  String get pluginsLogsKindOutputTooLarge => 'kết quả quá lớn';

  @override
  String get pluginsLogsKindInternal => 'lỗi nội bộ';

  @override
  String get pluginsLogsKindNetwork => 'lỗi mạng';

  @override
  String get pluginsLogsKindTls => 'lỗi kết nối bảo mật';

  @override
  String get pluginsLogsKindUnavailable => 'không còn trên nguồn';

  @override
  String get pluginsLogsKindUnsupported => 'không hỗ trợ';

  @override
  String pluginsLogsKindOther(String kind) {
    return '$kind';
  }

  @override
  String pluginsRemoveStorage(int size) {
    return 'Bộ nhớ riêng ($size KB)';
  }

  @override
  String get pluginsRemoveLog => 'Nhật ký của plugin';

  @override
  String pluginsRemoveKeepLyrics(int count) {
    return 'Lời đã lưu của $count bài và lời đã ghim từ nguồn này';
  }

  @override
  String get pluginsRemoveKeepPinned => 'Lời đã ghim từ nguồn này (nếu có)';

  @override
  String get pluginsRemoveKeepLrc => 'File .lrc đã ghi cạnh bài';

  @override
  String get pluginsRemoveKeepSongsAgain =>
      'Bài của nguồn này trong playlist, Yêu thích và lịch sử (không phát được tới khi cài lại)';

  @override
  String get pluginsRemoveKeepSongs =>
      'Bài của nguồn này trong playlist, Yêu thích và lịch sử (không phát được nữa, kể cả khi cài lại từ file)';

  @override
  String get pluginsRemoveKeepCovers => 'Ảnh bìa đã tải của các bài đó';

  @override
  String get pluginsRemoveKeep => 'Vẫn giữ';

  @override
  String get pluginsPageConnectionRow => 'Yêu cầu cùng lúc, giãn cách';

  @override
  String pluginsReasonSeekbarCode(String detail) {
    return '$detail: skin không được có mã';
  }

  @override
  String pluginsReasonAssetMissing(String detail) {
    return '$detail: gói không có tệp này';
  }

  @override
  String pluginsReasonAssetFormat(String detail) {
    return '$detail: không phải ảnh PNG hoặc WebP hợp lệ';
  }

  @override
  String pluginsReasonAssetAnimated(String detail) {
    return '$detail: không dùng ảnh động, hãy dùng ảnh tĩnh';
  }

  @override
  String pluginsReasonAssetExtension(String detail) {
    return '$detail: đuôi tệp không khớp với loại ảnh';
  }

  @override
  String pluginsReasonAssetSize(String detail, int max) {
    return '$detail: ảnh quá lớn, mỗi cạnh tối đa $max px';
  }

  @override
  String pluginsReasonAssetSizeOver(
    String detail,
    int width,
    int height,
    int max,
  ) {
    return '$detail: ảnh $width × $height px, mỗi cạnh tối đa $max px';
  }

  @override
  String pluginsReasonAssetSizeZero(String detail) {
    return '$detail: ảnh có cạnh 0 px';
  }

  @override
  String get pluginsReasonAssetPair => 'Hai ảnh của cảnh phải cùng cỡ.';

  @override
  String pluginsReasonAssetFrames(String detail) {
    return '$detail: chiều rộng ảnh không chia đều cho số khung hình';
  }

  @override
  String pluginsReasonThumbTooLarge(int max, String width, String height) {
    return 'Con trỏ thanh tua tối đa $max × $max (gói khai $width × $height)';
  }

  @override
  String pluginsReasonAssetOther(String detail) {
    return '$detail: không dùng được ảnh này';
  }

  @override
  String pluginsReasonAssetLottie(String detail, String reason) {
    String _temp0 = intl.Intl.selectLogic(reason, {
      'format': 'không phải JSON Lottie hợp lệ hoặc lớn hơn 256 KB',
      'depth': 'lồng nhau quá 32 cấp',
      'nodes': 'có hơn 20.000 giá trị',
      'frameRate': 'cần tốc độ khung hình từ 1 đến 60',
      'duration': 'phải dài từ 1 đến 300 khung hình',
      'canvas': 'cần rộng và cao từ 1 đến 1024',
      'threeD': 'dùng lớp 3D, chưa được hỗ trợ',
      'assets': 'dùng ảnh, precomp, phông hoặc chữ, chưa được hỗ trợ',
      'layers': 'phải có từ 1 đến 20 lớp',
      'layerType': 'dùng loại lớp chưa được hỗ trợ (chỉ lớp hình và lớp rỗng)',
      'matte': 'dùng matte, chưa được hỗ trợ',
      'effects': 'dùng hiệu ứng lớp, chưa được hỗ trợ',
      'expression': 'dùng biểu thức, chưa được hỗ trợ',
      'shape': 'dùng loại hình chưa được hỗ trợ (kể cả repeater và merge)',
      'starPoints': 'có ngôi sao hơn 64 cánh',
      'layerIndex': 'cần chỉ số lớp là số nguyên và không trùng',
      'parent': 'có lớp trỏ tới lớp cha không tồn tại',
      'parentCycle': 'có các lớp là cha của nhau thành vòng',
      'recolor': 'khai hơn 8 nhóm recolor, hoặc nhóm không có trong tệp',
      'paused': 'có khung tạm dừng nằm ngoài hoạt ảnh',
      'slots': 'dùng slot, chưa được hỗ trợ',
      'dash': 'dùng nét đứt, chưa được hỗ trợ',
      'gradient': 'có gradient hơn 16 điểm màu',
      'key': 'có thiết lập mà app không biết',
      'number': 'có số quá lớn',
      'easing': 'có đường cong chuyển động quá cực đoan, hoặc hơn 64 đường cong khác nhau',
      'decode': 'không đọc được thành hoạt ảnh Lottie',
      'other': 'vượt giới hạn',
    });
    return '$detail: tệp Lottie $_temp0';
  }

  @override
  String get pluginsRemoveSeekBars => 'Thanh tua về Vạch.';

  @override
  String get pluginsRemoveSeekStar => '★ về Thanh phẳng.';

  @override
  String pluginsDataSavedLyricsMisses(int count) {
    return 'Chưa có · $count bài không có lời';
  }

  @override
  String get pluginsSuggestTitle => 'Gợi ý';

  @override
  String get pluginsSuggestCaption =>
      'Hilody chỉ giới thiệu, không tự thêm repository nào.';

  @override
  String get pluginsSuggestByHilody => 'Của Hilody';

  @override
  String get pluginsSuggestThirdParty => 'Bên thứ ba';

  @override
  String get pluginsSuggestPlugins => 'plugin';

  @override
  String get pluginsSuggestSkins => 'skin';

  @override
  String get pluginsSuggestSkills => 'skill';

  @override
  String pluginsSuggestAdd(String name) {
    return 'Thêm repository $name';
  }

  @override
  String get pluginsNoRepoWithPlugins => 'Chưa có repository nào có plugin';

  @override
  String get pluginsWebClose => 'Đóng';

  @override
  String get pluginsWebReload => 'Tải lại';

  @override
  String get pluginsWebStop => 'Dừng tải';

  @override
  String get pluginsWebAddress => 'Địa chỉ trang';

  @override
  String pluginsWebAddressTap(String url) {
    return 'Địa chỉ trang: $url, chạm để sửa';
  }

  @override
  String get pluginsWebLoading => 'Đang tải trang';

  @override
  String get pluginsWebBadAddress => 'Địa chỉ không hợp lệ';

  @override
  String get pluginsWebHttpsOnly => 'Hilody chỉ mở trang https';

  @override
  String get pluginsWebBack => 'Quay lại';

  @override
  String get pluginsWebFailedTitle => 'Không mở được trang';

  @override
  String pluginsWebFailedBody(String host) {
    return '$host không trả lời. Thử lại sau, hoặc mở bằng trình duyệt.';
  }

  @override
  String get pluginsWebOfflineTitle => 'Không có mạng.';

  @override
  String get pluginsWebOfflineBody =>
      'Trang web cần mạng. Nhạc trong máy vẫn nghe được ở Thư viện.';

  @override
  String get pluginsWebUnsafeTitle => 'Kết nối không an toàn';

  @override
  String pluginsWebUnsafeBody(String host) {
    return 'Chứng chỉ của $host không hợp lệ, nên Hilody không mở trang này.';
  }

  @override
  String get pluginsWebUnavailableBody =>
      'Máy không có Android System WebView, hoặc đã bị tắt.';

  @override
  String get pluginsWebOpenBrowser => 'Mở trong trình duyệt';

  @override
  String get pluginsWebOpenBrowserFailed => 'Không mở được trình duyệt';

  @override
  String get pluginsWebPageGone => 'Trang web gặp lỗi nên đã đóng';

  @override
  String get pluginsWebDialogBlock => 'Chặn hộp thoại';

  @override
  String get pluginsWebDialogClose => 'Đóng';

  @override
  String get pluginsWebDialogAccept => 'Đồng ý';

  @override
  String get pluginsWebDownloadTitle => 'Mở trong trình duyệt?';

  @override
  String pluginsWebDownloadBody(String host) {
    return 'Hilody không tải tệp trong app. Mở link tải của $host bằng trình duyệt.';
  }

  @override
  String get pluginsWebMenu => 'Tùy chọn';

  @override
  String get pluginsWebCopyLink => 'Chép link';

  @override
  String get pluginsWebLinkCopied => 'Đã chép link';

  @override
  String get pluginsWebShare => 'Chia sẻ link';

  @override
  String get pluginsWebClear => 'Xoá dữ liệu trang web';

  @override
  String get pluginsWebClearTitle => 'Xoá dữ liệu trang web?';

  @override
  String get pluginsWebClearBody =>
      'Xoá cookie và dữ liệu đăng nhập của mọi trang đã mở trong Hilody. Bạn sẽ bị đăng xuất khỏi các trang đó. Nhạc và cài đặt plugin không đổi.';

  @override
  String get pluginsWebClearConfirm => 'Xoá';

  @override
  String get pluginsWebCleared => 'Đã xoá dữ liệu trang web';

  @override
  String get pluginsWebClearFailed => 'Không xoá được dữ liệu trang web';

  @override
  String get pluginsWebOpenInHilody => 'Mở trong Hilody';

  @override
  String get pluginsWebCannotOpen => 'Trang này không mở được trong Hilody';

  @override
  String get pluginsWebSourceLocked => 'Nguồn này đang bị khoá ở bản Free';

  @override
  String get pluginsWebPickTitle => 'Mở bằng plugin nào?';

  @override
  String pluginsWebPickCaption(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plugin đã cài nhận link này',
    );
    return '$_temp0';
  }

  @override
  String get pluginsWebOpenInApp => 'Mở trong app';

  @override
  String get pluginsWebSession => 'Dùng tài khoản đã đăng nhập';

  @override
  String pluginsWebSessionHost(String host) {
    return 'Sử dụng cookie của $host';
  }

  @override
  String get pluginsCookie => 'Cookie';

  @override
  String pluginsCookieCount(String host, int count) {
    return '$host · $count cookie';
  }

  @override
  String pluginsCookieNone(String host) {
    return '$host · Chưa có';
  }

  @override
  String get pluginsCookieHint => 'tên=giá trị; tên=giá trị';

  @override
  String get pluginsCookieFormat =>
      'Cần dạng tên=giá trị, cách nhau bằng dấu ;';

  @override
  String get pluginsCookieClearAll => 'Xoá hết';

  @override
  String get pluginsCookieSave => 'Lưu';

  @override
  String get pluginsCookieClearTitle => 'Xoá hết cookie?';

  @override
  String pluginsCookieClearBody(String host) {
    return 'Bạn có thể bị đăng xuất khỏi $host.';
  }

  @override
  String get pluginsCookieFailed => 'Không đổi được hết cookie';

  @override
  String get pluginsCookieReadFailed => 'Không đọc được cookie';

  @override
  String get pluginsWebForward => 'Đi tới';

  @override
  String pluginsWebShowBars(String host) {
    return 'Hiện thanh công cụ, $host';
  }

  @override
  String get pluginsWebShareFailed => 'Không mở được bảng chia sẻ';

  @override
  String get pluginsWebMinimise => 'Thu nhỏ';

  @override
  String get pluginsWebTapReload => 'Chạm để tải lại';

  @override
  String get pluginsWebClosePage => 'Đóng trang web';

  @override
  String get fontsBuiltInTitle => 'Có sẵn';

  @override
  String get fontsBuiltInHint =>
      'Chữ Hán, Hàn, Nhật và emoji luôn dùng phông của hệ thống.';

  @override
  String get fontsDefaultSuffix => ' · mặc định';

  @override
  String get fontsSystemFont => 'Phông của hệ thống';

  @override
  String get fontsChanged => 'Đã đổi phông';

  @override
  String fontsUseFailed(String name) {
    return 'Không dùng được phông $name.';
  }

  @override
  String get fontsCatalogTitle => 'Kho phông trực tuyến';

  @override
  String get fontsCatalogHint => 'Tải một lần, sau đó dùng không cần mạng.';

  @override
  String fontsDownloadTooltip(String name) {
    return 'Tải $name';
  }

  @override
  String fontsDeleteTooltip(String name) {
    return 'Xoá $name';
  }

  @override
  String get fontsDownloaded => 'Đã tải phông';

  @override
  String get fontsDeleted => 'Đã xoá phông (tải lại được)';

  @override
  String fontsDownloadFailed(String name) {
    return 'Không tải được phông $name. Kiểm tra mạng rồi thử lại.';
  }

  @override
  String get fontsCustomTitle => 'Tuỳ chỉnh';

  @override
  String get fontsCustomHint => 'Phông bạn nhập từ tệp .ttf hoặc .otf.';

  @override
  String get fontsImportRow => 'Nhập phông';

  @override
  String get fontsImportRowDialog => 'Nhập phông…';

  @override
  String get fontsImportTitle => 'Nhập phông';

  @override
  String get fontsImportBody =>
      'Chỉ nhập phông bạn có quyền dùng. Hilody chép tệp .ttf / .otf vào thư mục dữ liệu của app.';

  @override
  String get fontsImportPick => 'Chọn tệp…';

  @override
  String fontsImported(String name) {
    return 'Đã nhập “$name” · bấm để dùng';
  }

  @override
  String get fontsImportTooLarge => 'Tệp phông quá lớn (tối đa 20 MB).';

  @override
  String get fontsImportInvalid => 'Tệp này không phải phông .ttf hoặc .otf.';

  @override
  String get fontsImportFileTypes => 'Phông chữ';

  @override
  String fontsRemoveTitle(String name) {
    return 'Xoá phông “$name”?';
  }

  @override
  String get fontsRemoveBody =>
      'Tệp phông đã nhập bị xoá khỏi Hilody. Muốn dùng lại phải nhập lại.';

  @override
  String get fontsRemoveConfirm => 'Xoá';

  @override
  String get fontsRemoved => 'Đã xoá phông';

  @override
  String fontsDeleteFailed(String name) {
    return 'Không xoá được phông $name';
  }

  @override
  String get aiChatPlayContextLabel => 'Trợ lý AI';

  @override
  String get aiChatNewTitle => 'Cuộc trò chuyện mới';

  @override
  String get aiChatActionNewChat => 'Cuộc mới';

  @override
  String get aiChatMenuTooltip => 'Tuỳ chọn trò chuyện';

  @override
  String get aiChatMenuHistory => 'Lịch sử trò chuyện';

  @override
  String get aiChatMenuRename => 'Đổi tên';

  @override
  String get aiChatMenuDelete => 'Xoá cuộc trò chuyện này';

  @override
  String get aiChatMenuSettings => 'Cài đặt AI';

  @override
  String get aiChatRenameField => 'Tên cuộc trò chuyện';

  @override
  String get aiChatRenameSave => 'Lưu tên';

  @override
  String get aiChatCloseMobile => 'Đóng trò chuyện';

  @override
  String get aiChatMinimise => 'Thu nhỏ';

  @override
  String get aiChatClosePanel => 'Đóng khung (Ctrl+J)';

  @override
  String get aiChatDeleteTitle => 'Xoá cuộc trò chuyện này?';

  @override
  String get aiChatDeleteBody =>
      'Tin nhắn và ảnh đính kèm của cuộc này bị xoá khỏi máy. Không hoàn tác được.';

  @override
  String get aiChatDeleteConfirm => 'Xoá';

  @override
  String get aiChatDeleted => 'Đã xoá cuộc trò chuyện';

  @override
  String get aiChatEmptyTitle => 'Hỏi gì về nhạc của bạn?';

  @override
  String get aiChatEmptyBody =>
      'AI đọc được thư viện, bài đang phát, lời và hàng đợi qua các công cụ bạn bật trong Cài đặt.';

  @override
  String get aiChatGuideTitle => 'Chọn một dịch vụ AI';

  @override
  String get aiChatGuideBody =>
      'Hilody không có máy chủ AI riêng. Bạn dùng dịch vụ của mình; dữ liệu đi thẳng tới dịch vụ đó.';

  @override
  String get aiChatGuideCloudTitle => 'Dịch vụ đám mây';

  @override
  String get aiChatGuideCloudBody =>
      'Cài một plugin AI rồi nhập API key của bạn (lưu trong cài đặt của plugin).';

  @override
  String get aiChatGuideCloudAction => 'Mở kho plugin AI';

  @override
  String get aiChatGuideCloudActionShort => 'Mở kho';

  @override
  String get aiChatGuideFoot =>
      'Cài plugin là đồng ý để nó tự chọn nơi gửi dữ liệu. Chat không hỏi thêm.';

  @override
  String get aiChatCopy => 'Sao chép';

  @override
  String get aiChatStopped => 'Đã dừng';

  @override
  String get aiChatAnswering => 'Đang trả lời';

  @override
  String aiChatToolRunning(String name) {
    return 'Đang chạy: $name';
  }

  @override
  String get aiChatToolParams => 'Tham số';

  @override
  String get aiChatToolResult => 'Kết quả';

  @override
  String aiChatPluginSwitch(String plugin, String model) {
    return 'Từ đây dùng $plugin · $model';
  }

  @override
  String aiChatPluginSwitchNoModel(String plugin) {
    return 'Từ đây dùng $plugin';
  }

  @override
  String get aiChatJumpToEnd => 'Xuống cuối';

  @override
  String get aiChatMessagesError => 'Không tải được cuộc trò chuyện.';

  @override
  String get aiChatMessagesRetry => 'Thử lại';

  @override
  String get aiChatTrackMenu => 'Menu bài';

  @override
  String get aiChatToolPlayTracks => 'Phát bài';

  @override
  String get aiChatToolQueueTracks => 'Thêm vào hàng đợi';

  @override
  String get aiChatToolRemoveFromQueue => 'Bỏ khỏi hàng đợi';

  @override
  String get aiChatToolListPlaylists => 'Danh sách playlist';

  @override
  String get aiChatToolGetPlaylistTracks => 'Bài trong playlist';

  @override
  String get aiChatToolGetLyrics => 'Lời bài hát';

  @override
  String get aiChatToolGetListeningStats => 'Thống kê nghe';

  @override
  String get aiChatToolCreatePlaylist => 'Tạo playlist';

  @override
  String get aiChatToolAddToPlaylist => 'Thêm vào playlist';

  @override
  String get aiChatToolRemoveFromPlaylist => 'Bỏ khỏi playlist';

  @override
  String get aiChatToolGetNowPlaying => 'Bài đang phát';

  @override
  String get aiChatToolGetQueue => 'Hàng đợi';

  @override
  String aiChatToolSummaryList(int shown, int total) {
    final intl.NumberFormat shownNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String shownString = shownNumberFormat.format(shown);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$shownString / $totalString bài';
  }

  @override
  String aiChatToolSummaryListMore(int shown, int total) {
    final intl.NumberFormat shownNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String shownString = shownNumberFormat.format(shown);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$shownString / $totalString bài · AI có thể xem tiếp';
  }

  @override
  String aiChatToolSummaryCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString bài';
  }

  @override
  String aiChatToolSummaryItems(int shown, int total) {
    final intl.NumberFormat shownNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String shownString = shownNumberFormat.format(shown);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$shownString / $totalString mục';
  }

  @override
  String aiChatToolSummaryItemsMore(int shown, int total) {
    final intl.NumberFormat shownNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String shownString = shownNumberFormat.format(shown);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return '$shownString / $totalString mục · AI có thể xem tiếp';
  }

  @override
  String aiChatToolSummaryItemsCount(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString mục';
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

    return '$songsString bài · $albumsString album · $artistsString nghệ sĩ';
  }

  @override
  String get aiChatToolSummaryDone => 'Đã xong';

  @override
  String get aiChatToolSearchLibrary => 'Tìm trong thư viện';

  @override
  String get aiChatToolGetLibraryOverview => 'Tổng quan thư viện';

  @override
  String get aiChatToolGetTrackInfo => 'Thông tin bài';

  @override
  String get aiChatComposerLabel => 'Tin nhắn';

  @override
  String get aiChatComposerHint => 'Hỏi về nhạc của bạn… (@ bài, / skill)';

  @override
  String get aiChatMentionListLabel => 'Chọn ngữ cảnh';

  @override
  String get aiChatMentionListTitle => 'Ngữ cảnh';

  @override
  String aiChatMentionListTitleQuery(String query) {
    return 'Ngữ cảnh · “@$query”';
  }

  @override
  String get aiChatMentionEmpty =>
      'Phát một bài, mở một album hoặc chọn vài bài để đưa vào đây.';

  @override
  String aiChatMentionNowPlaying(String title) {
    return 'Bài đang phát · $title';
  }

  @override
  String aiChatMentionSelected(int count) {
    return '$count bài đã chọn';
  }

  @override
  String get aiChatMentionAlbum => 'Album đang mở';

  @override
  String get aiChatMentionArtist => 'Nghệ sĩ đang mở';

  @override
  String get aiChatMentionGenre => 'Thể loại đang mở';

  @override
  String get aiChatMentionLanguage => 'Ngôn ngữ đang mở';

  @override
  String get aiChatMentionPlaylist => 'Playlist đang mở';

  @override
  String get aiChatComposerHintLocked => 'Chọn plugin để tiếp tục…';

  @override
  String get aiChatSend => 'Gửi';

  @override
  String get aiChatStop => 'Dừng';

  @override
  String get aiChatStopTools =>
      'Dừng (việc đang chạy làm xong, việc sau không chạy)';

  @override
  String get aiChatPluginGone => 'Plugin đã gỡ · chọn plugin khác';

  @override
  String aiChatPermissionLabel(String mode) {
    return 'Quyền: $mode';
  }

  @override
  String get aiChatPermissionReadOnly => 'Chỉ đọc';

  @override
  String get aiChatPermissionAsk => 'Hỏi trước';

  @override
  String get aiChatPermissionAuto => 'Tự động';

  @override
  String get aiChatPermissionReadOnlyHint =>
      'Chỉ đọc và gợi ý, không bao giờ thay đổi dữ liệu';

  @override
  String get aiChatPermissionAskHint => 'Hỏi trước khi thay đổi bất cứ điều gì';

  @override
  String get aiChatPermissionAutoHint => 'Thực hiện thay đổi mà không cần hỏi';

  @override
  String get aiChatModelNeeded => 'Chọn model';

  @override
  String get aiChatModelCustom => 'Tuỳ chỉnh';

  @override
  String get aiChatCapVision => 'Ảnh';

  @override
  String get aiChatCapTools => 'Công cụ';

  @override
  String aiChatCapUnavailable(String cap) {
    return '$cap: không dùng được';
  }

  @override
  String get aiChatOptionsTitle => 'Tuỳ chọn cho cuộc này';

  @override
  String get aiChatOptionsModel => 'Model';

  @override
  String get aiChatOptionsPickService => 'Chọn dịch vụ AI';

  @override
  String get aiChatPluginPickerTitle => 'Dịch vụ AI';

  @override
  String aiChatModelPickerTitle(String plugin) {
    return 'Model · $plugin';
  }

  @override
  String get aiChatModelPickerCaption => 'Áp dụng từ tin nhắn tiếp theo.';

  @override
  String get aiChatPluginPickerCaption =>
      'Áp dụng từ tin nhắn tiếp theo. Lịch sử giữ nguyên.';

  @override
  String get aiChatPluginPickerAdd => 'Thêm dịch vụ AI…';

  @override
  String get aiChatPluginHasKey => 'Đã có API key';

  @override
  String get aiChatPluginReady => 'Sẵn sàng';

  @override
  String get aiChatPluginNeedsKey => 'Cần API key';

  @override
  String get aiChatPluginNeedsModel => 'Chưa chọn model';

  @override
  String get aiChatPluginNeedsConfig => 'Cần cài đặt';

  @override
  String get aiChatNoticeDismiss => 'Đóng thông báo';

  @override
  String get aiChatActionOpenPluginSettings => 'Mở cài đặt plugin';

  @override
  String get aiChatActionPickModel => 'Chọn model';

  @override
  String get aiChatActionPickPlugin => 'Chọn plugin';

  @override
  String get aiChatActionFindLyrics => 'Tìm lời bài này';

  @override
  String get aiChatActionSendShort => 'Gửi bản rút gọn';

  @override
  String aiChatNoticeNeedsKey(String plugin) {
    return '$plugin cần API key';
  }

  @override
  String get aiChatNoticeNeedsModel => 'Chưa chọn model';

  @override
  String aiChatNoticeNeedsConfig(String fields) {
    return 'Cần điền $fields';
  }

  @override
  String get aiChatNoticeRemoved => 'Plugin của cuộc này đã gỡ';

  @override
  String get aiChatNoticeReinstalled => 'Plugin của cuộc này đã cài lại';

  @override
  String get aiChatNoticeMissingLyrics => 'Bài đang phát không có lời';

  @override
  String get aiChatNoticeMissingPlaying => 'Chưa phát bài nào';

  @override
  String get aiChatNoticeMissingQueue => 'Hàng đợi đang trống';

  @override
  String aiChatNoticeGroupOff(String group) {
    return '“$group” đang tắt';
  }

  @override
  String aiChatNoticeLeftoverInput(String variable) {
    return 'Gõ nội dung vào $variable';
  }

  @override
  String aiChatNoticeChipUnavailable(String chip) {
    return 'Không lấy được dữ liệu của $chip';
  }

  @override
  String get aiChatNoticeOversize => 'Nội dung quá dài để gửi';

  @override
  String get aiChatNoticeOversizeQueue => 'Hàng đợi quá dài để gửi';

  @override
  String aiChatActionSendShortQueue(int count) {
    return 'Chỉ gửi $count bài';
  }

  @override
  String get aiChatNoticeSendFailed => 'Chưa lưu được tin nhắn';

  @override
  String get aiChatChipNowPlaying => 'Bài đang phát';

  @override
  String aiChatChipNowPlayingNamed(String title) {
    return 'Bài đang phát: $title';
  }

  @override
  String get aiChatChipSong => 'Bài hát';

  @override
  String aiChatChipSongs(int count) {
    return '$count bài';
  }

  @override
  String aiChatChipAlbum(String label) {
    return 'Album: $label';
  }

  @override
  String aiChatChipArtist(String label) {
    return 'Nghệ sĩ: $label';
  }

  @override
  String aiChatChipGenre(String label) {
    return 'Thể loại: $label';
  }

  @override
  String aiChatChipLanguage(String label) {
    return 'Ngôn ngữ: $label';
  }

  @override
  String aiChatChipPlaylist(String label) {
    return 'Playlist: $label';
  }

  @override
  String get aiChatGroupNowPlaying => 'Bài đang phát';

  @override
  String get aiChatGroupTrackInfo => 'Thông tin bài';

  @override
  String get aiChatGroupPlaylists => 'Playlist';

  @override
  String get aiChatGroupLyrics => 'Lời bài hát';

  @override
  String get aiChatGroupQueue => 'Hàng đợi';

  @override
  String get aiChatVarListLabel => 'Chèn biến';

  @override
  String get aiChatVarListTitle => 'Chèn biến · app điền lúc gửi';

  @override
  String get aiChatPromptsLabel => 'Prompt mẫu';

  @override
  String get aiChatPromptNoPlaying => 'Không có bài đang phát';

  @override
  String get aiChatPromptEmptyQueue => 'Hàng đợi trống';

  @override
  String get aiChatCardAllow => 'Cho phép';

  @override
  String get aiChatCardDeny => 'Từ chối';

  @override
  String get aiChatCardView => 'Xem';

  @override
  String get aiChatCardOpenQueue => 'Mở hàng đợi';

  @override
  String get aiChatCardReplayQueue => 'Phát lại hàng đợi cũ';

  @override
  String get aiChatCardReplayQueueShort => 'Khôi phục';

  @override
  String aiChatCardRetryIn(int seconds) {
    return 'Thử lại sau $seconds giây';
  }

  @override
  String aiChatCardRetryInMinutes(int minutes) {
    return 'Thử lại sau $minutes phút';
  }

  @override
  String aiChatCardRetryInMinutesSeconds(int minutes, int seconds) {
    return 'Thử lại sau $minutes phút $seconds giây';
  }

  @override
  String aiChatCardRetryAt(String time) {
    return 'Thử lại lúc $time';
  }

  @override
  String get aiChatCardCanRetry => 'Có thể thử lại';

  @override
  String aiChatCardAddedFold(int count) {
    return '$count bài đã thêm';
  }

  @override
  String aiChatCardRemovedFold(int count) {
    return '$count bài đã bỏ';
  }

  @override
  String aiChatCardOldQueueFold(int count) {
    return 'Hàng đợi cũ · $count bài';
  }

  @override
  String aiChatCardMoreTracks(int count) {
    return '+$count bài';
  }

  @override
  String aiChatCardTrackList(int count) {
    return '$count bài';
  }

  @override
  String get aiChatCardTrackGone => 'Không còn trong thư viện';

  @override
  String aiChatActCreatePlaylist(String name, int count) {
    return 'tạo playlist “$name” · $count bài';
  }

  @override
  String aiChatActAddToPlaylist(int count) {
    return 'thêm $count bài vào playlist';
  }

  @override
  String aiChatActAddToPlaylistNamed(String name, int count) {
    return 'thêm $count bài vào playlist “$name”';
  }

  @override
  String aiChatActRemoveFromPlaylist(int count) {
    return 'bỏ $count bài khỏi playlist';
  }

  @override
  String aiChatActRemoveFromPlaylistNamed(String name, int count) {
    return 'bỏ $count bài khỏi playlist “$name”';
  }

  @override
  String aiChatActPlay(int count) {
    return 'phát $count bài';
  }

  @override
  String aiChatActQueue(int count) {
    return 'thêm $count bài vào hàng đợi';
  }

  @override
  String aiChatActRemoveFromQueue(int count) {
    return 'bỏ $count bài khỏi hàng đợi';
  }

  @override
  String get aiChatGroupPlay => 'Điều khiển phát';

  @override
  String get aiChatGroupQueueEdit => 'Sửa hàng đợi';

  @override
  String get aiChatGroupPlaylistCreate => 'Tạo playlist';

  @override
  String get aiChatGroupPlaylistEdit => 'Sửa playlist';

  @override
  String aiChatCardNeedsAllow(String tool) {
    return '$tool · cần bạn cho phép';
  }

  @override
  String get aiChatCardAllowedByUser => 'Bạn đã cho phép';

  @override
  String get aiChatCardAutomatic => 'Tự động';

  @override
  String aiChatCardDoneTitle(String action) {
    return 'Đã làm: $action';
  }

  @override
  String get aiChatCardOldQueueReplaced => 'hàng đợi cũ đã được thay';

  @override
  String aiChatCardGoneFromQueue(int count) {
    return '$count bài đã không còn trong hàng đợi';
  }

  @override
  String aiChatCardGoneFromPlaylist(int count) {
    return '$count bài đã không còn trong playlist';
  }

  @override
  String aiChatCardNotInLibrary(int count) {
    return '$count bài không có trong thư viện';
  }

  @override
  String get aiChatCardDenied => 'Đã từ chối';

  @override
  String get aiChatCardDeniedByNewMessage => 'Đã từ chối (bạn đã gửi tin khác)';

  @override
  String get aiChatCardDeniedNotAllowed => 'Đã từ chối: không còn được phép';

  @override
  String get aiChatCardExpired => 'Đã hết hạn';

  @override
  String get aiChatCardSkippedStopped => 'Không chạy: bạn đã dừng';

  @override
  String get aiChatCardSkipped => 'Không chạy';

  @override
  String aiChatCardNothingChanged(String action) {
    return '$action · không có gì thay đổi';
  }

  @override
  String get aiChatCardExpiredWhy =>
      'Thẻ chờ quá 24 giờ. Muốn làm thì nhắn lại cho AI.';

  @override
  String get aiChatCardWhyReadOnly =>
      'Bạn đã chuyển cuộc này sang Chỉ đọc trước khi việc này chạy.';

  @override
  String get aiChatCardWhyGroupOff =>
      'Bạn đã tắt nhóm công cụ này trước khi việc này chạy.';

  @override
  String get aiChatCardWhyPluginChanged =>
      'Plugin của cuộc này đã đổi trước khi việc này chạy.';

  @override
  String get aiChatCardWhyModelChanged =>
      'Model của cuộc này đã đổi trước khi việc này chạy.';

  @override
  String get aiChatCardWhyChangedAfterAllow =>
      'Việc này đã thay đổi sau khi bạn cho phép, nên Hilody không chạy.';

  @override
  String get aiChatCardWhyNotAsked => 'Tin nhắn không gọi công cụ này.';

  @override
  String get aiChatCardWhyNotAllowed => 'Việc này không còn được phép chạy.';

  @override
  String get aiChatCardWhyTooLarge => 'Cuộc này quá dài để gửi.';

  @override
  String get aiChatCardWhyLimit => 'AI đã đạt giới hạn thay đổi cho tin này.';

  @override
  String get aiChatCardWhyInterrupted =>
      'Việc trước trong lượt này bị gián đoạn.';

  @override
  String get aiChatCardWhyClosed => 'Lượt bị gián đoạn khi đóng Hilody.';

  @override
  String aiChatCardUnknownTitle(String action) {
    return 'Không rõ kết quả: $action';
  }

  @override
  String get aiChatCardUnknownClosed =>
      'Hilody bị đóng khi việc này đang chạy nên không biết đã xong chưa.';

  @override
  String get aiChatCardUnknownTimedOut =>
      'Việc này chạy quá lâu nên không biết đã xong chưa.';

  @override
  String get aiChatCardUnknownInterrupted =>
      'Việc này bị gián đoạn, không rõ đã xong chưa.';

  @override
  String get aiChatCardLookQueue => 'Xem Hàng đợi trước khi nhờ AI làm lại.';

  @override
  String get aiChatCardLookPlaylist => 'Xem playlist trước khi nhờ AI làm lại.';

  @override
  String get aiChatCardLimitTitle => 'AI đã đạt giới hạn thay đổi cho tin này';

  @override
  String aiChatCardLimitBody(int removed, int added) {
    return 'Mỗi tin chỉ được bỏ tối đa $removed bài và thêm tối đa $added bài. Gửi tin mới nếu muốn làm tiếp.';
  }

  @override
  String aiChatCardLimitBodyAction(int removed, int added, String action) {
    return 'Mỗi tin chỉ được bỏ tối đa $removed bài và thêm tối đa $added bài. Việc “$action” không chạy. Gửi tin mới nếu muốn làm tiếp.';
  }

  @override
  String get aiChatErrPluginFallback => 'Plugin';

  @override
  String get aiChatErrNetworkTitle => 'Không kết nối được tới máy chủ';

  @override
  String get aiChatErrNetworkBody =>
      'Kiểm tra mạng rồi thử lại. Tin của bạn vẫn ở đây.';

  @override
  String aiChatErrRateTitle(String plugin) {
    return '$plugin đang giới hạn số yêu cầu';
  }

  @override
  String get aiChatErrRateBody =>
      'Plugin báo lỗi 429 (quá nhiều yêu cầu). Hết đếm ngược thì bấm Thử lại; Hilody không tự gửi lại.';

  @override
  String get aiChatErrRateBodyNoClock =>
      'Plugin báo lỗi 429 (quá nhiều yêu cầu). Đợi một lúc rồi bấm Thử lại; Hilody không tự gửi lại.';

  @override
  String get aiChatErrBusyTitle => 'Lượt trước chưa dừng hẳn';

  @override
  String get aiChatErrBusyBody =>
      'Hilody đang kết thúc lượt trả lời trước. Thử lại sau giây lát.';

  @override
  String get aiChatErrBusyStuckTitle => 'Lượt trước vẫn chưa dừng';

  @override
  String get aiChatErrBusyStuckBody =>
      'Đã thử 3 lần mà lượt trước vẫn chưa kết thúc. Khởi động lại Hilody rồi thử lại.';

  @override
  String aiChatErrKeyTitle(String plugin) {
    return '$plugin không nhận API key';
  }

  @override
  String get aiChatErrKeyBody =>
      'API key sai hoặc đã bị thu hồi. Sửa trong cài đặt của plugin rồi thử lại.';

  @override
  String aiChatErrQuotaTitle(String plugin) {
    return 'Tài khoản $plugin đã hết hạn mức';
  }

  @override
  String get aiChatErrQuotaBody =>
      'Nạp thêm hoặc đổi gói ở trang của nhà cung cấp, rồi thử lại.';

  @override
  String aiChatErrConfigTitle(String plugin) {
    return 'Cài đặt của $plugin chưa đủ';
  }

  @override
  String get aiChatErrConfigBody =>
      'Plugin báo còn thiếu cài đặt. Mở cài đặt của plugin để điền rồi thử lại.';

  @override
  String aiChatErrModelGoneTitle(String model) {
    return 'Model không còn: $model';
  }

  @override
  String get aiChatErrModelGoneTitleNoModel => 'Model không còn';

  @override
  String aiChatErrModelGoneBody(String plugin) {
    return '$plugin không còn model này. Chọn model khác rồi thử lại.';
  }

  @override
  String get aiChatErrContextTitle => 'Cuộc trò chuyện quá dài với model này';

  @override
  String aiChatErrContextBody(String model) {
    return '$model không nhận thêm được. Mở cuộc mới để tiếp tục; cuộc này vẫn đọc được.';
  }

  @override
  String get aiChatErrTooLargeTitle => 'Cuộc này quá dài để gửi';

  @override
  String get aiChatErrTooLargeBody =>
      'Hilody đã rút gọn các lượt cũ mà vẫn quá giới hạn gửi. Mở cuộc mới, hoặc gửi một tin ngắn hơn.';

  @override
  String get aiChatErrBlockedTitle => 'Model không trả lời yêu cầu này';

  @override
  String aiChatErrBlockedBody(String model) {
    return '$model từ chối (lý do của nhà cung cấp). Diễn đạt lại, hoặc đổi model ở ô nhập.';
  }

  @override
  String get aiChatErrEmptyTitle => 'Model không trả lời';

  @override
  String aiChatErrEmptyBody(String model) {
    return '$model trả về câu trả lời trống. Thử lại, hoặc đổi model ở ô nhập.';
  }

  @override
  String aiChatErrGenericTitle(String plugin) {
    return '$plugin gặp lỗi';
  }

  @override
  String aiChatErrGenericBody(String code) {
    return 'Dịch vụ báo lỗi (mã: $code). Thử lại sau ít phút.';
  }

  @override
  String get aiChatErrHostTitle => 'Plugin không được phép gọi địa chỉ này';

  @override
  String get aiChatErrHostBody =>
      'Địa chỉ công khai phải dùng https. http chỉ dùng được với máy trong mạng nhà.';

  @override
  String get aiChatErrUpdatedTitle => 'Plugin vừa được cập nhật';

  @override
  String aiChatErrUpdatedBody(String plugin) {
    return '$plugin cập nhật trong lúc trả lời nên lượt này dừng. Phần đã nhận vẫn ở trên.';
  }

  @override
  String get aiChatErrRemovedTitle => 'Plugin đã gỡ';

  @override
  String aiChatErrRemovedBody(String plugin) {
    return '$plugin bị gỡ trong lúc trả lời. Chọn plugin khác để tiếp tục.';
  }

  @override
  String get aiChatErrBrokenTitle => 'Plugin hỏng, cần cài lại';

  @override
  String aiChatErrBrokenBody(String plugin) {
    return 'Không đọc được gói của $plugin. Mở trang plugin để cài lại.';
  }

  @override
  String get aiChatErrTimeoutTitle => 'Hết thời gian chờ';

  @override
  String aiChatErrTimeoutBody(String plugin) {
    return '$plugin không gửi thêm gì nên lượt này dừng. Phần đã nhận vẫn ở trên.';
  }

  @override
  String get aiChatErrCrashTitle => 'Plugin gặp lỗi';

  @override
  String aiChatErrCrashBody(String plugin) {
    return '$plugin dừng giữa chừng vì lỗi bên trong plugin. Thử lại; nếu lặp lại, xem nhật ký của plugin.';
  }

  @override
  String get aiChatErrCutOffTitle => 'Lượt trả lời bị ngắt khi đóng Hilody';

  @override
  String get aiChatErrCutOffBody =>
      'Phần đã nhận vẫn ở trên. Hilody không tự gửi lại khi mở; bấm Thử lại để AI làm tiếp.';

  @override
  String get aiChatErrCutOffBodyEmpty =>
      'Hilody chưa nhận được chữ nào của câu trả lời trước khi đóng. Hilody không tự gửi lại khi mở; bấm Thử lại để AI trả lời.';

  @override
  String get aiChatErrCutOffBodyActions =>
      'Các việc còn lại không chạy. Hilody không tự gửi lại khi mở; bấm Thử lại để AI làm tiếp.';

  @override
  String get aiChatErrSaveFailedTitle =>
      'Hilody chưa lưu được kết quả của việc vừa làm';

  @override
  String get aiChatErrSaveFailedBody =>
      'Các việc còn lại không chạy. Bấm Thử lại để AI làm tiếp.';

  @override
  String get aiChatErrStopSaveFailedTitle => 'Hilody chưa lưu được lệnh Dừng';

  @override
  String get aiChatErrStopSaveFailedBody =>
      'Các việc còn lại không chạy. Bấm Thử lại để lưu lại.';

  @override
  String get aiChatActionOpenPlugin => 'Mở plugin';

  @override
  String get aiChatActionChangeModel => 'Đổi model';

  @override
  String get aiChatHistoryTitle => 'Lịch sử trò chuyện';

  @override
  String get aiChatHistoryBackPanel => 'Quay lại cuộc đang mở';

  @override
  String get aiChatHistoryBackPage => 'Quay lại';

  @override
  String get aiChatHistorySearch => 'Tìm cuộc trò chuyện';

  @override
  String get aiChatHistoryToday => 'Hôm nay';

  @override
  String get aiChatHistoryWeek => '7 ngày qua';

  @override
  String get aiChatHistoryOlder => 'Cũ hơn';

  @override
  String get aiChatHistoryPluginRemoved => 'plugin đã gỡ';

  @override
  String aiChatHistoryNoMatch(String query) {
    return 'Không có cuộc trò chuyện nào khớp “$query”.';
  }

  @override
  String aiChatHistoryRowOptions(String title) {
    return 'Tuỳ chọn cho $title';
  }

  @override
  String get aiChatToolListSources => 'Nguồn nhạc online';

  @override
  String get aiChatToolSearchSource => 'Tìm trên nguồn online';

  @override
  String aiChatToolSearchSourceOn(String source) {
    return 'Tìm trên $source';
  }

  @override
  String get aiChatToolSearchSourceRunning => 'Đang tìm trên nguồn online…';

  @override
  String aiChatToolSearchSourceRunningOn(String source) {
    return 'Đang tìm trên $source…';
  }

  @override
  String get aiChatToolBrowseSource => 'Xem nguồn online';

  @override
  String aiChatToolBrowseSourceOn(String source) {
    return 'Xem trên $source';
  }

  @override
  String get aiChatToolBrowseAlbum => 'Album online';

  @override
  String aiChatToolBrowseAlbumOn(String source) {
    return 'Album trên $source';
  }

  @override
  String get aiChatToolBrowseArtist => 'Nghệ sĩ online';

  @override
  String aiChatToolBrowseArtistOn(String source) {
    return 'Nghệ sĩ trên $source';
  }

  @override
  String get aiChatToolBrowsePlaylist => 'Playlist online';

  @override
  String aiChatToolBrowsePlaylistOn(String source) {
    return 'Playlist trên $source';
  }

  @override
  String get aiChatToolBrowseHome => 'Trang chủ nguồn online';

  @override
  String aiChatToolBrowseHomeOn(String source) {
    return 'Trang chủ $source';
  }

  @override
  String get aiChatToolBrowseGenres => 'Thể loại online';

  @override
  String aiChatToolBrowseGenresOn(String source) {
    return 'Thể loại trên $source';
  }

  @override
  String aiChatToolBrowseGenre(String genre) {
    return 'Thể loại $genre';
  }

  @override
  String aiChatToolBrowseGenreOn(String genre, String source) {
    return 'Thể loại $genre trên $source';
  }

  @override
  String get aiChatToolBrowseTab => 'Mục nguồn online';

  @override
  String aiChatToolBrowseTabOn(String source) {
    return 'Mục trên $source';
  }

  @override
  String get aiChatToolBrowseRelated => 'Bài liên quan online';

  @override
  String aiChatToolBrowseRelatedOn(String source) {
    return 'Bài liên quan trên $source';
  }

  @override
  String aiChatSourceSummarySources(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString nguồn';
  }

  @override
  String aiChatSourceSummarySourcesCurrent(int n, String source) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString nguồn · đang dùng $source';
  }

  @override
  String aiChatSourceSummaryAlbums(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString album';
  }

  @override
  String aiChatSourceSummaryArtists(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString nghệ sĩ';
  }

  @override
  String aiChatSourceSummaryPlaylists(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString playlist';
  }

  @override
  String aiChatSourceSummaryGenres(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString thể loại';
  }

  @override
  String aiChatSourceSummarySections(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString mục';
  }

  @override
  String get aiChatSourceSummaryNextPage => 'trang sau';

  @override
  String get aiChatSourceNoResults => 'Không có kết quả';

  @override
  String get aiChatSourceNoSources => 'Không có nguồn nào';

  @override
  String get aiChatSourceStateInUse => 'đang dùng';

  @override
  String get aiChatSourceStateReady => 'sẵn sàng';

  @override
  String get aiChatSourceStateLocked => 'đang khoá';

  @override
  String get aiChatSourceStatePaused => 'đang tạm nghỉ';

  @override
  String get aiChatSourceStateNeedsSetup => 'cần cài đặt';

  @override
  String get aiChatSourceStateBroken => 'đang lỗi';

  @override
  String get aiChatSourceHeadingSongs => 'Bài';

  @override
  String get aiChatSourceHeadingAlbums => 'Album';

  @override
  String get aiChatSourceHeadingArtistAlbums => 'Album của nghệ sĩ';

  @override
  String get aiChatSourceHeadingPlaylists => 'Playlist';

  @override
  String get aiChatSourceHeadingArtists => 'Nghệ sĩ';

  @override
  String get aiChatSourceHeadingCollections => 'Album, nghệ sĩ, playlist';

  @override
  String get aiChatSourceHeadingGenres => 'Thể loại';

  @override
  String get aiChatSourceHeadingSections => 'Mục';

  @override
  String get aiChatSourceKindAlbum => 'Album';

  @override
  String get aiChatSourceKindArtist => 'Nghệ sĩ';

  @override
  String get aiChatSourceKindPlaylist => 'Playlist';

  @override
  String get aiChatSourceFallbackName => 'Nguồn online';

  @override
  String aiChatSourceErrLocked(String source) {
    return '$source đang khoá (bản Free dùng 2 nguồn)';
  }

  @override
  String aiChatSourceErrPausedSeconds(String source, int seconds) {
    return '$source đang tạm nghỉ, thử lại sau $seconds giây';
  }

  @override
  String aiChatSourceErrPaused(String source) {
    return '$source đang tạm nghỉ';
  }

  @override
  String aiChatSourceErrNeedsSetup(String source) {
    return '$source cần cài đặt trước khi dùng';
  }

  @override
  String aiChatSourceErrBroken(String source) {
    return '$source đang lỗi, không chạy được';
  }

  @override
  String get aiChatSourceErrRefInvalid => 'Mã mục không đến từ kết quả trước';

  @override
  String get aiChatSourceErrRefAlbumInvalid =>
      'Mã album không đến từ kết quả trước';

  @override
  String get aiChatSourceErrRefArtistInvalid =>
      'Mã nghệ sĩ không đến từ kết quả trước';

  @override
  String get aiChatSourceErrRefPlaylistInvalid =>
      'Mã playlist không đến từ kết quả trước';

  @override
  String get aiChatSourceErrRefGenreInvalid =>
      'Mã thể loại không đến từ kết quả trước';

  @override
  String get aiChatSourceErrRefTabInvalid =>
      'Mã mục không đến từ kết quả trước';

  @override
  String aiChatSourceErrTurnLimit(int count) {
    return 'Đã đủ $count lần dùng nguồn online cho tin này';
  }

  @override
  String aiChatSourceErrSourceLimit(int count, String source) {
    return 'Đã đủ $count lần dùng $source cho tin này';
  }

  @override
  String aiChatSourceErrNetwork(String source) {
    return 'Không kết nối được tới $source';
  }

  @override
  String aiChatSourceErrTimeout(String source, int seconds) {
    return '$source không trả lời sau $seconds giây';
  }

  @override
  String aiChatToolErrTimeout(int seconds) {
    return 'Hết thời gian chờ sau $seconds giây';
  }

  @override
  String get aiChatSourceErrStopped => 'Bạn đã dừng';

  @override
  String aiChatSourceErrBusy(String source) {
    return '$source đang bận, thử lại sau';
  }

  @override
  String aiChatSourceErrServer(String source) {
    return '$source gặp lỗi';
  }

  @override
  String get aiChatSourceErrNotFound =>
      'Không tìm thấy (kết quả online hết hạn sau 1 ngày)';

  @override
  String aiChatSourceErrUnsupported(String source) {
    return '$source không hỗ trợ trang này';
  }

  @override
  String get aiChatSourceErrUnknown => 'Chưa cài nguồn này';

  @override
  String get aiChatSourceErrNoSource => 'Chưa cài nguồn nhạc online nào';

  @override
  String get aiChatSourceErrAmbiguous => 'Tên này khớp nhiều nguồn';

  @override
  String get aiChatSourceErrChanged => 'Nguồn vừa thay đổi, hãy thử lại';

  @override
  String get aiChatSourceErrStartFailed => 'Không chạy được nguồn';

  @override
  String get aiChatSourceErrNotReady => 'Chưa dùng được nguồn này';

  @override
  String get aiChatSourceErrGeneric => 'Không dùng được nguồn';

  @override
  String aiChatSourceCollectionList(int n) {
    final intl.NumberFormat nNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String nString = nNumberFormat.format(n);

    return '$nString mục';
  }

  @override
  String get aiChatSentNothing => 'Không gửi gì';

  @override
  String get aiChatSentHostsMore => 'và các host khác';

  @override
  String aiChatSentNextPage(String what) {
    return '$what (trang sau)';
  }

  @override
  String aiChatSentQuery(String query) {
    return '“$query”';
  }

  @override
  String aiChatSentAlbumNamed(String title) {
    return 'mã album “$title”';
  }

  @override
  String get aiChatSentAlbum => 'mã album';

  @override
  String aiChatSentArtistNamed(String title) {
    return 'mã nghệ sĩ “$title”';
  }

  @override
  String get aiChatSentArtist => 'mã nghệ sĩ';

  @override
  String aiChatSentPlaylistNamed(String title) {
    return 'mã playlist “$title”';
  }

  @override
  String get aiChatSentPlaylist => 'mã playlist';

  @override
  String aiChatSentTrackNamed(String title) {
    return 'mã bài “$title”';
  }

  @override
  String get aiChatSentTrack => 'mã bài';

  @override
  String aiChatSentGenreNamed(String title) {
    return 'thể loại “$title”';
  }

  @override
  String get aiChatSentGenre => 'một thể loại';

  @override
  String aiChatSentTabNamed(String title) {
    return 'mục “$title”';
  }

  @override
  String get aiChatSentTab => 'một mục';

  @override
  String aiChatSentItemNamed(String title) {
    return 'mục “$title”';
  }

  @override
  String get aiChatSentRequest => 'yêu cầu';

  @override
  String aiChatSentDone(String what, String source) {
    return 'Đã gửi $what tới $source';
  }

  @override
  String aiChatSentRunning(String what, String source) {
    return 'Đang gửi $what tới $source';
  }

  @override
  String aiChatSentMaybe(String what, String source) {
    return 'Có thể đã gửi $what tới $source';
  }

  @override
  String aiChatSentHomeDone(String source) {
    return 'Đã mở trang chủ của $source';
  }

  @override
  String aiChatSentHomeRunning(String source) {
    return 'Đang mở trang chủ của $source';
  }

  @override
  String aiChatSentHomeMaybe(String source) {
    return 'Có thể đã mở trang chủ của $source';
  }

  @override
  String aiChatSentGenresDone(String source) {
    return 'Đã mở danh sách thể loại của $source';
  }

  @override
  String aiChatSentGenresRunning(String source) {
    return 'Đang mở danh sách thể loại của $source';
  }

  @override
  String aiChatSentGenresMaybe(String source) {
    return 'Có thể đã mở danh sách thể loại của $source';
  }

  @override
  String get aiChatSentSourceFallback => 'nguồn online';

  @override
  String get aiChatCardUnknownReadClosed =>
      'Hilody bị đóng khi việc này đang chạy.';

  @override
  String aiChatCardOnlineToLibrary(int count) {
    return '$count bài online sẽ vào Thư viện';
  }

  @override
  String get aiChatCardAutoAfterSource =>
      'Vì AI vừa đọc kết quả từ nguồn online.';

  @override
  String get aiChatCardAutoAfterWeb => 'Vì AI vừa đọc trang web.';

  @override
  String get aiChatCardAutoAfterEarlierRead =>
      'Vì cuộc này đã đọc nội dung từ bên ngoài.';

  @override
  String get aiChatSkillManage => 'Quản lý skill';

  @override
  String get aiChatSkillStore => 'Tìm trong cửa hàng';

  @override
  String get aiChatSkillBroken => 'Biến lỗi · sửa trong Cài đặt';

  @override
  String get aiChatSkillListLabel => 'Chọn skill';

  @override
  String get aiChatSkillListTitle => 'Skill';

  @override
  String aiChatSkillListTitleQuery(String query) {
    return 'Skill · “/$query”';
  }

  @override
  String get aiChatSkillKeyHint => '↑ ↓ chọn · Enter dùng · Esc đóng';

  @override
  String get aiChatSkillKeyHintSend => 'Enter gửi như tin thường · Esc đóng';

  @override
  String aiChatSkillNoMatch(String query) {
    return 'Không có skill khớp “/$query”.';
  }

  @override
  String aiChatSkillUsed(String name) {
    return 'Skill đã dùng: $name';
  }

  @override
  String aiChatNoticeMissingValue(String variable) {
    return 'Bài đang phát thiếu $variable';
  }

  @override
  String get aiChatNoticeMissingUnavailable =>
      'AI không đọc được bài đang phát';

  @override
  String get aiChatNoticeChipNotForAi => 'Nguồn này không cho AI dùng dữ liệu';

  @override
  String get aiChatNoticeSkillTooLarge => 'Skill quá dài để gửi';

  @override
  String get aiChatActionEnterKey => 'Nhập key';

  @override
  String aiChatActionEnterKeyFor(String plugin) {
    return 'Nhập API key của $plugin';
  }

  @override
  String aiChatActionPickModelFor(String plugin) {
    return 'Chọn model cho $plugin';
  }

  @override
  String get aiChatActionOpenSettings => 'Mở cài đặt';

  @override
  String aiChatActionOpenSettingsOf(String plugin) {
    return 'Mở cài đặt plugin $plugin';
  }

  @override
  String get aiChatNoticeSkillNeedsFix => 'Skill này cần sửa';

  @override
  String get aiChatActionOpenSkillSettings => 'Mở cài đặt skill';

  @override
  String get aiChatActionOpenToolSettings => 'Mở cài đặt công cụ AI';

  @override
  String get aiChatActionPickOtherPlugin => 'Chọn plugin khác';

  @override
  String get aiChatActionFindLyricsShort => 'Tìm lời';

  @override
  String aiChatActionSendCount(int count) {
    return 'Gửi $count bài';
  }

  @override
  String get aiChatActionSendTrimmed => 'Gửi rút gọn';

  @override
  String get aiChatActionResend => 'Gửi lại';

  @override
  String get aiChatActionResendMessage => 'Gửi lại tin nhắn';

  @override
  String get aiSetServicesTitle => 'Dịch vụ AI';

  @override
  String get aiSetServicesHint =>
      'Bấm một dịch vụ để mở cài đặt của plugin (API key, model mặc định). Cuộc mới dùng dịch vụ bạn chọn gần nhất trong chat.';

  @override
  String get aiSetServicesEmpty =>
      'Chưa cài dịch vụ AI nào. Trò chuyện AI cần một plugin AI và API key của bạn.';

  @override
  String get aiSetServiceAdd => 'Thêm dịch vụ AI';

  @override
  String aiSetServiceModelLastUsed(String model) {
    return '$model · dùng gần nhất';
  }

  @override
  String get aiSetServiceLastUsed => 'Dùng gần nhất';

  @override
  String get aiSetServiceNeedsKey => 'Cần API key';

  @override
  String aiSetServiceNeedsConfig(String fields) {
    return 'Cần cấu hình: $fields';
  }

  @override
  String aiSetServicesGone(String removed, String next) {
    return 'Dịch vụ bạn dùng gần nhất ($removed) đã bị gỡ. Cuộc mới dùng $next tới khi bạn chọn dịch vụ khác trong chat.';
  }

  @override
  String get aiSetPermTitle => 'Quyền';

  @override
  String get aiSetPermRow => 'Quyền mặc định cho cuộc mới';

  @override
  String get aiSetPermCaption =>
      'Mỗi cuộc trò chuyện giữ quyền riêng và đổi được ngay ở ô nhập.';

  @override
  String get aiSetPermReadOnly => 'Chỉ đọc';

  @override
  String get aiSetPermReadOnlyDesc =>
      'Chỉ đọc và gợi ý, không bao giờ thay đổi dữ liệu';

  @override
  String get aiSetPermAsk => 'Hỏi trước';

  @override
  String get aiSetPermAskDesc =>
      'Hỏi trước khi thay đổi bất cứ điều gì · mặc định';

  @override
  String get aiSetPermAuto => 'Tự động';

  @override
  String get aiSetPermAutoDesc => 'Thực hiện thay đổi mà không cần hỏi';

  @override
  String get aiSetInstructionsTitle => 'Hướng dẫn chung';

  @override
  String get aiSetInstructionsHint =>
      'Gửi kèm mọi cuộc trò chuyện, cho mọi dịch vụ AI.';

  @override
  String get aiSetInstructionsPlaceholder =>
      'Ví dụ: trả lời bằng tiếng Việt, ngắn gọn';

  @override
  String get aiSetToolsTitle => 'Công cụ';

  @override
  String get aiSetToolsHint =>
      'AI tự lấy dữ liệu qua các công cụ đang bật. Công cụ tắt thì AI không tự lấy dữ liệu đó.';

  @override
  String aiSetToolsState(int on, int total) {
    return '$on / $total đang bật';
  }

  @override
  String aiSetPromptsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count prompt',
    );
    return '$_temp0';
  }

  @override
  String get aiSetPromptsNone => 'Chưa có prompt';

  @override
  String aiSetPromptsToFix(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cần sửa',
    );
    return '$_temp0';
  }

  @override
  String get aiSetPromptsAlert => 'Có prompt cần sửa';

  @override
  String get aiSetToolsGroupRead => 'Đọc';

  @override
  String get aiSetToolsGroupWrite => 'Sửa dữ liệu · theo quyền của cuộc';

  @override
  String get aiSetToolsStatsLocked =>
      'Cần bật “Ghi lịch sử nghe” trong Phát nhạc';

  @override
  String get aiSetToolNowPlaying => 'Bài đang phát';

  @override
  String aiSetToolNowPlayingDesc(String variables) {
    return 'Tên, nghệ sĩ, album · biến $variables';
  }

  @override
  String get aiSetToolQueue => 'Hàng đợi';

  @override
  String aiSetToolQueueDesc(String variables) {
    return 'Tối đa 50 bài quanh bài đang phát · biến $variables';
  }

  @override
  String get aiSetToolLibrarySearch => 'Tìm trong thư viện';

  @override
  String get aiSetToolLibrarySearchDesc =>
      'Tối đa 50 kết quả mỗi lần, AI xem tiếp được';

  @override
  String get aiSetToolLyrics => 'Lời bài hát';

  @override
  String aiSetToolLyricsDesc(String variables) {
    return 'Chữ trơn, bỏ thời gian · biến $variables';
  }

  @override
  String get aiSetToolTrackInfo => 'Thông tin bài';

  @override
  String get aiSetToolTrackInfoDesc =>
      'Tag của bài, album, các bài đã chọn · thẻ Album, N bài đã chọn';

  @override
  String get aiSetToolListeningStats => 'Thống kê nghe';

  @override
  String get aiSetToolListeningStatsDesc => 'Lịch sử, phát nhiều nhất';

  @override
  String get aiSetToolPlaylists => 'Danh sách playlist';

  @override
  String get aiSetToolPlaylistsDesc => 'Tên, số bài và các bài trong playlist';

  @override
  String get aiSetToolOnlineSources => 'Nguồn nhạc online';

  @override
  String get aiSetToolOnlineSourcesDesc =>
      'Tìm và xem nhạc trên nguồn bạn đã cài. Chữ tìm được gửi tới nguồn đó; nguồn đã đăng nhập thì tài khoản đi kèm.';

  @override
  String get aiSetToolWebSearch => 'Tìm web';

  @override
  String get aiSetToolWebSearchDesc =>
      'Tìm trên web. Câu tìm được gửi tới dịch vụ tìm web bạn đã cài.';

  @override
  String get aiSetToolPlayControl => 'Điều khiển phát';

  @override
  String get aiSetToolPlayControlDesc => 'Phát bài';

  @override
  String get aiSetToolQueueEdit => 'Sửa hàng đợi';

  @override
  String get aiSetToolQueueEditDesc => 'Thêm, bỏ';

  @override
  String get aiSetToolPlaylistCreate => 'Tạo playlist';

  @override
  String get aiSetToolPlaylistEdit => 'Sửa playlist';

  @override
  String get aiSetToolPlaylistEditDesc => 'Thêm, bỏ bài';

  @override
  String get aiSetVarBypassTitle => 'Biến vẫn gửi khi công cụ tắt';

  @override
  String get aiSetVarBypassDesc =>
      'Biến và thẻ ngữ cảnh bạn chủ động gửi vẫn chèn dữ liệu (lời bài, hàng đợi, bài đang phát…) dù công cụ của nó đã tắt. Công cụ tắt khi đó chỉ chặn AI tự lấy dữ liệu.';

  @override
  String get aiSetAutoTitleDefault => 'Bật Tự động cho cuộc mới?';

  @override
  String get aiSetAutoTitleConversation => 'Bật Tự động cho cuộc này?';

  @override
  String get aiSetAutoBody =>
      'AI sẽ tạo, sửa playlist, sửa hàng đợi và điều khiển phát mà không hỏi lại. Mỗi thay đổi vẫn hiện thành thẻ “Đã làm”. Không có hoàn tác.';

  @override
  String get aiSetAutoShowAgain => 'Hiện lại lần sau';

  @override
  String get aiSetAutoConfirm => 'Bật Tự động';

  @override
  String get aiSetAutoToastDefault => 'Cuộc mới: Tự động';

  @override
  String get aiSetAutoToastConversation => 'Cuộc này: Tự động';

  @override
  String get aiSetAutoToastDefaultQuiet =>
      'Cuộc mới: Tự động · lần sau không hỏi (bật lại ở khối Hộp xác nhận)';

  @override
  String get aiSetAutoToastConversationQuiet =>
      'Cuộc này: Tự động · lần sau không hỏi (bật lại trong Cài đặt › Trò chuyện AI)';

  @override
  String get aiSetTemplateExplainLyricsLabel => 'Giải nghĩa lời';

  @override
  String aiSetTemplateExplainLyricsBody(String lyrics, String nowPlaying) {
    return 'Giải nghĩa lời bài $nowPlaying: $lyrics';
  }

  @override
  String get aiSetTemplateSimilarSongsLabel => 'Bài tương tự trong thư viện';

  @override
  String aiSetTemplateSimilarSongsBody(String nowPlaying) {
    return 'Tìm trong thư viện các bài giống $nowPlaying';
  }

  @override
  String get aiSetTemplateMoodPlaylistLabel => 'Playlist theo mood';

  @override
  String aiSetTemplateMoodPlaylistBody(String input) {
    return 'Tạo playlist cho tâm trạng: $input';
  }

  @override
  String get aiSetTemplateSongStoryLabel => 'Về bài này';

  @override
  String aiSetTemplateSongStoryBody(String nowPlaying) {
    return 'Kể cho mình về bài $nowPlaying';
  }

  @override
  String get aiSetTemplateTranslateLyricsLabel => 'Dịch lời';

  @override
  String aiSetTemplateTranslateLyricsBody(String lyrics, String nowPlaying) {
    return 'Dịch lời bài $nowPlaying sang tiếng Việt: $lyrics';
  }

  @override
  String get aiSetTemplateTasteSummaryLabel => 'Tóm tắt thói quen nghe';

  @override
  String get aiSetTemplateTasteSummaryBody =>
      'Tóm tắt thói quen nghe nhạc của mình tháng này';

  @override
  String get aiSetVarNowPlaying => 'Bài đang phát: tên và nghệ sĩ';

  @override
  String get aiSetVarTitle => 'Tên bài đang phát';

  @override
  String get aiSetVarArtist => 'Nghệ sĩ của bài đang phát';

  @override
  String get aiSetVarAlbum => 'Album của bài đang phát';

  @override
  String get aiSetVarLyrics => 'Lời bài đang phát, chữ trơn';

  @override
  String get aiSetVarQueue => 'Hàng đợi, tối đa 50 bài quanh bài đang phát';

  @override
  String get aiSetVarInput =>
      'Chỗ bạn gõ tiếp: bấm chip chỉ điền prompt vào ô, con trỏ ở đây';

  @override
  String get aiSetPromptsTitle => 'Prompt mẫu';

  @override
  String get aiSetPromptsHint =>
      'Hiện thành chip trên ô nhập, theo thứ tự này. Bấm một dòng để sửa.';

  @override
  String get aiSetPromptDrag => 'Kéo để sắp xếp';

  @override
  String aiSetPromptSwitch(String label) {
    return 'Hiện “$label” trên ô nhập';
  }

  @override
  String aiSetPromptTap(String label) {
    return '$label, bấm để sửa';
  }

  @override
  String aiSetPromptBadLine(String variable) {
    return 'Biến $variable không còn tồn tại · bấm để sửa';
  }

  @override
  String get aiSetPromptsEmpty =>
      'Chưa có prompt nào: ô nhập chat không có chip prompt. Thêm prompt, hoặc khôi phục các prompt có sẵn.';

  @override
  String get aiSetPromptAdd => 'Thêm prompt';

  @override
  String get aiSetPromptRestore => 'Khôi phục prompt mặc định';

  @override
  String get aiSetPromptRestoreDesc =>
      'Chỉ thêm lại prompt có sẵn đã xoá; prompt đã sửa và của bạn giữ nguyên';

  @override
  String aiSetPromptRestored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Đã thêm lại $count prompt có sẵn',
    );
    return '$_temp0';
  }

  @override
  String get aiSetPromptRestoredNone => 'Không có prompt có sẵn nào bị xoá';

  @override
  String get aiSetHistTitle => 'Lịch sử trò chuyện';

  @override
  String get aiSetHistLoading => 'Đang đọc lịch sử trò chuyện…';

  @override
  String get aiSetHistErrorTitle => 'Không đọc được lịch sử trò chuyện';

  @override
  String get aiSetHistErrorDesc =>
      'Số cuộc và dung lượng chưa có. Xoá tất cả vẫn dùng được.';

  @override
  String get aiSetHistRetry => 'Thử lại';

  @override
  String aiSetHistCount(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cuộc trò chuyện · $size MB',
    );
    return '$_temp0';
  }

  @override
  String get aiSetHistNone => 'Chưa có cuộc trò chuyện nào';

  @override
  String get aiSetHistWhere => 'Lưu trên máy này';

  @override
  String get aiSetHistClearTitle => 'Xoá tất cả cuộc trò chuyện';

  @override
  String get aiSetHistClearDesc =>
      'Prompt mẫu, skill và cài đặt giữ nguyên. Không hoàn tác được';

  @override
  String get aiSetHistDialogTitle => 'Xoá tất cả cuộc trò chuyện?';

  @override
  String aiSetHistDialogWhat(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cuộc trò chuyện AI',
    );
    return '$_temp0';
  }

  @override
  String get aiSetHistDialogWhatAll => 'Mọi cuộc trò chuyện AI';

  @override
  String aiSetHistDialogRemoved(String what) {
    return '$what bị xoá khỏi máy.';
  }

  @override
  String get aiSetHistDialogStop => 'Câu trả lời đang chạy sẽ dừng.';

  @override
  String get aiSetHistDialogLogs =>
      'Nhật ký chạy của các dịch vụ AI cũng bị xoá. Prompt mẫu, skill và cài đặt giữ nguyên.';

  @override
  String get aiSetHistDialogUndo => 'Không hoàn tác được.';

  @override
  String get aiSetHistDialogConfirm => 'Xoá tất cả';

  @override
  String get aiSetHistCleared => 'Đã xoá mọi cuộc trò chuyện';

  @override
  String get aiSetConfirmTitle => 'Hộp xác nhận';

  @override
  String get aiSetConfirmRow => 'Hỏi trước khi bật Tự động';

  @override
  String get aiSetConfirmDesc =>
      'Bạn đã tắt hộp này trong chat: chọn Tự động thì bật ngay, không hỏi. Bật lại để được hỏi mỗi lần.';

  @override
  String get aiSetConfirmOn => 'Bật lại';

  @override
  String get aiSetConfirmToast => 'Chọn Tự động trong chat sẽ hỏi lại';

  @override
  String get aiSetRemoveKeepChats =>
      'Các cuộc trò chuyện đã dùng plugin này (đọc được, chọn plugin khác để tiếp tục)';

  @override
  String get aiSetEdTitleEdit => 'Sửa prompt';

  @override
  String get aiSetEdTitleNew => 'Prompt mới';

  @override
  String get aiSetEdLabel => 'Nhãn';

  @override
  String get aiSetEdLabelPlaceholder => 'vd. Giải nghĩa lời';

  @override
  String get aiSetEdLabelHelp => 'Chữ trên chip ở ô nhập chat';

  @override
  String get aiSetEdBodyTitle => 'Prompt';

  @override
  String aiSetEdBodyHint(String input) {
    return 'Biến do Hilody điền lúc gửi; thiếu dữ liệu thì không gửi gì, chữ ở nguyên trong ô. $input là chỗ bạn gõ tiếp: bấm chip có $input chỉ điền prompt vào ô nhập, con trỏ đặt ở đó. Không có biến tự tạo.';
  }

  @override
  String aiSetEdBodyPlaceholder(String nowPlaying, String lyrics) {
    return 'vd. Giải nghĩa lời bài $nowPlaying: $lyrics';
  }

  @override
  String get aiSetEdBodyHelp =>
      'Gửi như tin nhắn của bạn khi bấm chip trên ô nhập chat.';

  @override
  String get aiSetEdVars => 'Chèn biến';

  @override
  String aiSetEdUnknown(String names, String allowed) {
    return 'Biến $names không có. Dùng được: $allowed';
  }

  @override
  String aiSetEdGroupOff(String names, String groups, String setting) {
    return '$names cần công cụ $groups, đang tắt. Vẫn lưu được; bấm chip sẽ chưa gửi được tới khi bật lại công cụ, hoặc bật “$setting”.';
  }

  @override
  String aiSetEdGroupOffBypass(String names, String groups, String setting) {
    return '$names: công cụ $groups đang tắt, nhưng biến vẫn gửi vì “$setting” đang bật.';
  }

  @override
  String get aiSetEdPreviewTitle => 'Xem trước';

  @override
  String get aiSetEdPreviewHint =>
      'Điền bằng dữ liệu ví dụ (bài Blinding Lights), không phải bài đang phát. Khi bấm chip, Hilody điền dữ liệu thật lúc gửi.';

  @override
  String get aiSetEdPreviewEmpty => 'Gõ prompt ở trên để xem trước.';

  @override
  String get aiSetEdPreviewUnknown => 'Biến không có';

  @override
  String aiSetEdPreviewOff(String variable, String group) {
    return '$variable · công cụ “$group” đang tắt';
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
  String get aiSetEdSampleLyrics => '‹lời bài Blinding Lights · 42 dòng›';

  @override
  String get aiSetEdSampleQueue => '‹hàng đợi · 12 bài›';

  @override
  String get aiSetEdSampleInput => '‹chữ bạn gõ›';

  @override
  String get aiSetEdDeleteRow => 'Xoá prompt';

  @override
  String aiSetEdDeleteBuiltinDesc(String restore) {
    return 'Prompt có sẵn: “$restore” thêm lại được bản gốc';
  }

  @override
  String aiSetEdDeleteTitle(String label) {
    return 'Xoá prompt “$label”?';
  }

  @override
  String aiSetEdDeleteBodyBuiltin(String restore) {
    return 'Đây là prompt có sẵn: “$restore” thêm lại được bản gốc, phần bạn đã sửa thì mất.';
  }

  @override
  String get aiSetEdDeleteBodyCustom =>
      'Chip của prompt này biến khỏi ô nhập chat. Không hoàn tác được.';

  @override
  String get aiSetEdDeleteConfirm => 'Xoá';

  @override
  String aiSetEdDeleted(String label) {
    return 'Đã xoá “$label”';
  }

  @override
  String aiSetEdSaved(String label) {
    return 'Đã lưu “$label”';
  }

  @override
  String get aiSetEdCancel => 'Huỷ';

  @override
  String get aiSetEdSave => 'Lưu';

  @override
  String get aiSetEdDiscardTitle => 'Bỏ thay đổi?';

  @override
  String get aiSetEdDiscardBody => 'Thay đổi của prompt này chưa được lưu.';

  @override
  String get aiSetEdDiscardKeep => 'Tiếp tục sửa';

  @override
  String get aiSetEdDiscardConfirm => 'Bỏ';

  @override
  String get aiSetSkillsTitle => 'Skill';

  @override
  String aiSetSkillsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skill',
    );
    return '$_temp0';
  }

  @override
  String get aiSetSkillsNone => 'Chưa có skill';

  @override
  String aiSetSkillsToFix(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cần sửa',
    );
    return '$_temp0';
  }

  @override
  String get aiSetSkillsAlert => 'Có skill cần sửa';

  @override
  String get aiSetSkillsSection => 'Skill của bạn';

  @override
  String get aiSetSkillsSectionHint =>
      'Gói hướng dẫn dùng lại: gõ “/” ở đầu ô nhập chat để chọn. Khác prompt mẫu: prompt là chữ gửi đi như tin của bạn; skill là lời dặn cho AI kèm công cụ nó được dùng. Công tắc: bật hoặc tắt skill; skill đang tắt không có trong danh sách “/”.';

  @override
  String get aiSetSkillsEmpty => 'Chưa có skill nào.';

  @override
  String get aiSetSkillsLoading => 'Đang đọc skill…';

  @override
  String get aiSetSkillsError => 'Không đọc được skill';

  @override
  String get aiSetSkillsRetry => 'Thử lại';

  @override
  String get aiSetSkillAdd => 'Tạo skill';

  @override
  String aiSetSkillSwitch(String name) {
    return 'Bật skill “$name”';
  }

  @override
  String aiSetSkillTap(String name) {
    return '$name, bấm để sửa';
  }

  @override
  String aiSetSkillMore(String name) {
    return 'Tùy chọn cho $name';
  }

  @override
  String aiSetSkillBadLine(String variable) {
    return 'Biến $variable không có · bấm để sửa';
  }

  @override
  String get aiSetSkillDamagedLine => 'Danh sách công cụ hỏng · bấm để sửa';

  @override
  String get aiSetSkillEdit => 'Sửa';

  @override
  String get aiSetSkillDuplicate => 'Nhân bản';

  @override
  String aiSetSkillDeleteTitle(String name) {
    return 'Xoá skill “$name”?';
  }

  @override
  String get aiSetSkillDeleteBody =>
      'Tin nhắn đã dùng skill này vẫn ghi tên của nó. Không hoàn tác được.';

  @override
  String aiSetSkillDeleted(String name) {
    return 'Đã xoá “$name”';
  }

  @override
  String get aiSetSkillStale => 'Skill này đã được thay đổi ở nơi khác';

  @override
  String get aiSetSkillWriteFailed => 'Không lưu được thay đổi';

  @override
  String get aiSetSkillEdTitleEdit => 'Sửa skill';

  @override
  String get aiSetSkillEdTitleNew => 'Skill mới';

  @override
  String get aiSetSkillName => 'Tên';

  @override
  String get aiSetSkillNamePlaceholder => 'vd. Playlist chạy bộ';

  @override
  String get aiSetSkillNameHelp => 'Hiện trong danh sách “/” và trên tin nhắn';

  @override
  String aiSetSkillNameTaken(String name) {
    return 'Đã có skill tên “$name”. Chọn tên khác.';
  }

  @override
  String get aiSetSkillDesc => 'Mô tả ngắn';

  @override
  String get aiSetSkillDescPlaceholder => 'Một dòng: skill này làm gì';

  @override
  String get aiSetSkillDescHelp => 'Dòng phụ trong danh sách “/”';

  @override
  String get aiSetSkillInsTitle => 'Hướng dẫn cho AI';

  @override
  String aiSetSkillInsSectionHint(String input) {
    return 'Lời dặn cho AI, gửi kèm tin nhắn khi bạn chọn skill. Biến do Hilody điền lúc gửi; biến thiếu dữ liệu thì chưa gửi gì và ô nhập báo lý do. Không có biến tự tạo, không có $input.';
  }

  @override
  String get aiSetSkillIns => 'Hướng dẫn';

  @override
  String get aiSetSkillInsPlaceholder =>
      'vd. Khi mình tả một buổi chạy, tìm 10 bài nhịp nhanh trong thư viện…';

  @override
  String get aiSetSkillInsHelp =>
      'Gửi kèm tin nhắn khi bạn chọn skill này. Biến do Hilody điền lúc gửi.';

  @override
  String aiSetSkillInputVar(String input, String allowed) {
    return '$input chỉ dùng trong prompt mẫu, không dùng được trong skill. Dùng được: $allowed';
  }

  @override
  String aiSetSkillGroupOff(String names, String groups, String setting) {
    return '$names cần công cụ $groups, đang tắt. Vẫn lưu được, nhưng skill sẽ chưa gửi được tới khi bật lại công cụ (skill không dùng “$setting”).';
  }

  @override
  String get aiSetSkillToolsTitle => 'Công cụ skill được dùng';

  @override
  String get aiSetSkillToolsSectionHint =>
      'Chỉ thu hẹp được: công cụ tắt trong Cài đặt vẫn tắt, và mọi thay đổi vẫn theo quyền của cuộc trò chuyện.';

  @override
  String get aiSetSkillToolsAll => 'Mọi công cụ đang bật';

  @override
  String get aiSetSkillToolsAllDesc => 'Theo Cài đặt › Trò chuyện AI › Công cụ';

  @override
  String get aiSetSkillToolsPick => 'Chỉ các công cụ chọn dưới đây';

  @override
  String aiSetSkillToolsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count công cụ',
    );
    return '$_temp0';
  }

  @override
  String get aiSetSkillToolsNone => 'Skill này không dùng công cụ nào';

  @override
  String get aiSetSkillToolsGroupLabel => 'Công cụ được chọn';

  @override
  String get aiSetSkillToolRead => 'Chỉ đọc';

  @override
  String get aiSetSkillToolWrite => 'Sửa dữ liệu';

  @override
  String get aiSetSkillToolOff =>
      'Đang tắt trong Cài đặt · skill chưa dùng được';

  @override
  String aiSetSkillToolPart(int chosen, int total) {
    return '$chosen / $total công cụ';
  }

  @override
  String get aiSetSkillToolUnknown => 'Không có trong Hilody';

  @override
  String aiSetSkillToolRemove(String name) {
    return 'Bỏ $name khỏi skill';
  }

  @override
  String get aiSetSkillToolsDamaged =>
      'Danh sách công cụ đã lưu của skill này bị hỏng nên skill đang không dùng công cụ nào. Chọn lại rồi Lưu.';

  @override
  String aiSetSkillToolsTooMany(int max) {
    return 'Tối đa $max tên công cụ. Bỏ bớt để lưu.';
  }

  @override
  String get aiSetSkillDeleteRow => 'Xoá skill';

  @override
  String get aiSetSkillCopySuffix => '(bản sao)';

  @override
  String aiSetSkillSaved(String name) {
    return 'Đã lưu “$name” · gõ “/” trong chat để dùng';
  }

  @override
  String get aiSetSkillDiscardBody => 'Thay đổi của skill này chưa được lưu.';

  @override
  String get aiSetSkillSaveFailed => 'Không lưu được skill';

  @override
  String get aiSetSkillGone =>
      'Skill này đã bị xoá ở nơi khác. Dùng “Nhân bản” để lưu nội dung đang gõ thành skill mới.';

  @override
  String get aiSetSkillReloadBody =>
      'Tải bản đã lưu thì phần bạn đang sửa sẽ mất.';

  @override
  String get aiSetSkillReload => 'Tải lại';

  @override
  String get aiSetSkillReloadKeep => 'Tiếp tục sửa';

  @override
  String get aiSetSkillImport => 'Nhập từ tệp (.md, .zip)…';

  @override
  String get aiSetSkillImpFileType => 'Tệp skill';

  @override
  String aiSetSkillImpTitle(String name) {
    return 'Nhập skill “$name”?';
  }

  @override
  String get aiSetSkillImpFile => 'Tệp';

  @override
  String get aiSetSkillImpDesc => 'Mô tả';

  @override
  String get aiSetSkillImpNoDesc => 'Không có mô tả';

  @override
  String get aiSetSkillImpCut =>
      'Mô tả trong tệp dài hơn 1.024 ký tự nên đã được cắt.';

  @override
  String get aiSetSkillImpInsBox => 'Hướng dẫn của skill';

  @override
  String get aiSetSkillImpIns => 'Hướng dẫn';

  @override
  String get aiSetSkillImpVars => 'Biến dùng trong hướng dẫn';

  @override
  String get aiSetSkillImpNoVars => 'Không dùng biến';

  @override
  String get aiSetSkillImpVarOff => 'công cụ đang tắt';

  @override
  String get aiSetSkillImpVarBad =>
      'không có trong Hilody: skill được nhập với nhãn Biến lỗi';

  @override
  String get aiSetSkillImpVarInput =>
      'chỉ dùng trong prompt mẫu: skill được nhập với nhãn Biến lỗi';

  @override
  String get aiSetSkillImpTools => 'Công cụ';

  @override
  String get aiSetSkillImpAllTools =>
      'Mọi công cụ đang bật (tệp không có dòng allowed-tools)';

  @override
  String aiSetSkillImpUnknownCount(int count) {
    return '$count tên không có trong Hilody';
  }

  @override
  String aiSetSkillImpUnknownTools(String names) {
    return '$names · không có trong Hilody';
  }

  @override
  String get aiSetSkillImpNoTool =>
      'Skill này chưa dùng được công cụ nào. Chọn công cụ trong trình sửa.';

  @override
  String aiSetSkillImpRenamed(String name, String suffix) {
    return 'Đã có skill “$name” nên tên được thêm “$suffix”.';
  }

  @override
  String get aiSetSkillImpInvisible => 'Đã bỏ các ký tự ẩn trong tệp.';

  @override
  String get aiSetSkillImpNote =>
      'Hướng dẫn chỉ là lời dặn cho AI; mọi thay đổi vẫn theo quyền của cuộc trò chuyện.';

  @override
  String get aiSetSkillImpConfirm => 'Nhập';

  @override
  String aiSetSkillImpDone(String name) {
    return 'Đã nhập “$name”';
  }

  @override
  String get aiSetSkillImpErrTitle => 'Không nhập được skill';

  @override
  String aiSetSkillImpErrNotMd(String file) {
    return '“$file” không phải tệp .md hoặc .zip.';
  }

  @override
  String aiSetSkillImpErrRead(String file) {
    return 'Không đọc được tệp “$file”.';
  }

  @override
  String aiSetSkillImpErrBig(String file) {
    return 'Tệp “$file” lớn hơn 64 KB nên Hilody không đọc.';
  }

  @override
  String aiSetSkillImpIgnored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tệp khác',
    );
    return 'Gói còn $_temp0. Hilody chỉ đọc SKILL.md nên các tệp đó không được nhập.';
  }

  @override
  String aiSetSkillImpErrCode(String file, String entry) {
    return '“$file” có mã ($entry). Skill chỉ là lời dặn, không chạy mã. Nếu đây là plugin, cài ở Cài đặt › Plugin.';
  }

  @override
  String aiSetSkillImpErrNoMd(String file) {
    return '“$file” không có SKILL.md ở gốc hoặc trong một thư mục duy nhất.';
  }

  @override
  String aiSetSkillImpErrZipBig(String file) {
    return 'Gói “$file” quá lớn: tối đa 1 MB, và SKILL.md tối đa 64 KB.';
  }

  @override
  String aiSetSkillImpErrZip(String file) {
    return 'Không đọc được gói “$file”.';
  }

  @override
  String aiSetSkillImpErrUtf8(String file) {
    return 'Tệp “$file” không phải văn bản UTF-8 nên Hilody không đọc được.';
  }

  @override
  String aiSetSkillImpErrFront(String file) {
    return 'Tệp “$file” không có phần đầu của SKILL.md: hai dòng “---” với name và description ở giữa.';
  }

  @override
  String aiSetSkillImpErrLine(String file, int line) {
    return 'Không đọc được phần đầu của tệp “$file” (dòng $line).';
  }

  @override
  String aiSetSkillImpErrMissing(String file) {
    return 'Tệp “$file” thiếu name hoặc description trong phần đầu.';
  }

  @override
  String aiSetSkillImpErrEmpty(String file) {
    return 'Tệp “$file” không có hướng dẫn.';
  }

  @override
  String aiSetSkillImpErrLong(String count) {
    return 'Hướng dẫn trong tệp dài $count ký tự, quá giới hạn 8.000 ký tự của một skill. Rút gọn tệp rồi nhập lại.';
  }

  @override
  String get aiSetSkillImpErrTaken =>
      'Vừa có thêm skill trùng tên. Nhập lại tệp.';

  @override
  String get aiSetSkillImpErrPicker => 'Không mở được hộp chọn tệp.';

  @override
  String get aiSetSkillImpErrOther => 'Đã xảy ra lỗi. Skill chưa được nhập.';

  @override
  String get aiSetSkillExport => 'Xuất ra tệp…';

  @override
  String aiSetSkillExpReplaceTitle(String name) {
    return 'Thay “$name”?';
  }

  @override
  String get aiSetSkillExpReplaceBody =>
      'Tệp này đã có trong thư mục bạn chọn. Nội dung cũ của nó sẽ mất.';

  @override
  String get aiSetSkillExpReplace => 'Thay';

  @override
  String aiSetSkillExpDone(String name) {
    return 'Đã xuất “$name”';
  }

  @override
  String aiSetSkillExpErrWrite(String name) {
    return 'Không xuất được “$name”: không ghi được vào thư mục này';
  }

  @override
  String aiSetSkillExpErrPicker(String name) {
    return 'Không xuất được “$name”: không mở được hộp lưu tệp';
  }

  @override
  String get aiSetSkillExpErrTitle => 'Không xuất được skill';

  @override
  String aiSetSkillExpErrOther(String name) {
    return 'Đã xảy ra lỗi. “$name” chưa được xuất.';
  }

  @override
  String aiSetStoreByline(int version) {
    return 'bản $version';
  }

  @override
  String aiSetStoreFrom(String repository) {
    return 'Từ $repository';
  }

  @override
  String get aiSetStoreToolsTitle => 'Công cụ được dùng';

  @override
  String get aiSetStoreToolOnline =>
      'Chỉ đọc · gửi từ khoá tìm tới nguồn nhạc đang bật';

  @override
  String get aiSetStoreDataTitle => 'Dữ liệu gửi kèm';

  @override
  String get aiSetStoreShowAll => 'Xem toàn bộ';

  @override
  String get aiSetStoreFoot =>
      'Chữ của tác giả, gửi kèm tin nhắn khi bạn chọn skill này. Mọi thay đổi vẫn theo quyền của cuộc trò chuyện.';

  @override
  String get aiSetStoreInstall => 'Cài';

  @override
  String get aiSetStoreInstalling => 'Đang cài…';

  @override
  String get aiSetStoreUpdating => 'Đang cập nhật…';

  @override
  String get aiSetStoreLoading => 'Đang tải skill';

  @override
  String get aiSetStoreLoadNetwork => 'Không tải được hướng dẫn của skill.';

  @override
  String get aiSetStoreLoadFile =>
      'Không lấy được đúng tệp của skill từ repository này. Thử lại sau, hoặc báo cho người đăng.';

  @override
  String get aiSetStoreLoadUnusable =>
      'Hilody không dùng được skill này. Có thể skill cần bản Hilody mới hơn, hoặc tệp bị lỗi.';

  @override
  String get aiSetStoreLoadStorage =>
      'Có lỗi trên máy này nên chưa đọc được skill.';

  @override
  String get aiSetStoreSlash => 'Dùng trong chat';

  @override
  String get aiSetStoreRemove => 'Gỡ skill';

  @override
  String get aiSetStoreCopy => 'Tạo bản để sửa';

  @override
  String aiSetStoreRemoveTitle(String name) {
    return 'Gỡ “$name”?';
  }

  @override
  String get aiSetStoreRemoveBody =>
      'Skill bị xoá khỏi máy. Tin nhắn đã dùng skill này vẫn ghi tên của nó; bản bạn đã tạo để sửa vẫn giữ.';

  @override
  String get aiSetStoreRemoveConfirm => 'Gỡ';

  @override
  String get aiSetStoreReviewTitle => 'Bản mới có thay đổi:';

  @override
  String aiSetStoreReviewTools(String items) {
    return 'Dùng thêm công cụ: $items';
  }

  @override
  String aiSetStoreReviewData(String items) {
    return 'Gửi thêm dữ liệu: $items';
  }

  @override
  String get aiSetStoreReviewInstructions => 'Lời dặn cho AI đã đổi.';

  @override
  String aiSetStoreReviewMore(int count) {
    return 'và $count mục khác';
  }

  @override
  String aiSetStoreInstalled(String name) {
    return 'Đã cài “$name” · gõ “/” trong chat để dùng';
  }

  @override
  String aiSetStoreUpdated(String name) {
    return 'Đã cập nhật “$name”.';
  }

  @override
  String aiSetStoreRemoved(String name) {
    return 'Đã gỡ “$name”.';
  }

  @override
  String aiSetStoreUpdateFailed(String name, String reason) {
    return 'Không cập nhật được “$name”: $reason';
  }

  @override
  String get aiSetStoreReasonFile => 'không lấy được đúng tệp từ repository';

  @override
  String get aiSetStoreReasonUnusable => 'Hilody không dùng được bản mới này';

  @override
  String aiSetStoreInstallFailed(String name) {
    return 'Không cài được “$name”: không lưu được';
  }

  @override
  String aiSetStoreRemoveFailed(String name) {
    return 'Không gỡ được “$name”.';
  }

  @override
  String aiSetStoreGone(String name) {
    return '“$name” vừa đổi hoặc không còn nữa.';
  }

  @override
  String aiSetStoreLatest(String name) {
    return '“$name” đã là bản mới nhất.';
  }

  @override
  String get aiSetStoreTitle => 'Cửa hàng skill';

  @override
  String get aiSetStoreSection => 'Từ cửa hàng';

  @override
  String get aiSetStoreButton => 'Cửa hàng';

  @override
  String get aiSetStoreSectionEmpty => 'Chưa cài skill nào từ cửa hàng.';

  @override
  String get aiSetStoreRowNew => 'Có bản mới';

  @override
  String get aiSetStoreSearchHint => 'Tìm tên, mô tả, tác giả';

  @override
  String aiSetStoreNewer(int count) {
    return '$count skill cần Hilody mới hơn';
  }

  @override
  String get aiSetStoreNote =>
      'Skill chỉ là lời dặn cho AI, không chạy mã. Mọi thay đổi vẫn theo quyền của cuộc trò chuyện.';

  @override
  String get aiSetStoreNoMatch => 'Không có skill khớp.';

  @override
  String get aiSetStoreOffline => 'Không có mạng. Chỉ hiện skill đã cài.';

  @override
  String get aiSetStoreListFailed => 'Không đọc được danh sách skill.';

  @override
  String get aiSetStoreFilterTools => 'Công cụ';

  @override
  String aiSetStoreShowing(int count) {
    return 'Hiện $count skill';
  }

  @override
  String get aiSetStoreNoRepoWithSkills => 'Chưa có repository nào có skill';

  @override
  String get aiSetStoreNoRepoBody =>
      'Skill đến từ repository: danh sách skill do người làm skill đăng. Thêm repository bạn tin.';

  @override
  String get aiSetStoreNoRepoBodySuggest =>
      'Skill đến từ repository: danh sách skill do người làm skill đăng. Thêm repository bạn tin, hoặc thêm gợi ý dưới đây.';

  @override
  String get aiSetStoreReposFooter =>
      'Trang dùng chung với Kho plugin và Cửa hàng skin. Gỡ một repository thì những gì đã cài từ đó vẫn giữ, nhưng không nhận cập nhật nữa.';

  @override
  String aiSetStoreAllDone(int count) {
    return 'Đã cập nhật $count skill';
  }

  @override
  String aiSetStoreAllDoneAlone(int count) {
    return 'Đã cập nhật $count skill.';
  }

  @override
  String aiSetStoreAllReview(int count) {
    return '$count bản cần xem trước khi cập nhật';
  }

  @override
  String aiSetStoreAllFailed(int count) {
    return '$count skill lỗi';
  }

  @override
  String get onlineTitle => 'Trực tuyến';

  @override
  String onlineSearchTooltip(String source) {
    return 'Tìm trên $source hoặc dán link';
  }

  @override
  String get onlineNoSourceTitle => 'Chưa có nguồn trực tuyến nào.';

  @override
  String get onlineNoSourceMessage =>
      'Cài một plugin nguồn nhạc để tìm và nghe nhạc trực tuyến.';

  @override
  String get onlineAddSource => 'Thêm nguồn nhạc';

  @override
  String get onlineOfflineTitle => 'Không có mạng.';

  @override
  String get onlineOfflineMessage =>
      'Trực tuyến cần mạng. Nhạc trong máy vẫn nghe được ở Thư viện.';

  @override
  String get onlineRetry => 'Thử lại';

  @override
  String onlineRetryIn(String time) {
    return 'Thử lại sau $time';
  }

  @override
  String onlineServerDownTitle(String source) {
    return 'Không kết nối được $source.';
  }

  @override
  String get onlineServerDownMessage =>
      'Máy chủ của nguồn không trả lời. Thử lại sau ít phút.';

  @override
  String onlineInsecureTitle(String source) {
    return 'Không tạo được kết nối bảo mật tới $source.';
  }

  @override
  String get onlineInsecureMessage =>
      'Không xác minh được máy chủ của nguồn. Thử lại sau.';

  @override
  String onlineBusyTitle(String source) {
    return '$source đang bận.';
  }

  @override
  String get onlineBusyMessage =>
      'Nguồn đang làm việc khác, ví dụ mở bài hát. Thử lại.';

  @override
  String onlineNeedsConfigTitle(String field) {
    return 'Cần cấu hình: $field';
  }

  @override
  String onlineNeedsConfigMessage(String source) {
    return '$source cần ô này trước khi tải được nội dung.';
  }

  @override
  String onlineAuthRefusedMessage(String source) {
    return '$source không nhận đăng nhập hoặc khoá đã lưu. Mở trang plugin để sửa.';
  }

  @override
  String get onlineOpenPluginSettings => 'Mở cài đặt plugin';

  @override
  String onlineRateLimitedTitle(String length) {
    return 'Tạm dừng $length: máy chủ báo quá nhiều yêu cầu (429)';
  }

  @override
  String get onlineRateLimitedMessage => 'Đang hiện nội dung đã tải trước đó.';

  @override
  String onlineInvalidDataTitle(String source) {
    return '$source trả về dữ liệu không đọc được';
  }

  @override
  String get onlineInvalidDataMessage =>
      'Trang của nguồn có thể đã đổi. Bản cập nhật plugin thường sửa được.';

  @override
  String get onlineCheckUpdates => 'Kiểm tra cập nhật';

  @override
  String onlineSearchPlaceholder(String source) {
    return 'Tìm trên $source';
  }

  @override
  String get onlineSearchFieldLabel => 'Tìm trực tuyến';

  @override
  String get onlineClearText => 'Xoá chữ';

  @override
  String get onlineClearTextEsc => 'Xoá chữ (Esc)';

  @override
  String get onlineRecentTitle => 'Tìm gần đây';

  @override
  String onlineRecentEmpty(String source) {
    return 'Tìm trên $source.';
  }

  @override
  String get onlineRecentFillTooltip => 'Điền vào ô tìm';

  @override
  String onlineRecentFillLabel(String query) {
    return 'Điền “$query” vào ô tìm';
  }

  @override
  String get onlineRecentRemoveTooltip => 'Xoá khỏi lịch sử';

  @override
  String onlineRecentRemoveLabel(String query) {
    return 'Xoá “$query” khỏi lịch sử';
  }

  @override
  String onlineRecentRemoved(String query) {
    return 'Đã xoá “$query” khỏi lịch sử tìm';
  }

  @override
  String get onlineEnterToSearch => 'Enter để tìm';

  @override
  String get onlineClearAll => 'Xoá tất cả';

  @override
  String get onlineClearAllTitle => 'Xoá mọi tìm kiếm gần đây?';

  @override
  String get onlineClearAllBody => 'Lịch sử tìm kiếm trên máy này sẽ bị xoá.';

  @override
  String onlineResultsTitle(String query) {
    return 'Kết quả cho “$query”';
  }

  @override
  String get onlineTopResultTitle => 'Kết quả hàng đầu';

  @override
  String get onlineKindSong => 'Bài hát';

  @override
  String get onlineKindAlbum => 'Album';

  @override
  String get onlineKindPlaylist => 'Playlist';

  @override
  String get onlineKindArtist => 'Nghệ sĩ';

  @override
  String get onlinePlay => 'Phát';

  @override
  String get onlineLoadingMore => 'Đang tải thêm…';

  @override
  String onlineNoResults(String source, String query) {
    return '$source không có kết quả cho “$query”.';
  }

  @override
  String get onlineNoResultsHint =>
      'Thử từ khoá khác, hoặc tìm trên nguồn khác.';

  @override
  String get onlineLoading => 'Đang tải';

  @override
  String get onlineRateLimitedNoTime => 'Máy chủ báo quá nhiều yêu cầu (429)';

  @override
  String onlineRateMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count phút',
    );
    return '$_temp0';
  }

  @override
  String onlineRateSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count giây',
    );
    return '$_temp0';
  }

  @override
  String get onlineRetryReady => 'Có thể thử lại';

  @override
  String get onlineSourcesTitle => 'Plugin';

  @override
  String onlineSourcesCount(int count) {
    return '· $count';
  }

  @override
  String get onlineSourcesStore => 'Mở kho plugin';

  @override
  String get onlineSourcesClose => 'Đóng';

  @override
  String get onlineSourcesFilterHint => 'Tìm plugin';

  @override
  String get onlineSourcesChips => 'Loại plugin';

  @override
  String get onlineSourcesChipMusic => 'Nguồn nhạc';

  @override
  String get onlineSourcesChipCloud => 'Đám mây';

  @override
  String get onlineSourcesInUse => 'Đang dùng';

  @override
  String get onlineSourcesUsedToday => 'Dùng hôm nay';

  @override
  String get onlineSourcesUsedYesterday => 'Dùng hôm qua';

  @override
  String onlineSourcesUsedDaysAgo(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'Dùng $n ngày trước',
    );
    return '$_temp0';
  }

  @override
  String get onlineSourcesCapHome => 'Trang chủ';

  @override
  String get onlineSourcesCapGenre => 'Thể loại';

  @override
  String get onlineSourcesCapSearch => 'Tìm';

  @override
  String get onlineSourcesCapLink => 'Link';

  @override
  String get onlineSourcesCapSearchLink => 'Chỉ tìm và mở link';

  @override
  String get onlineSourcesCapSearchOnly => 'Chỉ tìm';

  @override
  String onlineSourcesSettings(String name) {
    return 'Cài đặt $name';
  }

  @override
  String get onlineSourcesWeb => 'Mở trang web';

  @override
  String onlineSourcesWebOf(String name) {
    return 'Mở trang web của $name';
  }

  @override
  String onlineSourcesSwitchAccount(String kind) {
    return 'Đổi tài khoản $kind';
  }

  @override
  String get onlineSourcesPin => 'Ghim lên đầu';

  @override
  String get onlineSourcesMenuPin => 'Ghim';

  @override
  String get onlineSourcesUnpin => 'Bỏ ghim';

  @override
  String get onlineSourcesLockedHint => 'Cần Hilody Pro';

  @override
  String get onlineSourcesViewOnly => 'chỉ xem';

  @override
  String onlineSourcesFreeLineViewOnly(int limit) {
    return 'Bản Free dùng $limit nguồn nhạc, không tính nguồn chỉ xem. Pro không giới hạn.';
  }

  @override
  String onlineSourcesFreeLine(int limit) {
    return 'Bản Free dùng $limit nguồn nhạc. Pro không giới hạn.';
  }

  @override
  String get onlineSourcesEmpty => 'Chưa có nguồn nhạc nào.';

  @override
  String onlineSourcesNoMatch(String query) {
    return 'Không có nguồn nào khớp “$query”.';
  }

  @override
  String onlineSourcesCloudNoMatch(String query) {
    return 'Không có mục nào khớp “$query”.';
  }

  @override
  String onlineSourcesSoon(String desc) {
    return '$desc · Sắp có';
  }

  @override
  String get onlineSourcesCloudDrive => 'Google Drive';

  @override
  String get onlineSourcesCloudDriveDesc => 'Đăng nhập Google';

  @override
  String get onlineSourcesCloudDropbox => 'Dropbox';

  @override
  String get onlineSourcesCloudDropboxDesc => 'Đăng nhập Dropbox';

  @override
  String get onlineSourcesCloudOnedrive => 'OneDrive';

  @override
  String get onlineSourcesCloudOnedriveDesc => 'Đăng nhập Microsoft';

  @override
  String onlineSourcesButton(String source) {
    return 'Plugin: $source';
  }

  @override
  String get onlineSourcesButtonNone => 'Plugin: chưa có nguồn';

  @override
  String get onlineDiscoverTab => 'Khám phá';

  @override
  String onlineTabFailedTitle(String tab) {
    return 'Không tải được “$tab”.';
  }

  @override
  String onlineTabFailedMessage(String source) {
    return '$source không trả lời cho tab này. Các tab khác vẫn dùng được.';
  }

  @override
  String onlineTabRefreshFailed(String tab) {
    return 'Không làm mới được “$tab”.';
  }

  @override
  String get onlineNextPageFailed => 'Không tải được trang tiếp theo.';

  @override
  String onlineSectionFailedTitle(String section) {
    return 'Không tải được “$section”.';
  }

  @override
  String get onlineSectionFailedUntitled => 'Không tải được phần này.';

  @override
  String onlineSeeAllOf(String title) {
    return 'Xem tất cả: $title';
  }

  @override
  String onlineSeeOnlyKind(String title) {
    return 'Chỉ $title';
  }

  @override
  String get onlineEndOfList => 'Hết danh sách';

  @override
  String get onlineTopSongsTitle => 'Bài nổi bật';

  @override
  String onlineDetailSongCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString bài',
    );
    return '$_temp0';
  }

  @override
  String onlineManySongs(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString+ bài';
  }

  @override
  String get onlineTabEmpty => 'Tab này chưa có nội dung.';

  @override
  String get onlineTabsBackTooltip => 'Tab trước';

  @override
  String get onlineTabsForwardTooltip => 'Tab sau';

  @override
  String get onlineTabsScrollBack => 'Cuộn tab lùi';

  @override
  String get onlineTabsScrollForward => 'Cuộn tab tới';

  @override
  String get onlineAddTo => 'Thêm vào…';

  @override
  String get onlinePageRadio => 'Phát radio';

  @override
  String onlinePageRadioHint(String title, String source) {
    return 'Bài giống “$title” trên $source';
  }

  @override
  String get onlineArtistShuffle => 'Ngẫu nhiên';

  @override
  String get onlineMenuCopyLink => 'Sao chép link';

  @override
  String get onlineMenuLinkCopied => 'Đã chép link';

  @override
  String onlineSourceLine(String source) {
    return 'Từ $source · plugin $source';
  }

  @override
  String onlinePlaysCount(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.compact(
      locale: localeName,
    );
    final String countString = countNumberFormat.format(count);

    return '$countString lượt nghe';
  }

  @override
  String get onlineStartRadio => 'Phát radio từ bài này';

  @override
  String onlineStartRadioHint(String source) {
    return 'Bài giống bài này trên $source';
  }

  @override
  String get onlineAddToQueue => 'Hàng đợi';

  @override
  String get onlineAddToLibrary => 'Thư viện';

  @override
  String get onlineAddToLibrarySavedHint => 'Đã lưu · chạm để bỏ khỏi thư viện';

  @override
  String get onlineAddToPlaylist => 'Playlist của bạn…';

  @override
  String get onlineSaveAsNewPlaylist => 'Lưu thành playlist mới';

  @override
  String get onlineSaveAsPlaylist => 'Lưu thành playlist';

  @override
  String get onlineSaveHint => 'Chép các bài vào một playlist của bạn';

  @override
  String get onlineFavoriteAdded => 'Đã thêm vào Yêu thích';

  @override
  String get onlineFavoriteRemoved => 'Đã bỏ khỏi Yêu thích';

  @override
  String onlineSaveBody(String name, String source) {
    return 'Hilody tải hết các trang của “$name” trên $source rồi mới lưu.';
  }

  @override
  String onlineSaveProgress(int loaded, int total) {
    final intl.NumberFormat loadedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String loadedString = loadedNumberFormat.format(loaded);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Đang tải $loadedString / $totalString bài';
  }

  @override
  String onlineSaveProgressUnknown(int loaded) {
    final intl.NumberFormat loadedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String loadedString = loadedNumberFormat.format(loaded);

    return 'Đang tải $loadedString bài';
  }

  @override
  String onlineSaveStopped(int loaded, int total) {
    final intl.NumberFormat loadedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String loadedString = loadedNumberFormat.format(loaded);
    final intl.NumberFormat totalNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String totalString = totalNumberFormat.format(total);

    return 'Dừng ở $loadedString / $totalString bài';
  }

  @override
  String onlineSaveStoppedUnknown(int loaded) {
    final intl.NumberFormat loadedNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String loadedString = loadedNumberFormat.format(loaded);

    return 'Dừng ở $loadedString bài';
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

    return 'Playlist có $totalString bài: Hilody lưu $capString bài đầu.';
  }

  @override
  String onlineSaveRateLimited(String source) {
    return 'Không tải hết được: $source báo quá nhiều yêu cầu (429). Chưa lưu gì.';
  }

  @override
  String onlineSaveFailed(String source) {
    return 'Không tải hết được: $source không trả lời. Chưa lưu gì.';
  }

  @override
  String get onlineSaveBarLabel => 'Đang tải bài';

  @override
  String get onlineSaveCancel => 'Huỷ';

  @override
  String get onlineSaveClose => 'Đóng';

  @override
  String get onlineSaveCancelled => 'Đã huỷ. Chưa lưu gì.';

  @override
  String get onlineSaveNothing => 'Chưa lưu gì';

  @override
  String onlineAddToLibraryBody(String name, String source) {
    return 'Hilody tải hết các trang của “$name” trên $source rồi mới thêm vào thư viện.';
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

    return 'Playlist có $totalString bài: Hilody thêm $capString bài đầu.';
  }

  @override
  String onlineAddToLibraryRateLimited(String source) {
    return 'Không tải hết được: $source báo quá nhiều yêu cầu (429). Chưa thêm gì.';
  }

  @override
  String onlineAddToLibraryFailed(String source) {
    return 'Không tải hết được: $source không trả lời. Chưa thêm gì.';
  }

  @override
  String get onlineAddToLibraryCancelled => 'Đã huỷ. Chưa thêm gì.';

  @override
  String get onlineAddToLibraryNothing => 'Chưa thêm gì';

  @override
  String get onlineSaveUndone => 'Đã xoá playlist vừa lưu';

  @override
  String onlineSavedCapped(String name, int cap) {
    final intl.NumberFormat capNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String capString = capNumberFormat.format(cap);

    return 'Đã lưu $capString bài đầu thành playlist “$name” (tối đa $capString bài mỗi lần lưu).';
  }

  @override
  String onlineSavedCutShort(String name, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã lưu $countString bài vào “$name”. Nguồn còn bài nhưng không tải thêm được.';
  }

  @override
  String onlineSaved(String name, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Đã lưu “$name” thành playlist ($countString bài)';
  }

  @override
  String onlineSaveFallbackName(String kind, String source) {
    return '$kind · $source';
  }

  @override
  String onlineDetailGone(String name, String source) {
    return '“$name” không còn trên $source.';
  }

  @override
  String onlineDetailRestricted(String name, String source) {
    return '$source không cho bạn mở “$name”.';
  }

  @override
  String onlineLinkRestricted(String source) {
    return '$source không cho bạn mở link này.';
  }

  @override
  String get onlineRestrictedHint => 'Có thể do vùng hoặc gói trả phí.';

  @override
  String onlineDetailLive(String name) {
    return '“$name” đang phát trực tiếp.';
  }

  @override
  String get onlineLinkLive => 'Link này đang phát trực tiếp.';

  @override
  String get onlineLiveHint => 'Hilody chưa phát được nội dung trực tiếp.';

  @override
  String get onlineDetailEmpty => 'Trang này chưa có nội dung.';

  @override
  String get onlineGenresTitle => 'Thể loại';

  @override
  String get onlineFilterAll => 'Tất cả';

  @override
  String onlineFiltersLabel(String source) {
    return 'Bộ lọc của $source';
  }

  @override
  String get onlineOpenLink => 'Mở link';

  @override
  String get onlineFromLinkTitle => 'Từ link';

  @override
  String get onlineLinkNoMatch => 'Không nguồn nào mở được link này.';

  @override
  String get onlineLinkNoMatchHint =>
      'Cài plugin nguồn nhạc của trang đó rồi dán lại link.';

  @override
  String onlineLinkGone(String source) {
    return 'Link này không còn trên $source.';
  }

  @override
  String get onlineFindInStore => 'Tìm trong kho plugin';

  @override
  String onlineFromLinkLine(String source, String link) {
    return '$source · $link';
  }

  @override
  String get onlineMenuBarNoFavoriteAll => 'Mở trang để thích từng bài';

  @override
  String get onlinePageBarNoFavoriteAll => 'Bấm ♥ ở từng bài trong trang';

  @override
  String get onlineMenuBarLoading => 'Đang tải bài';

  @override
  String onlineMatchSkippedUnsure(String title) {
    return 'Đã bỏ qua “$title”: chưa chắc đúng bản';
  }

  @override
  String onlineMatchSkippedMany(int count) {
    return 'Đã bỏ qua $count bài';
  }

  @override
  String get onlineMatchListStopped => 'Đã dừng: 5 bài liền không phát được';

  @override
  String get onlineMatchChoose => 'Chọn bản';

  @override
  String get onlineMatchChange => 'Đổi bản';

  @override
  String get onlineMatchFinding => 'Đang tìm bản phát được…';

  @override
  String onlineMatchFrom(String source) {
    return 'Phát từ $source';
  }

  @override
  String get onlineMatchFromLibrary => 'Phát từ bản trong Thư viện';

  @override
  String get onlineMatchUnsure => 'Chưa chắc đúng bản · chạm để chọn';

  @override
  String get onlineMatchNone => 'Không thấy bản phát được';

  @override
  String get onlineMatchNoneBody => 'Không thấy bản phát được nào.';

  @override
  String get onlineMatchOtherVersions => 'Có thể là bản khác';

  @override
  String get onlineMatchNoPlayerTitle => 'Chưa có nguồn phát nhạc';

  @override
  String onlineMatchNoPlayerBody(String source) {
    return '$source chỉ cho xem bài. Cài thêm một nguồn phát được để nghe.';
  }

  @override
  String get onlineMatchGetSource => 'Cài nguồn';

  @override
  String get onlineMatchLater => 'Để sau';

  @override
  String get onlineMatchCaptionPick =>
      'Chưa chắc bản nào đúng. Bạn chọn một bản, lần sau Hilody phát bản đó.';

  @override
  String get onlineMatchCaptionChange => 'Hilody nhớ bản bạn chọn cho bài này.';

  @override
  String get onlineMatchCaptionNone =>
      'Sửa tên bài rồi tìm lại, hoặc thêm nguồn nhạc.';

  @override
  String get onlineMatchSearchHint => 'Tìm bản khác';

  @override
  String onlineMatchSearching(String sources) {
    return 'Đang tìm ở $sources…';
  }

  @override
  String onlineMatchNoAnswer(String source) {
    return '$source không trả lời';
  }

  @override
  String onlineMatchNote(String source) {
    return '$source chỉ để xem. Chạm một bài, Hilody tìm bài đó trong Thư viện và các nguồn khác rồi phát.';
  }

  @override
  String get onlineMatchNoteClose => 'Đóng ghi chú';

  @override
  String onlineMatchFavoriteAdded(String from) {
    return 'Đã thêm vào Yêu thích · $from';
  }

  @override
  String get onlineMatchLibraryCopy => 'bản trong Thư viện';

  @override
  String get onlineMatchChooseRow => 'Chọn bản…';

  @override
  String get onlineMatchChangeRow => 'Đổi bản…';

  @override
  String onlineMatchInUse(String from) {
    return 'Đang dùng $from';
  }

  @override
  String get onlineMatchLookHint => 'Tìm bài này ở nguồn phát được';

  @override
  String onlineMatchHeadFrom(String source, String from) {
    return '$source · phát từ $from';
  }

  @override
  String get onlineMatchTakeLive => 'Bản live';

  @override
  String get onlineOtherSourceRow => 'Nghe ở nguồn khác…';

  @override
  String get onlineOtherSource => 'Nguồn khác';

  @override
  String get onlineOtherSourceRead => 'Nghe ở nguồn khác';

  @override
  String get onlineOtherSourceOnce =>
      'Chỉ đổi lần nghe này, bài gốc giữ nguyên.';

  @override
  String get onlineOtherSourceNone => 'Không thấy ở nguồn khác.';

  @override
  String onlineMatchProgress(int done, int total) {
    return 'Đã tìm $done / $total bài';
  }

  @override
  String get onlineMatchBarLabel => 'Tiến độ tìm bản phát được';

  @override
  String get onlineMatchResting =>
      'Nguồn phát đang giới hạn lượt tìm. Thử lại sau.';

  @override
  String onlineMatchSaved(int count) {
    return 'Đã lưu $count bài.';
  }

  @override
  String onlineMatchSkipped(int count) {
    return '$count bài chưa có bản phát được.';
  }

  @override
  String onlineMatchCapped(int cap) {
    return 'Chỉ lấy $cap bài đầu.';
  }

  @override
  String onlineMatchBody(String name) {
    return 'Hilody tìm bản phát được cho từng bài của “$name”. Bài không chắc hoặc không thấy sẽ được bỏ qua.';
  }

  @override
  String onlineMatchWaiting(int minutes) {
    return 'Nguồn đang bắt chờ, khoảng $minutes phút nữa tìm tiếp.';
  }

  @override
  String get onlineMatchSourceError => 'Nguồn phát đang lỗi. Thử lại sau.';

  @override
  String get onlineMatchSourcesUnread =>
      'Không đọc được danh sách nguồn phát. Thử lại sau.';

  @override
  String onlineMatchUnreached(int count) {
    return '$count bài chưa tìm được vì nguồn lỗi.';
  }

  @override
  String get cloudTitle => 'Đám mây';

  @override
  String get cloudConnect => 'Kết nối server';

  @override
  String get cloudChoose => 'Chọn loại server của bạn.';

  @override
  String cloudAccounts(Object n) {
    return '$n tài khoản';
  }

  @override
  String cloudEmpty(Object kind) {
    return 'Chưa có tài khoản $kind.';
  }

  @override
  String get cloudAdd => 'Thêm tài khoản';

  @override
  String get cloudEdit => 'Chỉnh sửa tài khoản';

  @override
  String get cloudOnline => 'Kết nối được';

  @override
  String get cloudOffline => 'Không kết nối được';

  @override
  String get cloudLogin => 'Cần đăng nhập lại';

  @override
  String get cloudLoginHint =>
      'Server từ chối mật khẩu đã lưu (có thể bạn vừa đổi mật khẩu). Nhập mật khẩu mới ở dưới rồi bấm Kiểm tra và lưu.';

  @override
  String get cloudReconnect =>
      'Kiểm tra server đang chạy và máy này cùng mạng với nó. Bài đã thêm vào Thư viện chưa phát được tới khi kết nối lại.';

  @override
  String get cloudKeyringTitle => 'Không mở được kho khoá của máy';

  @override
  String get cloudKeyringMessage =>
      'Hilody chưa đọc được phiên đăng nhập nên chưa mở được tài khoản này. Tài khoản và bài trong Thư viện còn nguyên.';

  @override
  String get cloudKeyringBroken => 'Kho khoá hỏng hẳn thì đăng nhập lại.';

  @override
  String get cloudSignInAgain => 'Đăng nhập lại';

  @override
  String cloudSongs(Object n) {
    return '$n bài';
  }

  @override
  String cloudSynced(Object time) {
    return 'Đã đồng bộ $time';
  }

  @override
  String cloudMinutes(Object n) {
    return '$n phút trước';
  }

  @override
  String cloudHours(Object n) {
    return '$n giờ trước';
  }

  @override
  String cloudDays(Object n) {
    return '$n ngày trước';
  }

  @override
  String get cloudNow => 'vừa xong';

  @override
  String get cloudListing => 'Đang liệt kê';

  @override
  String get cloudReading => 'Đang đọc tag';

  @override
  String get cloudPaused => 'Đã dừng đọc tag';

  @override
  String get cloudStop => 'Dừng';

  @override
  String get cloudResume => 'Tiếp tục';

  @override
  String cloudWait(Object songs) {
    return 'Chờ Wi-Fi để đọc tag ($songs)';
  }

  @override
  String get cloudBusy => 'Server bận, thử lại sau';

  @override
  String get cloudNoFolders => 'Chưa có thư mục nào trong Thư viện';

  @override
  String get cloudChecking => 'Đang kiểm tra…';

  @override
  String get cloudRescan => 'Quét lại toàn bộ';

  @override
  String get cloudRescanDetail =>
      'Dùng khi nhạc được chép thẳng vào ổ của server mà Hilody không thấy.';

  @override
  String get cloudCell => 'Quét lại toàn bộ bằng dữ liệu di động?';

  @override
  String cloudCellDetail(Object n, Object name) {
    return 'Hilody liệt kê lại mọi thư mục trong Thư viện trên $name (khoảng $n tệp). Không tải nhạc, chỉ đọc danh sách tệp.';
  }

  @override
  String get cloudWifi => 'Chờ Wi-Fi';

  @override
  String get cloudScanNow => 'Quét ngay';

  @override
  String get cloudDelete => 'Xoá tài khoản';

  @override
  String cloudDeleteTitle(Object name) {
    return 'Xoá tài khoản “$name”?';
  }

  @override
  String cloudLeaving(Object n) {
    return '$n bài rời thư viện';
  }

  @override
  String cloudSavedLeaving(Object n) {
    return '$n bài đã thêm vào Thư viện sẽ rời thư viện';
  }

  @override
  String get cloudRetained =>
      'Bài đã ♥ hoặc trong playlist vẫn ở lại, mờ cho tới khi bạn thêm lại tài khoản này. Lịch sử giữ tên bài.';

  @override
  String get cloudNone => 'Chưa có bài nào của tài khoản này trong Thư viện.';

  @override
  String get cloudSafe => 'Dữ liệu trên server không bị xoá.';

  @override
  String cloudDeleted(Object name) {
    return 'Đã xoá “$name”';
  }

  @override
  String get cloudSessionLeft =>
      'Có thể còn một phiên đăng nhập. Xem danh sách thiết bị của dịch vụ đó.';

  @override
  String get cloudPick => 'Chọn thư mục nhạc';

  @override
  String cloudCaption(Object name) {
    return 'Hilody quét thư mục này và mọi thư mục con trên $name vào Thư viện.';
  }

  @override
  String get cloudSkip => 'Bỏ qua';

  @override
  String get cloudUse => 'Dùng thư mục này';

  @override
  String get cloudLoading => 'Đang tải…';

  @override
  String get cloudLoadError => 'Không tải được thư mục này.';

  @override
  String get cloudLoadDetail =>
      'Server không trả lời. Kiểm tra kết nối rồi thử lại.';

  @override
  String get cloudNoChildren =>
      'Không có thư mục con. Vẫn dùng được thư mục này nếu nó có nhạc.';

  @override
  String get cloudIncluded => 'Đã trong Thư viện';

  @override
  String cloudVia(Object name) {
    return 'Đã trong Thư viện (từ $name)';
  }

  @override
  String get cloudAll => 'Đã trong Thư viện (cả tài khoản)';

  @override
  String cloudFolderAdded(Object name) {
    return 'Đã thêm “$name” vào Thư viện · đang liệt kê tệp';
  }

  @override
  String cloudSkipped(String kind) {
    return 'Chưa thêm thư mục nào vào Thư viện · vẫn duyệt được ở trang $kind';
  }

  @override
  String get cloudHint =>
      'Áp dụng cho mọi tài khoản có thư mục trong Thư viện. Thêm và sửa tài khoản ở Trực tuyến › Đám mây.';

  @override
  String get cloudMobile => 'Dùng dữ liệu di động';

  @override
  String get cloudMobileHint =>
      'Khi tắt, đọc tag và quét lại toàn bộ tự động chờ Wi-Fi.';

  @override
  String get cloudInterval => 'Quét lại toàn bộ định kỳ';

  @override
  String get cloudIntervalHint =>
      'Hilody định kỳ kiểm lại danh sách bài của các tài khoản này để thấy bài đã xoá hoặc đổi chỗ trên server. Giữa các lần đó chỉ kiểm thay đổi mới.';

  @override
  String get cloudIntervalWifi =>
      'Trên dữ liệu di động chờ Wi-Fi, trừ khi bật Dùng dữ liệu di động.';

  @override
  String get cloudLaunch => 'Mỗi lần mở app';

  @override
  String get cloudQuarter => '15 phút';

  @override
  String get cloudHour => '1 giờ';

  @override
  String get cloudSix => '6 giờ';

  @override
  String get cloudDay => '1 ngày';

  @override
  String get cloudWeek => '7 ngày';

  @override
  String get cloudDefault => 'Mặc định';

  @override
  String cloudRemoved(Object name) {
    return 'Đã xoá tài khoản · $name';
  }

  @override
  String cloudRemovedTap(Object name) {
    return '$name đã bị xoá';
  }

  @override
  String get cloudReAdd => 'Thêm lại';

  @override
  String get cloudSignIn => 'Đăng nhập';

  @override
  String get cloudNetwork => 'Cần mạng';

  @override
  String cloudGone(Object name) {
    return 'Không còn trên $name';
  }

  @override
  String cloudUnsupported(Object name) {
    return 'Bản này không hỗ trợ · $name';
  }

  @override
  String cloudUnsupportedTap(Object name) {
    return 'Bản Hilody này không hỗ trợ tài khoản “$name”.';
  }

  @override
  String get cloudUnsupportedKind =>
      'Bản Hilody này không hỗ trợ loại tài khoản này.';

  @override
  String cloudNeedsProTap(Object name) {
    return 'Tài khoản “$name” cần Hilody Pro.';
  }

  @override
  String get cloudTags => 'Chưa đọc tag';

  @override
  String get cloudTrackId => 'Mã bài';

  @override
  String cloudTagsHint(Object name) {
    return 'Tên bài lấy từ tên tệp. Nghệ sĩ, album, bìa và thời lượng có sau khi Hilody đọc tag của tệp trên $name.';
  }

  @override
  String cloudAccountCount(int n) {
    return '$n tài khoản';
  }

  @override
  String cloudSourceButton(String kind) {
    return 'Nguồn: $kind';
  }

  @override
  String cloudSearchHint(String account) {
    return 'Tìm trên $account';
  }

  @override
  String cloudSearchFolderHint(String folder) {
    return 'Tìm trong $folder';
  }

  @override
  String cloudSearchFolderTitle(String folder) {
    return 'Trong $folder';
  }

  @override
  String get cloudSearchNoAnswerTitle => 'Chưa hỏi được máy chủ';

  @override
  String get cloudSearchNoAnswerMessage => 'Đây là những gì đã biết.';

  @override
  String get cloudSearchClear => 'Xoá chữ';

  @override
  String cloudAccountButtonLabel(String kind, String account) {
    return 'Tài khoản $kind: đang xem $account. Đổi tài khoản';
  }

  @override
  String cloudAccountSheetTitle(String kind) {
    return 'Tài khoản $kind';
  }

  @override
  String cloudManageAccounts(int n) {
    return 'Quản lý tài khoản ($n)';
  }

  @override
  String get cloudFolderKeepTooMany =>
      'Thư mục có hơn 1.000 bài. Hãy thêm vào thư viện rồi giữ từ đó.';

  @override
  String get cloudFolderKeepTooManyFolders =>
      'Thư mục có quá nhiều thư mục con. Hãy thêm vào thư viện rồi giữ từ đó.';

  @override
  String get cloudKeepReading => 'Đang đọc danh sách bài…';

  @override
  String get cloudOfflineTitle => 'Không có mạng.';

  @override
  String get cloudOfflineMessage =>
      'Đám mây cần mạng. Nhạc trong máy vẫn nghe được ở Thư viện.';

  @override
  String cloudAccountNeedsLoginTitle(String account) {
    return '$account cần đăng nhập lại.';
  }

  @override
  String get cloudAccountNeedsLoginMessage =>
      'Server từ chối mật khẩu đã lưu (có thể bạn vừa đổi mật khẩu).';

  @override
  String cloudAccountUnreachableTitle(String account) {
    return 'Không kết nối được $account.';
  }

  @override
  String get cloudAccountUnreachableMessage =>
      'Kiểm tra server đang chạy và máy này cùng mạng với nó.';

  @override
  String cloudNoAnswerTitle(String source) {
    return '$source chưa trả lời.';
  }

  @override
  String get cloudNoAnswerMessage => 'App sẽ tự thử lại.';

  @override
  String cloudServerBusyTitle(String account) {
    return '$account đang bận';
  }

  @override
  String get cloudServerBusyLibraryMessage =>
      'Server đang quét thư viện của nó. Bài mới thêm trên server có thể chưa hiện.';

  @override
  String get cloudServerBusyFolderMessage =>
      'Server đang quét thư viện của nó.';

  @override
  String get cloudTabNewest => 'Mới thêm';

  @override
  String cloudEmptyAlbums(String account) {
    return 'Chưa có album nào trên $account.';
  }

  @override
  String cloudEmptyArtists(String account) {
    return 'Chưa có nghệ sĩ nào trên $account.';
  }

  @override
  String cloudEmptyPlaylists(String account) {
    return 'Chưa có playlist nào trên $account.';
  }

  @override
  String cloudSearchEmptyTitle(String query) {
    return 'Không có kết quả cho “$query”.';
  }

  @override
  String cloudSearchEmptyMessage(String account) {
    return 'Đã tìm trên $account.';
  }

  @override
  String cloudFolderFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tệp',
    );
    return '$_temp0';
  }

  @override
  String get cloudFolderCountEmpty => 'Trống';

  @override
  String get cloudFolderEmpty => 'Thư mục này trống.';

  @override
  String get cloudFolderLoading => 'Đang tải thư mục';

  @override
  String cloudFolderLoadErrorDetail(String account) {
    return '$account không trả lời. Kiểm tra kết nối rồi thử lại.';
  }

  @override
  String get cloudSearchFoldersAndFiles => 'Thư mục và tệp';

  @override
  String get cloudFolderMenuAdd => 'Thêm vào thư viện';

  @override
  String get cloudFolderMenuAddDesc => 'Quét thư mục này và mọi thư mục con';

  @override
  String get cloudFolderMenuRemove => 'Bỏ khỏi thư viện';

  @override
  String get cloudFolderMenuRemoveDesc => 'Tệp trên server không bị xoá';

  @override
  String cloudFolderAddedScanning(String name) {
    return 'Đã thêm “$name” vào Thư viện · đang quét';
  }

  @override
  String cloudFolderRemoveTitle(String name) {
    return 'Bỏ “$name” khỏi Thư viện?';
  }

  @override
  String get cloudFolderRemoveBody =>
      'Bài trong thư mục này rời thư viện. Bài đã ♥ hoặc trong playlist vẫn ở lại Thư viện. Lịch sử giữ tên bài.';

  @override
  String cloudFolderRemoveDetail(String account) {
    return 'Tệp trên $account không bị xoá; thư mục vẫn duyệt được ở Trực tuyến.';
  }

  @override
  String get cloudFolderRemoveConfirm => 'Bỏ thư mục';

  @override
  String cloudFolderRemoved(String name) {
    return 'Đã bỏ “$name” khỏi Thư viện';
  }

  @override
  String get cloudFolderUndoStale =>
      'Không thể hoàn tác vì danh sách thư mục đã thay đổi';

  @override
  String get cloudWholeAccount => 'Cả tài khoản';

  @override
  String cloudLibraryEmpty(String kind) {
    return 'Chưa có thư mục nào trong Thư viện. Thêm ở đây, hoặc ⋮ › Thêm vào thư viện trên một thư mục ở trang $kind.';
  }

  @override
  String cloudFolderRemoveTooltip(String name) {
    return 'Bỏ khỏi Thư viện: $name';
  }

  @override
  String get cloudRootFolder => 'Thư mục gốc';

  @override
  String get cloudUnsupportedAccounts => 'Tài khoản không hỗ trợ';

  @override
  String get cloudUnsupportedAccount => 'Tài khoản không hỗ trợ';

  @override
  String get cloudUnsupportedListIntro =>
      'Bản Hilody này không hỗ trợ các loại tài khoản dưới đây. Bài của chúng vẫn được giữ.';

  @override
  String get cloudUnsupportedIntro =>
      'Bản Hilody này không hỗ trợ loại tài khoản này. Bài của nó vẫn được giữ. Thông tin đăng nhập còn trong máy cho tới khi bạn xoá tài khoản.';

  @override
  String cloudStoredKind(String kind) {
    return 'Loại: $kind';
  }

  @override
  String get cloudDeleting => 'Đang xoá…';

  @override
  String get cloudRetainedUnsupported =>
      'Bài đã ♥ hoặc trong playlist vẫn ở lại, mờ. Lịch sử giữ tên bài.';

  @override
  String cloudLockedTitle(String name) {
    return '$name cần Hilody Pro.';
  }

  @override
  String cloudLockedNoAccount(String name) {
    return 'Có Pro thì bạn nghe được nhạc từ $name. Đã có Pro: đăng nhập ở Cài đặt › Tài khoản.';
  }

  @override
  String cloudLockedMessage(String name) {
    return 'Đăng nhập Hilody ở Cài đặt › Tài khoản để dùng tiếp. Bài đã giữ còn nguyên trên máy, nhưng chưa nghe được. Tài khoản $name và bài trong Thư viện giữ nguyên.';
  }

  @override
  String cloudLockedOutTitle(String name) {
    return '$name cần Hilody Pro. Máy này đang không có Pro.';
  }

  @override
  String get cloudLockedLapsedTitle =>
      'Hilody chưa kiểm tra lại được Pro trong 30 ngày qua.';

  @override
  String get cloudLockedLapsedNoAccount =>
      'Nối mạng rồi mở lại Hilody để dùng tiếp.';

  @override
  String cloudLockedLapsedMessage(String name) {
    return 'Nối mạng rồi mở lại Hilody để dùng tiếp, không phải đăng nhập lại $name. Bài đã giữ trên máy vẫn nghe được. Tài khoản $name và bài trong Thư viện giữ nguyên.';
  }

  @override
  String get cloudPagingStalled => 'Danh sách còn nữa.';

  @override
  String get cloudPagingStalledEmpty =>
      'Chưa thấy gì, nhưng danh sách còn nữa.';

  @override
  String get cloudPagingReadMore => 'Tải tiếp';

  @override
  String get skinsStoreButton => 'Cửa hàng';

  @override
  String get skinsAddCardLabel => 'Thêm';

  @override
  String get skinsAddCardSemantics => 'Thêm skin từ Cửa hàng';

  @override
  String get skinsStateHasUpdate => 'Có bản mới';

  @override
  String get skinsStateShowingOnTrack => 'Đang hiện ở bài này';

  @override
  String get skinsStateUnreadable => 'Không đọc được';

  @override
  String get skinsRandomSwitchTitle => 'Đổi ngẫu nhiên theo từng bài';

  @override
  String get skinsRandomSwitchSubtitle => 'Mỗi bài hiện một skin khác.';

  @override
  String get skinsRandomSwitchSubtitleBuiltins =>
      'Mỗi bài hiện một kiểu khác, gồm cả kiểu có sẵn.';

  @override
  String get skinsRandomSwitchNeedTwo => 'Cần ít nhất 2 skin đã cài.';

  @override
  String get skinsRandomIncludeBuiltinsTitle => 'Gồm cả kiểu có sẵn';

  @override
  String get skinsRandomTurnedOffNeedTwo =>
      'Đã tắt đổi ngẫu nhiên vì còn dưới 2 skin đọc được.';

  @override
  String skinsSeekBarUsing(String style) {
    return 'Đang dùng $style.';
  }

  @override
  String skinsSeekBarUsingRandomOff(String style) {
    return 'Đang dùng $style. Đã tắt đổi ngẫu nhiên.';
  }

  @override
  String skinsSeekBarNoticeUnreadable(String skin) {
    return '$skin không đọc được nên đang dùng Vạch. Khi skin đọc lại được, thanh tua tự quay về $skin.';
  }

  @override
  String get skinsSeekBarFallbackPickerCaption =>
      'Khi bài chưa có dạng sóng, kiểu sóng (Vạch, Chấm, Đường, Phản chiếu và skin dựa trên chúng) được thay bằng kiểu này. Kiểu đang chọn không đổi.';

  @override
  String skinsSeekBarFallbackSub(String base) {
    return 'Skin · nền $base';
  }

  @override
  String get skinsSeekBarBaseScene => 'Cảnh';

  @override
  String get skinsSeekBarSceneNoTuning =>
      'Skin này vẽ bằng ảnh nên không có tuỳ chỉnh.';

  @override
  String skinsSeekBarSubline(String base) {
    return 'Skin · nền $base';
  }

  @override
  String skinsSeekBarSublineBy(String base, String author) {
    return 'Skin · nền $base · $author';
  }

  @override
  String skinsSeekBarResetTooltip(String style) {
    return 'Đặt lại $style về gốc của skin';
  }

  @override
  String skinsSeekBarResetDone(String style) {
    return 'Đã đặt $style về gốc của skin.';
  }

  @override
  String get skinsSeekBarColourOwn => 'Của skin';

  @override
  String get skinsSeekBarColourOwnDesc =>
      'Mục Màu ở cuối trang không đổi skin này.';

  @override
  String get skinsSeekBarRemove => 'Gỡ skin';

  @override
  String skinsSeekBarRemoveNamed(String style) {
    return 'Gỡ skin $style';
  }

  @override
  String skinsSeekBarUnreadableDialogTitle(String style) {
    return 'Không đọc được “$style”';
  }

  @override
  String get skinsSeekBarUnreadableClose => 'Đóng';

  @override
  String get skinsSeekBarUnreadableTitle => 'Không đọc được skin.';

  @override
  String get skinsSeekBarLockedImage => 'Ảnh của skin';

  @override
  String get skinsSeekBarLockedLottie => 'Lottie của skin';

  @override
  String get skinsSeekBarUnreadableBroken =>
      'skin.json hoặc ảnh của skin không đọc được.';

  @override
  String get skinsSeekBarUnreadablePackageMissing =>
      'Gói của skin không còn trên máy. Cài lại từ Cửa hàng skin.';

  @override
  String get skinsSeekBarUnreadableReinstall =>
      'Gói của skin không còn trên máy. Chọn lại tệp gói để cài.';

  @override
  String skinsSeekBarUnreadableHeld(String skin) {
    return 'Thanh tua đang dùng Vạch thay thế. Lựa chọn $skin vẫn được giữ: khi skin đọc lại được, thanh tua tự quay về.';
  }

  @override
  String get skinsSeekBarUnreadableNotUsable =>
      'Skin này chưa dùng được cho tới khi đọc lại được.';

  @override
  String get skinsStoreTitle => 'Cửa hàng skin';

  @override
  String get skinsSearchHint => 'Tìm tên, tác giả, repository';

  @override
  String get skinsSearchClear => 'Xoá';

  @override
  String get skinsFilterTooltip => 'Lọc';

  @override
  String get skinsFilterDiffersLabel => 'Lọc, đang lọc khác mặc định';

  @override
  String get skinsMenuTooltip => 'Tùy chọn khác';

  @override
  String get skinsMenuInstallFile => 'Cài từ tệp .zip…';

  @override
  String skinsSectionUpdates(int count) {
    return 'Cập nhật ($count)';
  }

  @override
  String skinsSectionInstalled(int count) {
    return 'Đã cài ($count)';
  }

  @override
  String skinsSectionNotInstalled(int count) {
    return 'Chưa cài ($count)';
  }

  @override
  String skinsUpdateAll(int count) {
    return 'Cập nhật tất cả ($count)';
  }

  @override
  String get skinsFooterNote =>
      'Skin chỉ là dữ liệu (skin.json và ảnh), không chạy mã. Ảnh ở danh sách lấy từ gói, app không vẽ.';

  @override
  String skinsFooterNewer(int count) {
    return '$count skin cần Hilody mới hơn';
  }

  @override
  String get skinsNoMatch => 'Không có skin khớp.';

  @override
  String get skinsLoadFailed => 'Không tải được danh sách skin.';

  @override
  String get skinsOfflineBanner => 'Không có mạng. Chỉ hiện skin đã cài.';

  @override
  String get skinsInUse => 'Đang dùng';

  @override
  String skinsFromRepo(String repo) {
    return 'Từ $repo';
  }

  @override
  String skinsCardUpdateTooltip(String name) {
    return 'Cập nhật $name';
  }

  @override
  String skinsCardRemoveTooltip(String name) {
    return 'Gỡ $name';
  }

  @override
  String skinsCardInstallTooltip(String name) {
    return 'Cài $name';
  }

  @override
  String skinsCardSemantics(String name, String state) {
    return '$name, $state. Xem thử';
  }

  @override
  String get skinsStateInstalled => 'Đã cài';

  @override
  String get skinsStateNotInstalled => 'Chưa cài';

  @override
  String get skinsStateUpdatable => 'Có bản cập nhật';

  @override
  String get skinsFilterGroupKind => 'Loại skin';

  @override
  String get skinsFilterKindSeekbar => 'Thanh tua';

  @override
  String skinsFilterShowing(int count) {
    return 'Hiện $count skin';
  }

  @override
  String get skinsFilterReset => 'Đặt lại';

  @override
  String get skinsNoRepoBody =>
      'Skin đến từ repository: danh sách skin do người làm skin đăng. Thêm repository bạn tin, hoặc thêm gợi ý dưới đây.';

  @override
  String get skinsPreviewTitle => 'Xem thử';

  @override
  String get skinsPreviewLoadFailed => 'Không tải được skin để xem thử.';

  @override
  String skinsPreviewFromFile(String file) {
    return 'Từ tệp $file';
  }

  @override
  String skinsPreviewMetaVersion(int version) {
    return 'bản $version';
  }

  @override
  String get skinsPreviewInstallAndUse => 'Cài và dùng';

  @override
  String get skinsPreviewLoading => 'Đang tải skin…';

  @override
  String get skinsPreviewInstalling => 'Đang cài…';

  @override
  String get skinsPreviewUse => 'Dùng';

  @override
  String skinsPreviewUpdateTo(int version) {
    return 'Cập nhật lên bản $version';
  }

  @override
  String get skinsPreviewUpdating => 'Đang cập nhật…';

  @override
  String get skinsPreviewInUse => 'Đang dùng';

  @override
  String get skinsPreviewThemeLabel => 'Theme xem thử';

  @override
  String get skinsPreviewThemeLight => 'Sáng';

  @override
  String get skinsPreviewThemeDark => 'Tối';

  @override
  String get skinsPreviewWaveLabel => 'Dạng sóng';

  @override
  String get skinsPreviewWaveYes => 'Có sóng';

  @override
  String get skinsPreviewWaveNo => 'Chưa có';

  @override
  String get skinsPreviewFullscreen => 'Xem toàn màn hình';

  @override
  String get skinsPreviewExitFullscreen => 'Thu nhỏ';

  @override
  String get skinsPreviewPrevTrack => 'Bài trước';

  @override
  String get skinsPreviewNextTrack => 'Bài mẫu khác';

  @override
  String skinsWarningsLine(int count) {
    return '$count giá trị sai trong skin.json';
  }

  @override
  String get skinsWarningsView => 'Xem';

  @override
  String get skinsWarningsIntro =>
      'App dùng giá trị thay thế ở từng dòng, skin vẫn xem thử và cài được.';

  @override
  String skinsWarningsMore(int count) {
    return 'và $count mục khác';
  }

  @override
  String skinsWarnMissing(String path, String fallback) {
    return '$path: thiếu giá trị, $fallback';
  }

  @override
  String skinsWarnEmpty(String path, String fallback) {
    return '$path: giá trị rỗng, $fallback';
  }

  @override
  String skinsWarnTruncated(String path, int length, int limit) {
    return '$path: dài $length ký tự, cắt còn $limit';
  }

  @override
  String skinsWarnWrongType(String path, String expected, String fallback) {
    return '$path: sai kiểu (cần $expected), $fallback';
  }

  @override
  String skinsWarnOutOfRange(
    String path,
    String min,
    String max,
    String fallback,
  ) {
    return '$path: vượt mức ($min–$max), $fallback';
  }

  @override
  String skinsWarnReversedRange(String path, String fallback) {
    return '$path: khoảng bị đảo ngược, $fallback';
  }

  @override
  String skinsWarnUnknownValue(String path, String fallback) {
    return '$path: không có giá trị này, $fallback';
  }

  @override
  String skinsWarnWrongCombination(String path) {
    return '$path: không dùng được với các khoá khác của skin này, bỏ phần này';
  }

  @override
  String skinsWarnLowContrast(String path, String fallback) {
    return '$path: chữ khó đọc, $fallback';
  }

  @override
  String skinsWarnInvalidColor(String path, String fallback) {
    return '$path: không phải mã màu, $fallback';
  }

  @override
  String skinsWarnInvalidPath(String path, String fallback) {
    return '$path: đường dẫn không hợp lệ, $fallback';
  }

  @override
  String skinsWarnDroppedPart(String path, String part) {
    return '$path: không hợp lệ, bỏ phần $part';
  }

  @override
  String skinsWarnUnsupportedPart(String path, String part) {
    return '$path: cần bản app mới, bỏ phần $part';
  }

  @override
  String skinsWarnPreviewNotFound(String path, String fallback) {
    return '$path: không có ảnh này trong gói, $fallback';
  }

  @override
  String skinsWarnPreviewTooLarge(String path, int limit, String fallback) {
    return '$path: ảnh quá $limit KB, $fallback';
  }

  @override
  String skinsWarnPreviewUnreadable(String path, String fallback) {
    return '$path: không đọc được ảnh preview, $fallback';
  }

  @override
  String skinsWarnPreviewInvalidFormat(String path, String fallback) {
    return '$path: không phải ảnh PNG/WebP hợp lệ, $fallback';
  }

  @override
  String skinsWarnPreviewAnimated(String path, String fallback) {
    return '$path: không hỗ trợ ảnh động làm preview, $fallback';
  }

  @override
  String skinsWarnPreviewWrongExtension(String path, String fallback) {
    return '$path: đuôi tệp không khớp định dạng ảnh, $fallback';
  }

  @override
  String skinsWarnPreviewDimTooLarge(
    String path,
    int width,
    int height,
    int limit,
    String fallback,
  ) {
    return '$path: cỡ ảnh $width×$height quá $limit px, $fallback';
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
    return '$path: cỡ ảnh $width×$height (nên là $expectedWidth×$expectedHeight), $fallback';
  }

  @override
  String get skinsWarnTypeString => 'chữ';

  @override
  String get skinsWarnTypeNumber => 'số';

  @override
  String get skinsWarnTypeInteger => 'số nguyên';

  @override
  String get skinsWarnTypeBoolean => 'đúng/sai';

  @override
  String get skinsWarnTypeObject => 'đối tượng';

  @override
  String get skinsWarnTypeNumberPair => 'cặp số';

  @override
  String get skinsWarnTypePreviewSpec => 'ảnh preview';

  @override
  String get skinsWarnTypePausedFrame => 'khung tạm dừng';

  @override
  String skinsWarnFallbackValue(String value) {
    return 'dùng $value';
  }

  @override
  String get skinsWarnFallbackEmpty => 'để trống';

  @override
  String get skinsWarnFallbackEmptyPreview => 'hiện ô trống';

  @override
  String get skinsWarnFallbackCenterCrop => 'cắt giữa cho vừa thẻ';

  @override
  String get skinsWarnFallbackDefault => 'dùng mặc định';

  @override
  String get skinsWarnFallbackDropped => 'bỏ phần này';

  @override
  String get skinsProblemTitle => 'Không cài được skin';

  @override
  String skinsProblemFileBody(String file) {
    return 'Tệp $file không phải skin hợp lệ.';
  }

  @override
  String skinsProblemSkinBody(String skin) {
    return '$skin không thể cài được.';
  }

  @override
  String skinsProblemNewerBody(String skin) {
    return '$skin cần Hilody bản mới hơn.';
  }

  @override
  String get skinsReasonMissingManifest => 'Trong tệp không có skin.json.';

  @override
  String skinsReasonDecodeFailed(String asset, String reason) {
    return 'Không giải mã được $asset ($reason).';
  }

  @override
  String get skinsReasonOtherOrigin =>
      'Skin này đã được cài từ nguồn khác. Gỡ bản hiện có trước khi cài.';

  @override
  String get skinsReasonSameVersion => 'Skin này đã được cài ở cùng phiên bản.';

  @override
  String get skinsReasonOlderVersion => 'Gói này cũ hơn bản đã cài.';

  @override
  String get skinsReasonFileReadFailed => 'Không đọc được tệp gói skin.';

  @override
  String get skinsReasonFileTooLarge => 'Tệp gói skin quá lớn (tối đa 1 MB).';

  @override
  String get skinsReasonFileTimedOut => 'Đọc tệp gói skin quá lâu.';

  @override
  String skinsMismatchBody(String skin, String repo) {
    return 'Gói $skin tải từ $repo không khớp với danh sách của repository.';
  }

  @override
  String get skinsMismatchFieldId => 'Mã skin (id)';

  @override
  String get skinsMismatchFieldSchema => 'Phiên bản định dạng (schema)';

  @override
  String get skinsMismatchFieldParts => 'Loại skin (parts)';

  @override
  String skinsUpdated(String name) {
    return 'Đã cập nhật $name.';
  }

  @override
  String skinsUpdateFailed(String name, String reason) {
    return 'Không cập nhật được $name: $reason';
  }

  @override
  String skinsUpdateAllDone(int count) {
    return 'Đã cập nhật $count skin.';
  }

  @override
  String skinsUpdateAllFailed(int count) {
    return '$count skin lỗi';
  }

  @override
  String skinsRemoveTitle(String name) {
    return 'Gỡ $name?';
  }

  @override
  String get skinsRemoveBody => 'Skin bị xoá khỏi máy.';

  @override
  String get skinsRemoveRandomOff =>
      'Đổi ngẫu nhiên sẽ tự tắt vì còn dưới 2 skin đọc được.';

  @override
  String get skinsRemoveConfirm => 'Gỡ';

  @override
  String skinsRemoved(String name) {
    return 'Đã gỡ $name.';
  }

  @override
  String skinsRemovedNote(String name, String note) {
    return 'Đã gỡ $name. $note';
  }

  @override
  String skinsRemoveFailed(String name) {
    return 'Không gỡ được $name.';
  }

  @override
  String get skinsReposFooter =>
      'Trang dùng chung với Kho plugin. Gỡ một repository thì plugin và skin đã cài từ đó vẫn giữ, nhưng không nhận cập nhật nữa.';

  @override
  String get skinsPreviewExport => 'Xuất ảnh xem trước';

  @override
  String skinsPreviewExportSaved(String name) {
    return 'Đã lưu $name';
  }

  @override
  String get skinsPreviewExportFailed => 'Không xuất được ảnh xem trước.';

  @override
  String skinsPreviewExportBrokenAsset(String asset) {
    return 'Skin này có tệp hỏng ($asset), không xuất được.';
  }

  @override
  String get skinsNoRepoWithSkins => 'Chưa có repository nào có skin';

  @override
  String get skinsNoRepoBodyAlone =>
      'Skin đến từ repository: danh sách skin do người làm skin đăng. Thêm repository bạn tin.';

  @override
  String skinsRemoveLyrics(String style) {
    return 'Lời về $style.';
  }

  @override
  String get skinsRemoveBodyBoth =>
      'Skin bị xoá khỏi máy, cả lời và thanh tua.';

  @override
  String get skinsFilterKindLyrics => 'Lời';

  @override
  String get skinsStateWaiting => 'Không đọc được · đang chờ';

  @override
  String get skinsPreviewTextLabel => 'Lời mẫu';

  @override
  String get skinsPreviewTextOriginal => 'Lời gốc';

  @override
  String get skinsPreviewTextTranslated => 'Có dịch';

  @override
  String get skinsBothParts => 'Lời + thanh tua';

  @override
  String get skinsPreviewUseSet => 'Dùng cả bộ';

  @override
  String get skinsPreviewInstallAndUseSet => 'Cài và dùng cả bộ';

  @override
  String get skinsPreviewSetInUse => 'Đang dùng cả bộ';

  @override
  String get skinsPreviewOnlyLyrics => 'Chỉ lời';

  @override
  String get skinsPreviewOnlySeekbar => 'Chỉ thanh tua';

  @override
  String get skinsPreviewLyricsInUse => 'Đang dùng phần lời.';

  @override
  String get skinsPreviewSeekbarInUse => 'Đang dùng phần thanh tua.';

  @override
  String skinsUsingSet(String name) {
    return 'Đang dùng cả bộ “$name”.';
  }

  @override
  String skinsUsingSetRandomOff(String name) {
    return 'Đang dùng cả bộ “$name”. Đã tắt đổi ngẫu nhiên.';
  }

  @override
  String skinsUsingLyricsOfSet(String name) {
    return 'Đang dùng lời của “$name”.';
  }

  @override
  String skinsUsingSeekbarOfSet(String name) {
    return 'Đang dùng thanh tua của “$name”.';
  }

  @override
  String skinsUsingSeekbarOfSetRandomOff(String name) {
    return 'Đang dùng thanh tua của “$name”. Đã tắt đổi ngẫu nhiên.';
  }
}
