import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../extension/state/registry_entries.dart';
import '../../screens/settings/state/appearance_settings.dart';
import '../../screens/settings/ui/appearance/theme_choice_look.dart';
import 'sidebar_list.dart';
import 'sidebar_sleep_row.dart';

/// The end of a sidebar: a hairline, the theme control, the sleep timer row and
/// the footer items (Settings), in that order.
///
/// Nothing here follows the clock except the sleep row, which watches it in a
/// repaint boundary of its own.
class SidebarTail extends ConsumerStatefulWidget {
  const SidebarTail({
    super.key,
    required this.footer,
    required this.rowBuilder,
    required this.expanded,
    required this.leadingInset,
    this.themeAsSegments = false,
    this.sleepKeepsFocus = true,
    this.sleepFallbackFocus,
    this.beforeSleepOpen,
  });

  final List<NavItem> footer;
  final SidebarRowBuilder rowBuilder;
  final bool expanded;
  final double leadingInset;

  /// Three icon buttons (phones) instead of one row that cycles (desktop).
  final bool themeAsSegments;

  /// See [SidebarSleepRow.keepsFocus]. Without [sleepFallbackFocus] focus goes
  /// to the first footer row when the sleep row cannot take it.
  final bool sleepKeepsFocus;
  final ValueGetter<FocusNode?>? sleepFallbackFocus;
  final VoidCallback? beforeSleepOpen;

  @override
  ConsumerState<SidebarTail> createState() => _SidebarTailState();
}

class _SidebarTailState extends ConsumerState<SidebarTail> {
  final _footerFocus = FocusNode(debugLabel: 'sidebar first footer row');

  @override
  void dispose() {
    _footerFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SidebarDivider(),
        widget.themeAsSegments
            ? const _ThemeSegments()
            : _ThemeRow(
                expanded: widget.expanded,
                leadingInset: widget.leadingInset,
              ),
        SidebarSleepRow(
          expanded: widget.expanded,
          leadingInset: widget.leadingInset,
          keepsFocus: widget.sleepKeepsFocus,
          fallbackFocus: widget.sleepFallbackFocus ?? () => _footerFocus,
          beforeOpen: widget.beforeSleepOpen,
        ),
        for (var i = 0; i < widget.footer.length; i++)
          widget.rowBuilder(
            widget.footer[i],
            focusNode: i == 0 ? _footerFocus : null,
          ),
      ],
    );
  }
}

/// Phones: Follow system, Light, Dark as icon buttons, the chosen one filled.
/// A pick applies at once and the sidebar stays open.
class _ThemeSegments extends ConsumerWidget {
  const _ThemeSegments();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final choice = ref.watch(themeChoiceProvider);
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x1, bottom: KSpace.x2),
      child: KSegmented<ThemeChoice>(
        semanticLabel: l10n.scanSetupThemeLabel,
        value: choice,
        onChanged: (c) =>
            unawaited(ref.read(themeChoiceProvider.notifier).set(c)),
        segments: [
          for (final c in sidebarThemeOrder)
            KSegment(
              value: c,
              label: themeChoiceName(l10n, c),
              icon: themeChoiceIcon(c),
              selectedIcon: themeChoiceSelectedIcon(c),
            ),
        ],
      ),
    );
  }
}

/// Desktop: one row, the icon of the chosen theme, "Chủ đề" and its name; a
/// press moves to the next in [sidebarThemeOrder]. Never highlighted.
class _ThemeRow extends ConsumerWidget {
  const _ThemeRow({required this.expanded, required this.leadingInset});

  final bool expanded;
  final double leadingInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final choice = ref.watch(themeChoiceProvider);
    final tip = l10n.appSidebarThemeTip(
      themeChoiceName(l10n, choice),
      themeChoiceName(l10n, nextThemeChoice(choice)),
    );
    final icon = themeChoiceIcon(choice);
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x1),
      child: SidebarTip(
        message: tip,
        child: KNavRow(
          icon: icon,
          selectedIcon: icon,
          label: l10n.scanSetupThemeLabel,
          value: themeChoiceName(l10n, choice),
          semanticLabel: tip,
          selected: false,
          expanded: expanded,
          leadingInset: leadingInset,
          // Read at press time: the next one follows the current value.
          onTap: () {
            final current = ref.read(themeChoiceProvider);
            unawaited(
              ref
                  .read(themeChoiceProvider.notifier)
                  .set(nextThemeChoice(current)),
            );
          },
        ),
      ),
    );
  }
}
