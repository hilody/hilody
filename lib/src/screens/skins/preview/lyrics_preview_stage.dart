import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/domain/lyrics_display_prefs.dart';
import '../../../lyrics/state/resolved_lyrics_style_provider.dart';
import '../../../lyrics/ui/style/lyrics_style_look.dart';
import '../../../lyrics/ui/synced_lyrics_playback.dart';
import '../../../lyrics/ui/synced_lyrics_view.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../settings/ui/appearance/seek_bar_preview_clock.dart';
import 'lyrics_preview_sample.dart';
import 'skin_preview_controls.dart' show PreviewFullscreenButton;

/// The sample song running in the lyrics view as the skin [spec] draws it,
/// over the ground of a sample cover, on the pretend [clock]: the player is
/// never touched. A press of a line moves the clock.
class LyricsPreviewStage extends StatefulWidget {
  const LyricsPreviewStage({
    super.key,
    required this.spec,
    required this.translated,
    required this.clock,
    required this.cover,
    required this.artist,
  });

  final LyricsSpec spec;
  final bool translated;
  final SeekPreviewClock clock;

  /// Seeds the colours of the sample cover.
  final String cover;

  final String artist;

  @override
  State<LyricsPreviewStage> createState() => _LyricsPreviewStageState();
}

class _LyricsPreviewStageState extends State<LyricsPreviewStage> {
  final _position = ValueNotifier(Duration.zero);
  final _line = ValueNotifier(0);

  void _follow() {
    final at = widget.clock.position;
    _position.value = at;
    _line.value = lyricsPreviewSample.lines.lastIndexWhere((l) => l.time <= at);
  }

  void _seek(int index) =>
      widget.clock.seekTo(lyricsPreviewSample.lines[index].time);

  @override
  void initState() {
    super.initState();
    widget.clock.addListener(_follow);
    _follow();
  }

  @override
  void didUpdateWidget(LyricsPreviewStage old) {
    super.didUpdateWidget(old);
    if (old.clock == widget.clock) return;
    old.clock.removeListener(_follow);
    widget.clock.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    widget.clock.removeListener(_follow);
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
      playing: widget.clock.playingListenable,
      speaker: widget.artist,
      endCorner: PreviewFullscreenButton.corner,
      translation: widget.translated ? lyricsPreviewTranslation : null,
    );
    final cover = KCoverPlaceholderColors.of(
      widget.cover,
      Theme.of(context).brightness,
    );
    return CoverTintBackground(
      palette: [cover.fill, cover.ink],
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
          align: look.aligned(LyricsAlign.style),
          autoReturn: LyricsAutoReturn.s5,
          dictPrompt: false,
        ),
      ),
    );
  }
}
