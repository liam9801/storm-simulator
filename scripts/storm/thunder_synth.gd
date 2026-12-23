extends RefCounted
## Synthesises thunder from the geometry of the channel that caused it.
##
## Each short length of a lightning channel radiates an N-shaped pressure wave.
## Summing those waves at the listener with the correct travel time and
## spreading loss (Ribner & Roy 1982) produces claps where the channel is side
## on, and rumble where it recedes. Air absorption then removes the highs with
## distance.

const RATE := 22050
const MAX_SECONDS := 15.0


## points: channel segments' midpoints in metres. Returns
## {stream, delay, distance, gain}. Thread safe.
static func render(points: PackedVector3Array, listener: Vector3, speed: float, seed_value: int, muffled: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var nearest := INF
	var farthest := 0.0
	for p in points:
		var d := p.distance_to(listener)
		nearest = minf(nearest, d)
		farthest = maxf(farthest, d)
	var spread := (farthest - nearest) / speed
	var seconds := clampf(spread + 5.5, 6.0, MAX_SECONDS)
	var count := int(seconds * RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)

	# --- N-waves -----------------------------------------------------------------
	for i in points.size() - 1:
		var mid := (points[i] + points[i + 1]) * 0.5
		var to := mid - listener
		var d := to.length()
		var axis := (points[i + 1] - points[i])
		var seg := axis.length()
		if seg < 0.01:
			continue
		# A cylindrical source beams sideways.
		var beam := 0.25 + 0.75 * (1.0 - absf(axis.dot(to) / (seg * d)))
		var at := int((d - nearest) / speed * RATE) + rng.randi_range(0, 60)
		# The shock starts under a millisecond long and stretches as it travels.
		var width := maxi(int(RATE * lerpf(0.0004, 0.009, pow(rng.randf(), 2.0)) * (1.0 + d * 0.0005)), 6)
		var amp := beam * sqrt(seg) * (nearest + 60.0) / (d + 60.0) * rng.randf_range(0.35, 1.0)
		if at + width >= count:
			continue
		var step := 2.0 / width
		var v := amp
		for s in width:
			buf[at + s] += v
			v -= amp * step

	# --- rumble: reverberation between cloud, ground and terrain -------------------
	var peak := 0.001
	var env := 0.0
	var lp1 := 0.0
	var lp2 := 0.0
	var wob := rng.randf() * TAU
	for i in count:
		var x := absf(buf[i])
		env = maxf(env * 0.99996, x * 0.5)
		var n := rng.randf() * 2.0 - 1.0
		lp1 += (n - lp1) * 0.035
		lp2 += (lp1 - lp2) * 0.030
		var t := float(i) / RATE
		var roll := 0.55 + 0.45 * sin(t * 5.1 + wob) * sin(t * 1.9 + wob * 2.0)
		buf[i] += lp2 * env * 5.5 * roll

	# --- air absorption --------------------------------------------------------------
	var km := nearest * 0.001
	var cutoff := clampf(9500.0 / (1.0 + km * km * 0.9 + km * 1.4), 80.0, 9500.0)
	if muffled:
		cutoff = minf(cutoff, 260.0)
	var a := 1.0 - exp(-TAU * cutoff / RATE)
	var y1 := 0.0
	var y2 := 0.0
	var dc := 0.0
	for i in count:
		y1 += (buf[i] - y1) * a
		y2 += (y1 - y2) * a
		dc += (y2 - dc) * 0.0025
		var y := y2 - dc
		buf[i] = y
		peak = maxf(peak, absf(y))

	var data := PackedByteArray()
	data.resize(count * 2)
	var fade := int(RATE * 2.4)
	var norm := 1.35 / peak
	for i in count:
		var y := buf[i] * norm
		# Soft saturation: a close clap overloads the ear and the microphone.
		y = y / (1.0 + absf(y) * 0.45)
		if i > count - fade:
			y *= float(count - i) / fade
		data.encode_s16(i * 2, int(clampf(y, -1.0, 1.0) * 32000.0))

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	var gain := clampf(1.5 / (0.45 + km), 0.02, 1.9)
	if muffled:
		gain *= 0.55
	return {"stream": stream, "delay": nearest / speed, "distance": nearest, "gain": gain}
