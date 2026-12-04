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
}

const int lottieMaxDepth = 32;
const int lottieMaxNodes = 20000;
const int lottieMaxFrames = 300;
const int lottieMaxSide = 1024;
const int lottieMaxLayers = 20;
const int lottieMaxStarPoints = 64;
const int lottieMaxRecolor = 8;
const int lottieMaxNameLength = 64;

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
}) {
  if (bytes.length > maxSeekbarJsonBytes) return LottieProblem.format;
  final Object? root;
  try {
    root = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return LottieProblem.format;
  }
  if (root is! Map<String, dynamic>) return LottieProblem.format;
  final walk = _walk(root);
  if (walk != null) return walk;
  return _structure(root, recolor.toList(), pausedFrame);
}

/// Depth, node count and expressions over the whole tree. Recursion is
/// bounded by [lottieMaxDepth].
String? _walk(Object? root) {
  var nodes = 0;
  String? visit(Object? value, int depth) {
    if (++nodes > lottieMaxNodes) return LottieProblem.nodes;
    if (depth > lottieMaxDepth) return LottieProblem.depth;
    if (value is Map) {
      for (final e in value.entries) {
        if (e.key == 'x' && e.value is String) return LottieProblem.expression;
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

bool _numIn(Object? v, num lo, num hi) => v is num && v >= lo && v <= hi;

bool _emptyOrAbsent(Object? v) => v == null || (v is List && v.isEmpty);

String? _structure(
  Map<String, dynamic> root,
  List<String> recolor,
  int? pausedFrame,
) {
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

/// A star's `pt` is a static number or keyframes; every value must be a
/// number of at most [lottieMaxStarPoints]. Anything else is refused: a
/// shape the check cannot read is a shape it cannot bound.
bool _starPointsOk(Object? pt) {
  if (pt is! Map) return false;
  final k = pt['k'];
  bool one(Object? v) => _numIn(v, 0, lottieMaxStarPoints);
  if (k is num) return one(k);
  if (k is! List || k.isEmpty) return false;
  for (final frame in k) {
    if (frame is num) {
      if (!one(frame)) return false;
    } else if (frame is Map) {
      final s = frame['s'];
      if (s is num) {
        if (!one(s)) return false;
      } else if (s is List) {
        if (s.isEmpty || !s.every(one)) return false;
      } else if (frame.containsKey('s')) {
        return false;
      }
    } else {
      return false;
    }
  }
  return true;
}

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
