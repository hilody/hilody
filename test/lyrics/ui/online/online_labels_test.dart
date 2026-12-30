import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/library/ui/covers/source_mark.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/lyrics/domain/online/online_rows.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/ui/lyrics_labels.dart';
import 'package:hilody/src/lyrics/ui/online/online_labels.dart';
import 'package:hilody/src/lyrics/ui/online/online_row_info.dart';
import 'package:hilody/src/lyrics/ui/online/online_source_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyrics_ui_host.dart' show syncedLyrics;
import 'online_ui_overrides.dart';

final _en = AppLocalizationsEn();
final _vi = AppLocalizationsVi();

OnlineRowInfo _info({
  OnlineHow how = OnlineHow.auto,
  LyricsKind kind = LyricsKind.synced,
  bool instrumental = false,
  bool selected = true,
  Duration? duration = const Duration(minutes: 4, seconds: 12),
}) => OnlineRowInfo(
  providerId: 'netease',
  providerName: 'NetEase',
  how: how,
  selected: selected,
  kind: kind,
  instrumental: instrumental,
  duration: duration,
);

void main() {
  group('onlineRowSubtitle', () {
    test('Vietnamese, exactly as the mockup words it', () {
      expect(
        onlineRowSubtitle(_vi, _info(), removed: false),
        'NetEase · Đồng bộ · 4:12 · tự tìm',
      );
      expect(
        onlineRowSubtitle(
          _vi,
          _info(how: OnlineHow.kept, kind: LyricsKind.plain),
          removed: false,
        ),
        'NetEase · Thường · 4:12 · đã giữ',
      );
      expect(
        onlineRowSubtitle(_vi, _info(how: OnlineHow.kept), removed: true),
        'NetEase · plugin đã gỡ · Đồng bộ · 4:12 · đã giữ',
      );
    });

    test('a kept copy that does not show is not called kept', () {
      expect(
        onlineRowSubtitle(
          _vi,
          _info(how: OnlineHow.kept, selected: false),
          removed: false,
        ),
        'NetEase · Đồng bộ · 4:12',
      );
    });

    test('no duration, seconds are padded, instrumental has no kind', () {
      expect(
        onlineRowSubtitle(_en, _info(duration: null), removed: false),
        'NetEase · Synced · found automatically',
      );
      expect(
        onlineRowSubtitle(
          _en,
          _info(duration: const Duration(minutes: 3, seconds: 5)),
          removed: false,
        ),
        'NetEase · Synced · 3:05 · found automatically',
      );
      expect(
        onlineRowSubtitle(_en, _info(instrumental: true), removed: false),
        'NetEase · Instrumental · 4:12 · found automatically',
      );
    });
  });

  group('karaoke: the text has word times', () {
    OnlinePick pick(String synced) => OnlinePick(
      providerId: 'netease',
      providerName: 'NetEase',
      remoteId: 'r1',
      text: parseOnlineText(synced: synced),
    );
    const words = '[00:01.00]<00:01.00>hel <00:01.50>lo<00:02.00>';
    const broken =
        '[00:05.00]<00:09.00>a <00:01.00>b<00:10.00>\n'
        '[00:11.00]<00:15.00>c <00:12.00>d<00:16.00>';

    test('the kept copy and the lyrics shown from it', () {
      for (final (text, label) in [(words, 'Karaoke'), (broken, 'Đồng bộ')]) {
        final kept = onlineRowInfoOf(const LyricsNone(), pick(text))!;
        expect(
          onlineRowSubtitle(_vi, kept, removed: false),
          'NetEase · $label',
        );
        final shown = LyricsShown(
          onlineLyricsOf(pick(text).text!, onlineLyrics().online!),
        );
        expect(lyricsLabelOf(_vi, shown), 'NetEase · $label');
      }
    });

    test('text that does not follow playback stays plain', () {
      expect(parseOnlineText(plain: words)!.kind, LyricsKind.plain);
    });
  });

  group('lyricsLabelOf', () {
    test('local lyrics keep their words', () {
      expect(
        lyricsLabelOf(_vi, LyricsShown(syncedLyrics(1))),
        'Lời trong tag · Đồng bộ',
      );
    });

    test('online lyrics: "<plugin> · Đồng bộ"', () {
      final online = LyricsShown(onlineLyrics());
      expect(lyricsLabelOf(_vi, online), 'NetEase · Đồng bộ');
      expect(
        lyricsLabelOf(_vi, LyricsShown(onlineLyrics(synced: false))),
        'NetEase · Thường',
      );
    });

    test('lookup states name themselves', () {
      expect(lyricsLabelOf(_vi, const LyricsSearching(1)), 'Đang tìm…');
      expect(
        lyricsLabelOf(
          _vi,
          const LyricsLookupFailed(reason: LookupFailReason.network, asked: 1),
        ),
        'Chưa tìm được lời',
      );
      expect(
        lyricsLabelOf(_vi, LyricsLookupPaused(DateTime(2030))),
        'Nguồn lời tạm dừng',
      );
      expect(lyricsLabelOf(_vi, const LyricsNone()), 'Không có lời');
    });
  });

  group('failure reasons', () {
    test('long and short texts per reason (Vietnamese)', () {
      expect(
        failReasonLong(_vi, LookupFailReason.network, 2),
        'Lỗi mạng khi tìm ở 2 nguồn',
      );
      expect(
        failReasonLong(_vi, LookupFailReason.needsConfig, 2),
        'Các nguồn cần cấu hình',
      );
      expect(
        failReasonLong(_vi, LookupFailReason.noAnswer, 2),
        'Nguồn lời không trả lời',
      );
      expect(failReasonShort(_vi, LookupFailReason.network), 'lỗi mạng');
    });
  });

  group('onlineRowInfoOf', () {
    test('shown online lyrics: selected, with their kind and duration', () {
      final info = onlineRowInfoOf(LyricsShown(onlineLyrics()), null)!;
      expect(info.selected, isTrue);
      expect(info.autoShown, isTrue);
      expect(info.keptShown, isFalse);
      expect(info.kind, LyricsKind.synced);
      expect(info.duration, const Duration(minutes: 4, seconds: 12));
    });

    test('a kept copy shown is "kept"', () {
      final info = onlineRowInfoOf(
        LyricsShown(onlineLyrics(how: OnlineHow.kept)),
        null,
      )!;
      expect(info.keptShown, isTrue);
      expect(info.autoShown, isFalse);
    });

    test('instrumental: selected, flagged', () {
      final info = onlineRowInfoOf(
        LyricsInstrumental(onlineLyrics().online!),
        null,
      )!;
      expect(info.selected, isTrue);
      expect(info.instrumental, isTrue);
    });

    test('off with an online copy available: offered, not selected', () {
      final info = onlineRowInfoOf(
        LyricsOff(onlineLyrics(how: OnlineHow.kept)),
        null,
      )!;
      expect(info.selected, isFalse);
      expect(info.how, OnlineHow.kept);
    });

    test('file lyrics shown beside a kept copy: the copy, not selected', () {
      final info = onlineRowInfoOf(
        LyricsShown(syncedLyrics(1)),
        keptPick(synced: false),
      )!;
      expect(info.selected, isFalse);
      expect(info.how, OnlineHow.kept);
      expect(info.kind, LyricsKind.plain);
    });

    test('nothing online: no row', () {
      expect(onlineRowInfoOf(LyricsShown(syncedLyrics(1)), null), isNull);
      expect(onlineRowInfoOf(const LyricsNone(), null), isNull);
      expect(onlineRowInfoOf(const LyricsLoading(), null), isNull);
    });
  });

  group('SourceMark.plugin', () {
    final png = Uint8List.fromList(const [1, 2, 3]);

    Future<void> pump(
      WidgetTester tester, {
      required String id,
      bool loaded = true,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: onlineUiOverrides(
            sources: [lyricsSource('netease')],
            icons: {'netease': png, 'zing': png},
            loaded: loaded,
          ),
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => SourceMark.plugin(
                  id,
                  'Name',
                  size: 24,
                  removed: ref.watch(onlineSourceRemovedProvider(id)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('an installed plugin shows its icon bytes', (tester) async {
      await pump(tester, id: 'netease');
      final avatar = tester.widget<KSourceAvatar>(find.byType(KSourceAvatar));
      expect(avatar.imageBytes, png);
      expect(avatar.removed, isFalse);
    });

    testWidgets('a removed plugin shows no icon even if one is cached', (
      tester,
    ) async {
      await pump(tester, id: 'zing');
      final avatar = tester.widget<KSourceAvatar>(find.byType(KSourceAvatar));
      expect(avatar.removed, isTrue);
      expect(avatar.imageBytes, isNull);
    });

    testWidgets('before the plugin list is known nothing is "removed"', (
      tester,
    ) async {
      await pump(tester, id: 'zing', loaded: false);
      expect(
        tester.widget<KSourceAvatar>(find.byType(KSourceAvatar)).removed,
        isFalse,
      );
    });
  });
}
