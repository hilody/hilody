import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/output/chat_outcome.dart';
import 'package:hilody/src/ai/domain/output/outcome_mapper.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

final _now = DateTime(2026, 11, 27, 12);

const _host = 'api.example.com';

ChatOutcomeContext _ctx() => ChatOutcomeContext(now: _now, host: _host);

/// end / card / action / error code / host / seconds until retry.
String _enc(ChatOutcomeView v) =>
    '${v.end.name}/${v.card?.name}/${v.action.name}/${v.errorCode?.name}/'
    '${v.host == null ? '-' : 'host'}/'
    '${v.retryAt == null ? '-' : v.retryAt!.difference(_now).inSeconds}';

FetchFailureInfo _f(
  FetchFailureKind k, {
  Duration? retry,
  String message = '',
}) => FetchFailureInfo(kind: k, retryAfter: retry, message: message);

/// The card each fetch failure shows, with the end the run gives it.
String _card(String end, String rest) => '$end/$rest';

final _bodyRefused = _f(
  FetchFailureKind.invalidRequest,
  message: 'the request body is larger than 1 MiB',
);

/// Fetch failures the host attaches to a failed run and the card each one
/// shows (without the end).
final _cards = <String, (FetchFailureInfo?, String)>{
  'none': (null, ''),
  'network': (_f(FetchFailureKind.network), 'network/retry/server/host/-'),
  'blockedHost': (
    _f(FetchFailureKind.blockedHost),
    'hostNotAllowed/none/server/host/-',
  ),
  'notConsented': (
    _f(FetchFailureKind.notConsented),
    'hostNotAllowed/none/server/host/-',
  ),
  'invalidRequest': (
    _f(FetchFailureKind.invalidRequest, message: 'bad'),
    'badRequest/retry/badRequest/-/-',
  ),
  'invalidRequest, body over 1 MiB': (
    _bodyRefused,
    'tooLarge/newConversation/tooLarge/-/-',
  ),
  'invalidResponse': (
    _f(FetchFailureKind.invalidResponse),
    'badRequest/retry/badRequest/-/-',
  ),
  'rateLimited': (
    _f(FetchFailureKind.rateLimited, retry: const Duration(seconds: 45)),
    'rateLimited/retry/rateLimit/-/45',
  ),
};

void main() {
  group('RunFailed: every reason x fetch keeps the fetch card', () {
    for (final reason in RunFailReason.values) {
      final timeout = reason == RunFailReason.timeout;
      test(reason.name, () {
        for (final e in _cards.entries) {
          final (fetch, card) = e.value;
          final v = mapChatOutcome(
            RunFailed(reason, fetchFailure: fetch),
            _ctx(),
          );
          final expected = fetch == null
              ? (timeout
                    ? 'stopped/timeout/retry/server/-/-'
                    : 'error/pluginError/retry/server/-/-')
              : _card(timeout ? 'stopped' : 'error', card);
          expect(_enc(v), expected, reason: e.key);
        }
      });
    }

    // The one reachable abandoned result: the host's deadline.
    test('timeout with an abandoned fetch', () {
      final v = mapChatOutcome(
        RunFailed(
          RunFailReason.timeout,
          fetchFailure: _f(FetchFailureKind.abandoned),
        ),
        _ctx(),
      );
      expect(_enc(v), 'stopped/timeout/retry/server/-/-');
    });
  });

  group('RunScriptError with code server: a fetch behind it is the card', () {
    test('each fetch', () {
      for (final e in _cards.entries) {
        final (fetch, card) = e.value;
        final v = mapChatOutcome(
          RunScriptError(RunErrorKind.server, 'ai:server', fetchFailure: fetch),
          _ctx(),
        );
        final expected = fetch == null
            ? 'error/server/retry/server/-/-'
            : _card('error', card);
        expect(_enc(v), expected, reason: e.key);
      }
    });

    // The host cannot leave an abandoned fetch on a script error or a run
    // that returned.
    test('unreachable: an abandoned fetch', () {
      final fetch = _f(FetchFailureKind.abandoned);
      expect(
        _enc(
          mapChatOutcome(
            RunScriptError(
              RunErrorKind.server,
              'ai:server',
              fetchFailure: fetch,
            ),
            _ctx(),
          ),
        ),
        'stopped/timeout/retry/server/-/-',
      );
    });
  });
}
