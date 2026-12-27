## 靠左下的触摸摇杆。只有按下摇杆捕获区的那根手指能改变方向；并提供外扩防误触屏蔽区避免与地图点选冲突。
extends Control

var axis := Vector2.ZERO
var _finger := -1
var _knob := Vector2.ZERO
var released_msec: int = 0

func _ready() -> void:
	name = "TouchStick"
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	var width := MobileUI.size_for(258, 216)
	offset_left = MobileUI.size_for(48, 56)
	offset_right = offset_left + width
	offset_bottom = -MobileUI.size_for(36, 44)
	offset_top = offset_bottom - width
	visibility_changed.connect(reset)

func _has_point(point: Vector2) -> bool:
	return point.distance_to(size * 0.5) <= size.x * 0.5

## 拇指容错捕获区：圆盘外扩 32% 且延伸至左下屏边，防止拇指偏出圆边几像素漏点到地图。
func _in_grab_zone(local: Vector2) -> bool:
	if local.distance_to(size * 0.5) <= size.x * 0.66:
		return true
	var pad := size.x * 0.22
	return local.x <= size.x + pad and local.y >= -pad

## 供地图/战棋输入检查：摇杆激活中或落点在左下摇杆保护区内时一律屏蔽点地寻路。
func blocks_point(viewport_pos: Vector2) -> bool:
	if not is_visible_in_tree():
		return false
	if _finger >= 0:
		return true
	var local := get_global_transform_with_canvas().affine_inverse() * viewport_pos
	var guard := MobileUI.size_for(68, 52)
	return local.x <= size.x + guard and local.y >= -guard

## 刚松开摇杆后的短暂保护窗，防止拇指抬起换手时误触地图寻路。
func recently_released(window_ms: int = 250) -> bool:
	return released_msec > 0 and (Time.get_ticks_msec() - released_msec) < window_ms

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		reset()

func reset() -> void:
	if _finger >= 0:
		released_msec = Time.get_ticks_msec()
	_finger = -1
	axis = Vector2.ZERO
	_knob = Vector2.ZERO
	queue_redraw()

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		var local := get_global_transform_with_canvas().affine_inverse() * t.position
		if t.pressed and not t.canceled and _finger == -1 and _in_grab_zone(local):
			_finger = t.index
			_move(local)
		elif t.index == _finger and (t.canceled or not t.pressed):
			reset()
		else:
			return
	elif event is InputEventScreenDrag and event.index == _finger:
		_move(get_global_transform_with_canvas().affine_inverse() * event.position)
	else:
		return
	# 这里独占真实触摸，Godot 合成的鼠标事件也会被摇杆区拦下。
	get_viewport().set_input_as_handled()

func _move(local: Vector2) -> void:
	_knob = ((local - size * 0.5) / (size.x * 0.32)).limit_length()
	axis = _knob.normalized() if _knob.length() >= (0.24 if axis.is_zero_approx() else 0.16) else Vector2.ZERO
	queue_redraw()

func _draw() -> void:
	var c := size * 0.5
	var r := c.x
	var gold := Color("edd3a1")
	var ink := Color("132c30")
	var light := Color("fff4d9")
	var active := _finger >= 0
	draw_circle(c, r, Color(ink, 0.52 if active else 0.30), true, -1, true)
	draw_arc(c, r - 2, 0, TAU, 80, Color(gold, 0.9), 3, true)
	draw_arc(c, r - 10, 0, TAU, 80, Color(light, 0.45), 1.5, true)
	for i in 8:
		var d := Vector2.RIGHT.rotated(i * PI / 4.0)
		var tip := c + d * (r - 17.0)
		var side := d.orthogonal() * (11 if i % 2 == 0 else 6)
		var base := tip - d * 12.0
		draw_colored_polygon(PackedVector2Array([tip, base - side, base + side]),
			gold if d.dot(axis) > 0.92 else Color(light, 0.82 if i % 2 == 0 else 0.58))
	var center := c + _knob * r * 0.62
	draw_circle(center, r * 0.34, Color(ink, 0.8 if active else 0.55), true, -1, true)
	draw_arc(center, r * 0.34, 0, TAU, 48, gold, 3, true)
	draw_circle(center, 7.0, Color("d4573f"), true, -1, true)
