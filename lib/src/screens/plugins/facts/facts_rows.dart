import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/size_text.dart';
import '../../../plugins/domain/facts/package_changes.dart';
import '../../../plugins/domain/facts/package_facts.dart';
import '../../../plugins/state/plugin_facts_provider.dart';

/// The rows of "Dữ kiện tĩnh": one per fact, the number at the end; what asks
/// for a look is in the error colour.
List<Widget> factsRows(BuildContext context, PackageFactsView view) {
  final l10n = AppLocalizations.of(context);
  final facts = view.facts;
  final changes = view.changes;
  return [
    _FactRow(
      icon: KIcons.online,
      title: l10n.pluginsFactsHosts,
      lines: [
        for (final host in _foreignFirst(facts.hosts.keys))
          '${_hostText(l10n, host)} ×${facts.hosts[host]}',
      ],
      mono: true,
    ),
    _FactRow(
      icon: KIcons.extension,
      title: l10n.pluginsFactsApis,
      lines: [
        for (final e in facts.apis.entries)
          '${_apiName(l10n, e.key)} ×${e.value}',
      ],
    ),
    _FactRow(
      icon: KIcons.lockClosed,
      title: l10n.pluginsFactsEval,
      lines: [l10n.pluginsFactsEvalBlocked],
      value: '',
    ),
    _FactRow(
      icon: KIcons.fileSize,
      title: l10n.pluginsFactsSize,
      lines: [
        '${_sizeLine(l10n, facts)} · ${facts.hardToRead ? l10n.pluginsFactsScrambled : l10n.pluginsFactsPlain}',
      ],
      value: facts.hardToRead ? l10n.pluginsFactsHardToRead : '',
      flag: facts.hardToRead,
    ),
    _FactRow(
      icon: KIcons.warning,
      title: l10n.pluginsFactsAi,
      lines: [
        for (final n in facts.aiNotes) 'src/${n.file}:${n.line} “${n.text}”',
      ],
      flag: true,
    ),
    if (changes != null) ...[
      _FactRow(
        icon: KIcons.info,
        title: l10n.pluginsFactsFiles,
        lines: [
          for (final e in changes.files.entries)
            switch (e.value) {
              FileChange.added => l10n.pluginsFactsFileAdded(e.key),
              FileChange.removed => l10n.pluginsFactsFileRemoved(e.key),
              FileChange.changed => e.key,
            },
        ],
      ),
      _FactRow(
        icon: KIcons.online,
        title: l10n.pluginsFactsNewHosts,
        lines: [
          for (final host in _foreignFirst(changes.newHosts))
            _hostText(l10n, host),
        ],
        mono: true,
        flag: true,
      ),
      _FactRow(
        icon: KIcons.webSession,
        title: l10n.pluginsFactsNewApis,
        lines: [for (final api in changes.newApis) _apiName(l10n, api)],
        flag: true,
      ),
    ],
  ];
}

/// The line under "Dữ kiện tĩnh" on the plugin page, and whether it warns.
({String text, bool flag}) factsSummary(
  AppLocalizations l10n,
  PackageFacts facts,
) {
  final flags = [
    if (facts.aiNotes.isNotEmpty) l10n.pluginsFactsFlagAi,
    if (facts.hardToRead) l10n.pluginsFactsFlagHard,
  ];
  return flags.isEmpty
      ? (
          text: l10n.pluginsFactsNoFlags(
            '${_sizeLine(l10n, facts)} · ${l10n.pluginsFactsPlain}',
          ),
          flag: false,
        )
      : (
          text: l10n.pluginsFactsFlags(flags.length, flags.join(', ')),
          flag: true,
        );
}

final _foreign = RegExp(r'[^\x00-\x7f…]');

/// The look-alikes of [_hostText] first, so that a folded list shows them.
List<String> _foreignFirst(Iterable<String> hosts) => [
  ...hosts.where(_foreign.hasMatch),
  ...hosts.where((host) => !_foreign.hasMatch(host)),
];

/// [host] as the card shows it. Letters outside a–z can pass for others
/// (a Cyrillic `а`) or turn the line around, so they are named and kept apart.
String _hostText(AppLocalizations l10n, String host) => _foreign.hasMatch(host)
    ? l10n.pluginsFactsForeignHost('\u2068$host\u2069')
    : host;

String _sizeLine(AppLocalizations l10n, PackageFacts facts) =>
    l10n.pluginsFactsSizeLine(
      facts.fileCount,
      formatBytes(facts.bytes, l10n.localeName),
    );

/// The name a plugin author writes, which is also what the host API docs use.
String _apiName(AppLocalizations l10n, PluginApi api) =>
    api == PluginApi.webSession
    ? l10n.pluginsFactsWebSession
    : pluginApiNames.entries.firstWhere((e) => e.value == api).key;

/// What was checked: the package itself, by its hash, not its repository.
class FactsHashLine extends StatelessWidget {
  const FactsHashLine({super.key, required this.view, required this.installed});

  final PackageFactsView view;

  /// The package on the device, not one about to be installed.
  final bool installed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final sha = view.sha256;
    if (sha == null || sha.length < 12) return const SizedBox.shrink();
    final short = '${sha.substring(0, 6)}…${sha.substring(sha.length - 5)}';
    return Text(
      installed
          ? l10n.pluginsFactsHashInstalled(short)
          : l10n.pluginsFactsHashHeld(short),
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
  }
}

class _FactRow extends StatefulWidget {
  const _FactRow({
    required this.icon,
    required this.title,
    required this.lines,
    this.value,
    this.flag = false,
    this.mono = false,
  });

  final IconData icon;
  final String title;
  final List<String> lines;

  /// What stands at the end of the row; the number of [lines] when null.
  final String? value;

  /// Warns when there is anything to show.
  final bool flag;
  final bool mono;

  @override
  State<_FactRow> createState() => _FactRowState();
}

class _FactRowState extends State<_FactRow> {
  static const _short = 3;

  /// A package can hold tens of thousands of made-up addresses; drawing them
  /// all would freeze the screen.
  static const _most = 200;

  var _open = false;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final lines = widget.lines;
    final flag = widget.flag && lines.isNotEmpty;
    // Never hide a single line behind a button that takes one itself.
    final folds = lines.length > _short + 1;
    final shown = lines
        .take(
          !folds
              ? lines.length
              : _open
              ? _most
              : _short,
        )
        .toList();
    final rest = lines.length - shown.length;
    final fold = _open ? l10n.pluginsFactsLess : l10n.pluginsFactsMore(rest);
    return SetupRowFrame(
      longSubtitle: lines.isNotEmpty,
      leading: Icon(widget.icon, color: flag ? scheme.error : null),
      title: Text(widget.title),
      titleStyle: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: FontWeight.w500,
      ),
      subtitle: lines.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in shown)
                  Text(
                    line,
                    style: widget.mono
                        ? const TextStyle(
                            fontFamily: KFont.mono,
                            fontFamilyFallback: KFont.monoFallback,
                          )
                        : null,
                  ),
                if (_open && rest > 0) Text(l10n.pluginsFactsRest(rest)),
                if (folds)
                  Semantics(
                    button: true,
                    expanded: _open,
                    excludeSemantics: true,
                    label: '${widget.title}, $fold',
                    onTap: _toggle,
                    child: TextButton(
                      onPressed: _toggle,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsetsDirectional.only(
                          end: KSpace.x2,
                        ),
                      ),
                      child: Text(fold),
                    ),
                  ),
              ],
            ),
      // A word may be wider than large text leaves room for; a number is not.
      sharedTrailing: widget.value?.isNotEmpty ?? false,
      trailing: Text(
        widget.value ?? '${lines.length}',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: flag ? scheme.error : scheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
