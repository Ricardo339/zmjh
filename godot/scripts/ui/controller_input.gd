## Windows 与 Android 共用。只消费手柄事件，键鼠映射和自定义快捷键仍交给原有逻辑。
extends CanvasLayer

const REPEAT_DELAY := 0.36
const REPEAT_RATE := 0.14
const ARROWS := [KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_LEFT]
const DPAD := [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT]
const STEPS := [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]

var pad_active := false
var move_axis := Vector2.ZERO
var _device := -1
var _left := Vector2.ZERO
var _right := Vector2.ZERO
var _held: Array[int] = []
var _grid_held := Vector2i.ZERO
var _grid_tap := Vector2i.ZERO
var _repeat := 0.0
var _dir := -1
var _need_center := false
var _pointer := false
var _cursor := Vector2.ZERO
var _focus: Control
var _mark: Control
var _trigger := 0
var _wheel_time := 0.0
var _dispatching := false
var _last_scene: Node

func _ready() -> void:
	layer = 115
	# PopupMenu、确认框等子窗口在场景之前收到事件，需补齐它们使用的内建动作（含任意手柄 device=-1）。
	for pair in [
		[&"ui_accept", JOY_BUTTON_A],
		[&"ui_cancel", JOY_BUTTON_B],
		[&"ui_up", JOY_BUTTON_DPAD_UP],
		[&"ui_down", JOY_BUTTON_DPAD_DOWN],
		[&"ui_left", JOY_BUTTON_DPAD_LEFT],
		[&"ui_right", JOY_BUTTON_DPAD_RIGHT],
	]:
		var action: StringName = pair[0]
		var binding := InputEventJoypadButton.new()
		binding.device = -1
		binding.button_index = int(pair[1])
		if not InputMap.action_has_event(action, binding):
			InputMap.action_add_event(action, binding)
	_mark = Control.new()
	_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_mark)
	_mark.draw.connect(_draw_indicator)
	Input.joy_connection_changed.connect(_connection_changed)
	if get_tree().has_signal("scene_changed"):
		get_tree().connect("scene_changed", _scene_changed)
	_last_scene = get_tree().current_scene

func _has_embedded_subwindow() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	for w in vp.get_embedded_subwindows():
		if is_instance_valid(w) and w.visible:
			return true
	return false

func _scene_changed() -> void:
	_focus = null
	_pointer = false
	_need_center = _direction().length() > 0.30
	_clear_walk()
	_dir = -1
	_mark.queue_redraw()

func _connection_changed(device: int, connected: bool) -> void:
	if not connected and device == _device:
		_reset()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_reset()

func _reset() -> void:
	_device = -1
	_left = Vector2.ZERO
	_right = Vector2.ZERO
	_held.clear()
	_trigger = 0
	_need_center = false
	_dir = -1
	_clear_walk()
	pad_active = false
	_pointer = false
	_focus = null
	if is_instance_valid(_mark):
		_mark.queue_redraw()

func _draw_indicator() -> void:
	if not pad_active:
		return
	if _pointer:
		_mark.draw_circle(_cursor, 12, Color(0.08, 0.16, 0.18, 0.8))
		_mark.draw_arc(_cursor, 13, 0, TAU, 32, Color("ffdd99"), 3, true)
		_mark.draw_circle(_cursor, 4, Color.WHITE)
	elif is_instance_valid(_focus) and _focus.is_visible_in_tree():
		var box := Rect2(_focus.get_global_transform_with_canvas() * Vector2.ZERO, _focus.size).grow(3)
		_mark.draw_rect(box, Color("15302d"), false, 6, true)
		_mark.draw_rect(box, Color("ffca68"), false, 3, true)

func _direction() -> Vector2:
	if not _held.is_empty():
		return STEPS[_held.back()]
	return _left.normalized() if _left.length() >= (0.30 if _dir >= 0 else 0.45) else Vector2.ZERO

func _clear_walk() -> void:
	move_axis = Vector2.ZERO
	_grid_held = Vector2i.ZERO
	_grid_tap = Vector2i.ZERO

## 十字键直接指向地图格。保留一次短按，避免同一帧内按下又松开时丢步。
func has_grid_step() -> bool:
	return _grid_held != Vector2i.ZERO or _grid_tap != Vector2i.ZERO

func take_grid_step(tap_only: bool) -> Vector2i:
	var step := _grid_tap
	_grid_tap = Vector2i.ZERO
	return step if tap_only or _grid_held == Vector2i.ZERO else _grid_held

func _input(event: InputEvent) -> void:
	if _dispatching:
		return
	if not (event is InputEventJoypadButton or event is InputEventJoypadMotion):
		if pad_active and (event is InputEventScreenTouch or event is InputEventMouseButton or event is InputEventKey or (event is InputEventMouseMotion and event.relative.length() > 2)):
			_reset()
		return
	if _has_embedded_subwindow():
		return
	if _device != event.device:
		if event is InputEventJoypadMotion:
			var ax: int = event.axis
			if ax in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
				if event.axis_value < 0.55:
					return
			elif ax in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
				if absf(event.axis_value) < 0.45:
					return
			else:
				return
		_reset()
		_device = event.device
	get_viewport().set_input_as_handled()
	pad_active = true
	if event is InputEventJoypadMotion:
		match event.axis:
			JOY_AXIS_LEFT_X: _left.x = event.axis_value
			JOY_AXIS_LEFT_Y: _left.y = event.axis_value
			JOY_AXIS_RIGHT_X: _right.x = event.axis_value
			JOY_AXIS_RIGHT_Y: _right.y = event.axis_value
			JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT:
				var sign_v := 1 if event.axis == JOY_AXIS_TRIGGER_RIGHT else -1
				if event.axis_value >= 0.55 and _trigger != sign_v:
					_trigger = sign_v
					_wheel_time = 0
				elif event.axis_value < 0.3 and _trigger == sign_v:
					_trigger = 0
		_update_direction()
		return
	var btn: int = event.button_index
	if btn in DPAD:
		# 滚动换向时以最后按下的一键为准，重复按下报告不重新触发逐键行走。
		var index := DPAD.find(btn)
		if event.pressed:
			if _held.has(index):
				return
			_held.append(index)
		else:
			_held.erase(index)
		_update_direction(event.pressed)
	elif event.pressed:
		_button(btn)
	get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	var tree := get_tree()
	if tree != null:
		var cur_scene := tree.current_scene
		if cur_scene != _last_scene:
			_last_scene = cur_scene
			if not tree.has_signal("scene_changed"):
				_scene_changed()
	if not pad_active:
		return
	if get_parent().is_scene_transitioning():
		_scene_changed()
		return
	_repeat -= delta
	_update_direction()
	if _right.length() > 0.32:
		if not _pointer:
			_pointer = true
			_cursor = get_viewport().get_visible_rect().size * 0.5
		var old := _cursor
		var speed := clampf((_right.length() - 0.32) / 0.68, 0.0, 1.0)
		_cursor += _right.normalized() * (120 + speed * speed * 1150) * minf(delta, 0.05)
		_cursor = _cursor.clamp(Vector2.ONE, get_viewport().get_visible_rect().size - Vector2.ONE)
		var mm := InputEventMouseMotion.new()
		mm.position = _cursor
		mm.global_position = _cursor
		mm.relative = _cursor - old
		_push(mm)
	if _trigger != 0:
		_wheel_time -= delta
		if _wheel_time <= 0.0:
			_wheel_time = 0.105
			var at := _cursor if _pointer else get_viewport().get_visible_rect().size * 0.5
			if not _pointer and is_instance_valid(_focus):
				at = _focus.get_global_rect().get_center()
			_click(at, MOUSE_BUTTON_WHEEL_DOWN if _trigger > 0 else MOUSE_BUTTON_WHEEL_UP)
	_mark.queue_redraw()

func _update_direction(new_dpad_press := false) -> void:
	var axis := _direction()
	if axis.is_zero_approx():
		_need_center = false
		_dir = -1
		move_axis = Vector2.ZERO
		_grid_held = Vector2i.ZERO
		if _grid_tap != Vector2i.ZERO and not _on_map(get_tree().current_scene):
			_grid_tap = Vector2i.ZERO
		return
	if _need_center or get_parent().is_scene_transitioning():
		_need_center = true
		_clear_walk()
		return
	var scene := get_tree().current_scene
	if scene == null:
		_clear_walk()
		return
	_pointer = false
	var next := (1 if axis.x > 0 else 3) if absf(axis.x) > absf(axis.y) else (2 if axis.y > 0 else 0)
	if _on_map(scene):
		_focus = null
		if _held.is_empty():
			move_axis = axis
			_grid_held = Vector2i.ZERO
			_grid_tap = Vector2i.ZERO
		else:
			move_axis = Vector2.ZERO
			_grid_held = Vector2i(axis)
			if new_dpad_press:
				_grid_tap = _grid_held
		_dir = next
		return
	if not move_axis.is_zero_approx() or _grid_held != Vector2i.ZERO:
		_clear_walk()
		_need_center = true
		return
	_grid_tap = Vector2i.ZERO
	if next == _dir and _repeat > 0:
		return
	_repeat = REPEAT_RATE if _dir == next else REPEAT_DELAY
	_dir = next
	var overlay := _root_overlay()
	if is_instance_valid(overlay):
		if overlay is RogueSelectionPanel:
			_focus = null
			_key(ARROWS[next])
		else:
			_navigate(overlay, next)
		return
	var battle = get_parent().active_battle_scene
	if is_instance_valid(battle):
		if battle.pad_grid_active() or battle._replay_playback:
			_focus = null
			battle.pad_key(ARROWS[next])
			return
		_navigate(battle.pad_panel(), next)
		return
	if scene.has_method("_is_dialogue_open") and scene._is_dialogue_open():
		_key(ARROWS[next])
		return
	var scope := _scope(scene)
	if scope is RogueSelectionPanel:
		_key(ARROWS[next])
	elif scope is SaveLoadPanel and next in [1, 3]:
		scope._rotate_wheel(1 if next == 1 else -1)
		_focus = scope._action_btn
	else:
		_navigate(scope, next)

func _root_overlay() -> Control:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var rogue_layer := tree.root.get_node_or_null("RogueSelectionLayer")
	if rogue_layer != null and is_instance_valid(rogue_layer) and not rogue_layer.is_queued_for_deletion():
		var rp := rogue_layer.get_node_or_null("RogueSelectionPanel") as Control
		if rp != null and is_instance_valid(rp) and rp.is_visible_in_tree():
			return rp
	var game := get_parent()
	if game != null and game.has_method("is_cheat_panel_open") and game.is_cheat_panel_open():
		var cp: Control = game.get("_cheat_panel") as Control
		if cp != null and is_instance_valid(cp) and cp.is_visible_in_tree():
			return cp
	return null

func _on_map(scene: Node) -> bool:
	return _root_overlay() == null and scene != null and scene.has_method("pad_exploring") and scene.pad_exploring() and not is_instance_valid(get_parent().active_battle_scene)

func _button(btn: int) -> void:
	var scene := get_tree().current_scene
	if scene == null or get_parent().is_scene_transitioning():
		return
	if _pointer and btn in [JOY_BUTTON_A, JOY_BUTTON_RIGHT_STICK]:
		_click(_cursor)
		return
	_pointer = false
	var overlay := _root_overlay()
	if is_instance_valid(overlay):
		if overlay is RogueSelectionPanel:
			if btn == JOY_BUTTON_A:
				_key(KEY_ENTER)
			return
		if btn == JOY_BUTTON_B:
			_focus = null
			_key(KEY_ESCAPE)
		elif btn == JOY_BUTTON_A:
			_activate(overlay)
		elif btn in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
			_cycle(overlay, 1 if btn == JOY_BUTTON_RIGHT_SHOULDER else -1)
		return
	var battle = get_parent().active_battle_scene
	if is_instance_valid(battle):
		if battle.pad_button(btn):
			_focus = null
			return
		if btn == JOY_BUTTON_A:
			_activate(battle.pad_panel())
		elif btn == JOY_BUTTON_B:
			_key(KEY_ESCAPE)
		return
	if _on_map(scene):
		_focus = null
		scene.pad_button(btn)
		return
	if btn == JOY_BUTTON_B:
		_focus = null
		_key(KEY_ESCAPE)
		return
	if scene.has_method("_is_dialogue_open") and scene._is_dialogue_open():
		if btn == JOY_BUTTON_A:
			_key(KEY_ENTER)
		elif btn == JOY_BUTTON_Y:
			_key(KEY_L)
		return
	var scope := _scope(scene)
	if not is_instance_valid(scope):
		return
	if btn == JOY_BUTTON_START and scope.has_method("_on_start"):
		_activate_button(scope._start_btn)
	elif btn == JOY_BUTTON_START and scope is BossRushPanel:
		_activate_button(scope._start_btn)
	elif btn == JOY_BUTTON_A:
		if scope is RogueSelectionPanel:
			_key(KEY_ENTER)
		else:
			_activate(scope)
	elif btn in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		var delta := 1 if btn == JOY_BUTTON_RIGHT_SHOULDER else -1
		if scope.has_method("switch_tab"):
			var tabs := ["equip", "attr", "kungfu", "bag"]
			scope.switch_tab(tabs[posmod(tabs.find(scope.current_tab) + delta, tabs.size())])
			_focus = null
		elif scope is SaveLoadPanel:
			scope._rotate_wheel(delta)
			_focus = scope._action_btn
		else:
			_cycle(scope, delta)

func _scope(scene: Node) -> Node:
	if scene.has_method("pad_panel"):
		return scene.pad_panel()
	if scene is NewGamePanel:
		return scene
	var children := scene.get_children()
	children.reverse()
	for child in children:
		if child is Control and child.is_visible_in_tree() and child.get_script() != null and not child.is_queued_for_deletion():
			if child is BossRushPanel and is_instance_valid(child._result_overlay) and child._result_overlay.visible:
				return child._result_overlay
			return child
	return scene

func _buttons(scope: Node) -> Array[Control]:
	var out: Array[Control] = []
	if not is_instance_valid(scope):
		return out
	for node in scope.find_children("*", "Control", true, false):
		if not ((node is BaseButton and not node.disabled) or node is HSlider or node is SpinBox or node is LineEdit):
			continue
		if node.is_queued_for_deletion() or not node.is_visible_in_tree() or node.size.x <= 0 or node.size.y <= 0:
			continue
		if node is LineEdit and node.get_parent() is SpinBox:
			continue
		out.append(node)
	return out

func _select(node: Control) -> void:
	_focus = node
	var p := node.get_parent()
	while p:
		if p is ScrollContainer:
			p.ensure_control_visible(node)
		p = p.get_parent()
	_mark.queue_redraw()

func _cycle(scope: Node, step: int) -> void:
	var buttons := _buttons(scope)
	if not buttons.is_empty():
		var index := buttons.find(_focus) if is_instance_valid(_focus) else -1
		if index == -1:
			_select(buttons.front() if step > 0 else buttons.back())
		else:
			_select(buttons[posmod(index + step, buttons.size())])

func _navigate(scope: Node, dir: int) -> void:
	var buttons := _buttons(scope)
	if buttons.is_empty():
		return
	if not is_instance_valid(_focus) or not _focus in buttons:
		_select(_initial(scope, buttons))
		return
	if (_focus is HSlider or _focus is SpinBox) and dir in [1, 3]:
		_focus.value = clampf(_focus.value + (1.0 if dir == 1 else -1.0) * _focus.step, _focus.min_value, _focus.max_value)
		return
	var start := _focus.get_global_rect().get_center()
	var aim: Vector2 = STEPS[dir]
	var lowest := INF
	var best: Control
	for node in buttons:
		var v := node.get_global_rect().get_center() - start
		var front := v.dot(aim)
		if front <= 3:
			continue
		var cross := absf(v.cross(aim))
		var score := front + cross * 2.5 + cross * cross / front
		if score < lowest:
			best = node
			lowest = score
	if best:
		_select(best)

func _initial(scope: Node, buttons: Array[Control]) -> Control:
	if scope is SaveLoadPanel and scope._action_btn in buttons:
		return scope._action_btn
	var focused := get_viewport().gui_get_focus_owner()
	if is_instance_valid(focused) and focused in buttons:
		return focused
	return buttons[0]

func _activate(scope: Node) -> void:
	var buttons := _buttons(scope)
	if buttons.is_empty():
		return
	if not is_instance_valid(_focus) or not _focus in buttons:
		_select(_initial(scope, buttons))
	_activate_button(_focus)

func _activate_button(button: Control) -> void:
	if not is_instance_valid(button) or not button.is_visible_in_tree() or (button is BaseButton and button.disabled):
		return
	_click(button.get_global_transform_with_canvas() * (button.size * 0.5))

func _push(event: InputEvent) -> void:
	_dispatching = true
	get_viewport().push_input(event, true)
	_dispatching = false

func _click(at: Vector2, mouse_button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = mouse_button
		mb.position = at
		mb.global_position = at
		mb.pressed = down
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT if down and mouse_button == MOUSE_BUTTON_LEFT else 0
		_push(mb)

func _key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = down
		_push(key)
