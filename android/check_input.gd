## 仅供隔离工程运行。注入标准 Godot 手柄事件与多指触摸，不依赖专用硬件。
extends SceneTree

var failed := 0
var checks := 0

func _check(ok: bool, detail: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error("FAIL " + detail)
	else:
		print("PASS ", detail)

func _wait(n: int = 5) -> void:
	for i in n:
		await process_frame

func _button(index: int, down: bool = true) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 6
	event.button_index = index
	event.pressed = down
	root.push_input(event, true)

func _tap(index: int) -> void:
	_button(index)
	_button(index, false)

func _axis(index: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 6
	event.axis = index
	event.axis_value = value
	root.push_input(event, true)

## 子窗口的内建 ui_* 动作还会检查 Input 的即时状态。
func _popup_tap(index: int) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = 6
		event.button_index = index
		event.pressed = down
		Input.parse_input_event(event)
		await _wait(3)
	await _wait(10)

func _finger(index: int, point: Vector2, down: bool) -> void:
	var t := InputEventScreenTouch.new()
	t.index = index
	t.position = point
	t.pressed = down
	root.push_input(t, true)

## 检查每一步和人物朝向。只看按下时是否走动，测不出连续走路时来回转身。
func _check_walk_directions(map, game) -> void:
	var mv = map.map_view
	var origin := Vector2i(-1, -1)
	for x in range(345, 381):
		for y in range(223, 252):
			var clear := true
			for dx in range(-4, 5):
				for dy in range(-4, 5):
					if not mv.can_walk(x + dx, y + dy) or map._entrance_scene_at(x + dx, y + dy) >= 0:
						clear = false
						break
				if not clear:
					break
			if clear:
				origin = Vector2i(x, y)
				break
		if origin.x >= 0:
			break
	_check(origin.x >= 0, "walkable field for direction tests")
	if origin.x < 0:
		return
	var old_kind: int = game.settings.walk_kind
	game.settings.walk_kind = 0
	var buttons := [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_DOWN]
	for i in buttons.size():
		var d: Dictionary = map.DIRS[i]
		mv.place_player(origin, mv.cell_anchor(origin.x, origin.y))
		var path := []
		var faces := []
		_button(buttons[i])
		map._update_walk(0.0)
		for step in 4:
			faces.append(mv.player_dir)
			if step == 3:
				_button(buttons[i], false)
			map._update_walk(map.WALK_TIME)
			path.append(mv.player_cell - origin)
		var delta: Vector2i = d.delta
		print("TRACE ", d.action, " ", path, " faces ", faces)
		_check(path == [delta, delta * 2, delta * 3, delta * 4] and faces == [i, i, i, i] and not map._step_active, "held d-pad matches " + d.action)
	mv.place_player(origin, mv.cell_anchor(origin.x, origin.y))
	game.settings.walk_kind = 1
	_button(JOY_BUTTON_DPAD_RIGHT)
	map._update_walk(0.0)
	map._update_walk(map.WALK_TIME)
	map._update_walk(map.WALK_TIME)
	_button(JOY_BUTTON_DPAD_RIGHT, false)
	map._update_walk(map.WALK_TIME)
	_check(mv.player_cell == origin + Vector2i.RIGHT and not map._step_active, "single-step mode holds at one cell")
	_tap(JOY_BUTTON_DPAD_DOWN)
	map._update_walk(0.0)
	map._update_walk(map.WALK_TIME)
	_check(mv.player_cell == origin + Vector2i(1, 1) and not map._step_active, "short press walks exactly once")
	game.settings.walk_kind = 0
	mv.place_player(origin, mv.cell_anchor(origin.x, origin.y))
	_button(JOY_BUTTON_DPAD_UP)
	map._update_walk(0.0)
	_button(JOY_BUTTON_DPAD_RIGHT)
	map._update_walk(map.WALK_TIME)
	_check(mv.player_dir == 1 and map._step_target == origin + Vector2i(1, -1), "roll to last pressed direction at next cell")
	_button(JOY_BUTTON_DPAD_RIGHT, false)
	map._update_walk(map.WALK_TIME)
	_button(JOY_BUTTON_DPAD_UP, false)
	map._update_walk(map.WALK_TIME)
	_check(mv.player_cell == origin + Vector2i(1, -2) and mv.player_dir == 0, "resume remaining direction on release")
	mv.place_player(origin, mv.cell_anchor(origin.x, origin.y))
	_axis(JOY_AXIS_LEFT_X, 0.9)
	map._update_walk(0.0)
	map._update_walk(map.WALK_TIME)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	map._update_walk(map.WALK_TIME)
	_check(mv.player_cell == origin + Vector2i(1, -1), "analogue right keeps screen-right travel")
	_axis(JOY_AXIS_LEFT_X, 0.7)
	_axis(JOY_AXIS_LEFT_Y, -0.7)
	map._update_walk(0.0)
	map._update_walk(map.WALK_TIME)
	_axis(JOY_AXIS_LEFT_X, 0.0)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	map._update_walk(map.WALK_TIME)
	_check(mv.player_cell == origin + Vector2i(1, -3) and mv.player_dir == 0, "analogue north-east follows a single grid edge")
	_button(JOY_BUTTON_DPAD_LEFT)
	game.controls._connection_changed(6, false)
	map._update_walk(0.0)
	_check(not map._step_active, "disconnect clears held direction and buffered tap")
	# 上方有墙、左侧能走。十字键不能像摇杆那样沿墙自动改向。
	var wall := Vector2i(-1, -1)
	for x in range(345, 381):
		for y in range(223, 252):
			if mv.can_walk(x, y) and not mv.can_walk(x, y - 1) and mv.can_walk(x - 1, y) and map._entrance_scene_at(x, y - 1) < 0:
				wall = Vector2i(x, y)
				break
		if wall.x >= 0:
			break
	if wall.x >= 0:
		mv.place_player(wall, mv.cell_anchor(wall.x, wall.y))
		_button(JOY_BUTTON_DPAD_UP)
		for frame in 6:
			map._update_walk(0.016)
		_button(JOY_BUTTON_DPAD_UP, false)
	_check(wall.x >= 0 and mv.player_cell == wall and mv.player_dir == 0 and not map._step_active, "blocked d-pad holds facing without side steps")
	game.settings.walk_kind = old_kind
	game.controls._reset()

func _initialize() -> void:
	await _wait()
	var game = root.get_node("Game")
	var controls = game.controls
	var ui = load("res://scripts/ui/mobile_ui.gd")
	ui.active = "--mobile" in OS.get_cmdline_user_args()
	ui.phone = ui.active
	change_scene_to_file("res://scenes/main_menu.tscn")
	await _wait(24)
	_tap(JOY_BUTTON_DPAD_DOWN)
	await _wait()
	_check(is_instance_valid(controls._focus), "menu focus")
	_tap(JOY_BUTTON_A)
	await _wait(46)
	_check(current_scene.has_method("_on_start"), "A selects new game")
	if current_scene.has_method("_on_start"):
		_tap(JOY_BUTTON_B)
		await _wait(48)
		_check(current_scene.has_method("_on_new_game"), "B returns to title")
	_axis(JOY_AXIS_RIGHT_X, 0.85)
	await _wait(4)
	_check(controls._pointer and controls._cursor.x > 0, "right stick pointer")
	_axis(JOY_AXIS_RIGHT_X, 0.0)
	controls._reset()
	game.pending_opening_event = 0
	game.current_submap_id = ""
	change_scene_to_file("res://scenes/explore.tscn")
	await _wait(12)
	var map = current_scene
	var mv = map.map_view
	_check_walk_directions(map, game)
	var start := Vector2i(357, 235)
	for x in range(357, 377):
		for y in range(228, 247):
			if mv.can_walk(x, y) and mv.can_walk(x + 1, y) and mv.can_walk(x + 2, y) and mv.can_walk(x + 1, y - 1) and mv.can_walk(x + 2, y - 1) and map._find_building_entrance(Vector2i(x + 2, y - 1)).kind == "none" and map._find_building_entrance(Vector2i(x + 1, y)).kind == "none":
				start = Vector2i(x, y)
				break
		if start.x == x and x > 357:
			break
	mv.place_player(start, mv.cell_anchor(start.x, start.y))
	map.camera.position = mv.player_world
	map.camera.force_update_scroll()
	await _wait()
	_axis(JOY_AXIS_LEFT_X, 0.2)
	_check(controls.move_axis.is_zero_approx(), "dead zone")
	_button(JOY_BUTTON_DPAD_RIGHT)
	await _wait(3)
	_check(map._step_active or mv.player_cell != start, "d-pad starts walking")
	_button(JOY_BUTTON_DPAD_RIGHT, false)
	await _wait(30)
	_check(not map._step_active and controls.move_axis.is_zero_approx(), "release stops walking")
	_axis(JOY_AXIS_LEFT_X, 0.8)
	controls._connection_changed(6, false)
	_check(controls.move_axis.is_zero_approx() and not controls.pad_active, "disconnect releases movement")
	_tap(JOY_BUTTON_X)
	await _wait()
	_check(map.status_panel.visible, "X opens star chart")
	_tap(JOY_BUTTON_RIGHT_SHOULDER)
	await _wait()
	_check(map.status_panel.current_tab == "attr", "RB switches to attributes")
	var readable := 0
	for rtl in map.status_panel.find_children("*", "RichTextLabel", true, false):
		if rtl.is_visible_in_tree() and rtl.fit_content and not rtl.scroll_active:
			readable += 1
			if ui.active:
				_check(not rtl.selection_enabled and rtl.mouse_filter == Control.MOUSE_FILTER_IGNORE, "text passes scroll")
			else:
				_check(rtl.selection_enabled and rtl.mouse_filter == Control.MOUSE_FILTER_PASS, "text passes scroll")
	_check(readable >= 1, "attribute text rendered")
	_tap(JOY_BUTTON_B)
	await _wait()
	_check(not map.status_panel.visible, "B closes star chart")
	_tap(JOY_BUTTON_START)
	await _wait()
	_check(map._system_panel.visible, "Start opens system")
	_tap(JOY_BUTTON_B)
	await _wait()
	_check(not map._system_panel.visible, "B closes system")
	_tap(JOY_BUTTON_Y)
	await _wait()
	_check(map.status_panel.visible and map.status_panel.current_tab == "bag", "Y opens the bag")
	_tap(JOY_BUTTON_B)
	await _wait()
	var choice = map._gameplay.choice
	choice.choose({"items": ["甲", "乙", "丙"], "allow_cancel": true})
	await _wait()
	var before: Vector2i = mv.player_cell
	_tap(JOY_BUTTON_DPAD_DOWN)
	await _wait()
	_check(choice._index == 1 and mv.player_cell == before and controls.move_axis == Vector2.ZERO, "dialogue navigation stays in the menu")
	_tap(JOY_BUTTON_A)
	await _wait()
	_check(not choice.is_open(), "A accepts dialogue choice")
	controls._reset()
	await _wait()
	if ui.active:
		game.settings.touch_move_mode = 0
		map._sync_touch_mode()
		await _wait(2)
		var stick = map._stick
		_check(stick.visible, "joystick mode shows virtual stick")
		var c: Vector2 = stick.global_position + stick.size * 0.5
		_finger(2, c + Vector2(75, 0), true)
		_finger(3, c - Vector2(80, 0), true)
		_finger(3, c, false)
		_check(stick.axis.x > 0.9, "second finger does not take stick")
		await _wait(3)
		_finger(2, c, false)
		_check(stick.axis == Vector2.ZERO, "touch release clears stick")
		await _wait(20)
		# 模式 0（虚拟摇杆）：点选地图绝不触发自动寻路
		var map_pt: Vector2 = mv.get_global_transform_with_canvas() * mv.ground_center(start + Vector2i(2, -1))
		game.controls._click(map_pt)
		_check(map._path.is_empty(), "joystick-only mode blocks accidental map tap pathing")
		# 切到模式 1（点击寻路）：隐藏摇杆，轻点地图正常寻路，滑动不误触发
		game.settings.touch_move_mode = 1
		map._sync_touch_mode()
		await _wait(2)
		_check(not stick.visible, "tap-to-walk mode hides virtual stick")
		# 滑动超过阈值不触发寻路
		var dp := InputEventMouseButton.new()
		dp.button_index = MOUSE_BUTTON_LEFT; dp.pressed = true; dp.position = map_pt
		map._unhandled_input(dp)
		var dm := InputEventMouseMotion.new()
		dm.position = map_pt + Vector2(45, 0); dm.button_mask = MOUSE_BUTTON_MASK_LEFT
		map._unhandled_input(dm)
		var du := InputEventMouseButton.new()
		du.button_index = MOUSE_BUTTON_LEFT; du.pressed = false; du.position = map_pt + Vector2(45, 0)
		map._unhandled_input(du)
		_check(map._path.is_empty(), "mobile drag swipe does not trigger auto-path")
		# 模式 2（双模共存）：摇杆保护区内点选绝不触发地图寻路
		game.settings.touch_move_mode = 2
		map._sync_touch_mode()
		await _wait(2)
		_check(stick.visible, "hybrid mode shows virtual stick")
		var near_stick: Vector2 = stick.global_position + Vector2(stick.size.x + 28, stick.size.y * 0.5)
		game.controls._click(near_stick)
		_check(map._path.is_empty(), "hybrid mode blocks clicks inside stick guard zone")
		# 恢复默认模式 0
		game.settings.touch_move_mode = 0
		map._sync_touch_mode()
		await _wait(5)
	mv.place_player(start, mv.cell_anchor(start.x, start.y))
	map.camera.position = mv.player_world
	map.camera.zoom = Vector2(1.1, 1.1)
	map.camera.force_update_scroll()
	map._path.clear()
	var first := start + Vector2i(1, 0)
	var target := start + Vector2i(2, -1)
	_check(map._try_step(1, Vector2i.RIGHT), "begin first step")
	map._update_walk(0.02)
	var hit: Vector2 = mv.get_global_transform_with_canvas() * mv.ground_center(target)
	map._request_path_at(hit)
	_check(map._path.size() == 2 and map._path.back() == target and map._path[0] != first, "replan from in-flight destination")
	await _wait(65)
	_check(mv.player_cell == target, "arrived at second tap")
	var route: Array = map._route_to_any(start, [Vector2i(-1, -1), target, first])
	_check(route.size() == 1 and route.front() == first, "nearest reachable approach to a blocked target")
	map._request_path_at(Vector2(-80000, -80000))
	_check(map._path.is_empty(), "outside map safely rejected")
	change_scene_to_file("res://scenes/battle.tscn")
	await _wait()
	var fight = current_scene
	fight.set_process(false)
	fight._mode = "move"
	fight._over = false
	fight._hover_cell = Vector2i(25, 25)
	_tap(JOY_BUTTON_DPAD_RIGHT)
	await _wait()
	_check(fight._hover_cell == Vector2i(26, 25), "battle grid d-pad")
	_tap(JOY_BUTTON_B)
	_check(fight._mode == "idle", "battle cancel")
	fight._mode = "move"
	var popup = fight._battle_popup()
	fight.add_child(popup)
	popup.add_item("第一式", 1)
	popup.add_item("第二式", 2)
	var picked := []
	popup.id_pressed.connect(func(id): picked.append(id))
	popup.popup_centered()
	await _wait(16)
	await _popup_tap(JOY_BUTTON_DPAD_DOWN)
	_check(popup.get_focused_item() == 0, "subwindow d-pad focus")
	await _popup_tap(JOY_BUTTON_A)
	_check(not popup.visible and picked == [1] and fight._mode == "move", "A selects a popup item without passing through")
	popup.popup_centered()
	await _wait(16)
	await _popup_tap(JOY_BUTTON_B)
	_check(not popup.visible and picked == [1] and fight._mode == "move", "B dismisses popup without cancelling grid")
	popup.queue_free()
	controls._reset()
	if ui.active:
		fight._mode = "move"
		fight._hover_cell = Vector2i(25, 25)
		fight._update_touch_grid(0.016)
		await _wait()
		var joystick = fight._touch_stick
		_check(joystick.visible and fight._touch_confirm.visible, "battle controls appear for grid")
		_finger(1, joystick.global_position + joystick.size * 0.5 + Vector2(60, -50), true)
		fight._update_touch_grid(0.016)
		_check(fight._hover_cell == Vector2i(25, 24), "battle touch stick aims north-east")
		_finger(1, Vector2.ZERO, false)
		_tap(JOY_BUTTON_B)
		fight._update_touch_grid(0.016)
		_check(not joystick.visible and not fight._touch_confirm.visible, "battle controls hidden on cancel")
		controls._reset()
	root.get_node("AudioManager").stop_bgm()
	await _wait(40)
	print("Controller checks ", checks, ", failures ", failed)
	quit(0 if failed == 0 else 1)
