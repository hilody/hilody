import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Tells whether its sliver child is inside the viewport's cache extent
/// (the screen plus the margin the list builds around it). [onChanged] is
/// called after the frame, never during layout, once per change: with `true`
/// on entering and with `false` on leaving. A sliver that starts outside the
/// cache extent says nothing.
///
/// The child's own geometry decides: a sliver scrolled past the top has no
/// cache extent, which the remaining-cache-extent constraint alone cannot
/// tell.
class CacheProbe extends SingleChildRenderObjectWidget {
  const CacheProbe({super.key, required this.onChanged, super.child});

  final ValueChanged<bool> onChanged;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCacheProbe(onChanged);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderCacheProbe).onChanged = onChanged;
}

class _RenderCacheProbe extends RenderProxySliver {
  _RenderCacheProbe(this.onChanged);

  ValueChanged<bool> onChanged;
  bool? _last;

  @override
  void performLayout() {
    super.performLayout();
    final inCache = geometry!.cacheExtent > 0;
    final was = _last;
    if (inCache == was) return;
    _last = inCache;
    if (was == null && !inCache) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached && _last == inCache) onChanged(inCache);
    });
  }
}
