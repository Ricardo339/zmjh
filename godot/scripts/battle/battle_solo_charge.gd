extends RefCounted
## 纯演出状态：起势后单次提气，原挥招时钟继续播放。

enum Phase { IDLE, GATHER, HELD, RELEASED }

const AFTERGLOW := 0.25
const CUE_COLORS: Array[Color] = [
	Color("efc682"), Color("ffc68a"), Color("b2e6dc"), Color("ffe8b5")
]
const INK := Color("29251e")
const GOLD := Color("e8b977")
const IVORY := Color("fff1ca")

var actor_cell := Vector2i(-1, -1)
var aim_cell := Vector2i(-1, -1)
var _phase: Phase = Phase.IDLE
var _tier := 0
var _cue_count := 0
var _raging := false
var _age := 0.0
var _phase_age := 0.0
var _charge := 0.0
var _target_charge := 0.0
var _beats := 0
var _accent := GOLD

func start(origin: Vector2i, target: Vector2i, tier: int, cue_count: int, _attack_type: int = 0, raging: bool = false) -> void:
	clear()
	actor_cell = origin
	aim_cell = target
	_tier = clampi(tier, 0, 3)
	_cue_count = maxi(0, cue_count)
	_raging = raging
	_phase = Phase.GATHER
	_target_charge = float([0.20, 0.36, 0.52, 0.74][_tier])
	_accent = Color("ed9370") if _raging else GOLD

func beat(slot: int) -> void:
	if _phase != Phase.GATHER or _beats > 0:
		return
	_beats += 1
	var color := CUE_COLORS[posmod(slot, CUE_COLORS.size())]
	_accent = color.lerp(Color("ffad70"), 0.38) if _raging else color
	_target_charge = minf(1.0, _target_charge + 0.18 + 0.025 * mini(_cue_count, 4))

func hold_peak() -> void:
	if _phase == Phase.GATHER:
		_phase = Phase.HELD
		_phase_age = 0.0

func release() -> void:
	if _phase == Phase.GATHER or _phase == Phase.HELD:
		_phase = Phase.RELEASED
		_phase_age = 0.0

func clear() -> void:
	_phase = Phase.IDLE
	actor_cell = Vector2i(-1, -1)
	aim_cell = Vector2i(-1, -1)
	_age = 0.0
	_phase_age = 0.0
	_charge = 0.0
	_target_charge = 0.0
	_beats = 0

func is_active() -> bool:
	return _phase != Phase.IDLE

func is_preparing() -> bool:
	return _phase == Phase.GATHER or _phase == Phase.HELD

func advance(delta: float) -> void:
	if not is_active():
		return
	var elapsed := maxf(0.0, delta)
	_age += elapsed
	_phase_age += elapsed
	if _phase != Phase.RELEASED:
		_charge = move_toward(_charge, _target_charge, elapsed * (5.0 if _phase == Phase.HELD else 3.6))
	if _phase == Phase.RELEASED and _phase_age >= AFTERGLOW:
		clear()

func _axis(foot: Vector2, aim: Vector2) -> Vector2:
	var direction := aim - foot
	if direction.length_squared() < 4.0:
		return Vector2.RIGHT
	return direction.normalized()

func _stroke(canvas: CanvasItem, points: PackedVector2Array, width: float, color: Color) -> void:
	if points.size() < 2 or color.a <= 0.005:
		return
	# 紧贴脚下的短锐弯曲可能使连续轮廓自交。逐段线宽收笔，避免三角剖分。
	var count := points.size() - 1
	for i in range(count):
		var a := points[i]
		var b := points[i + 1]
		var delta := b - a
		if delta.length_squared() <= 0.0025:
			continue
		var t := (float(i) + 0.5) / float(count)
		var taper := maxf(0.04, sin(t * PI) * (0.45 + t * 0.48))
		var stroke_width := maxf(0.45, width * taper)
		# 微小接缝只向相邻线段延长，不扩大首尾尖锋。
		var overlap := delta.normalized() * minf(0.32, delta.length() * 0.12)
		if i > 0:
			a -= overlap
		if i < count - 1:
			b += overlap
		canvas.draw_line(a, b, color, stroke_width, true)

func _ink_light(canvas: CanvasItem, points: PackedVector2Array, width: float, color: Color, alpha: float) -> void:
	_stroke(canvas, points, width + 2.2, Color(INK, alpha * 0.65))
	_stroke(canvas, points, width, Color(color, alpha * 0.80))
	_stroke(canvas, points, maxf(0.8, width * 0.27), Color(IVORY, alpha * 0.93))

## 低伏的地面笔迹，位于人物贴图后方。蓄力时向脚下收，出手后向前散尽。
func draw_back(canvas: CanvasItem, foot: Vector2, aim: Vector2) -> void:
	if not is_active():
		return
	var axis := _axis(foot, aim)
	var direction := 1.0 if axis.x >= 0.0 else -1.0
	var strength := _charge
	var radius := float([25.0, 38.0, 56.0, 72.0][_tier])
	var alpha := 0.32 + strength * 0.42
	var progress := smoothstep(0.0, 0.20, _age)
	if _phase == Phase.HELD:
		radius *= lerpf(0.88, 0.57, smoothstep(0.0, 0.08, _phase_age))
		progress = 1.0
	elif _phase == Phase.RELEASED:
		progress = 1.0
		radius *= 0.64 + _phase_age * 1.8
		alpha *= 1.0 - smoothstep(0.0, AFTERGLOW, _phase_age)
	else:
		radius *= lerpf(1.05, 0.69, strength)
	alpha *= progress
	for i in range(1 if _tier < 2 else 2):
		var sweep := PackedVector2Array()
		var back_y := -1.0 if i == 0 else 1.0
		for j in 15:
			var t := float(j) / 14.0
			# 两道不闭合的气流由身后掠向前脚。
			var lateral := cos(t * PI) * radius * -direction
			var depth := -sin(t * PI) * radius * 0.31 * back_y
			sweep.append(foot + Vector2(lateral, depth + 3.0))
		_ink_light(canvas, sweep, float([1.9, 2.6, 4.4, 5.8][_tier]), _accent, alpha * (0.76 if i > 0 else 1.0))
