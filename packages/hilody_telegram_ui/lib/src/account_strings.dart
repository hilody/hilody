import 'package:flutter/foundation.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'strings.dart';

/// The words of the pages of a Telegram account. What a bot page says in the
/// same words comes from [BotStrings].
class TelegramStrings extends BotStrings {
  const TelegramStrings({required super.vietnamese, super.desktop});

  factory TelegramStrings.of(BuildContext context) => TelegramStrings(
    vietnamese: Localizations.localeOf(context).languageCode == 'vi',
    desktop: FormFactor.of(context) == FormFactor.desktop,
  );

  String _(String vi, String en) => vietnamese ? vi : en;

  String get telegram => 'Telegram';
  String get about => _(
    'Telegram không có kiểu đăng nhập chỉ để nghe nhạc, nên kiểu này mở được cả tài khoản. Hilody chỉ đọc danh sách kênh và nhạc, không gửi tin, không xoá gì. Muốn hẹp hơn, hãy dùng Bot Telegram.',
    'Telegram has no sign-in just for music, so this one opens the whole account. Hilody only reads the list of channels and the music; it sends no message and deletes nothing. For less access, use the Telegram bot.',
  );
  String get sessionKept => _(
    'Phiên nằm trong kho khoá của máy này. Tắt phiên được bất cứ lúc nào ở Telegram › Cài đặt › Thiết bị.',
    'The session stays in the keyring of this device. You can end it at any time in Telegram › Settings › Devices.',
  );

  @override
  String get keyringBody => defaultTargetPlatform == TargetPlatform.linux
      ? _(
          'Hilody chỉ cất phiên Telegram trong kho khoá, không cất ra tệp. Mở khoá GNOME Keyring hoặc KWallet (chưa có thì cài), rồi thử lại.',
          'Hilody keeps the Telegram session in the keyring only, never in a file. Unlock GNOME Keyring or KWallet (install one if missing) and try again.',
        )
      : _(
          'Hilody chỉ cất phiên Telegram trong kho khoá, không cất ra tệp. Khởi động lại máy rồi thử lại.',
          'Hilody keeps the Telegram session in the keyring only, never in a file. Restart the device and try again.',
        );

  // Signing in again.
  String get oldSessionTitle => _(
    'Phiên cũ có thể còn trên Telegram',
    'The old session may still be on Telegram',
  );
  String get oldSessionBody => _(
    'Đăng nhập lại tạo một phiên mới. Xem Telegram › Cài đặt › Thiết bị và tắt phiên Hilody cũ nếu còn. Bài trong Thư viện giữ nguyên.',
    'Signing in again makes a new session. Check Telegram › Settings › Devices and end the old Hilody session if it is there. The songs in your Library stay.',
  );

  // The number.
  String get phoneField => _('Số điện thoại', 'Phone number');
  String get phoneHelp => _(
    'Gồm cả mã vùng, bắt đầu bằng dấu +. Hilody không lưu số này.',
    'With the country code, starting with +. Hilody does not keep this number.',
  );
  String get sendCode => _('Gửi mã', 'Send code');
  String get sending => _('Đang gửi…', 'Sending…');
  String get useQr => _('Dùng mã QR', 'Use a QR code');
  String get usePhone => _('Dùng số điện thoại', 'Use a phone number');
  String get phoneInvalid => _(
    'Số này không đúng. Kiểm tra mã vùng và số điện thoại.',
    'This number is not right. Check the country code and the number.',
  );
  String get phoneBanned => _(
    'Telegram đã cấm số này. Hilody không mở lại được.',
    'Telegram has banned this number. Hilody cannot undo that.',
  );
  String get noAccountTitle => _(
    'Số này chưa có tài khoản Telegram',
    'This number has no Telegram account',
  );
  String get noAccountBody => _(
    'Tạo tài khoản trong app Telegram trước.',
    'Make an account in the Telegram app first.',
  );

  // The code.
  /// Around the number, address or letter that is drawn bold.
  (String, String) get smsTo =>
      (_('Telegram đã gửi SMS tới ', 'Telegram sent an SMS to '), '.');
  (String, String) get callTo => (
    _('Telegram sẽ gọi tới ', 'Telegram will call '),
    _(' và đọc mã.', ' and read the code.'),
  );
  (String, String) get emailTo =>
      (_('Telegram đã gửi mã tới ', 'Telegram sent the code to '), '.');
  String get inApp => _(
    'Mở Telegram trên máy đang đăng nhập để lấy mã.',
    'Open Telegram on a signed-in device to get the code.',
  );
  String get onFragment => _(
    'Telegram đã gửi mã tới Fragment, nơi giữ số này.',
    'Telegram sent the code to Fragment, which holds this number.',
  );
  String get smsWord => _(
    'Telegram đã gửi SMS có một từ.',
    'Telegram sent an SMS with one word.',
  );
  String get smsPhrase => _(
    'Telegram đã gửi SMS có một câu.',
    'Telegram sent an SMS with a phrase.',
  );
  String get codeSent => _('Telegram đã gửi mã.', 'Telegram sent a code.');
  String get openFragment => _('Mở Fragment', 'Open Fragment');
  String get wordField => _('Từ trong tin nhắn', 'Word from the message');
  String get phraseField => _('Câu trong tin nhắn', 'Phrase from the message');
  String get plainCodeField => _('Mã', 'Code');
  String get anyCase =>
      _('Không phân biệt chữ hoa, chữ thường.', 'Capitals do not matter.');
  String digitsField(int n) => _('Mã $n số', '$n-digit code');
  String get noCodeHint => _(
    'Không nhận được mã? Nếu có máy đang đăng nhập Telegram, hãy dùng mã QR.',
    'No code? If a device is signed in to Telegram, use the QR code.',
  );
  String get changeNumber => _('Đổi số', 'Change number');
  String get resend => _('Gửi lại mã', 'Send again');
  String resendIn(String time) => _('Gửi lại mã sau $time', 'Again in $time');
  String get confirm => _('Xác nhận', 'Confirm');
  String get wrongLoginCode => _(
    'Mã không đúng. Kiểm tra rồi nhập lại.',
    'Wrong code. Check it and type it again.',
  );
  String get expiredResend => _(
    'Mã đã hết hạn. Gửi lại để lấy mã mới.',
    'This code has expired. Send again for a new one.',
  );
  String get expiredStartOver => _(
    'Mã đã hết hạn. Chọn Đổi số để lấy mã mới.',
    'This code has expired. Choose Change number for a new one.',
  );

  // The two-step password.
  String get passwordField => _('Mật khẩu hai lớp', 'Two-step password');
  String get passwordHelp => _(
    'Mật khẩu bạn tự đặt trong Telegram, không phải mã vừa nhận.',
    'The password you set in Telegram, not the code you just got.',
  );
  String get passwordHint => _('Gợi ý của bạn: ', 'Your hint: ');
  String get wrongPassword => _('Mật khẩu không đúng.', 'Wrong password.');
  String get passwordAgain =>
      _('Nhập lại mật khẩu.', 'Type the password again.');
  String get signIn => _('Đăng nhập', 'Sign in');
  String get forgot => _('Quên mật khẩu?', 'Forgot password?');
  String get forgotTitle =>
      _('Quên mật khẩu hai lớp?', 'Forgot the two-step password?');
  String get forgotBody => _(
    'Hilody không đặt lại được mật khẩu này. Trong app Telegram, vào Cài đặt › Quyền riêng tư và bảo mật › Xác minh hai bước, đặt lại mật khẩu, rồi quay lại đây.',
    'Hilody cannot reset this password. In the Telegram app go to Settings › Privacy and Security › Two-Step Verification, reset it, then come back.',
  );
  String get close => _('Đóng', 'Close');
  String get openTelegram => _('Mở Telegram', 'Open Telegram');
  String get tooManyTitle =>
      _('Nhập sai mật khẩu quá nhiều lần', 'Too many wrong passwords');
  String get tooManyBody => _(
    'Telegram tạm không nhận mật khẩu cho tài khoản này. Chờ một lúc rồi thử lại, hoặc đặt lại mật khẩu trong app Telegram.',
    'Telegram takes no password for this account for now. Wait a while and try again, or reset it in the Telegram app.',
  );

  // The QR code.
  String get qrLabel => _('Mã QR đăng nhập', 'Sign-in QR code');
  String get qrLoading => _('Đang lấy mã…', 'Getting a code…');
  String get qrRenews =>
      _('Mã tự đổi khi hết hạn', 'The code renews itself when it expires');
  String qrRenewsIn(int seconds) => _(
    'Mã tự đổi sau $seconds giây',
    'The code changes in $seconds ${seconds == 1 ? 'second' : 'seconds'}',
  );
  String get qrChanging => _('Đang đổi mã…', 'Changing the code…');
  String get qrScanned => _('Đã quét. Đang đăng nhập…', 'Scanned. Signing in…');
  String get qrFailed => _('Không lấy được mã.', 'Could not get a code.');
  String get qrNone => _('Chưa có mã.', 'No code yet.');
  List<String> get qrSteps => [
    _(
      'Mở app Telegram trên một máy khác đang đăng nhập.',
      'Open the Telegram app on another device that is signed in.',
    ),
    _(
      'Vào **Cài đặt › Thiết bị › Liên kết thiết bị**.',
      'Go to **Settings › Devices › Link Device**.',
    ),
    _('Hướng camera vào mã này.', 'Point the camera at this code.'),
  ];

  // Done in the Telegram app.
  String get payTitle => _(
    'Telegram đòi trả phí để gửi mã',
    'Telegram asks for payment to send a code',
  );
  String get payBody => _(
    'Khoản này do Telegram thu, không phải Hilody. Làm xong trong app Telegram rồi quay lại, hoặc đăng nhập bằng mã QR.',
    'Telegram charges this, not Hilody. Do it in the Telegram app and come back, or sign in with the QR code.',
  );
  String get emailTitle =>
      _('Telegram cần một email trước', 'Telegram needs an email first');
  String get emailBody => _(
    'Đặt email đăng nhập trong app Telegram, rồi quay lại đây. Hilody chưa đặt giúp được.',
    'Set a sign-in email in the Telegram app, then come back. Hilody cannot set it for you yet.',
  );

  // Strips.
  String get frozenTitle => _(
    'Telegram đã đóng băng tài khoản này',
    'Telegram has frozen this account',
  );
  String get frozenBody => _(
    'Mở app Telegram để xem lý do và gửi khiếu nại. Hilody không làm gì thêm được.',
    'Open the Telegram app to see why and to appeal. Hilody can do nothing more.',
  );
  String get otherAccountTitle =>
      _('Đây là tài khoản Telegram khác', 'This is another Telegram account');
  String otherAccountBody(String name) => _(
    'Bạn đang đăng nhập lại cho “$name”. Hilody đã đăng xuất phiên vừa tạo. Muốn dùng tài khoản kia thì thêm nó thành tài khoản mới.',
    'You are signing in again to “$name”. Hilody signed the new session out. To use the other account, add it as a new one.',
  );
  String unknownThen(String otherWay) => _(
    'Thử lại sau ít phút, hoặc $otherWay.',
    'Try again in a few minutes, or $otherWay.',
  );
  String get orQr => _('dùng mã QR', 'use the QR code');
  String get orPhone => _('dùng số điện thoại', 'use a phone number');
  String get notSavedTitle =>
      _('Chưa lưu được đăng nhập', 'The sign-in was not saved');
  String get notSavedBody => _(
    'Hilody chưa kiểm tra được phiên vừa tạo nên đã đăng xuất nó. Kiểm tra mạng rồi đăng nhập lại: cần nhập mã mới.',
    'Hilody could not check the new session, so it signed it out. Check the network and sign in again: a new code is needed.',
  );
  String get newCodeNeeded => _(
    'Phiên vừa tạo đã được đăng xuất, nên cần đăng nhập lại bằng mã mới.',
    'The new session was signed out, so sign in again with a new code.',
  );
  String get notKeptBody => _(
    'Có thể còn một phiên đăng nhập. Xem Telegram › Cài đặt › Thiết bị, rồi đăng nhập lại: cần nhập mã mới.',
    'A session may be left. Check Telegram › Settings › Devices, then sign in again: a new code is needed.',
  );

  // Done.
  String get signedIn => _('Đã đăng nhập Telegram', 'Signed in to Telegram');
  String accountThere(String name) =>
      _('Tài khoản này đã có: $name', 'This account is already added: $name');

  // Choosing what goes into the Library.
  String get addToLibrary => _('Thêm vào Thư viện', 'Add to Library');
  String get chooseIntro => _(
    'Hilody quét mọi bài trong kênh, nhóm bạn chọn. Kênh rất lớn thì lần quét đầu có thể lâu.',
    'Hilody scans every song in the channels and groups you pick. The first scan of a very large channel can take long.',
  );
  String get searchChats => _('Tìm kênh, nhóm', 'Search channels and groups');
  String get searchLoadedOnly =>
      _('Chỉ tìm trong phần đã tải.', 'Only what is loaded is searched.');
  String get noChatMatches =>
      _('Không có kênh nào khớp.', 'No channel matches.');
  String get noChats => _(
    'Tài khoản này chưa tham gia kênh hay nhóm nào. Tham gia trong app Telegram thì chúng hiện ở đây.',
    'This account has not joined any channel or group. Join one in the Telegram app and it shows here.',
  );
  String get loadingChats => _('Đang tải…', 'Loading…');
  String get chatsFailed => _(
    'Không tải được danh sách trò chuyện.',
    'Could not load the list of chats.',
  );
  String get moreFailed => _('Không tải thêm được.', 'Could not load more.');
  String get loadMore => _('Tải thêm', 'Load more');
  String get limitedTitle => _(
    'Telegram tạm giới hạn tài khoản này',
    'Telegram is limiting this account',
  );
  String get limitedBody => _(
    'Danh sách dừng ở phần đã tải. Hilody tự tải tiếp khi hết giờ chờ.',
    'The list stops at what is loaded. Hilody goes on by itself when the wait is over.',
  );
  String get skip => _('Bỏ qua', 'Skip');
  String addItems(int n) => n == 0
      ? _('Thêm', 'Add')
      : _('Thêm $n mục', n == 1 ? 'Add 1 item' : 'Add $n items');
  String addedSome(int n, int total) => _(
    'Mới thêm $n trên $total mục. Thử lại phần còn lại.',
    'Added $n of $total. Try the rest again.',
  );

  // For the account page of the app.
  String get needSignInBody => _(
    'Phiên trên máy này không còn dùng được. Bài trong Thư viện còn nguyên.',
    'The session on this device no longer works. The songs in your Library stay.',
  );
  String get keyringLockedBody => _(
    'Hilody chưa đọc được phiên đăng nhập nên chưa mở được kênh. Tài khoản và bài trong Thư viện còn nguyên. Kho khoá hỏng hẳn thì đăng nhập lại.',
    'Hilody cannot read the session, so it cannot open channels. The account and the songs in your Library stay. If the keyring is broken for good, sign in again.',
  );
  String get channelsStay => _(
    'Kênh, nhóm trên Telegram không đổi.',
    'Your channels and groups on Telegram do not change.',
  );
  String get stillBrowsable => _(
    'Bạn vẫn nghe được ở Trực tuyến.',
    'You can still play them under Online.',
  );
  String get deleteSignsOut => _(
    'Hilody đăng xuất khỏi Telegram trên máy này.',
    'Hilody signs out of Telegram on this device.',
  );
  String get deleteKeepsTelegram => _(
    'App Telegram, tin nhắn, kênh và nhóm của bạn không đổi.',
    'The Telegram app, your messages, channels and groups do not change.',
  );
  String accountNotSignedOut(String name) => _(
    'Đã xoá “$name”. Chưa đăng xuất được khỏi Telegram: tắt phiên Hilody ở Telegram › Cài đặt › Thiết bị.',
    'Deleted “$name”. Could not sign out of Telegram: end the Hilody session in Telegram › Settings › Devices.',
  );
}
