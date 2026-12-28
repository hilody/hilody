import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Back/forward history for the desktop top bar. go_router's stack does not
/// cover tab switches, so the shell keeps its own list.
///
/// Entries are snapshots of the router's match list, not locations: a page
/// opened with `push` keeps the base `uri` of the match list, so a location
/// would never see it. Going back or forward restores a snapshot.
class NavHistory extends ChangeNotifier {
  NavHistory(this._router)
    : _entries = [_router.routerDelegate.currentConfiguration] {
    _router.routerDelegate.addListener(_onRouteChanged);
  }

  static const _maxEntries = 50;

  final GoRouter _router;
  final List<RouteMatchList> _entries;
  int _index = 0;

  String? _gone;

  /// The list at [location] no longer exists (null: none). Its entries are
  /// dropped, or Back would restore it, it would move on again and trap the
  /// user. The entry on screen is replaced by the next place instead. Pages
  /// pushed over that list keep their entries.
  set gone(String? location) {
    _gone = location;
    if (location != null && _dropGone()) notifyListeners();
  }

  /// Removes the gone entries and the equal neighbours that leaves, never the
  /// current one. Returns whether the list changed.
  bool _dropGone() {
    final before = _entries.length;
    for (var i = _entries.length - 1; i >= 0; i--) {
      if (i != _index && _keyOf(_entries[i]) == _gone) _removeEntry(i);
    }
    for (var i = _entries.length - 1; i > 0; i--) {
      if (_keyOf(_entries[i]) == _keyOf(_entries[i - 1])) {
        _removeEntry(i == _index ? i - 1 : i);
      }
    }
    return _entries.length != before;
  }

  void _removeEntry(int i) {
    _entries.removeAt(i);
    if (i < _index) _index--;
  }

  bool get canGoBack => _index > 0;
  bool get canGoForward => _index < _entries.length - 1;

  void back() => _moveTo(_index - 1);
  void forward() => _moveTo(_index + 1);

  /// Back as Esc, Alt+Left and the mouse ask it: a page that would take its
  /// own Back button itself (a `PopScope` on a step) does so, else [back].
  /// [back] restores a snapshot and asks no page.
  void stepBack() {
    final route = _topRoute();
    if (route != null &&
        (route.popDisposition == RoutePopDisposition.doNotPop ||
            route.willHandlePopInternally)) {
      unawaited(_askPage(route.navigator!));
    } else {
      back();
    }
  }

  /// The page is answering [stepBack]: a place it moves to now is a step back.
  bool _stepping = false;

  Future<void> _askPage(NavigatorState navigator) async {
    _stepping = true;
    await navigator.maybePop();
    // The router reports the move of a page (a `replace`) before this frame
    // ends. Later moves are the user's own.
    await WidgetsBinding.instance.endOfFrame;
    _stepping = false;
  }

  /// The route on screen, in the innermost navigator the router shows.
  Route<Object?>? _topRoute() {
    var key = _router.routerDelegate.navigatorKey;
    var match = _router.routerDelegate.currentConfiguration.matches.lastOrNull;
    while (match is ShellRouteMatch) {
      key = match.navigatorKey;
      match = match.matches.lastOrNull;
    }
    Route<Object?>? top;
    // Stops at the first route it is asked about, so nothing is popped.
    key.currentState?.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  void _moveTo(int target) {
    if (target < 0 || target >= _entries.length) return;
    // Index first: the router notification for this jump then matches the
    // current entry and is not recorded as a new visit.
    _index = target;
    final restored = _withLiveCompleters(_entries[target]);
    _entries[target] = restored;
    _router.restore(restored);
    notifyListeners();
  }

  void _onRouteChanged() {
    final current = _router.routerDelegate.currentConfiguration;
    final parts = _partsOf(current);
    final key = parts.join('|');
    final here = _partsOf(_entries[_index]);
    if (key == here.join('|')) {
      // Same place: keep the newest snapshot (its completers are the live ones).
      _entries[_index] = current;
      return;
    }
    if (here.join('|') == _gone) {
      _entries[_index] = current;
      _dropGone();
      notifyListeners();
      return;
    }
    if (_index > 0 &&
        here.length == parts.length + 1 &&
        key == _keyOf(_entries[_index - 1]) &&
        _isPrefix(parts, here) &&
        _sameBase(current, _entries[_index])) {
      // A real pop: the new place is the current one minus its last pushed
      // page and equals the previous entry. One step back, forward stays.
      // Anything else that lands on the previous place (tab ping-pong,
      // X -> A -> B -> A, `go` to the list from its pushed detail) is a new
      // visit.
      _index--;
      _entries[_index] = current;
      notifyListeners();
      return;
    }
    if (here.length == parts.length + 1 &&
        _isPrefix(parts, here) &&
        _sameBase(current, _entries[_index])) {
      // A page left by itself (its plugin went away, a closing screen): the
      // new place is the current one minus its last pushed page, but the
      // previous entry is something else. It is not a new visit: the entry
      // is replaced, or Back would restore the dead page and trap the user.
      // Forward entries stay, as after a real pop: a page that closed did
      // not start a new path. An equal next entry is dropped, so two equal
      // entries never stand side by side (an equal previous one is the real
      // pop above).
      _entries[_index] = current;
      if (_index + 1 < _entries.length && _keyOf(_entries[_index + 1]) == key) {
        _entries.removeAt(_index + 1);
      }
      notifyListeners();
      return;
    }
    if (_isPushReplacement(here, parts) &&
        _sameBase(current, _entries[_index])) {
      // The new page took the old one's place, so it takes its entry too: Back
      // would otherwise restore a page that moves on again and trap the user.
      // Forward entries stay, like a browser's `location.replace`.
      _entries[_index] = current;
      notifyListeners();
      return;
    }
    if (_stepping) {
      // A page that keeps its steps in the location (Folders levels) moved up.
      // As a new visit, the next Back would restore the level just left, that
      // page would move up again, and Back would trap the user between the two.
      if (_index > 0 && key == _keyOf(_entries[_index - 1])) {
        _index--;
      } else if (canGoForward && key == _keyOf(_entries[_index + 1])) {
        _entries.removeAt(_index + 1);
      }
      _entries[_index] = current;
      notifyListeners();
      return;
    }
    _entries
      ..removeRange(_index + 1, _entries.length)
      ..add(current);
    if (_entries.length > _maxEntries) _entries.removeAt(0);
    _index = _entries.length - 1;
    notifyListeners();
  }

  /// Identity of a place: the base location plus every pushed page (its key
  /// and location), outermost first. Completers are left out on purpose: a
  /// restored entry gets new ones.
  static String _keyOf(RouteMatchList list) => _partsOf(list).join('|');

  /// Whether only the last pushed page differs, under a new page key
  /// (`replace` keeps the key and stays a new visit). The first part is the
  /// base location, not a pushed page.
  static bool _isPushReplacement(List<String> from, List<String> to) {
    if (from.length != to.length || to.length < 2) return false;
    String pageKey(String part) => part.substring(0, part.indexOf('@'));
    return _isPrefix(to.sublist(0, to.length - 1), from) &&
        pageKey(from.last) != pageKey(to.last);
  }

  static bool _isPrefix(List<String> prefix, List<String> full) {
    for (var i = 0; i < prefix.length; i++) {
      if (prefix[i] != full[i]) return false;
    }
    return true;
  }

  /// Whether [a] and [b] share their base route matches object for object.
  /// A pop removes the last pushed page from the router's list and keeps the
  /// other matches; `go` parses a new list, so the same places reached by a
  /// navigation come with new objects.
  static bool _sameBase(RouteMatchList a, RouteMatchList b) {
    List<RouteMatch> base(List<RouteMatchBase> matches) => [
      for (final m in matches)
        if (m is ShellRouteMatch)
          ...base(m.matches)
        // reuse-ok: router-top-location: desktop history, the other owner of route matches
        else if (m is RouteMatch && m is! ImperativeRouteMatch)
          m,
    ];
    final x = base(a.matches);
    final y = base(b.matches);
    if (x.length != y.length) return false;
    for (var i = 0; i < x.length; i++) {
      if (!identical(x[i], y[i])) return false;
    }
    return true;
  }

  static List<String> _partsOf(RouteMatchList list) {
    final parts = <String>[list.uri.toString()];
    void walk(List<RouteMatchBase> matches) {
      for (final m in matches) {
        // reuse-ok: router-top-location: desktop history, the other owner of route matches
        if (m is ImperativeRouteMatch) {
          parts.add('${m.pageKey.value}@${m.matches.uri}');
        } else if (m is ShellRouteMatch) {
          walk(m.matches);
        }
      }
    }

    walk(list.matches);
    return parts;
  }

  /// [list] with a fresh [Completer] in every pushed page whose completer
  /// already completed (the page was popped): completing it again on the next
  /// pop would throw "Future already completed". Page keys are kept.
  static RouteMatchList _withLiveCompleters(RouteMatchList list) {
    List<RouteMatchBase> fix(List<RouteMatchBase> matches) => [
      for (final m in matches)
        // reuse-ok: router-top-location: desktop history, the other owner of route matches
        if (m is ImperativeRouteMatch && m.completer.isCompleted)
          // reuse-ok: router-top-location: desktop history, the other owner of route matches
          ImperativeRouteMatch(
            pageKey: m.pageKey,
            matches: m.matches,
            completer: Completer<Object?>(),
          )
        else if (m is ShellRouteMatch)
          ShellRouteMatch(
            route: m.route,
            matches: fix(m.matches),
            matchedLocation: m.matchedLocation,
            pageKey: m.pageKey,
            navigatorKey: m.navigatorKey,
          )
        else
          m,
    ];
    return RouteMatchList(
      matches: fix(list.matches),
      uri: list.uri,
      extra: list.extra,
      error: list.error,
      pathParameters: list.pathParameters,
    );
  }

  @override
  void dispose() {
    _router.routerDelegate.removeListener(_onRouteChanged);
    super.dispose();
  }
}
