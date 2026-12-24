import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/headphones.dart';
import '../../state/equalizer_editor.dart';
import '../../state/headphone_providers.dart';
import 'equalizer_phone_header.dart';

const double _dialogWidth = 640;

/// Opens the headphone list over the equalizer, the way the equalizer opens: a
/// full page on the phone shell, a dialog on desktop.
Future<void> showHeadphones(BuildContext context) {
  final title = AppLocalizations.of(context).playbackEqHeadphones;
  if (FormFactor.of(context) == FormFactor.desktop) {
    return showKOverlayPage<void>(
      context,
      title: title,
      maxWidth: _dialogWidth,
      builder: (_) => const HeadphoneList(desktop: true),
    );
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return navigator.push<void>(
    MaterialPageRoute<void>(
      builder: (context) => themes.wrap(
        KModalEscScope(
          onDismiss: () => unawaited(Navigator.of(context).maybePop()),
          child: Scaffold(
            body: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EqualizerPhoneHeader(title: title),
                  const Expanded(child: HeadphoneList(desktop: false)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The intro, the search field and the headphones that match it.
class HeadphoneList extends ConsumerStatefulWidget {
  const HeadphoneList({super.key, required this.desktop});

  final bool desktop;

  @override
  ConsumerState<HeadphoneList> createState() => _HeadphoneListState();
}

class _HeadphoneListState extends ConsumerState<HeadphoneList> {
  final _query = TextEditingController();

  /// The last search, so a rebuild does not run it again.
  (List<Headphone>, String)? _searched;
  List<Headphone> _found = const [];

  @override
  void initState() {
    super.initState();
    // A list that failed last time is asked for again.
    if (ref.read(headphoneListProvider).hasError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.invalidate(headphoneListProvider);
      });
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<Headphone> _matches(List<Headphone> all) {
    final wanted = (all, _query.text);
    if (_searched != wanted) {
      _searched = wanted;
      _found = searchHeadphones(all, _query.text);
    }
    return _found;
  }

  Future<void> _pick(Headphone headphone) async {
    final route = ModalRoute.of(context)!;
    // Kept alive by this page; the editor by the equalizer below it.
    ref.read(equalizerEditorProvider);
    final applied = await ref
        .read(headphonePickerProvider.notifier)
        .pick(headphone, stillOpen: () => mounted && route.isActive);
    if (applied && mounted && route.isCurrent) Navigator.of(context).pop();
  }

  /// ↓ leaves the field for the first row; the rows move between themselves.
  KeyEventResult _fieldKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    FocusManager.instance.primaryFocus?.focusInDirection(
      TraversalDirection.down,
    );
    return KeyEventResult.handled;
  }

  String _kindName(AppLocalizations l10n, HeadphoneKind kind) => switch (kind) {
    HeadphoneKind.inEar => l10n.playbackEqHeadphonesInEar,
    HeadphoneKind.overEar => l10n.playbackEqHeadphonesOverEar,
    HeadphoneKind.earbud => l10n.playbackEqHeadphonesEarbud,
  };

  Widget _row(Headphone headphone, HeadphonePick pick, String? inUse) {
    final l10n = AppLocalizations.of(context);
    final id = headphonePresetId(headphone);
    final failed = pick.failed == id;
    final about = [
      _kindName(l10n, headphone.kind),
      headphone.source,
      ?headphone.rig,
    ].join(' · ');
    void choose() => unawaited(_pick(headphone));
    final loading = pick.loading == id;
    final second = Text(
      loading
          ? l10n.playbackEqHeadphonesFetching
          : failed
          ? '$about\n${l10n.playbackEqHeadphonesFailed}'
          : about,
    );
    return SelectionRow(
      key: ValueKey(id),
      leading: const Icon(KIcons.outputDevice),
      title: Text(headphone.name),
      // Read out when it starts loading or fails.
      subtitle: loading || failed
          ? Semantics(liveRegion: true, child: second)
          : second,
      problem: failed,
      selected: inUse == id,
      alikeOptions: true,
      trailingAction: failed
          ? SelectionRowAction.text(
              label: l10n.playbackEqHeadphonesRetry,
              onPressed: choose,
            )
          : null,
      onTap: choose,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final list = ref.watch(headphoneListProvider);
    final pick = ref.watch(headphonePickerProvider);
    final inUse = ref.watch(equalizerProvider).preset;
    final gutter = widget.desktop ? KSpace.x6 : KSpace.x4;
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget padded(Widget child) => SliverPadding(
      padding: EdgeInsets.fromLTRB(gutter, KSpace.x3, gutter, KSpace.x1),
      sliver: SliverToBoxAdapter(child: child),
    );

    final scroll = CustomScrollView(
      slivers: [
        padded(Text(l10n.playbackEqHeadphonesIntro, style: quiet)),
        padded(
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _fieldKey,
            child: ListenableBuilder(
              listenable: _query,
              builder: (context, _) => KFilterField(
                controller: _query,
                hint: l10n.playbackEqHeadphonesSearch,
                persistent: true,
                // A phone keyboard would cover half the list on every visit.
                autofocus: widget.desktop,
                onClose: () {},
                onChanged: (_) {
                  // Typing again means the list is still wanted.
                  ref.read(headphonePickerProvider.notifier).cancel();
                  setState(() {});
                },
              ),
            ),
          ),
        ),
        ...list.when(
          skipLoadingOnRefresh: false,
          loading: () => [
            SliverToBoxAdapter(
              child: Center(
                child: KFolderPickerLoading(
                  message: l10n.playbackEqHeadphonesLoading,
                ),
              ),
            ),
          ],
          error: (_, _) => [
            padded(
              KInlineNotice(
                icon: KIcons.offlineNetwork,
                tone: KInlineNoticeTone.errorFilled,
                message: l10n.playbackEqHeadphonesOffline,
                actionLabel: l10n.playbackEqHeadphonesRetry,
                onAction: () => ref.invalidate(headphoneListProvider),
              ),
            ),
          ],
          data: (all) {
            final found = _matches(all);
            if (found.isEmpty) {
              return [
                padded(
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      l10n.playbackEqHeadphonesNone(_query.text.trim()),
                      style: quiet,
                    ),
                  ),
                ),
              ];
            }
            return [
              SliverPadding(
                padding: EdgeInsets.only(
                  top: KSpace.x2,
                  bottom: MediaQuery.viewPaddingOf(context).bottom + KSpace.x4,
                ),
                sliver: SliverList.builder(
                  itemCount: found.length,
                  itemBuilder: (_, i) => _row(found[i], pick, inUse),
                ),
              ),
            ];
          },
        ),
      ],
    );
    // Neither the page nor its dialog tells the rows how to meet their edges.
    return KRowEdgesScope(
      edges: widget.desktop ? KRowEdges.inset : KRowEdges.card,
      child: scroll,
    );
  }
}
