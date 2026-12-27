import 'dart:async';

import 'package:flutter/foundation.dart' show clampDouble;
import 'package:flutter/rendering.dart' show RenderProxySliver, SliverGeometry;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_skin_random.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/domain/skin_seek_style.dart';
import '../../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/state/seek_skin_random_provider.dart';
import '../../../../playback/ui/seek_bar_look.dart' show seekColoursOf;
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import '../style_strip_section.dart';
import 'seek_bar_colour_section.dart';
import 'seek_bar_preview_card.dart';
import 'seek_bar_preview_clock.dart';
import 'seek_bar_previews.dart';
import 'seek_bar_skin_actions.dart';
import 'seek_bar_skin_fallback_picker.dart';
import 'seek_bar_skin_preview_tile.dart';
import 'seek_bar_skin_dialog.dart';
import 'seek_bar_style_labels.dart';
import 'seek_bar_tuning.dart';

final _log = Logger('seek_bar_skins_page');

/// Skins-backed Seek bar sub-page of Appearance: the live preview card with the
/// Tuỳ chỉnh block of the style in use in it, one row of built-ins followed by
/// all installed skins (no cap) with the style in use described under it, ★
/// fallback row, and the shared Colour section. With [all], the grid of every
/// style, which goes back once one is chosen.
class SeekBarSkinsPage extends ConsumerStatefulWidget {
  const SeekBarSkinsPage({super.key, this.all = false});

  final bool all;

  @override
  ConsumerState<SeekBarSkinsPage> createState() => _SeekBarSkinsPageState();
}

class _SeekBarSkinsPageState extends ConsumerState<SeekBarSkinsPage>
    with TickerProviderStateMixin {
  late final SeekPreviewClock _clock = SeekPreviewClock(vsync: this);
  _ChoiceToast? _newestToast;
  bool _newestToastOnScreen = false;

  /// The row of styles: the card above it changes height with the style, and
  /// the row must not move from under the finger.
  final _rowKey = GlobalKey();
  final _headFocus = FocusNode(debugLabel: 'SeekTuneHead');

  /// Slides what is under the card when scrolling cannot make up for it.
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: KMotion.lineFade,
    value: 1,
  );
  double _slideBy = 0;

  /// The tune request seen by the last [_holdRow], until its frame is laid out.
  int? _holding;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clock.motionAllowed = !MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _clock.dispose();
    _slide.dispose();
    _headFocus.dispose();
    super.dispose();
  }

  RenderBox? get _row {
    final box = _rowKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  ScrollPosition? get _scroll {
    final row = _rowKey.currentContext;
    return row == null ? null : Scrollable.maybeOf(row)?.position;
  }

  /// Called before the frame that redraws the card: keeps the row of styles
  /// where it is on screen.
  void _holdRow() {
    final before = _row?.localToGlobal(Offset.zero).dy;
    if (before == null) return;
    // A card that asked for the block scrolls to the top instead.
    final request = ref.read(seekTuneProvider).request;
    _holding = request;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _holding = null;
      if (!mounted || ref.read(seekTuneProvider).request != request) return;
      final after = _row?.localToGlobal(Offset.zero).dy;
      final position = _scroll;
      if (after == null || position == null) return;
      final moved = after - before;
      if (moved.abs() < 1) return;
      final target = clampDouble(
        position.pixels + moved,
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      final left = moved - (target - position.pixels);
      position.jumpTo(target);
      if (left.abs() >= 1 && !MediaQuery.disableAnimationsOf(context)) {
        _slideBy = left;
        _slide.forward(from: 0);
      }
    });
  }

  /// Asked while the card is laid out: how far to scroll, in that same frame,
  /// for a card that grew by [delta]. [_holdRow] then makes up for the rest.
  double _correction(double delta) {
    final position = _scroll;
    if (position == null || _holding != ref.read(seekTuneProvider).request) {
      return 0;
    }
    return delta < -position.pixels ? -position.pixels : delta;
  }

  /// Opening and closing the block ends with the preview at the top.
  void _toTop() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final position = _scroll;
      if (position == null || position.pixels <= 0) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(0);
      } else {
        unawaited(
          position.animateTo(
            0,
            duration: KMotion.normal,
            curve: KMotion.emphasized,
          ),
        );
      }
    });
  }

  void _toggleTune() {
    ref.read(seekTuneProvider.notifier).toggle();
    _toTop();
  }

  void _logWriteFailure(String action, Future<Object?> future) {
    unawaited(() async {
      try {
        await future;
      } on Object catch (e, st) {
        _log.warning('$action failed: $e', e, st);
      }
    }());
  }

  void _selectChoice(
    SeekStyleChoice next,
    AppLocalizations l10n,
    Map<String, InstalledSkinSeekStyle> skinsById,
  ) {
    final container = ProviderScope.containerOf(context);
    final randomNotifier = ref.read(seekRandomStateProvider.notifier);
    final result = randomNotifier.chooseStyle(next);
    if (!result.changed) return;
    _logWriteFailure('choosing seek bar style', result.persisted);
    final name = switch (next) {
      BuiltinSeekStyle(:final style) => seekBarStyleTitle(l10n, style),
      SkinSeekStyle(:final installId) => skinsById[installId]?.name ?? '',
    };
    if (name.isEmpty) return;
    _showReplacingChoiceSnackBar(
      message: result.turnedOffRandom
          ? l10n.skinsSeekBarUsingRandomOff(name)
          : l10n.skinsSeekBarUsing(name),
      actionLabel: l10n.settingsSeekBarColourUndo,
      onAction: () => _logWriteFailure(
        'undoing seek bar style choice',
        container
            .read(seekRandomStateProvider.notifier)
            .undoChooseStyle(result, applied: next),
      ),
    );
  }

  /// Replaces any previous style-choice toast from this page immediately so
  /// rapid desktop arrow presses never stack a queue of SnackBars, while still
  /// letting unrelated toasts complete their `closed` future normally.
  void _showReplacingChoiceSnackBar({
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    final toast = _ChoiceToast();
    _newestToast = toast;
    if (_newestToastOnScreen) {
      messenger.removeCurrentSnackBar();
    } else {
      messenger.hideCurrentSnackBar();
    }
    _newestToastOnScreen = false;
    final shown = showAppSnackBarOn(
      messenger,
      message,
      actionLabel: actionLabel,
      onAction: onAction,
      hideCurrent: false,
      wrapContent: (child) => _ChoiceToastProbe(
        stale: () => !identical(toast, _newestToast),
        onMounted: () {
          if (toast.handled) return;
          toast.handled = true;
          if (identical(toast, _newestToast)) {
            _newestToastOnScreen = true;
          } else {
            messenger.removeCurrentSnackBar();
          }
        },
        child: child,
      ),
    );
    if (shown == null) return;
    unawaited(
      shown.closed.then((_) {
        toast.handled = true;
        if (identical(_newestToast, toast)) _newestToastOnScreen = false;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final title = l10n.settingsSeekBarStylesTitle;
    // Watched by both the page and "see all", so it survives going there.
    final tuneOpen = ref.watch(seekTuneProvider.select((s) => s.open));
    ref.listen(seekTuneProvider.select((s) => s.request), (_, _) {
      if (widget.all) return;
      _toTop();
      SchedulerBinding.instance.addPostFrameCallback((_) {
        // A scene skin has no head: a request kept for later would take the
        // focus from the row when the next style brings one.
        if (mounted && _headFocus.parent != null) _headFocus.requestFocus();
      });
    });
    ref.listen(
      seekRandomResolvedStyleProvider.select(
        (r) => switch (r.shownMain) {
          DrawnBuiltin(:final style) => style.name,
          DrawnSkin(:final skin) => skin.installId,
          null => null,
        },
      ),
      (previous, next) {
        if (widget.all || previous == null || next == null) return;
        // A chosen skin found unreadable on a page not yet scrolled: nobody
        // chose it here, and scrolling would take the title and notice away.
        final failed =
            ref.read(seekRandomResolvedStyleProvider).unreadableSkinMain !=
            null;
        if (failed && (_scroll?.pixels ?? 0) <= 0) return;
        _holdRow();
      },
    );
    final actions = ref.watch(seekBarSkinActionsProvider);
    final resolved = ref.watch(seekRandomResolvedStyleProvider);
    final randomState = ref.watch(seekRandomStateProvider);
    final randomStored = ref.watch(seekSkinRandomProvider);
    final includeBuiltins = ref.watch(seekSkinRandomBuiltinsProvider);
    final installedAsync = ref.watch(installedSkinSeekStylesProvider);
    final failures = ref.watch(skinDecodeFailuresProvider);
    final installedKnown =
        installedAsync.hasValue &&
        !installedAsync.hasError &&
        !installedAsync.isLoading;
    final installedError = installedAsync.hasError;
    final readableCount = installedKnown
        ? readableRandomSkins(
            installedAsync.requireValue,
            failures.reconciled(installedAsync.requireValue.byId),
          ).length
        : null;
    final description = _activeDescription(l10n, resolved);
    final skins =
        installedAsync.value?.list ?? const <InstalledSkinSeekStyle>[];
    final skinsById =
        installedAsync.value?.byId ?? const <String, InstalledSkinSeekStyle>{};
    void openStore() => actions.onOpenStore!(context);
    final addAction = installedAsync.hasValue && skins.isEmpty
        ? KPreviewAddAction(
            label: l10n.skinsAddCardLabel,
            semanticLabel: l10n.skinsAddCardSemantics,
            onTap: actions.onOpenStore == null ? null : openStore,
          )
        : null;
    String position(String name, int index, int count) =>
        l10n.settingsStripPosition(name, index, count);
    final shown = resolved.shownMain;
    final selected = switch (shown) {
      DrawnBuiltin(:final style) => BuiltinSeekStyle(style),
      DrawnSkin(:final skin) => SkinSeekStyle(skin.installId),
      null => null,
    };
    void choose(SeekStyleChoice? value) {
      if (value == null) return;
      _selectChoice(value, l10n, skinsById);
      if (widget.all) _back();
    }

    Widget options(
      Widget Function(List<KPreviewOption<SeekStyleChoice?>>) build,
    ) => ValueListenableBuilder<bool>(
      valueListenable: _clock.playingListenable,
      builder: (context, playing, _) => build(
        _options(
          l10n,
          resolved,
          randomState,
          skins,
          failures,
          playing,
          tune: (value) {
            // Long press or a second tap: use the style and show its options.
            if (value != selected) _selectChoice(value, l10n, skinsById);
            ref.read(seekTuneProvider.notifier).show();
            if (widget.all) _back();
          },
        ),
      ),
    );

    if (widget.all) {
      return SettingsScaffold(
        title: l10n.settingsSeekBarAllTitle,
        parentPath: SettingsPaths.seekBar,
        maxWidth: KLayout.settingsWide,
        children: [
          options(
            (options) => KPreviewCardGroup<SeekStyleChoice?>(
              tiles: true,
              chooseOnArrows: false,
              selected: selected,
              onChanged: choose,
              positionLabel: position,
              addAction: addAction,
              options: options,
            ),
          ),
        ],
      );
    }

    // A skin that is not listed yet has nothing to tune.
    final pending =
        resolved.mainPending ||
        shown == null ||
        (installedAsync.isLoading && selected is! BuiltinSeekStyle);
    final scene = shown is DrawnSkin && shown.skin.isScene;
    final onRemove = actions.onRemoveSkin;
    final page = SettingsScaffold.slivers(
      title: l10n.settingsAppearanceSeekBar,
      parentPath: SettingsPaths.appearance,
      slivers: [
        _HoldBelow(
          correction: _correction,
          child: SeekPreviewCard(
            clock: _clock,
            useRandomSkins: true,
            tuning: tuneOpen && !pending && !scene,
            tune: SeekTuneSection(
              style: shown,
              pending: pending,
              random: randomState.active,
              focusNode: _headFocus,
              onToggle: _toggleTune,
              onRemove: onRemove == null
                  ? null
                  : (installId) => onRemove(context, installId),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: AnimatedBuilder(
            animation: _slide,
            builder: (context, child) => Transform.translate(
              offset: Offset(
                0,
                -_slideBy * (1 - KMotion.emphasized.transform(_slide.value)),
              ),
              child: child,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const KGap(SettingsScaffold.blockGap),
                StyleStripSection(
                  key: _rowKey,
                  title: title,
                  hint: l10n.settingsSeekBarStylesHint,
                  onSeeAll: () => context.push(SettingsPaths.seekBarAll),
                  showStore: true,
                  onStore: actions.onOpenStore == null ? null : openStore,
                  child: options(
                    (options) => KPreviewStrip<SeekStyleChoice?>(
                      label: title,
                      positionLabel: position,
                      scrollBackLabel: l10n.settingsStripBack,
                      scrollForwardLabel: l10n.settingsStripForward,
                      selected: selected,
                      onChanged: choose,
                      loading:
                          installedAsync.isLoading && !installedAsync.hasValue,
                      addAction: addAction,
                      options: options,
                      below: [StyleDescription(description)],
                    ),
                  ),
                ),
                const KGap(KSpace.x3),
                SetupCard(
                  children: [
                    _randomRow(
                      l10n,
                      readableCount: readableCount,
                      installedError: installedError,
                      includeBuiltins: includeBuiltins,
                      randomStored: randomStored,
                      randomActive: randomState.active,
                    ),
                    _randomBuiltinsRow(
                      l10n,
                      installedKnown: installedKnown,
                      installedError: installedError,
                      includeBuiltins: includeBuiltins,
                    ),
                    _fallbackRow(l10n, resolved),
                  ],
                ),
                const KGap(SettingsScaffold.blockGap),
                const SeekBarColourSection(),
              ],
            ),
          ),
        ),
      ],
    );
    // The default traversal reveals an item as if the held preview were not
    // there, leaving it below the window and skipping the ones after it.
    return FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(
        requestFocusCallback:
            (node, {alignmentPolicy, alignment, duration, curve}) {
              node.requestFocus();
              unawaited(
                Scrollable.ensureVisible(node.context!, alignment: 0.5),
              );
            },
      ),
      child: page,
    );
  }

  void _back() => SettingsScaffold.back(context, ref, SettingsPaths.seekBar);

  String _activeDescription(
    AppLocalizations l10n,
    ResolvedSeekStyles resolved,
  ) => switch (resolved.shownMain) {
    DrawnBuiltin(:final style) => seekBarStyleDescription(l10n, style),
    DrawnSkin(:final skin) => skin.description,
    null => '',
  };

  List<KPreviewOption<SeekStyleChoice?>> _options(
    AppLocalizations l10n,
    ResolvedSeekStyles resolved,
    SeekRandomState randomState,
    List<InstalledSkinSeekStyle> skins,
    SkinDecodeFailures failures,
    bool playing, {
    required void Function(SeekStyleChoice value) tune,
  }) {
    final tuning = ref.watch(seekStyleTuningProvider);
    final paint = ref.watch(seekPaintProvider);
    final colors = seekColoursOf(paint, Theme.of(context).colorScheme);

    final randomActive = randomState.active;
    final randomCurrent = randomState.current;
    // Read outside the card loop: the AOT compiler hoists the field reads above
    // the type check there, which crashes iOS when nothing is drawn (null).
    final showingSkinId = randomCurrent is DrawnSkin
        ? randomCurrent.skin.installId
        : null;
    final shown = resolved.shownMain;
    final shownBuiltin = shown is DrawnBuiltin ? shown.style : null;
    final star = resolved.shownFallback;
    // In the grid of all styles, the chosen one only leads back.
    final back = widget.all ? _back : null;

    return [
      for (final kind in SeekBarStyle.values)
        KPreviewOption<SeekStyleChoice?>(
          value: BuiltinSeekStyle(kind),
          preview: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
            child: SeekStylePreview(
              style: kind,
              wave: waveOptionsOf(tuning, kind),
              squiggle: squiggleOptionsOf(tuning, kind),
              strands: strandsOptionsOf(tuning, kind),
              flat: flatOptionsOf(tuning, kind),
              paint: paint,
              colors: colors,
              playing: playing,
              animate: kind == shownBuiltin,
            ),
          ),
          title: seekBarStyleTitle(l10n, kind),
          status: randomActive && randomCurrent == DrawnBuiltin(kind)
              ? l10n.skinsStateShowingOnTrack
              : null,
          fallback: star == DrawnBuiltin(kind),
          fallbackLabel: l10n.settingsSeekBarFallbackMark,
          // In the grid a tap on it goes back: it does not customise.
          selectedHint: widget.all
              ? null
              : l10n.settingsSeekBarCardSelectedHint(
                  seekBarStyleTitle(l10n, kind),
                ),
          // Tapping Bars while it stands in for an unreadable skin (or
          // while random is on) chooses Bars instead of opening its options.
          onReselect: !randomActive && resolved.main == BuiltinSeekStyle(kind)
              ? back ?? () => tune(BuiltinSeekStyle(kind))
              : null,
          onLongPress: () => tune(BuiltinSeekStyle(kind)),
        ),
      for (final raw in skins)
        _skinOption(
          l10n: l10n,
          skin: raw.applyingFailures(failures),
          star: star,
          randomActive: randomActive,
          showingOnTrack: randomActive && showingSkinId == raw.installId,
          tune: tune,
        ),
    ];
  }

  KPreviewOption<SeekStyleChoice?> _skinOption({
    required AppLocalizations l10n,
    required InstalledSkinSeekStyle skin,
    required DrawnSeekStyle? star,
    required bool randomActive,
    required bool showingOnTrack,
    required void Function(SeekStyleChoice value) tune,
  }) {
    final id = skin.installId;
    final unreadable = !skin.isReadable;
    final starred = star is DrawnSkin && star.skin.installId == id;
    final String? status;
    if (unreadable) {
      status = l10n.skinsStateUnreadable;
    } else if (showingOnTrack) {
      status = l10n.skinsStateShowingOnTrack;
    } else if (skin.hasUpdate) {
      status = l10n.skinsStateHasUpdate;
    } else {
      status = null;
    }
    void explain() => unawaited(
      showSeekBarSkinUnreadableDialog(
        context,
        installId: id,
        returnFocus: FocusManager.instance.primaryFocus,
      ),
    );
    final VoidCallback? onReselect;
    if (unreadable) {
      onReselect = explain;
    } else if (randomActive) {
      onReselect = null;
    } else {
      onReselect = widget.all ? _back : () => tune(SkinSeekStyle(id));
    }
    return KPreviewOption<SeekStyleChoice?>(
      value: SkinSeekStyle(id),
      preview: SkinSeekPreviewTile(
        skin: skin,
        height: null,
        borderRadius: BorderRadius.zero,
      ),
      title: skin.name,
      status: status,
      unreadable: unreadable,
      fallback: starred,
      fallbackLabel: l10n.settingsSeekBarFallbackMark,
      selectedHint: widget.all
          ? null
          : l10n.settingsSeekBarCardSelectedHint(skin.name),
      onReselect: onReselect,
      onLongPress: unreadable ? explain : () => tune(SkinSeekStyle(id)),
    );
  }

  Widget _randomRow(
    AppLocalizations l10n, {
    required int? readableCount,
    required bool installedError,
    required bool includeBuiltins,
    required bool randomStored,
    required bool randomActive,
  }) {
    final known = readableCount != null;
    final canEnable =
        known &&
        canEnableRandomSeekStyle(
          readableSkinCount: readableCount,
          includeBuiltins: includeBuiltins,
        );
    final knownInsufficient = known && !canEnable;
    final String subtitle;
    final String? lockedLabel;
    if (installedError) {
      subtitle = l10n.skinsLoadFailed;
      lockedLabel = l10n.skinsLoadFailed;
    } else if (knownInsufficient) {
      subtitle = l10n.skinsRandomSwitchNeedTwo;
      lockedLabel = l10n.skinsRandomSwitchNeedTwo;
    } else {
      subtitle = includeBuiltins
          ? l10n.skinsRandomSwitchSubtitleBuiltins
          : l10n.skinsRandomSwitchSubtitle;
      lockedLabel = null;
    }
    return KSwitchRow(
      title: Text(l10n.skinsRandomSwitchTitle),
      subtitle: Text(subtitle),
      switchLabel: l10n.skinsRandomSwitchTitle,
      lockedLabel: lockedLabel,
      value: known ? (canEnable && randomActive) : randomStored,
      onChanged: canEnable
          ? (v) => _logWriteFailure(
              'toggling random seek bar skin',
              ref.read(seekRandomStateProvider.notifier).setEnabled(v),
            )
          : null,
    );
  }

  void _toggleIncludeBuiltins(bool value) {
    final result = ref
        .read(seekRandomStateProvider.notifier)
        .setIncludeBuiltins(value);
    if (!result.changed) return;
    unawaited(() async {
      final bool turnedOff;
      try {
        turnedOff = await result.persisted;
      } on Object catch (e, st) {
        _log.warning(
          'toggling built-in random seek bar styles failed: $e',
          e,
          st,
        );
        return;
      }
      if (turnedOff && mounted) {
        showAppSnackBarOn(
          ScaffoldMessenger.of(context),
          AppLocalizations.of(context).skinsRandomTurnedOffNeedTwo,
        );
      }
    }());
  }

  Widget _randomBuiltinsRow(
    AppLocalizations l10n, {
    required bool installedKnown,
    required bool installedError,
    required bool includeBuiltins,
  }) => KSwitchRow(
    title: Text(l10n.skinsRandomIncludeBuiltinsTitle),
    switchLabel: l10n.skinsRandomIncludeBuiltinsTitle,
    lockedLabel: installedError ? l10n.skinsLoadFailed : null,
    value: includeBuiltins,
    onChanged: installedKnown ? _toggleIncludeBuiltins : null,
  );

  Widget _fallbackRow(AppLocalizations l10n, ResolvedSeekStyles resolved) {
    final name = seekBarDrawnTitle(l10n, resolved.shownFallback);
    final brokenName = resolved.unreadableSkinFallback?.name;
    return SetupValueRow(
      title: Text(l10n.settingsSeekBarFallbackRowTitle),
      value: Text(
        brokenName == null
            ? l10n.settingsSeekBarFallbackRowValue(name)
            : l10n.settingsSeekBarFallbackRowValueBroken(name, brokenName),
      ),
      onTap: () => showSeekBarSkinFallbackPicker(
        context,
        ref,
        returnFocus: FocusManager.instance.primaryFocus,
      ),
    );
  }
}

class _ChoiceToast {
  bool handled = false;
}

class _ChoiceToastProbe extends StatefulWidget {
  const _ChoiceToastProbe({
    required this.stale,
    required this.onMounted,
    required this.child,
  });

  final bool Function() stale;
  final VoidCallback onMounted;
  final Widget child;

  @override
  State<_ChoiceToastProbe> createState() => _ChoiceToastProbeState();
}

class _ChoiceToastProbeState extends State<_ChoiceToastProbe> {
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onMounted();
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.stale() ? const SizedBox.shrink() : widget.child;
}

/// Keeps what follows the sliver [child] in place when [child] changes height:
/// the scroll offset is corrected during layout, so no frame shows the jump.
class _HoldBelow extends SingleChildRenderObjectWidget {
  const _HoldBelow({required this.correction, required super.child});

  /// How far to scroll for a change of height; 0 to let it move.
  final double Function(double delta) correction;

  @override
  _RenderHoldBelow createRenderObject(BuildContext context) =>
      _RenderHoldBelow(correction);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHoldBelow renderObject,
  ) => renderObject.correction = correction;
}

class _RenderHoldBelow extends RenderProxySliver {
  _RenderHoldBelow(this.correction);

  double Function(double delta) correction;
  double? _extent;

  @override
  void performLayout() {
    super.performLayout();
    if (geometry!.scrollOffsetCorrection != null) return;
    final extent = geometry!.scrollExtent;
    final before = _extent;
    _extent = extent;
    if (before == null || before == extent) return;
    final by = correction(extent - before);
    if (by.abs() >= 1) {
      geometry = SliverGeometry(scrollOffsetCorrection: by);
    }
  }
}
