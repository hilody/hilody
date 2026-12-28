import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_telegram/hilody_telegram.dart';
import 'package:hilody_telegram/testing.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'shot_support.dart';
import 'support.dart';

const channel = (kind: TgChatKind.channel, id: 7);
const folder = 'c7';

/// A 1×1 PNG.
final pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// A file the fake serves [bytes] of.
TgFile file(FakeSponsoredApp app, int id, List<int> bytes) {
  final file = TgFile(
    chat: channel,
    message: id,
    documentId: id,
    size: bytes.length,
    mimeType: 'application/octet-stream',
  );
  app.telegram.post(file, bytes);
  return file;
}

TgSponsored ad(
  int id, {
  String title = 'Nhà tài trợ mẫu',
  String message = 'Đây là chữ ví dụ, không phải quảng cáo thật.',
  String url = 'https://example.com/a',
  List<TgTextLink> links = const [],
  TgFile? photo,
  TgAdMedia? media,
  int? color,
  int? accent,
  int? accentDark,
  bool recommended = false,
  bool canReport = true,
  String? info = 'Công ty Mẫu',
}) => TgSponsored(
  randomId: [id],
  url: url,
  title: title,
  message: message,
  buttonText: 'Xem thêm',
  links: links,
  photo: photo,
  media: media,
  color: color,
  accent: accent,
  accentDark: accentDark,
  recommended: recommended,
  canReport: canReport,
  sponsorInfo: info,
);

class FakeLogin implements StoredLogin {
  @override
  Future<Map<String, Object?>?> read() async => {'key': 'fake-account'};

  @override
  Future<void> write(Map<String, Object?> auth) async {}
}

class FakeSponsoredApp implements TelegramSponsoredApp {
  FakeSponsoredApp() {
    telegram.join(channel, 'Fake channel');
  }

  final telegram = FakeTelegram();
  final http = SourceHttpClient();
  late final source = TelegramSource(
    telegram.client,
    savedFolderName: () => 'Saved',
    now: () => TestWidgetsFlutterBinding.instance.clock.now(),
  );

  final opened = <Uri>[];
  Object? openError;

  /// The account the next openings hold; cancelling it drops it.
  var dropped = CancelToken();
  int held = 0;
  int released = 0;
  final providers = <StorageProvider>[];

  /// The player: what it was given, and how often it was mounted.
  SponsoredVideo? video;
  bool videoFails = false;

  void ads(List<TgSponsored> ads, {int? between, int? after}) =>
      telegram.ads[channel] = TgSponsoredPage(
        ads: ads,
        postsBetween: between,
        firstAfterPosts: after,
      );

  Iterable<TgSponsored> get viewed => telegram.viewed;

  @override
  Future<void> withAccount(
    String uid,
    Future<void> Function(StorageProvider provider, CancelToken dropped) body,
  ) async {
    final provider = source.open(
      CloudOpenRequest(
        http: http,
        accountUid: uid,
        login: FakeLogin(),
        loginGeneration: 'g1',
      ),
    );
    providers.add(provider);
    held++;
    try {
      await body(provider, dropped);
    } finally {
      released++;
      if (provider case final ClosableProvider closable) {
        unawaited(closable.close());
      }
    }
  }

  @override
  Future<void> openLink(Uri url) async {
    if (openError case final error?) throw error;
    opened.add(url);
  }

  @override
  Widget videoPlayer(BuildContext context, SponsoredVideo video) {
    this.video = video;
    return _Player(video, fails: videoFails);
  }
}

class _Player extends StatefulWidget {
  const _Player(this.video, {required this.fails});
  final SponsoredVideo video;
  final bool fails;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> {
  @override
  void initState() {
    super.initState();
    if (widget.fails) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.video.failed(),
      );
    }
  }

  @override
  Widget build(BuildContext context) => const Text('PLAYER');
}

/// What the app's folder page does with the rows: songs, newest first, with the
/// rows of the feed between them.
class ChannelList extends StatelessWidget {
  const ChannelList({
    super.key,
    required this.feed,
    this.songs = 0,
    this.controller,
    this.covered = 0,
    this.before = 0,
  });

  final SponsoredFeed feed;
  final int songs;
  final ScrollController? controller;

  /// What a floating player takes of the bottom.
  final double covered;

  /// Height above the first row.
  final double before;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(padding: EdgeInsets.only(bottom: covered)),
    child: Scaffold(
      body: ListenableBuilder(
        listenable: feed,
        builder: (context, _) {
          final rows = feed.inserts(songs: songs);
          return ListView(
            controller: controller,
            padding: EdgeInsets.zero,
            children: [
              SizedBox(height: before),
              for (var i = 0; i <= songs; i++) ...[
                for (final row in rows)
                  if (row.beforeSong == i)
                    KeyedSubtree(
                      key: row.key,
                      child: Builder(builder: row.builder),
                    ),
                if (i < songs) SizedBox(height: 64, child: Text('song $i')),
              ],
              const SizedBox(height: 1200),
            ],
          );
        },
      ),
    ),
  );
}

Future<SponsoredFeed> showAds(
  WidgetTester tester,
  FakeSponsoredApp app, {
  Size size = phone,
  double text = 1,
  Brightness brightness = Brightness.light,
  int songs = 0,
  ScrollController? controller,
  double covered = 0,
  double before = 0,
}) async {
  final feed = SponsoredFeed(app, 'uid1', folder);
  addTearDown(() {
    if (!feed.disposed) feed.dispose();
  });
  await show(
    tester,
    RepaintBoundary(
      key: shotKey,
      child: ChannelList(
        feed: feed,
        songs: songs,
        controller: controller,
        covered: covered,
        before: before,
      ),
    ),
    size: size,
    text: text,
    brightness: brightness,
  );
  await settle(tester);
  return feed;
}

/// The whole screen, so that sheets, dialogs and pages above are in it.
Future<void> shotScreen(WidgetTester tester, String name) async {
  final out = shotsOut;
  if (out == null) return;
  final view = tester.binding.renderViews.single;
  await tester.runAsync(() async {
    // The layer the view paints to, in the pixels of the test screen.
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & view.size);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

/// Every fake connection closes, so that no timer outlives the test.
Future<void> done(WidgetTester tester, SponsoredFeed feed) async {
  await tester.pumpWidget(const SizedBox());
  if (!feed.disposed) feed.dispose();
  await tester.pump(const Duration(minutes: 30));
}
