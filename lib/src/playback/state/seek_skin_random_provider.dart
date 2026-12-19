import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../domain/playback_views.dart';
import '../domain/repeat_mode.dart';
import '../domain/seek_skin_random.dart';
import '../domain/seek_style_choice.dart';
import '../domain/seek_style_draw.dart';
import '../domain/seek_style_resolver.dart';
import '../domain/skin_seek_style.dart';
import 'installed_seek_styles_provider.dart';
import 'installed_skin_seek_styles_provider.dart';
import 'player_ready.dart';
import 'queue_view_provider.dart';
import 'seek_bar_style_provider.dart';
import 'seek_skin_providers.dart';
import 'waveform_providers.dart';

final _log = Logger('seek_skin_random');

/// Random index generator used by [seekRandomStateProvider]; tests override it
/// for deterministic picks.
final seekSkinRandomPickProvider = Provider<SeekRandomPickFn>((ref) {
  final random = Random();
  return random.nextInt;
});

/// Derives the current / next queue entry pair from [QueueView] using the same
/// [waveformWantOf] rule the waveform loader watches, plus end-of-pass
/// detection for [RepeatMode.allShuffled] so a standby skin can still be
/// preloaded before the new shuffled pass starts.
SeekRandomQueuePair seekRandomQueuePairOf(QueueView view) {
  final want = waveformWantOf(view);
  final current = view.current;
  final countedRepeat = view.repeatTimes > 0;
  final unknownNext =
      !countedRepeat &&
      want.currentEntry != null &&
      want.nextEntry == null &&
      view.repeat == RepeatMode.allShuffled &&
      current != null &&
      current == view.items.length - 1 &&
      view.items.length > 1;
  return SeekRandomQueuePair(
    currentEntry: want.currentEntry,
    nextEntry: countedRepeat ? null : want.nextEntry,
    hasUnknownNext: unknownNext,
  );
}

/// Current and next queue entry pair for random-per-song selection and
/// preloading.
///
/// Waits for [playerCreatedProvider] before touching [queueViewProvider] so
/// reading random-skin state during a widget build never instantiates
/// [playerControllerProvider].
final seekRandomQueuePairProvider = Provider<SeekRandomQueuePair>((ref) {
  if (!ref.watch(playerCreatedProvider)) return SeekRandomQueuePair.none;
  final view = ref.watch(queueViewProvider).value;
  return view == null ? SeekRandomQueuePair.none : seekRandomQueuePairOf(view);
});

/// In-memory random-per-song skin state and mutation commands.
///
/// Keeps picks in memory per queue entry id (never writes to
/// `playback.seek_bar_style` per song), avoids repeating the skin just shown,
/// replaces broken/removed picks, pre-picks for the next entry, and turns
/// `playback.seek_skin_random` off when removing a skin leaves fewer than two
/// readable skins.
final seekRandomStateProvider =
    NotifierProvider<SeekRandomStateNotifier, SeekRandomState>(
      SeekRandomStateNotifier.new,
    );

class SeekRandomStateNotifier extends Notifier<SeekRandomState> {
  int? _lastShownEntryId;
  String? _lastShownSkinId;
  ({int? entryId, String skinId})? _undoSnapshot;
  ({int? entryId, String skinId, bool hadCurrentEntry})? _pendingNext;
  int? _pendingEntryId;
  Set<String>? _knownInstalledIds;
  int _changeVersion = 0;
  bool _mutatingSettings = false;

  /// Monotonic counter incremented on every user or system change to the
  /// stored seek bar style or random-per-song flag. Callers running an async
  /// operation (such as app-scoped "Install and use") snapshot this before
  /// awaiting and skip applying their choice if it changed in the meantime.
  int get changeVersion => _changeVersion;
  ProviderSubscription<AsyncValue<InstalledSkinSeekStyles>>? _installedSub;
  ProviderSubscription<SkinDecodeFailures>? _failuresSub;
  ProviderSubscription<SeekRandomQueuePair>? _queueSub;

  void _attachActiveSubscriptions() {
    if (_installedSub != null) return;
    _installedSub = ref.listen(
      installedSkinSeekStylesProvider,
      _onInstalledChanged,
    );
    _failuresSub = ref.listen(
      skinDecodeFailuresProvider,
      (_, _) => _reconcile(),
    );
    _queueSub = ref.listen(
      seekRandomQueuePairProvider,
      (_, next) => _onQueueChanged(next),
    );
    final installedAsync = _installedSub!.read();
    if (installedAsync.hasValue && !installedAsync.hasError) {
      _knownInstalledIds = installedAsync.requireValue.byId.keys.toSet();
    }
  }

  void _detachActiveSubscriptions() {
    _installedSub?.close();
    _installedSub = null;
    _failuresSub?.close();
    _failuresSub = null;
    _queueSub?.close();
    _queueSub = null;
    _knownInstalledIds = null;
  }

  @override
  SeekRandomState build() {
    ref.onDispose(_detachActiveSubscriptions);
    ref.listen(seekSkinRandomProvider, _onRandomFlagChanged);
    ref.listen(seekStyleChoiceProvider, (_, _) {
      if (!_mutatingSettings) _changeVersion++;
    });

    if (!ref.read(seekSkinRandomProvider)) {
      return SeekRandomState.off;
    }
    _attachActiveSubscriptions();
    return _initialState(
      enabled: true,
      installedAsync: _installedSub!.read(),
      failures: _failuresSub!.read(),
      pair: _queueSub!.read(),
    );
  }

  InstalledSkinSeekStyles? _confirmedInstalled(
    AsyncValue<InstalledSkinSeekStyles> async,
  ) => async.hasValue && !async.hasError && !async.isLoading
      ? async.requireValue
      : null;

  Future<void> _runSettingsWrites(List<Future<void>> Function() start) {
    _mutatingSettings = true;
    final List<Future<void>> writes;
    try {
      writes = start();
    } finally {
      _mutatingSettings = false;
    }
    return writes.isEmpty ? Future.value() : Future.wait(writes).then((_) {});
  }

  SeekRandomState _initialState({
    required bool enabled,
    required AsyncValue<InstalledSkinSeekStyles> installedAsync,
    required SkinDecodeFailures failures,
    required SeekRandomQueuePair pair,
  }) {
    if (!enabled || !installedAsync.hasValue || installedAsync.hasError) {
      return SeekRandomState.off;
    }
    final installed = installedAsync.requireValue;
    final readable = readableRandomSkins(
      installed,
      failures.reconciled(installed.byId),
    );
    if (readable.length < minReadableSkinsForRandom) return SeekRandomState.off;
    final pickFn = ref.read(seekSkinRandomPickProvider);
    final cur = pickRandomSkin(
      readable,
      excludeInstallId: _lastShownSkinId,
      nextInt: pickFn,
    );
    if (cur == null) return SeekRandomState.off;
    _lastShownSkinId = cur.installId;
    if (pair.currentEntry != null) _lastShownEntryId = pair.currentEntry;
    final nxt = pair.wantsNext
        ? pickRandomSkin(
            readable,
            excludeInstallId: cur.installId,
            nextInt: pickFn,
          )
        : null;
    return SeekRandomState(
      current: cur,
      next: nxt,
      currentEntryId: pair.currentEntry,
      nextEntryId: pair.nextEntry,
    );
  }

  /// Turns random-per-song on or off.
  ///
  /// Turning on requires at least two installed readable skins, records the
  /// current `playback.seek_bar_style` as `playback.seek_skin_before_random`,
  /// and enables `playback.seek_skin_random`. Turning off restores the style
  /// before random (falling back to default Bars if that skin was removed).
  Future<bool> setEnabled(bool enabled) {
    if (enabled) {
      final installedAsync = ref.read(installedSkinSeekStylesProvider);
      final installed = installedAsync.hasValue && !installedAsync.hasError
          ? installedAsync.requireValue
          : null;
      if (installed == null) return Future.value(false);
      final failures = ref
          .read(skinDecodeFailuresProvider)
          .reconciled(installed.byId);
      if (readableRandomSkins(installed, failures).length <
          minReadableSkinsForRandom) {
        return Future.value(false);
      }
      final currentChoice = ref.read(seekStyleChoiceProvider);
      if (currentChoice case SkinSeekStyle(:final installId)) {
        _lastShownSkinId = installId;
      }
      _undoSnapshot = null;
      _pendingNext = null;
      _pendingEntryId = null;
      _changeVersion++;
      return _runSettingsWrites(
        () => [
          ref.read(seekSkinBeforeRandomProvider.notifier).set(currentChoice),
          ref.read(seekSkinRandomProvider.notifier).set(true),
        ],
      ).then((_) => true);
    }
    _undoSnapshot = null;
    _pendingNext = null;
    _pendingEntryId = null;
    _changeVersion++;
    final confirmedById = _confirmedInstalled(
      ref.read(installedSkinSeekStylesProvider),
    )?.byId;
    final restored = resolveStyleBeforeRandom(
      ref.read(seekSkinBeforeRandomProvider),
      ref.read(seekStyleChoiceProvider),
      confirmedById,
    );
    return _runSettingsWrites(
      () => [
        if (ref.read(seekStyleChoiceProvider) != restored)
          ref.read(seekStyleChoiceProvider.notifier).set(restored),
        ref.read(seekSkinBeforeRandomProvider.notifier).set(null),
        ref.read(seekSkinRandomProvider.notifier).set(false),
      ],
    ).then((_) => true);
  }

  /// Applies a manual style choice (tapping a card or pressing "Use" in
  /// preview / store). Turns random-per-song off when it was on and reports
  /// [SeekStyleSelectionResult.turnedOffRandom] so the caller can inform the
  /// user and restore both style and switch on Undo.
  SeekStyleSelectionResult chooseStyle(SeekStyleChoice next) {
    final wasRandomStored = ref.read(seekSkinRandomProvider);
    final int readableCount;
    if (wasRandomStored) {
      final installedAsync = ref.read(installedSkinSeekStylesProvider);
      readableCount = installedAsync.hasValue && !installedAsync.hasError
          ? readableRandomSkins(
              installedAsync.requireValue,
              ref
                  .read(skinDecodeFailuresProvider)
                  .reconciled(installedAsync.requireValue.byId),
            ).length
          : minReadableSkinsForRandom;
    } else {
      readableCount = 0;
    }
    final turnedOffRandom =
        wasRandomStored && readableCount >= minReadableSkinsForRandom;
    final previousChoice = ref.read(seekStyleChoiceProvider);
    final previousBeforeRandom = ref.read(seekSkinBeforeRandomProvider);
    if (!wasRandomStored && previousChoice == next) {
      return SeekStyleSelectionResult(
        changed: false,
        turnedOffRandom: false,
        previousRandomStored: false,
        previousChoice: previousChoice,
        previousBeforeRandom: previousBeforeRandom,
        changeVersion: _changeVersion,
        persisted: Future.value(),
      );
    }
    if (turnedOffRandom && state.current != null) {
      _undoSnapshot = (
        entryId: state.currentEntryId,
        skinId: state.current!.installId,
      );
    } else {
      _undoSnapshot = null;
    }
    _pendingNext = null;
    _pendingEntryId = null;
    final version = ++_changeVersion;
    final persisted = _runSettingsWrites(
      () => [
        if (wasRandomStored) ...[
          ref.read(seekSkinRandomProvider.notifier).set(false),
          ref.read(seekSkinBeforeRandomProvider.notifier).set(null),
        ],
        if (previousChoice != next)
          ref.read(seekStyleChoiceProvider.notifier).set(next),
      ],
    );
    return SeekStyleSelectionResult(
      changed: true,
      turnedOffRandom: turnedOffRandom,
      previousRandomStored: wasRandomStored,
      previousChoice: previousChoice,
      previousBeforeRandom: previousBeforeRandom,
      changeVersion: version,
      persisted: persisted,
    );
  }

  /// Undoes [result] if no later style or random change has superseded
  /// [applied], restoring both the prior style choice and the random switch.
  Future<void> undoChooseStyle(
    SeekStyleSelectionResult result, {
    required SeekStyleChoice applied,
  }) {
    if (!result.changed || result.changeVersion != _changeVersion) {
      return Future.value();
    }
    if (ref.read(seekStyleChoiceProvider) != applied ||
        ref.read(seekSkinRandomProvider)) {
      return Future.value();
    }
    _changeVersion++;
    final confirmedInstalled = _confirmedInstalled(
      ref.read(installedSkinSeekStylesProvider),
    );
    final confirmedById = confirmedInstalled?.byId;
    final restoredChoice = resolveStyleBeforeRandom(
      result.previousChoice,
      result.previousChoice,
      confirmedById,
    );
    final restoredBeforeRandom = result.previousBeforeRandom == null
        ? null
        : resolveStyleBeforeRandom(
            result.previousBeforeRandom,
            restoredChoice,
            confirmedById,
          );
    final hasEnoughReadable =
        confirmedInstalled == null ||
        readableRandomSkins(
              confirmedInstalled,
              ref
                  .read(skinDecodeFailuresProvider)
                  .reconciled(confirmedInstalled.byId),
            ).length >=
            minReadableSkinsForRandom;
    final canRestoreRandom = result.turnedOffRandom
        ? hasEnoughReadable
        : result.previousRandomStored;
    return _runSettingsWrites(
      () => [
        if (ref.read(seekStyleChoiceProvider) != restoredChoice)
          ref.read(seekStyleChoiceProvider.notifier).set(restoredChoice),
        if (canRestoreRandom) ...[
          ref
              .read(seekSkinBeforeRandomProvider.notifier)
              .set(restoredBeforeRandom),
          ref.read(seekSkinRandomProvider.notifier).set(true),
        ],
      ],
    );
  }

  void _onRandomFlagChanged(bool? previous, bool next) {
    if (!_mutatingSettings) _changeVersion++;
    _pendingNext = null;
    _pendingEntryId = null;
    if (!next) {
      _detachActiveSubscriptions();
      state = SeekRandomState.off;
      return;
    }
    _attachActiveSubscriptions();
    final installedAsync = _installedSub!.read();
    if (!installedAsync.hasValue || installedAsync.hasError) {
      state = SeekRandomState.off;
      return;
    }
    final installed = installedAsync.requireValue;
    final failures = _failuresSub!.read().reconciled(installed.byId);
    final readable = readableRandomSkins(installed, failures);
    if (readable.length < minReadableSkinsForRandom) {
      state = SeekRandomState.off;
      return;
    }
    final pair = _queueSub!.read();
    final pickFn = ref.read(seekSkinRandomPickProvider);
    final snap = _undoSnapshot;
    _undoSnapshot = null;
    InstalledSkinSeekStyle? cur;
    if (snap != null && snap.entryId == pair.currentEntry) {
      for (final skin in readable) {
        if (skin.installId == snap.skinId) {
          cur = skin;
          break;
        }
      }
    }
    if (cur == null) {
      final before =
          ref.read(seekSkinBeforeRandomProvider) ??
          ref.read(seekStyleChoiceProvider);
      final excludeId = before is SkinSeekStyle
          ? before.installId
          : _lastShownSkinId;
      cur = pickRandomSkin(
        readable,
        excludeInstallId: excludeId,
        nextInt: pickFn,
      );
    }
    if (cur == null) {
      state = SeekRandomState.off;
      return;
    }
    _lastShownSkinId = cur.installId;
    if (pair.currentEntry != null) _lastShownEntryId = pair.currentEntry;
    final nxt = pair.wantsNext
        ? pickRandomSkin(
            readable,
            excludeInstallId: cur.installId,
            nextInt: pickFn,
          )
        : null;
    state = SeekRandomState(
      current: cur,
      next: nxt,
      currentEntryId: pair.currentEntry,
      nextEntryId: pair.nextEntry,
    );
  }

  void _onInstalledChanged(
    AsyncValue<InstalledSkinSeekStyles>? previous,
    AsyncValue<InstalledSkinSeekStyles> next,
  ) {
    if (next.hasError) {
      _pendingNext = null;
      _pendingEntryId = null;
      state = SeekRandomState.off;
      return;
    }
    if (!next.hasValue) {
      _deferIfEntryChanged(ref.read(seekRandomQueuePairProvider));
      return;
    }
    final installed = next.requireValue;
    final nextIds = installed.byId.keys.toSet();
    final prevIds = _knownInstalledIds;
    final removedIds = prevIds == null
        ? const <String>{}
        : prevIds.difference(nextIds);
    _knownInstalledIds = nextIds;
    final failures = ref
        .read(skinDecodeFailuresProvider)
        .reconciled(installed.byId);
    final readable = readableRandomSkins(installed, failures);
    if (removedIds.isNotEmpty &&
        ref.read(seekSkinRandomProvider) &&
        readable.length < minReadableSkinsForRandom) {
      _turnOffOnRemoval(installed.byId);
      return;
    }
    _resolve(installedOverride: installed, failuresOverride: failures);
  }

  void _turnOffOnRemoval(Map<String, InstalledSkinSeekStyle> installedById) {
    _undoSnapshot = null;
    _pendingNext = null;
    _pendingEntryId = null;
    _changeVersion++;
    final restored = resolveStyleBeforeRandom(
      ref.read(seekSkinBeforeRandomProvider),
      ref.read(seekStyleChoiceProvider),
      installedById,
    );
    unawaited(
      _runSettingsWrites(
        () => [
          if (ref.read(seekStyleChoiceProvider) != restored)
            ref.read(seekStyleChoiceProvider.notifier).set(restored),
          ref.read(seekSkinBeforeRandomProvider.notifier).set(null),
          ref.read(seekSkinRandomProvider.notifier).set(false),
        ],
      ).catchError((Object e, StackTrace st) {
        _log.warning('turning off random skin after removal failed: $e', e, st);
      }),
    );
    state = SeekRandomState.off;
  }

  void _onQueueChanged(SeekRandomQueuePair pair) {
    if (!ref.read(seekSkinRandomProvider)) return;
    final installedAsync = ref.read(installedSkinSeekStylesProvider);
    if (installedAsync.hasError) {
      _pendingNext = null;
      _pendingEntryId = null;
      if (state != SeekRandomState.off) state = SeekRandomState.off;
      return;
    }
    if (!installedAsync.hasValue) {
      _deferIfEntryChanged(pair);
      return;
    }
    _resolve(
      pairOverride: pair,
      installedOverride: installedAsync.requireValue,
    );
  }

  void _reconcile() {
    if (!ref.read(seekSkinRandomProvider)) {
      _pendingNext = null;
      _pendingEntryId = null;
      if (state != SeekRandomState.off) state = SeekRandomState.off;
      return;
    }
    final installedAsync = ref.read(installedSkinSeekStylesProvider);
    if (installedAsync.hasError) {
      _pendingNext = null;
      _pendingEntryId = null;
      if (state != SeekRandomState.off) state = SeekRandomState.off;
      return;
    }
    if (!installedAsync.hasValue) {
      _deferIfEntryChanged(ref.read(seekRandomQueuePairProvider));
      return;
    }
    _resolve(installedOverride: installedAsync.requireValue);
  }

  /// While the installed skin list is reloading without a value, keep the old
  /// skin only for the same entry (or adopt the cold-start idle pick once) if
  /// it has not failed decode. Any entry change stashes a matching, healthy
  /// pre-picked next skin (keeping its preload key alive while pending) and
  /// drops `current` to null so the new track never shows the previous track's
  /// skin.
  void _deferIfEntryChanged(SeekRandomQueuePair pair) {
    if (!ref.read(seekSkinRandomProvider)) return;
    final failures = ref.read(skinDecodeFailuresProvider);
    if (pair.currentEntry == null) {
      if (state.current != null) {
        if (failures.isFailed(state.current!)) {
          state = SeekRandomState.off;
        } else if (state.currentEntryId != null ||
            state.next != null ||
            state.pendingPreload != null) {
          state = SeekRandomState(
            current: state.current,
            next: null,
            currentEntryId: null,
            nextEntryId: null,
          );
        }
      } else if (state != SeekRandomState.off) {
        state = SeekRandomState.off;
      }
      _pendingNext = null;
      _pendingEntryId = null;
      return;
    }
    if (state.current != null) {
      if (pair.currentEntry == state.currentEntryId) {
        if (failures.isFailed(state.current!)) {
          _pendingNext = null;
          _pendingEntryId = pair.currentEntry;
          state = SeekRandomState.off;
          return;
        }
        final existingNext = state.next;
        final keepNext =
            pair.wantsNext &&
            existingNext != null &&
            !failures.isFailed(existingNext);
        final nextSkin = keepNext ? existingNext : null;
        final nextEntryId = keepNext ? pair.nextEntry : null;
        if (nextSkin != state.next ||
            nextEntryId != state.nextEntryId ||
            state.pendingPreload != null) {
          state = SeekRandomState(
            current: state.current,
            next: nextSkin,
            currentEntryId: state.currentEntryId,
            nextEntryId: nextEntryId,
          );
        }
        return;
      }
      if (state.currentEntryId == null && _lastShownEntryId == null) {
        if (failures.isFailed(state.current!)) {
          _pendingNext = null;
          _pendingEntryId = pair.currentEntry;
          state = SeekRandomState.off;
          return;
        }
        _lastShownEntryId = pair.currentEntry;
        state = SeekRandomState(
          current: state.current,
          next: null,
          currentEntryId: pair.currentEntry,
          nextEntryId: null,
        );
        return;
      }
      final nextSkin = state.next;
      final previousId = _lastShownSkinId ?? state.current?.installId;
      final matchesNext =
          nextSkin != null &&
          nextSkin.installId != previousId &&
          !failures.isFailed(nextSkin) &&
          ((state.nextEntryId != null &&
                  pair.currentEntry == state.nextEntryId) ||
              (state.nextEntryId == null && state.currentEntryId != null));
      if (matchesNext) {
        _pendingNext = (
          entryId: state.nextEntryId,
          skinId: nextSkin.installId,
          hadCurrentEntry: state.currentEntryId != null,
        );
        _pendingEntryId = pair.currentEntry;
        state = SeekRandomState(pendingPreload: nextSkin);
      } else {
        _pendingNext = null;
        _pendingEntryId = pair.currentEntry;
        state = SeekRandomState.off;
      }
      return;
    }
    if (_pendingNext != null) {
      if (pair.currentEntry != _pendingEntryId) {
        _pendingNext = null;
        _pendingEntryId = pair.currentEntry;
        if (state != SeekRandomState.off) state = SeekRandomState.off;
      } else if (state.pendingPreload != null &&
          failures.isFailed(state.pendingPreload!)) {
        _pendingNext = null;
        state = SeekRandomState.off;
      }
    } else if (state != SeekRandomState.off) {
      state = SeekRandomState.off;
    }
  }

  void _resolve({
    SeekRandomQueuePair? pairOverride,
    required InstalledSkinSeekStyles installedOverride,
    SkinDecodeFailures? failuresOverride,
  }) {
    if (!ref.read(seekSkinRandomProvider)) {
      _pendingNext = null;
      _pendingEntryId = null;
      if (state != SeekRandomState.off) state = SeekRandomState.off;
      return;
    }
    final failures =
        failuresOverride ??
        ref.read(skinDecodeFailuresProvider).reconciled(installedOverride.byId);
    final readable = readableRandomSkins(installedOverride, failures);
    if (readable.length < minReadableSkinsForRandom) {
      _pendingNext = null;
      _pendingEntryId = null;
      if (state != SeekRandomState.off) state = SeekRandomState.off;
      return;
    }
    final readableById = {for (final s in readable) s.installId: s};
    final SeekRandomQueuePair pair =
        pairOverride ?? ref.read(seekRandomQueuePairProvider);
    final pickFn = ref.read(seekSkinRandomPickProvider);
    final pendingNext = _pendingNext;
    _pendingNext = null;
    _pendingEntryId = null;

    // Queue empty / idle: keep the current skin shown (so idle surfaces stay
    // stable), drop any next preload, and preserve `_lastShownEntryId` so the
    // next track loaded later still gets a fresh pick.
    if (pair.currentEntry == null) {
      final InstalledSkinSeekStyle cur;
      if (state.current != null &&
          readableById.containsKey(state.current!.installId)) {
        cur = readableById[state.current!.installId]!;
      } else if (state.next != null &&
          readableById.containsKey(state.next!.installId) &&
          state.next!.installId != _lastShownSkinId) {
        cur = readableById[state.next!.installId]!;
      } else {
        cur = pickRandomSkin(
          readable,
          excludeInstallId: _lastShownSkinId,
          nextInt: pickFn,
        )!;
      }
      _lastShownSkinId = cur.installId;
      state = SeekRandomState(
        current: cur,
        next: null,
        currentEntryId: null,
        nextEntryId: null,
      );
      return;
    }

    // Same queue entry (pause, seek, repeat-one, counted repeat, queue edit
    // behind current, or skin list refresh on the same song): keep current skin
    // if still readable, replace if unreadable, and keep an existing readable
    // next pick across queue edits when it differs from current.
    if (state.current != null && pair.currentEntry == state.currentEntryId) {
      final InstalledSkinSeekStyle cur;
      if (readableById.containsKey(state.current!.installId)) {
        cur = readableById[state.current!.installId]!;
      } else if (state.next != null &&
          readableById.containsKey(state.next!.installId) &&
          state.next!.installId != _lastShownSkinId) {
        cur = readableById[state.next!.installId]!;
      } else {
        cur = pickRandomSkin(
          readable,
          excludeInstallId: _lastShownSkinId,
          nextInt: pickFn,
        )!;
      }
      _lastShownEntryId = pair.currentEntry;
      _lastShownSkinId = cur.installId;
      final InstalledSkinSeekStyle? nxt;
      if (!pair.wantsNext) {
        nxt = null;
      } else {
        final existingNext = state.next == null
            ? null
            : readableById[state.next!.installId];
        nxt = existingNext != null && existingNext.installId != cur.installId
            ? existingNext
            : pickRandomSkin(
                readable,
                excludeInstallId: cur.installId,
                nextInt: pickFn,
              );
      }
      state = SeekRandomState(
        current: cur,
        next: nxt,
        currentEntryId: pair.currentEntry,
        nextEntryId: pair.nextEntry,
      );
      return;
    }

    // Cold start / session restore: first non-null entry adopts the idle pick
    // without flashing a second skin.
    if (state.current != null &&
        state.currentEntryId == null &&
        _lastShownEntryId == null) {
      final cur =
          readableById[state.current!.installId] ??
          pickRandomSkin(
            readable,
            excludeInstallId: _lastShownSkinId,
            nextInt: pickFn,
          )!;
      _lastShownEntryId = pair.currentEntry;
      _lastShownSkinId = cur.installId;
      final nxt = pair.wantsNext
          ? pickRandomSkin(
              readable,
              excludeInstallId: cur.installId,
              nextInt: pickFn,
            )
          : null;
      state = SeekRandomState(
        current: cur,
        next: nxt,
        currentEntryId: pair.currentEntry,
        nextEntryId: pair.nextEntry,
      );
      return;
    }

    // Queue entry changed (next / previous / jump / repeat-all wrap / shuffle /
    // entry change across skin-list reload): promote the preloaded next skin
    // (live or stashed across reload) when it matches the entry we switched to
    // (or was a standby pick for RepeatMode.allShuffled end-of-pass); otherwise
    // pick a fresh skin excluding the one just shown.
    final InstalledSkinSeekStyle? preloaded;
    final int? expectedNextEntryId;
    final bool hadCurrentEntry;
    if (state.current != null) {
      preloaded = state.next == null
          ? null
          : readableById[state.next!.installId];
      expectedNextEntryId = state.nextEntryId;
      hadCurrentEntry = state.currentEntryId != null;
    } else if (pendingNext != null) {
      preloaded = readableById[pendingNext.skinId];
      expectedNextEntryId = pendingNext.entryId;
      hadCurrentEntry = pendingNext.hadCurrentEntry;
    } else {
      preloaded = null;
      expectedNextEntryId = null;
      hadCurrentEntry = false;
    }
    final previousId = _lastShownSkinId ?? state.current?.installId;
    final matchesNext =
        preloaded != null &&
        preloaded.installId != previousId &&
        ((expectedNextEntryId != null &&
                pair.currentEntry == expectedNextEntryId) ||
            (expectedNextEntryId == null && hadCurrentEntry));
    final cur = matchesNext
        ? preloaded
        : pickRandomSkin(
            readable,
            excludeInstallId: previousId,
            nextInt: pickFn,
          )!;
    _lastShownEntryId = pair.currentEntry;
    _lastShownSkinId = cur.installId;
    final nxt = pair.wantsNext
        ? pickRandomSkin(
            readable,
            excludeInstallId: cur.installId,
            nextInt: pickFn,
          )
        : null;
    state = SeekRandomState(
      current: cur,
      next: nxt,
      currentEntryId: pair.currentEntry,
      nextEntryId: pair.nextEntry,
    );
  }
}

/// The randomly chosen skin to show for the current queue entry, or null when
/// random-per-song is off (or behaving as off with fewer than two readable
/// skins).
final seekRandomStyleProvider = Provider<InstalledSkinSeekStyle?>(
  (ref) => ref.watch(seekRandomStateProvider.select((s) => s.current)),
);

/// The install id of the manually selected seek bar skin currently in use, or
/// null when a built-in/plugin style is chosen or random-per-song is active.
///
/// Shared by the skin store and Xem thử so both agree on "Đang dùng".
final manuallySelectedSeekSkinIdProvider = Provider<String?>((ref) {
  final randomActive = ref.watch(
    seekRandomStateProvider.select((s) => s.active),
  );
  if (randomActive) return null;
  return switch (ref.watch(seekStyleChoiceProvider)) {
    SkinSeekStyle(:final installId) => installId,
    _ => null,
  };
});

/// Whether [installId] is the manually selected seek bar skin currently in use.
bool isManuallySelectedSeekSkin(String? selectedInstallId, String installId) =>
    selectedInstallId != null && selectedInstallId == installId;

/// Resolved seek bar styles taking random-per-song into account (used by
/// `SeekBarSkinsPage` and Now Playing).
///
/// - When random is off: matches [resolvedSeekStyleProvider].
/// - When random is on and installed skins are loading: main is pending (null)
///   so surfaces do not flash the prior style on cold start.
/// - When random is on and ≥ 2 readable skins exist: `shownMain` is the
///   randomly picked [DrawnSkin], while `shownFallback` stays the ★ style.
/// - When random is on and < 2 readable skins exist: behaves as off and
///   resolves the "style before random" (default Bars if it was removed).
final seekRandomResolvedStyleProvider = Provider<ResolvedSeekStyles>((ref) {
  final randomEnabled = ref.watch(seekSkinRandomProvider);
  final base = ref.watch(resolvedSeekStyleProvider);
  if (!randomEnabled) return base;
  final randomSkin = ref.watch(seekRandomStyleProvider);
  if (randomSkin != null) {
    return ResolvedSeekStyles(
      main: base.main,
      fallback: base.fallback,
      shownMain: DrawnSkin(randomSkin),
      shownFallback: base.shownFallback,
      unreadableFallback: base.unreadableFallback,
      unreadableSkinFallback: base.unreadableSkinFallback,
    );
  }
  final installedSkins = ref.watch(installedSkinSeekStylesProvider);
  if (installedSkins.isLoading && !installedSkins.hasValue) {
    return ResolvedSeekStyles(
      main: base.main,
      fallback: base.fallback,
      shownMain: null,
      shownFallback: base.shownFallback,
      unreadableFallback: base.unreadableFallback,
      unreadableSkinFallback: base.unreadableSkinFallback,
    );
  }
  final skinsById = installedSkins.hasError
      ? const <String, InstalledSkinSeekStyle>{}
      : installedSkins.hasValue
      ? installedSkins.requireValue.byId
      : null;
  final effectiveChoice = resolveStyleBeforeRandom(
    ref.watch(seekSkinBeforeRandomProvider),
    ref.watch(seekStyleChoiceProvider),
    skinsById,
  );
  if (effectiveChoice == base.main) return base;
  final installedPlugins = ref.watch(installedSeekStylesProvider);
  return resolveSeekStyle(
    effectiveChoice,
    ref.watch(seekFallbackChoiceProvider),
    installedPlugins.hasError
        ? const {}
        : installedPlugins.hasValue
        ? installedPlugins.requireValue.byId
        : null,
    installedSkins: skinsById,
    skinDecodeFailures: ref.watch(skinDecodeFailuresProvider),
  );
});

/// Drawn main style with random-per-song applied.
final seekRandomMainDrawProvider = Provider<SeekStyleDraw?>((ref) {
  final shown = ref.watch(
    seekRandomResolvedStyleProvider.select((r) => r.shownMain),
  );
  if (shown == null) return null;
  return seekStyleDrawOf(shown, ref.watch(seekStyleTuningProvider));
});

/// Pre-decodes and keeps alive the current and next random skins at normalized
/// [rawDpr] while a seek bar watches it.
///
/// Opens new subscriptions before closing stale ones so a preloaded next skin
/// promoted to current on track switch is never disposed mid-handoff (zero
/// flash), while the previous track's decode is released immediately.
final seekRandomSkinPreloadProvider = Provider.autoDispose.family<void, double>(
  (ref, rawDpr) {
    final dpr = normalizeSkinDpr(rawDpr);
    var disposed = false;
    final held =
        <
          SeekSkinStyleKey,
          ({
            ProviderSubscription<AsyncValue<DecodedSkin>> sub,
            void Function() cancel,
          })
        >{};

    void handleError(
      SeekSkinStyleKey key,
      AsyncValue<DecodedSkin> value,
      bool Function() isCancelled,
    ) {
      if (disposed || !ref.mounted || isCancelled() || value.isLoading) return;
      if (value case AsyncError(:final error, :final stackTrace)) {
        _log.warning(
          'preloading random skin failed: ${error.runtimeType}',
          error,
          stackTrace,
        );
        ref.read(skinDecodeFailuresProvider.notifier).markFailed(key.style);
      }
    }

    void sync(SeekRandomState random) {
      final wanted = <SeekSkinStyleKey>{
        if (random.current case final cur?) seekSkinStyleKey(cur, dpr),
        if (random.next case final nxt?) seekSkinStyleKey(nxt, dpr),
        if (random.pendingPreload case final pending?)
          seekSkinStyleKey(pending, dpr),
      };
      for (final key in wanted) {
        if (held.containsKey(key)) continue;
        var cancelled = false;
        final sub = ref.listen(
          seekSkinStyleProvider(key),
          (_, next) => handleError(key, next, () => cancelled),
        );
        held[key] = (sub: sub, cancel: () => cancelled = true);
        final current = sub.read();
        if (current.hasError && !current.isLoading) {
          unawaited(
            Future.microtask(() => handleError(key, current, () => cancelled)),
          );
        }
      }
      final stale = [
        for (final key in held.keys)
          if (!wanted.contains(key)) key,
      ];
      for (final key in stale) {
        final entry = held.remove(key);
        entry?.cancel();
        entry?.sub.close();
      }
    }

    ref.onDispose(() {
      disposed = true;
      for (final entry in held.values) {
        entry.cancel();
        entry.sub.close();
      }
      held.clear();
    });

    ref.listen(
      seekRandomStateProvider,
      (_, next) => sync(next),
      fireImmediately: true,
    );
  },
);
