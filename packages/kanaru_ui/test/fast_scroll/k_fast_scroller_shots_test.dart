// Writes PNG pictures of KFastScroller states for the mockup self-check.
// Skipped unless SHOT_DIR is set (the skip keeps CI unaffected) (cwd must be packages/kanaru_ui so the
// bundled Nunito faces load):
//   SHOT_DIR=/some/dir flutter test test/fast_scroll/k_fast_scroller_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/nunito.dart';
import '../support/scaled_host.dart';

final String? _shotDir = Platform.environment['SHOT_DIR'];

const _songs = <(String, String)>[
  ('22', 'Taylor Swift'),
  ('7 Rings', 'Ariana Grande'),
  ('Believer', 'Imagine Dragons'),
  ('Blinding Lights', 'The Weeknd'),
  ('Closer', 'The Chainsmokers'),
  ('Dance Monkey', 'Tones and I'),
  ("Don't Start Now", 'Dua Lipa'),
  ('Happy', 'Pharrell Williams'),
  ('Hey Jude', 'The Beatles'),
  ('Levitating', 'Dua Lipa'),
  ('Love Story', 'Taylor Swift'),
  ('Memories', 'Maroon 5'),
  ('One Dance', 'Drake'),
  ('Paradise', 'Coldplay'),
  ('Payphone', 'Maroon 5'),
  ('Perfect', 'Ed Sheeran'),
  ('Photograph', 'Ed Sheeran'),
  ('Poker Face', 'Lady Gaga'),
  ('Positions', 'Ariana Grande'),
  ('Radioactive', 'Imagine Dragons'),
  ('Riptide', 'Vance Joy'),
  ('Rolling in the Deep', 'Adele'),
  ('Shake It Off', 'Taylor Swift'),
  ('Shape of You', 'Ed Sheeran'),
  ('Stay', 'The Kid LAROI'),
  ('Sunflower', 'Post Malone'),
  ('Thinking Out Loud', 'Ed Sheeran'),
  ('Uptown Funk', 'Mark Ronson'),
  ('Vampire', 'Olivia Rodrigo'),
  ('Watermelon Sugar', 'Harry Styles'),
  ('Yellow', 'Coldplay'),
  ('Yesterday', 'The Beatles'),
];

/// How a sort key cuts the 32 rows: labels with run lengths, plus the
/// trailing text of each row.
class _Sort {
  const _Sort(this.name, this.runs, this.alphabet, this.meta, this.subtitle);
  final String name;
  final List<(String, int)> runs;
  final bool alphabet;
  final String Function(int row) meta;
  final String subtitle;
}

_Sort _byTitle() {
  final runs = <(String, int)>[];
  for (final (t, _) in _songs) {
    final c = t[0].toUpperCase();
    final label = RegExp('[A-Z]').hasMatch(c) ? c : '#';
    if (runs.isNotEmpty && runs.last.$1 == label) {
      runs.last = (label, runs.last.$2 + 1);
    } else {
      runs.add((label, 1));
    }
  }
  return _Sort(
    'title',
    runs,
    true,
    (i) => '3:${((10 + i * 7) % 50).toString().padLeft(2, '0')}',
    'Sắp theo tên · 32 bài',
  );
}

const _added = _Sort(
  'added',
  [
    ('12/2026', 4), ('11/2026', 3), ('10/2026', 5), ('09/2026', 2), //
    ('08/2026', 4), ('07/2026', 3), ('06/2026', 3), ('05/2026', 4),
    ('04/2026', 2), ('03/2026', 2),
  ],
  false,
  _addedMeta,
  'Sắp theo ngày thêm · 32 bài',
);
String _addedMeta(int i) => '${28 - i % 28}/${12 - i ~/ 3}/2026';

const _plays = _Sort(
  'plays',
  [
    ('100+ lượt', 2), ('50–99 lượt', 4), ('10–49 lượt', 8), //
    ('1–9 lượt', 10), ('Chưa nghe', 8),
  ],
  false,
  _playsMeta,
  'Sắp theo lượt nghe · 32 bài',
);
String _playsMeta(int i) =>
    i < 24 ? '${(30 - i).clamp(1, 150)} lượt' : '0 lượt';

KFastScrollSections _sections(_Sort s) {
  final out = <KFastScrollSection>[];
  var at = 0;
  for (final (label, n) in s.runs) {
    out.add(KFastScrollSection(label: label, firstIndex: at, count: n));
    at += n;
  }
  return KFastScrollSections(sections: out, alphabet: s.alphabet);
}

Widget _row(int i, _Sort s) {
  final (title, artist) = _songs[i];
  return Builder(
    builder: (context) {
      final t = Theme.of(context);
      final scheme = t.colorScheme;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(
                  colors: [
                    HSLColor.fromAHSL(1, (i * 47) % 360, .4, .5).toColor(),
                    HSLColor.fromAHSL(
                      1,
                      (i * 47 + 40) % 360,
                      .45,
                      .3,
                    ).toColor(),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.titleSmall,
                  ),
                  Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              s.meta(i),
              style: t.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Page {
  _Page(this.scroll, this.key, this.sort);
  final ScrollController scroll;
  final GlobalKey key;
  final _Sort sort;
}

Future<_Page> _open(
  WidgetTester tester, {
  required Size size,
  required _Sort sort,
  Brightness brightness = Brightness.light,
  bool desktop = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  final target = KFastScrollTargetController();
  final key = GlobalKey();
  final sections = _sections(sort);
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: scaledHost(
        KFastScroller(
          controller: scroll,
          targets: [target],
          sections: sections,
          semanticLabel: 'Cuộn nhanh',
          jumpSheet: desktop
              ? null
              : KFastScrollSheetTexts(
                  title: 'Nhảy tới',
                  subtitle: sort.subtitle,
                  countLabel: (n) => '$n bài',
                ),
          // 32 rows of 64 dp are only 2.7 screens on the phone.
          minScreens: 2,
          onTypeAhead: (p) async {
            final i = _songs.indexWhere(
              (s) => s.$1.toLowerCase().startsWith(p.toLowerCase()),
            );
            return i < 0 ? null : i;
          },
          typeAheadTip: (p, found) =>
              found ? 'Nhảy tới tên: $p' : 'Không có tên bắt đầu bằng: $p',
          typeAheadIgnored: const {'m', '[', ']'},
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              KFastScrollTarget(
                controller: target,
                itemCount: _songs.length,
                itemExtent: 64,
                sliver: SliverFixedExtentList(
                  itemExtent: 64,
                  delegate: SliverChildBuilderDelegate(
                    (c, i) => _row(i, sort),
                    childCount: _songs.length,
                  ),
                ),
              ),
            ],
          ),
        ),
        brightness: brightness,
      ),
    ),
  );
  await tester.pump();
  return _Page(scroll, key, sort);
}

Future<void> _save(WidgetTester tester, _Page p, String name) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.runAsync(() async {
    final boundary =
        p.key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    File('$_shotDir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

Future<TestGesture> _holdMobileThumb(WidgetTester tester) async {
  final g = await tester.startGesture(
    tester.getCenter(byFastScrollSlider('Cuộn nhanh')),
  );
  await g.moveBy(const Offset(0, 20));
  await g.moveBy(const Offset(0, 20));
  await tester.pump(const Duration(milliseconds: 300));
  return g;
}

const _phone = Size(360, 760);
const _wide = Size(1300, 800);

void main() {
  setUpAll(() async {
    WidgetsApp.debugAllowBannerOverride = false;
    await loadBundledNunito();
  });

  for (final (tag, brightness) in [
    ('light', Brightness.light),
    ('dark', Brightness.dark),
  ]) {
    final dark = brightness == Brightness.dark;

    testWidgets('mobile $tag drag (title)', (tester) async {
      final handle = tester.ensureSemantics();
      final p = await _open(
        tester,
        size: _phone,
        sort: _byTitle(),
        brightness: brightness,
      );
      p.scroll.jumpTo(12 * 64.0);
      await tester.pump();
      final g = await _holdMobileThumb(tester);
      await _save(tester, p, 'app-mobile-$tag-drag-title');
      await g.up();
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }, skip: _shotDir == null);

    testWidgets('mobile $tag sheet (title)', (tester) async {
      final handle = tester.ensureSemantics();
      final p = await _open(
        tester,
        size: _phone,
        sort: _byTitle(),
        brightness: brightness,
      );
      p.scroll.jumpTo(12 * 64.0);
      await tester.pump();
      await tester.tapAt(tester.getCenter(byFastScrollSlider('Cuộn nhanh')));
      await tester.pumpAndSettle();
      await _save(tester, p, 'app-mobile-$tag-sheet-title');
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }, skip: _shotDir == null);

    if (dark) continue;

    testWidgets('mobile scroll (thumb at rest)', (tester) async {
      final p = await _open(tester, size: _phone, sort: _byTitle());
      p.scroll.jumpTo(12 * 64.0);
      await tester.pump();
      await _save(tester, p, 'app-mobile-light-scroll');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }, skip: _shotDir == null);

    testWidgets('mobile drag (added, long label)', (tester) async {
      final handle = tester.ensureSemantics();
      final p = await _open(tester, size: _phone, sort: _added);
      p.scroll.jumpTo(10 * 64.0);
      await tester.pump();
      final g = await _holdMobileThumb(tester);
      await _save(tester, p, 'app-mobile-light-drag-added');
      await g.up();
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }, skip: _shotDir == null);

    testWidgets('mobile sheet (plays)', (tester) async {
      final handle = tester.ensureSemantics();
      final p = await _open(tester, size: _phone, sort: _plays);
      p.scroll.jumpTo(18 * 64.0);
      await tester.pump();
      await tester.tapAt(tester.getCenter(byFastScrollSlider('Cuộn nhanh')));
      await tester.pumpAndSettle();
      await _save(tester, p, 'app-mobile-light-sheet-plays');
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }, skip: _shotDir == null);
  }

  for (final (tag, brightness) in [
    ('light', Brightness.light),
    ('dark', Brightness.dark),
  ]) {
    testWidgets('desktop $tag bar at rest', (tester) async {
      final p = await _open(
        tester,
        size: _wide,
        sort: _byTitle(),
        brightness: brightness,
        desktop: true,
      );
      await _save(tester, p, 'app-desktop-$tag-normal');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }, skip: _shotDir == null);

    testWidgets('desktop $tag drag', (tester) async {
      final p = await _open(
        tester,
        size: _wide,
        sort: _byTitle(),
        brightness: brightness,
        desktop: true,
      );
      final g = await tester.startGesture(
        const Offset(1296, 20),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await g.moveBy(const Offset(0, 20));
      await g.moveBy(const Offset(0, 300));
      await tester.pump(const Duration(milliseconds: 300));
      await _save(tester, p, 'app-desktop-$tag-drag');
      await g.up();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    }, skip: _shotDir == null);
  }

  testWidgets('desktop type-ahead tip', (tester) async {
    final p = await _open(tester, size: _wide, sort: _byTitle(), desktop: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS, character: 's');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyH, character: 'h');
    await tester.pump(const Duration(milliseconds: 400));
    await _save(tester, p, 'app-desktop-light-typeahead');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  }, skip: _shotDir == null);
}
