import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  Set<String>? _knownInstalledIds;

  @override
  SeekRandomState build() {
    ref.listen(seekSkinRandomProvider, _onRandomFlagChanged);
    ref.listen(installedSkinSeekStylesProvider, _onInstalledChanged);
    ref.listen(skinDecodeFailuresProvider, (_, _) => _reconcile());
    ref.listen(seekRandomQueuePairProvider, (_, next) => _onQueueChanged(next));

    final installedAsync = ref.read(installedSkinSeekStylesProvider);
    if (installedAsync.hasValue) {
      _knownInstalledIds = installedAsync.requireValue.byId.keys.toSet();
    }
    return _initialState(
      enabled: ref.read(seekSkinRandomProvider),
      installedAsync: installedAsync,
      failures: ref.read(skinDecodeFailuresProvider),
      pair: ref.read(seekRandomQueuePairProvider),
    );
  }

  SeekRandomState _initialState({
    required bool enabled,
    required AsyncValue<InstalledSkinSeekStyles> installedAsync,
    required SkinDecodeFailures failures,
    required SeekRandomQueuePair pair,
  }) {
    if (!enabled || !installedAsync.hasValue) return SeekRandomState.off;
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
      final installed = ref.read(installedSkinSeekStylesProvider).value;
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
      final writes = <Future<void>>[
        ref.read(seekSkinBeforeRandomProvider.notifier).set(currentChoice),
        ref.read(seekSkinRandomProvider.notifier).set(true),
      ];
      return Future.wait(writes).then((_) => true);
    }
    _undoSnapshot = null;
    final installed = ref.read(installedSkinSeekStylesProvider).value;
    final restored = resolveStyleBeforeRandom(
      ref.read(seekSkinBeforeRandomProvider),
      ref.read(seekStyleChoiceProvider),
      installed?.byId,
    );
    final writes = <Future<void>>[
      if (ref.read(seekStyleChoiceProvider) != restored)
        ref.read(seekStyleChoiceProvider.notifier).set(restored),
      ref.read(seekSkinBeforeRandomProvider.notifier).set(null),
      ref.read(seekSkinRandomProvider.notifier).set(false),
    ];
    return Future.wait(writes).then((_) => true);
  }

  /// Applies a manual style choice (tapping a card or pressing "Use" in
  /// preview / store). Turns random-per-song off when it was on and reports
  /// [SeekStyleSelectionResult.turnedOffRandom] so the caller can inform the
  /// user and restore both style and switch on Undo.
  SeekStyleSelectionResult chooseStyle(SeekStyleChoice next) {
    final wasRandomStored = ref.read(seekSkinRandomProvider);
    final installedAsync = ref.read(installedSkinSeekStylesProvider);
    final readableCount = installedAsync.hasValue
        ? readableRandomSkins(
            installedAsync.requireValue,
            ref
                .read(skinDecodeFailuresProvider)
                .reconciled(installedAsync.requireValue.byId),
          ).length
        : minReadableSkinsForRandom;
    final turnedOffRandom =
        wasRandomStored && readableCount >= minReadableSkinsForRandom;
    final previousChoice = ref.read(seekStyleChoiceProvider);
    final previousBeforeRandom = ref.read(seekSkinBeforeRandomProvider);
    if (!wasRandomStored && previousChoice == next) {
      return SeekStyleSelectionResult(
        changed: false,
        turnedOffRandom: false,
        previousChoice: previousChoice,
        previousBeforeRandom: previousBeforeRandom,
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
    final writes = <Future<void>>[
      if (wasRandomStored) ...[
        ref.read(seekSkinRandomProvider.notifier).set(false),
        ref.read(seekSkinBeforeRandomProvider.notifier).set(null),
      ],
      if (previousChoice != next)
        ref.read(seekStyleChoiceProvider.notifier).set(next),
    ];
    return SeekStyleSelectionResult(
      changed: true,
      turnedOffRandom: turnedOffRandom,
      previousChoice: previousChoice,
      previousBeforeRandom: previousBeforeRandom,
      persisted: writes.isEmpty ? Future.value() : Future.wait(writes),
    );
  }

  /// Undoes [result] if no later style or random change has superseded
  /// [applied], restoring both the prior style choice and the random switch.
  Future<void> undoChooseStyle(
    SeekStyleSelectionResult result, {
    required SeekStyleChoice applied,
  }) {
    if (!result.changed) return Future.value();
    if (ref.read(seekStyleChoiceProvider) != applied ||
        ref.read(seekSkinRandomProvider)) {
      return Future.value();
    }
    final installed = ref.read(installedSkinSeekStylesProvider).value;
    final canRestoreRandom =
        result.turnedOffRandom &&
        (installed == null ||
            readableRandomSkins(
                  installed,
                  ref
                      .read(skinDecodeFailuresProvider)
                      .reconciled(installed.byId),
                ).length >=
                minReadableSkinsForRandom);
    final writes = <Future<void>>[
      if (ref.read(seekStyleChoiceProvider) != result.previousChoice)
        ref.read(seekStyleChoiceProvider.notifier).set(result.previousChoice),
      if (canRestoreRandom) ...[
        ref
            .read(seekSkinBeforeRandomProvider.notifier)
            .set(result.previousBeforeRandom),
        ref.read(seekSkinRandomProvider.notifier).set(true),
      ],
    ];
    return writes.isEmpty ? Future.value() : Future.wait(writes);
  }

  void _onRandomFlagChanged(bool? previous, bool next) {
    if (!next) {
      state = SeekRandomState.off;
      return;
    }
    final installedAsync = ref.read(installedSkinSeekStylesProvider);
    if (!installedAsync.hasValue) {
      state = SeekRandomState.off;
      return;
    }
    final installed = installedAsync.requireValue;
    final failures = ref
        .read(skinDecodeFailuresProvider)
        .reconciled(installed.byId);
    final readable = readableRandomSkins(installed, failures);
    if (readable.length < minReadableSkinsForRandom) {
      state = SeekRandomState.off;
      return;
    }
    final pair = ref.read(seekRandomQueuePairProvider);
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
      state = SeekRandomState.off;
      return;
    }
    if (!next.hasValue) return;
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
    _reconcile(installedOverride: installed, failuresOverride: failures);
  }

  void _turnOffOnRemoval(Map<String, InstalledSkinSeekStyle> installedById) {
    _undoSnapshot = null;
    final restored = resolveStyleBeforeRandom(
      ref.read(seekSkinBeforeRandomProvider),
      ref.read(seekStyleChoiceProvider),
      installedById,
    );
    if (ref.read(seekStyleChoiceProvider) != restored) {
      unawaited(ref.read(seekStyleChoiceProvider.notifier).set(restored));
    }
    unawaited(ref.read(seekSkinBeforeRandomProvider.notifier).set(null));
    unawaited(ref.read(seekSkinRandomProvider.notifier).set(false));
    state = SeekRandomState.off;
  }

  void _onQueueChanged(SeekRandomQueuePair pair) {
    if (!ref.read(seekSkinRandomProvider)) return;
    final installedAsync = ref.read(installedSkinSeekStylesProvider);
    if (!installedAsync.hasValue) return;
    final installed = installedAsync.requireValue;
    final failures = ref
        .read(skinDecodeFailuresProvider)
        .reconciled(installed.byId);
    final readable = readableRandomSkins(installed, failures);
    if (readable.length < minReadableSkinsForRandom) {
      if (state != SeekRandomState.off) state = SeekRandomState.off;
      return;
    }
    final readableById = {for (final s in readable) s.installId: s};
    final pickFn = ref.read(seekSkinRandomPickProvider);

    // Not yet picked (e.g. just recovered): pick fresh.
    if (state.current == null) {
      final cur = pickRandomSkin(
        readable,
        excludeInstallId: _lastShownSkinId,
        nextInt: pickFn,
      );
      if (cur == null) return;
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
      return;
    }

    // Queue became empty: keep the current skin shown (so idle surfaces stay
    // stable), drop any next preload, and preserve `_lastShownEntryId` so the
    // next track loaded later still gets a fresh pick.
    if (pair.currentEntry == null) {
      final cur = readableById[state.current!.installId] ?? state.current;
      state = SeekRandomState(
        current: cur,
        next: null,
        currentEntryId: null,
        nextEntryId: null,
      );
      return;
    }

    // Same queue entry (pause, seek, repeat-one, counted repeat, or queue
    // edit behind current): keep current skin, only update preloaded next.
    if (pair.currentEntry == state.currentEntryId) {
      final cur = readableById[state.current!.installId] ?? state.current!;
      if (!pair.wantsNext) {
        state = SeekRandomState(
          current: cur,
          next: null,
          currentEntryId: pair.currentEntry,
          nextEntryId: null,
        );
        return;
      }
      final existingNext = state.next == null
          ? null
          : readableById[state.next!.installId];
      final keepNext =
          existingNext != null &&
          existingNext.installId != cur.installId &&
          pair.nextEntry == state.nextEntryId;
      final nxt = keepNext
          ? existingNext
          : pickRandomSkin(
              readable,
              excludeInstallId: cur.installId,
              nextInt: pickFn,
            );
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
    if (state.currentEntryId == null && _lastShownEntryId == null) {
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

    // Queue entry changed (next / previous / jump / repeat-all wrap / shuffle):
    // promote preloaded next skin when it matches the entry we switched to (or
    // was a standby pick for RepeatMode.allShuffled end-of-pass); otherwise
    // pick a fresh skin excluding the one just shown.
    final preloaded = state.next == null
        ? null
        : readableById[state.next!.installId];
    final previousId = _lastShownSkinId ?? state.current?.installId;
    final matchesNext =
        preloaded != null &&
        preloaded.installId != previousId &&
        ((state.nextEntryId != null &&
                pair.currentEntry == state.nextEntryId) ||
            (state.nextEntryId == null && state.currentEntryId != null));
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

  void _reconcile({
    InstalledSkinSeekStyles? installedOverride,
    SkinDecodeFailures? failuresOverride,
  }) {
    if (!ref.read(seekSkinRandomProvider)) {
      if (state != SeekRandomState.off) state = SeekRandomState.off;
      return;
    }
    final installed =
        installedOverride ?? ref.read(installedSkinSeekStylesProvider).value;
    if (installed == null) {
      if (state != SeekRandomState.off) state = SeekRandomState.off;
      return;
    }
    final failures =
        failuresOverride ??
        ref.read(skinDecodeFailuresProvider).reconciled(installed.byId);
    final readable = readableRandomSkins(installed, failures);
    if (readable.length < minReadableSkinsForRandom) {
      if (state != SeekRandomState.off) state = SeekRandomState.off;
      return;
    }
    final readableById = {for (final s in readable) s.installId: s};
    final pair = ref.read(seekRandomQueuePairProvider);
    final pickFn = ref.read(seekSkinRandomPickProvider);

    InstalledSkinSeekStyle cur;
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
    if (pair.currentEntry != null) _lastShownEntryId = pair.currentEntry;

    final InstalledSkinSeekStyle? nxt;
    if (!pair.wantsNext) {
      nxt = null;
    } else if (state.next != null &&
        readableById.containsKey(state.next!.installId) &&
        state.next!.installId != cur.installId &&
        pair.nextEntry == state.nextEntryId) {
      nxt = readableById[state.next!.installId]!;
    } else {
      // Broken, removed, or missing next pick -> pick another immediately.
      nxt = pickRandomSkin(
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
  }
}

/// The randomly chosen skin to show for the current queue entry, or null when
/// random-per-song is off (or behaving as off with fewer than two readable
/// skins). Exposed for phase 6 to connect to Now Playing.
final seekRandomStyleProvider = Provider<InstalledSkinSeekStyle?>(
  (ref) => ref.watch(seekRandomStateProvider.select((s) => s.current)),
);

/// Resolved seek bar styles taking random-per-song into account (used by the
/// hidden `/settings/appearance/seek-bar-skins` page now, and ready for phase
/// 6 to connect to Now Playing; [resolvedSeekStyleProvider] stays untouched
/// under D10).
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

/// Drawn main style with random-per-song applied (for the hidden skins page
/// now and phase 6 later).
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
    final held =
        <SeekSkinStyleKey, ProviderSubscription<AsyncValue<DecodedSkin>>>{};

    void sync(SeekRandomState random) {
      final wanted = <SeekSkinStyleKey>{
        if (random.current case final cur?) seekSkinStyleKey(cur, dpr),
        if (random.next case final nxt?) seekSkinStyleKey(nxt, dpr),
      };
      for (final key in wanted) {
        held.putIfAbsent(
          key,
          () => ref.listen(seekSkinStyleProvider(key), (_, _) {}),
        );
      }
      final stale = [
        for (final key in held.keys)
          if (!wanted.contains(key)) key,
      ];
      for (final key in stale) {
        held.remove(key)?.close();
      }
    }

    ref.onDispose(() {
      for (final sub in held.values) {
        sub.close();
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
