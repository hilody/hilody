import '../../../../l10n/gen/app_localizations.dart';
import '../../state/translation/translation_credit_provider.dart';
import 'translation_language_name.dart';

/// The words of the translation credit: "Dịch bởi plugin · model · phong cách
/// · ngôn ngữ", "Bản có sẵn của plugin" for a translation another plugin
/// saved, and the count of lines done for a run that stopped half way.
String translationCreditText(AppLocalizations l10n, TranslationCredit credit) {
  final language = translationLanguageName(l10n, credit.target);
  final by = [credit.plugin, credit.model, credit.style].nonNulls.join(' · ');
  return credit.other
      ? l10n.lyricsTranslationCreditOther(credit.plugin)
      : credit.partial
      ? l10n.lyricsTranslationCreditPartial(
          by,
          language,
          credit.linesDone,
          credit.linesTotal,
        )
      : l10n.lyricsTranslationCredit(by, language);
}
