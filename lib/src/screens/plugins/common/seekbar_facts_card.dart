import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/package/package_limits.dart'
    show maxSeekbarImageSide;
import '../../../plugins/domain/package/seekbar_spec.dart';
import 'plugin_labels.dart';
import 'seekbar_facts.dart';

/// "sha256 abcdef…12345": the first six and last five characters.
String shortSha(String sha) => sha.length <= 12
    ? sha
    : '${sha.substring(0, 6)}…${sha.substring(sha.length - 5)}';

/// The summary under the "Dữ kiện tĩnh ›" row: what the package holds, that
/// it has no code and no flags.
String seekbarFactsSummary(
  AppLocalizations l10n,
  Iterable<String> assetNames,
  int? bytes,
) {
  final files = seekbarFilesText(l10n, assetNames);
  return l10n.pluginsSkFactsSummary(
    l10n.pluginsSkPackageNoCode(
      bytes == null
          ? files
          : l10n.pluginsSkPackageSize(files, formatPackageSize(bytes)),
    ),
  );
}

/// The static facts of a seek bar package, in the card every kind shares: a
/// row per fact (icon, name, one line of detail, the value) then the line
/// that says which content was checked. Read from the package, never from
/// the plugin's own words. [installed] picks "gói đang cài" over "gói sắp
/// cài" in the last line.
class SeekbarFactsCard extends StatelessWidget {
  const SeekbarFactsCard({
    super.key,
    required this.spec,
    required this.assetNames,
    required this.sizeBytes,
    required this.sha256,
    this.installed = false,
  });

  final SeekbarSpec spec;

  /// Paths or bare names of the image files the package holds.
  final Iterable<String> assetNames;

  /// Size of the package; null while it is not known.
  final int? sizeBytes;
  final String sha256;
  final bool installed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final lottie = spec.thumb is LottieThumb;
    final files = seekbarFilesText(l10n, assetNames);
    final sha = shortSha(sha256);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.x2,
      children: [
        Material(
          color: scheme.surfaceContainerLow,
          shape: KShape.of(KRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _FactRow(
                icon: KIcons.online,
                title: l10n.pluginsSkFactHost,
                detail: l10n.pluginsSkFactHostSub,
                value: l10n.pluginsSkValueNone,
                ok: true,
              ),
              _FactRow(
                icon: KIcons.sandbox,
                title: l10n.pluginsSkFactCode,
                detail: l10n.pluginsSkCodeNone,
                value: l10n.pluginsSkValueNone,
                ok: true,
              ),
              _FactRow(
                icon: KIcons.image,
                title: lottie
                    ? l10n.pluginsSkFactAnimation
                    : l10n.pluginsSkFactImage,
                detail: lottie
                    ? l10n.pluginsSkFactAnimationSub
                    : l10n.pluginsSkFactImageSub(maxSeekbarImageSide),
                value: l10n.pluginsSkValuePass,
                ok: true,
              ),
              _FactRow(
                icon: KIcons.info,
                title: l10n.pluginsSkFactSize,
                detail: sizeBytes == null
                    ? files
                    : l10n.pluginsSkPackageSize(
                        files,
                        formatPackageSize(sizeBytes!),
                      ),
              ),
              _FactRow(
                icon: KIcons.seekBar,
                title: l10n.pluginsSkFactBase,
                detail: seekbarCanHoldStar(spec)
                    ? l10n.pluginsSkBaseCanStar
                    : l10n.pluginsSkBaseNoStar,
                value: seekbarBaseTitle(l10n, spec),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
          child: Text(
            installed
                ? l10n.pluginsSkShaInstalled(sha)
                : l10n.pluginsSkShaPending(sha),
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({
    required this.icon,
    required this.title,
    required this.detail,
    this.value,
    this.ok = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String? value;

  /// The value is a passed check: a tick after it.
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.x4,
          vertical: KSpace.x3,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: KSpace.x3,
          children: [
            Icon(icon, size: KIconSize.md, color: scheme.onSurfaceVariant),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.bodyLarge),
                  Text(
                    detail,
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (value != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: KSpace.x1,
                children: [
                  Text(
                    value!,
                    style: text.labelLarge?.copyWith(
                      color: ok ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                  if (ok)
                    Icon(
                      KIcons.check,
                      size: KIconSize.sm,
                      color: scheme.primary,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
