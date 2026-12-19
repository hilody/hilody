import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/library/ui/membership/membership_texts.dart';

void main() {
  final vi = AppLocalizationsVi();
  final en = AppLocalizationsEn();

  group('menu rows & subtitles', () {
    test('online-only and mixed subtitles match spec in vi and en', () {
      expect(onlineSongsSubtitle(vi, 1), '1 bài trực tuyến');
      expect(onlineSongsSubtitle(vi, 5), '5 bài trực tuyến');
      expect(onlineSongsSubtitle(en, 1), '1 online song');
      expect(onlineSongsSubtitle(en, 5), '5 online songs');

      expect(
        mixedHideSubtitle(vi, local: 1, remote: 1),
        '1 bài trong máy: giữ tệp · 1 bài trực tuyến: bỏ hẳn',
      );
      expect(
        mixedHideSubtitle(vi, local: 3, remote: 2),
        '3 bài trong máy: giữ tệp · 2 bài trực tuyến: bỏ hẳn',
      );
      expect(
        mixedHideSubtitle(en, local: 1, remote: 1),
        '1 local song: keep files · 1 online song: remove',
      );
      expect(
        mixedHideSubtitle(en, local: 5, remote: 5),
        '5 local songs: keep files · 5 online songs: remove',
      );
    });
  });

  group('removeFromLibraryDialogText — single song', () {
    test('none lost: no loss sentence and not destructive', () {
      final t = removeFromLibraryDialogText(
        vi,
        count: 1,
        favorites: 0,
        inPlaylists: 0,
        singleTitle: 'Blinding Lights',
      );
      expect(t.title, 'Bỏ khỏi thư viện?');
      expect(t.body, '“Blinding Lights” sẽ không còn trong Thư viện.');
      expect(t.loss, isNull);
      expect(t.hasLoss, isFalse);
      expect(t.confirmLabel, 'Bỏ khỏi thư viện');
    });

    test('favorites only, playlist only, and both', () {
      final favOnly = removeFromLibraryDialogText(
        vi,
        count: 1,
        favorites: 1,
        inPlaylists: 0,
        singleTitle: 'Blinding Lights',
      );
      expect(
        favOnly.loss,
        'Bài cũng bị bỏ khỏi Yêu thích, nhưng vẫn còn trong Lịch sử.',
      );
      expect(favOnly.hasLoss, isTrue);

      final plOnly = removeFromLibraryDialogText(
        vi,
        count: 1,
        favorites: 0,
        inPlaylists: 1,
        singleTitle: 'Blinding Lights',
      );
      expect(
        plOnly.loss,
        'Bài cũng bị bỏ khỏi playlist, nhưng vẫn còn trong Lịch sử.',
      );
      expect(plOnly.hasLoss, isTrue);

      final both = removeFromLibraryDialogText(
        vi,
        count: 1,
        favorites: 1,
        inPlaylists: 1,
        singleTitle: 'Blinding Lights',
      );
      expect(
        both.loss,
        'Bài cũng bị bỏ khỏi Yêu thích và playlist, nhưng vẫn còn trong Lịch sử.',
      );
      expect(both.hasLoss, isTrue);
    });

    test('long title stays unchanged without truncation', () {
      final longTitle = 'A' * 180;
      final t = removeFromLibraryDialogText(
        vi,
        count: 1,
        favorites: 0,
        inPlaylists: 0,
        singleTitle: longTitle,
      );
      expect(t.body, '“$longTitle” sẽ không còn trong Thư viện.');
      expect(
        removeFromLibraryDoneText(vi, count: 1, singleTitle: longTitle),
        'Đã bỏ “$longTitle” khỏi thư viện',
      );
    });
  });

  group('removeFromLibraryDialogText — many songs', () {
    test('group name vs selection body in vi', () {
      final group = removeFromLibraryDialogText(
        vi,
        count: 8,
        favorites: 2,
        inPlaylists: 3,
        groupName: 'After Hours',
      );
      expect(group.title, 'Bỏ 8 bài khỏi thư viện?');
      expect(
        group.body,
        '8 bài của “After Hours” sẽ không còn trong Thư viện.',
      );
      expect(
        group.loss,
        '2 bài cũng bị bỏ khỏi Yêu thích, 3 bài bị bỏ khỏi playlist; các bài vẫn còn trong Lịch sử.',
      );
      expect(group.confirmLabel, 'Bỏ 8 bài');
      expect(group.hasLoss, isTrue);

      final sel = removeFromLibraryDialogText(
        vi,
        count: 4,
        favorites: 0,
        inPlaylists: 0,
      );
      expect(sel.title, 'Bỏ 4 bài khỏi thư viện?');
      expect(sel.body, '4 bài sẽ không còn trong Thư viện.');
      expect(sel.loss, isNull);
      expect(sel.hasLoss, isFalse);
      expect(sel.confirmLabel, 'Bỏ 4 bài');
    });

    test('many loss variants: favorite only and playlist only', () {
      final favOnly = removeFromLibraryDialogText(
        vi,
        count: 5,
        favorites: 2,
        inPlaylists: 0,
        groupName: 'After Hours',
      );
      expect(
        favOnly.loss,
        '2 bài cũng bị bỏ khỏi Yêu thích; các bài vẫn còn trong Lịch sử.',
      );

      final plOnly = removeFromLibraryDialogText(
        vi,
        count: 5,
        favorites: 0,
        inPlaylists: 3,
        groupName: 'After Hours',
      );
      expect(
        plOnly.loss,
        '3 bài cũng bị bỏ khỏi playlist; các bài vẫn còn trong Lịch sử.',
      );
    });

    test('en plurals for 1 and 5', () {
      final oneSel = removeFromLibraryDialogText(
        en,
        count: 1,
        favorites: 1,
        inPlaylists: 1,
      );
      expect(oneSel.title, 'Remove 1 song from library?');
      expect(oneSel.body, '1 song will no longer be in your library.');
      expect(oneSel.confirmLabel, 'Remove 1 song');
      expect(
        oneSel.loss,
        '1 song will also be removed from Favorites, 1 song from playlists; they stay in History.',
      );

      final oneFav = removeFromLibraryDialogText(
        en,
        count: 1,
        favorites: 1,
        inPlaylists: 0,
        groupName: 'After Hours',
      );
      expect(
        oneFav.body,
        '1 song from “After Hours” will no longer be in your library.',
      );
      expect(
        oneFav.loss,
        '1 song will also be removed from Favorites; it stays in History.',
      );

      final onePl = removeFromLibraryDialogText(
        en,
        count: 1,
        favorites: 0,
        inPlaylists: 1,
      );
      expect(
        onePl.loss,
        '1 song will also be removed from playlists; it stays in History.',
      );

      final five = removeFromLibraryDialogText(
        en,
        count: 5,
        favorites: 5,
        inPlaylists: 5,
        groupName: 'After Hours',
      );
      expect(five.title, 'Remove 5 songs from library?');
      expect(
        five.body,
        '5 songs from “After Hours” will no longer be in your library.',
      );
      expect(five.confirmLabel, 'Remove 5 songs');
      expect(
        five.loss,
        '5 songs will also be removed from Favorites, 5 songs from playlists; they stay in History.',
      );

      final fiveFav = removeFromLibraryDialogText(
        en,
        count: 5,
        favorites: 5,
        inPlaylists: 0,
      );
      expect(
        fiveFav.loss,
        '5 songs will also be removed from Favorites; they stay in History.',
      );

      final fivePl = removeFromLibraryDialogText(
        en,
        count: 5,
        favorites: 0,
        inPlaylists: 5,
      );
      expect(
        fivePl.loss,
        '5 songs will also be removed from playlists; they stay in History.',
      );
    });
  });

  group('toasts', () {
    test('done texts for single and many in vi and en', () {
      expect(
        removeFromLibraryDoneText(vi, count: 1, singleTitle: 'Blinding Lights'),
        'Đã bỏ “Blinding Lights” khỏi thư viện',
      );
      expect(
        removeFromLibraryDoneText(vi, count: 3),
        'Đã bỏ 3 bài khỏi thư viện',
      );
      expect(
        removeFromLibraryDoneText(en, count: 1, singleTitle: 'Blinding Lights'),
        'Removed “Blinding Lights” from library',
      );
      expect(
        removeFromLibraryDoneText(en, count: 1),
        'Removed 1 song from library',
      );
      expect(
        removeFromLibraryDoneText(en, count: 5),
        'Removed 5 songs from library',
      );
    });
  });

  group('mixedHideDialogText', () {
    test('vi wording matches spec for none, fav only, pl only, both', () {
      final none = mixedHideDialogText(
        vi,
        local: 3,
        remote: 2,
        favorites: 0,
        inPlaylists: 0,
      );
      expect(none.title, 'Loại 5 bài khỏi thư viện?');
      expect(
        none.localBody,
        '3 bài trong máy vào Đã loại; tệp giữ nguyên, đưa lại được ở Cài đặt › Thư viện › Đã loại.',
      );
      expect(none.remoteBody, '2 bài trực tuyến bị bỏ khỏi Thư viện.');
      expect(none.hasLoss, isFalse);
      expect(none.confirmLabel, 'Loại 5 bài');

      final both = mixedHideDialogText(
        vi,
        local: 3,
        remote: 2,
        favorites: 1,
        inPlaylists: 2,
      );
      expect(
        both.remoteBody,
        '2 bài trực tuyến bị bỏ khỏi Thư viện. 1 bài cũng bị bỏ khỏi Yêu thích, 2 bài bị bỏ khỏi playlist.',
      );
      expect(both.hasLoss, isTrue);

      final favOnly = mixedHideDialogText(
        vi,
        local: 1,
        remote: 1,
        favorites: 1,
        inPlaylists: 0,
      );
      expect(
        favOnly.remoteBody,
        '1 bài trực tuyến bị bỏ khỏi Thư viện. 1 bài cũng bị bỏ khỏi Yêu thích.',
      );
      expect(favOnly.hasLoss, isTrue);

      final plOnly = mixedHideDialogText(
        vi,
        local: 1,
        remote: 2,
        favorites: 0,
        inPlaylists: 1,
      );
      expect(
        plOnly.remoteBody,
        '2 bài trực tuyến bị bỏ khỏi Thư viện. 1 bài cũng bị bỏ khỏi playlist.',
      );
      expect(plOnly.hasLoss, isTrue);
    });

    test('en plurals for 1 and 5', () {
      final oneEach = mixedHideDialogText(
        en,
        local: 1,
        remote: 1,
        favorites: 1,
        inPlaylists: 1,
      );
      expect(oneEach.title, 'Remove 2 songs from library?');
      expect(
        oneEach.localBody,
        '1 local song moves to Removed; the file stays on your device and can be restored in Settings › Library › Removed.',
      );
      expect(
        oneEach.remoteBody,
        '1 online song will be removed from your library. 1 song will also be removed from Favorites, 1 song from playlists.',
      );
      expect(oneEach.confirmLabel, 'Remove 2 songs');

      final fiveEach = mixedHideDialogText(
        en,
        local: 5,
        remote: 5,
        favorites: 5,
        inPlaylists: 5,
      );
      expect(fiveEach.title, 'Remove 10 songs from library?');
      expect(
        fiveEach.localBody,
        '5 local songs move to Removed; files stay on your device and can be restored in Settings › Library › Removed.',
      );
      expect(
        fiveEach.remoteBody,
        '5 online songs will be removed from your library. 5 songs will also be removed from Favorites, 5 songs from playlists.',
      );
      expect(fiveEach.confirmLabel, 'Remove 10 songs');
    });
  });

  group('savedHeld warnings', () {
    test(
      'single song with savedHeld: standalone vs merged with loss in vi and en',
      () {
        // No loss + savedHeld: standalone saved sentence, NOT destructive.
        final plainVi = removeFromLibraryDialogText(
          vi,
          count: 1,
          favorites: 0,
          inPlaylists: 0,
          savedHeld: 1,
          singleTitle: 'Bellyache',
        );
        expect(plainVi.loss, isNull);
        expect(
          plainVi.saved,
          'Bài cũng rời album / playlist đã lưu và không tự thêm lại.',
        );
        expect(
          plainVi.details,
          'Bài cũng rời album / playlist đã lưu và không tự thêm lại.',
        );
        expect(plainVi.hasLoss, isFalse);

        final plainEn = removeFromLibraryDialogText(
          en,
          count: 1,
          favorites: 0,
          inPlaylists: 0,
          savedHeld: 1,
          singleTitle: 'Bellyache',
        );
        expect(plainEn.loss, isNull);
        expect(
          plainEn.saved,
          'It also leaves the saved album or playlist and won’t be added back automatically.',
        );
        expect(plainEn.hasLoss, isFalse);

        // Loss + savedHeld: merged into one sentence (never two "Bài cũng…"), destructive.
        final bothVi = removeFromLibraryDialogText(
          vi,
          count: 1,
          favorites: 1,
          inPlaylists: 1,
          savedHeld: 1,
          singleTitle: 'Blinding Lights',
        );
        expect(
          bothVi.loss,
          'Bài cũng bị bỏ khỏi Yêu thích và playlist, nhưng vẫn còn trong Lịch sử, và rời album / playlist đã lưu (không tự thêm lại).',
        );
        expect(bothVi.saved, isNull);
        expect(bothVi.details, bothVi.loss);
        expect(bothVi.hasLoss, isTrue);

        final plOnlyVi = removeFromLibraryDialogText(
          vi,
          count: 1,
          favorites: 0,
          inPlaylists: 1,
          savedHeld: 1,
          singleTitle: 'Blinding Lights',
        );
        expect(
          plOnlyVi.loss,
          'Bài cũng bị bỏ khỏi playlist, nhưng vẫn còn trong Lịch sử, và rời album / playlist đã lưu (không tự thêm lại).',
        );
        expect(plOnlyVi.saved, isNull);
        expect(plOnlyVi.hasLoss, isTrue);

        final favOnlyVi = removeFromLibraryDialogText(
          vi,
          count: 1,
          favorites: 1,
          inPlaylists: 0,
          savedHeld: 1,
          singleTitle: 'Blinding Lights',
        );
        expect(
          favOnlyVi.loss,
          'Bài cũng bị bỏ khỏi Yêu thích, nhưng vẫn còn trong Lịch sử, và rời album / playlist đã lưu (không tự thêm lại).',
        );
        expect(favOnlyVi.saved, isNull);
        expect(favOnlyVi.hasLoss, isTrue);

        final bothEn = removeFromLibraryDialogText(
          en,
          count: 1,
          favorites: 1,
          inPlaylists: 1,
          savedHeld: 1,
          singleTitle: 'Blinding Lights',
        );
        expect(
          bothEn.loss,
          'It will also be removed from Favorites and playlists, but stays in History, and leaves the saved album or playlist (won’t be added back automatically).',
        );
        expect(bothEn.saved, isNull);
        expect(bothEn.hasLoss, isTrue);
      },
    );

    test(
      'many songs with savedHeld: standalone vs merged with loss in vi and en',
      () {
        // Standalone (no loss), NOT destructive.
        final plainVi = removeFromLibraryDialogText(
          vi,
          count: 8,
          favorites: 0,
          inPlaylists: 0,
          savedHeld: 8,
          groupName: 'After Hours',
        );
        expect(plainVi.loss, isNull);
        expect(
          plainVi.saved,
          '8 bài cũng rời album / playlist đã lưu và không tự thêm lại.',
        );
        expect(plainVi.details, plainVi.saved);
        expect(plainVi.hasLoss, isFalse);

        final oneEn = removeFromLibraryDialogText(
          en,
          count: 3,
          favorites: 0,
          inPlaylists: 0,
          savedHeld: 1,
        );
        expect(
          oneEn.saved,
          '1 song also leaves a saved album or playlist and won’t be added back automatically.',
        );
        expect(oneEn.hasLoss, isFalse);

        final eightEn = removeFromLibraryDialogText(
          en,
          count: 8,
          favorites: 0,
          inPlaylists: 0,
          savedHeld: 8,
          groupName: 'After Hours',
        );
        expect(
          eightEn.saved,
          '8 songs also leave saved albums or playlists and won’t be added back automatically.',
        );
        expect(eightEn.hasLoss, isFalse);

        // Merged with loss, destructive.
        final manyVi = removeFromLibraryDialogText(
          vi,
          count: 8,
          favorites: 2,
          inPlaylists: 3,
          savedHeld: 8,
          groupName: 'After Hours',
        );
        expect(
          manyVi.loss,
          '2 bài cũng bị bỏ khỏi Yêu thích, 3 bài bị bỏ khỏi playlist; các bài vẫn còn trong Lịch sử, và 8 bài rời album / playlist đã lưu (không tự thêm lại).',
        );
        expect(manyVi.saved, isNull);
        expect(manyVi.hasLoss, isTrue);

        final manyEn = removeFromLibraryDialogText(
          en,
          count: 8,
          favorites: 2,
          inPlaylists: 3,
          savedHeld: 8,
          groupName: 'After Hours',
        );
        expect(
          manyEn.loss,
          '2 songs will also be removed from Favorites, 3 songs from playlists; they stay in History, and 8 songs leave saved albums or playlists (won’t be added back automatically).',
        );
        expect(manyEn.saved, isNull);
        expect(manyEn.hasLoss, isTrue);

        final manyOneEn = removeFromLibraryDialogText(
          en,
          count: 3,
          favorites: 1,
          inPlaylists: 0,
          savedHeld: 1,
        );
        expect(
          manyOneEn.loss,
          '1 song will also be removed from Favorites; it stays in History, and 1 song leaves a saved album or playlist (won’t be added back automatically).',
        );
        expect(manyOneEn.hasLoss, isTrue);
      },
    );

    test('mixedHideDialogText with savedHeld in vi and en', () {
      // No loss + savedHeld: appended, NOT destructive.
      final plainVi = mixedHideDialogText(
        vi,
        local: 3,
        remote: 2,
        favorites: 0,
        inPlaylists: 0,
        savedHeld: 2,
      );
      expect(
        plainVi.remoteBody,
        '2 bài trực tuyến bị bỏ khỏi Thư viện. 2 bài cũng rời album / playlist đã lưu và không tự thêm lại.',
      );
      expect(plainVi.hasLoss, isFalse);

      final plainEn = mixedHideDialogText(
        en,
        local: 1,
        remote: 1,
        favorites: 0,
        inPlaylists: 0,
        savedHeld: 1,
      );
      expect(
        plainEn.remoteBody,
        '1 online song will be removed from your library. 1 song also leaves a saved album or playlist and won’t be added back automatically.',
      );
      expect(plainEn.hasLoss, isFalse);

      // Loss + savedHeld: merged into loss clause, destructive.
      final bothVi = mixedHideDialogText(
        vi,
        local: 3,
        remote: 2,
        favorites: 1,
        inPlaylists: 2,
        savedHeld: 2,
      );
      expect(
        bothVi.remoteBody,
        '2 bài trực tuyến bị bỏ khỏi Thư viện. 1 bài cũng bị bỏ khỏi Yêu thích, 2 bài bị bỏ khỏi playlist, và 2 bài rời album / playlist đã lưu (không tự thêm lại).',
      );
      expect(bothVi.hasLoss, isTrue);

      final bothEn = mixedHideDialogText(
        en,
        local: 3,
        remote: 2,
        favorites: 1,
        inPlaylists: 2,
        savedHeld: 2,
      );
      expect(
        bothEn.remoteBody,
        '2 online songs will be removed from your library. 1 song will also be removed from Favorites, 2 songs from playlists, and 2 songs leave saved albums or playlists (won’t be added back automatically).',
      );
      expect(bothEn.hasLoss, isTrue);
    });

    test('unfavoriteDialogText and unfavoriteCheckSubtitle with savedHeld', () {
      // Single: saved only (no playlist) -> standalone sentence, NOT destructive.
      final singleSavedVi = unfavoriteDialogText(
        vi,
        total: 1,
        remoteCount: 1,
        inPlaylists: 0,
        savedHeld: 1,
        singleTitle: 'Someone You Loved',
      );
      expect(
        singleSavedVi.checkSubtitle,
        'Bài cũng rời album / playlist đã lưu và không tự thêm lại.',
      );
      expect(singleSavedVi.destructiveWhenChecked, isFalse);

      // Single: playlist + saved -> merged sentence, destructive.
      final singleMergedVi = unfavoriteDialogText(
        vi,
        total: 1,
        remoteCount: 1,
        inPlaylists: 1,
        savedHeld: 1,
        singleTitle: 'Blinding Lights',
      );
      expect(
        singleMergedVi.checkSubtitle,
        'Bài cũng bị bỏ khỏi playlist, nhưng vẫn còn trong Lịch sử, và rời album / playlist đã lưu (không tự thêm lại).',
      );
      expect(singleMergedVi.destructiveWhenChecked, isTrue);

      final singleMergedEn = unfavoriteDialogText(
        en,
        total: 1,
        remoteCount: 1,
        inPlaylists: 1,
        savedHeld: 1,
        singleTitle: 'Blinding Lights',
      );
      expect(
        singleMergedEn.checkSubtitle,
        'It will also be removed from playlists, but stays in History, and leaves the saved album or playlist (won’t be added back automatically).',
      );
      expect(singleMergedEn.destructiveWhenChecked, isTrue);

      // Bulk / clear Favorites: saved only -> standalone many, NOT destructive.
      final bulkSavedVi = unfavoriteDialogText(
        vi,
        total: 4,
        remoteCount: 2,
        inPlaylists: 0,
        savedHeld: 2,
      );
      expect(
        bulkSavedVi.checkSubtitle,
        '2 bài cũng rời album / playlist đã lưu và không tự thêm lại.',
      );
      expect(bulkSavedVi.destructiveWhenChecked, isFalse);

      // Bulk / clear Favorites: playlist + saved -> merged many, destructive.
      final bulkMergedEn = unfavoriteCheckSubtitle(
        en,
        single: false,
        inPlaylists: 1,
        savedHeld: 2,
      );
      expect(
        bulkMergedEn,
        '1 song will also be removed from playlists; it stays in History, and 2 songs leave saved albums or playlists (won’t be added back automatically).',
      );
    });
  });

  group('saved item texts', () {
    test('unsaveDialogText in vi and en', () {
      final tVi = unsaveDialogText(vi, count: 5, name: 'After Hours');
      expect(tVi.title, 'Bỏ 5 bài khỏi thư viện?');
      expect(tVi.body, '5 bài của “After Hours” sẽ không còn trong Thư viện.');
      expect(
        tVi.details,
        'Bài đã ♥, trong playlist hoặc thêm riêng vẫn ở lại.',
      );
      expect(tVi.confirmLabel, 'Bỏ 5 bài');

      final noNote = unsaveDialogText(
        vi,
        count: 5,
        name: 'After Hours',
        showStayNote: false,
      );
      expect(noNote.details, isNull);

      final tEnOne = unsaveDialogText(en, count: 1, name: 'After Hours');
      expect(tEnOne.title, 'Remove 1 song from library?');
      expect(
        tEnOne.body,
        '1 song from “After Hours” will no longer be in your library.',
      );
      expect(
        tEnOne.details,
        'Songs you favorited, added to playlists, or added individually will stay.',
      );
      expect(tEnOne.confirmLabel, 'Remove 1 song');
    });

    test('saveItemToastText covers all new, some, none, paged, and capped', () {
      expect(
        saveItemToastText(vi, (added: 8, already: 0, capped: false)),
        'Đã thêm 8 bài vào thư viện',
      );
      expect(
        saveItemToastText(vi, (added: 5, already: 3, capped: false)),
        'Đã thêm 5 bài (3 bài đã có)',
      );
      expect(
        saveItemToastText(vi, (added: 0, already: 8, capped: false)),
        'Đã thêm vào thư viện',
      );
      expect(
        saveItemToastText(
          vi,
          (added: 350, already: 0, capped: false),
          name: "Today's Top Hits",
          paged: true,
        ),
        "Đã thêm 350 bài của “Today's Top Hits” vào thư viện",
      );
      expect(
        saveItemToastText(
          vi,
          (added: 1000, already: 0, capped: true),
          name: 'All Out 2010s',
          paged: true,
        ),
        'Đã thêm 1.000 bài đầu của “All Out 2010s” vào thư viện (tối đa 1.000 bài mỗi lần).',
      );
      expect(
        saveItemToastText(vi, (added: 1000, already: 0, capped: true)),
        'Đã thêm 1.000 bài vào thư viện (tối đa 1.000 bài mỗi lần).',
      );

      expect(
        saveItemToastText(en, (added: 1, already: 0, capped: false)),
        'Added 1 song to library',
      );
      expect(
        saveItemToastText(en, (added: 5, already: 3, capped: false)),
        'Added 5 songs (3 already in library)',
      );
      expect(
        saveItemToastText(en, (added: 0, already: 4, capped: false)),
        'Added to library',
      );
      expect(
        saveItemToastText(
          en,
          (added: 12, already: 0, capped: false),
          name: 'Hits',
          paged: true,
        ),
        'Added 12 songs from “Hits” to library',
      );
      expect(
        saveItemToastText(
          en,
          (added: 1000, already: 0, capped: true),
          name: 'All Out 2010s',
          paged: true,
        ),
        'Added the first 1,000 songs from “All Out 2010s” to library (up to 1,000 songs at a time).',
      );
    });
  });
}
