import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';

void main() {
  final vi = lookupAppLocalizations(const Locale('vi'));
  final en = lookupAppLocalizations(const Locale('en'));

  test('counts above 999 group their digits by locale', () {
    expect(vi.librarySongCount(2400), '2.400 bài');
    expect(en.librarySongCount(2400), '2,400 songs');
    expect(vi.playlistTrackCount(12345), '12.345 bài');
    expect(en.playlistTrackCount(12345), '12,345 songs');
    expect(vi.historyHeroPlays(1000), '1.000 lượt nghe');
    expect(vi.savedQueueBar(1500), '1.500 bài, theo thứ tự đã phát');
  });

  test('playlist, queue, scan and settings counts group too', () {
    expect(vi.plAddAddedToOne(2400, 'Mix'), contains('2.400 bài'));
    expect(vi.plScreensEditBarLead(2400), '2.400 bài · Thứ tự playlist');
    expect(vi.playbackQueueRemovedMany(1200), 'Đã bỏ 1.200 bài');
    expect(vi.playbackQueuePanelShort(2400), '2.400 bài');
    expect(vi.scanSetupFolderSongs(1500), '1.500 bài');
    expect(en.playbackInfoPlays(1500), '1,500 plays');
  });

  test('counts below 1000 stay plain', () {
    expect(vi.librarySongCount(999), '999 bài');
    expect(en.librarySongCount(1), '1 song');
  });

  test('the queue position is grouped with and without a time left', () {
    final vi = lookupAppLocalizations(const Locale('vi'));
    expect(vi.playbackQueueMobileShort(1234, 2400), '1.234/2.400');
    expect(
      vi.playbackQueueMobileCounts(1234, 2400, '5 phút'),
      startsWith('1.234/2.400'),
    );
    expect(vi.playbackQueuePlayingAt(1234), contains('1.234'));
  });
}
