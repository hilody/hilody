import 'dart:async';
import 'dart:convert';

import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/net/fetcher.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';

/// A few real lines of AutoEq's `results/INDEX.md`, read 25/12.
const headphoneIndex = '''
# Index
This is a list of all equalization profiles. Target is in parentheses if there are results with multiple targets
from the same source.

- [1Custom SA02](./crinacle/711%20in-ear/1Custom%20SA02) by crinacle on 711
- [1MORE Aero (ANC On)](./HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20(ANC%20On)) by HypetheSonics on GRAS RA0045
- [Apple EarPods](./Super%20Review/earbud/Apple%20EarPods) by Super Review
- [Sennheiser HD 600](./oratory1990/over-ear/Sennheiser%20HD%20600) by oratory1990
''';

/// `oratory1990/over-ear/Sennheiser HD 600/… FixedBandEQ.txt`, read 25/12.
const hd600Eq = '''
Preamp: -7.5 dB
Filter 1: ON PK Fc 31 Hz Gain 6.9 dB Q 1.41
Filter 2: ON PK Fc 62 Hz Gain 3.3 dB Q 1.41
Filter 3: ON PK Fc 125 Hz Gain -1.1 dB Q 1.41
Filter 4: ON PK Fc 250 Hz Gain -1.6 dB Q 1.41
Filter 5: ON PK Fc 500 Hz Gain 0.6 dB Q 1.41
Filter 6: ON PK Fc 1000 Hz Gain -0.8 dB Q 1.41
Filter 7: ON PK Fc 2000 Hz Gain 0.1 dB Q 1.41
Filter 8: ON PK Fc 4000 Hz Gain -1.0 dB Q 1.41
Filter 9: ON PK Fc 8000 Hz Gain 3.9 dB Q 1.41
Filter 10: ON PK Fc 16000 Hz Gain -6.5 dB Q 1.41
''';

/// The levels those gains give, worked out by the response function of the
/// approved mockup (`_equalizer.js`), not by the app.
const hd600Levels = [7.5, 4.4, -0.5, -1.5, 0.2, -0.7, -0.1, -0.5, 3.3, -6.2];

/// Stands in for the network: nothing here opens a socket.
class FakeAutoEqFetcher extends HttpFetcher {
  FakeAutoEqFetcher({this.index = headphoneIndex});

  String index;

  /// The list fails while true.
  bool offline = false;

  /// The answer for a headphone's numbers, by its folder name: a [String], a
  /// [Completer] of one, or nothing for [hd600Eq]. A null fails.
  final Map<String, Object?> numbers = {};

  /// Where every answer claims to come from; null = where it was asked for.
  Uri? finalUrl;

  final List<(Uri, NetPolicy, int?)> asked = [];

  @override
  Future<Result<FetchResult, FetchFailure>> get(
    Uri uri,
    NetPolicy policy, {
    AddressKind? catalogKind,
    int? maxBytes,
    int? expectedSize,
    CancelToken? cancel,
    void Function(int received, int? total)? onProgress,
  }) async {
    asked.add((uri, policy, maxBytes));
    final segments = uri.pathSegments;
    Object? answer;
    if (segments.last == 'INDEX.md') {
      answer = offline ? null : index;
    } else {
      final name = segments[segments.length - 2];
      answer = numbers.containsKey(name) ? numbers[name] : hd600Eq;
    }
    if (answer is Completer<String?>) answer = await answer.future;
    if (answer == null) {
      return const Err(FetchFailure(FetchFailureKind.network));
    }
    return Ok(
      FetchResult(
        bytes: utf8.encode(answer as String),
        finalUrl: finalUrl ?? uri,
        kind: AddressKind.public,
      ),
    );
  }
}
