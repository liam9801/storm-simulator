extends RefCounted
## Pure functions for the physical relationships the simulator is built on.
## Everything here is static and side-effect free so it can be unit tested.

const LATITUDE_DEG := -28.0 ## South-east Queensland storm country.
const DAY_OF_YEAR := 344.0 ## Early December, peak severe storm season.


## Direction from the ground towards the sun. +X is east, -Z is north.
static func sun_direction(hour: float) -> Vector3:
	var lat := deg_to_rad(LATITUDE_DEG)
	var decl := deg_to_rad(-23.44) * cos(TAU * (DAY_OF_YEAR + 10.0) / 365.0)
	var h := deg_to_rad(15.0 * (hour - 12.0))
	var sin_el := sin(lat) * sin(decl) + cos(lat) * cos(decl) * cos(h)
	var east := -cos(decl) * sin(h)
	var north := sin(decl) * cos(lat) - cos(decl) * cos(h) * sin(lat)
	return Vector3(east, sin_el, -north).normalized()


static func bearing_to_vector(bearing_deg: float) -> Vector2:
	var b := deg_to_rad(bearing_deg)
	return Vector2(sin(b), -cos(b))


static func vector_to_bearing(v: Vector2) -> float:
	return fposmod(rad_to_deg(atan2(v.x, -v.y)), 360.0)


static func compass_name(bearing_deg: float) -> String:
	const NAMES: Array[String] = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
		"S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
	return NAMES[int(round(fposmod(bearing_deg, 360.0) / 22.5)) % 16]


## Median volume drop diameter in mm for a Marshall-Palmer rain spectrum.
static func median_drop_diameter(rain_mm_h: float) -> float:
	return 0.895 * pow(maxf(rain_mm_h, 0.01), 0.21)


## Terminal fall speed in m/s for a drop of diameter d mm (Atlas et al. 1973).
static func drop_terminal_velocity(d_mm: float) -> float:
	return maxf(9.65 - 10.3 * exp(-0.6 * d_mm), 0.1)


## Meteorological visibility in km through rain (Atlas 1953 form).
static func rain_visibility_km(rain_mm_h: float) -> float:
	if rain_mm_h < 0.05:
		return 200.0
	return 11.6 * pow(rain_mm_h, -0.63)


## Extinction coefficient in 1/km for a given visibility (Koschmieder).
static func extinction_from_visibility(visibility_km: float) -> float:
	return 3.912 / maxf(visibility_km, 0.02)


static func speed_of_sound(temp_c: float) -> float:
	return 331.3 * sqrt(1.0 + temp_c / 273.15)


## Relative humidity in percent from temperature and dew point (Magnus).
static func relative_humidity(temp_c: float, dew_c: float) -> float:
	var e := exp(17.625 * dew_c / (243.04 + dew_c))
	var es := exp(17.625 * temp_c / (243.04 + temp_c))
	return clampf(100.0 * e / es, 0.0, 100.0)


## Peak wind in m/s for a normalised tornado strength, and its EF rating.
static func tornado_peak_wind(strength: float) -> float:
	return lerpf(29.0, 92.0, clampf(strength, 0.0, 1.0))


static func ef_rating(wind_ms: float) -> int:
	var limits := [38.0, 49.0, 60.0, 74.0, 90.0]
	var ef := 0
	for l: float in limits:
		if wind_ms >= l:
			ef += 1
	return ef
