import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/online/data/proxy/failure_log.dart';
import 'package:hilody/src/online/data/proxy/remote_failure_map.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/failure/run_outcome_failures.dart';
import 'package:hilody/src/online/ui/states/failure_style.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';
import 'package:hilody/src/plugins/domain/run/run_failure_mapping.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/screens/plugins/logs/log_rows.dart';

void main() {
  test('a refused stream host skips the track, the device is not offline', () {
    final f = failureOfHttp(
      PluginHttpFailure.tls,
      installId: 'p',
      sourceName: 'S',
    )!;
    expect(f.failureClass, RemoteFailureClass.track);
    expect(f.cause, RemoteFailureCause.insecure);
    expect(logKindOf(f), 'tls');
    expect(logKindLabel(AppLocalizationsVi(), 'tls'), 'lỗi kết nối bảo mật');
  });

  test('the row says the connection is not secure, without error colour', () {
    final block = failureBlock(
      AppLocalizationsVi(),
      const PlayFailure(
        PlayFailureKind.refused,
        sourceName: 'S',
        cause: RemoteFailureCause.insecure,
      ),
    );
    expect(block.line, 'Không tạo được kết nối bảo mật tới nguồn này');
    expect(block.broken, isFalse);
  });

  test('a script "network" after a refused connection is not offline', () {
    OnlineFailureKind kindOf({required bool tlsFailed}) {
      final outcome = mapEngineResult(
        const EngineResult(
          status: EngineStatus.scriptError,
          errorKind: EngineErrorKind.network,
          fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
        ),
        tlsFailed: tlsFailed,
      );
      final decision = decideOnlineRun(outcome, role: OnlineScriptRole.page);
      return (decision as OnlineRunFailed).failure.kind;
    }

    expect(kindOf(tlsFailed: false), OnlineFailureKind.network);
    expect(kindOf(tlsFailed: true), OnlineFailureKind.insecure);
    expect(
      failureStyleOf(OnlineFailureKind.insecure),
      OnlineFailureStyle.insecure,
    );
    expect(
      AppLocalizationsVi().onlineInsecureTitle('S'),
      'Không tạo được kết nối bảo mật tới S.',
    );
  });
}
