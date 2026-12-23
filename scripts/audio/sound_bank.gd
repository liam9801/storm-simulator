extends RefCounted
## Builds seamless looping noise beds in code. Thread safe.

const RATE := 32000


static func _to_stream(buf: PackedFloat32Array, peak_level: float) -> AudioStreamWAV:
	var peak := 0.0001
	for s in buf:
		peak = maxf(peak, absf(s))
	var k := peak_level / peak * 32000.0
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(buf[i] * k))
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = RATE
	st.data = data
	st.loop_mode = AudioStreamWAV.LOOP_FORWARD
	st.loop_begin = 0
	st.loop_end = buf.size()
	return st


## Cross-fades the tail into the head so the loop point is inaudible.
static func _seam(buf: PackedFloat32Array, fade: int) -> PackedFloat32Array:
	var n := buf.size() - fade
	for i in fade:
		var t := float(i) / fade
		buf[i] = buf[i] * sqrt(t) + buf[n + i] * sqrt(1.0 - t)
	return buf.slice(0, n)


## Coloured noise between two one-pole corners.
static func noise_bed(seconds: float, low_hz: float, high_hz: float, seed_value: int, poles := 1) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var fade := RATE / 2
	var n := int(seconds * RATE) + fade
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ah := 1.0 - exp(-TAU * high_hz / RATE)
	var al := 1.0 - exp(-TAU * low_hz / RATE)
	var a := 0.0
	var b := 0.0
	var l := 0.0
	for i in n:
		var w := rng.randf() * 2.0 - 1.0
		a += (w - a) * ah
		var y := a
		if poles > 1:
			b += (a - b) * ah
			y = b
		l += (y - l) * al
		buf[i] = y - l
	return _to_stream(_seam(buf, fade), 0.85)


## Individual impacts: short decaying resonances at random times.
static func impacts(seconds: float, per_second: float, hz_min: float, hz_max: float, decay_ms: float, seed_value: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var n := int(seconds * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var span := int(RATE * decay_ms * 0.004)
	for k in int(seconds * per_second):
		var at := rng.randi() % n
		var f := exp(lerpf(log(hz_min), log(hz_max), rng.randf()))
		var amp := pow(rng.randf(), 2.6) + 0.04
		var w := TAU * f / RATE
		var dec := exp(-1.0 / (RATE * decay_ms * 0.001 * rng.randf_range(0.5, 1.4)))
		# A decaying sinusoid by recurrence, no per-sample trig.
		var c := 2.0 * cos(w) * dec
		var d2 := dec * dec
		var y1 := 0.0
		var y0 := sin(w) * amp
		for s in span:
			var i := at + s
			if i >= n:
				i -= n
			buf[i] += y0
			var y := c * y0 - d2 * y1
			y1 = y0
			y0 = y
	return _to_stream(buf, 0.9)
