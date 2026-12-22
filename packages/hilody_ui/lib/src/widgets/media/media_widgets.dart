/// Playback widgets (seek bar, waveform, play button, shared-element strip).
/// Owned by the playback lane: add files in this folder and export them here.
library;

export 'blurred_cover_scrim.dart';
export 'cover_tint_background.dart';
export 'k_blurred_cover_background.dart';
export 'page_ground.dart' show KPageGround;
export 'readable_gradient_stops.dart'
    show maxGradientStops, readableGradientStops;
export 'k_action_tile.dart';
export 'k_action_tile_row.dart';
export 'k_bottom_deck.dart';
export 'k_count_stepper.dart';
export 'k_lyrics_metrics.dart';
export 'k_menu_edge_inset.dart';
export 'k_menu_width.dart';
export 'k_overflow_tooltip.dart';
export 'k_progress_line.dart';
export 'k_dot_icon.dart';
export 'k_queue_strip.dart';
export 'k_repeat_icon.dart';
export 'k_shared_flight.dart';
export 'k_scaled_band.dart';
export 'k_play_button.dart' show KPlayButton;
export 'k_play_mark.dart';
export 'k_seek_bar.dart';
export 'k_seek_bleed.dart';
export 'k_seek_frozen_time.dart';
export 'k_flat_styled_seek_bar.dart';
export 'k_squiggle_seek_bar.dart';
export 'k_strands_seek_bar.dart';
export 'k_seek_gesture_area.dart';
export 'k_seek_skin.dart';
export 'k_seek_skin_layer.dart';
export 'lottie_skin_thumb.dart';
export 'k_seek_time_bubble.dart';
export 'k_source_avatar.dart';
export 'k_waveform_seek_bar.dart';
export 'seek_colors.dart';
export 'seek_look.dart';
export 'waveform_bars.dart';
// The band painter needs the unexported WaveStyle, so it is internal.
export 'waveform_painter.dart' hide WaveformBandPainter;
export 'waveform_phase.dart' show KWaveformStatus;
export 'k_time_row.dart';
export 'k_status_line.dart';
export 'k_ground_accent.dart';
export 'k_toggle_icon_button.dart';
export 'k_transport_row.dart';
export 'now_playing_cover_box.dart';
export 'now_playing_scroll_page.dart';
export 'now_playing_split_geometry.dart';
export 'k_now_playing_strip.dart';
export 'k_strip_layout.dart' show KStripPlan;
export 'now_playing_cover_only_layout.dart';
export 'now_playing_split_layout.dart';
export 'k_cover_number_badge.dart';
export 'k_playing_overlay.dart';
