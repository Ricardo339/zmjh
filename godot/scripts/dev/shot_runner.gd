## 开发用截图自检流程（仅在命令行带 --shots 时启用，不影响正常游玩）
## 顺序：主菜单 → 探索（站立）→ 移动后 → 状态界面；截图输出到 docs/shots/。
extends Node

const SHOT_DIR := "G:/jinyong/逐梦江湖行-重制版/docs/shots"

var _enabled := false

func _ready() -> void:
	_enabled = "--shots" in OS.get_cmdline_args()
	if _enabled:
		DirAccess.make_dir_recursive_absolute(SHOT_DIR)
		call_deferred("_run")

func _run() -> void:
	# 1. 主菜单
	await get_tree().create_timer(0.9).timeout
	await _capture("01_main_menu")
	var menu := get_tree().current_scene

	# 1b. 设置面板（主/音乐/音效三档音量 + 贴图精度）
	if menu and menu.has_method("_on_settings"):
		menu._on_settings()
		await get_tree().create_timer(0.4).timeout
		await _capture("08_settings")

	# 1c. 播放 OP（VideoStreamPlayer；Ogg Theora）
	if menu and menu.has_method("_on_play_op"):
		menu._on_play_op()
		await get_tree().create_timer(0.6).timeout
		await _capture("07_op")
		if menu.has_method("_close_video"):
			menu._close_video()

	# 2. 进入探索场景
	Game.change_scene("res://scenes/explore.tscn")
	await get_tree().create_timer(1.6).timeout
	var explore := get_tree().current_scene
	_debug_dump(explore)
	await _capture("02_explore_idle")

	# 2b. 同机位 1× 原始 / 4× 现代化对比截图（契约 §2.7）
	if explore and explore.has_method("_apply_precision"):
		Game.settings.precision = "hd"
		explore._apply_precision()
		await get_tree().create_timer(0.3).timeout
		await _capture("compare_tile_4x")
		Game.settings.precision = "1x"
		explore._apply_precision()
		await get_tree().create_timer(0.3).timeout
		await _capture("compare_tile_1x")
		Game.settings.precision = "hd"
		explore._apply_precision()
		await get_tree().create_timer(0.2).timeout

	# 3. 程序化走几步（右、上、右），验证移动 / 相机跟随 / 行走动画
	if explore and explore.has_method("_try_step"):
		explore._try_step(1, Vector2i(1, 0))
		await get_tree().create_timer(0.35).timeout
		explore._try_step(0, Vector2i(0, -1))
		await get_tree().create_timer(0.35).timeout
		explore._try_step(1, Vector2i(1, 0))
		await get_tree().create_timer(0.35).timeout
	await _capture("03_explore_walk")

	# 4. 探测不可通行格（越界），打印结果作为阻挡证据
	if explore and explore.has_method("map_view"):
		var mv = explore.map_view
		print("[probe] start=", mv.player_cell, " can_walk(-1,240)=", mv.can_walk(-1, 240),
			" can_walk(240,240)=", mv.can_walk(240, 240))

	# 内容表计数自检
	print("[content] items=", ContentDB.get_items().size(), " skills=", ContentDB.get_skills().size(),
		" roles=", ContentDB.get_roles().size(), " maps=", ContentDB.get_maps().size(),
		" scenes=", ContentDB.get_scenes().size(),
		" scripts=", ContentDB.get_scripts().size(), " script_entries=", ContentDB.get_script_entries().size(),
		" stories=", ContentDB.get_stories().size(), " triggers=", ContentDB.get_triggers().size())
	var hero := ContentDB.get_hero()
	if not hero.is_empty():
		var hattr: Dictionary = hero.get("attrs", {})
		print("[probe] hero=", ContentDB.display(hero.get("name", "")), " title=", ContentDB.display(hero.get("title", "")),
			" level=", hero.get("level", 0), " head=", hero.get("head_id", ""),
			" hp=", hattr.get("生命", 0), " mp=", hattr.get("内力", 0),
			" 攻防轻=", hattr.get("攻防轻", []), " 资质=", hattr.get("资质", 0),
			" skills=", hero.get("skills", []), " inventory=", ContentDB.get_inventory().size())

	# 5. 打开状态界面
	if explore and explore.has_method("_toggle_status"):
		explore._toggle_status()
		await get_tree().create_timer(0.4).timeout
		print("[debug] status visible=", explore.status_panel.visible)
		# 遍历各页签，确认真实数据下不崩、列表可滚动
		for tab in ["equip", "attr", "kungfu", "bag", "story", "beats"]:
			explore.status_panel.switch_tab(tab)
			await get_tree().create_timer(0.25).timeout
			var mp = explore.status_panel._middle
			var rt = explore.status_panel._right
			var ms = mp.get_child(0)
			var rs = rt.get_child(0)
			var mv = ms.get_child(0) as Container if ms else null
			var rv = rs.get_child(0) as Container if rs else null
			print("[debug] tab=", tab, " middle_rows=", mv.get_child_count() if mv else -1,
				" right_rows=", rv.get_child_count() if rv else -1)
		explore.status_panel.switch_tab("bag")
		await get_tree().create_timer(0.25).timeout
		await _capture("13_bag")
		explore.status_panel.switch_tab("kungfu")
		await get_tree().create_timer(0.25).timeout
		await _capture("14_kungfu")
		await _capture("05_story")
		explore.status_panel.switch_tab("beats")
		await get_tree().create_timer(0.3).timeout
		await _capture("12_beats")
		explore.status_panel.switch_tab("equip")
		await get_tree().create_timer(0.3).timeout
		_debug_dump(explore.status_panel)
	await _capture("04_status")

	# 5b. 马车（传送）面板：列出 131 个子地图场景
	if explore and explore.has_method("_toggle_transport"):
		if explore.status_panel.visible:
			explore._toggle_status()
			await get_tree().create_timer(0.2).timeout
		explore._toggle_transport()
		await get_tree().create_timer(0.4).timeout
		await _capture("09_transport")

	# 5c. 进入子地图 0（胡斐居），核验落点 = entrance(26,54)，截图内景与事件槽标记
	var ev0 := ContentDB.get_events("0")
	print("[content] scenes=", ContentDB.get_scenes().size(), " events(sub0)=", ev0.size())
	Game.current_submap_id = "0"
	Game.change_scene("res://scenes/explore.tscn")
	await get_tree().create_timer(1.4).timeout
	var sub := get_tree().current_scene
	var ent0: Dictionary = ContentDB.get_scene("0").get("entrance", {})
	print("[probe] sub0 name=", ContentDB.get_scene("0").get("name", ""),
		" cell=", sub.map_view.player_cell, " entrance=", ent0,
		" match=", sub.map_view.player_cell == Vector2i(int(ent0.get("x", -1)), int(ent0.get("y", -1))))
	# 把镜头挪到首个可交互槽位，便于截图核验标记（正常游玩跟随玩家）
	var shot_slot: Vector2i = sub.map_view.player_cell
	for e in ContentDB.get_events("0"):
		if MapView._event_kind(e) != "":
			shot_slot = Vector2i(int(e["x"]), int(e["y"]))
			break
	sub.map_view.player_cell = shot_slot
	sub.map_view.player_world = sub.map_view.cell_anchor(shot_slot.x, shot_slot.y)
	sub.camera.global_position = sub.map_view.player_world
	sub.map_view.queue_redraw()
	sub._refresh_hud()
	# 相机位置平滑需要时间，等其落定后再截内景，避免拍到空白视口
	await get_tree().create_timer(0.5).timeout
	sub.camera.global_position = sub.map_view.player_world
	await _capture("10_submap")

	# 5d. 找一条主动 / 物品 / 经过槽，打开事件信息面板（不执行脚本）
	if sub and sub.event_panel:
		var picked: Dictionary = {}
		for e in ContentDB.get_events("0"):
			if MapView._event_kind(e) != "":
				picked = e
				break
		if not picked.is_empty():
			await sub.event_panel.setup(picked, sub._current_scene_name())
			sub.event_panel.show()
			await get_tree().create_timer(0.4).timeout
			await _capture("11_event_panel")

	# 5c2. 出口往返探针：走到出口点 → 回主地图并落 main_map_exit。
	var s0 := ContentDB.get_scene("0")
	var exits0: Array = s0.get("exits", [])
	if not exits0.is_empty():
		var pt0: Dictionary = exits0[0]
		var exit_cell := Vector2i(int(pt0.get("x", -1)), int(pt0.get("y", -1)))
		sub.map_view.player_cell = exit_cell
		sub.map_view.player_world = sub.map_view.cell_anchor(exit_cell.x, exit_cell.y)
		sub._check_exit()
		await get_tree().create_timer(0.9).timeout
		var back := get_tree().current_scene
		print("[probe] exit_cell=", exit_cell, " jump_submap=", s0.get("jump_submap"),
			" after_submap=", Game.current_submap_id, " land_cell=", back.map_view.player_cell,
			" main_map_exit=", s0.get("main_map_exit"),
			" back_main=", back.map_view.data.map_rel == "maps/main/map.json",
			" land_match=", back.map_view.player_cell == Vector2i(int(s0.get("main_map_exit", {}).get("x", -1)), int(s0.get("main_map_exit", {}).get("y", -1))))

	# 5c3. 关联子地图跳转探针：场景 11 → 13（jump_submap）。落点按 kys-cpp 规则：
	# 原场景有主地图入口 → 目标 entrance，否则 → 目标 jump_return（缺失回退 entrance）。
	var sj11 := ContentDB.get_scene("11")
	if String(sj11.get("jump_submap", "")) != "":
		Game.current_submap_id = "11"
		Game.pending_submap_pos = Vector2i(-1, -1)
		Game.change_scene("res://scenes/explore.tscn")
		await get_tree().create_timer(1.2).timeout
		var j11 := get_tree().current_scene
		var jpt = sj11.get("jump_portal", null)
		if jpt is Dictionary:
			var jcell := Vector2i(int(jpt.get("x", -1)), int(jpt.get("y", -1)))
			j11.map_view.player_cell = jcell
			j11.map_view.player_world = j11.map_view.cell_anchor(jcell.x, jcell.y)
			j11._check_exit()
			await get_tree().create_timer(0.9).timeout
			var j13 := get_tree().current_scene
			var tgt := ContentDB.get_scene(str(sj11.get("jump_submap", "")))
			var want: Dictionary = tgt.get("entrance", {})
			if not bool(sj11.get("has_main_map_entrance", false)) and tgt.get("jump_return", null) is Dictionary:
				want = tgt.get("jump_return", {})
			print("[probe] jump from 11 portal=", jcell, " target=", sj11.get("jump_submap"),
				" from_has_main_entrance=", sj11.get("has_main_map_entrance"),
				" after_submap=", Game.current_submap_id,
				" land_cell=", j13.map_view.player_cell, " expect=", want,
				" land_match=", j13.map_view.player_cell == Vector2i(int(want.get("x", -1)), int(want.get("y", -1))))

	# 6. 战斗场景骨架冒烟：部署双方、跑若干回合、截首屏（规格 §11.1 P1/P2）
	Game.change_scene("res://scenes/battle.tscn")
	await get_tree().create_timer(0.6).timeout
	var battle := get_tree().current_scene
	if battle and battle.has_method("_head_text"):
		print("[battle] head=", battle._head_text())
		for u in battle.units:
			print("[battle] unit=", u.name, " team=", u.team, " hp=", u.hp, "/", u.max_hp,
				" atk=", u.atk, " def=", u.def, " level=", u.level, " effect=", u.effect)
	await _capture("06_battle")
	await get_tree().create_timer(2.4).timeout
	await _capture("06_battle_after")

	get_tree().quit()

func _debug_dump(node: Node) -> void:
	if node == null:
		return
	print("[debug] scene=", node.name, " children=", node.get_child_count())
	for c in node.get_children():
		var ctrl := c as Control
		var rect := ctrl.get_global_rect() if ctrl else Rect2()
		print("[debug]   - ", c.name, " type=", c.get_class(), " visible=", c.visible,
			" children=", c.get_child_count(), " rect=", rect)
		for h in c.get_children():
			var hc := h as Control
			var hr := hc.get_global_rect() if hc else Rect2()
			print("[debug]       > ", h.name, " visible=", h.visible, " rect=", hr)
			for g in h.get_children():
				print("[debug]          >> ", g.name, " visible=", g.visible)

func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("%s/%s.png" % [SHOT_DIR, name])
		print("[shot] saved %s/%s.png" % [SHOT_DIR, name])
