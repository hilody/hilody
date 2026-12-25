// Every range of the `seekbar` block, in one place. Strict mode (install)
// refuses a value outside its range; lenient mode (load) clamps it.

const seekbarBaselineRange = (min: 0.2, max: 0.9);
const seekbarDefaultBaseline = 0.5;
const seekbarGlowRange = (min: 0.0, max: 16.0);

/// Height of the seek bar band in dp. Mirrors `seekBandHeight` of hilody_ui
/// (this domain code cannot import it; a test keeps them equal). `baseline`
/// is a share of it: `translateY = (baseline - 0.5) * seekbarBandHeight`.
const double seekbarBandHeight = 72;

/// Width of one tile of a scene track, in dp.
const seekbarSceneTileWidthRange = (min: 24.0, max: 144.0);

/// Draw box of a thumb, in dp: at most 32 x 32.
const seekbarThumbSizeRange = (min: 4.0, max: 32.0);

/// Draw box of a particle, in dp: at most 64 wide and the band high.
const seekbarEmitterSizeWidthRange = (min: 4.0, max: 64.0);
const seekbarEmitterSizeHeightRange = (min: 4.0, max: seekbarBandHeight);
const seekbarAnchorRange = (min: 0.0, max: 1.0);
const seekbarDefaultAnchor = [0.5, 0.5];

/// Motion of a thumb: amplitude (dp, or degrees for `sway`) and seconds of one
/// cycle.
const seekbarBobRange = (min: 0.0, max: 6.0);
const seekbarSwayRange = (min: 0.0, max: 15.0);
const seekbarBounceRange = (min: 0.0, max: 6.0);
const seekbarBobSecondsRange = (min: 1.0, max: 8.0);
const seekbarBounceSecondsRange = (min: 0.3, max: 1.0);

/// Share of its size a thumb may lose in a quiet part.
const seekbarPulseRange = (min: 0.0, max: 0.4);

/// Share of its size a growing thumb has at the start and at the end.
const seekbarGrowRange = (min: 0.2, max: 1.0);
const seekbarNoGrow = [1.0, 1.0];

const seekbarFramesRange = (min: 1, max: 64);
const seekbarFpsRange = (min: 1, max: 30);
const seekbarDefaultFps = 12;

/// Particles per second; strict needs 0 < rate, lenient raises to the floor.
const emitterRateRange = (min: 0.1, max: 20.0);

/// Lifetime in seconds; strict needs 0 < min <= max, lenient raises to the
/// floor.
const emitterLifeRange = (min: 0.05, max: 3.0);

/// Particle speed per axis, px per second.
const emitterVelocityRange = (min: -200.0, max: 200.0);

/// Particle spin, degrees per second.
const emitterSpinRange = (min: -720.0, max: 720.0);

/// `metadata.license`, in code points.
const seekbarLicenseMaxLength = 64;

/// Image file name inside the package: `assets/<name>.png|webp`.
final seekbarImageAsset = RegExp(r'^assets/[A-Za-z0-9_.-]{1,64}\.(png|webp)$');

/// Lottie file name inside the package.
final seekbarLottieAsset = RegExp(r'^assets/[A-Za-z0-9_.-]{1,64}\.json$');

final seekbarHexColor = RegExp(r'^#[0-9A-Fa-f]{6}$');
