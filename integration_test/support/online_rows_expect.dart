import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_rows_finders.dart';
import 'online_rows_rig.dart';
import 'online_rows_shots.dart';

/// The Vietnamese strings the self-check reads.
final viL10n = lookupAppLocalizations(const Locale('vi'));

/// Line 2 and line 3 of the row titled [title] (line 3 null = empty).
void expectRowLines(
  WidgetTester tester,
  String title, {
  required String line2,
  String? line3,
}) {
  final row = rowOf(tester, title);
  expect(row.line2, line2, reason: '"$title": line 2');
  expect(row.line3, line3, reason: '"$title": line 3');
}

/// The number the row titled [title] draws: [position] null = no number and
/// the cover kept; [max] is the largest number of its list.
void expectRowNumber(
  WidgetTester tester,
  String title, {
  required int? position,
  bool ranked = false,
  int? max,
}) {
  final row = rowOf(tester, title);
  expect(row.position, position, reason: '"$title": position');
  expect(row.ranked, ranked, reason: '"$title": ranked');
  if (max != null) expect(row.positionMax, max, reason: '"$title": max');
}

/// No row says "Lời" (a lyrics label was removed) and none carries a label.
void expectNoLyricsLabel(WidgetTester tester) {
  expect(find.text('Lời'), findsNothing);
  for (final row in tester.widgetList<KMediaCard>(loadedRows)) {
    expect(row.titleLabel, isNull, reason: '"${row.title}" has a title label');
  }
}

/// A grid or shelf card of [kind]: its look (filled album and track cards,
/// plain playlist and round artist), cover corners and lines.
void expectTile(
  WidgetTester tester,
  OnlineCardKind kind,
  String title, {
  required String subtitle,
  String? detail,
}) {
  final finder = gridCard(title);
  final tile = tileOf(tester, title);
  final track = kind == OnlineCardKind.track;
  expect(tile.subtitle, subtitle, reason: '"$title": line 2');
  expect(tile.detail, track ? detail : isNull, reason: '"$title": line 3');
  expect(
    tile.filled,
    kind == OnlineCardKind.album || track,
    reason: '"$title": filled',
  );
  expect(tile.circle, kind == OnlineCardKind.artist, reason: '"$title": round');
  expect(coverRadiusIn(tester, finder), switch (kind) {
    OnlineCardKind.album || OnlineCardKind.track => KGridCard.filledCoverRadius,
    OnlineCardKind.playlist => BorderRadius.circular(14),
    OnlineCardKind.artist => null,
  }, reason: '"$title": cover corners');
  expect(
    heartIn(tester, finder) != null,
    track,
    reason: '"$title": only a track card has the ♥',
  );
  expect(
    tile.selected || tile.selecting,
    isFalse,
    reason: 'no selection online',
  );
}

/// Taps the title of [card] (a row or a card).
Future<void> tapCard(WidgetTester tester, Finder card, String title) async {
  final text = find.descendant(of: card, matching: find.text(title));
  await bringOnScreen(tester, text);
  await tester.tap(text.first);
}

bool _current(WidgetTester tester, Finder card) {
  final w = tester.widget(card);
  return w is KMediaCard ? w.current : (w as KGridCard).current;
}

/// Taps [card] and waits until it shows the playing look.
Future<void> playCard(RowsRig rig, Finder card, String title) async {
  final calls = rig.play.calls.length;
  await tapCard(rig.tester, card, title);
  await waitUntil(
    rig.tester,
    () => rig.play.calls.length > calls && _current(rig.tester, card),
    'the row "$title" to start playing',
  );
}

/// The playing look of [card]: one mark with the state [playing] (bars; the
/// play glyph while paused), the card current (a row also `paused` when
/// stopped), and the playing state announced to screen readers.
Future<void> expectPlayingLook(
  RowsRig rig,
  Finder card,
  String title, {
  required bool playing,
}) async {
  final tester = rig.tester;
  await waitUntil(tester, () {
    final marks = barsIn(tester, card).toList();
    return marks.length == 1 &&
        (marks.single.mark == KPlayMark.playing) == playing;
  }, 'the mark of "$title" to be ${playing ? 'playing' : 'paused'}');
  expect(_current(tester, card), isTrue, reason: '"$title" is current');
  final widget = tester.widget(card);
  if (widget is KMediaCard) {
    expect(
      widget.playMark == KPlayMark.paused,
      !playing,
      reason: '"$title": paused',
    );
    expect(widget.currentLabel, rig.l10n.libraryNowPlaying);
  }
  expect(
    announcing(tester, rig.l10n.libraryNowPlaying),
    greaterThanOrEqualTo(1),
    reason: 'a screen reader hears the playing row',
  );
}

/// [card] shows no playing mark and is not current.
void expectNotPlaying(WidgetTester tester, Finder card, String title) {
  expect(_current(tester, card), isFalse, reason: '"$title" is not current');
  expect(barsIn(tester, card), isEmpty, reason: '"$title" has a mark');
}

/// Where the number of the row titled [title] is drawn: [numbered] false is a
/// row without a number (cover kept, no badge, no column); a numbered row
/// has a badge on its cover in [KRowNumberStyle.onCover], a column in place
/// of the cover in [KRowNumberStyle.column].
void expectNumberMark(
  WidgetTester tester,
  String title, {
  required bool numbered,
  required KRowNumberStyle style,
}) {
  final card = mediaCard(title);
  final badge = find.descendant(
    of: card,
    matching: find.byKey(KMediaCard.numberBadgeKey),
  );
  final column = find.descendant(
    of: card,
    matching: find.byKey(KMediaCard.numberColumnKey),
  );
  final inColumn = numbered && style == KRowNumberStyle.column;
  expect(
    badge.evaluate().isNotEmpty,
    numbered && style == KRowNumberStyle.onCover,
    reason: '"$title": number badge on the cover',
  );
  expect(
    column.evaluate().isNotEmpty,
    inColumn,
    reason: '"$title": number column',
  );
  expect(
    hasCover(card),
    !inColumn,
    reason: '"$title": the cover is kept unless a number column replaces it',
  );
}
