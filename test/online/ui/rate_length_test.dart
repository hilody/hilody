import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations_vi.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/ui/states/failure_style.dart';
import 'package:kanaru/src/online/ui/states/rate_length.dart';

void main() {
  final l10n = AppLocalizationsVi();

  test('seconds below a minute, minutes rounded up from it', () {
    expect(rateLengthText(l10n, const Duration(seconds: 45)), '45 giây');
    expect(
      rateLengthText(l10n, const Duration(milliseconds: 44100)),
      '45 giây',
    );
    expect(rateLengthText(l10n, const Duration(seconds: 60)), '1 phút');
    expect(rateLengthText(l10n, const Duration(seconds: 61)), '2 phút');
    expect(rateLengthText(l10n, const Duration(minutes: 5)), '5 phút');
  });

  test('countdown reads m:ss', () {
    expect(countdownText(const Duration(seconds: 48)), '0:48');
    expect(countdownText(const Duration(seconds: 65)), '1:05');
    expect(countdownText(const Duration(seconds: -3)), '0:00');
  });

  test('kinds map to the styles of the failure table', () {
    expect(
      failureStyleOf(OnlineFailureKind.network),
      OnlineFailureStyle.offline,
    );
    expect(
      failureStyleOf(OnlineFailureKind.pluginChanged),
      OnlineFailureStyle.serverDown,
    );
    expect(
      failureStyleOf(OnlineFailureKind.blockedHost),
      OnlineFailureStyle.invalid,
    );
    expect(
      failureStyleOf(OnlineFailureKind.paused),
      OnlineFailureStyle.rateLimited,
    );
    expect(
      failureStyleOf(OnlineFailureKind.authFailed),
      OnlineFailureStyle.needsConfig,
    );
  });
}
