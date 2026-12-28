import '../../platform/domain/setting.dart';

/// What holds the current song outside Now Playing on the phone: the card in
/// the dock, or a pill floating over every page.
enum SmallPlayer { card, bubble }

/// Skip buttons of the floating pill, besides play and ✕.
enum BubbleButtons { none, next, both }

/// The edge the floating pill rests against.
enum BubbleSide { left, right }

/// Where the user left the floating pill: its edge, and its height as a share
/// from 0 (highest) to 1 (lowest) of where it may stand.
class BubblePlace {
  const BubblePlace(this.side, this.height);

  factory BubblePlace.decode(Object? json) {
    if (json is Map) {
      final height = json['height'];
      if (height is num && height.isFinite) {
        return BubblePlace(
          enumByName(BubbleSide.values, json['side']),
          height.clamp(0, 1).toDouble(),
        );
      }
    }
    throw FormatException('not a place: $json');
  }

  final BubbleSide side;
  final double height;

  Map<String, Object> encode() => {'side': side.name, 'height': height};

  @override
  bool operator ==(Object other) =>
      other is BubblePlace && other.side == side && other.height == height;

  @override
  int get hashCode => Object.hash(side, height);
}

/// Quiet seconds before the pill may tuck by itself; 0 is never.
const bubbleHideAfterChoices = [0, 2, 3, 4, 5, 7, 10, 15];

final smallPlayerSetting = Setting<SmallPlayer>(
  'appearance.small_player',
  SmallPlayer.card,
  decode: (json) => enumByName(SmallPlayer.values, json),
  encode: (v) => v.name,
);

final bubbleButtonsSetting = Setting<BubbleButtons>(
  'appearance.bubble_buttons',
  BubbleButtons.none,
  decode: (json) => enumByName(BubbleButtons.values, json),
  encode: (v) => v.name,
);

/// Seconds, one of [bubbleHideAfterChoices]; another number reads as the
/// nearest of them.
final bubbleHideAfterSetting = Setting<int>(
  'appearance.bubble_hide_after',
  3,
  decode: (json) {
    if (json is! num || !json.isFinite) {
      throw FormatException('not seconds: $json');
    }
    if (json <= 0) return 0;
    return bubbleHideAfterChoices
        .skip(1)
        .reduce((a, b) => (b - json).abs() < (a - json).abs() ? b : a);
  },
  encode: (v) => v,
);

/// How much the tucked pill fades, percent: 0 to 80 in steps of 10.
final bubbleFadeSetting = Setting<int>(
  'appearance.bubble_fade',
  40,
  decode: (json) {
    if (json is! num || !json.isFinite) {
      throw FormatException('not a percentage: $json');
    }
    return (json.clamp(0, 80) / 10).round() * 10;
  },
  encode: (v) => v,
);

Setting<bool> _switch(String key, bool initial) => Setting<bool>(
  key,
  initial,
  decode: (json) =>
      json is bool ? json : throw FormatException('not a bool: $json'),
  encode: (v) => v,
);

/// The pill's cover turns while a song plays.
final bubbleTurnSetting = _switch('appearance.bubble_turn', true);

/// It also turns while the pill is tucked; read only with [bubbleTurnSetting].
/// Off at first: turning draws every frame for as long as the song plays.
final bubbleTurnTuckedSetting = _switch('appearance.bubble_turn_tucked', false);

final bubblePlaceSetting = Setting<BubblePlace>(
  'appearance.bubble_place',
  const BubblePlace(BubbleSide.right, 0.72),
  decode: BubblePlace.decode,
  encode: (v) => v.encode(),
);
