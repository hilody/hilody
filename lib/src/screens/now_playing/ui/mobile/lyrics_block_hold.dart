import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerEvent, kDoubleTapTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../lyrics/state/lyrics_hidden_provider.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';

/// Holds "the lyric block is hidden" still while a change of it would move
/// controls: while a finger is down or a second tap may follow a skip
/// (deferred), and while the panel moves (frozen).
mixin LyricsBlockHold<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final _pointers = <int>{};
  Timer? _skipWindow;
  bool _deferred = false;
  bool? _frozen;
  bool _wasSettled = true;
  bool _lastLineHidden = false;
  ValueListenable<bool>? _settled;

  /// Whether the enclosing panel is at rest, read from [widget].
  ValueListenable<bool>? settledOf(T widget);

  @override
  void initState() {
    super.initState();
    _settled = settledOf(widget);
    _wasSettled = _settled?.value ?? true;
    _settled?.addListener(_onSettledChanged);
    if (!_wasSettled) {
      _frozen = ref.read(lyricsBlockHiddenProvider) || _deferred;
    }
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = settledOf(widget);
    if (_settled != next) {
      _settled?.removeListener(_onSettledChanged);
      _settled = next;
      _wasSettled = next?.value ?? true;
      next?.addListener(_onSettledChanged);
      if (!_wasSettled && _frozen == null) {
        _frozen = _lastLineHidden;
      } else if (_wasSettled && _frozen != null) {
        _frozen = null;
      }
    }
  }

  void _onSettledChanged() {
    final nowSettled = _settled?.value ?? true;
    if (nowSettled == _wasSettled) return;
    _wasSettled = nowSettled;
    if (!nowSettled) {
      _frozen = _lastLineHidden;
    } else if (_frozen != null) {
      if (_frozen == (ref.read(lyricsBlockHiddenProvider) || _deferred)) {
        _frozen = null;
      } else {
        setState(() => _frozen = null);
      }
    }
  }

  /// Call on every skip command: a second tap may follow it.
  void holdForSkip() {
    // A swipe's skip can be sent as the page goes.
    if (!mounted) return;
    _skipWindow?.cancel();
    _skipWindow = Timer(kDoubleTapTimeout, _reopen);
  }

  /// Tracks the fingers on [child].
  Widget holdPointers({required Widget child}) => Listener(
    onPointerDown: (event) => _pointers.add(event.pointer),
    onPointerUp: _release,
    onPointerCancel: _release,
    child: child,
  );

  /// Whether the lyric line is to be laid out as hidden. Call from [build].
  bool watchLineHidden() {
    // Only an entry change can move the controls under a second tap.
    ref.listen(lyricsHiddenProvider, (previous, current) {
      if (previous == null || current != null) return;
      final playing = ref.read(playingLyricsProvider);
      _deferred =
          (previous.entryId != playing.entryId ||
              previous.trackId != playing.trackId) &&
          (_pointers.isNotEmpty || _skipWindow?.isActive == true);
    });
    final hidden = ref.watch(lyricsBlockHiddenProvider);
    _lastLineHidden = hidden || _deferred;
    return _frozen ?? _lastLineHidden;
  }

  void _release(PointerEvent event) {
    _pointers.remove(event.pointer);
    _reopen();
  }

  void _reopen() {
    if (_deferred && _pointers.isEmpty && _skipWindow?.isActive != true) {
      setState(() => _deferred = false);
    }
  }

  @override
  void dispose() {
    _settled?.removeListener(_onSettledChanged);
    _skipWindow?.cancel();
    super.dispose();
  }
}
