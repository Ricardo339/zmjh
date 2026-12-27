## 在隔离工程中新建临时角色，复现寻梦阁的鼠标漏点和误互动。不读写存档。
extends SceneTree

func _wait(n: int = 3) -> void:
	for i in n:
		await process_frame

func _open_room():
	await _wait()
	var game = root.get_node("Game")
	var ui = load("res://scripts/ui/mobile_ui.gd")
	ui.active = "--mobile" in OS.get_cmdline_user_args()
	ui.phone = ui.active
	game.settings.zoom = 2
	if ui.active:
		game.settings.touch_move_mode = 1
	game.apply_new_game({
		"name": "点选测试", "sex": "男性", "hero_kind": "标准", "mode": "普通",
		"difficulty": "少侠", "awaken_hp": "加201", "mp_type": "调和", "iq": 60,
		"special_skill": "", "week": 1, "clear_count": 0, "best_difficulty": "暂无",
	})
	change_scene_to_file("res://scenes/explore.tscn")
	await _wait(6)
	var scene = current_scene
	for i in 180:
		var gp = scene._gameplay
		if gp == null:
			break
		if gp.dialogue != null and gp.dialogue.is_open():
			gp.advance_dialogue()
		elif gp.choice != null and gp.choice.is_open():
			gp.choice.picked.emit(1)
		elif not gp.is_busy():
			break
		await _wait(4)
	await _wait(6)
	return scene

var failed := 0
var checks := 0
var seen: Array[int] = []
var was_running := false

## event_executed 只在部分对白结算分支发出。直接记录实际脚本启动，并检查水盆的恢复效果。
func _capture_event() -> void:
	var gp = current_scene._gameplay
	if gp.is_busy() and not was_running:
		seen.append(int(gp.runner.summary().event_id))
	was_running = gp.is_busy()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error("FAIL " + label)
	else:
		print("PASS ", label)

func _point(cell: Vector2i, offset := Vector2(0, -9)) -> Vector2:
	var m = current_scene.map_view
	return m.get_global_transform_with_canvas() * (m.cell_anchor(cell.x, cell.y) + offset * m.S)

func _hover(pos: Vector2) -> void:
	# 图形测试在屏幕外的窗口运行。下一帧前操作系统会发出 mouse_exited，
	# 因此在同帧刷新悬停并发送第二次移动，读取 Godot 实际应用的系统光标。
	var event := InputEventMouseMotion.new()
	event.position = pos
	event.global_position = pos
	root.push_input(event, true)
	current_scene._update_map_cursor()
	root.push_input(event, true)

func _click(pos: Vector2) -> void:
	root.get_node("Game").controls._click(pos)

func _finish_dialogue(scene) -> void:
	for i in 60:
		var gp = scene._gameplay
		if gp.dialogue != null and gp.dialogue.is_open():
			gp.advance_dialogue()
		elif gp.choice != null and gp.choice.is_open():
			gp.choice.picked.emit(0)
		elif not gp.is_busy():
			break
		await _wait(4)
	await _wait(6)

func _initialize() -> void:
	var scene = await _open_room()
	var game = root.get_node("Game")
	var mobile: bool = "--mobile" in OS.get_cmdline_user_args()
	var m = scene.map_view
	const BASIN := Vector2i(7, 30)
	const NPC := Vector2i(8, 27)
	const BODY := Vector2(0, -28)
	var start := Vector2i(9, 31)
	_check(game.current_submap_id == "70" and m.player_cell == start and not scene._is_dialogue_open(), "start in room 70")
	_check(scene._event_at(BASIN).get("event1") == 9900 and scene._event_at(NPC).get("event1") == 690, "opening installed the basin and Shuang'er")
	process_frame.connect(_capture_event)
	for cell in [Vector2i(8, 30), Vector2i(8, 31), Vector2i(9, 30)]:
		for offset in [Vector2(0, -9), Vector2(0, -15), Vector2(-10, -9), Vector2(10, -9)]:
			var pos := _point(cell, offset)
			_click(pos)
			_check(not scene._path.is_empty() and scene._path.back() == cell and scene._pending_click.is_empty(), "floor %s offset %s" % [cell, offset])
			scene._cancel_route()
	if not mobile:
		_hover(_point(BASIN, BODY))
		_check(scene._hand_cursor, "hand on basin")
		_hover(_point(NPC, BODY))
		_check(scene._hand_cursor, "hand on NPC")
		if DisplayServer.get_name() != "headless":
			_check(Input.get_current_cursor_shape() == Input.CURSOR_POINTING_HAND, "system pointing hand")
		_hover(_point(Vector2i(8, 31)))
		_check(not scene._hand_cursor, "no hand over floor")
		if DisplayServer.get_name() != "headless":
			_check(Input.get_current_cursor_shape() == Input.CURSOR_ARROW, "system arrow")
		_hover(_point(BASIN, Vector2(-7.5, -46.5)))
		_check(not scene._hand_cursor, "transparent corner does not steal the pointer")
		_hover(_point(NPC, BODY))
		scene._open_system()
		await _wait()
		_check(not scene._hand_cursor, "modal restores pointer")
		scene._close_system()
		await _wait()
	_click(_point(NPC, BODY))
	_check(scene._pending_click.get("slot") == 2 and not scene._path.is_empty() and not scene._is_dialogue_open(), "target the visible body and queue approach")
	scene.pad_button(JOY_BUTTON_B)
	_check(scene._pending_click.is_empty() and scene._path.is_empty(), "cancel drops interaction")
	scene._request_path_at(_point(NPC, BODY), false)
	_check(scene._pending_click.is_empty(), "drag across NPC does not interact")
	scene._cancel_route()
	scene.camera.zoom = Vector2(1.15, 1.15)
	await _wait()
	_click(_point(NPC, BODY))
	_check(scene._pending_click.get("slot") == 2, "camera zoom keeps NPC aligned")
	scene._open_system()
	_check(scene._pending_click.is_empty() and scene._path.is_empty(), "opening menu cancels the route")
	scene._close_system()
	scene.camera.zoom = Vector2.ONE
	await _wait()
	_click(_point(NPC, BODY))
	await _wait(3)
	Input.action_press("move_left")
	await _wait(2)
	Input.action_release("move_left")
	await _wait(14)
	_check(scene._pending_click.is_empty() and seen.is_empty() and m.player_cell != Vector2i(8, 28), "manual movement cancels NPC approach")
	m.place_player(start, m.cell_anchor(start.x, start.y))
	await _wait()
	_click(_point(NPC, BODY))
	await _wait(4)
	game.event_ctx.set_d(70, 2, 2, 9900)
	await _wait(36)
	_check(scene._pending_click.is_empty() and seen.is_empty() and m.player_cell == Vector2i(8, 28), "replaced event cannot fire on arrival")
	game.event_ctx.set_d(70, 2, 2, 690)
	m.place_player(start, m.cell_anchor(start.x, start.y))
	await _wait(4)
	_click(_point(NPC, BODY))
	await _wait(3)
	_click(_point(Vector2i(8, 31)))
	await _wait(30)
	_check(m.player_cell == Vector2i(8, 31) and scene._pending_click.is_empty() and seen.is_empty(), "mid-step click redirects to basin-side floor")
	game.event_ctx.set_attrib(0, "生命", 10)
	game.event_ctx.set_attrib(0, "生命最大值", 620)
	_click(_point(BASIN, BODY))
	await _wait(24)
	print("Basin ", m.player_cell, " dir ", m.player_dir, " slot ", game.event_ctx.cur_event, " seen ", seen)
	_check(m.player_cell == Vector2i(8, 30) and m.player_dir == 2 and game.event_ctx.cur_event == 82, "approach basin, face it and activate slot 82")
	_check(scene._pending_click.is_empty() and not scene._hand_cursor, "interaction consumes the click")
	await _finish_dialogue(scene)
	_check(seen == [9900], "one activation of event 9900")
	_check(game.event_ctx.attrib(0, "生命") == 620, "basin restored HP")
	game.event_ctx.set_attrib(0, "生命", 10)
	_click(_point(BASIN, BODY))
	await _wait(4)
	_check(not scene._step_active and m.player_cell == Vector2i(8, 30) and game.event_ctx.cur_event == 82, "adjacent interaction without extra steps")
	await _finish_dialogue(scene)
	_check(seen == [9900, 9900], "adjacent click fires exactly once")
	_check(game.event_ctx.attrib(0, "生命") == 620, "adjacent interaction restored HP")
	_click(_point(NPC, BODY))
	await _wait(42)
	print("NPC ", m.player_cell, " dir ", m.player_dir, " slot ", game.event_ctx.cur_event, " seen ", seen)
	_check(m.player_cell == Vector2i(8, 28) and m.player_dir == 0 and game.event_ctx.cur_event == 2, "walk to Shuang'er and interact with her")
	_check(scene._pending_click.is_empty() and (scene._is_dialogue_open() or seen.has(690)), "NPC event started")
	process_frame.disconnect(_capture_event)
	print("Map checks %d, failures %d" % [checks, failed])
	quit(1 if failed else 0)
