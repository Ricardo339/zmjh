extends RefCounted

## Pure presentation policy. A weak foe's health ratio alone never creates a peak.
const LIGHT := 0
const REGULAR := 1
const HEAVY := 2
const PEAK := 3

static func resolve(power: int, damage: int, max_hp: int, triggered: bool = false, legendary: bool = false) -> int:
	if damage <= 0:
		return LIGHT
	var ratio := float(damage) / float(maxi(1, max_hp))
	if legendary and ((power >= 1000 and damage >= 180) or damage >= 350):
		return PEAK
	if damage >= 600 and (power >= 1000 or triggered or ratio >= 0.22):
		return PEAK
	if (power >= 1600 and damage >= 430) or (power >= 1450 and damage >= 260 and triggered):
		return PEAK
	if damage >= 240 or (power >= 1250 and damage >= 100) or (triggered and power >= 700 and damage >= 130):
		return HEAVY
	if damage >= 65 or power >= 650:
		return REGULAR
	return LIGHT

static func number_size(tier: int) -> int:
	return [23, 29, 38, 49][clampi(tier, LIGHT, PEAK)]

static func number_color(tier: int) -> Color:
	return [Color("fbebd6"), Color("fff0d6"), Color("ffd594"), Color("fff0b1")][clampi(tier, LIGHT, PEAK)]

static func number_duration(tier: int) -> float:
	return [0.45, 0.49, 0.54, 0.60][clampi(tier, LIGHT, PEAK)]

static func shake_amp(tier: int) -> float:
	return [0.0, 1.6, 4.2, 7.5][clampi(tier, LIGHT, PEAK)]

static func shake_duration(tier: int) -> float:
	return [0.0, 0.10, 0.17, 0.25][clampi(tier, LIGHT, PEAK)]
