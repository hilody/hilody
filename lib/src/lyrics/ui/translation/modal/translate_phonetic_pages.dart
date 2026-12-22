import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../text/domain/romanizer.dart';
import '../../../domain/reading/reading_prefs.dart';
import '../../../state/reading/reading_commands.dart';
import '../../../state/reading/reading_prefs_provider.dart';
import '../../reading/reading_names.dart';
import '../../lyrics_plain_rows.dart';
import 'translate_frame.dart';
import 'translate_page_parts.dart';

/// Writes one choice and closes its page; a refused write keeps the page open
/// with [failed] set.
mixin _SaveAndClose<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool failed = false;
  bool _saving = false;

  Future<void> save(Future<bool> Function(ReadingCommands) write) async {
    if (_saving) return;
    _saving = true;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final saved = await write(ref.read(readingCommandsProvider));
    _saving = false;
    // Already closing: popping again would take the page underneath.
    if (!mounted || route?.isCurrent == false) return;
    if (saved) {
      navigator.pop();
    } else {
      setState(() => failed = true);
    }
  }

  Widget page(String title, List<Widget> children) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TranslatePageHeader(
        title: title,
        onClose: () => Navigator.of(context).pop(),
      ),
      if (failed)
        TranslateCaption(
          AppLocalizations.of(context).lyricsTranslatePhoneticSaveFailed,
          error: true,
        ),
      Flexible(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [...children, const KGap(KSpace.x2)],
          ),
        ),
      ),
    ],
  );

  /// "Dùng lại mặc định cho bài này", back to [value].
  Widget resetRow(String value, VoidCallback onTap) {
    final l = AppLocalizations.of(context);
    return LyricsPlainRows(
      child: KListRow(
        leading: const Icon(KIcons.reset),
        title: Text(l.lyricsTranslatePhoneticReset),
        subtitle: Text(l.lyricsTranslatePhoneticResetDesc(value)),
        onTap: onTap,
      ),
    );
  }
}

/// "Kiểu phiên âm": the styles of the song's language, without "off" (the
/// switch does that).
class TranslatePhoneticStylePage extends ConsumerStatefulWidget {
  const TranslatePhoneticStylePage({
    super.key,
    required this.control,
    required this.lang,
  });

  final TranslateModalControl control;
  final ReadingLang lang;

  @override
  ConsumerState<TranslatePhoneticStylePage> createState() =>
      _TranslatePhoneticStylePageState();
}

class _TranslatePhoneticStylePageState
    extends ConsumerState<TranslatePhoneticStylePage>
    with _SaveAndClose {
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final id = widget.control.trackId;
    final lang = widget.lang;
    final global = ref.watch(globalReadingPrefsProvider);
    final own =
        ref.watch(trackReadingOverrideProvider(id)).value ??
        TrackReadingOverride.empty;
    final chosen = readingStyleOf(own.applyTo(global, trackLang: lang), lang);
    return page(l.lyricsTranslatePhoneticStyleTitle, [
      TranslateSectionTitle(readingLangName(l, lang)),
      for (final style in readingStyles(lang))
        if (!offReadingStyles.contains(style))
          SelectionRow(
            title: Text(readingStyleName(l, style)),
            selected: style == chosen,
            onTap: () => save((c) => c.setTrackStyle(id, style)),
          ),
      if (own.style != null)
        resetRow(
          readingStyleName(l, readingStyleOf(global, lang)),
          () => save((c) => c.setTrackStyle(id, null)),
        ),
    ]);
  }
}

/// "Nguồn phiên âm": where this song's reading comes from.
class TranslatePhoneticSourcePage extends ConsumerStatefulWidget {
  const TranslatePhoneticSourcePage({super.key, required this.control});

  final TranslateModalControl control;

  @override
  ConsumerState<TranslatePhoneticSourcePage> createState() =>
      _TranslatePhoneticSourcePageState();
}

class _TranslatePhoneticSourcePageState
    extends ConsumerState<TranslatePhoneticSourcePage>
    with _SaveAndClose {
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final id = widget.control.trackId;
    final global = ref.watch(globalReadingPrefsProvider);
    final own =
        ref.watch(trackReadingOverrideProvider(id)).value ??
        TrackReadingOverride.empty;
    final chosen = own.source ?? global.source;
    return page(l.lyricsTranslatePhoneticSourceTitle, [
      TranslateCaption(l.lyricsReadingSourceHint),
      for (final mode in ReadingSourceMode.values)
        SelectionRow(
          title: Text(readingSourceName(l, mode)),
          subtitle: Text(readingSourceDescription(l, mode)),
          selected: mode == chosen,
          enabled: readingSourceAvailable(mode),
          onTap: () => save((c) => c.setTrackSource(id, mode)),
        ),
      if (own.source != null)
        resetRow(
          readingSourceShortName(l, global.source),
          () => save((c) => c.setTrackSource(id, null)),
        ),
    ]);
  }
}
