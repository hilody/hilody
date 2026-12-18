//! What a decode of a cover may take, checked from the headers alone, before
//! any pixel buffer exists. The pixel cap (`MAX_COVER_PIXELS`) is checked
//! earlier, in `sources::validate_header`.

use std::io::Cursor;

use image::{ImageFormat, Limits};

use super::jpeg_header::{self, JpegHeader};
use super::thumbnail::FULL_SIDE;

/// Upper bound on the buffers one decode may allocate, in the format the
/// decoder produces: the pixel buffer and, for a progressive JPEG, its
/// coefficients (see [`progressive_coefficient_bytes`]). What comes after
/// stays within about one more such buffer: the alpha blend and the resize
/// work in place on the decoded pixels, and the results are at most 1024 px.
/// Decodes of images over 8 MP also run one at a time (see `gate`).
pub const MAX_DECODE_BYTES: u64 = 64 * 1024 * 1024;

/// JPEGs with a longer side are decoded at 1/2, 1/4 or 1/8 of their size,
/// still at least [`FULL_SIDE`]: most of the decode work is skipped.
const SCALED_DECODE_ABOVE: u32 = FULL_SIDE;

/// The limits of a full decode.
pub(crate) fn decode_limits() -> Limits {
    let mut limits = Limits::default();
    limits.max_alloc = Some(MAX_DECODE_BYTES);
    limits
}

/// A scaled JPEG decode that is allowed: the decoder, set to the smallest DCT
/// scale (1/2, 1/4, 1/8) that keeps the longest side at least [`FULL_SIDE`],
/// and the size it will produce.
pub(crate) struct ScaledPlan<'a> {
    pub decoder: jpeg_decoder::Decoder<Cursor<&'a [u8]>>,
    pub width: u16,
    pub height: u16,
    /// Bytes of the decoded pixels.
    pub output: u64,
}

/// The scaled decode of `bytes`, when it applies: a JPEG whose longest side
/// is over [`SCALED_DECODE_ABOVE`], gray or YCbCr (or RGB; CMYK and YCCK take
/// the full path), whose decode needs no more than [`MAX_DECODE_BYTES`] (see
/// [`progressive_coefficient_bytes`]). Only headers are read.
///
/// With `crop_side` (side of the crop in stored pixels) the scale is chosen
/// so the crop stays at least [`FULL_SIDE`] pixels across (all of it when it
/// is smaller), not the whole picture. When that scale would break the memory
/// cap, `degrade` (for a crop only) steps to coarser scales until it fits, so
/// the crop may come out smaller than that; otherwise the plan is refused.
pub(crate) fn scaled_plan(
    bytes: &[u8],
    format: ImageFormat,
    crop_side: Option<u32>,
    degrade: bool,
) -> Option<ScaledPlan<'_>> {
    if format != ImageFormat::Jpeg {
        return None;
    }
    let header = jpeg_header::parse(bytes)?;
    let side = u32::from(header.width.max(header.height));
    if side <= SCALED_DECODE_ABOVE || header.sampling.len() == 4 {
        return None;
    }
    let coeff_bytes = progressive_coefficient_bytes(&header);
    // Progressive coefficients stay at full size regardless of output scale,
    // so no coarser scale can bring the decode within the cap.
    if coeff_bytes >= MAX_DECODE_BYTES {
        return None;
    }
    let mut decoder = jpeg_decoder::Decoder::new(Cursor::new(bytes));
    let (want_width, want_height) = match crop_side.filter(|&side| side > 0) {
        // The decoder scales by the smallest factor that reaches the request
        // on either axis: ask for the width the whole frame needs for the
        // crop to be `target` wide, and make the height unreachable.
        Some(side) => {
            let target = side.min(FULL_SIDE);
            let width = (u64::from(header.width) * u64::from(target)).div_ceil(u64::from(side));
            (u16::try_from(width).unwrap_or(u16::MAX), u16::MAX)
        }
        None => {
            let side = u16::try_from(FULL_SIDE).ok()?;
            (side, side)
        }
    };
    let min_width = header.width.div_ceil(8);
    let mut prev_width = None;
    let mut request = want_width;
    let (width, height, output) = loop {
        let (width, height) = decoder.scale(request, want_height).ok()?;
        if prev_width.is_some_and(|prev| width >= prev) {
            return None;
        }
        let output = u64::from(width) * u64::from(height) * header.sampling.len() as u64;
        // The output is held about twice: component planes, then the
        // interleaved pixels.
        if coeff_bytes + 2 * output <= MAX_DECODE_BYTES {
            break (width, height, output);
        }
        // When asked, give up resolution rather than the cover: try the next
        // coarser scale, down to 1/8.
        if !degrade || crop_side.is_none() || width <= min_width {
            return None;
        }
        prev_width = Some(width);
        request = width.div_ceil(2);
    };
    Some(ScaledPlan {
        decoder,
        width,
        height,
        output,
    })
}

/// Whether the full decode of `bytes` keeps to [`MAX_DECODE_BYTES`].
/// `image`'s limit only bounds the output buffer, but a progressive JPEG also
/// keeps every coefficient of the image until its last scan, so one that would
/// need more is refused: no cover, rather than a decode far over the limit.
/// Other images are left to `image`'s own limits.
pub(crate) fn full_decode_fits(bytes: &[u8], format: ImageFormat) -> bool {
    if format != ImageFormat::Jpeg {
        return true;
    }
    let Some(header) = jpeg_header::parse(bytes) else {
        return true;
    };
    if !header.progressive {
        return true;
    }
    let output = u64::from(header.width) * u64::from(header.height) * header.sampling.len() as u64;
    progressive_coefficient_bytes(&header) + output <= MAX_DECODE_BYTES
}

/// What a decode holds besides its output, at most: a progressive JPEG keeps
/// every DCT coefficient of the full-size image (64 two-byte values per 8x8
/// block, blocks padded to whole MCUs) until its last scan, at any output
/// scale; a baseline one decodes row by row. The output comes on top,
/// counted by the caller.
fn progressive_coefficient_bytes(header: &JpegHeader) -> u64 {
    if !header.progressive {
        return 0;
    }
    block_count(header) * 64 * 2
}

/// DCT blocks of the frame over all components, padded to whole MCUs.
fn block_count(header: &JpegHeader) -> u64 {
    let h_max = header
        .sampling
        .iter()
        .map(|s| u64::from(s.0))
        .max()
        .unwrap_or(1);
    let v_max = header
        .sampling
        .iter()
        .map(|s| u64::from(s.1))
        .max()
        .unwrap_or(1);
    let mcus_x = u64::from(header.width).div_ceil(8 * h_max);
    let mcus_y = u64::from(header.height).div_ceil(8 * v_max);
    header
        .sampling
        .iter()
        .map(|&(h, v)| mcus_x * u64::from(h) * mcus_y * u64::from(v))
        .sum()
}

/// Whether `bytes` hold at least the one bit per block that any coded JPEG
/// frame needs (a Huffman code is at least one bit and every block codes at
/// least one symbol). A file that declares a large frame and carries a few
/// hundred bytes is a header-only fixture or a hostile file: refused before
/// the decoder fills the frame with gray. `true` for anything that is not a
/// parseable JPEG; the decoders judge those.
pub(crate) fn jpeg_data_fills_frame(bytes: &[u8]) -> bool {
    match jpeg_header::parse(bytes) {
        Some(header) => (bytes.len() as u64) * 8 >= block_count(&header),
        None => true,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn header() -> JpegHeader {
        JpegHeader {
            width: 400,
            height: 300,
            progressive: false,
            sampling: vec![(2, 2), (1, 1), (1, 1)],
            adobe_transform: None,
            orientation: 1,
        }
    }

    /// A uniform `side` x `side` JPEG.
    fn jpeg(side: u16, color: jpeg_encoder::ColorType, progressive: bool) -> Vec<u8> {
        let channels = if color == jpeg_encoder::ColorType::Cmyk {
            4
        } else {
            3
        };
        let pixels = vec![120u8; usize::from(side) * usize::from(side) * channels];
        let mut out = Vec::new();
        let mut encoder = jpeg_encoder::Encoder::new(&mut out, 50);
        encoder.set_progressive(progressive);
        encoder.set_sampling_factor(jpeg_encoder::SamplingFactor::F_1_1);
        encoder.encode(&pixels, side, side, color).unwrap();
        out
    }

    #[test]
    fn progressive_decode_memory_counts_padded_blocks() {
        let progressive = |width, height, sampling: Vec<(u8, u8)>| JpegHeader {
            width,
            height,
            progressive: true,
            sampling,
            ..header()
        };
        assert_eq!(progressive_coefficient_bytes(&header()), 0, "baseline");
        // 2000x1000 4:2:0: 125x63 MCUs; 4 luma + 2 chroma blocks per MCU.
        let blocks = 125 * 63 * 6;
        let yuv420 = progressive(2000, 1000, vec![(2, 2), (1, 1), (1, 1)]);
        assert_eq!(progressive_coefficient_bytes(&yuv420), blocks * 128);
        // 4096^2 4:4:4: 3 x 512^2 blocks = 96 MiB, over the cap.
        let full = progressive(4096, 4096, vec![(1, 1); 3]);
        assert_eq!(progressive_coefficient_bytes(&full), 3 * 512 * 512 * 128);
        assert!(progressive_coefficient_bytes(&full) > MAX_DECODE_BYTES);
    }

    #[test]
    fn a_frame_larger_than_its_data_is_refused() {
        use jpeg_encoder::ColorType::Rgb;
        assert!(jpeg_data_fills_frame(&jpeg(2048, Rgb, false)));
        assert!(jpeg_data_fills_frame(&jpeg(16, Rgb, true)));
        assert!(jpeg_data_fills_frame(b"not a jpeg"));
        // Patch the frame header of a tiny file to declare 5000 x 5000.
        let mut bytes = jpeg(16, Rgb, false);
        let at = bytes.windows(2).position(|w| w == [0xFF, 0xC0]).unwrap();
        bytes[at + 5..at + 7].copy_from_slice(&5000u16.to_be_bytes());
        bytes[at + 7..at + 9].copy_from_slice(&5000u16.to_be_bytes());
        assert!(!jpeg_data_fills_frame(&bytes));
    }

    #[test]
    fn scaled_decode_applies_to_large_baseline_jpeg_only() {
        use jpeg_encoder::ColorType::{Cmyk, Rgb};
        assert!(scaled_plan(&jpeg(2048, Rgb, false), ImageFormat::Jpeg, None, false).is_some());
        assert!(scaled_plan(&jpeg(1024, Rgb, false), ImageFormat::Jpeg, None, false).is_none());
        assert!(scaled_plan(&jpeg(2048, Cmyk, false), ImageFormat::Jpeg, None, false).is_none());
        assert!(scaled_plan(&jpeg(2048, Rgb, false), ImageFormat::Png, None, false).is_none());
        let bytes = jpeg(4096, Rgb, false);
        let plan = scaled_plan(&bytes, ImageFormat::Jpeg, None, false).expect("plan");
        assert_eq!((plan.width, plan.height), (1024, 1024));
        assert_eq!(plan.output, 1024 * 1024 * 3);
    }

    #[test]
    fn a_crop_sets_the_scale_not_the_whole_picture() {
        use jpeg_encoder::ColorType::Rgb;
        let bytes = jpeg(3000, Rgb, false);
        let size = |crop| {
            let plan = scaled_plan(&bytes, ImageFormat::Jpeg, crop, false).expect("plan");
            (plan.width, plan.height)
        };
        // The whole frame needs only 1/2 to reach 1024 across.
        assert_eq!(size(Some(3000)), (1500, 1500));
        assert_eq!(size(Some(2200)), (1500, 1500));
        // 1500 stored pixels need the frame at its own size to reach 1024.
        assert_eq!(size(Some(1500)), (3000, 3000));
        // A small crop is still decoded at its own size.
        assert_eq!(size(Some(300)), (3000, 3000));
        assert_eq!(size(None), (1500, 1500));
    }

    #[test]
    fn a_crop_steps_to_a_coarser_scale_when_its_own_breaks_the_cap() {
        // 12000 x 4000 with a 4000 px crop needs 1/2 (6000 x 2000, twice 36
        // MB over the cap), so it settles for 1/4.
        let mut bytes = jpeg(16, jpeg_encoder::ColorType::Rgb, false);
        let at = bytes.windows(2).position(|w| w == [0xFF, 0xC0]).unwrap();
        bytes[at + 5..at + 7].copy_from_slice(&4000u16.to_be_bytes());
        bytes[at + 7..at + 9].copy_from_slice(&12000u16.to_be_bytes());
        assert!(scaled_plan(&bytes, ImageFormat::Jpeg, Some(4000), false).is_none());
        let plan = scaled_plan(&bytes, ImageFormat::Jpeg, Some(4000), true).expect("coarser plan");
        assert_eq!((plan.width, plan.height), (3000, 1000));
        // The same picture without a crop was never planned at 1/2.
        assert!(scaled_plan(&bytes, ImageFormat::Jpeg, None, false).is_some());
    }

    #[test]
    fn progressive_jpeg_over_the_memory_cap_is_refused() {
        use jpeg_encoder::ColorType::Rgb;
        assert!(full_decode_fits(&jpeg(1000, Rgb, true), ImageFormat::Jpeg));
        assert!(!full_decode_fits(&jpeg(4096, Rgb, true), ImageFormat::Jpeg));
        assert!(full_decode_fits(&jpeg(4096, Rgb, false), ImageFormat::Jpeg));
        assert!(full_decode_fits(b"not a jpeg", ImageFormat::Jpeg));
    }

    /// Synthetic 4:2:0 JPEG header (SOI, SOF0 or SOF2, SOS, EOI) for `width` x `height`.
    fn synthetic_yuv420_jpeg(width: u16, height: u16, progressive: bool) -> Vec<u8> {
        let sof = if progressive { 0xC2 } else { 0xC0 };
        let mut bytes = vec![0xFF, 0xD8];
        bytes.extend_from_slice(&[0xFF, sof, 0x00, 0x11, 8]);
        bytes.extend_from_slice(&height.to_be_bytes());
        bytes.extend_from_slice(&width.to_be_bytes());
        bytes.extend_from_slice(&[3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1]);
        bytes.extend_from_slice(&[0xFF, 0xDA, 0x00, 0x02, 0xFF, 0xD9]);
        bytes
    }

    /// Runs [`scaled_plan`] on a worker thread with a short timeout so a
    /// non-terminating scale loop fails the test instead of hanging CI.
    fn plan_size_within(
        bytes: Vec<u8>,
        crop_side: Option<u32>,
        degrade: bool,
    ) -> Option<(u16, u16)> {
        use std::sync::mpsc;
        use std::thread;
        use std::time::Duration;

        let (tx, rx) = mpsc::channel();
        let worker = thread::spawn(move || {
            let plan = scaled_plan(&bytes, ImageFormat::Jpeg, crop_side, degrade);
            let _ = tx.send(plan.map(|p| (p.width, p.height)));
        });
        let timeout = Duration::from_secs(2);
        let size = rx.recv_timeout(timeout).expect("scaled_plan timed out");
        worker.join().expect("scaled_plan thread panicked");
        size
    }

    #[test]
    fn over_budget_progressive_non_multiple_of_8_degrade_stops() {
        // 4501 x 6000 4:2:0: width not divisible by 8 and progressive
        // coefficients (~77 MiB) already exceed MAX_DECODE_BYTES.
        let over_cap = synthetic_yuv420_jpeg(4501, 6000, true);
        let over_header = jpeg_header::parse(&over_cap).unwrap();
        assert!(progressive_coefficient_bytes(&over_header) > MAX_DECODE_BYTES);
        assert_eq!(plan_size_within(over_cap, Some(4000), true), None);

        // 4001 x 5500 4:2:0: width not divisible by 8; coefficients (~63.2 MiB)
        // fit under MAX_DECODE_BYTES on their own, so the loop runs down to 1/8
        // (501 x 688, where 501 * 8 > 4001) and still exceeds the cap.
        let near_cap = synthetic_yuv420_jpeg(4001, 5500, true);
        let near_header = jpeg_header::parse(&near_cap).unwrap();
        let coeff = progressive_coefficient_bytes(&near_header);
        assert!(coeff < MAX_DECODE_BYTES);
        let min_output = u64::from(4001u16.div_ceil(8)) * u64::from(5500u16.div_ceil(8)) * 3;
        assert!(coeff + 2 * min_output > MAX_DECODE_BYTES);
        assert_eq!(plan_size_within(near_cap, Some(4000), true), None);
    }

    #[test]
    fn large_baseline_non_multiple_of_8_still_scales() {
        // 4501 x 6000 (~27 MP, over 8 MP) baseline JPEG with odd width.
        let bytes = synthetic_yuv420_jpeg(4501, 6000, false);
        let plan = scaled_plan(&bytes, ImageFormat::Jpeg, None, false).expect("plan");
        assert_eq!((plan.width, plan.height), (1126, 1500));

        // A 1024 px crop first asks for 1/1 (twice 81 MB, over the cap), then
        // degrades cleanly to 1/2 (2251 x 3000, twice 20.3 MB, within the cap).
        assert!(scaled_plan(&bytes, ImageFormat::Jpeg, Some(1024), false).is_none());
        let plan = scaled_plan(&bytes, ImageFormat::Jpeg, Some(1024), true).expect("degraded");
        assert_eq!((plan.width, plan.height), (2251, 3000));
    }
}
