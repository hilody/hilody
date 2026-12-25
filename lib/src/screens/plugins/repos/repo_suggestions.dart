import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/catalog/suggested_repo.dart';
import '../../../plugins/domain/install/repo_results.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/store_view_models.dart';
import '../common/plugin_labels.dart';

final _log = Logger('plugins.repositories');

/// The "Suggested" block: a heading, one sentence and a row per repository.
/// The caller leaves it out when [repos] is empty.
class RepoSuggestions extends StatefulWidget {
  const RepoSuggestions({super.key, required this.repos});

  final List<SuggestedRepo> repos;

  @override
  State<RepoSuggestions> createState() => _RepoSuggestionsState();
}

class _RepoSuggestionsState extends State<RepoSuggestions> {
  /// Knows the rows below it; never focused itself.
  final _rows = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void didUpdateWidget(RepoSuggestions old) {
    super.didUpdateWidget(old);
    if (!_rows.hasFocus) return;
    final focused = FocusManager.instance.primaryFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Still there: another row went, or the list was only loaded again.
      if (!mounted || (focused?.context?.mounted ?? false)) return;
      // The top one on screen: the nodes are in the order the rows were built.
      final rows = _rows.traversalDescendants.toList()
        ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
      rows.firstOrNull?.requestFocus();
    });
  }

  @override
  void dispose() {
    _rows.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SetupSection(
      card: false,
      title: Text(l10n.pluginsSuggestTitle),
      subtitle: Text(l10n.pluginsSuggestCaption),
      children: [
        Focus(
          focusNode: _rows,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, repo) in widget.repos.indexed) ...[
                if (index > 0) const KGap(KSpace.x2),
                RepoSuggestionRow(key: ValueKey(repo.url), repo: repo),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One suggested repository. The whole row adds it.
class RepoSuggestionRow extends ConsumerStatefulWidget {
  const RepoSuggestionRow({super.key, required this.repo});

  final SuggestedRepo repo;

  @override
  ConsumerState<RepoSuggestionRow> createState() => _RepoSuggestionRowState();
}

class _RepoSuggestionRowState extends ConsumerState<RepoSuggestionRow> {
  var _adding = false;
  RepoAddFailed? _failed;

  Future<void> _add() async {
    if (_adding) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    final ops = ref.read(storeOpsProvider);
    final repo = widget.repo;
    setState(() {
      _adding = true;
      _failed = null;
    });
    RepoAddResult result;
    try {
      result = await ops.add(repo.url);
    } on Object catch (error) {
      // The type only: the message may hold the address.
      _log.warning('Adding a repository failed: ${error.runtimeType}');
      result = const RepoAddFailed(RepoError.storageFailed);
    }
    switch (result) {
      case final RepoAddFailed failed:
        if (mounted) {
          setState(() {
            _adding = false;
            _failed = failed;
          });
        }
      case RepoAdded(:final repoId):
        RepoView? added;
        try {
          added = await ops.describe(repoId);
        } on Object catch (error) {
          // It is added: name it as suggested.
          _log.warning(
            'Reading the added repository failed: ${error.runtimeType}',
          );
        }
        // The row may be gone by now: it leaves once the repository is listed.
        if (messenger.mounted) {
          showAppSnackBarOn(
            messenger,
            l10n.pluginsAddedRepo(
              repoCountsLabel(
                l10n,
                added?.pluginCount ?? 0,
                added?.skinCount ?? 0,
                added?.skillCount ?? 0,
              ),
              added?.name ?? repo.name,
            ),
          );
        }
        if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final repo = widget.repo;
    final kinds = [
      for (final kind in SuggestedRepoKind.values)
        if (repo.kinds.contains(kind))
          switch (kind) {
            SuggestedRepoKind.plugin => l10n.pluginsSuggestPlugins,
            SuggestedRepoKind.skin => l10n.pluginsSuggestSkins,
            SuggestedRepoKind.skill => l10n.pluginsSuggestSkills,
          },
    ].join(', ');
    final holds = kinds[0].toUpperCase() + kinds.substring(1);
    final description = repo.descriptionFor(l10n.localeName);
    final failed = _failed;
    // One node for the screen reader: what the row does and all it says.
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: !_adding,
        // Not a disabled frame: that would drop the keyboard focus.
        child: IgnorePointer(
          ignoring: _adding,
          child: DashedOutline(
            color: scheme.outline,
            radius: KRadius.lg.topLeft.x,
            child: ClipRRect(
              borderRadius: KRadius.lg,
              child: SetupRowSlot(
                first: true,
                last: true,
                child: SetupRowFrame(
                  onTap: () => unawaited(_add()),
                  leading: const SizedBox.square(
                    dimension: KIconSize.lg,
                    child: Icon(KIcons.repository),
                  ),
                  title: Text(
                    repo.name,
                    semanticsLabel: l10n.pluginsSuggestAdd(repo.name),
                    style: text.bodyLarge?.copyWith(
                      color: _adding
                          ? KRowColors.disabledTitle(
                              scheme,
                              Theme.of(context).brightness,
                            )
                          : scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: repo.isByHilody
                                  ? l10n.pluginsSuggestByHilody
                                  : l10n.pluginsSuggestThirdParty,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                            TextSpan(text: ' · $holds'),
                          ],
                        ),
                      ),
                      if (description.isNotEmpty) Text(description),
                      Text(
                        repo.url,
                        style: const TextStyle(
                          fontFamily: KFont.mono,
                          fontFamilyFallback: KFont.monoFallback,
                        ),
                      ),
                      if (failed != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            addRepoFailureText(l10n, failed),
                            style: TextStyle(color: scheme.error),
                          ),
                        ),
                    ],
                  ),
                  trailing: _adding
                      ? KSpinner(
                          size: KIconSize.md,
                          label: l10n.pluginsAddDialogLoading,
                        )
                      : Icon(KIcons.add, color: scheme.primary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
