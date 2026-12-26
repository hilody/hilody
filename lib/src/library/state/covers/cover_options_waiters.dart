import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../shown_cover_provider.dart';

/// The first value of [provider].
Future<T> firstAsync<T>(Ref ref, ProviderListenable<AsyncValue<T>> provider) {
  final done = Completer<T>();
  _listenUntilDone<AsyncValue<T>>(ref, provider, done, (next) {
    if (next.hasValue) {
      done.complete(next.value as T);
    } else if (next.hasError) {
      done.completeError(next.error!, next.stackTrace);
    }
  });
  return done.future;
}

Future<ShownCover> firstSettled(
  Ref ref,
  ProviderListenable<ShownCover> provider,
) {
  final done = Completer<ShownCover>();
  _listenUntilDone<ShownCover>(ref, provider, done, (next) {
    if (next is! ShownCoverLoading) done.complete(next);
  });
  return done.future;
}

/// Listens to [provider] only until [done] completes, so a long list does not
/// keep every query it asked once alive.
void _listenUntilDone<S>(
  Ref ref,
  ProviderListenable<S> provider,
  Completer<Object?> done,
  void Function(S) onValue,
) {
  // The dialog may close between two reads of one load.
  if (!ref.mounted) {
    done.completeError(StateError('cover options disposed'));
    return;
  }
  ProviderSubscription<S>? sub;
  sub = ref.listen<S>(provider, (_, next) {
    if (done.isCompleted) return;
    onValue(next);
    if (done.isCompleted) sub?.close();
  }, fireImmediately: true);
  // Done on the first call, before `sub` was assigned.
  if (done.isCompleted) sub.close();
}
