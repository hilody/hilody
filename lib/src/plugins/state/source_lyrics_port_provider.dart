import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/run/source_lyrics_port.dart';

/// The `music.lyrics` script of streaming plugins. The app overrides it with the
/// online module's implementation; the default answers "no script".
final sourceLyricsPortProvider = Provider<SourceLyricsPort>(
  (ref) => const NoSourceLyrics(),
);
