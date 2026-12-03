/// One streaming plugin the all-sources test plays.
class SourceSpec {
  const SourceSpec(this.name, this.queries, {this.liveStream = false});

  /// The plugin's display name (also the name of its installed row).
  final String name;

  /// Tried in order until one gives at least two playable results (the
  /// second is the "next" of the hand-over). Chosen per source: popular
  /// English songs where the source has them, a local query where it does
  /// not (NhacCuaTui, ZingMP3 are Vietnamese catalogues; Kuwo is Chinese).
  final List<String> queries;

  /// Endless live radio: only open / sound is checked; seek and next are n/a.
  final bool liveStream;
}

/// Streaming plugins of the served repository the test runs, by slug.
const sourceSpecs = <String, SourceSpec>{
  'archive-source': SourceSpec('Internet Archive', [
    'Mozart piano',
    'jazz',
    'Beethoven',
  ]),
  'audius': SourceSpec('Audius', ['Shape of You', 'Blinding Lights']),
  'bandcamp-source': SourceSpec('Bandcamp', ['lofi', 'synthwave']),
  'bilibili': SourceSpec('Bilibili', ['Shape of You', 'Blinding Lights']),
  'jamendo': SourceSpec('Jamendo Music', ['chill', 'Shape of You']),
  'kuwo-source': SourceSpec('Kuwo Music', ['Shape of You', '周杰伦']),
  'nhaccuatui-source': SourceSpec('NhacCuaTui', ['Sơn Tùng', 'Shape of You']),
  'radio-browser': SourceSpec('Radio Browser', [
    'jazz',
    'bbc',
  ], liveStream: true),
  'youtube': SourceSpec('YouTube', ['Shape of You', 'Blinding Lights']),
  'zingmp3-source': SourceSpec('ZingMP3', ['Sơn Tùng', 'Shape of You']),
};

/// Streaming plugins that are not run, with the reason printed for them.
const notRunReasons = <String, String>{
  'soundcloud': 'covered by online_hls_test (live group)',
  'niconico-source': 'HLS, known plugin cookie issue',
  'subsonic': 'needs a user server',
};

/// What one source (or the local file check) did.
class SourceResult {
  SourceResult(this.slug);

  final String slug;
  String install = '-';
  int? openMs;
  String seek = 'n/a';
  String handover = 'n/a';
  String extra = '';
  int proxyWarn = 0;
  String? notRun;
  final failures = <String>[];

  bool get failed => failures.isNotEmpty;

  String get result {
    if (notRun != null) return 'NOT RUN($notRun)';
    return failures.isEmpty ? 'PASS' : 'FAIL(${failures.join('; ')})';
  }

  /// The one report line (never holds a URL or a token).
  String get line =>
      '$slug: install=$install open=${openMs ?? 'n/a'} seek=$seek '
      'handover=$handover proxyWarn=$proxyWarn$extra result=$result';
}
