import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';
import 'package:hilody/src/playback/ui/track_block.dart';

import '../../support/blocked_source_support.dart';

void main() {
  final vi = AppLocalizationsVi();
  final en = AppLocalizationsEn();
  final song = onlineSong();

  TrackSource source(TrackSourceState state, [String? name = 'Audius']) =>
      (state: state, name: name);

  for (final (state, text, broken) in [
    (CloudAvailability.needsLogin, 'Cần đăng nhập lại · Nhà', true),
    (CloudAvailability.offline, 'Cần mạng · Nhà', false),
    (CloudAvailability.unreachable, 'Không kết nối được · Nhà', false),
    (CloudAvailability.gone, 'Không còn trên Nhà', true),
    (CloudAvailability.removed, 'Đã xoá tài khoản · Nhà', false),
  ]) {
    test('cloud line for ${state.name}', () {
      final block = trackBlockOf(
        vi,
        localSong(),
        null,
        cloud: (
          uid: 'u',
          kind: 'subsonic',
          name: 'Nhà',
          availability: state,
          block: null,
          refreshesSongs: false,
        ),
        open: (_, _, _) {},
        reAdd: (_, _) {},
      )!;
      expect(block.line, text);
      expect(block.broken, broken);
      expect(
        block.actionLabel,
        state == CloudAvailability.needsLogin
            ? 'Đăng nhập'
            : state == CloudAvailability.removed
            ? 'Thêm lại'
            : null,
      );
    });
  }
  TrackBlock cloudBlock(
    CloudAvailability availability, {
    CloudSourceBlock? block,
    bool refreshesSongs = false,
    AppLocalizations? l10n,
    void Function(TrackId, String)? retryGone,
  }) => trackBlockOf(
    l10n ?? vi,
    localSong(),
    null,
    cloud: (
      uid: 'u',
      kind: 'third-cloud',
      name: 'Nhà',
      availability: availability,
      block: block,
      refreshesSongs: refreshesSongs,
    ),
    open: (_, _, _) {},
    reAdd: (_, _) {},
    retryGone: retryGone,
  )!;

  const notRegistered = CloudSourceBlock.notRegistered;
  const locked = CloudSourceBlock.locked;
  for (final (state, why, line, message, action) in [
    (
      CloudAvailability.unusable,
      notRegistered,
      'Bản này không hỗ trợ · Nhà',
      'Bản Hilody này không hỗ trợ tài khoản “Nhà”.',
      null,
    ),
    (
      CloudAvailability.unusable,
      locked,
      'Cần Hilody Pro · Nhà',
      'Tài khoản “Nhà” cần Hilody Pro.',
      null,
    ),
    (
      CloudAvailability.removed,
      null,
      'Đã xoá tài khoản · Nhà',
      'Nhà đã bị xoá',
      'Thêm lại',
    ),
    (
      CloudAvailability.removed,
      notRegistered,
      'Đã xoá tài khoản · Nhà',
      'Bản Hilody này không hỗ trợ loại tài khoản này.',
      null,
    ),
    (
      CloudAvailability.removed,
      locked,
      'Đã xoá tài khoản · Nhà',
      'Nhà đã bị xoá',
      null,
    ),
  ]) {
    test('${state.name} with block ${why?.name}', () {
      final block = cloudBlock(state, block: why);
      expect((block.line, block.message), (line, message));
      expect(block.actionLabel, action);
      expect(block.action == null, action == null);
      expect(block.broken, isFalse);
      expect(block.blocksPlayback, isTrue);
    });
  }

  test('English words the blocked cloud states', () {
    final unknown = cloudBlock(
      CloudAvailability.unusable,
      block: notRegistered,
      l10n: en,
    );
    expect(
      (unknown.line, unknown.message),
      (
        'Not supported in this version · Nhà',
        'This version of Hilody doesn’t support the account “Nhà”.',
      ),
    );
    expect(
      cloudBlock(CloudAvailability.unusable, block: locked, l10n: en).message,
      'The account “Nhà” needs Hilody Pro.',
    );
    expect(
      cloudBlock(
        CloudAvailability.removed,
        block: notRegistered,
        l10n: en,
      ).message,
      'This version of Hilody doesn’t support this type of account.',
    );
  });

  test('a gone row is checked again only where songs can be refreshed', () {
    final asked = <String>[];
    void retry(TrackId id, String uid) => asked.add(uid);
    cloudBlock(
      CloudAvailability.gone,
      refreshesSongs: true,
      retryGone: retry,
    ).onBlockedTap!();
    expect(asked, ['u']);
    expect(
      cloudBlock(CloudAvailability.gone, retryGone: retry).onBlockedTap,
      isNull,
    );
  });

  group('trackBlockOf', () {
    test('a song that plays has no block', () {
      expect(
        trackBlockOf(vi, song, source(TrackSourceState.available)),
        isNull,
      );
    });

    test('a local song, or no answer yet, has none', () {
      final removed = source(TrackSourceState.removed);
      expect(trackBlockOf(vi, localSong(), removed), isNull);
      expect(trackBlockOf(vi, song, null), isNull);
    });

    test('removed: the plugin is gone, said the same for every plugin', () {
      final block = trackBlockOf(vi, song, source(TrackSourceState.removed))!;
      expect(block.line, 'Plugin đã gỡ · Audius');
      expect(block.broken, isTrue);
      expect(block.message, 'Plugin Audius đã gỡ.');
    });

    test('locked: only the source name, Pro is named on a tap', () {
      final block = trackBlockOf(
        vi,
        song,
        source(TrackSourceState.locked, 'ZingMP3'),
      )!;
      expect(block.line, 'ZingMP3');
      expect(block.broken, isFalse);
      expect(block.message, 'Bản Free dùng 2 nguồn nhạc. Pro không giới hạn.');
    });

    test('English words the same states', () {
      final removed = trackBlockOf(en, song, source(TrackSourceState.removed))!;
      expect(removed.line, 'Plugin removed · Audius');
      expect(removed.message, 'Plugin Audius was removed.');
      final locked = trackBlockOf(en, song, source(TrackSourceState.locked))!;
      expect(locked.line, 'Audius');
    });

    for (final name in [null, '']) {
      test('a plugin with no name still says the state (name: "$name")', () {
        final removed = trackBlockOf(
          vi,
          song,
          source(TrackSourceState.removed, name),
        )!;
        expect(removed.line, 'Plugin đã gỡ');
        expect(removed.message, 'Plugin đã gỡ.');
        final locked = trackBlockOf(
          vi,
          song,
          source(TrackSourceState.locked, name),
        )!;
        expect(locked.line, 'Không phát được');
        expect(removed.line + locked.line, isNot(contains('·')));
      });
    }
  });

  group('sourceNoteOf', () {
    test('a locked source says that the song cannot play', () {
      final locked = source(TrackSourceState.locked);
      expect(sourceNoteOf(vi, song, locked), 'Nguồn: Audius, không phát được');
      expect(sourceNoteOf(en, song, locked), "Source: Audius, can't play");
    });

    test('every online song names its source, also one that plays', () {
      expect(
        sourceNoteOf(vi, song, source(TrackSourceState.available)),
        'Nguồn: Audius',
      );
      expect(
        sourceNoteOf(vi, song, source(TrackSourceState.removed)),
        'Nguồn: Audius',
      );
    });

    test('no note for a local song or an unknown name', () {
      expect(
        sourceNoteOf(vi, localSong(), source(TrackSourceState.available)),
        isNull,
      );
      expect(
        sourceNoteOf(vi, song, source(TrackSourceState.available, null)),
        isNull,
      );
    });
  });

  test('blockedLine joins a time or a count with the state', () {
    final block = trackBlockOf(vi, song, source(TrackSourceState.removed))!;
    expect(blockedLine(block, '21:42'), '21:42 · Plugin đã gỡ · Audius');
    expect(blockedLine(block, null), 'Plugin đã gỡ · Audius');
    expect(blockedLine(block, ''), 'Plugin đã gỡ · Audius');
  });

  test('trackSourceOf reads only the song\'s own source', () {
    final sources = removedSources();
    expect(trackSourceOf(sources, localSong()), isNull);
    expect(trackSourceOf(sources, song), (
      state: TrackSourceState.removed,
      name: 'Audius',
    ));
    expect(trackSourceOf(sources, onlineSong(install: 'never-installed')), (
      state: TrackSourceState.removed,
      name: null,
    ));
  });

  test('every failure kind has its words and colour', () {
    final l = AppLocalizationsEn();
    for (final (kind, line, broken) in [
      (PlayFailureKind.fileMissing, l.playbackRowFileMissing, true),
      (PlayFailureKind.fileUnreadable, l.playbackRowFileUnreadable, true),
      (PlayFailureKind.gone, l.cloudGone('Audius'), true),
      (PlayFailureKind.restricted, 'Restricted by Audius', true),
      (PlayFailureKind.live, 'Live: can’t play yet', true),
      (PlayFailureKind.format, l.libraryRowCannotPlay, true),
      (PlayFailureKind.refused, l.libraryRowCannotPlay, true),
      (PlayFailureKind.busy, l.playbackRowSourceNoAnswer('Audius'), false),
      (PlayFailureKind.offline, '${l.cloudNetwork} · Audius', false),
      (PlayFailureKind.removedFromLibrary, 'Removed from the library', true),
      (PlayFailureKind.sourceRemoved, l.libraryRowPluginGone, true),
      (PlayFailureKind.sourceLocked, 'Audius', false),
      (PlayFailureKind.noPermission, 'No permission to read music', true),
      (
        PlayFailureKind.accountLocked,
        '${l.onlineSourcesLockedHint} · Audius',
        false,
      ),
      (PlayFailureKind.accountUnsupported, l.cloudUnsupported('Audius'), false),
    ]) {
      final block = failureBlock(l, PlayFailure(kind, sourceName: 'Audius'));
      expect((block.line, block.broken), (line, broken), reason: kind.name);
      expect(block.blocksPlayback, isFalse, reason: 'a tap tries again');
    }
  });

  testWidgets('one failure rebuilds only its row of fifty', (tester) async {
    final marks = StateProvider<Map<TrackId, PlayFailure>>((ref) => const {});
    final builds = List.filled(50, 0);
    final container = ProviderContainer(
      overrides: [playFailuresProvider.overrideWith((ref) => ref.watch(marks))],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              for (var i = 0; i < 50; i++)
                Consumer(
                  builder: (context, ref, _) {
                    builds[i]++;
                    watchTrackBlock(
                      ref,
                      AppLocalizationsEn(),
                      TrackInfo(
                        id: TrackId(i),
                        title: '$i',
                        status: TrackAvailability.present,
                        relPath: '$i',
                      ),
                      null,
                    );
                    return const SizedBox.shrink();
                  },
                ),
            ],
          ),
        ),
      ),
    );
    container.read(marks.notifier).state = {
      const TrackId(7): const PlayFailure(PlayFailureKind.fileMissing),
    };
    await tester.pump();
    expect(builds[7], 2);
    expect(builds.reduce((a, b) => a + b), 51);
  });
}
