import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The words of the sponsored messages, in Vietnamese and English.
class SponsoredStrings {
  const SponsoredStrings({required this.vietnamese, this.desktop = false});

  factory SponsoredStrings.of(BuildContext context) => SponsoredStrings(
    vietnamese: Localizations.localeOf(context).languageCode == 'vi',
    desktop: FormFactor.of(context) == FormFactor.desktop,
  );

  final bool vietnamese;
  final bool desktop;

  String _(String vi, String en) => vietnamese ? vi : en;

  String get sponsored => _('Được tài trợ', 'Sponsored');
  String get recommended => _('Đề xuất', 'Recommended');
  String options(String label, String name) => _(
    'Tùy chọn của tin ${label.toLowerCase()}: $name',
    'Options of the ${label.toLowerCase()} message: $name',
  );
  String photoOpens(String name) =>
      _('Ảnh của $name. Mở liên kết', 'Picture of $name. Open link');
  String videoOpens(String name) =>
      _('Video của $name. Mở liên kết', 'Video of $name. Open link');
  String soundVideoOpens(String name) => _(
    'Video có tiếng của $name. Mở toàn màn hình',
    'Video with sound of $name. Open full screen',
  );
  String get video => 'Video';
  String get videoWithSound => _('Video có tiếng', 'Video with sound');
  String get fullScreen => _('Toàn màn hình', 'Full screen');
  String fullScreenOf(String name) => _(
    'Mở video của $name toàn màn hình',
    'Open the video of $name full screen',
  );
  String get closeVideo => _('Đóng video', 'Close video');

  String get openTitle => _('Mở liên kết này?', 'Open this link?');
  String get openBody => _(
    'Trình duyệt sẽ mở trang của nhà tài trợ:',
    'Your browser opens the page of the sponsor:',
  );
  String get open => _('Mở', 'Open');
  String get cancel => _('Huỷ', 'Cancel');
  String get close => _('Đóng', 'Close');
  String get openFailed =>
      _('Không mở được liên kết.', 'Could not open the link.');

  String get sponsorInfo => _('Thông tin nhà tài trợ', 'About the sponsor');
  String get report => _('Báo xấu…', 'Report…');
  String get reportDoneRow =>
      _('Đã báo xấu tin này', 'This message was reported');
  String get reported => _(
    'Đã báo xấu tin này cho Telegram',
    'This message was reported to Telegram',
  );
  String get adsHidden => _(
    'Telegram đã ẩn mọi tin tài trợ cho tài khoản này.',
    'Telegram hid all sponsored messages for this account.',
  );
  String get needsPremium => _(
    'Chỉ tài khoản Telegram Premium ẩn được mọi tin tài trợ.',
    'Only a Telegram Premium account can hide all sponsored messages.',
  );
  String get expired => _(
    'Tin này đã hết hạn nên không báo xấu được.',
    'This message has expired and cannot be reported.',
  );
  String get reportFailed => _(
    'Chưa gửi được báo xấu. Thử lại sau.',
    'The report was not sent. Try again later.',
  );
}
