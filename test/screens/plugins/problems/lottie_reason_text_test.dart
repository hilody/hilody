import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations_en.dart';
import 'package:kanaru/l10n/gen/app_localizations_vi.dart';
import 'package:kanaru/src/plugins/domain/package/lottie_rules.dart';
import 'package:kanaru/src/screens/plugins/problems/problem_texts.dart';

const _codes = [
  LottieProblem.format,
  LottieProblem.depth,
  LottieProblem.nodes,
  LottieProblem.frameRate,
  LottieProblem.duration,
  LottieProblem.canvas,
  LottieProblem.threeD,
  LottieProblem.assets,
  LottieProblem.layers,
  LottieProblem.layerType,
  LottieProblem.matte,
  LottieProblem.effects,
  LottieProblem.expression,
  LottieProblem.shape,
  LottieProblem.starPoints,
  LottieProblem.layerIndex,
  LottieProblem.parent,
  LottieProblem.parentCycle,
  LottieProblem.recolor,
  LottieProblem.paused,
  LottieProblem.slots,
  LottieProblem.dash,
  LottieProblem.gradient,
  LottieProblem.key,
  LottieProblem.number,
  LottieProblem.easing,
  'decode',
];

void main() {
  test('every Lottie rule code has its own text in both languages', () {
    final en = AppLocalizationsEn();
    final vi = AppLocalizationsVi();
    final seenEn = <String>{};
    final seenVi = <String>{};
    for (final code in _codes) {
      expect(lottieReasonToken(code), isNot('other'), reason: code);
      final textEn = en.pluginsReasonAssetLottie(
        'a.json',
        lottieReasonToken(code),
      );
      final textVi = vi.pluginsReasonAssetLottie(
        'a.json',
        lottieReasonToken(code),
      );
      expect(textEn, isNot(contains('breaks a limit')), reason: code);
      expect(seenEn.add(textEn), isTrue, reason: 'en repeats for $code');
      expect(seenVi.add(textVi), isTrue, reason: 'vi repeats for $code');
    }
  });

  test('an unknown code falls back to the general line', () {
    expect(lottieReasonToken('new-rule'), 'other');
    expect(
      AppLocalizationsEn().pluginsReasonAssetLottie('a.json', 'other'),
      'a.json: this Lottie file breaks a limit',
    );
  });
}
