import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../text/domain/line_reading.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../domain/lyrics_style.dart';
import '../../domain/reading/reading_prefs.dart';
import '../../state/translation/translation_layout_provider.dart';
import '../lyric_clock.dart';
import '../synced_lyrics_playback.dart' show LyricsSample;
import '../synced_lyrics_scroll.dart' show lyricsAnchor;
import '../translation/line_translation.dart';
import 'chat_look.dart';
import 'code_look.dart';
import 'dialog_look.dart';
import 'list_look.dart';
import 'list_skin_look.dart';
import 'lyric_rows.dart';
import 'route_look.dart';
import 'scene_look.dart';

/// The alignment a skin asks for, else the [set] one.
LyricsAlign lyricsSkinAlign(LyricsSkinAlign? skin, LyricsAlign set) =>
    switch (skin) {
      null => set,
      LyricsSkinAlign.start => LyricsAlign.start,
      LyricsSkinAlign.center => LyricsAlign.center,
    };

/// The style of a place that offers no choice: the lyrics on the cover, the
/// card of a song without synced lyrics.
const LyricsStyle plainLyricsStyle = LyricsStyle.list;

/// Its look, which keeps nothing about a song.
const LyricsStyleLook plainLyricsLook = ListLyricsLook();

/// The one place that turns a style into what draws it.
LyricsStyleLook lyricsStyleLook(
  LyricsStyle style,
  List<LyricLine> lines, {
  LyricsSpec? skin,
}) => switch (style) {
  // A `list` skin is drawn by one of three looks.
  LyricsStyle.list => switch (skin) {
    null => const ListLyricsLook(),
    LyricsSpec(scene: _?) => SceneLyricsLook(lines, skin),
    LyricsSpec(list: LyricsList(reveal: LyricsReveal.type)) => CodeLyricsLook(
      lines,
      skin: skin,
    ),
    _ => ListSkinLook(lines, skin),
  },
  LyricsStyle.chat => ChatLyricsLook(lines, skin: skin),
  LyricsStyle.route => RouteLyricsLook(lines, skin: skin),
  LyricsStyle.code => CodeLyricsLook(lines, skin: skin),
  LyricsStyle.dialog => DialogLyricsLook(lines, skin: skin),
};

/// What a line of the view low on the Now Playing deck is given besides: its
/// texts keep within [limit] and roll, over [range].
class LyricsLineDeck {
  const LyricsLineDeck({
    required this.limit,
    required this.range,
    required this.position,
    required this.onRolls,
    required this.translationSize,
    required this.readingSize,
    required this.low,
    required this.rtl,
  });

  final double limit;
  final LyricRange range;

  /// Where the track is, with animations off too.
  final ValueListenable<Duration>? position;
  final ValueChanged<bool> onRolls;

  /// Font sizes of the rows added under the words.
  final double translationSize;
  final double readingSize;

  /// A low row drops what only spaces the rows out.
  final bool low;

  /// The line is right to left and stands on the right.
  final bool rtl;

  /// Where the rows of a line read their place from: the track under the sung
  /// one, its end once sung, else nowhere.
  ValueListenable<Duration>? positionFor({
    required bool current,
    required bool sung,
  }) => current
      ? position
      : sung
      ? AlwaysStoppedAnimation(range.to)
      : null;
}

/// What the row of one line is made of.
class LyricsRowParts {
  const LyricsRowParts({
    required this.index,
    required this.line,
    required this.phase,
    required this.dim,
    required this.align,
    required this.size,
    required this.duration,
    required this.onTap,
    required this.words,
    required this.reply,
    required this.replies,
    required this.ruby,
    required this.nextRuby,
    required this.art,
    required this.bubbleMax,
    required this.active,
    required this.trackId,
    required this.column,
    required this.translation,
    required this.reading,
    required this.readingSize,
    required this.locale,
    required this.clock,
    this.deck,
  });

  /// Given to a row of the view low on the Now Playing deck.
  final LyricsLineDeck? deck;

  final int index;
  final LyricLine line;
  final LyricPhase phase;
  final LyricsDim dim;
  final LyricsAlign align;

  /// Font size of a line.
  final double size;
  final Duration duration;
  final VoidCallback onTap;

  /// The words (or the gap mark), styled from the context given.
  final WidgetBuilder words;

  /// The translation that stands apart from the words, and whether
  /// translations do in this view.
  final LyricReply? reply;
  final bool replies;

  /// Readings stand above the words, here and in the next row shown.
  final bool ruby;
  final bool nextRuby;

  /// Cover of the playing song and the widest a bubble may be.
  final TrackArt art;
  final double Function({required bool big}) bubbleMax;

  /// Index of the current line, -1 for none.
  final ValueListenable<int> active;

  /// The track of the lyrics, and the width of the column of a style that
  /// sets its rows in one.
  final TrackId? trackId;
  final double column;

  /// What a style that draws the text itself is given, apart from [words].
  final LineTranslation? translation;
  final LineReading? reading;
  final ReadingSize readingSize;
  final Locale? locale;
  final ValueListenable<Duration>? clock;
}

/// What a layer drawn over the list is made from.
class LyricsOverParts {
  const LyricsOverParts({
    required this.built,
    required this.list,
    required this.size,
    required this.ruby,
    required this.centered,
    required this.scaler,
    required this.scheme,
    required this.still,
    required this.context,
  });

  final Map<int, BuildContext> built;
  final ListController list;
  final double size;

  /// Whether line [index] has readings above its words.
  final bool Function(int index) ruby;
  final bool centered;
  final TextScaler scaler;
  final ColorScheme scheme;

  /// Animations are off.
  final bool still;

  /// The view's, for what only one style depends on.
  final BuildContext context;
}

/// What a style that lays out the whole area of the synced view is given.
class LyricsStage {
  const LyricsStage({
    required this.lyrics,
    required this.height,
    required this.size,
    required this.dim,
    required this.activeLine,
    required this.paused,
    required this.clock,
    required this.scroll,
    required this.onPointerInput,
    required this.backToLine,
    required this.takeOver,
    required this.seekToLine,
    required this.onHeight,
    required this.rewatch,
    required this.trackId,
    required this.art,
    required this.layout,
    required this.reading,
    required this.readings,
    required this.readingSize,
    required this.locale,
    required this.wideScene,
    this.sample,
  });

  final Lyrics lyrics;

  /// The made-up song of a preview, which has no track and so no translation
  /// of its own; null for a song that plays.
  final LyricsSample? sample;

  /// Height of the area, and the font size of a line.
  final double height;
  final double size;

  /// The dim level of the setting.
  final LyricsDim dim;
  final ValueListenable<int> activeLine;

  /// The user has the scroll.
  final ValueListenable<bool> paused;
  final ValueListenable<Duration>? clock;
  final ScrollController scroll;
  final void Function(PointerEvent event) onPointerInput;
  final VoidCallback backToLine;
  final VoidCallback takeOver;
  final void Function(int index) seekToLine;

  /// Told the height of the list when it is not that of the area.
  final void Function(double height) onHeight;

  /// Asks [LyricsStyleLook.clocksStill] again.
  final VoidCallback rewatch;
  final TrackId? trackId;
  final TrackArt art;
  final TranslationLayout? layout;
  final LineReading? Function(int index) reading;

  /// Changes when what [reading] answers does.
  final Object? readings;
  final ReadingSize readingSize;
  final Locale? locale;

  /// The area is wide enough for a blurred picture behind it.
  final bool wideScene;
}

/// What the deck's page shows for a style drawn by
/// [LyricsStyleLook.deckBody], while a song with synced lyrics plays.
class LyricsDeckCard {
  const LyricsDeckCard({
    required this.trackId,
    required this.lyrics,
    required this.index,
    required this.at,
    required this.sung,
    required this.room,
    required this.foot,
    required this.width,
    required this.visible,
    required this.big,
    required this.low,
    required this.original,
    required this.readingText,
    required this.translated,
    required this.pending,
    required this.replace,
    required this.rtl,
    required this.locale,
    required this.position,
    required this.words,
  });

  final TrackId trackId;
  final Lyrics lyrics;
  List<LyricLine> get lines => lyrics.lines;

  /// The current line, and the one shown for it.
  final int index;
  final int at;

  /// Line [at]; null without one to show.
  final LyricLine? sung;

  /// Height of the page above what there is under it, [foot], before the edge
  /// of the screen; and its width.
  final double room;
  final double foot;
  final double width;
  final bool visible;

  /// The text scale is large, the row of the deck low.
  final bool big;
  final bool low;

  /// The line as shown, its reading and translation.
  final String? original;
  final String? readingText;
  final String? translated;
  final bool pending;
  final bool replace;
  final TextDirection? rtl;
  final Locale? locale;

  /// What sweeps [words]; null sweeps nothing.
  final ValueListenable<Duration>? position;
  final List<LyricWord> words;
}

/// Everything that differs between the lyrics styles; the values here are
/// those of the list. A view makes one of its own for its song, so what a
/// style works out about the whole song is kept in it, and disposes it.
abstract class LyricsStyleLook {
  const LyricsStyleLook();

  /// Where the sung line stands, as a share of the height; [replies]:
  /// translations stand apart under their lines.
  double anchor({required bool replies}) => lyricsAnchor;

  /// The line's bottom edge, or its top edge, stands at [anchor].
  bool get anchorsFoot => false;
  bool get anchorsTop => false;

  /// Room above the first line of a list that starts at the top and fades
  /// only what has scrolled away; null when the first line can reach the
  /// anchor.
  double? get topRoom => null;

  /// The rows always start at the left, whatever the alignment setting.
  bool get alignsLeft => false;

  /// The sung line is typed, and the setting `lyrics.hint` applies.
  bool get hints => false;

  /// The alignment of the rows, of the [set] one. Not asked low on the Now
  /// Playing deck, where every line starts at the left.
  LyricsAlign aligned(LyricsAlign set) => set;

  /// The deck shows the sung line as plain words over the whole page.
  bool get deckWords => false;

  /// Over those words: the colour of the sung line, instead of the accent; the
  /// colour of the style's own the accent is made from; and whether the lines
  /// already sung, or those to come, are left out.
  Color? deckInk(ColorScheme scheme) => null;
  Color? deckSeed(ColorScheme scheme) => null;
  bool get deckHidesSung => false;
  bool get deckHidesNext => false;

  /// A ball bounces over the sung line of those words.
  bool get deckBounces => false;

  /// [child], the sung words of line [index] there, with what the style draws
  /// on them by [clock] (null: nothing), [accent] being their colour.
  Widget deckSung(
    BuildContext context, {
    required int index,
    required ValueListenable<Duration>? clock,
    required Color accent,
    required Widget child,
  }) => child;

  /// A stretch the clock of those words also runs over for line [index], whose
  /// word times span [words]; null: that of the words alone.
  LyricRange? deckSpan(int index, LyricRange? words) => null;

  /// The alignment changes the shape of the rows, not only of their text.
  bool get shapedByAlign => false;

  /// The cover of the playing song is shown beside the lines.
  bool get showsCover => false;

  /// A translation can stand apart, as the answer to its line.
  bool get answers => false;

  /// Whether translations do; the setting is read only for a style that can.
  bool watchReplies(WidgetRef ref) => false;

  /// Space the area leaves beside the lines.
  double sidePadding(KLyricsMetrics metrics) => metrics.sidePadding;

  /// Space the list leaves beside its rows, of the [side] of the area.
  double listPadding(double side, {required bool centered}) =>
      (side - lyricsLineInset).clamp(0.0, double.infinity);

  /// Space the credit under the lines keeps at each side, where the list
  /// leaves none.
  double get creditInset => 0;

  /// Space the list leaves at its right when that is not [listPadding].
  double? listEnd(TextScaler scaler) => null;

  /// Size of the words, against the line size.
  double get wordScale => 1;

  /// Line height of the words.
  double get rowHeight => 1.3;

  /// Each word lights whole as it is reached, instead of filling.
  bool get lightsWholeWords => false;

  /// The words take no more width than they need.
  bool get hugsWords => false;

  /// The dim level the words are styled with, of the [set] one.
  LyricsDim wordsDim(LyricsDim set) => set;

  /// Whether [wordMark] may mark a word.
  bool get marksWord => false;

  /// How the word being sung is told apart; null draws it as the sung ones.
  /// [grounds] are what the page paints under it, [onLine] adds the fill of
  /// the sung row. [words] is the colour of its line when that is not the
  /// `onSurface`.
  KSweepMark? wordMark(
    ColorScheme scheme,
    double unsung, {
    required List<Color> grounds,
    bool onLine = false,
    Color? words,
  }) => null;

  /// Opacity of the unsung part of a line, [place] being that of the area.
  double unsung(double place, ColorScheme scheme) => place;

  /// The sung line's words are recoloured, the rows added under it are not.
  bool get tintsSungName => false;

  /// A row looks different once its line has been sung.
  bool get marksPast => false;

  /// The next row shown has readings above its words.
  bool nextRuby(int index, bool Function(int index) ruby) => false;

  /// The song is [length] long, when the player knows it.
  void songLasts(Duration? length) {}

  /// The glow of a line sung to its end; null: none.
  Shadow? wordsGlow(ColorScheme scheme) => null;

  /// See-through colours the style puts between the ground and the words.
  List<Color> get veils => const [];

  /// The row of one line.
  Widget row(BuildContext context, LyricsRowParts parts);

  /// Whether lines without times have rows of this style's own.
  bool get ownPlainRows => false;

  /// The row of one line of lyrics without times; null leaves them plain text.
  Widget? plainRow({
    required int index,
    required LyricLine line,
    required double size,
    required double column,
    required TrackId? trackId,
    required LineTranslation? translation,
    required LineReading? reading,
    required ReadingSize readingSize,
    required Locale? locale,
  }) => null;

  /// Lays out the list without times, [side] being its space at each side;
  /// [list] makes it, with another space at the right or null for the same.
  Widget plainFrame(double side, Widget Function(double? end) list) =>
      list(null);

  /// [page], a page of the deck with lyrics, on the style's own ground, which
  /// takes the whole area given, to the edge of the screen.
  Widget deckGround(Widget page) => page;

  /// Lays out the deck's page of lyrics without times: [page] makes it for the
  /// space it leaves at its right, [side] without anything there.
  Widget deckPlain({
    required double width,
    required double side,
    required TextScaler scaler,
    required Widget Function(double end) page,
  }) => page(side);

  /// Space the list without times leaves beside its rows.
  double plainPadding(double side) => side;

  /// Height a row has besides its words, before it is measured.
  double rowExtra(TextScaler scaler, {required bool centered}) =>
      2 * KSpace.x2 + KSpace.x1;

  /// What a translation adds to that besides its own text row.
  double translationExtra({required bool replies}) => 0;

  /// Height of line [index] before it is measured, [line] being that of a row
  /// of one line of words.
  double extent(int? index, double line, TextScaler scaler) => line;

  /// The line that stands as the sung one while line [index] is the current
  /// one.
  int shownLine(int index) => index;

  /// The clock runs for every line, word times or not.
  bool get clocksEveryLine => false;

  /// The stretch of line [index] the clock runs over; [words] is that of its
  /// word times.
  LyricRange? clockRange(int index, LyricRange? words) => words;

  /// The stretch the clock runs over before the first line.
  LyricRange? get introRange => null;

  /// The deck shows this style as its view, low; else as [deckBody].
  bool get scrollsOnDeck => false;

  /// That view fades out towards the foot of the deck.
  bool get deckFades => true;

  /// Its line size there.
  double get deckLineSize => 22;

  /// The lines of that view, [frame] without a ground the deck paints itself.
  Widget deckStage(LyricsStage stage, Widget Function(double height) list) =>
      frame(stage, list);

  /// The room above its first row.
  double deckTop(bool low) => low ? 4 : KSpace.x2;

  /// The room above the words that take the whole page of the deck, on a
  /// ground of the style's own.
  double wordsTop(ColorScheme scheme, bool low) => 0;

  /// What a row takes besides the words, and what of that is under them.
  double wordsRoom(bool low) => 0;
  double deckTail(bool low) => 0;

  /// Font size of a translation on the deck, at the usual size.
  double get deckTranslationSize => 16;

  /// Right to left lines stay where the others are.
  bool get rtlStaysLeft => false;

  /// The line the card shows while line [index] is the current one.
  int deckLine(int index) => shownLine(index);

  /// The card's clock runs with animations off too.
  bool get deckClocksStill => false;

  /// The whole page of the deck, for a style that does not scroll there.
  Widget deckBody(BuildContext context, LyricsDeckCard card) =>
      const SizedBox.shrink();

  /// Called once by the view that draws with this look.
  void attach({
    required ValueListenable<int> active,
    required Listenable scroll,
    required ValueListenable<Duration>? clock,
    required ValueListenable<KLocateSide> browsing,
    required VoidCallback follow,
  }) {}

  /// [want], the scroll offset that stands [line] (line [index]) at [anchor]
  /// in a view [height] tall, moved so that what matters of the line is seen.
  /// [still]: animations are off.
  double keptOffset(
    RenderObject line,
    double want, {
    required int index,
    required double height,
    required bool still,
  }) => want;

  /// [view], a part that shows lines, on the style's own ground.
  Widget backdrop(Widget view) => view;

  /// [lines] of a still picture, which is built with nothing of the app's
  /// state around it.
  Widget stillPicture(Widget lines) => lines;

  /// The sung [row] of a still picture, with what [over] would draw by it.
  Widget stillRow(Widget row, {required double size}) => row;

  /// Drawn behind the lines; see `SyncedLyricsList.under`.
  Widget? under(LyricsOverParts parts) => null;

  /// Drawn over the lines; see `SyncedLyricsList.over`.
  Widget? over(LyricsOverParts parts) => null;

  /// Around the whole view.
  Widget wrap(Widget view) => view;

  /// Lays the lines out in their area; [list] makes them for a height.
  Widget frame(LyricsStage stage, Widget Function(double height) list) =>
      list(stage.height);

  /// The round button back to the sung line is the list's.
  bool get locates => true;

  /// How long after the last scroll the view returns, [set] being the
  /// setting's; null: never.
  Duration? autoReturn(BuildContext context, Duration? set) => set;

  /// The clock runs over line [index] with animations off too.
  bool clocksStill(int index) => false;

  void dispose() {}
}
