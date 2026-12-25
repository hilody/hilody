import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../foundation/result.dart';
import '../../plugins/data/net/fetcher.dart';
import '../../plugins/domain/net/net_policy.dart';
import '../domain/headphones.dart';

const _host = 'raw.githubusercontent.com';
const _results = ['jaakkopasanen', 'AutoEq', 'master', 'results'];

/// Caps of the two files (the list is about 850 KB).
const int _indexBytes = 4 * 1024 * 1024;
const int _eqBytes = 8 * 1024;

/// The headphone list and corrections of AutoEq, over https from [_host] only.
/// Sends no user data; a failure or a file that is not what it should be
/// throws.
class AutoEqSource {
  AutoEqSource(this._fetcher);

  final HttpFetcher _fetcher;

  Future<List<Headphone>> headphones() async {
    // About 8,850 names to fold: off the UI thread.
    final list = await compute(
      parseHeadphoneIndex,
      await _text(['INDEX.md'], _indexBytes),
    );
    if (list.isEmpty) throw const FormatException('No headphones in the list');
    return list;
  }

  /// The band levels for [headphone].
  Future<List<double>> levels(Headphone headphone) async => parseFixedBandEq(
    await _text([
      ...headphone.path,
      '${headphone.path.last} FixedBandEQ.txt',
    ], _eqBytes),
  );

  Future<String> _text(List<String> path, int maxBytes) async {
    // Segments are encoded here; the list's own paths hold no `..` or `/`.
    final uri = Uri(
      scheme: 'https',
      host: _host,
      pathSegments: [..._results, ...path],
    );
    // The catalog rules: public https addresses only, capped, timed out.
    final result = await _fetcher.get(
      uri,
      NetPolicy.package,
      maxBytes: maxBytes,
    );
    switch (result) {
      case Ok(:final value):
        if (value.finalUrl.scheme != 'https' || value.finalUrl.host != _host) {
          throw const FormatException('Redirected to another host');
        }
        return utf8.decode(value.bytes);
      case Err(:final error):
        throw error;
    }
  }
}

/// Lists AutoEq's license on the licenses page; the data is not a package.
void registerAutoEqLicense() {
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['AutoEq'], _license);
  });
}

const _license = '''
MIT License

Copyright (c) 2018-2022 Jaakko Pasanen

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
''';
