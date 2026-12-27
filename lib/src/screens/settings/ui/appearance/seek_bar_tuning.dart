import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_style_draw.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/domain/seek_style_tuning.dart';
import '../../../../playback/domain/skin_seek_style.dart';
import '../../../../playback/domain/skin_style_origin.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../plugins/domain/package/seekbar_spec.dart' as spec;
import 'seek_bar_skin_actions.dart';
import 'seek_bar_style_labels.dart';
import 'seek_bar_style_reset.dart';
import 'seek_bar_style_rows.dart';

/// Whether Tuỳ chỉnh is open, and how many times a card asked to see it.
typedef SeekTuneState = ({bool open, int request});

class SeekTuneNotifier extends Notifier<SeekTuneState> {
  @override
  SeekTuneState build() => (open: false, request: 0);

  void toggle() => state = (open: !state.open, request: state.request);

  /// A card asks for the block: open it and bring the preview back into view.
  void show() => state = (open: true, request: state.request + 1);
}

/// Lives as long as a seek bar page watches it: kept over "see all" and the
/// store, forgotten when the user leaves the page.
final seekTuneProvider =
    NotifierProvider.autoDispose<SeekTuneNotifier, SeekTuneState>(
      SeekTuneNotifier.new,
    );

/// The Tuỳ chỉnh block of the preview card: a head that opens and closes the
/// options of the style in use, [style]. A change is written at once; the
/// preview over it follows. [style] null or [pending] (a skin still being
/// read) dims the head. A scene skin has nothing to tune: the head says so and
/// keeps the remove button.
class SeekTuneSection extends ConsumerWidget {
  const SeekTuneSection({
    super.key,
    required this.style,
    required this.pending,
    required this.random,
    required this.focusNode,
    required this.onToggle,
    required this.onRemove,
  });

  final DrawnSeekStyle? style;
  final bool pending;

  /// The style changes by itself from track to track: the head names it.
  final bool random;
  final FocusNode focusNode;
  final VoidCallback onToggle;

  /// Null: removing a skin is not available.
  final void Function(String installId)? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final open = ref.watch(seekTuneProvider.select((s) => s.open));
    final drawn = pending ? null : style;
    final skin = switch (drawn) {
      DrawnSkin(:final skin) => skin,
      _ => null,
    };
    final name = seekBarDrawnTitle(l10n, drawn);
    final Widget block;
    if (skin != null && skin.isScene) {
      block = Padding(
        padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: KLayout.minTarget),
          child: Row(
            children: [
              Icon(KIcons.customise, size: 20, color: scheme.onSurfaceVariant),
              const KGap(KSpace.x3),
              Expanded(
                child: Text(
                  l10n.skinsSeekBarSceneNoTuning,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              ?_remove(context, l10n, skin),
            ],
          ),
        ),
      );
    } else {
      final tuning = ref.watch(seekStyleTuningProvider);
      final origin = skin == null ? null : skinOrigin(skin.spec!);
      final changed = switch (drawn) {
        null => false,
        DrawnSkin(:final skin) =>
          origin!.changedKeys(tuning, skin.installId).isNotEmpty,
        DrawnBuiltin(:final style) =>
          tuning
              .changedKeys(style.name, seekOriginOf(style.name) ?? const {})
              .isNotEmpty,
      };
      final shown = open && drawn != null;
      block = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KDisclosureHead(
            icon: KIcons.customise,
            label: l10n.settingsSeekBarTune,
            detail: random && drawn != null ? name : null,
            semanticLabel: drawn == null
                ? l10n.settingsSeekBarTune
                : l10n.settingsSeekBarTuneFor(name),
            open: shown,
            focusNode: focusNode,
            onTap: drawn == null ? null : onToggle,
            action: !shown || !changed
                ? null
                : KIconButton(
                    icon: KIcons.reset,
                    tooltip: skin == null
                        ? l10n.settingsSeekBarResetTooltip(name)
                        : l10n.skinsSeekBarResetTooltip(name),
                    padding: const EdgeInsets.all(KSpace.x2),
                    onPressed: () => resetSeekStyle(
                      context,
                      tuningId: switch (drawn) {
                        DrawnSkin(:final skin) => SkinStyleOrigin.tuningId(
                          skin.installId,
                        ),
                        DrawnBuiltin(:final style) => style.name,
                      },
                      name: name,
                      skin: skin != null,
                    ),
                  ),
          ),
          KDependentRows(
            visible: shown,
            child: drawn == null
                ? const SizedBox.shrink()
                : Semantics(
                    container: true,
                    explicitChildNodes: true,
                    label: l10n.settingsSeekBarTuneFor(name),
                    child: _options(context, ref, l10n, drawn, tuning),
                  ),
          ),
        ],
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: block,
    );
  }

  Widget _options(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    DrawnSeekStyle drawn,
    SeekStyleTuning tuning,
  ) {
    // `update` reads the state when the write happens, so two quick writes
    // both survive.
    final notifier = ref.read(seekStyleTuningProvider.notifier);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
      // One shape for the whole block, from the room inside the card.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inline = KSegmentedRow.fitsInline(
            context,
            constraints.maxWidth,
          );
          switch (drawn) {
            case DrawnBuiltin(:final style):
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: SeekStyleRows(
                  l10n: l10n,
                  style: style,
                  tuning: tuning,
                  inline: inline,
                  write: (key, value) => notifier.update(
                    (t) => t.withValue(style.name, key, value.name),
                  ),
                ).build(),
              );
            case DrawnSkin(:final skin):
              final origin = skinOrigin(skin.spec!);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (origin.ownColours)
                    _colourRow(l10n, skin, origin, tuning, notifier, inline),
                  ...SeekStyleRows.skin(
                    l10n: l10n,
                    skinOrigin: origin,
                    installId: skin.installId,
                    tuning: tuning,
                    inline: inline,
                    write: (key, value) => notifier.update(
                      (t) =>
                          origin.withValue(t, skin.installId, key, value.name),
                    ),
                  ).build(),
                  _footer(context, l10n, skin),
                ],
              );
          }
        },
      ),
    );
  }

  Widget _colourRow(
    AppLocalizations l10n,
    InstalledSkinSeekStyle skin,
    SkinStyleOrigin origin,
    SeekStyleTuning tuning,
    SeekStyleTuningNotifier notifier,
    bool inline,
  ) {
    final mine = origin.usesMyColour(tuning, skin.installId);
    final dots = _SkinColourDots(skin.spec!);
    return KSegmentedRow<bool>(
      title: l10n.settingsSeekBarSheetColourRow,
      value: mine,
      inline: inline,
      description: mine
          ? l10n.settingsSeekBarColourMineDesc
          : l10n.skinsSeekBarColourOwnDesc,
      onChanged: (v) => notifier.update(
        (t) => origin.withValue(
          t,
          skin.installId,
          'colour',
          v ? 'mine' : 'plugin',
        ),
      ),
      segments: [
        KSegment<bool>(
          value: false,
          label: l10n.skinsSeekBarColourOwn,
          leading: dots,
          leadingWidth: dots.width,
        ),
        KSegment<bool>(value: true, label: l10n.settingsSeekBarColourMine),
      ],
    );
  }

  Widget _footer(
    BuildContext context,
    AppLocalizations l10n,
    InstalledSkinSeekStyle skin,
  ) {
    final theme = Theme.of(context);
    final author = skin.author;
    final base = seekBarSkinBaseTitle(l10n, skin);
    return Row(
      children: [
        Expanded(
          child: Text(
            author == null || author.isEmpty
                ? l10n.skinsSeekBarSubline(base)
                : l10n.skinsSeekBarSublineBy(base, author),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        ?_remove(context, l10n, skin),
      ],
    );
  }

  Widget? _remove(
    BuildContext context,
    AppLocalizations l10n,
    InstalledSkinSeekStyle skin,
  ) {
    final remove = onRemove;
    if (remove == null) return null;
    return KIconButton(
      icon: KIcons.delete,
      tooltip: l10n.skinsSeekBarRemoveNamed(skin.name),
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      onPressed: () => remove(skin.installId),
    );
  }
}

/// The dots of a skin's own colours, in front of "Của skin".
class _SkinColourDots extends StatelessWidget {
  const _SkinColourDots(this.seekbar);

  static const double _dotSize = 12;
  static const double _between = 2;

  final spec.SeekbarSpec seekbar;

  bool get _two =>
      seekbar.secondary != null && seekbar.secondary != seekbar.primary;

  double get width =>
      (seekbar.primary == null ? 0 : _dotSize) +
      (_two ? _between + _dotSize : 0);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Color? of(spec.SkinColor? c) => switch (c) {
      spec.SkinRgbColor(:final rgb) => Color(0xFF000000 | rgb),
      spec.SkinRoleColor(:final role) => switch (role) {
        spec.SkinRole.primary => scheme.primary,
        spec.SkinRole.secondary => scheme.secondary,
        spec.SkinRole.tertiary => scheme.tertiary,
        spec.SkinRole.onSurface => scheme.onSurface,
        spec.SkinRole.onSurfaceVariant => scheme.onSurfaceVariant,
      },
      null => null,
    };
    final first = of(seekbar.primary);
    final second = of(seekbar.secondary);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (first != null) _dot(first, scheme),
        if (second != null && _two) ...[
          const KGap(_between),
          _dot(second, scheme),
        ],
      ],
    );
  }

  Widget _dot(Color color, ColorScheme scheme) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: scheme.outlineVariant),
    ),
    child: const SizedBox.square(dimension: _dotSize),
  );
}
