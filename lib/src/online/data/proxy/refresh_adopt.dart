import '../../../foundation/result.dart';
import '../../domain/contract/stream_answer.dart';
import 'playthrough.dart';
import 'proxy_refusal.dart';
import 'refresh_result.dart';

/// The progressive adopt: the new answer's url is followed from the origin
/// at the next chunk (the splice guard checks the total there).
RefreshAdopt adoptProgressive(Playthrough p) =>
    (answer, {required view, required deadline, required cancel}) {
      if (answer.container == StreamContainer.hls) {
        return Err(
          failureOfRefusal(
            ProxyRefusal.badAnswer,
            installId: p.installId,
            sourceName: view.name,
          ),
        );
      }
      return Ok(() {
        p.answer = answer;
        p.target = null;
      });
    };
