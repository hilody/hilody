import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../data/link/link_pattern_match.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/link/pasted_link.dart';
import '../online_browse_providers.dart';
import '../online_data_providers.dart';
import '../search/rate_limit_window.dart';
import 'link_open_state.dart';
import 'link_pattern_provider.dart';

typedef LinkKey = ({String installId, String text});

final _log = Logger('online.link');

/// Opens a pasted link with the one source it was pasted for. Every step
/// fails closed to [LinkNoMatch] and runs nothing after it: shape check,
/// the source offers `resolve` and has a pattern, its scripts are ready,
/// the pattern matches (in a killable isolate), then `resolve`. Never logs
/// the link or the pattern.
///
/// The capabilities, pattern and scripts are watched: a change (a plugin
/// update or removal) restarts from the first step.
class LinkOpenController extends Notifier<LinkOpenState> {
  LinkOpenController(this.key);

  final LinkKey key;
  int _gen = 0;
  RunCancel? _cancel;
  LinkMatchHandle? _match;
  bool _inFlight = false;
  bool _cutOff = false;
  int _pluginRetries = 0;

  @override
  LinkOpenState build() {
    _abort();
    ref.onDispose(_abort);
    ref.onCancel(_onCancel);
    ref.onResume(_onResume);
    final link = checkPastedLink(key.installId, key.text);
    if (link == null) return const LinkNoMatch();
    final caps = ref.watch(onlineCapabilitiesProvider(key.installId));
    final pattern = ref.watch(linkPatternProvider(key.installId));
    if (caps == null || !caps.resolve || pattern == null) {
      return const LinkNoMatch();
    }
    final source = ref.watch(onlineSourceScriptsProvider(key.installId));
    if (source is SourceScriptsLoading) return const LinkChecking();
    if (source is! SourceReady) return const LinkNoMatch();
    final matcher = ref.read(linkMatcherProvider);
    unawaited(_run(matcher, link, pattern, source));
    return const LinkChecking();
  }

  /// Asks again after a failure, unless the source said when to wait for.
  void retry() {
    final s = state;
    if (s is! LinkFailed) return;
    final at = s.retryAt;
    if (at != null && DateTime.now().isBefore(at)) return;
    _pluginRetries = 0;
    ref.invalidateSelf();
  }

  void _abort() {
    _gen++;
    _cancel?.cancel();
    _cancel = null;
    _match?.cancel();
    _match = null;
    _inFlight = false;
  }

  Future<void> _run(
    LinkMatcher matcher,
    CheckedLink link,
    String pattern,
    SourceReady source,
  ) async {
    final gen = _gen;
    final cancel = _cancel = RunCancel();
    final handle = _match = LinkMatchHandle();
    _inFlight = true;
    LinkOpenState next;
    try {
      // Never write the state before `build` has returned.
      await Future<void>.value();
      if (gen != _gen) return;
      final matched = await matcher(pattern, link.normalized, handle: handle);
      if (gen != _gen || !ref.mounted) return;
      // The plugin may have changed or gone while the match ran.
      final stillSame =
          ref.read(linkPatternProvider(key.installId)) == pattern &&
          ref.read(onlineSourceScriptsProvider(key.installId)) == source;
      if (!stillSame) {
        // A watched value changed: the scheduled rebuild decides.
        _inFlight = false;
        ref.invalidateSelf();
        return;
      }
      if (!matched) {
        _finish(const LinkNoMatch());
        return;
      }
      final result = await ref
          .read(onlineBrowseClientProvider)
          .resolve(source.scripts, link, cancel: cancel);
      if (gen != _gen || !ref.mounted) return;
      switch (result) {
        case OnlineAbandoned():
          return;
        case OnlineOk(:final value):
          next = LinkResolved(
            value,
            link.normalized.replaceFirst(RegExp('^https://'), ''),
          );
        case OnlineFailed(:final failure):
          if (failure.kind == OnlineFailureKind.pluginChanged &&
              _pluginRetries < 1) {
            _pluginRetries++;
            _inFlight = false;
            ref.invalidateSelf();
            return;
          }
          next = _viewOf(failure);
      }
    } on Object catch (e, st) {
      if (gen != _gen || !ref.mounted) return;
      // The type only: a message may hold the link or the pattern.
      _log.severe('link open crashed: ${e.runtimeType}', null, st);
      next = const LinkFailed(OnlineFailure(OnlineFailureKind.internal));
    }
    _finish(next);
  }

  LinkOpenState _viewOf(OnlineFailure failure) {
    switch (failure.kind) {
      case OnlineFailureKind.gone:
      case OnlineFailureKind.invalidOutput:
      case OnlineFailureKind.unsupported:
      case OnlineFailureKind.noScript:
      case OnlineFailureKind.blockedHost:
        return const LinkNoMatch();
      default:
        final now = DateTime.now();
        final at = retryAtOf(failure, now);
        return LinkFailed(failure, retryAt: at, span: rateSpanOf(at, now));
    }
  }

  void _finish(LinkOpenState next) {
    _inFlight = false;
    _pluginRetries = 0;
    state = next;
  }

  // Life-cycle callbacks may not touch the state: they only set flags.
  void _onCancel() {
    _cutOff = _inFlight;
    _abort();
  }

  void _onResume() {
    if (!_cutOff) return;
    _cutOff = false;
    scheduleMicrotask(() {
      if (ref.mounted && state is LinkChecking) ref.invalidateSelf();
    });
  }
}

final linkOpenProvider = NotifierProvider.autoDispose
    .family<LinkOpenController, LinkOpenState, LinkKey>(LinkOpenController.new);
