## 靠左下的触摸摇杆。只有按下圆盘的那根手指能改变方向。
extends Control

var axis := Vector2.ZERO
var _finger := -1
var _knob := Vector2.ZERO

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

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		reset()

func reset() -> void:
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
		if t.pressed and not t.canceled and _finger == -1 and _has_point(local):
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
	# 这里独占真实触摸，Godot 合成的鼠标事件也会被圆形 Control 拦下。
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
