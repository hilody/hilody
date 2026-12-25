import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/gen/app_localizations.dart';
import 'src/database/old_database_file.dart';

final _log = Logger('startup.refused_db');

/// Dedicated startup screen shown when the schema guard or migration preflight
/// refuses `hilody.db` (too new, too old, or incompatible baseline).
///
/// Tells the user plainly why Hilody did not open the file, suggests updating
/// the app, offers "Xoá dữ liệu và bắt đầu lại" behind a destructive
/// confirmation dialog, and exposes a copyable technical detail block.
class HilodyRefusedDbApp extends StatelessWidget {
  const HilodyRefusedDbApp({
    super.key,
    required this.reason,
    required this.technicalDetail,
    required this.onDeleteAndRestart,
    this.locale,
    this.hasLocalCopies = false,
  });

  final RefusedDatabaseReason reason;
  final String technicalDetail;
  final Future<void> Function() onDeleteAndRestart;
  final Locale? locale;

  /// Local copies of remote tracks exist: the reset deletes them too.
  final bool hasLocalCopies;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Hilody',
      theme: buildHilodyTheme(brightness: Brightness.light),
      darkTheme: buildHilodyTheme(brightness: Brightness.dark),
      themeMode: ThemeMode.system,
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) =>
          KButtonStyleScope(child: child ?? const SizedBox.shrink()),
      home: _RefusedDbScreen(
        reason: reason,
        technicalDetail: technicalDetail,
        onDeleteAndRestart: onDeleteAndRestart,
        hasLocalCopies: hasLocalCopies,
      ),
    );
  }
}

class _RefusedDbScreen extends StatefulWidget {
  const _RefusedDbScreen({
    required this.reason,
    required this.technicalDetail,
    required this.onDeleteAndRestart,
    required this.hasLocalCopies,
  });

  final RefusedDatabaseReason reason;
  final String technicalDetail;
  final Future<void> Function() onDeleteAndRestart;
  final bool hasLocalCopies;

  @override
  State<_RefusedDbScreen> createState() => _RefusedDbScreenState();
}

class _RefusedDbScreenState extends State<_RefusedDbScreen> {
  bool _deleting = false;
  bool _deleteFailed = false;

  Future<void> _copyDetail(AppLocalizations l10n) async {
    await Clipboard.setData(ClipboardData(text: widget.technicalDetail));
    if (!mounted) return;
    showAppSnackBar(context, l10n.appDbRefusedCopied);
  }

  Future<void> _askAndReset(AppLocalizations l10n) async {
    if (_deleting) return;
    final confirmed = await confirmAction(
      context,
      title: l10n.appDbRefusedConfirmTitle,
      message: [
        l10n.appDbRefusedConfirmBody,
        if (widget.hasLocalCopies) l10n.appDbRefusedConfirmCopies,
      ].join(' '),
      confirmLabel: l10n.appDbRefusedConfirmButton,
      cancelLabel: l10n.appDbRefusedCancelButton,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _deleting = true;
      _deleteFailed = false;
    });
    try {
      await widget.onDeleteAndRestart();
    } on Object catch (error, stack) {
      _log.warning(
        'Failed to delete refused database and restart',
        error,
        stack,
      );
      if (mounted) {
        setState(() => _deleteFailed = true);
      }
    } finally {
      if (mounted) {
        setState(() => _deleting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = switch (widget.reason) {
      RefusedDatabaseReason.newerVersion => l10n.appDbRefusedNewerTitle,
      RefusedDatabaseReason.olderOrIncompatible =>
        l10n.appDbRefusedIncompatibleTitle,
    };
    final body = switch (widget.reason) {
      RefusedDatabaseReason.newerVersion => l10n.appDbRefusedNewerBody,
      RefusedDatabaseReason.olderOrIncompatible =>
        l10n.appDbRefusedIncompatibleBody,
    };

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(KSpace.x6),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: KLayout.readable),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    KIcons.warning,
                    size: KIconSize.hero,
                    color: scheme.error,
                  ),
                  const KGap(KSpace.x4),
                  Text(title, style: theme.textTheme.headlineSmall),
                  const KGap(KSpace.x3),
                  Text(body, style: theme.textTheme.bodyLarge),
                  if (_deleteFailed) ...[
                    const KGap(KSpace.x4),
                    KInlineNotice(
                      icon: KIcons.errorCircle,
                      tone: KInlineNoticeTone.error,
                      message: l10n.appDbRefusedDeleteFailed,
                    ),
                  ],
                  const KGap(KSpace.x5),
                  OutlinedButton.icon(
                    onPressed: _deleting
                        ? null
                        : () => unawaited(_askAndReset(l10n)),
                    icon: _deleting
                        ? const SizedBox.square(
                            dimension: KIconSize.sm,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            KIcons.delete,
                            size: KIconSize.sm,
                            color: scheme.error,
                          ),
                    label: Text(
                      l10n.appDbRefusedDeleteAction,
                      style: TextStyle(color: _deleting ? null : scheme.error),
                    ),
                  ),
                  const KGap(KSpace.x6),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: KRadius.lg,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(KSpace.x4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  l10n.appDbRefusedTechTitle,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => unawaited(_copyDetail(l10n)),
                                icon: const Icon(
                                  KIcons.copy,
                                  size: KIconSize.sm,
                                ),
                                label: Text(l10n.appDbRefusedCopyButton),
                              ),
                            ],
                          ),
                          const KGap(KSpace.x2),
                          SelectionArea(
                            child: Text(
                              widget.technicalDetail,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontFamily: KFont.mono,
                                fontFamilyFallback: KFont.monoFallback,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
