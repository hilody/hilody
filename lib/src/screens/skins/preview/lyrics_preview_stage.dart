import 'package:flutter/scheduler.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/domain/lyrics_display_prefs.dart';
import '../../../lyrics/state/resolved_lyrics_style_provider.dart';
import '../../../lyrics/ui/style/lyrics_style_look.dart';
import '../../../lyrics/ui/synced_lyrics_playback.dart';
import '../../../lyrics/ui/synced_lyrics_view.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import 'lyrics_preview_sample.dart';

/// The sample song running in the lyrics view as the skin [spec] draws it, on
/// a clock of its own: the player is never touched. It stands still with
/// animations off and while covered; a press of a line still moves it.
class LyricsPreviewStage extends StatefulWidget {
  const LyricsPreviewStage({
    super.key,
    required this.spec,
    required this.translated,
  });

  final LyricsSpec spec;
  final bool translated;

  @override
  State<LyricsPreviewStage> createState() => _LyricsPreviewStageState();
}

class _LyricsPreviewStageState extends State<LyricsPreviewStage>
    with SingleTickerProviderStateMixin {
  final _position = ValueNotifier(Duration.zero);
  final _line = ValueNotifier(0);
  late final Ticker _ticker = createTicker(_tick);

  /// Where the song was when the ticker last started.
  Duration _from = Duration.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still && _ticker.isActive) {
      _ticker.stop();
    } else if (!still && !_ticker.isActive) {
      _from = _position.value;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) => _show(
    (_from + elapsed).inMicroseconds % lyricsPreviewLength.inMicroseconds,
  );

  void _show(int microseconds) {
    final at = Duration(microseconds: microseconds);
    _position.value = at;
    _line.value = lyricsPreviewSample.lines.lastIndexWhere((l) => l.time <= at);
  }

  void _seek(int index) {
    final running = _ticker.isActive;
    if (running) _ticker.stop();
    _from = lyricsPreviewSample.lines[index].time;
    _show(_from.inMicroseconds);
    if (running) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _position.dispose();
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = lyricsSkinBaseStyle(widget.spec.kind);
    final look = lyricsStyleLook(style, const [], skin: widget.spec);
    final sample = LyricsSample(
      line: _line,
      position: _position,
      seek: _seek,
      length: lyricsPreviewLength,
      translation: widget.translated ? lyricsPreviewTranslation : null,
    );
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: KLyricsMetricsBuilder(
        surface: KLyricsSurface.screen,
        builder: (context, metrics) => SyncedLyricsView(
          key: ValueKey((widget.spec, widget.translated)),
          lyrics: lyricsPreviewSample,
          style: style,
          skin: widget.spec,
          sample: sample,
          lineSize: metrics.lineSize,
          sidePadding: look.sidePadding(metrics),
          viewportHeight: metrics.viewportHeight,
          bubbleMax: metrics.chatBubbleMax,
          column: metrics.codeColumn,
          dim: LyricsDim.light,
          align: LyricsAlign.style,
          autoReturn: LyricsAutoReturn.s5,
          dictPrompt: false,
        ),
      ),
    );
  }
}
