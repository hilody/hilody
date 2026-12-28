import 'package:flutter/foundation.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The words of these pages, in Vietnamese and English. `**bold**` and
/// `` `code` `` are drawn by the pages.
class BotStrings {
  const BotStrings({required this.vietnamese, this.desktop = false});

  factory BotStrings.of(BuildContext context) => BotStrings(
    vietnamese: Localizations.localeOf(context).languageCode == 'vi',
    desktop: FormFactor.of(context) == FormFactor.desktop,
  );

  final bool vietnamese;

  /// A mouse clicks, a finger taps.
  final bool desktop;

  String _(String vi, String en) => vietnamese ? vi : en;
  String get _tap => desktop ? _('Bấm', 'Click') : _('Chạm', 'Tap');

  String get bot => _('Bot Telegram', 'Telegram bot');
  String get addAccount => _('Thêm tài khoản', 'Add account');
  String get signInAgain => _('Đăng nhập lại', 'Sign in again');
  String get retry => _('Thử lại', 'Retry');
  String retryIn(String time) => _('Thử lại sau $time', 'Retry in $time');
  String get done => _('Xong', 'Done');
  String get cancel => _('Huỷ', 'Cancel');
  String get show => _('Hiện', 'Show');
  String get hide => _('Ẩn', 'Hide');

  List<String> get facts => [
    _(
      'Hilody chỉ thấy các kênh bạn thêm bot vào và bài gửi cho bot.',
      'Hilody only sees the channels you add the bot to and what is sent to the bot.',
    ),
    _('Không cần số điện thoại.', 'No phone number needed.'),
    _('Không cần mật khẩu Telegram.', 'No Telegram password needed.'),
  ];

  /// For the source's `unreachableText`: there is no server of the user's.
  String get unreachable => _(
    'Không kết nối được Telegram. Kiểm tra mạng của máy này.',
    "Can't reach Telegram. Check this device's network.",
  );
  String get viaApi =>
      _('Kết nối qua Telegram API.', 'Connects through the Telegram API.');
  String get viewSource => _('Xem mã nguồn', 'View source');
  String get codeKept => _(
    'Mã chỉ dùng một lần để đăng nhập, Hilody không giữ lại. Phiên nằm trong kho khoá của máy này.',
    'The code is used once to sign in and Hilody does not keep it. The session stays in the keyring of this device.',
  );

  // The step line.
  String stepLabel(int n, int of, String title) =>
      _('Bước $n trên $of, $title', 'Step $n of $of, $title');
  String stepDone(String title) =>
      _('$title, đã xong, mở lại', '$title, done, open again');
  String get makeTitle => _('Tạo bot', 'Create a bot');
  String get makeAgain => _('Xem lại cách tạo', 'See how again');
  List<String> get makeSteps => [
    _(
      '$_tap nút bên dưới. Telegram mở **@BotFather**, nơi tạo bot.',
      '$_tap the button below. Telegram opens **@BotFather**, where bots are made.',
    ),
    _(
      'Gửi `/newbot`. Chữ này thường có sẵn trong ô.',
      'Send `/newbot`. It is usually typed already.',
    ),
    _(
      '@BotFather hỏi tên hai lần, trả lời như dưới đây.',
      '@BotFather asks for a name twice. Answer as below.',
    ),
  ];
  String get firstAskTitle =>
      _('Hỏi lần 1, tên hiển thị', 'Question 1, display name');
  String firstAsk(String name) => _(
    'Đặt gì cũng được, đổi sau được. Gợi ý: `$name`',
    'Anything you like, and you can change it later. Suggested: `$name`',
  );
  String get secondAskTitle => _('Hỏi lần 2, username', 'Question 2, username');
  String secondAsk(String name) => _(
    'Không được trùng ai và phải kết thúc bằng `bot`. **Chép, dán rồi gửi**: `$name`',
    'It must not be taken and must end in `bot`. **Copy, paste and send**: `$name`',
  );
  String get copyDisplayName => _('Chép tên hiển thị', 'Copy display name');
  String get copyUsername => _('Chép username', 'Copy username');
  String copied(String text) => _('Đã chép $text', 'Copied $text');
  String get nameTaken =>
      _('@BotFather báo đã có người dùng?', '@BotFather says it is taken?');
  String get otherName => _('Tên khác', 'New name');
  String get otherNameFull => _('Đổi username khác', 'Get another username');
  String get copyAndOpen =>
      _('Chép tên và mở @BotFather', 'Copy name, open @BotFather');
  String get haveCode => _('Đã có mã bot', 'I have a bot code');

  String get codeTitle => _('Dán mã', 'Paste the code');
  String get codeCaption => _(
    'Chép dòng mã @BotFather gửi, dán vào đây.',
    'Copy the code line @BotFather sends and paste it here.',
  );
  String connectedAs(String bot) =>
      _('Đã kết nối với $bot', 'Connected to $bot');
  String inUse(String bot) => _(
    'Đang dùng $bot. Dán mã khác để đổi sang bot kia.',
    'Using $bot. Paste another code to switch to that bot.',
  );
  String get codeLooks => _(
    '@BotFather gửi lại một tin có dòng mã, trông như thế này:',
    '@BotFather replies with a code line that looks like this:',
  );
  String get codeSample =>
      _('000000:MA-MAU-KHONG-DUNG-DUOC', '000000:SAMPLE-CODE-DOES-NOT-WORK');
  String get codeTapCopies => _(
    '**$_tap vào dòng đó** là chép xong. Rồi quay lại đây.',
    '**$_tap that line** to copy it. Then come back here.',
  );
  String get codeField => _('Mã bot', 'Bot code');
  String get ownBot => _(
    'Tạo bot riêng cho Hilody, đừng dùng bot đang làm việc khác.',
    'Make a bot just for Hilody, not one that already does something else.',
  );
  String get pasteCode => _('Dán mã', 'Paste code');
  String get pasteCodeAgain => _('Dán lại mã', 'Paste again');
  String get connect => _('Kết nối', 'Connect');
  String get checking => _('Đang kiểm tra…', 'Checking…');
  String get openBotFather => _('Mở @BotFather', 'Open @BotFather');
  String get reloginIntro => _(
    'Hilody không giữ mã bot, nên cần dán lại. Mở @BotFather, gửi `/mybots`, chọn bot rồi lấy mã. Bài trong Thư viện giữ nguyên.',
    'Hilody does not keep the bot code, so paste it again. Open @BotFather, send `/mybots`, pick the bot and take its code. The songs in your Library stay.',
  );

  String get wrongCode => _(
    'Mã bot không đúng. Chép lại cả dòng từ @BotFather.',
    'Wrong bot code. Copy the whole line from @BotFather again.',
  );
  String get expiredCode => _(
    'Mã bot này đã hết hạn. Lấy mã mới ở @BotFather.',
    'This bot code has expired. Get a new one from @BotFather.',
  );
  String get floodSignInTitle =>
      _('Telegram tạm giới hạn đăng nhập', 'Telegram is limiting sign-ins');
  String get floodSignIn => _(
    'Đã có quá nhiều lần thử. Hilody không rút ngắn được thời gian này.',
    'There were too many tries. Hilody cannot shorten the wait.',
  );
  String get floodTitle =>
      _('Telegram tạm giới hạn bot này', 'Telegram is limiting this bot');
  String get floodBody => _(
    'Hilody thử lại được khi hết giờ chờ.',
    'Hilody can try again when the wait is over.',
  );
  String get offlineTitle =>
      _('Không kết nối được Telegram', 'Cannot reach Telegram');
  String get offlineBody => _(
    'Kiểm tra mạng rồi thử lại. Mạng bạn đang dùng cũng có thể đang chặn Telegram.',
    'Check the network and try again. Your network may also be blocking Telegram.',
  );
  String get oldTitle =>
      _('Cần bản Hilody mới hơn', 'A newer Hilody is needed');
  String get oldBody => _(
    'Telegram không còn cho bản này đăng nhập. Cập nhật Hilody rồi thử lại.',
    'Telegram no longer lets this version sign in. Update Hilody and try again.',
  );
  String get authTitle => _('Cần đăng nhập lại', 'Sign in again');
  String get authBody => _(
    'Dán lại mã của bot để dùng tiếp. Bài trong Thư viện còn nguyên.',
    'Paste the code of the bot again to go on. The songs in your Library stay.',
  );
  String get unknownTitle => _(
    'Telegram không nhận yêu cầu này',
    'Telegram did not take this request',
  );
  String get unknownBody =>
      _('Thử lại sau ít phút.', 'Try again in a few minutes.');
  String get otherBotTitle => _('Đây là bot khác', 'This is another bot');
  String otherBot(String name, String handle) => _(
    'Bạn đang đăng nhập lại cho “$name” ($handle). Dán mã của đúng bot đó. Muốn dùng bot kia thì thêm nó thành tài khoản mới.',
    'You are signing in again to “$name” ($handle). Paste the code of that bot. To use the other one, add it as a new account.',
  );
  String get keyringTitle =>
      _('Không mở được kho khoá của máy', 'Cannot open the device keyring');
  String get keyringBody => defaultTargetPlatform == TargetPlatform.linux
      ? _(
          'Hilody chỉ cất phiên của bot trong kho khoá, không cất ra tệp. Mở khoá GNOME Keyring hoặc KWallet (chưa có thì cài), rồi thử lại.',
          'Hilody keeps the bot session in the keyring only, never in a file. Unlock GNOME Keyring or KWallet (install one if missing) and try again.',
        )
      : _(
          'Hilody chỉ cất phiên của bot trong kho khoá, không cất ra tệp. Khởi động lại máy rồi thử lại.',
          'Hilody keeps the bot session in the keyring only, never in a file. Restart the device and try again.',
        );
  String get sessionLeft => _(
    'Có thể còn một phiên đăng nhập. Xem ở Telegram › Cài đặt › Thiết bị.',
    'A session may be left. Check Telegram › Settings › Devices.',
  );
  String get connected => _('Đã kết nối với bot', 'Connected to the bot');
  String already(String name) =>
      _('Bot này đã có: $name', 'This bot is already added: $name');
  String signedInAgain(String name) =>
      _('Đã đăng nhập lại “$name”', 'Signed in to “$name” again');

  // The chat with the bot.
  String get chatTitle => _('Gửi nhạc cho bot', 'Send music to the bot');
  String get chatStepTitle =>
      _('Gửi nhạc cho bot, nếu muốn', 'Send music to the bot, optional');
  String get chatCaption => _(
    'Chuyển tiếp bài cho bot để nghe trong Hilody.',
    'Forward songs to the bot to play them in Hilody.',
  );
  String get chatLinked => _('Đã nối với bot', 'Chat with the bot linked');
  String chatStepLinked(String bot) => _(
    'Đã nối. Trong Telegram, gửi hoặc chuyển tiếp nhạc cho $bot.',
    'Linked. In Telegram, send or forward music to $bot.',
  );
  String get chatStepHow => _(
    'Mở bot, bấm **Start** ở cuối màn hình, rồi quay lại đây. Sau đó chuyển tiếp bài nào cho bot, bài đó hiện trong Hilody.',
    'Open the bot, press **Start** at the bottom, then come back. Any song you forward to the bot then shows in Hilody.',
  );
  List<String> chatSteps(String button) => [
    _(
      '$_tap **$button**. Telegram mở cuộc trò chuyện với bot.',
      '$_tap **$button**. Telegram opens the chat with the bot.',
    ),
    _('Bấm **Start** ở cuối màn hình.', 'Press **Start** at the bottom.'),
    _('Quay lại đây.', 'Come back here.'),
  ];
  String get openBot => _('Mở bot', 'Open bot');
  String get openBotAgain => _('Mở lại bot', 'Open again');
  String get copyLink => _('Chép link', 'Copy link');
  String get linkCopied => _('Đã chép link mở bot', 'Bot link copied');
  String get waitingStart =>
      _('Đang chờ bạn bấm Start…', 'Waiting for you to press Start…');
  String get noStartTitle => _('Chưa thấy bạn bấm Start', 'No Start seen yet');
  String get noStartBody => _(
    'Mở bot bằng nút ở đây rồi bấm Start. Nếu đã bấm Start rồi, nhắn cho bot một tin bất kỳ.',
    'Open the bot with the button here and press Start. If you already did, send the bot any message.',
  );
  String get askTitle => _('Đây có phải bạn không?', 'Is this you?');
  String askBody(String who) => _(
    '$who vừa nhắn cho bot. Chỉ nhạc của người bạn chọn mới hiện trong Hilody.',
    '$who just wrote to the bot. Only music from the person you choose shows in Hilody.',
  );
  String get nameless => _('Một người không có tên', 'Someone without a name');
  String get noUsername => _('không có username', 'no username');
  String get itsMe => _('Đúng là tôi', 'Yes, it\'s me');
  String get notMe => _('Không phải tôi', 'Not me');
  String get chatDone => _('Đã nối với bot.', 'Chat with the bot linked.');
  String chatDoneBody(String bot, String folder) => _(
    'Trong Telegram, gửi hoặc chuyển tiếp nhạc cho $bot. Bài hiện ở “$folder”.',
    'In Telegram, send or forward music to $bot. It shows in “$folder”.',
  );
  String get chatPhoneHint => _(
    'Dùng Telegram trên điện thoại? Chép link, gửi sang điện thoại rồi mở ở đó.',
    'Telegram on your phone? Copy the link, send it to the phone and open it there.',
  );
  String get onlyYours => _(
    'Chỉ bài bạn gửi mới hiện. Người khác nhắn cho bot thì Hilody bỏ qua.',
    'Only what you send shows. Hilody ignores messages from others.',
  );

  // Adding a channel.
  String get addChannel => _('Thêm kênh', 'Add channel');
  String get channelStepTitle =>
      _('Nghe cả kênh, nếu muốn', 'Play a whole channel, optional');
  String get channelStepCaption => _(
    'Thêm bot vào kênh hoặc nhóm của bạn.',
    'Add the bot to your channel or group.',
  );
  String get channelStepBody => _(
    'Thêm bot vào kênh hoặc nhóm của bạn, Hilody đọc hết bài ở đó.',
    'Add the bot to your channel or group and Hilody reads all its songs.',
  );
  String get putBotTitle => _('Thêm bot vào kênh', 'Add the bot to a channel');
  String get putBotAgain => _('Xem lại cách thêm', 'See how again');
  List<String> get putBotSteps => [
    _(
      '$_tap nút bên dưới. Telegram mở danh sách kênh của bạn.',
      '$_tap a button below. Telegram opens the list of your channels.',
    ),
    _(
      'Chọn kênh rồi xác nhận. Bot chỉ vào đọc, không đăng, sửa hay xoá được gì.',
      'Pick a channel and confirm. The bot only reads; it cannot post, edit or delete.',
    ),
  ];
  String get putInChannel => _('Thêm bot vào kênh', 'Add to a channel');
  String get putInGroup => _('Thêm bot vào nhóm', 'Add to a group');
  String get alreadyIn => _('Bot đã ở trong đó', 'Bot is already in');
  String get emptyList => _(
    '**Danh sách trống?** Telegram chỉ hiện kênh và nhóm mà bạn được thêm quản trị viên. Với kênh khác, hãy chuyển tiếp bài cho bot.',
    '**Empty list?** Telegram only shows channels and groups where you may add admins. For other channels, forward songs to the bot.',
  );
  String get linkTitle => _('Dán link một bài', 'Paste a post link');
  String get linkCaption => _(
    'Để Hilody biết đó là kênh nào.',
    'So Hilody knows which channel it is.',
  );
  String get linkHow => _(
    'Trong Telegram, mở kênh, mở menu của **bài mới nhất**, chọn **Chép link**. Rồi quay lại đây.',
    'In Telegram, open the channel, open the menu of the **newest post** and choose **Copy Link**. Then come back.',
  );
  String get linkField =>
      _('Link một bài trong kênh', 'Link of a post in the channel');
  String get linkSample => 't.me/${_('ten_kenh_mau', 'sample_channel')}/123';
  String linkHelp(String sample) => _('Giống như $sample', 'Like $sample');
  String get pasteLink => _('Dán link', 'Paste link');
  String get pasteLinkAgain => _('Dán lại link', 'Paste again');
  String get checkAgain => _('Kiểm tra lại', 'Check again');
  String get openChannel => _('Mở kênh', 'Open channel');
  String get noCopyLink => _(
    'Không thấy Chép link? Đó là nhóm nhỏ kiểu cũ, Hilody chưa đọc được. Chuyển tiếp bài cho bot thay.',
    'No Copy Link? It is an old-style small group that Hilody cannot read yet. Forward songs to the bot instead.',
  );
  String get notMember =>
      _('Thêm bot vào kênh này trước.', 'Add the bot to this channel first.');
  String get inviteLink => _(
    'Đây là link mời. Hãy chép link của một bài trong kênh.',
    'This is an invite link. Copy the link of a post in the channel.',
  );
  String get basicGroup => _(
    'Nhóm nhỏ kiểu cũ chưa dùng được. Chuyển tiếp bài cho bot thay.',
    'Old-style small groups do not work yet. Forward songs to the bot instead.',
  );
  String get badLink => _(
    'Link này không đúng. Chép link của một bài trong kênh.',
    'This link is not right. Copy the link of a post in the channel.',
  );
  String get noSuchPost => _(
    'Không tìm thấy bài này. Chép link của bài mới nhất.',
    'No such post. Copy the link of the newest one.',
  );
  String get duplicate =>
      _('Kênh này đã có trong Hilody.', 'This channel is already in Hilody.');
  String added(String name) =>
      _('Đã thêm “$name” vào Thư viện', 'Added “$name” to the Library');
  String get addFailed => _(
    'Chưa thêm được vào Thư viện. Thử lại.',
    'Could not add to the Library. Try again.',
  );

  // Topics of a group.
  String get pickTopics => _('Chọn chủ đề', 'Pick topics');
  String readingGroup(int messages, int songs) => _(
    'Đang đọc nhóm · $messages tin, $songs bài',
    'Reading the group · $messages ${messages == 1 ? 'message' : 'messages'}, '
        '$songs ${songs == 1 ? 'song' : 'songs'}',
  );
  String get unread =>
      _('Chưa đọc xong nhóm này.', 'This group was not read to its end.');
  String get unreadBody =>
      _('Kiểm tra mạng rồi thử lại.', 'Check the network and try again.');
  String songCount(int n) => _('$n bài', n == 1 ? '1 song' : '$n songs');
  String get topicsIntro => _(
    'Mỗi chủ đề bạn chọn thành một mục riêng, như một kênh. Chủ đề không có nhạc thì không hiện.',
    'Each topic you pick becomes its own entry, like a channel. Topics without music are not listed.',
  );
  String get topics => _('Chủ đề', 'Topics');
  String get selectAll => _('Chọn tất cả', 'Select all');
  String get inLibrary => _('Đã trong Thư viện', 'In the Library');
  String get linkedTopic =>
      _('chủ đề của link bạn dán', 'the topic of your link');
  String get noTopics =>
      _('Nhóm này chưa có bài nào.', 'This group has no songs yet.');
  String get noTopicsBody => _(
    'Hilody chỉ hiện nhạc và tệp âm thanh, không hiện tin thoại và video.',
    'Hilody shows music and audio files only, not voice messages or videos.',
  );
  String picked(int n) =>
      n == 0 ? _('Chưa chọn', 'None picked') : _('Đã chọn $n', '$n picked');
  String addTopics(int n) => n == 0
      ? _('Thêm', 'Add')
      : _('Thêm $n chủ đề', n == 1 ? 'Add 1 topic' : 'Add $n topics');
  String addedTopics(int n) => _(
    'Đã thêm $n chủ đề vào Thư viện',
    n == 1 ? 'Added 1 topic to the Library' : 'Added $n topics to the Library',
  );

  // For the account page of the app.
  String get relinkTitle =>
      _('Chưa nối chat với bot', 'Chat with the bot not linked');
  String relinkBody(String folder) => _(
    '“$folder” không cập nhật cho tới khi bạn nối lại.',
    '“$folder” does not update until you link it again.',
  );
  String get relink => _('Nối lại', 'Link again');
  String removeTitle(String name) =>
      _('Bỏ “$name” khỏi Thư viện?', 'Remove “$name” from the Library?');
  String get removeBody => _(
    'Bài ở đây rời thư viện. Bài đã ♥ hoặc trong playlist vẫn ở lại. Lịch sử giữ tên bài.',
    'These songs leave the Library. Songs you ♥ or put in a playlist stay. History keeps their names.',
  );
  String get removeChannelNote => _(
    'Kênh trên Telegram không đổi, bot vẫn ở trong đó. Muốn nghe lại thì thêm lại bằng link một bài.',
    'The channel on Telegram does not change and the bot stays in it. To play it again, add it with a post link.',
  );
  String get removeChatNote => _(
    'Bài trong Telegram không đổi. Muốn nghe lại thì nối lại với bot.',
    'The songs in Telegram do not change. To play them again, link the bot again.',
  );
  String get remove => _('Bỏ khỏi thư viện', 'Remove');

  /// Under the counts in the dialog that deletes a bot account.
  String get deleteNote => _(
    'Bot vẫn còn trong Telegram. Muốn cắt hẳn, đổi mã ở @BotFather.',
    'The bot stays in Telegram. To cut it off, change its code in @BotFather.',
  );
  String deletedNotSignedOut(String name) => _(
    'Đã xoá “$name”. Chưa đăng xuất được bot khỏi Telegram: muốn cắt hẳn, đổi mã ở @BotFather.',
    'Deleted “$name”. The bot could not be signed out of Telegram: to cut it off, change its code in @BotFather.',
  );
}
