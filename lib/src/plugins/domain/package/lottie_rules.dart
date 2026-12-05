import 'dart:convert';
import 'dart:typed_data';

import 'package_limits.dart';

/// Reasons [checkLottie] refuses a file; each is one rule.
abstract final class LottieProblem {
  /// Over [maxSeekbarJsonBytes], not UTF-8, not JSON or not an object.
  static const format = 'format';

  /// Nested deeper than [lottieMaxDepth].
  static const depth = 'depth';

  /// More than [lottieMaxNodes] values.
  static const nodes = 'nodes';

  /// `fr` outside 1..60.
  static const frameRate = 'frame-rate';

  /// `ip` / `op` missing, `ip >= op` or more than [lottieMaxFrames] frames.
  static const duration = 'duration';

  /// `w` / `h` outside 1..[lottieMaxSide].
  static const canvas = 'canvas';

  /// `ddd` other than 0.
  static const threeD = '3d';

  /// `assets`, `fonts` or `chars` not empty (images, precomps, text).
  static const assets = 'assets';

  /// `layers` missing, empty or over [lottieMaxLayers].
  static const layers = 'layers';

  /// A layer that is not a null (3) or shape (4) layer.
  static const layerType = 'layer-type';

  /// A matte (`tt`, `td`).
  static const matte = 'matte';

  /// Layer effects (`ef`).
  static const effects = 'effects';

  /// An expression (a key `x` holding a string).
  static const expression = 'expression';

  /// A shape item outside [lottieShapeTypes] (repeater, merge, unknown).
  static const shape = 'shape';

  /// A star with more than [lottieMaxStarPoints] points.
  static const starPoints = 'star-points';

  /// A layer `ind` that is missing, not an integer or repeated.
  static const layerIndex = 'layer-index';

  /// A `parent` naming no layer.
  static const parent = 'parent';

  /// Layers that are each other's parent, directly or through others.
  static const parentCycle = 'parent-cycle';

  /// More than [lottieMaxRecolor] `recolor` names, a name of 0 or over 64
  /// characters, or a name no group of the file has.
  static const recolor = 'recolor';

  /// `paused` frame at or after the last frame.
  static const paused = 'paused';

  /// A root `slots` or any `sid` key: a slot replaces a checked value with an
  /// unchecked one.
  static const slots = 'slots';

  /// A dashed stroke (`d` on `st` / `gs`): the dash loop runs per unit of
  /// path length.
  static const dash = 'dash';

  /// A gradient whose stop count `g.p` is not an integer in 1..[lottieMaxGradientStops].
  static const gradient = 'gradient';

  /// A key the rules do not know on a root, layer, transform, shape,
  /// property or keyframe (the keys are a whitelist).
  static const key = 'key';

  /// A number that is not finite or whose size is over [lottieMaxMagnitude].
  static const number = 'number';

  /// A keyframe easing outside x 0..1 / y -1..2, or more than
  /// [lottieMaxEasings] different easing curves in the file.
  static const easing = 'easing';
}

const int lottieMaxDepth = 32;
const int lottieMaxNodes = 20000;
const int lottieMaxFrames = 300;
const int lottieMaxSide = 1024;
const int lottieMaxLayers = 20;
const int lottieMaxStarPoints = 64;
const int lottieMaxRecolor = 8;
const int lottieMaxNameLength = 64;
const int lottieMaxGradientStops = 16;

/// Distinct `i` / `o` easing pairs one file may hold. The Lottie package
/// keeps every curve it builds in a global interpolator cache for the life of
/// the process, so this bounds that cache per file.
const int lottieMaxEasings = 64;

/// Largest absolute value any number of the file may have.
const double lottieMaxMagnitude = 1e5;

/// Shape items a thumb may use. A repeater (`rp`) and merge (`mm`) are left
/// out: the copy count of a repeater is one number the node count cannot
/// bound.
const Set<String> lottieShapeTypes = {
  'gr',
  'sh',
  'rc',
  'el',
  'sr',
  'fl',
  'st',
  'gf',
  'gs',
  'tr',
  'tm',
};

/// The outcome of [checkLottieFull]: the first broken rule, or the canonical
/// bytes of exactly the tree that was checked.
class LottieChecked {
  const LottieChecked.refused(String this.problem) : canonical = null;
  const LottieChecked.accepted(Uint8List this.canonical) : problem = null;

  /// A [LottieProblem] value, or null when accepted.
  final String? problem;

  /// `utf8(jsonEncode(tree))` of the checked tree. The parser must get these
  /// bytes and never the original: Dart's `jsonDecode` keeps the last of a
  /// duplicate key while the Lottie parser reads the first (or appends every
  /// `layers`), so the original can mean something else than what was checked.
  final Uint8List? canonical;
}

/// Checks the Lottie file [bytes] of a seek bar thumb against the render-time
/// limits, before any Lottie parser sees it. Returns the first [LottieProblem]
/// or null.
///
/// [recolor] are the group names the thumb recolours, [pausedFrame] its
/// `paused` frame (null = `"freeze"`). Pure Dart; runs at install and again at
/// load, so a package installed before a rule existed is held to it too.
String? checkLottie(
  Uint8List bytes, {
  Iterable<String> recolor = const [],
  int? pausedFrame,
}) =>
    checkLottieFull(bytes, recolor: recolor, pausedFrame: pausedFrame).problem;

/// [checkLottie] that also returns the canonical bytes to parse.
LottieChecked checkLottieFull(
  Uint8List bytes, {
  Iterable<String> recolor = const [],
  int? pausedFrame,
}) {
  if (bytes.length > maxSeekbarJsonBytes) {
    return const LottieChecked.refused(LottieProblem.format);
  }
  final Object? root;
  try {
    root = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return const LottieChecked.refused(LottieProblem.format);
  }
  if (root is! Map<String, dynamic>) {
    return const LottieChecked.refused(LottieProblem.format);
  }
  final problem =
      _walk(root) ?? _structure(root, recolor.toList(), pausedFrame);
  if (problem != null) return LottieChecked.refused(problem);
  return LottieChecked.accepted(
    Uint8List.fromList(utf8.encode(jsonEncode(root))),
  );
}

/// Keys of a property object (a map holding `k`), of a keyframe (a map
/// holding `t` and no `ty`), of a layer, a transform and a root, and of each
/// shape item. Unknown keys are refused: a key the rules do not know is a
/// feature they cannot bound.
const _propertyKeys = {'a', 'k', 'ix', 'l', 'p'};
const _keyframeKeys = {'t', 's', 'e', 'i', 'o', 'h', 'to', 'ti'};
const _rootKeys = {
  'v',
  'fr',
  'ip',
  'op',
  'w',
  'h',
  'nm',
  'ddd',
  'assets',
  'fonts',
  'chars',
  'layers',
  'meta',
};
const _layerKeys = {
  'ddd',
  'ind',
  'ty',
  'nm',
  'sr',
  'ks',
  'ao',
  'ip',
  'op',
  'st',
  'bm',
  'shapes',
  'parent',
  'cl',
  'ln',
  'hd',
  'ix',
  'mn',
  'cp',
};
const _transformKeys = {'o', 'r', 'p', 'a', 's', 'sk', 'sa'};
const _shapeCommon = {'ty', 'nm', 'mn', 'hd', 'ix', 'bm', 'cl', 'ln'};
const Map<String, Set<String>> _shapeKeys = {
  'gr': {'it', 'np', 'cix'},
  'sh': {'ks', 'd'},
  'rc': {'p', 's', 'r', 'd'},
  'el': {'p', 's', 'd'},
  'sr': {'p', 'r', 'or', 'os', 'ir', 'is', 'pt', 'sy', 'd'},
  'fl': {'c', 'o', 'r'},
  'st': {'c', 'o', 'w', 'lc', 'lj', 'ml', 'ml2'},
  'gf': {'o', 'r', 's', 'e', 't', 'g', 'h', 'a'},
  'gs': {'o', 'w', 's', 'e', 't', 'g', 'h', 'a', 'lc', 'lj', 'ml', 'ml2'},
  'tr': {'p', 'a', 's', 'r', 'o', 'sk', 'sa'},
  'tm': {'s', 'e', 'o', 'm'},
};

/// Depth, node count, number size, expressions, slots and the keys of
/// property objects and keyframes over the whole tree. Recursion is bounded
/// by [lottieMaxDepth].
String? _walk(Object? root) {
  var nodes = 0;
  final easings = <String>{};
  String? visit(Object? value, int depth) {
    if (++nodes > lottieMaxNodes) return LottieProblem.nodes;
    if (depth > lottieMaxDepth) return LottieProblem.depth;
    if (value is num) {
      if (!value.isFinite || value.abs() > lottieMaxMagnitude) {
        return LottieProblem.number;
      }
    } else if (value is Map) {
      for (final e in value.entries) {
        if (e.key == 'sid') return LottieProblem.slots;
        if (e.key == 'x' && e.value is String) return LottieProblem.expression;
      }
      if (value.containsKey('k') && !value.keys.every(_propertyKeys.contains)) {
        return LottieProblem.key;
      }
      if (value.containsKey('t') &&
          !value.containsKey('ty') &&
          !value.keys.every(_keyframeKeys.contains)) {
        return LottieProblem.key;
      }
      // The package reads `i` / `o` from every map of an animated `k` list
      // (a missing `t` is frame 0, an unknown `ty` is ignored), so each of
      // them is a keyframe whatever keys it has; and any map whose `i` or `o`
      // is a map has easing handles (path vertices use lists there).
      final k = value['k'];
      if (k is List) {
        for (final frame in k) {
          if (frame is! Map) continue;
          if (!_easingOk(frame['i'], frame['o'], easings)) {
            return LottieProblem.easing;
          }
          if (!frame.keys.every(_keyframeKeys.contains)) {
            return LottieProblem.key;
          }
        }
      }
      if ((_isHandle(value['i']) || _isHandle(value['o'])) &&
          !_easingOk(value['i'], value['o'], easings)) {
        return LottieProblem.easing;
      }
      for (final e in value.entries) {
        final problem = visit(e.value, depth + 1);
        if (problem != null) return problem;
      }
    } else if (value is List) {
      for (final item in value) {
        final problem = visit(item, depth + 1);
        if (problem != null) return problem;
      }
    }
    return null;
  }

  return visit(root, 1);
}

/// A keyframe's easing handles `i` and `o`: `x` in 0..1, `y` in -1..2 (every
/// entry of an array), and at most [lottieMaxEasings] distinct pairs per
/// file. A handle that is absent is the default curve.
bool _easingOk(Object? i, Object? o, Set<String> seen) {
  bool axis(Object? v, num lo, num hi) =>
      v == null ||
      _numIn(v, lo, hi) ||
      (v is List && v.every((e) => _numIn(e, lo, hi)));
  bool handle(Object? h) =>
      h == null || (h is Map && axis(h['x'], 0, 1) && axis(h['y'], -1, 2));
  if (!handle(i) || !handle(o)) return false;
  if (i == null && o == null) return true;
  seen.add('${jsonEncode(i)}|${jsonEncode(o)}');
  return seen.length <= lottieMaxEasings;
}

/// An easing handle: a map whose `x` or `y` is a number or a list (a
/// transform's `o` is an opacity property, and an `x` string is an
/// expression the walk refuses on its own).
bool _isHandle(Object? v) =>
    v is Map && [v['x'], v['y']].any((a) => a is num || a is List);

bool _numIn(Object? v, num lo, num hi) => v is num && v >= lo && v <= hi;

bool _emptyOrAbsent(Object? v) => v == null || (v is List && v.isEmpty);

String? _structure(
  Map<String, dynamic> root,
  List<String> recolor,
  int? pausedFrame,
) {
  if (root.containsKey('slots')) return LottieProblem.slots;
  if (!root.keys.every(_rootKeys.contains)) return LottieProblem.key;
  if (!_numIn(root['fr'], 1, 60)) return LottieProblem.frameRate;
  final ip = root['ip'];
  final op = root['op'];
  if (ip is! num || op is! num || ip >= op || op - ip > lottieMaxFrames) {
    return LottieProblem.duration;
  }
  if (!_numIn(root['w'], 1, lottieMaxSide) ||
      !_numIn(root['h'], 1, lottieMaxSide)) {
    return LottieProblem.canvas;
  }
  final ddd = root['ddd'];
  if (ddd != null && ddd != 0) return LottieProblem.threeD;
  if (!_emptyOrAbsent(root['assets']) ||
      !_emptyOrAbsent(root['fonts']) ||
      !_emptyOrAbsent(root['chars'])) {
    return LottieProblem.assets;
  }
  final layers = root['layers'];
  if (layers is! List || layers.isEmpty || layers.length > lottieMaxLayers) {
    return LottieProblem.layers;
  }
  final parents = <int, int?>{};
  final groups = <String>{};
  for (final layer in layers) {
    if (layer is! Map) return LottieProblem.layers;
    final problem = _layer(layer, parents, groups);
    if (problem != null) return problem;
  }
  for (final parent in parents.values) {
    if (parent != null && !parents.containsKey(parent)) {
      return LottieProblem.parent;
    }
  }
  if (_hasCycle(parents)) return LottieProblem.parentCycle;
  if (recolor.length > lottieMaxRecolor) return LottieProblem.recolor;
  for (final name in recolor) {
    if (name.isEmpty ||
        name.length > lottieMaxNameLength ||
        !groups.contains(name)) {
      return LottieProblem.recolor;
    }
  }
  if (pausedFrame != null && pausedFrame >= op - ip) {
    return LottieProblem.paused;
  }
  return null;
}

/// One layer; records its `ind` / `parent` in [parents] and the names of its
/// groups in [groups].
String? _layer(Map layer, Map<int, int?> parents, Set<String> groups) {
  final ty = layer['ty'];
  if (ty != 3 && ty != 4) return LottieProblem.layerType;
  if (layer.containsKey('tt') || layer.containsKey('td')) {
    return LottieProblem.matte;
  }
  if (layer.containsKey('ef')) return LottieProblem.effects;
  if (!layer.keys.every(_layerKeys.contains)) return LottieProblem.key;
  final ks = layer['ks'];
  if (ks != null && (ks is! Map || !ks.keys.every(_transformKeys.contains))) {
    return LottieProblem.key;
  }
  final ind = layer['ind'];
  if (ind is! int || parents.containsKey(ind)) return LottieProblem.layerIndex;
  final parent = layer['parent'];
  if (parent != null && parent is! int) return LottieProblem.parent;
  parents[ind] = parent as int?;
  final shapes = layer['shapes'];
  if (shapes == null) return null;
  if (shapes is! List) return LottieProblem.shape;
  return _shapes(shapes, groups);
}

String? _shapes(List shapes, Set<String> groups) {
  for (final item in shapes) {
    if (item is! Map) return LottieProblem.shape;
    final ty = item['ty'];
    if (ty is! String || !lottieShapeTypes.contains(ty)) {
      return LottieProblem.shape;
    }
    if ((ty == 'st' || ty == 'gs') && item.containsKey('d')) {
      return LottieProblem.dash;
    }
    final allowed = _shapeKeys[ty]!;
    if (!item.keys.every(
      (k) => _shapeCommon.contains(k) || allowed.contains(k),
    )) {
      return LottieProblem.key;
    }
    if ((ty == 'gf' || ty == 'gs') && !_gradientOk(item['g'])) {
      return LottieProblem.gradient;
    }
    if (ty == 'sr' && !_starPointsOk(item['pt'])) {
      return LottieProblem.starPoints;
    }
    if (ty == 'gr') {
      final name = item['nm'];
      if (name is String) groups.add(name);
      final inner = item['it'];
      if (inner != null) {
        if (inner is! List) return LottieProblem.shape;
        final problem = _shapes(inner, groups);
        if (problem != null) return problem;
      }
    }
  }
  return null;
}

/// A star's `pt` is a static number or keyframes; every number of it (a
/// keyframe's start `s` and end `e` too) must be at most
/// [lottieMaxStarPoints]. Anything else is refused: a shape the check cannot
/// read is a shape it cannot bound.
bool _starPointsOk(Object? pt) {
  if (pt is! Map) return false;
  final k = pt['k'];
  bool one(Object? v) => _numIn(v, 0, lottieMaxStarPoints);
  bool value(Object? v) =>
      v is num ? one(v) : v is List && v.isNotEmpty && v.every(one);
  if (k is num) return one(k);
  if (k is! List || k.isEmpty) return false;
  for (final frame in k) {
    if (frame is num) {
      if (!one(frame)) return false;
    } else if (frame is Map) {
      for (final key in const ['s', 'e']) {
        if (frame.containsKey(key) && !value(frame[key])) return false;
      }
    } else {
      return false;
    }
  }
  return true;
}

/// A gradient holds its stop count in `g.p`; the parser allocates that many
/// entries before it reads the data.
bool _gradientOk(Object? g) =>
    g is Map && g['p'] is int && _numIn(g['p'], 1, lottieMaxGradientStops);

/// Whether following `parent` links from some layer comes back to it.
bool _hasCycle(Map<int, int?> parents) {
  final done = <int>{};
  for (final start in parents.keys) {
    final path = <int>{};
    int? at = start;
    while (at != null && !done.contains(at)) {
      if (!path.add(at)) return true;
      at = parents[at];
    }
    done.addAll(path);
  }
  return false;
}
