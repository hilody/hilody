import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../state/translation/translation_commands.dart';
import '../../../state/translation/translation_services_provider.dart';
import '../../lyrics_plain_rows.dart';
import 'translate_frame.dart';
import 'translate_links.dart';
import 'translate_page_parts.dart';
import 'translate_scope_segmented.dart';
import 'translate_service_row.dart';

/// "Dịch vụ dịch": what is sent (behind the ⓘ of the title), "Áp dụng cho", the
/// installed translate plugins as icon rows (one choice, tint only) and
/// "Tải thêm plugin dịch". Choosing a service closes the page.
class TranslateServicePage extends ConsumerStatefulWidget {
  const TranslateServicePage({super.key, required this.control});

  final TranslateModalControl control;

  @override
  ConsumerState<TranslateServicePage> createState() =>
      _TranslateServicePageState();
}

class _TranslateServicePageState extends ConsumerState<TranslateServicePage>
    with KModalCloseOnce<TranslateServicePage> {
  bool _saving = false;

  Future<void> _pick(TranslateService service) async {
    if (_saving || closing) return;
    _saving = true;
    final messenger = ScaffoldMessenger.of(context);
    final failed = AppLocalizations.of(context).lyricsTranslateWriteFailed;
    try {
      await ref.read(translationCommandsProvider).setService(service.installId);
    } on Object {
      // The choice was not saved: the page stays so the user can try again.
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(failed)));
      }
      return;
    } finally {
      _saving = false;
    }
    requestModalClose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final services = ref.watch(translateServicesProvider).value;
    final current = services?.current;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TranslatePageHeader(
          title: l10n.lyricsTranslateServicePageTitle,
          hint: l10n.lyricsTranslateServiceSent,
          onClose: () => Navigator.of(context).pop(),
        ),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const TranslateScopeSegmented(),
                TranslateSectionTitle(l10n.lyricsTranslateServiceSection),
                for (final service
                    in services?.all ?? const <TranslateService>[])
                  SelectionRow(
                    leading: TranslateServiceIcon(service: service),
                    title: TranslateServiceName(
                      service,
                      selected: service.installId == current?.installId,
                    ),
                    selected: service.installId == current?.installId,
                    onTap: () => _pick(service),
                  ),
                LyricsPlainRows(
                  child: KListRow(
                    leading: const Icon(KIcons.add),
                    title: Text(l10n.lyricsTranslateMoreServices),
                    subtitle: Text(l10n.lyricsTranslateMoreServicesSub),
                    onTap: () =>
                        openTranslateStore(context, ref, widget.control),
                  ),
                ),
                const KGap(KSpace.x2),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
