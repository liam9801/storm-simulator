extends RefCounted
## Every tunable weather parameter, its range, and the authored scenarios.

## key: [default, min, max, step, label, unit]. Labelled entries get a slider.
const PARAMS := {
	"hour": [18.3, 0.0, 24.0, 0.05, "Time of day", "h"],
	"rain": [0.0, 0.0, 180.0, 1.0, "Rain rate", "mm/h"],
	"hail": [0.0, 0.0, 1.0, 0.01, "Hail", ""],
	"wind": [7.0, 0.0, 55.0, 0.5, "Mean wind", "m/s"],
	"gust": [0.3, 0.0, 1.0, 0.01, "Gustiness", ""],
	"lightning": [8.0, 0.0, 80.0, 1.0, "Lightning rate", "/min"],
	"tornado": [0.0, 0.0, 1.0, 0.01, "Tornado", ""],
	"storm_power": [1.0, 0.0, 1.0, 0.01, "Storm maturity", ""],
	"storm_distance": [12.5, 0.5, 40.0, 0.1, "Storm distance", "km"],
	"deck_cover": [0.25, 0.0, 1.0, 0.01, "Low cloud", ""],
	"turbidity": [1.9, 1.0, 9.0, 0.1, "Haze", ""],
	"storm_bearing": [80.0, -360.0, 360.0, 1.0, "", ""],
	"storm_radius": [3.5, 0.5, 30.0, 0.1, "", ""],
	"storm_base": [1.1, 0.3, 3.0, 0.05, "", ""],
	"storm_top": [12.0, 5.0, 16.0, 0.1, "", ""],
	"plates": [1.0, 0.0, 1.5, 0.01, "", ""],
	"wall": [0.4, 0.0, 1.0, 0.01, "", ""],
	"shelf": [0.0, 0.0, 1.0, 0.01, "", ""],
	"anvil": [24.0, 0.0, 60.0, 0.5, "", ""],
	"scud": [0.3, 0.0, 1.0, 0.01, "", ""],
	"deck_base": [1.8, 0.3, 6.0, 0.05, "", ""],
	"deck_thickness": [1.2, 0.2, 4.0, 0.05, "", ""],
	"core_bearing": [40.0, -360.0, 360.0, 1.0, "", ""],
	"core_offset": [3.6, 0.0, 30.0, 0.1, "", ""],
	"core_radius": [2.6, 0.2, 30.0, 0.1, "", ""],
	"core_rain": [60.0, 0.0, 180.0, 1.0, "", ""],
	"wind_bearing": [100.0, -360.0, 360.0, 1.0, "", ""],
	"cg_ratio": [0.4, 0.0, 1.0, 0.01, "", ""],
	"green": [0.4, 0.0, 1.0, 0.01, "", ""],
	"rainbow": [0.0, 0.0, 1.0, 0.01, "", ""],
	"sun_reach": [1.0, 0.0, 1.0, 0.01, "", ""],
	"temperature": [31.0, -10.0, 45.0, 0.1, "", ""],
	"dew_point": [22.0, -10.0, 32.0, 0.1, "", ""],
	"pressure": [1004.0, 940.0, 1040.0, 0.1, "", ""],
}

const ORDER: Array[String] = ["supercell", "tornado", "shelf", "core", "night", "clearing"]

const PRESETS := {
	"supercell": {
		"title": "Mothership supercell",
		"note": "Last light on a rotating updraft, mammatus spreading overhead.",
		"look": Vector2(114.0, 19.0),
		"values": {"hour": 18.3, "storm_bearing": 130.0, "core_bearing": 68.0},
	},
	"tornado": {
		"title": "Tornado warning",
		"note": "Wall cloud overhead, condensation funnel on the ground.",
		"look": Vector2(88.0, 8.0),
		"values": {
			"hour": 17.3, "tornado": 0.76, "storm_distance": 2.4, "storm_bearing": 96.0,
			"storm_radius": 2.9, "storm_base": 1.0, "wall": 1.0, "plates": 0.85, "scud": 0.6,
			"wind": 15.0, "gust": 0.55, "wind_bearing": 70.0, "lightning": 16.0, "deck_cover": 0.45,
			"core_bearing": 20.0, "core_offset": 3.8, "core_radius": 2.6, "core_rain": 95.0,
			"green": 0.75, "turbidity": 3.0, "temperature": 27.5, "dew_point": 22.5, "pressure": 994.0,
			"sun_reach": 0.55, "rain": 0.0,
		},
	},
	"shelf": {
		"title": "Shelf cloud",
		"note": "Gust front arriving from the west, outflow about to hit.",
		"look": Vector2(268.0, 15.0),
		"values": {
			"hour": 16.4, "shelf": 1.0, "storm_radius": 9.5, "storm_distance": 11.3, "storm_bearing": 264.0,
			"storm_base": 0.95, "wall": 0.0, "plates": 1.15, "anvil": 48.0, "scud": 0.45, "deck_cover": 0.0,
			"core_bearing": 264.0, "core_offset": 1.2, "core_radius": 7.6, "core_rain": 110.0,
			"wind": 19.0, "gust": 0.75, "wind_bearing": 95.0, "lightning": 22.0, "green": 0.6, "rain": 0.0,
			"turbidity": 2.3, "temperature": 24.0, "dew_point": 20.5, "pressure": 1006.0, "sun_reach": 0.10,
		},
	},
	"core": {
		"title": "Inside the core",
		"note": "Torrential rain, hail and damaging wind.",
		"look": Vector2(268.0, 3.0),
		"values": {
			"hour": 16.8, "shelf": 1.0, "storm_radius": 24.0, "storm_distance": 12.0, "storm_bearing": 266.0,
			"storm_base": 0.7, "wall": 0.0, "plates": 0.2, "anvil": 50.0, "scud": 0.8, "deck_cover": 0.9,
			"deck_base": 0.9, "deck_thickness": 1.8, "core_bearing": 0.0, "core_offset": 0.0, "core_radius": 20.0,
			"core_rain": 90.0, "rain": 115.0, "hail": 0.22, "wind": 24.0, "gust": 0.9, "wind_bearing": 60.0,
			"lightning": 24.0, "cg_ratio": 0.6, "green": 0.5, "turbidity": 4.0, "sun_reach": 0.0,
			"temperature": 18.5, "dew_point": 18.0, "pressure": 1009.0,
		},
	},
	"night": {
		"title": "Night lightning",
		"note": "Electrically hyperactive cell under a moonlit sky.",
		"look": Vector2(82.0, 14.0),
		"values": {
			"hour": 21.6, "storm_distance": 11.0, "storm_bearing": 82.0, "storm_radius": 3.8, "lightning": 46.0,
			"cg_ratio": 0.45, "deck_cover": 0.18, "wall": 0.5, "wind": 8.0, "gust": 0.4, "wind_bearing": 85.0,
			"core_bearing": 30.0, "core_offset": 4.2, "core_rain": 80.0, "green": 0.1, "turbidity": 1.8,
			"temperature": 25.0, "dew_point": 21.0, "pressure": 1003.0, "sun_reach": 1.0,
		},
	},
	"clearing": {
		"title": "After the storm",
		"note": "The cell retreats east; washed air, wet road, rainbow.",
		"look": Vector2(80.0, 12.0),
		"values": {
			"hour": 18.0, "storm_distance": 16.0, "storm_bearing": 74.0, "storm_radius": 3.8, "wall": 0.1,
			"plates": 0.3, "lightning": 5.0, "deck_cover": 0.34, "deck_base": 1.6, "rain": 0.0, "wind": 3.5, "gust": 0.2,
			"wind_bearing": 110.0, "core_bearing": 40.0, "core_offset": 4.0, "core_radius": 5.0, "core_rain": 45.0,
			"green": 0.1, "rainbow": 0.85, "turbidity": 1.6, "temperature": 21.5, "dew_point": 19.5,
			"pressure": 1008.0,
		},
	},
}

## Storm passage: [seconds, preset]. The simulator eases between keyframes.
const PASSAGE := [
	[0.0, "supercell"], [55.0, "tornado"], [130.0, "tornado"], [175.0, "shelf"],
	[215.0, "shelf"], [245.0, "core"], [330.0, "core"], [390.0, "clearing"], [450.0, "clearing"],
]


static func defaults() -> Dictionary:
	var d := {}
	for key: String in PARAMS:
		d[key] = float(PARAMS[key][0])
	return d


static func resolve(preset: String) -> Dictionary:
	var d := defaults()
	d.merge(PRESETS[preset]["values"], true)
	return d
