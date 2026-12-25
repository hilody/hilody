import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'seek_bar_colour_section.dart';
import 'seek_bar_preview_card.dart';
import 'seek_bar_preview_clock.dart';
import 'seek_bar_previews.dart';
import 'seek_bar_skin_actions.dart';
import 'seek_bar_skin_fallback_picker.dart';
import 'seek_bar_skin_preview_tile.dart';
import 'seek_bar_skin_retry.dart';
import 'seek_bar_skin_sheet.dart';
import 'seek_bar_style_labels.dart';
import 'seek_bar_style_sheet.dart';

final _log = Logger('seek_bar_skins_page');

/// Skins-backed Seek bar sub-page of Appearance: live preview, one unified
/// grid of built-ins followed by all installed skins (no cap), description of
/// the style in use, ★ fallback row, and the shared Colour section.
class SeekBarSkinsPage extends ConsumerStatefulWidget {
  const SeekBarSkinsPage({super.key});

  @override
  ConsumerState<SeekBarSkinsPage> createState() => _SeekBarSkinsPageState();
}

class _SeekBarSkinsPageState extends ConsumerState<SeekBarSkinsPage>
    with TickerProviderStateMixin {
  late final SeekPreviewClock _clock = SeekPreviewClock(vsync: this);
  _ChoiceToast? _newestToast;
  bool _newestToastOnScreen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clock.motionAllowed = !MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _customise(SeekBarStyle style) => showSeekBarStyleSheet(
    context,
    style: style,
    clock: _clock,
    returnFocus: FocusManager.instance.primaryFocus,
  );

  void _customiseSkin(InstalledSkinSeekStyle skin) => showSeekBarSkinSheet(
    context,
    installId: skin.installId,
    clock: _clock,
    returnFocus: FocusManager.instance.primaryFocus,
  );

  void _customiseShown() {
    final shown = ref.read(seekRandomResolvedStyleProvider).shownMain;
    switch (shown) {
      case DrawnBuiltin(:final style):
        _customise(style);
      case DrawnSkin(:final skin):
        _customiseSkin(skin);
      case null:
        break;
    }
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
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return SettingsScaffold(
      title: l10n.settingsAppearanceSeekBar,
      parentPath: SettingsPaths.appearance,
      maxWidth: KLayout.settingsWide,
      children: [
        SeekPreviewCard(
          clock: _clock,
          onCustomise: _customiseShown,
          useRandomSkins: true,
        ),
        SetupSection(
          card: false,
          title: Text(title),
          hint: l10n.settingsSeekBarStylesHint,
          hintTooltip: l10n.settingsSectionHintTooltip(title),
          hintTitle: title,
          // Mobile keeps the 48 dp TextButton tap target (which already puts
          // ~14 dp under the heading line); desktop shrinks the TextButton to
          // match the 32 dp help icon, so KSpace.x1 (~10-12 dp total) matches
          // the mockup's ~12 px heading-to-grid gap on both shells.
          headingGap: desktop ? KSpace.x1 : 0,
          action: TextButton(
            onPressed: actions.onOpenStore == null
                ? null
                : () => actions.onOpenStore!(context),
            style: TextButton.styleFrom(
              tapTargetSize: desktop
                  ? MaterialTapTargetSize.shrinkWrap
                  : MaterialTapTargetSize.padded,
            ),
            child: Text(
              l10n.skinsStoreButton,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          children: [
            _grid(
              l10n,
              resolved,
              randomState,
              installedAsync,
              failures,
              actions,
            ),
            if (description.isNotEmpty) ...[
              const KGap(KSpace.x3),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
                child: Text(
                  description,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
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
          ],
        ),
        const SeekBarColourSection(),
      ],
    );
  }

  String _activeDescription(
    AppLocalizations l10n,
    ResolvedSeekStyles resolved,
  ) => switch (resolved.shownMain) {
    DrawnBuiltin(:final style) => seekBarStyleDescription(l10n, style),
    DrawnSkin(:final skin) => skin.description,
    null => '',
  };

  Widget _grid(
    AppLocalizations l10n,
    ResolvedSeekStyles resolved,
    SeekRandomState randomState,
    AsyncValue<InstalledSkinSeekStyles> installedAsync,
    SkinDecodeFailures failures,
    SeekBarSkinActions actions,
  ) {
    final tuning = ref.watch(seekStyleTuningProvider);
    final paint = ref.watch(seekPaintProvider);
    final colors = seekColoursOf(paint, Theme.of(context).colorScheme);

    final installed = installedAsync.value;
    final skins = installed?.list ?? const <InstalledSkinSeekStyle>[];
    final skinsById =
        installed?.byId ?? const <String, InstalledSkinSeekStyle>{};
    final showAddCard = installedAsync.hasValue && skins.isEmpty;

    final randomActive = randomState.active;
    final randomCurrent = randomState.current;
    // Read outside the card loop: the AOT compiler hoists the field reads above
    // the type check there, which crashes iOS when nothing is drawn (null).
    final showingSkinId = randomCurrent is DrawnSkin
        ? randomCurrent.skin.installId
        : null;
    final shown = resolved.shownMain;
    final shownBuiltin = shown is DrawnBuiltin ? shown.style : null;
    final selectedChoice = switch (shown) {
      DrawnBuiltin(:final style) => BuiltinSeekStyle(style),
      DrawnSkin(:final skin) => SkinSeekStyle(skin.installId),
      null => null,
    };
    final star = resolved.shownFallback;

    return ValueListenableBuilder<bool>(
      valueListenable: _clock.playingListenable,
      builder: (context, playing, _) => KPreviewCardGroup<SeekStyleChoice?>(
        selected: selectedChoice,
        onChanged: (value) {
          if (value != null) _selectChoice(value, l10n, skinsById);
        },
        addAction: showAddCard
            ? KPreviewAddAction(
                label: l10n.skinsAddCardLabel,
                semanticLabel: l10n.skinsAddCardSemantics,
                onTap: actions.onOpenStore == null
                    ? null
                    : () => actions.onOpenStore!(context),
              )
            : null,
        options: [
          for (final kind in SeekBarStyle.values)
            KPreviewOption<SeekStyleChoice?>(
              value: BuiltinSeekStyle(kind),
              preview: SeekStylePreview(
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
              title: seekBarStyleTitle(l10n, kind),
              status: randomActive && randomCurrent == DrawnBuiltin(kind)
                  ? l10n.skinsStateShowingOnTrack
                  : null,
              fallback: star == DrawnBuiltin(kind),
              fallbackLabel: l10n.settingsSeekBarFallbackMark,
              selectedHint: l10n.settingsSeekBarCardSelectedHint(
                seekBarStyleTitle(l10n, kind),
              ),
              // Tapping Bars while it stands in for an unreadable skin (or
              // while random is on) chooses Bars instead of opening its sheet.
              onReselect:
                  !randomActive && resolved.main == BuiltinSeekStyle(kind)
                  ? () => _customise(kind)
                  : null,
              onLongPress: () => _customise(kind),
            ),
          for (final raw in skins)
            _skinOption(
              l10n: l10n,
              raw: raw,
              skin: raw.applyingFailures(failures),
              canRetryDecode:
                  raw.unreadable == null &&
                  raw.spec != null &&
                  failures.isFailed(raw),
              star: star,
              randomActive: randomActive,
              showingOnTrack: randomActive && showingSkinId == raw.installId,
            ),
        ],
      ),
    );
  }

  KPreviewOption<SeekStyleChoice?> _skinOption({
    required AppLocalizations l10n,
    required InstalledSkinSeekStyle raw,
    required InstalledSkinSeekStyle skin,
    required bool canRetryDecode,
    required DrawnSeekStyle? star,
    required bool randomActive,
    required bool showingOnTrack,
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
    return KPreviewOption<SeekStyleChoice?>(
      value: SkinSeekStyle(id),
      preview: unreadable
          ? const SizedBox.shrink()
          : SkinSeekPreviewTile(skin: skin),
      title: skin.name,
      status: status,
      unreadable: unreadable,
      retryLabel: canRetryDecode ? l10n.pluginsRetry : null,
      onRetry: canRetryDecode ? () => retrySkinDecode(context, raw) : null,
      fallback: starred,
      fallbackLabel: l10n.settingsSeekBarFallbackMark,
      selectedHint: l10n.settingsSeekBarCardSelectedHint(skin.name),
      onReselect: unreadable || !randomActive
          ? () => _customiseSkin(skin)
          : null,
      onLongPress: unreadable ? null : () => _customiseSkin(skin),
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
