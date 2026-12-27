import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/style/chat_look.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_look.dart';
import 'package:hilody/src/lyrics/ui/style/list_look.dart';
import 'package:hilody/src/lyrics/ui/style/lyrics_style_look.dart';
import 'package:hilody/src/lyrics/ui/style/route_look.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/viet_code_skin.dart';
import '../lyrics_ui_host.dart';

void main() {
  test('each style has a look of its own', () {
    expect(
      {
        for (final style in LyricsStyle.values)
          style: lyricsStyleLook(style, const []).runtimeType,
      },
      {
        LyricsStyle.list: ListLyricsLook,
        LyricsStyle.chat: ChatLyricsLook,
        LyricsStyle.route: RouteLyricsLook,
        LyricsStyle.dialog: DialogLyricsLook,
      },
    );
  });

  test('typed lines without a ground start as high as other rows', () {
    final look = lyricsStyleLook(
      LyricsStyle.list,
      const [],
      skin: vietCodeSkin,
    );
    expect(look.deckTop(true), 4);
    expect(look.deckTop(false), 8);
  });

  testWidgets('every change of style keys a new view', (tester) async {
    final host = LyricsUiHost(
      lyrics: LyricsShown(syncedLyrics(5)),
      line: 1,
      extra: [trackInfoProvider.overrideWith((ref, id) => Stream.value(null))],
    );
    await host.pump(tester, const LyricsBody(surface: KLyricsSurface.screen));
    final keys = <Object?>{};
    for (final style in LyricsStyle.values) {
      await host.container
          .read(lyricsStyleChoiceProvider.notifier)
          .set(BuiltinLyricsStyle(style));
      await tester.pump();
      keys.add(
        tester.widget<SyncedLyricsView>(find.byType(SyncedLyricsView)).key,
      );
    }
    expect(keys, hasLength(LyricsStyle.values.length));
  });
}
