extends RefCounted
## Art direction: 4 times of day x 4 weathers -> one flat dictionary of scene-referred values.
## The Mobile renderer clamps HDR at 2.0 before tone mapping, so scenes are lit in a 0..1 range and
## `exposure` lifts them.

const T := "res://atmosphere/textures/"
# u = where the brightest part sits in the panorama
const SKIES := {
	day = [T + "sky_day.hdr", 0.639], golden = [T + "sky_golden.hdr", 0.605], dusk = [T + "sky_dusk.hdr", 0.605],
	night = [T + "sky_night.hdr", 0.599], broken = [T + "sky_broken.hdr", 0.600], overcast = [T + "sky_overcast.hdr", 0.612],
}

const TOD := [
	{ # DAY: low winter sun, long blue shadows
		sky = "day", tint = Vector3(0.62, 0.68, 0.76), sat = 1.15, con = 0.85, zenith = Vector3(0.66, 0.80, 1.0),
		cloud = Vector3(0.98, 1.04, 1.12), cloud_sat = 0.5, haze = Color(0.66, 0.75, 0.86), glow = Vector3(0.10, 0.07, 0.03),
		sun = Color(1.0, 0.90, 0.76), sun_e = 1.8, az = 22.0, el = 27.0, ambient = 0.62, ground = Vector3(0.50, 0.54, 0.62),
		lamps = 0.0, exposure = 0.80, sat_grade = 1.05, con_grade = 1.04, flake = Color(0.95, 0.97, 1.0),
	},
	{ # GOLDEN HOUR
		sky = "golden", tint = Vector3(0.78, 0.70, 0.70), sat = 1.25, con = 1.1, zenith = Vector3(0.60, 0.72, 1.0),
		cloud = Vector3(0.60, 0.56, 0.62), cloud_sat = 0.9, haze = Color(0.72, 0.50, 0.40), glow = Vector3(1.0, 0.42, 0.12),
		sun = Color(1.0, 0.58, 0.27), sun_e = 1.75, az = 62.0, el = 10.0, ambient = 0.60, ground = Vector3(0.26, 0.28, 0.38),
		lamps = 0.55, exposure = 1.15, sat_grade = 1.06, con_grade = 1.05, flake = Color(0.92, 0.76, 0.66),
	},
	{ # BLUE HOUR: cobalt sky light, sodium lamps
		sky = "dusk", tint = Vector3(0.050, 0.170, 0.46), sat = 0.85, con = 1.3, zenith = Vector3(0.55, 0.72, 1.0),
		cloud = Vector3(0.050, 0.135, 0.330), cloud_sat = 0.35, haze = Color(0.060, 0.130, 0.310), glow = Vector3(0.16, 0.11, 0.10),
		sun = Color(0.42, 0.58, 1.0), sun_e = 0.10, az = 62.0, el = 38.0, ambient = 0.52, ground = Vector3(0.040, 0.075, 0.165),
		lamps = 1.0, exposure = 1.25, sat_grade = 1.10, con_grade = 1.12, flake = Color(0.30, 0.40, 0.66),
	},
	{ # NIGHT: moonlight
		sky = "night", tint = Vector3(0.026, 0.044, 0.092), sat = 0.6, con = 1.35, zenith = Vector3(0.7, 0.8, 1.0),
		cloud = Vector3(0.030, 0.040, 0.068), cloud_sat = 0.3, haze = Color(0.030, 0.043, 0.080), glow = Vector3(0.028, 0.016, 0.006),
		sun = Color(0.55, 0.70, 1.0), sun_e = 0.115, az = -48.0, el = 42.0, ambient = 1.2, ground = Vector3(0.022, 0.030, 0.054),
		lamps = 1.0, exposure = 1.9, sat_grade = 1.02, con_grade = 1.05, flake = Color(0.13, 0.17, 0.27),
	},
]

const WEATHER := [
	{ # CLEAR
		cloud_sky = "broken", cloud_mix = 0.12, haze = 0.03, sun = 1.0, blur = 1.0, fog = 0.0028, murk = 0.0, sat = 1.0, ambient = 1.0,
		snow = 0, fall = 0.6, wind = 0.6, gust = 0.3, spin = 0.0, curtains = 0, refill = 0.0, glow_fog = 0.6, shaft = 0.10,
	},
	{ # LIGHT SNOW
		cloud_sky = "broken", cloud_mix = 0.72, haze = 0.10, sun = 0.55, blur = 2.0, fog = 0.0065, murk = 0.0022, sat = 0.96, ambient = 1.0,
		snow = 5200, fall = 0.95, wind = 1.5, gust = 0.45, spin = 0.12, curtains = 0, refill = 0.0016, glow_fog = 1.0, shaft = 0.34,
	},
	{ # HEAVY SNOW
		cloud_sky = "overcast", cloud_mix = 1.0, haze = 0.42, sun = 0.16, blur = 3.0, fog = 0.021, murk = 0.010, sat = 0.86, ambient = 1.0,
		snow = 11000, fall = 1.35, wind = 3.2, gust = 0.55, spin = 0.40, curtains = 5, refill = 0.0045, glow_fog = 1.5, shaft = 0.5,
	},
	{ # BLIZZARD
		cloud_sky = "overcast", cloud_mix = 1.0, haze = 0.88, sun = 0.05, blur = 3.0, fog = 0.047, murk = 0.030, sat = 0.74, ambient = 0.95,
		snow = 17000, fall = 1.9, wind = 8.0, gust = 0.60, spin = 0.85, curtains = 14, refill = 0.014, glow_fog = 2.4, shaft = 0.65,
	},
]


static func build(tod: int, weather: int) -> Dictionary:
	var d: Dictionary = TOD[clampi(tod, 0, 3)].duplicate()
	d.merge({w = WEATHER[clampi(weather, 0, 3)]})
	return d
