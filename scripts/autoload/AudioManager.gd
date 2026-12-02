# AudioManager.gd — Procedural audio for CHALK GAON: Ghost Lines
#
# Generates finite PCM sound effects at runtime — zero asset files.
# One lazily allocated AudioStreamPlayer child; no permanent generator playback.
#
# Sounds:
#   - argument_start:   Rising tension tone (200→600 Hz sweep, 0.5s)
#   - argument_result:  Ascending chime (success) or descending buzz (fail)
#   - timer_warning:    Tick-tock pulse
#   - accusation_blurt: Sharp noise burst (0.15s)
#   - cow_moo:          Ambient moo (0.8s — the longest sound)
#
# Memory budget (Prompt 16): every sound is a simple tone ≤ 1200 Hz (the
# timer tick), so 22.05 kHz sampling (11 kHz Nyquist) has 9x headroom over the
# highest generated frequency — transparent, but half the CPU and transient
# memory of 44.1 kHz. Frames are computed mono and mirrored to both channels.
# Packaged audio: 0 bytes (all procedural) vs the GDD §11 ≤ 4 MB budget.
# Peak transient (cow_moo): 0.8 s × 22050 × 8 B ≈ 141 KB.
# Steady state: one finite mono PCM clip, at most ~35 KB for the existing cues.

extends Node

# ── Audio Params ──────────────────────────────────────────────────────────────

## Preserve the original waveform generators but allocate only a finite
## PCM clip on demand. A permanently playing AudioStreamGenerator is not
## needed by the 3D game and can retain playback at shutdown.
const SAMPLE_RATE := 22050
var _player: AudioStreamPlayer = null

func _exit_tree() -> void:
    if is_instance_valid(_player):
        _player.stop()
        _player.stream = null
    _player = null

func _ready() -> void:
    if DisplayServer.get_name() == "headless":
        print("AudioManager: headless — procedural audio disabled")

func _setup_audio() -> void:
    _player = AudioStreamPlayer.new()
    _player.name = "AudioManagerPlayer"
    _player.volume_db = -6.0
    add_child(_player)

# ── Public Sound Methods ──────────────────────────────────────────────────────

## Rising tension tone: 200Hz → 600Hz sweep over 0.5 seconds.
func play_argument_start() -> void:
    var duration := 0.5
    var samples := int(SAMPLE_RATE * duration)
    var frames := _generate_rising_tone(samples, 200.0, 600.0, duration)
    _push_frames(frames)

## Argument result: ascending chime (success) or descending buzz (fail).
func play_argument_result(success: bool) -> void:
    if success:
        # Three quick ascending notes: C5→E5→G5 (523→659→784 Hz)
        var frames := _generate_chime_ascending()
        _push_frames(frames)
    else:
        # Descending buzz: 150Hz → 60Hz over 0.3s
        var duration := 0.3
        var samples := int(SAMPLE_RATE * duration)
        var frames := _generate_rising_tone(samples, 150.0, 60.0, duration)
        # Add distortion via amplitude modulation
        for i in range(frames.size()):
            var t := float(i) / float(SAMPLE_RATE)
            frames[i] *= 0.3 + 0.7 * sin(t * 80.0 * TAU)  # Rough buzz
        _push_frames(frames)

## Tick-tock pulse: two quick alternating ticks.
func play_timer_warning() -> void:
    var frames: Array[Vector2] = []
    var tick_duration := 0.03  # 30ms per tick
    var tick_samples := int(SAMPLE_RATE * tick_duration)
    var gap_samples := int(SAMPLE_RATE * 0.12)  # gap between ticks

    for _tick_idx in range(2):
        # Tick: short high-pitched burst at 1200Hz
        for i in range(tick_samples):
            var t := float(i) / float(SAMPLE_RATE)
            var amp := exp(-t * 40.0)  # Quick decay
            var val := amp * sin(t * 1200.0 * TAU)
            frames.append(Vector2(val, val))
        # Gap: silence
        for _i in range(gap_samples):
            frames.append(Vector2.ZERO)

    _push_frames(frames)

## End-of-phase warning: three quick high ticks (distinct from the two-tick
## timer warning) - plays once when a phase enters its last 5s. This is the
## SHARED cue for DRAWING and BOTH SEARCH phases (see play_search_warning).
func play_draw_warning() -> void:
    var frames: Array[Vector2] = []
    var tick_duration := 0.04
    var tick_samples := int(SAMPLE_RATE * tick_duration)
    var gap_samples := int(SAMPLE_RATE * 0.09)

    for _tick_idx in range(3):
        # Tick: short high-pitched burst at 1300Hz, faster decay than the
        # timer warning so the two cue families are distinguishable.
        for i in range(tick_samples):
            var t := float(i) / float(SAMPLE_RATE)
            var amp := exp(-t * 30.0)
            var val := amp * sin(t * 1300.0 * TAU)
            frames.append(Vector2(val, val))
        # Gap: silence
        for _i in range(gap_samples):
            frames.append(Vector2.ZERO)

    _push_frames(frames)

## Search-phase last-5s warning: REUSES the draw-warning cue so all
## end-of-phase warnings (draw + search #1 + search #2) share ONE audible
## tone family - the player hears the same sound before every phase ends.
func play_search_warning() -> void:
    play_draw_warning()

## Coin flip: three quick metallic pings (the coin turning over in the air).
func play_coin_flip() -> void:
    var frames: Array[Vector2] = []
    var ping_duration := 0.05
    var ping_samples := int(SAMPLE_RATE * ping_duration)
    var gap_samples := int(SAMPLE_RATE * 0.1)
    var freq := 1500.0

    for ping_idx in range(3):
        # Ping: bright harmonic-ish metallic tone with fast decay.
        for i in range(ping_samples):
            var t := float(i) / float(SAMPLE_RATE)
            var amp := exp(-t * 45.0) * 0.5
            var val := amp * (sin(t * freq * TAU) + 0.5 * sin(t * freq * 2.0 * TAU))
            frames.append(Vector2(val, val))
        # Gap: silence between pings.
        for _i in range(gap_samples):
            frames.append(Vector2.ZERO)

    _push_frames(frames)

## Coin landing: one short metallic clink.
func play_coin_clink() -> void:
    var duration := 0.12
    var samples := int(SAMPLE_RATE * duration)
    var frames: Array[Vector2] = []

    for i in range(samples):
        var t := float(i) / float(SAMPLE_RATE)
        var amp := exp(-t * 30.0) * 0.55
        var val := amp * (sin(t * 1150.0 * TAU) + 0.6 * sin(t * 1730.0 * TAU) + 0.3 * sin(t * 2300.0 * TAU))
        frames.append(Vector2(val, val))

    _push_frames(frames)

## Sharp noise burst — 0.15 second chaotic tone.
func play_accusation_blurt() -> void:
    var duration := 0.15
    var samples := int(SAMPLE_RATE * duration)
    var frames: Array[Vector2] = []

    for i in range(samples):
        var t := float(i) / float(SAMPLE_RATE)
        # Noise-like: mix of frequencies with fast decay
        var amp := exp(-t * 25.0) * 0.6
        var val := amp * (sin(t * 800.0 * TAU) + sin(t * 950.0 * TAU) * 0.7 + sin(t * 1100.0 * TAU) * 0.5) / 2.2
        frames.append(Vector2(val, val))

    _push_frames(frames)

## Cow moo: 200Hz base with vibrato ±15Hz at 5Hz, 0.8s total.
## Attack 0.1s, sustain 0.4s, release 0.3s.
func play_cow_moo() -> void:
    var duration := 0.8
    var samples := int(SAMPLE_RATE * duration)
    var frames: Array[Vector2] = []
    var phase: float = 0.0

    for i in range(samples):
        var t := float(i) / float(SAMPLE_RATE)

        # Vibrato: ±15Hz modulation at 5Hz
        var vibrato := sin(t * 5.0 * TAU) * 15.0
        var freq := 200.0 + vibrato

        # Envelope: attack 0.1 / sustain 0.4 / release 0.3
        var env: float = 1.0
        var attack_end := 0.1
        var sustain_end := attack_end + 0.4  # 0.5

        if t < attack_end:
            env = t / attack_end
        elif t < sustain_end:
            env = 1.0
        else:
            var release_time := duration - sustain_end  # 0.3
            env = maxf(0.0, (duration - t) / release_time)

        phase += freq / float(SAMPLE_RATE)
        phase = fmod(phase, 1.0)

        var val := env * 0.4 * sin(phase * TAU)
        frames.append(Vector2(val, val))

    _push_frames(frames)

## Soft chalk-wipe scratch for a struck-out line (fast decaying mid-tone
## burst, ~0.18s) - the R6 "struck out" sound cue.
func play_line_strike() -> void:
    var duration := 0.18
    var samples := int(SAMPLE_RATE * duration)
    var frames: Array[Vector2] = []

    for i in range(samples):
        var t := float(i) / float(SAMPLE_RATE)
        # Soft band-ish scratch: three detuned mid tones with a fast decay,
        # low volume so it reads as a wipe, not a hit.
        var amp := exp(-t * 65.0) * 0.32
        var val := amp * (sin(t * 1400.0 * TAU) + 0.8 * sin(t * 1750.0 * TAU) + 0.5 * sin(t * 950.0 * TAU)) / 2.3
        frames.append(Vector2(val, val))

    _push_frames(frames)


## Soft tactile cover movement, played when the real physics body is lifted
## or replaced. These cues are original procedural audio, not samples.
func play_cover_lift() -> void:
    _play_wood_motion(0.23, 135.0)

func play_cover_drop() -> void:
    _play_wood_motion(0.14, 86.0)

func _play_wood_motion(duration: float, frequency: float) -> void:
    var frames: Array[Vector2] = []
    for i in range(int(SAMPLE_RATE * duration)):
        var t := float(i) / float(SAMPLE_RATE)
        var env := exp(-t * 21.0)
        var val := env * (0.24 * sin(TAU * frequency * t) + 0.12 * sin(TAU * frequency * 1.63 * t))
        frames.append(Vector2(val, val))
    _push_frames(frames)

## Light chalk-on-plaster friction, distinct from the strike/wipe cue.
func play_chalk_draw() -> void:
    var frames: Array[Vector2] = []
    for i in range(int(SAMPLE_RATE * 0.11)):
        var t := float(i) / float(SAMPLE_RATE)
        var env := sin(PI * t / 0.11)
        var val := env * 0.13 * (sin(TAU * 980.0 * t) + 0.38 * sin(TAU * 1330.0 * t))
        frames.append(Vector2(val, val))
    _push_frames(frames)


# ── Generator Helpers ─────────────────────────────────────────────────────────

## Generate a frequency sweep from start_hz to end_hz over duration.
func _generate_rising_tone(samples: int, start_hz: float, end_hz: float, duration: float) -> Array[Vector2]:
    var frames: Array[Vector2] = []
    var phase: float = 0.0

    for i in range(samples):
        var t := float(i) / float(SAMPLE_RATE)
        var freq := lerpf(start_hz, end_hz, t / duration)

        # Envelope: fade in quickly, hold, fade out
        var env: float = 1.0
        var fade_in := 0.02
        var fade_out := 0.08
        if t < fade_in:
            env = t / fade_in
        elif t > duration - fade_out:
            env = (duration - t) / fade_out

        phase += freq / float(SAMPLE_RATE)
        phase = fmod(phase, 1.0)  # Keep in [0, 1)

        var val := env * 0.4 * sin(phase * TAU)
        frames.append(Vector2(val, val))

    return frames

## Generate three quick ascending chime notes (C5→E5→G5).
func _generate_chime_ascending() -> Array[Vector2]:
    var notes := [523.25, 659.25, 783.99]  # C5, E5, G5
    var note_duration := 0.1
    var gap_duration := 0.03
    var frames: Array[Vector2] = []

    for note_idx in range(notes.size()):
        var freq: float = float(notes[note_idx])
        var note_samples := int(SAMPLE_RATE * note_duration)
        var phase: float = 0.0

        for i in range(note_samples):
            var t := float(i) / float(SAMPLE_RATE)
            var env := exp(-t * 8.0)  # Gentle percussive decay
            phase += freq / float(SAMPLE_RATE)
            phase = fmod(phase, 1.0)
            var val := env * 0.35 * sin(phase * TAU)
            frames.append(Vector2(val, val))

        # Short gap between notes
        var gap_samples := int(SAMPLE_RATE * gap_duration)
        for _i in range(gap_samples):
            frames.append(Vector2.ZERO)

    return frames

## Play the complete waveform, rather than overflowing a 100ms buffer.
func _push_frames(frames: Array[Vector2]) -> void:
    if DisplayServer.get_name() == "headless" or frames.is_empty():
        return
    if not is_instance_valid(_player):
        _setup_audio()
    var data := PackedByteArray()
    data.resize(frames.size() * 2)
    for i in range(frames.size()):
        var sample := clampi(roundi((frames[i].x + frames[i].y) * 0.5 * 32767.0), -32768, 32767)
        data.encode_s16(i * 2, sample)
    var clip := AudioStreamWAV.new()
    clip.format = AudioStreamWAV.FORMAT_16_BITS
    clip.mix_rate = SAMPLE_RATE
    clip.stereo = false
    clip.data = data
    _player.stop()
    _player.stream = clip
    _player.play()
