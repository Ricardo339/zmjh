## Run with --headless --path <staging> --script <absolute path to this file>.
extends SceneTree

var failures := 0
var checked := 0
var is_desktop := false

func _initialize() -> void:
	await process_frame
	var mobile = load("res://scripts/ui/mobile_ui.gd")
	var game := root.get_node("Game")
	is_desktop = "--desktop" in OS.get_cmdline_user_args()
	var sizes := [Vector2i(1600, 900)] if is_desktop else [Vector2i(2000, 900), Vector2i(1600, 900), Vector2i(1600, 1200), Vector2i(1600, 1000)]
	for viewport_size in sizes:
		mobile.active = not is_desktop
		mobile.phone = viewport_size.y <= 900
		var vp := SubViewport.new()
		vp.size = viewport_size
		root.add_child(vp)
		for scene in ["main_menu", "new_game", "settings_panel", "status_panel"]:
			var panel = load("res://scenes/" + scene + ".tscn").instantiate()
			vp.add_child(panel)
			panel.show()
			if scene == "status_panel":
				panel.setup(game.state)
				for tab in ["equip", "attr", "bag", "kungfu"]:
					panel.switch_tab(tab)
					await _check(panel, vp, tab)
					if not is_desktop:
						var label: Label = panel._who_title
						var width := label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
						if label.text.is_empty() or width > label.size.x:
							_fail("星盘顶部数值截断 %s %s" % [viewport_size, label.text])
			else:
				await _check(panel, vp, scene)
			if scene == "new_game":
				panel._choice_buttons.hero[1].pressed.emit()
				await _check(panel, vp, "clone")
				if not panel._start_btn.is_visible_in_tree() or panel._sex_row.visible:
					_fail("畅想入口或性别栏状态不正确")
			panel.queue_free()
			await process_frame
		for name in ["save_load_panel", "boss_rush_panel"]:
			var panel = load("res://scripts/ui/" + name + ".gd").new()
			vp.add_child(panel)
			panel.open()
			await _check(panel, vp, name)
			panel.queue_free()
			await process_frame
		var battle = load("res://scenes/battle.tscn").instantiate()
		if not battle.has_method("_build_ui"):
			_fail("战斗脚本未能加载")
			quit(1)
			return
		vp.add_child(battle)
		battle.set_process(false)
		battle._menu_panel.show()
		await _check(battle._ui_root, vp, "battle")
		if not is_desktop and battle._menu_panel.get_global_rect().intersects(battle._status_card.get_global_rect()):
			_fail("战斗指令栏挤入人物卡区域")
		if not is_desktop and battle._rogue_hud_row.get_global_rect().intersects(battle._cast_report_button.get_global_rect()):
			_fail("天气标签遮挡战报")
		if is_desktop != (battle._menu_panel.get_child(0) is HBoxContainer):
			_fail("战斗指令排布与平台不符")
		vp.queue_free()
		await process_frame
	root.get_node("AudioManager").stop_bgm()
	await create_timer(0.5).timeout
	print("%s layout: %d screens, %d failures" % ["Desktop" if is_desktop else "Android", checked, failures])
	quit(0 if failures == 0 and checked == sizes.size() * 11 else 1)

func _fail(message: String) -> void:
	failures += 1
	push_error(message)

func _check(panel: Control, vp: SubViewport, name: String) -> void:
	for i in 4:
		await process_frame
	var bounds := Rect2(Vector2.ZERO, vp.size).grow(1.0)
	var visible_buttons := 0
	for c in panel.find_children("*", "Control", true, false):
		if not c.is_visible_in_tree() or not (c is Button or c is LineEdit or c is ScrollContainer):
			continue
		if c is Button:
			visible_buttons += 1
		var parent: Node = c.get_parent()
		var scrollable := false
		while parent != panel and parent != null:
			if parent is ScrollContainer:
				scrollable = true
				break
			parent = parent.get_parent()
		if not scrollable and not bounds.encloses(c.get_global_rect()):
			_fail("%s %s outside %s at %s (%s)" % [name, panel.get_path_to(c), vp.size, c.get_global_rect(), c.text if c is Button else ""])
		if c is ScrollContainer and c.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
			for box in c.get_children():
				if box is Control and box.size.x > c.size.x + 1:
					_fail("%s at %s: %s content %.0f > %.0f" % [name, vp.size, panel.get_path_to(c), box.size.x, c.size.x])
	if visible_buttons == 0:
		_fail("%s: no buttons" % name)
	checked += 1
	print("CHECK ", vp.size, " ", name, " buttons=", visible_buttons)
