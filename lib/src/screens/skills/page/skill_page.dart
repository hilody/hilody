import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../ai/domain/skills/store_skill.dart';
import '../../../ai/state/store_skill_ops.dart';
import '../../../ai/state/store_skill_providers.dart';
import '../../../foundation/result.dart';
import '../../../library/ui/leave_page.dart';
import '../../../plugins/domain/catalog/suggested_repo.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../../plugins/state/skins/skin_store_filter.dart'
    show isNetworkRepoError;
import '../../../plugins/state/store_filter.dart' show StoreItemState;
import '../../settings/settings_routes.dart';
import '../../settings/ui/ai/skill_slash_switch.dart';
import '../../settings/ui/settings_scaffold.dart';
import '../flows/skill_store_flows.dart';
import '../skill_paths.dart';
import 'skill_details.dart';

final _log = Logger('settings.ai_skills');

/// Room for the two columns of the desktop page.
const double _desktopWidth = 1040;

/// Width of the desktop column beside the instructions.
const double _sideWidth = 360;

/// One repository skill: read it, then install, update, remove or copy it.
/// An installed one is read from the database. With [review] it shows that new
/// version instead, and the only thing to do is to take it.
class SkillPage extends ConsumerStatefulWidget {
  const SkillPage({super.key, required this.installId, this.review});

  final String installId;
  final StoreSkillNeedsReview? review;

  @override
  ConsumerState<SkillPage> createState() => _SkillPageState();
}

/// What the page shows. [instructions] and [tools] are null until they are
/// known.
typedef _Shown = ({
  String name,
  String author,
  String description,
  int version,
  int? size,
  String? instructions,
  List<String>? tools,
});

class _SkillPageState extends ConsumerState<SkillPage> {
  bool _showAll = false;

  /// The page is on its way out.
  bool _leaving = false;

  /// The skill as last listed: shown while it is being removed.
  StoreSkillItem? _last;
  bool _removing = false;
  bool _loading = false;

  StoreSkillNeedsReview? get _review {
    final review = widget.review;
    if (review == null) return null;
    final id = storeSkillInstallId(review.pack.repoUrl, review.pack.entry.id);
    return id == widget.installId ? review : null;
  }

  StoreSkillOps get _ops => ref.read(storeSkillOpsProvider.notifier);

  /// Leaving after a wait, or because the skill is no longer there.
  void _leave({String? say}) {
    if (_leaving) return;
    _leaving = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (say != null) showAppSnackBarOn(messenger, say);
    });
    leavePageWhenShown(context, fallback: SkillPaths.home);
  }

  Future<void> _apply(StoreSkillNeedsReview review) async {
    final result = await applyReviewedSkill(
      context,
      _ops,
      review,
      installId: widget.installId,
    );
    final stay =
        result is StoreSkillFailed && result.problem != StoreSkillProblem.gone;
    if (mounted && !stay) _leave();
  }

  Future<void> _remove(String name) async {
    final removed = await removeSkill(
      context,
      _ops,
      installId: widget.installId,
      name: name,
      onConfirmed: () {
        if (mounted) setState(() => _removing = true);
      },
    );
    if (!mounted) return;
    if (removed) {
      _leave();
    } else {
      setState(() => _removing = false);
    }
  }

  Future<void> _setShowInSlash(bool show) async {
    final failed = AppLocalizations.of(context).aiSetSkillWriteFailed;
    final messenger = ScaffoldMessenger.maybeOf(context);
    // Taken now: the page may be gone when the write ends.
    final container = ProviderScope.containerOf(context, listen: false);
    if (!await _ops.setShowInSlash(widget.installId, show: show)) {
      showAppSnackBarOn(messenger, failed);
    }
    try {
      final _ = await container.refresh(storeSkillsProvider.future);
    } on Object catch (e) {
      _log.warning('reading the skills failed: ${e.runtimeType}');
    }
  }

  Future<void> _menu(StoreSkill skill, bool viaKeyboard) {
    final router = GoRouter.of(context);
    return showKLayeredMenu(
      context,
      viaKeyboard: viaKeyboard,
      root: KMenuPage(
        groups: [
          [
            KMenuRow(
              title: AppLocalizations.of(context).aiSetStoreCopy,
              icon: KIcons.edit,
              onTap: () => unawaited(
                router.push(
                  SettingsPaths.aiSkillCopy(widget.installId),
                  extra: (
                    name: skill.skill.name,
                    description: skill.skill.description,
                    instructions: skill.skill.instructions,
                    tools: skill.skill.tools,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final review = _review;
    final items = ref.watch(storeSkillItemsProvider);
    var item = items.value
        ?.where((i) => i.installId == widget.installId)
        .firstOrNull;
    if (_removing || _leaving) item ??= _last;
    if (item == null) {
      if (items.hasValue && !items.isLoading) {
        // Removed with its repository, a stale link, or a refresh just now.
        final name = _last?.name;
        _leave(
          say: _loading && name != null ? l10n.aiSetStoreGone(name) : null,
        );
      }
      return _frame([
        if (items.hasError && !items.isLoading)
          SkillLoadState(
            problem: StoreSkillProblem.storage,
            onRetry: () => ref
              ..invalidate(storeSkillsProvider)
              ..invalidate(pluginReposProvider),
          ),
      ]);
    }
    if (!_removing) _last = item;
    final installed = item.installed;
    final repo = ref
        .watch(pluginReposProvider)
        .value
        ?.where((r) => r.id == item!.repoId)
        .firstOrNull;

    // Only a skill not installed is read from the network.
    final read = review == null && installed == null && !_removing
        ? ref.watch(storeSkillPackProvider(widget.installId))
        : null;
    _loading = read?.isLoading ?? false;
    final result = _loading ? null : read?.value;
    final pack = switch (result) {
      Ok(:final value) => value,
      _ => null,
    };
    final problem = switch (result) {
      Err(:final error) => error,
      _ => null,
    };
    if (problem == StoreSkillProblem.gone) {
      _leave(say: l10n.aiSetStoreGone(item.name));
    }

    final shownPack = review?.pack ?? pack;
    final _Shown shown = shownPack != null
        ? (
            name: shownPack.name,
            author: shownPack.entry.author,
            description: shownPack.description,
            version: shownPack.entry.version,
            size: shownPack.entry.size,
            instructions: shownPack.instructions,
            tools: shownPack.tools,
          )
        : (
            name: item.name,
            author: item.author,
            description: item.description,
            version: item.version,
            size: installed?.size,
            instructions: installed?.skill.instructions,
            tools: installed == null ? null : item.tools,
          );
    final repoUrl = shownPack?.repoUrl ?? installed?.repoUrl ?? repo?.url;
    final repository = repoUrl == null || isHilodyRepoUrl(repoUrl)
        ? null
        : item.repoName;

    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final hero = SkillHero(
      name: shown.name,
      author: shown.author,
      version: shown.version,
      size: shown.size,
      repository: repository,
      description: shown.description,
    );
    final note = review == null
        ? null
        : SkillReviewNotice(changes: review.changes);
    final action = _action(
      l10n,
      item,
      offline: isNetworkRepoError(repo?.lastError),
      review: review,
      pack: pack,
    );
    final slash = review == null && installed != null
        ? SetupCard(
            children: [
              SetupRowFrame(
                leading: const Icon(KIcons.skillSlash),
                title: Text(l10n.aiSetStoreSlash),
                trailing: SkillSlashSwitch(
                  value: installed.skill.showInSlash,
                  name: shown.name,
                  onChanged: _setShowInSlash,
                ),
              ),
            ],
          )
        : null;
    final instructions = shown.instructions;
    final tools = shown.tools;
    final toolBlocks = [
      if (tools != null) SkillToolsBlock(tools: tools),
      if (instructions != null && skillVariables(instructions).isNotEmpty)
        SkillDataBlock(instructions: instructions),
    ];
    final doc = instructions == null
        ? <Widget>[
            SkillLoadState(
              problem: problem,
              onRetry: () =>
                  ref.invalidate(storeSkillPackProvider(widget.installId)),
            ),
          ]
        : <Widget>[
            SkillInstructionsBlock(
              instructions: instructions,
              full: desktop || _showAll,
              onShowAll: () => setState(() => _showAll = true),
            ),
            const SkillFootNote(),
          ];

    final actions = review == null && installed != null
        ? <Widget>[
            KIconButton(
              icon: KIcons.delete,
              tooltip: l10n.aiSetStoreRemove,
              onPressed: _removing ? null : () => _remove(shown.name),
            ),
            KMoreButton(
              tooltip: l10n.aiSetSkillMore(shown.name),
              header: true,
              onPressed: ({required viaKeyboard}) =>
                  unawaited(_menu(installed, viaKeyboard)),
            ),
          ]
        : const <Widget>[];

    if (desktop) {
      return _frame(actions: actions, [
        ?note,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _blocks(doc)),
            const KGap(SettingsScaffold.blockGap),
            SizedBox(
              width: _sideWidth,
              child: _blocks([hero, ?action, ?slash, ...toolBlocks]),
            ),
          ],
        ),
      ]);
    }
    final page = _frame(actions: actions, [
      ?note,
      hero,
      ?slash,
      ...toolBlocks,
      ...doc,
    ]);
    if (action == null) return page;
    return Column(
      children: [
        Expanded(child: page),
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              KLayout.gutterOf(context),
              KSpace.x3,
              KLayout.gutterOf(context),
              KSpace.x4,
            ),
            child: action,
          ),
        ),
      ],
    );
  }

  Widget? _action(
    AppLocalizations l10n,
    StoreSkillItem item, {
    required bool offline,
    required StoreSkillNeedsReview? review,
    required StoreSkillPack? pack,
  }) {
    final busy = ref.watch(storeSkillOpsProvider).contains(widget.installId);
    final String label;
    final VoidCallback? onPressed;
    if (review != null) {
      label = l10n.pluginsUpdate;
      onPressed = () => _apply(review);
    } else if (item.installed != null) {
      if (item.state != StoreItemState.updateAvailable) return null;
      label = l10n.pluginsUpdate;
      onPressed = offline
          ? null
          : () => updateSkill(
              context,
              _ops,
              installId: widget.installId,
              name: item.name,
            );
    } else {
      label = l10n.aiSetStoreInstall;
      onPressed = pack == null ? null : () => installSkill(context, _ops, pack);
    }
    return SizedBox(
      width: double.infinity,
      child: KMainButton(
        label: label,
        busy: busy,
        busyLabel: review == null && item.installed == null
            ? l10n.aiSetStoreInstalling
            : l10n.aiSetStoreUpdating,
        onPressed: onPressed,
      ),
    );
  }

  /// The blocks of one desktop column, spaced like the page's own.
  Widget _blocks(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: SettingsScaffold.blockGap,
    children: children,
  );

  Widget _frame(List<Widget> children, {List<Widget> actions = const []}) =>
      SettingsScaffold(
        title: AppLocalizations.of(context).aiSetSkillsTitle,
        parentPath: SkillPaths.home,
        maxWidth: _desktopWidth,
        actions: actions,
        children: children,
      );
}
