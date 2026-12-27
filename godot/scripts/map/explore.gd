## 探索场景控制器：地图渲染器 + 相机跟随 + 键盘移动 + HUD + 状态/包裹/武功入口。
class_name Explore
extends Control

const WALK_TIME := 0.095
const SCENE_BANNER_DUR := 1.5
const SCENE_BANNER_FADE := 0.4
const XiangxiangStart := preload("res://scripts/data/xiangxiang_start.gd")
const SaveLoadPanelScript := preload("res://scripts/ui/save_load_panel.gd")
const MinimapWidgetScript := preload("res://scripts/ui/minimap_widget.gd")
const SettingsPanelScript := preload("res://scripts/ui/settings_panel.gd")
const TransportPanelScript := preload("res://scripts/ui/transport_panel.gd")
const TeamPanelScript := preload("res://scripts/ui/menu_panel_team.gd")
const MenuPanelActionsScript := preload("res://scripts/ui/menu_panel_actions.gd")
const MapMenuActionsScript := preload("res://scripts/map/map_menu_actions.gd")
const RogueSystemScript := preload("res://scripts/data/rogue_system.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const FangyuanStoryScript := preload("res://scripts/events/fangyuan_story.gd")
const CheatSystemScript := preload("res://scripts/data/cheat_system.gd")

var map_view: MapView
var camera: Camera2D
var status_panel: Control
var transport_panel: Control
var event_panel: Control
var save_load_panel: Control
var _minimap: PanelContainer
var _marker_layer: Control

var _moving := false
var _step_active := false
var _step_from := Vector2.ZERO
var _step_to := Vector2.ZERO
var _step_target := Vector2i.ZERO
var _step_t := 0.0
var _path: Array = []              # 点击寻路待走格队列（BFS 结果）
var _pending_enter_scene := ""     # 主地图点击建筑寻路到达门前后自动进入的场景 id
var _pending_enter_cell := Vector2i(-1, -1)
var _mouse_down := false           # 左键按住拖动连续改目标
var _drag_point := Vector2.ZERO
var _pending_face := Vector2i(-1, -1)
var _pending_click: Dictionary = {} # 场景、事件槽和事件号的快照，抵达时重新核对。
var _hand_cursor := false
var _mouse_pos := Vector2(-1, -1)
var _stick: Control
var _touch_actions: HBoxContainer
var _touch_mode_btn: Button
var _touch_tap_armed := false
var _touch_tap_start := Vector2.ZERO
var _stick_sector := -1
var _alternate_step := false
var _pad_was_active := false
var _tap_action: Button
var _hint_keys: HBoxContainer
var _hint_optional_keys: HBoxContainer
var _hint_groups: VBoxContainer
var _hint_label: Label
var _hint_remaining := 0.0
var _coord_label: Label
var _cell_label: Label
var _party_name: Label
var _party_avatar: TextureRect = null
var _party_avatar_id: String = ""
var _hp_bar: ProgressBar
var _mp_bar: ProgressBar
var _hp_text: Label
var _mp_text: Label
var _overview_row1: Label
var _overview_row2: Label
var _hud_clock_acc: float = 0.0
var _loc_panel: PanelContainer
var _loc_name: Label
var _loc_sub: Label
var _scene_banner: PanelContainer = null
var _scene_banner_label: Label = null
var _banner_remaining := 0.0
var _coord_box: PanelContainer
var _return_btn: Button
var _transport_btn: Button
var _rogue_hud: HBoxContainer = null
var _rogue_save_pill: PanelContainer = null
var _rogue_save_label: Label = null
var _rogue_chips_row: HBoxContainer = null
## 过场导演状态（区分镜头平移 op 25 与主角走动 op 30）
var _cutscene_walk_active: bool = false
var _cutscene_cam_active: bool = false
var _cutscene_cam_world: Vector2 = Vector2.ZERO
var _cutscene_cam_offset: Vector2 = Vector2.ZERO
var _cutscene_pan_delta: Vector2i = Vector2i.ZERO
var _cutscene_hide_hero: bool = false
var _cutscene_cam_tween: Tween = null
var _last_dialogue_busy: bool = false
## 开场硬对齐剩余帧数：>0 时相机不开平滑，屏幕中心直接等于主角位置。
var _cam_snap_frames := 3
## 进场景瞬间仍按住的移动键：必须先松开才允许再次行走，避免切图后立刻自动跨格（原版出口 lib.GetKey() 语义）。
var _held_move_actions: Dictionary = {}
## 进场景时的落点格：玩家离开该格之前不触发出口 / 跳转，避免与来源场景来回弹。
var _arrive_cell := Vector2i(-1, -1)
var _portal_armed := false
## 事件执行接入层（阶段一）：持有跨场景保留的 EventContext，负责触发子图事件与对白展示。
var _gameplay: EventGameplay
## 事件 UI 宿主（对白框 / 选择面板 / 菜单面板的父节点），挂在独立 CanvasLayer 下，见 _build_event_ui_host()。
var _event_ui_host: Control
## 上次同步事件槽时的 EventContext.slots_version（变了就重取槽记录）
var _slots_version := -1
## 标记层脏检查缓存（静止时跳过每帧整屏地名牌/标记重绘，降低手机端 CPU/GPU 负载）
var _last_marker_cam: Vector2 = Vector2(1e9, 1e9)
var _last_marker_dest: Vector2i = Vector2i(-9999, -9999)
var _last_marker_slots_ver: int = -9999
var _last_marker_show_events: bool = false
var _marker_orb_acc: float = 0.0
var _has_fangyuan_orbs: bool = false
## 队伍跟随轨迹与补间状态
var _trail: Array[Dictionary] = []
var _follower_lerps: Array[Dictionary] = []
## 场景内系统菜单与嵌入设置面板
var _system_panel: Control = null
var _settings_panel: Control = null
var _sys_confirm_box: Control = null
var _sys_confirm_label: Label = null
var _sys_confirm_action: String = ""
var _settings_closed_frame: int = -1
## 「要求谁离队」队伍选择面板（Menu_PersonExit / SelectTeamMenu）
var _team_select_panel: Variant = null

# 方向表：dir -> (grid_delta, 输入动作)；顺序同 Point.h Towards
const DIRS := [
	{"delta": Vector2i(0, -1), "action": "move_up"},
	{"delta": Vector2i(1, 0), "action": "move_right"},
	{"delta": Vector2i(-1, 0), "action": "move_left"},
	{"delta": Vector2i(0, 1), "action": "move_down"},
]

func _ready() -> void:
	# 根 Control 位于世界画布，随相机移动。不能让它截走覆盖范围内的地图点击。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mouse_pos = get_viewport().get_mouse_position()
	get_window().mouse_exited.connect(_on_mouse_left_window)
	map_view = $MapView
	_arrive_cell = map_view.player_cell
	_capture_held_move_actions()
	# 事件跳转 / Go_SubScene 指定的朝向（-1 = 不改）
	if Game.pending_submap_dir >= 0:
		map_view.player_dir = clampi(Game.pending_submap_dir, 0, DIRS.size() - 1)
		Game.pending_submap_dir = -1
	camera = $Camera2D
	camera.make_current()
	_apply_zoom()
	# 相机开了 position_smoothing，节点默认在 (0,0)；不先对齐，进场景时视口会从地图原点
	# 一路滑向主角，表现为「人物在地图最边上、贴图从边上冒出来」。
	# 实测 _ready 里只调 reset_smoothing() 靠不住：首帧相机只走了约 14% 的路程
	# （校验 I1 实测 center=(3551,1783) vs player=(25920,13014)），因为它按视口当前画布变换对齐，
	# 而此刻变换尚未更新。故先关平滑硬对齐几帧，再由 _process 打开平滑。
	camera.position_smoothing_enabled = false
	camera.global_position = map_view.player_world
	camera.reset_smoothing()
	if Game.has_signal("settings_changed"):
		Game.settings_changed.connect(_on_settings_changed)
	_build_hud()
	_bind_panel()
	_bind_panels()
	_bind_events()
	_setup_event_gameplay()
	_sync_ctx_player()
	_sync_followers_roster(true)
	_play_bgm_for_scene()
	_refresh_hud()
	_sync_hud_visibility()
	var should_enter_pass: bool = Game.pending_enter_trigger
	Game.pending_enter_trigger = false
	var has_opening: bool = Game.pending_opening_event > 0
	_start_opening_event()
	if should_enter_pass and _is_submap() and not has_opening:
		_show_scene_banner(_current_scene_name())
		call_deferred("_run_enter_pass_event")

## 子地图按 scene.bgm_id 配乐（回退场景 id）；主地图 GAME171。
func _play_bgm_for_scene() -> void:
	if _is_submap():
		var s := ContentDB.get_scene(Game.current_submap_id)
		var bgm := str(s.get("bgm_id", s.get("id", "")))
		if bgm == "" or bgm == "null":
			bgm = str(s.get("id", ""))
		AudioManager.play_submap_bgm(bgm)
		if _loc_sub:
			_loc_sub.text = ("BGM GAME%s" % bgm) if _is_debug_mode() else ""
	else:
		AudioManager.play_main_map_bgm()
		if _loc_sub:
			_loc_sub.text = "BGM GAME171" if _is_debug_mode() else ""

func _apply_zoom() -> void:
	if map_view:
		map_view.set_map_scale(float(Game.settings.zoom))

func _apply_precision() -> void:
	if map_view:
		map_view.set_precision(Game.settings.precision)

func _on_settings_changed() -> void:
	_apply_zoom()
	_apply_precision()
	_sync_touch_mode()
	_refresh_key_hints()
	if _minimap != null and _minimap.has_method("apply_settings_size"):
		_minimap.call("apply_settings_size")
	_sync_followers_roster(false)
	_refresh_key_hints()
	_sync_hud_visibility()

func _bind_panel() -> void:
	status_panel = $UILayer/StatusPanel
	status_panel.hide()
	if status_panel.has_method("setup"):
		status_panel.setup(Game.state)
	if status_panel.has_signal("save_requested"):
		status_panel.save_requested.connect(_open_save)
	if status_panel.has_signal("load_requested"):
		status_panel.load_requested.connect(_open_load)
	if status_panel.has_signal("save_load_requested"):
		status_panel.save_load_requested.connect(_open_save)
	if status_panel.has_signal("system_requested"):
		status_panel.system_requested.connect(_open_system)
	status_panel.visibility_changed.connect(_on_status_panel_visibility_changed)

func _bind_panels() -> void:
	# 标记层（含子地图 NPC 立绘）必须排在 UILayer 最底：它先 add 的话会画在 HUD 与
	# 事件面板之上，实拍时 NPC 立绘与菱形标记会盖住面板文字。
	_marker_layer = preload("res://scripts/map/event_marker_layer.gd").new()
	_marker_layer.map_view = map_view
	$UILayer.add_child(_marker_layer)
	$UILayer.move_child(_marker_layer, 0)
	transport_panel = TransportPanelScript.new()
	transport_panel.picked.connect(_on_transport_picked)
	transport_panel.visibility_changed.connect(_sync_hud_visibility)
	$UILayer.add_child(transport_panel)
	transport_panel.hide()
	event_panel = preload("res://scripts/ui/event_panel.gd").new()
	event_panel.visibility_changed.connect(_sync_hud_visibility)
	$UILayer.add_child(event_panel)
	event_panel.hide()
	save_load_panel = SaveLoadPanelScript.new()
	save_load_panel.save_provider = func() -> Dictionary:
		return Game.capture_save_payload(_current_scene_name(), map_view.data.map_name, map_view.player_cell, map_view.player_dir)
	save_load_panel.saved.connect(func(slot: int): _flash_hint("已保存至档位 %02d" % slot))
	save_load_panel.visibility_changed.connect(_sync_hud_visibility)
	save_load_panel.closed.connect(_sync_hud_visibility)
	$UILayer.add_child(save_load_panel)
	save_load_panel.hide()
	_build_system_panel()

## 原版自动档（SaveRecord(10)，slot 11「自动档」）：一梦==0 且（模式<2 或 Rogue.List 已满 22 项）。
func auto_save_now() -> bool:
	if Game == null or Game.event_ctx == null or map_view == null or map_view.data == null:
		return false
	var ctx = Game.event_ctx
	if int(ctx.restart) == 1:
		return false
	if int(ctx.base.get("一梦", 0)) != 0:
		return false
	if FangyuanSystemScript.is_fangyuan(ctx.base):
		return false
	if int(ctx.base.get("模式", 0)) >= 2:
		if not RogueSystemScript.can_manual_save(ctx.base):
			return false
	var payload: Dictionary = Game.capture_save_payload(
		_current_scene_name(), map_view.data.map_name, map_view.player_cell, map_view.player_dir)
	return SaveSystem.save_slot(11, payload)

## 注入当前场景事件槽；主地图 event.002 为空表，events 为空数组。
## 子地图事件槽的 cannot_walk == 1 由 MapView.events 的 setter 收进不可走格集合（can_walk 拒绝）。
func _bind_events() -> void:
	_refresh_event_slots()

## 事件槽从 EventContext 的运行期 D 表读：instruct_3 / SetD 会改写它。
## 寻梦阁的南贤 / 北丑 / 双儿与解散回阁的队友都是事件用 instruct_3(70, 槽位, …) 动态写进槽里的，
## 静态内容层里没有（南贤在静态表里只有立绘 5098、事件号 0），只读 ContentDB 就永远对不上话。
func _refresh_event_slots() -> void:
	if not _is_submap() or Game.event_ctx == null:
		map_view.events = ContentDB.get_events(Game.current_submap_id)
		_has_fangyuan_orbs = false
		if Game.event_ctx != null:
			_slots_version = Game.event_ctx.slots_version
		return
	var sid := int(Game.current_submap_id)
	Game.event_ctx.bind_scene_slots(sid)
	var recs: Array = Game.event_ctx.slot_records(sid).duplicate()
	var gu_slot: Dictionary = FangyuanStoryScript.active_scene_gu_slot(Game.event_ctx, sid)
	_has_fangyuan_orbs = not gu_slot.is_empty()
	if _has_fangyuan_orbs:
		recs.append(gu_slot)
	map_view.events = recs
	_slots_version = Game.event_ctx.slots_version
	for key in Game.event_ctx._grids.get(sid, {}):
		var xy_level: PackedStringArray = String(key).split(",")
		if xy_level.size() == 3:
			map_view.apply_scene_grid(int(xy_level[0]), int(xy_level[1]), int(xy_level[2]), int(Game.event_ctx._grids[sid][key]))

func _setup_event_gameplay() -> void:
	if Game.event_store == null:
		Game.event_store = EventProgramStore.new()
	Game.event_store.ensure_loaded()
	FangyuanStoryScript.ensure_registered(Game.event_store)
	if Game.event_ctx == null:
		Game.event_ctx = EventContext.new()
	if Game.pending_new_game:
		_reset_new_game_bag(Game.event_ctx)
		if Game.event_ctx.party_at(1) < 0:
			Game.event_ctx.set_party_at(1, 0)
		if str(Game.new_game_config.get("hero_kind", "标准")) == "畅想":
			_apply_xiangxiang_start()
		else:
			# NewGame → ChooseBZ 会写入 Base["标准"]，事件对白据此取模板头像。
			Game.event_ctx.base["标准"] = clampi(int(Game.new_game_derived.get("template", 1)), 1, 10)
		Game.event_ctx.base["难度"] = clampi(int(Game.new_game_derived.get("difficulty_no", 1)), 1, 7)
		Game.event_ctx.apply_npc_defaults()
	elif int(Game.event_ctx.base.get("难度", 0)) <= 0:
		Game.event_ctx.base["难度"] = clampi(int(Game.new_game_derived.get("difficulty_no", 1)), 1, 7)
	# 原版 GAME_START1 把模式写进 Base["模式"]（0 普通、1 单通、2 娱乐、3 娱单）。
	# 标准开局与读档都由派生结果同步；畅想的 121/143 强制模式也已写进 mode_no。
	if int(Game.new_game_derived.get("mode_no", -1)) >= 0:
		Game.event_ctx.base["模式"] = int(Game.new_game_derived.get("mode_no", 0))
	if Game.pending_new_game and int(Game.event_ctx.base.get("模式", 0)) >= 2:
		RogueSystemScript.reset_all(Game.event_ctx)
		RogueSystemScript.grant_new_game_rumengling(Game.event_ctx)
	elif RogueSystemScript.is_rogue_mode(Game.event_ctx.base):
		RogueSystemScript.ensure_initialized(Game.event_ctx)
	if Game.pending_new_game and CheatSystemScript.has_active_presets():
		var preset_notes: Array[String] = CheatSystemScript.apply_new_game_presets(Game.event_ctx)
		if not preset_notes.is_empty():
			call_deferred("_flash_hint", "修改器开局预置已生效：" + "、".join(preset_notes))
	# 主角始终在队伍第 1 槽（原版 Base[队伍1] = 0）；UseThing 的选人菜单要求队伍非空。
	# 存档里没有队伍数据，EventContext 默认全空，这里由地图层补上。
	if Game.event_ctx.party_at(1) < 0:
		Game.event_ctx.set_party_at(1, 0)
	# JY.Status：子地图 GAME_SMAP=4 / 主地图 GAME_MMAP=2（物品效果与菜单的地图态判定依赖它）
	Game.event_ctx.status = 4 if _is_submap() else 2
	_build_event_ui_host()
	_gameplay = EventGameplay.new(Game.event_ctx, Game.event_store)
	_gameplay.attach_dialogue(_event_ui_host)
	_gameplay.dialogue_closed.connect(_on_event_dialogue_closed)
	_gameplay.set("map_director", self)
	Game.event_gameplay = _gameplay
	_refresh_event_slots()

## 事件 UI 宿主必须挂在 CanvasLayer 下，不能直接挂 Explore。
## Explore 里有 Camera2D，相机会变换整个默认画布——直接挂在 Explore 上的控件按世界坐标 (0,0) 布局，
## 相机跟着主角走，面板就被推到屏幕外：实测选择面板屏幕原点 (-964,-82)、面板本体 (-514,617)，
## 700 宽的面板只有右侧 186px 露在屏幕左上角（玩家看到的「左上角一个小方框」）。
## CanvasLayer 不受相机变换影响，控件位置才是屏幕坐标；层级 30 高于 UILayer(10) 与 EventFxLayer(20)，
## 在战斗叠加层(50)与切场黑幕(100)之下，事件 UI 始终不被绘制层盖住。
func _build_event_ui_host() -> void:
	var layer := CanvasLayer.new()
	layer.name = "EventUILayer"
	layer.layer = 30
	add_child(layer)
	_event_ui_host = Control.new()
	_event_ui_host.name = "EventUI"
	_event_ui_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_event_ui_host.offset_left = 0.0
	_event_ui_host.offset_top = 0.0
	_event_ui_host.offset_right = 0.0
	_event_ui_host.offset_bottom = 0.0
	_event_ui_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_event_ui_host)

func _exit_tree() -> void:
	_set_hand_cursor(false)
	if _gameplay != null:
		_gameplay.set("map_director", null)
	if Game != null and Game.event_gameplay == _gameplay:
		Game.event_gameplay = null

## 新档背包清空：原版新档用 LoadRecord(0) 模板，重制版没有该模板，
## 因此清空 400 格与银两，开局物品全部由开场事件 691 发放（instruct_2 银两 3000 / 234 / 182）。
func _reset_new_game_bag(ctx: EventContext) -> void:
	for i in range(1, EventContext.MY_THING_NUM + 1):
		ctx.set_bag_at(i, -1, 0)
	ctx.gold = 0

## M4 畅想主角开局落地：Base[畅想]/层数/模式、绑定伙伴（615 / 桃谷六仙 / 三渡）、
## 特色指令、680 事件槽与全人物畅想分阶（src: dream_v2_zh.lua:2175-3197）。
func _apply_xiangxiang_start() -> void:
	XiangxiangStart.apply_to_context(Game.event_ctx, Game.new_game_derived)

## 新档开场：Game.apply_new_game 排队的开场事件（新档为 691）在这里真正执行一次。
## 执行前 _setup_event_gameplay 已按新档清空背包 / 银两；执行后若事件请求跳转则照常切图。
func _start_opening_event() -> void:
	var eid := Game.pending_opening_event
	Game.pending_opening_event = 0
	Game.pending_new_game = false
	if eid <= 0:
		return
	call_deferred("_run_opening_event", eid)

func _run_enter_pass_event() -> void:
	if Game.is_scene_transitioning():
		await Game.scene_transition_finished
		if not is_inside_tree():
			return
		await get_tree().process_frame
	if not is_inside_tree():
		return
	if not _is_dialogue_open() and not _moving:
		_check_pass_event()

func _run_opening_event(eid: int) -> void:
	if _gameplay == null:
		return
	_cutscene_pan_delta = Vector2i.ZERO
	_gameplay.sync_scene(Game.current_submap_id, map_view.player_cell.x, map_view.player_cell.y, map_view.player_dir)
	_sync_hud_visibility()
	var res: Dictionary = await _gameplay.run_event(eid)
	if not String(res.get("terminal", "")).is_empty():
		_cancel_route()
		_mouse_down = false
		return
	if not bool(res.get("ok", false)):
		cutscene_reset_camera()
		_sync_hud_visibility()
		_flash_hint(String(res.get("message", "")))
		return
	_cancel_route()
	_mouse_down = false
	_refresh_hud()
	_sync_hud_visibility()
	var jump: Dictionary = res.get("jump", {})
	if not jump.is_empty():
		cutscene_reset_camera()
		_jump_from_event(jump)
		return
	if _event_last_move_was_pan(res):
		_sync_ctx_player()
	else:
		_sync_player_from_event()
	if not _is_dialogue_open():
		cutscene_reset_camera()
	_sync_followers_roster(false)

## 开场事件结束后按事件写入的 JY.Base["人X1" / "人Y1"] 同步一次主角位置。
## 原版 instruct_19 / instruct_30 直接改坐标；本层只在开场事件后同步一次，
## 不推广到普通槽位事件（避免事件里的坐标写入被当成传送）。
## 把主角当前子图 / 坐标 / 朝向同步进事件上下文。
## 原版 JY.Base["人X1" / "人Y1" / "人方向"] 随走路实时更新，物品效果（UseThing_Type0）
## 就是拿它算「朝向相邻格」再取事件槽的。本层原先只在开场事件后同步一次，
## 于是走到 NPC 面前用物品时取到的还是旧坐标 —— 北丑的银两事件因此永远触发不了。
## 事件执行期间（is_busy）不覆盖，避免抹掉事件体刚写入的坐标。
func _sync_ctx_player() -> void:
	var ctx: EventContext = Game.event_ctx
	if ctx == null or map_view == null:
		return
	ctx.cur_scene = int(Game.current_submap_id) if _is_submap() else -1
	ctx.status = 4 if _is_submap() else 2
	if _is_submap():
		ctx.base["人X1"] = map_view.player_cell.x
		ctx.base["人Y1"] = map_view.player_cell.y
	else:
		ctx.base["人X"] = map_view.player_cell.x
		ctx.base["人Y"] = map_view.player_cell.y
	ctx.base["人方向"] = clampi(map_view.player_dir, 0, DIRS.size() - 1)

func _sync_player_from_event() -> void:
	var ctx := Game.event_ctx
	if ctx == null or map_view.data == null:
		return
	var cx := int(ctx.base.get("人X1", -1))
	var cy := int(ctx.base.get("人Y1", -1))
	if cx < 0 or cy < 0 or not map_view.data.in_bounds(cx, cy):
		return
	var cell := Vector2i(cx, cy)
	if cell == map_view.player_cell:
		return
	map_view.place_player(cell, map_view.cell_anchor(cx, cy))
	_arrive_cell = cell
	if camera:
		camera.global_position = map_view.player_world
		camera.reset_smoothing()
	_sync_followers_roster(true)
	_refresh_hud()

func _is_dialogue_open() -> bool:
	return _gameplay != null and _gameplay.is_busy()

func _on_event_dialogue_closed() -> void:
	if not _is_dialogue_open():
		cutscene_reset_camera()
	_refresh_hud()
	_sync_followers_roster(false)
	_sync_hud_visibility()

## 判定事件结果中最后一次位置指令是否为 op 25（镜头平移）；op 25 不应把主角棋盘坐标传送过去。
func _event_last_move_was_pan(res: Dictionary) -> bool:
	var r_v: Variant = res.get("result", {})
	if not (r_v is Dictionary):
		return false
	var effs_v: Variant = (r_v as Dictionary).get("effects", [])
	if not (effs_v is Array):
		return false
	var last_pos_op: int = -1
	for e_v in (effs_v as Array):
		if not (e_v is Dictionary):
			continue
		var op: int = int((e_v as Dictionary).get("op", -1))
		if op == 19 or op == 25 or op == 30:
			last_pos_op = op
	return last_pos_op == 25

## 执行一条事件槽：对白由 DialogueBox 展示；执行期间写入留在 Game.event_ctx。
## 阶段二起 run_slot 可等待（菜单 / 是非框 / 按键会挂起），本函数随之成为协程；
## 调用方无需等待它结束（由 EventGameplay.is_busy() 挡住移动与再次触发）。
func _trigger_slot(event: Dictionary, trigger: int, check_exit_after: bool = false) -> void:
	if _gameplay == null:
		return
	_cancel_route()
	_mouse_down = false
	_set_hand_cursor(false)
	_cutscene_pan_delta = Vector2i.ZERO
	_gameplay.sync_scene(Game.current_submap_id, map_view.player_cell.x, map_view.player_cell.y, map_view.player_dir)
	_sync_hud_visibility()
	var pre_x: int = int(Game.event_ctx.base.get("人X1", map_view.player_cell.x)) if Game.event_ctx != null else map_view.player_cell.x
	var pre_y: int = int(Game.event_ctx.base.get("人Y1", map_view.player_cell.y)) if Game.event_ctx != null else map_view.player_cell.y
	var res: Dictionary = await _gameplay.run_slot(event, trigger)
	if not String(res.get("terminal", "")).is_empty():
		_cancel_route()
		_mouse_down = false
		return
	if not bool(res.get("ok", false)):
		cutscene_reset_camera()
		_sync_hud_visibility()
		_flash_hint(String(res.get("message", "")))
		if check_exit_after and not _is_dialogue_open() and not _moving and not Game.is_scene_transitioning():
			_check_exit()
		return
	_cancel_route()
	_mouse_down = false
	_refresh_hud()
	_sync_hud_visibility()
	var jump: Dictionary = res.get("jump", {})
	if not jump.is_empty():
		cutscene_reset_camera()
		_jump_from_event(jump)
		return
	if Game.event_ctx != null:
		if _event_last_move_was_pan(res):
			_sync_ctx_player()
		else:
			var post_x: int = int(Game.event_ctx.base.get("人X1", pre_x))
			var post_y: int = int(Game.event_ctx.base.get("人Y1", pre_y))
			if post_x != pre_x or post_y != pre_y:
				_sync_player_from_event()
	if not _is_dialogue_open():
		cutscene_reset_camera()
	_sync_followers_roster(false)
	if check_exit_after and not _is_dialogue_open() and not _moving and not Game.is_scene_transitioning():
		_check_exit()

## 事件体结束后执行其地图跳转请求（Go_SubScene / Init_SMap / JY.SubScene 写入）：
## 目标场景 + 原版坐标（0 基格，直接作落点）+ 朝向；切图后由 Explore._ready 应用朝向。
func _jump_from_event(jump: Dictionary) -> void:
	var scene_id := int(jump.get("scene", -1))
	if scene_id < 0:
		return
	var land := Vector2i(int(jump.get("x", -1)), int(jump.get("y", -1)))
	var dir := int(jump.get("dir", -1))
	if dir < 0 or dir >= DIRS.size():
		dir = map_view.player_dir
	# 切图淡入淡出期间不再接受移动 / 再次触发事件
	_moving = true
	_go_submap(str(scene_id), land, dir)

func _is_submap() -> bool:
	return Game.current_submap_id != ""

## 主地图目标格上的可进场景（照原版 CanEnterScene，src: dream_v2.lua:6544-6581）：
## 按场景 id 升序，命中入口点的场景 进入条件 0 → 返回场景 id；1 → 返回 -1（挡住同格后续场景）；
## 其它值（2）→ 继续看下一个场景；无命中 -1。优先读共享的 EventContext（事件里的赋值/指令已写进去），
## 事件上下文尚未建立时退回直读 scenes.json["entrance_condition"] 的等价扫描。
func _entrance_scene_at(x: int, y: int) -> int:
	if Game.event_ctx != null:
		return Game.event_ctx.can_enter_scene_at(x, y)
	var hit: Array = []
	for s in ContentDB.get_scenes():
		if not (s is Dictionary):
			continue
		var row: Dictionary = s
		var cond: Variant = row.get("entrance_condition", null)
		if not (cond is int or cond is float) or cond is bool:
			continue
		var ids := str(row.get("id", ""))
		if not ids.is_valid_int():
			continue
		var matched := false
		for p in row.get("main_map_entrance_points", []):
			if not (p is Dictionary):
				continue
			var pd: Dictionary = p
			var px := int(pd.get("x", 0))
			var py := int(pd.get("y", 0))
			# 与 EventContext._bind_scenes 一致：x<=0||y<=0 的占位入口点不参与判定，直比逻辑格 (x, y)
			if px <= 0 or py <= 0:
				continue
			if px == x and py == y:
				matched = true
				break
		if matched:
			hit.append([int(ids), int(cond)])
	hit.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	for pair in hit:
		if int(pair[1]) == 0:
			return int(pair[0])
		if int(pair[1]) == 1:
			return -1
	return -1

## 查询主地图格上的未解锁场景名（仅当 can_enter_scene_at 返回 -1 时用于给玩家明确提示）。
func _locked_scene_name_at(x: int, y: int) -> String:
	var ids: Array = []
	if Game.event_ctx != null:
		ids = Game.event_ctx.entrance_scenes_at(x, y)
	else:
		for s in ContentDB.get_scenes():
			if not (s is Dictionary):
				continue
			var row: Dictionary = s
			var sid := str(row.get("id", ""))
			if not sid.is_valid_int():
				continue
			for p in row.get("main_map_entrance_points", []):
				if p is Dictionary and int((p as Dictionary).get("x", 0)) == x and int((p as Dictionary).get("y", 0)) == y:
					ids.append(int(sid))
					break
		ids.sort()
	for sid_v in ids:
		var sid := int(sid_v)
		var cond := Game.event_ctx.scene_enter_cond(sid) if Game.event_ctx != null else int(ContentDB.get_scene(str(sid)).get("entrance_condition", 1))
		if cond == 1:
			return String(ContentDB.get_scene(str(sid)).get("name", str(sid)))
	return ""

## 主地图建筑入口反查（对齐 kys-cpp MainScene::dealEvent 鼠标点建筑逻辑）：
## 先查目标格本身；若目标格属于某建筑占地，按 buildx/buildy 锚点查找同栋建筑对应的场景入口格。
## 返回 {"kind": "open"|"locked"|"none", "scene_id": String, "name": String, "cell": Vector2i}。
func _find_building_entrance(cell: Vector2i) -> Dictionary:
	var direct_id := _entrance_scene_at(cell.x, cell.y)
	if direct_id >= 0:
		var dname := String(ContentDB.get_scene(str(direct_id)).get("name", str(direct_id)))
		return {"kind": "open", "scene_id": str(direct_id), "name": dname, "cell": cell}
	var locked_direct := _locked_scene_name_at(cell.x, cell.y)
	if locked_direct != "":
		return {"kind": "locked", "scene_id": "", "name": locked_direct, "cell": cell}
	if map_view == null or map_view.data == null or _is_submap():
		return {"kind": "none"}
	var anchor := map_view.data.building_anchor(cell.x, cell.y)
	if anchor.x < 0:
		return {"kind": "none"}
	var locked_fallback: Dictionary = {}
	for s in ContentDB.get_scenes():
		if not (s is Dictionary):
			continue
		var row: Dictionary = s
		var sid_str := str(row.get("id", ""))
		if not sid_str.is_valid_int():
			continue
		for p in row.get("main_map_entrance_points", []):
			if not (p is Dictionary):
				continue
			var px := int((p as Dictionary).get("x", 0))
			var py := int((p as Dictionary).get("y", 0))
			if px <= 0 or py <= 0:
				continue
			if map_view.data.building_anchor(px, py) != anchor:
				continue
			var eid := _entrance_scene_at(px, py)
			if eid >= 0:
				var sname := String(ContentDB.get_scene(str(eid)).get("name", str(eid)))
				return {"kind": "open", "scene_id": str(eid), "name": sname, "cell": Vector2i(px, py)}
			if locked_fallback.is_empty():
				var lname := _locked_scene_name_at(px, py)
				if lname != "":
					locked_fallback = {"kind": "locked", "scene_id": "", "name": lname, "cell": Vector2i(px, py)}
	return locked_fallback if not locked_fallback.is_empty() else {"kind": "none"}

func _cancel_route() -> void:
	_path.clear()
	_pending_click = {}
	_pending_face = Vector2i(-1, -1)
	_pending_enter_scene = ""
	_pending_enter_cell = Vector2i(-1, -1)

func _face_toward_cell(from_cell: Vector2i, to_cell: Vector2i) -> void:
	var d := to_cell - from_cell
	var dir_idx := -1
	if absi(d.x) >= absi(d.y):
		dir_idx = 1 if d.x > 0 else (2 if d.x < 0 else -1)
	else:
		dir_idx = 3 if d.y > 0 else (0 if d.y < 0 else -1)
	if dir_idx >= 0 and map_view.player_dir != dir_idx:
		map_view.player_dir = dir_idx
		map_view.queue_redraw()

## Menu_HYZB（Dream 7130–7138）。回阁不保留原场景的门口或寻路目标。
func _return_home() -> void:
	if Game.is_scene_transitioning() or _is_dialogue_open() or _is_modal_open() or _has_text_input_focus():
		return
	if Game.current_submap_id == "104":
		_flash_hint("仙灵岛无法直接返回")
		return
	if Game.current_submap_id == "25":
		_flash_hint("武道大会期间无法回阁")
		return
	if Game.current_submap_id == "70":
		_flash_hint("已在寻梦阁")
		return
	if not _is_submap():
		auto_save_now()
	if Game.event_ctx != null:
		Game.event_ctx.base["人X"] = 358
		Game.event_ctx.base["人Y"] = 235
	_on_pick_scene("70", Vector2i(8, 28))

func _on_pick_scene(scene_id: String, land := Vector2i(-1, -1)) -> void:
	_cancel_route()
	_mouse_down = false
	Game.current_submap_id = scene_id
	Game.pending_main_pos = Vector2i(-1, -1)
	Game.return_main_pos = Vector2i(-1, -1)
	Game.return_main_scene_id = ""
	Game.return_main_label = ""
	Game.pending_submap_pos = land
	Game.pending_submap_dir = -1
	Game.pending_enter_trigger = true
	Game.change_scene("res://scenes/explore.tscn")

## 计算指定子地图回主地图的原版外景落点（统一逻辑格 (x, y)）：
##   1. 优先取 main_map_exit，缺失或为 (0,0) 时回退 main_map_entrance；
##   2. 若当前子图无大地图外景（如古墓密室 117、少林寺·宋 28），沿 jump_submap 追查一级父场景外景；
##   3. 从出口点离图（use_dir_shift=true）时按原版语义（dream_v2.lua:15543-15580）沿朝向挪一格；
##      实际进入主地图时 MapView._resolve_start 保证不会落进建筑阻挡格内部。
func _scene_exit_main_pos(scene_id: String, use_dir_shift: bool) -> Vector2i:
	# 原版离图后硬编码落点（src: dream_v2_zh.lua:15590-15604）：13 → (68,397)，6 → (49,111)。
	if scene_id == "13":
		return Vector2i(68, 397)
	if scene_id == "6":
		return Vector2i(49, 111)
	var s := ContentDB.get_scene(scene_id)
	var base := _valid_main_map_point(s)
	if base.x < 0:
		var jid := str(s.get("jump_submap", ""))
		if jid != "" and jid != "null":
			base = _valid_main_map_point(ContentDB.get_scene(jid))
	if base.x < 0:
		return Vector2i(-1, -1)
	return _shift_by_dir(base) if use_dir_shift else base

func _valid_main_map_point(scene_row: Dictionary) -> Vector2i:
	for key in ["main_map_exit", "main_map_entrance"]:
		var pt: Variant = scene_row.get(key, null)
		if pt is Dictionary:
			var v := _main_map_point(pt as Dictionary)
			if v.x > 0 and v.y > 0:
				return v
	return Vector2i(-1, -1)

## 判断 Game.return_main_pos（进入子图前的体验暂存格）是否归属当前子图或其直属内景。
func _saved_return_matches_current() -> bool:
	if Game.return_main_pos.x < 0 or Game.return_main_pos.y < 0:
		return false
	if Game.return_main_scene_id == "" or Game.return_main_scene_id == Game.current_submap_id:
		return true
	var cur := ContentDB.get_scene(Game.current_submap_id)
	var parent_id := str(cur.get("jump_submap", ""))
	return not bool(cur.get("has_main_map_entrance", false)) and parent_id == Game.return_main_scene_id

## 回主地图。区分「进入子图前的暂存位置（体验选项）」与「原版出口落点（main_map_exit + 朝向位移）」：
##   · 若本次子图是从主地图直接走进来的（含其无外景内景），优先回到进入前大地图格；
##   · 若为新档开篇出寻梦阁、马车传送进场、或跨场景事件跳转，走当前场景真实原版出口落点；
##   · 落到主地图后由 MapView.load_map 消费并清空 pending_main_pos / return_main_pos。
func _return_main(use_dir_shift: bool = false) -> void:
	if Game.current_submap_id == "104":
		_flash_hint("仙灵岛无法直接返回")
		return
	if _is_submap() and (Game.current_submap_id == "13" or Game.current_submap_id == "6"):
		# 13/6 的固定落点优先于进入前暂存格（原版在 label_125 末尾无条件覆盖）。
		Game.pending_main_pos = Vector2i(68, 397) if Game.current_submap_id == "13" else Vector2i(49, 111)
	elif _is_submap() and (Game.pending_main_pos.x < 0 or Game.pending_main_pos.y < 0):
		if _saved_return_matches_current():
			Game.pending_main_pos = Game.return_main_pos
		else:
			Game.pending_main_pos = _scene_exit_main_pos(Game.current_submap_id, use_dir_shift)
	Game.return_main_label = ""
	Game.current_submap_id = ""
	Game.pending_submap_pos = Vector2i(-1, -1)
	# 原版人方向是主/子地图共用的 Base 字段：离图回大地图时保留子地图离开时的朝向。
	Game.pending_submap_dir = clampi(map_view.player_dir, 0, DIRS.size() - 1) if map_view != null else -1
	Game.pending_enter_trigger = false
	Game.change_scene("res://scenes/explore.tscn")

## 进入关联子地图；land 为落点覆盖（-1,-1 = 落目标场景 entrance）。
func _go_submap(block: String, land: Vector2i = Vector2i(-1, -1), dir: int = -1) -> void:
	if not _is_submap():
		# src: dream_v2_zh.lua:35279-35288 My_Enter_SubScene：进入子图前写自动档。
		auto_save_now()
		Game.return_main_pos = map_view.player_cell
		Game.return_main_scene_id = block
		Game.return_main_label = ""
	else:
		# 子图间跳转：若目标场景自带大地图外景，则清空旧外景暂存，避免从新场景出去时回旧地点
		var target := ContentDB.get_scene(block)
		if bool(target.get("has_main_map_entrance", false)) and block != Game.return_main_scene_id:
			Game.return_main_pos = Vector2i(-1, -1)
			Game.return_main_scene_id = ""
	Game.current_submap_id = block
	Game.pending_main_pos = Vector2i(-1, -1)
	Game.pending_submap_pos = land
	# 原版 My_Enter_SubScene/Go_SubScene 的 direct<0 表示保留当前人方向，不清成 0。
	var next_dir: int = dir
	if next_dir < 0 and map_view != null:
		next_dir = map_view.player_dir
	Game.pending_submap_dir = clampi(next_dir, 0, DIRS.size() - 1) if next_dir >= 0 else -1
	Game.pending_enter_trigger = true
	Game.change_scene("res://scenes/explore.tscn")

## 走到跳转触发点 → 跳到 jump_submap；走到出口点 → 回主地图（按原版出口语义附朝向偏移）。
## 出口是点（idx12-17，最多 3 个），跳转触发点也是点（idx18/19，单点），都不是矩形。
##
## 与原版的差异说明：
## 原版触发跳转要求「恰好站在该格」（src: dream_v2.lua:14985-15000），而 5 处活跃跳转点本身为
## 建筑格（其中少林后山 115 无其它出路），这里保留「站在该格或四邻格」可触发。
func _check_exit() -> void:
	if not _is_submap():
		return
	if not _portal_armed:
		if map_view.player_cell == _arrive_cell:
			return
		_portal_armed = true
	var s := ContentDB.get_scene(Game.current_submap_id)
	var cell := map_view.player_cell
	var jump = s.get("jump_submap", null)
	var portal = s.get("jump_portal", null)
	if jump != null and str(jump) != "" and portal is Dictionary and _at_portal(cell, portal):
		_go_submap(str(jump), _jump_land_cell(s, str(jump)))
		return
	for pt in s.get("exits", []):
		if _at_point(cell, pt):
			_return_main(true)
			return

## 原版跳转口要求人X1/Y1 精确等于跳转口X1/Y1（src: 14987-14993 / 32412-32415）；
## 仅当数据把跳转口格本身标成不可走时，才允许从相邻格进入以保留原有兜底。
func _at_portal(cell: Vector2i, pt: Dictionary) -> bool:
	var px := int(pt.get("x", -1))
	var py := int(pt.get("y", -1))
	if cell.x == px and cell.y == py:
		return true
	if map_view.can_walk(px, py):
		return false
	return absi(cell.x - px) + absi(cell.y - py) <= 1

## 主地图点字典 → 逻辑格 Vector2i(x, y)（scenes.json 已统一为行优先逻辑格，不再翻转）。
func _main_map_point(point: Dictionary) -> Vector2i:
	return Vector2i(int(point.get("x", -1)), int(point.get("y", -1)))

## 原版回主地图落点 = 外景入口格 + 人物方向位移（方向 0→Y-1、1→X+1、2→X-1、3→Y+1）。
## 本工程 DIRS 顺序与之一致（0 右上 / 1 右下 / 2 左上 / 3 左下）。主地图为 480×480。
func _shift_by_dir(cell: Vector2i) -> Vector2i:
	if cell.x < 0 or cell.y < 0:
		return cell
	var di := clampi(map_view.player_dir, 0, DIRS.size() - 1)
	var d: Vector2i = DIRS[di].delta
	var out := cell + d
	if out.x < 0 or out.y < 0 or out.x >= 480 or out.y >= 480:
		return cell
	return out

## kys-cpp SubScene::isJumpSubScene：原场景有主地图入口（MainEntranceX1 != 0）→ 落目标 entrance，
## 否则落目标 jump_return（idx20/21）；本工程 jump_return 缺失（0/-1）时回退目标 entrance。
func _jump_land_cell(from_scene: Dictionary, target_id: String) -> Vector2i:
	var t := ContentDB.get_scene(target_id)
	var key := "entrance" if bool(from_scene.get("has_main_map_entrance", false)) else "jump_return"
	var pt = t.get(key, null)
	if not (pt is Dictionary):
		pt = t.get("entrance", {})
	if pt is Dictionary:
		return Vector2i(int(pt.get("x", -1)), int(pt.get("y", -1)))
	return Vector2i(-1, -1)

func _at_point(cell: Vector2i, pt: Dictionary) -> bool:
	return cell.x == int(pt.get("x", -1)) and cell.y == int(pt.get("y", -1))

func _toggle_transport() -> void:
	if transport_panel.visible:
		transport_panel.call("_cancel_or_hide")
		return
	# 原版 F1 马车仅在 GAME_MMAP 的输入分支，子地图 F1 是秘籍菜单。
	if _is_submap():
		_flash_hint("马车仅可在大地图使用")
		return
	if Game.is_scene_transitioning() or _is_dialogue_open() or _is_modal_open() or _has_text_input_focus():
		return
	_cancel_route()
	_mouse_down = false
	transport_panel.show()
	_sync_hud_visibility()

func _on_transport_picked(scene_id: String, one_way_confirmed: bool = false) -> void:
	# 执行端再查实时条件，防止列表缓存或伪造信号越过剧情。
	if Game.is_scene_transitioning() or _is_submap() or _is_dialogue_open() or not transport_panel.visible:
		return
	if not scene_id.is_valid_int() or not TransportPanelScript.station_unlocked(int(scene_id)):
		return
	if int(scene_id) == TransportPanelScript.ONE_WAY_STATION and (not one_way_confirmed or not transport_panel.get("_confirming")):
		return
	transport_panel.hide()
	var old_dir := map_view.player_dir
	# My_Enter_SubScene(-1,-1,-1) 同时记录外景入口与保留方向。
	var target := ContentDB.get_scene(scene_id)
	var outer: Dictionary = target.get("main_map_entrance", {}) if target.get("main_map_entrance") is Dictionary else {}
	var parent := ContentDB.get_scene(str(target.get("jump_submap", "")))
	var parent_outer: Variant = parent.get("main_map_entrance")
	if parent_outer is Dictionary and (int(parent_outer.get("x", 0)) > 0 or int(parent_outer.get("y", 0)) > 0):
		outer = parent_outer
	if Game.event_ctx != null and not outer.is_empty():
		Game.event_ctx.base["人X"] = int(outer.get("x", 0))
		Game.event_ctx.base["人Y"] = int(outer.get("y", 0))
	_on_pick_scene(scene_id)
	Game.pending_submap_dir = old_dir

## 主动(event1)：对着「朝向相邻格」或自身格按确认触发。
## 对话进行中时 Enter 推进对白；否则由 EventGameplay 执行事件体。
## 物品事件(event2) **不**由 Enter 触发：原版只在「使用物品」时由 UseThing_Type0 尾部取面向格
## 调 EventExecute(d_num, 2)（src: dream_v2_zh.lua:27172-27195），并在此期间设 JY.CurrentThing，
## 事件体里的 instruct_4(物品id) 才有意义。
func _check_active_event() -> void:
	if _is_dialogue_open():
		_gameplay.advance_dialogue()
		return
	if _is_modal_open():
		return
	var cell := map_view.player_cell
	var front: Vector2i = cell + DIRS[clampi(map_view.player_dir, 0, DIRS.size() - 1)].delta
	if not _is_submap():
		var entrance_id := _entrance_scene_at(front.x, front.y)
		if entrance_id >= 0:
			_go_submap(str(entrance_id))
			return
		entrance_id = _entrance_scene_at(cell.x, cell.y)
		if entrance_id >= 0:
			_go_submap(str(entrance_id))
			return
	var ev: Dictionary = _gameplay.active_special_slot(Game.current_submap_id, cell, map_view.player_dir) if _gameplay != null else {}
	if ev.is_empty():
		ev = _facing_active_event(cell, map_view.player_dir)
	if not ev.is_empty():
		_trigger_slot(ev, 1)
		return

## 经过(event3)：踏入该格即自动触发。返回 true 表示已启动经过事件。
func _check_pass_event(check_exit_after: bool = false) -> bool:
	if _is_dialogue_open():
		return false
	if _is_modal_open():
		return false
	var cell := map_view.player_cell
	for e in map_view.events:
		if int(e.get("event3", 0)) <= 0:
			continue
		if int(e.get("x", -1)) == cell.x and int(e.get("y", -1)) == cell.y:
			_trigger_slot(e, 3, check_exit_after)
			return true
	return false

func _current_scene_name() -> String:
	if _is_submap():
		var s := ContentDB.get_scene(Game.current_submap_id)
		return String(s.get("name", Game.current_submap_id))
	if Game.return_main_label != "":
		return Game.return_main_label
	# 主地图 map.json 的 name 是数据层代号 "main"；HUD 显示取 maps_meta 的中文名。
	var m := ContentDB.get_map("main")
	return String(m.get("name", map_view.data.map_name))

## 读主角标量属性；数组取首项，缺失回退 demo 值。
func _hud_int(attrs: Dictionary, key: String, default: int) -> int:
	var v = attrs.get(key, default)
	if v is Array:
		return int(v[0]) if not v.is_empty() else default
	if v == null:
		return default
	return int(v)

func _process(delta: float) -> void:
	_sync_touch_mode()
	if _pad_was_active != Game.controls.pad_active:
		_pad_was_active = Game.controls.pad_active
		_refresh_key_hints()
	if _stick_sector >= 0 and _walk_axis().is_zero_approx():
		_stick_sector = -1
	if _hint_remaining > 0.0:
		_hint_remaining = maxf(0.0, _hint_remaining - delta)
		if _hint_remaining == 0.0 and _hint_label != null:
			_hint_label.hide()
			_hint_groups.show()
	if _banner_remaining > 0.0:
		_banner_remaining = maxf(0.0, _banner_remaining - delta)
		if _scene_banner != null:
			if _banner_remaining <= 0.0:
				_scene_banner.hide()
				_scene_banner.modulate.a = 1.0
			elif _banner_remaining < SCENE_BANNER_FADE:
				_scene_banner.modulate.a = clampf(_banner_remaining / SCENE_BANNER_FADE, 0.0, 1.0)
	var dlg_busy: bool = _is_dialogue_open()
	if dlg_busy != _last_dialogue_busy:
		_last_dialogue_busy = dlg_busy
		_sync_hud_visibility()
	_update_walk(delta)
	if camera and map_view:
		if _cutscene_cam_active:
			camera.global_position = _cutscene_cam_world
		else:
			camera.global_position = map_view.player_world + _cutscene_cam_offset
	if _marker_layer:
		var last_step := _step_active and (not _pending_click.is_empty() or _pending_face.x >= 0)
		var next_dest := _step_target if last_step else Vector2i(-1, -1)
		if not _path.is_empty():
			next_dest = _path.back()
		_marker_layer.destination = next_dest
		var cam_now: Vector2 = camera.global_position if camera != null else Vector2.ZERO
		var show_ev_now: bool = map_view.show_events if map_view != null else false
		var cur_slots_ver: int = Game.event_ctx.slots_version if Game.event_ctx != null else _slots_version
		var marker_dirty: bool = (cam_now.distance_squared_to(_last_marker_cam) > 0.01) \
			or (next_dest != _last_marker_dest) \
			or (show_ev_now != _last_marker_show_events) \
			or (cur_slots_ver != _last_marker_slots_ver)
		if _has_fangyuan_orbs:
			_marker_orb_acc += delta
			if _marker_orb_acc >= 0.066:
				_marker_orb_acc = 0.0
				marker_dirty = true
		if marker_dirty:
			_last_marker_cam = cam_now
			_last_marker_dest = next_dest
			_last_marker_show_events = show_ev_now
			_last_marker_slots_ver = cur_slots_ver
			_marker_layer.queue_redraw()
	if Game.event_ctx != null and not dlg_busy:
		_sync_ctx_player()
	if Game.event_ctx != null and Game.event_ctx.slots_version != _slots_version:
		_refresh_event_slots()
		_sync_followers_roster(false)
	_update_map_cursor()
	_hud_clock_acc += delta
	if _hud_clock_acc >= 1.0:
		_hud_clock_acc = 0.0
		_refresh_overview_labels()

## 连续无停顿跨格步进（在 _process 中推进并把余量带入下一格，与相机同帧对齐，彻底消除跨格 1 帧停顿与抽动）
func _update_walk(delta: float) -> void:
	if map_view == null:
		return
	if not _pending_click.is_empty() and (not pad_exploring() or _has_manual_direction()):
		_cancel_route()
	if _is_dialogue_open():
		if not _step_active and not _cutscene_walk_active:
			map_view.player_moving = false
		return
	var remain: float = minf(delta, WALK_TIME * 1.8)
	var guard := 0
	while guard < 4:
		guard += 1
		if _step_active:
			_step_t += remain
			remain = 0.0
			if _step_t < WALK_TIME:
				var frac: float = clampf(_step_t / WALK_TIME, 0.0, 1.0)
				map_view.player_world = _step_from.lerp(_step_to, frac)
				_lerp_followers(frac)
				return
			var overflow := _step_t - WALK_TIME
			_step_active = false
			_moving = false
			map_view.place_player(_step_target, _step_to)
			_finish_follower_step()
			_refresh_hud()
			# 先触发该格经过事件(event3)，再判定子图出口/跳转：
			# 商家堡(1506/1545)、苗人凤居(1525/1552)、峨嵋派(4101)、黑龙潭(440)等
			# 均把离场过场挂在出口格 slot 的 event3 上；先演完再由 _trigger_slot 决定离图。
			if _check_pass_event(true):
				map_view.player_moving = false
				return
			_check_exit()
			if _is_dialogue_open() or _moving:
				map_view.player_moving = false
				return
			if not _is_submap() and _path.is_empty() and _pending_enter_scene != "":
				var sid := _pending_enter_scene
				var door := _pending_enter_cell
				_cancel_route()
				if absi(_step_target.x - door.x) + absi(_step_target.y - door.y) <= 1 and _entrance_scene_at(door.x, door.y) >= 0:
					_face_toward_cell(_step_target, door)
					map_view.player_moving = false
					_moving = true
					_go_submap(sid)
					return
			if _path.is_empty() and not _pending_click.is_empty():
				map_view.player_moving = false
				_finish_click()
				return
			if _path.is_empty() and _pending_face.x >= 0:
				_face_toward_cell(_step_target, _pending_face)
				_pending_face = Vector2i(-1, -1)
			_update_facing_hint()
			# 余量直接带入紧接着的下一步，保证连续行走零停顿
			if _try_begin_next_step(overflow):
				continue
			map_view.player_moving = false
			return
		else:
			if _moving:
				return
			if _try_begin_next_step(0.0):
				continue
			if map_view.player_moving:
				map_view.player_moving = false
			return

## 记录切图瞬间仍按住的移动键；这些键在松开前不得驱动新场景角色移动。
func _capture_held_move_actions() -> void:
	_held_move_actions.clear()
	for d in DIRS:
		var action: String = String(d["action"])
		if Input.is_action_pressed(action):
			_held_move_actions[action] = true

## 场景淡入淡出期间或仍按着切图前移动键时，禁止方向轮询自动走格。
func _movement_input_blocked() -> bool:
	for action_v in _held_move_actions.keys():
		if not Input.is_action_pressed(String(action_v)):
			_held_move_actions.erase(action_v)
	return not _held_move_actions.is_empty() or Game.is_scene_transitioning()

func pad_exploring() -> bool:
	return not _is_modal_open() and not _is_dialogue_open() and not _has_text_input_focus() and not Game.is_scene_transitioning()

func pad_panel() -> Node:
	if _is_team_select_open():
		return _team_select_panel
	for panel in [_settings_panel, save_load_panel, _system_panel, transport_panel, event_panel, status_panel]:
		if is_instance_valid(panel) and panel.is_visible_in_tree():
			if panel == _system_panel and _sys_confirm_box.visible:
				return _sys_confirm_box
			if panel == status_panel and is_instance_valid(status_panel._talent_popup) and status_panel._talent_popup.visible:
				return status_panel._talent_popup
			return panel
	return null

func pad_button(btn: int) -> void:
	match btn:
		JOY_BUTTON_A: _check_active_event()
		JOY_BUTTON_B:
			_cancel_route()
		JOY_BUTTON_X: _toggle_status()
		JOY_BUTTON_Y: _open_status_tab("bag")
		JOY_BUTTON_START: _toggle_system()
		JOY_BUTTON_LEFT_SHOULDER: _toggle_minimap()
		JOY_BUTTON_RIGHT_SHOULDER: _toggle_transport()
		JOY_BUTTON_BACK: _open_save()

func _touch_mode() -> int:
	if Game != null and Game.settings != null:
		return clampi(int(Game.settings.touch_move_mode), 0, 2)
	return 0

func _sync_touch_mode() -> void:
	if _stick == null or _touch_actions == null:
		return
	var pad_on := Game != null and Game.controls != null and Game.controls.pad_active
	var mode := _touch_mode()
	var want_actions := not pad_on
	var want_stick := want_actions and mode != 1
	if _stick.visible != want_stick:
		_stick.visible = want_stick
		if not want_stick and _stick.has_method("reset"):
			_stick.call("reset")
	if _touch_actions.visible != want_actions:
		_touch_actions.visible = want_actions
	if _touch_mode_btn != null:
		var labels := ["摇杆", "点触", "双模"]
		var next_lbl: String = labels[mode]
		if _touch_mode_btn.text != next_lbl:
			_touch_mode_btn.text = next_lbl

func _cycle_touch_mode() -> void:
	if Game == null or Game.settings == null:
		return
	var next_mode := (clampi(int(Game.settings.touch_move_mode), 0, 2) + 1) % 3
	Game.settings.touch_move_mode = next_mode
	Game.settings.save()
	_touch_tap_armed = false
	_cancel_route()
	_sync_touch_mode()
	_refresh_key_hints()
	var tips := [
		"触控模式：虚拟摇杆（已关闭点地寻路，防误触）",
		"触控模式：点击寻路（已隐藏摇杆）",
		"触控模式：双模共存（摇杆区与滑动防误触）",
	]
	_flash_hint(tips[next_mode])

func _is_touch_ui_guarded(view_pos: Vector2) -> bool:
	if _stick != null and _stick.is_visible_in_tree():
		if _stick.has_method("blocks_point") and bool(_stick.call("blocks_point", view_pos)):
			return true
		if _stick.has_method("recently_released") and bool(_stick.call("recently_released", 250)):
			return true
	if _touch_actions != null and _touch_actions.is_visible_in_tree():
		if _touch_actions.get_global_rect().grow(28.0).has_point(view_pos):
			return true
	return false

func _walk_axis() -> Vector2:
	if _stick != null and _stick.is_visible_in_tree() and not _stick.axis.is_zero_approx():
		return _stick.axis
	return Game.controls.move_axis

func _has_manual_direction() -> bool:
	if not _walk_axis().is_zero_approx() or Game.controls.has_grid_step():
		return true
	for d in DIRS:
		if Input.is_action_pressed(d.action):
			return true
	return false

## 地图每一步实际沿菱形边走。横向、纵向推杆交替走相邻两条边，斜推沿单条边走。
func _steer(axis: Vector2, initial_t: float) -> bool:
	var sector := posmod(roundi(axis.angle() / (PI / 4.0)), 8)
	if sector != _stick_sector:
		_alternate_step = false
		_stick_sector = sector
	_cancel_route()
	var ring := [0, 1, 3, 2]
	var idx: int = ring[(sector >> 1) if sector % 2 == 0 else ((sector + 1) >> 1) % 4]
	if sector % 2 == 0:
		var other: int = ring[((sector >> 1) + 1) % 4]
		var step_a: int = other if _alternate_step else idx
		var step_b: int = idx if _alternate_step else other
		var candidate: Vector2i = map_view.player_cell + DIRS[step_a].delta
		if not map_view.can_walk(candidate.x, candidate.y) and (_is_submap() or _entrance_scene_at(candidate.x, candidate.y) < 0):
			var alternative: Vector2i = map_view.player_cell + DIRS[step_b].delta
			if map_view.can_walk(alternative.x, alternative.y):
				step_a = step_b
		idx = step_a
		_alternate_step = not _alternate_step
	return _try_step(idx, DIRS[idx].delta, initial_t)

func _try_begin_next_step(initial_t: float) -> bool:
	if _moving or _is_dialogue_open() or _is_modal_open() or _has_text_input_focus():
		return false
	if _movement_input_blocked():
		return false
	var axis := _walk_axis()
	if not axis.is_zero_approx():
		return _steer(axis, initial_t)
	var tap_only: bool = Game != null and Game.settings != null and int(Game.settings.walk_kind) == 1
	# 十字键与键盘共用四向走格和碰壁转身，只有摇杆走屏幕方向的 _steer。
	var grid_step: Vector2i = Game.controls.take_grid_step(tap_only)
	for dir_idx in DIRS.size():
		var d: Dictionary = DIRS[dir_idx]
		var move_hit: bool = Input.is_action_just_pressed(d.action) if tap_only else Input.is_action_pressed(d.action)
		if grid_step == d.delta or (grid_step == Vector2i.ZERO and move_hit):
			_cancel_route()
			return _try_step(dir_idx, d.delta, initial_t)
	if not _path.is_empty():
		return _step_path(initial_t)
	return false

## 取该格上的主动事件槽（没有返回空字典）。
func _event_at(cell: Vector2i) -> Dictionary:
	return map_view.active_event_at(cell)

## 该格是否存在任意触发事件（event1 / event2 / event3 > 0）。
func _any_trigger_at(cell: Vector2i) -> bool:
	if map_view == null:
		return false
	for e_v in map_view.events:
		if not (e_v is Dictionary):
			continue
		var e: Dictionary = e_v
		if int(e.get("x", -1)) != cell.x or int(e.get("y", -1)) != cell.y:
			continue
		if int(e.get("event1", 0)) > 0 or int(e.get("event2", 0)) > 0 or int(e.get("event3", 0)) > 0:
			return true
	return false

## 查找当前面向/脚下的主动事件槽；子地图正前方 1 格若为无触发事件的不可通行障碍（如客栈柜台），
## 自动向前多探 1 格（前方 2 格）查找带 event1 的 NPC 槽位。
func _facing_active_event(cell: Vector2i, dir_idx: int) -> Dictionary:
	if map_view == null:
		return {}
	var delta: Vector2i = DIRS[clampi(dir_idx, 0, DIRS.size() - 1)].delta
	var front: Vector2i = cell + delta
	var front_ev: Dictionary = _event_at(front)
	if not front_ev.is_empty():
		return front_ev
	var self_ev: Dictionary = _event_at(cell)
	if not self_ev.is_empty():
		return self_ev
	if _is_submap() and not map_view.can_walk(front.x, front.y) and not _any_trigger_at(front):
		var front2: Vector2i = front + delta
		var front2_ev: Dictionary = _event_at(front2)
		if not front2_ev.is_empty():
			return front2_ev
	return {}

## 面朝（或站在）可进场景入口或主动事件格时，刷新底部操作提示。
func _update_facing_hint() -> void:
	var front: Vector2i = map_view.player_cell + DIRS[clampi(map_view.player_dir, 0, DIRS.size() - 1)].delta
	if not _is_submap():
		var eid := _entrance_scene_at(front.x, front.y)
		if eid < 0:
			eid = _entrance_scene_at(map_view.player_cell.x, map_view.player_cell.y)
		if eid >= 0:
			var sname := String(ContentDB.get_scene(str(eid)).get("name", str(eid)))
			_flash_hint("空格 / Enter  进入「%s」" % sname)
			return
	if not _facing_active_event(map_view.player_cell, map_view.player_dir).is_empty():
		_flash_hint("空格 / Enter  互动")

## 原版移动边界（src: dream_v2_zh.lua:15517-15518 子图 1..size-2；5839-5840 主图 10..size-10）。
## 返回 (最小坐标, 最大坐标)，两个轴共用。
func _move_bounds() -> Vector2i:
	var lim: int = int(map_view.data.size)
	if _is_submap():
		return Vector2i(1, lim - 2)
	return Vector2i(10, lim - 10)

func _try_step(dir_idx: int, delta: Vector2i, initial_t: float = 0.0) -> bool:
	var target := map_view.player_cell + delta
	# 先转向再判通行：主动 / 物品事件要求「面朝相邻格」才触发，而 NPC / 建筑入口格本身不可走。
	if map_view.player_dir != dir_idx:
		map_view.player_dir = dir_idx
		map_view.queue_redraw()
	var mb := _move_bounds()
	target = Vector2i(clampi(target.x, mb.x, mb.y), clampi(target.y, mb.x, mb.y))
	if target == map_view.player_cell:
		_update_facing_hint()
		return false
	# 主地图入口判定（原版 CanMove / 主循环，src: dream_v2.lua:5780-5937）：
	# 进入条件为 0 的入口格对着按方向即切子图（不受建筑格阻挡影响）；
	# 条件为 1 返回 -1，退回普通走格判定（可走格走上去不触发，建筑格被挡）。
	if not _is_submap():
		var entrance_id := _entrance_scene_at(target.x, target.y)
		if entrance_id >= 0:
			_cancel_route()
			_mouse_down = false
			map_view.player_moving = false
			_moving = true
			_go_submap(str(entrance_id))
			return false
	if not map_view.can_walk(target.x, target.y):
		if not _is_submap():
			var info := _find_building_entrance(target)
			var kind := String(info.get("kind", "none"))
			if kind == "locked":
				_flash_hint("「%s」暂未开放（需先在寻梦阁拜师或推进剧情解锁）" % String(info.get("name", "")))
				return false
			elif kind == "open":
				var door: Vector2i = info.get("cell", target)
				_flash_hint("请从「%s」正门 (%d,%d) 进入，或直接鼠标点击建筑" % [String(info.get("name", "")), door.x, door.y])
				return false
		_flash_hint("空格 / Enter  互动" if not _facing_active_event(map_view.player_cell, map_view.player_dir).is_empty() else "前方不可通行")
		_update_facing_hint()
		return false
	_step_from = map_view.player_world
	_step_to = map_view.cell_anchor(target.x, target.y)
	_step_target = target
	_step_t = clampf(initial_t, 0.0, WALK_TIME * 0.9)
	_step_active = true
	_moving = true
	map_view.player_moving = true
	_start_step_followers(dir_idx)
	if _step_t > 0.0:
		var frac: float = clampf(_step_t / WALK_TIME, 0.0, 1.0)
		map_view.player_world = _step_from.lerp(_step_to, frac)
		_lerp_followers(frac)
	return true

# ---------------- 点击寻路（BFS，四向，复用连续步进与朝向动画） ----------------

func _step_path(initial_t: float = 0.0) -> bool:
	var nxt: Vector2i = _path.pop_front()
	var delta := nxt - map_view.player_cell
	var idx := -1
	for i in DIRS.size():
		if DIRS[i].delta == delta:
			idx = i
			break
	if idx < 0:
		_cancel_route()
		return false
	if _try_step(idx, delta, initial_t):
		return true
	_cancel_route()
	return false

func _set_hand_cursor(enabled: bool) -> void:
	if _hand_cursor == enabled:
		return
	_hand_cursor = enabled
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if enabled else Input.CURSOR_ARROW)

func _on_mouse_left_window() -> void:
	_mouse_pos = Vector2(-1, -1)
	_set_hand_cursor(false)

## 相机移动时，鼠标即使静止，下面的对象也可能改变。界面控件沿用自己的光标。
func _update_map_cursor() -> void:
	var vp := get_viewport()
	if MobileUI.active or Game.controls.pad_active or not _is_submap() or not pad_exploring() or vp.gui_get_hovered_control() != null:
		_set_hand_cursor(false)
		return
	var world := map_view.get_global_transform_with_canvas().affine_inverse() * _mouse_pos
	_set_hand_cursor(vp.get_visible_rect().has_point(_mouse_pos) and not map_view.active_sprite_at(world).is_empty())

func _approach_event(cur: Vector2i, ev: Dictionary) -> void:
	var target := Vector2i(ev.x, ev.y)
	# 可踩踏且带经过触发（如方源异蛊光球）的事件格直接走到格上，避免停在邻格无法收取。
	if map_view.can_walk(target.x, target.y) and int(ev.get("event3", 0)) > 0:
		if target != cur:
			_path = _compute_path(cur, target)
			if _path.is_empty():
				_flash_hint("无法到达该位置")
		return
	var stands := _walkable_neighbors(target)
	if target != cur and not stands.has(cur):
		_path = _route_to_any(cur, stands)
		if _path.is_empty() and int(ev.get("current_pic", 0)) > 0:
			# 掌柜可能被柜台围住，只接受原有确认键也能触发的隔柜位置。
			stands.clear()
			for i in DIRS.size():
				var p: Vector2i = target - DIRS[i].delta * 2
				if map_view.can_walk(p.x, p.y) and _facing_active_event(p, i) == ev:
					stands.append(p)
			_path = _route_to_any(cur, stands)
		if _path.is_empty() and not stands.has(cur):
			_flash_hint("无法走到互动位置")
			return
	_pending_click = {"scene": Game.current_submap_id, "cell": target, "slot": ev.slot, "event1": ev.event1}
	if _path.is_empty() and not _step_active:
		_finish_click()

func _finish_click() -> void:
	var intent := _pending_click
	_cancel_route()
	if not pad_exploring() or Game.current_submap_id != intent.scene:
		return
	if Game.event_ctx != null and Game.event_ctx.slots_version != _slots_version:
		_refresh_event_slots()
	var target: Vector2i = intent.cell
	var cell := map_view.player_cell
	var ev := _event_at(target)
	if ev.is_empty() or ev.slot != intent.slot or ev.event1 != intent.event1:
		return
	_face_toward_cell(cell, target)
	var special: Dictionary = _gameplay.active_special_slot(Game.current_submap_id, cell, map_view.player_dir) if _gameplay != null else {}
	if not special.is_empty():
		_trigger_slot(special, 1)
		return
	if cell == target or _facing_active_event(cell, map_view.player_dir) == ev:
		_trigger_slot(ev, 1)

func _request_path_at(view_pos: Vector2, activate: bool = true) -> void:
	if _is_modal_open() or _is_dialogue_open() or Game.is_scene_transitioning() or (_moving and not _step_active):
		return
	var world := map_view.get_global_transform_with_canvas().affine_inverse() * view_pos
	var cell := map_view.ground_cell(world)
	var sub := _is_submap()
	# 补间中的当前步必定先走完。后续队列从落脚点开始。
	var cur := _step_target if _step_active else map_view.player_cell
	_cancel_route()
	if sub and activate:
		var picked := map_view.active_sprite_at(world)
		if not picked.is_empty():
			_approach_event(cur, picked)
			return
	elif not sub and activate and _marker_layer != null:
		var door_hit: Vector2i = _marker_layer.sign_at(view_pos)
		if door_hit.x >= 0:
			cell = door_hit
	if not map_view.data.in_bounds(cell.x, cell.y):
		_flash_hint("已到地图边缘")
		return
	if not sub and activate:
		var info := _find_building_entrance(cell)
		var kind := String(info.get("kind", "none"))
		if kind == "locked":
			_flash_hint("「%s」暂未开放（需先在寻梦阁拜师或推进剧情解锁）" % String(info.get("name", "")))
			return
		if kind == "open":
			var sid := String(info.get("scene_id", ""))
			var door: Vector2i = info.get("cell", cell)
			if absi(cur.x - door.x) + absi(cur.y - door.y) <= 1:
				if _step_active:
					_pending_enter_scene = sid
					_pending_enter_cell = door
				else:
					_face_toward_cell(cur, door)
					_moving = true
					_go_submap(sid)
				return
			_path = _route_to_any(cur, _walkable_neighbors(door))
			if _path.is_empty():
				_flash_hint("无法到达「%s」门前" % String(info.get("name", sid)))
				return
			_pending_enter_scene = sid
			_pending_enter_cell = door
			_flash_hint("前往「%s」…" % String(info.get("name", sid)))
			return
	if cur == cell:
		return
	var ev := _event_at(cell) if sub else {}
	var on_event := not ev.is_empty()
	if not map_view.can_walk(cell.x, cell.y):
		# 不可通行但没有独立立绘的主动事件（例如地表/墙面机关或未命中装饰层时），点击后走近并自动互动。
		if sub and activate and on_event and int(ev.get("current_pic", 0)) <= 0:
			_approach_event(cur, ev)
			return
		var neighbors := _walkable_neighbors(cell)
		if neighbors.has(cur):
			if _step_active:
				_pending_face = cell
			else:
				_face_toward_cell(cur, cell)
				_update_facing_hint()
			return
		_path = _route_to_any(cur, neighbors)
		if not _path.is_empty():
			_pending_face = cell
			if not on_event:
				_flash_hint("该处有阻挡，前往相邻位置")
			return
	else:
		_path = _compute_path(cur, cell)
	if _path.is_empty():
		_flash_hint("无法到达该位置")

func _walkable_neighbors(cell: Vector2i) -> Array:
	var result: Array = []
	for d in DIRS:
		var p: Vector2i = cell + d.delta
		if map_view.can_walk(p.x, p.y):
			result.append(p)
	return result

func _compute_path(from: Vector2i, to: Vector2i) -> Array:
	return _route_to_any(from, [to])

## 一次四向 BFS 即可选出最短的可达门前路径。队头使用游标，避免反复移动整列。
func _route_to_any(from: Vector2i, targets: Array) -> Array:
	var mb := _move_bounds()
	var goals := {}
	for t: Vector2i in targets:
		if t.x >= mb.x and t.y >= mb.x and t.x <= mb.y and t.y <= mb.y and map_view.can_walk(t.x, t.y):
			goals[t] = true
	if goals.is_empty() or goals.has(from):
		return []
	var prev := {from: from}
	var queue: Array[Vector2i] = [from]
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		for d in DIRS:
			var n: Vector2i = cur + d.delta
			if n.x < mb.x or n.y < mb.x or n.x > mb.y or n.y > mb.y or prev.has(n):
				continue
			if not map_view.can_walk(n.x, n.y):
				continue
			prev[n] = cur
			if goals.has(n):
				var rev: Array = []
				while n != from:
					rev.append(n)
					n = prev[n]
				rev.reverse()
				return rev
			queue.append(n)
	return []

func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_mouse_pos = event.position
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_mouse_down = false
	if event is InputEventScreenTouch and _stick != null and _stick.is_visible_in_tree() and _stick._finger >= 0:
		_touch_tap_armed = false
		if event.pressed and _tap_action != null and _tap_action.get_global_rect().has_point(event.position):
			get_viewport().set_input_as_handled()
			_check_active_event()

func _unhandled_input(event: InputEvent) -> void:
	if _is_dialogue_open():
		if _gameplay != null and _gameplay.dialogue != null and is_instance_valid(_gameplay.dialogue) and _gameplay.dialogue.is_history_open():
			return
		if not _has_text_input_focus() and event.is_action_pressed("interact"):
			_gameplay.advance_dialogue()
			get_viewport().set_input_as_handled()
		return
	if _has_text_input_focus():
		if event.is_action_pressed("ui_cancel") and _is_modal_open():
			_handle_modal_cancel()
			get_viewport().set_input_as_handled()
		return
	if _is_modal_open():
		if event.is_action_pressed("ui_cancel"):
			_handle_modal_cancel()
			get_viewport().set_input_as_handled()
		return
	if Game.is_scene_transitioning() or int(Engine.get_process_frames()) == _settings_closed_frame:
		return
	if event.is_action_pressed("return_home", false, true):
		get_viewport().set_input_as_handled()
		_return_home()
		return
	if event.is_action_pressed("toggle_events"):
		if _is_debug_mode():
			map_view.show_events = not map_view.show_events
			map_view.queue_redraw()
			_flash_hint("事件槽标记：%s" % ("开" if map_view.show_events else "关"))
		return
	if event.is_action_pressed("ui_cancel"):
		if int(Engine.get_process_frames()) == _settings_closed_frame:
			get_viewport().set_input_as_handled()
			return
		_toggle_status()
	elif event.is_action_pressed("quick_save", false, true):
		get_viewport().set_input_as_handled()
		_open_save()
	elif event.is_action_pressed("quick_load", false, true):
		get_viewport().set_input_as_handled()
		_open_load()
	elif event.is_action_pressed("interact"):
		_check_active_event()
	elif event.is_action_pressed("explore_transport", false, true):
		_toggle_transport()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("explore_minimap", false, true):
		_toggle_minimap()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("explore_system", false, true):
		_toggle_system()
		get_viewport().set_input_as_handled()
	else:
		for action: String in ["bag", "kungfu", "equip", "attr"]:
			if event.is_action_pressed("explore_" + action, false, true):
				_open_status_tab(action)
				get_viewport().set_input_as_handled()
				return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if MobileUI.active and not Game.controls.pad_active:
			var tmode := _touch_mode()
			if tmode == 0:
				_touch_tap_armed = false
				return
			if event.pressed:
				if _is_touch_ui_guarded(event.position):
					_touch_tap_armed = false
					return
				_touch_tap_armed = true
				_touch_tap_start = event.position
			else:
				var fire_tap := _touch_tap_armed
				_touch_tap_armed = false
				if fire_tap and not _is_touch_ui_guarded(event.position) and _touch_tap_start.distance_to(event.position) < 28.0:
					_request_path_at(event.position)
			return
		if _stick != null and _stick.is_visible_in_tree() and (_stick._finger >= 0 or _stick.blocks_point(event.position)):
			return
		_mouse_down = event.pressed
		if event.pressed:
			_drag_point = event.position
			_request_path_at(event.position)
	elif event is InputEventMouseMotion:
		if MobileUI.active and not Game.controls.pad_active:
			if _touch_tap_armed and (_is_touch_ui_guarded(event.position) or _touch_tap_start.distance_to(event.position) >= 28.0):
				_touch_tap_armed = false
			return
		if _mouse_down and not MobileUI.active:
			_mouse_down = (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
			var drag_threshold: float = 24.0 if (not _pending_click.is_empty() or not _pending_enter_scene.is_empty()) else 10.0
			if _mouse_down and _drag_point.distance_to(event.position) >= drag_threshold:
				_drag_point = event.position
				_request_path_at(event.position, false)

func _handle_modal_cancel() -> void:
	if int(Engine.get_process_frames()) == _settings_closed_frame:
		return
	if _settings_panel != null and _settings_panel.visible:
		_settings_panel.hide()
		return
	if _system_panel != null and _system_panel.visible:
		_close_system()
		return
	if save_load_panel != null and save_load_panel.visible:
		save_load_panel.hide()
		return
	if transport_panel != null and transport_panel.visible:
		transport_panel.call("_cancel_or_hide")
		return
	if _is_team_select_open():
		return
	if event_panel != null and event_panel.visible:
		event_panel.hide()
		return
	if status_panel != null and status_panel.visible:
		status_panel.hide()

func _toggle_status() -> void:
	_cancel_route()
	_mouse_down = false
	if status_panel.visible:
		status_panel.hide()
	else:
		status_panel.show()

func _open_status_tab(tab: String) -> void:
	_cancel_route()
	_mouse_down = false
	if not status_panel.visible:
		status_panel.show()
	if status_panel.has_method("switch_tab"):
		status_panel.switch_tab(tab)

func _sync_hud_visibility() -> void:
	var hud: Control = get_node_or_null("UILayer/HUD") as Control
	if hud == null:
		return
	var hide_hud: bool = _is_dialogue_open() \
		or (save_load_panel != null and save_load_panel.visible) \
		or (status_panel != null and status_panel.visible) \
		or (transport_panel != null and transport_panel.visible) \
		or (event_panel != null and event_panel.visible) \
		or (_system_panel != null and _system_panel.visible) \
		or (_settings_panel != null and _settings_panel.visible) \
		or _is_team_select_open()
	hud.visible = not hide_hud
	if _minimap != null:
		_minimap.visible = (not hide_hud) and Game.settings.show_minimap
	if _loc_panel != null:
		_loc_panel.visible = _is_submap()
	if _loc_sub != null:
		_loc_sub.visible = _is_debug_mode() and _is_submap()
	if _coord_box != null:
		_coord_box.visible = _is_debug_mode()

func _on_status_panel_visibility_changed() -> void:
	_sync_hud_visibility()
	if status_panel != null and not status_panel.visible:
		_refresh_hud()

func _open_save() -> void:
	if not CheatSystemScript.is_flag("unlock_save_anywhere"):
		if Game != null and Game.event_ctx != null and FangyuanSystemScript.is_fangyuan(Game.event_ctx.base):
			var rem_fy: int = FangyuanSystemScript.remaining_cicada_inscriptions(Game.event_ctx.base)
			_flash_hint("天外之魔无自由存档权！请在行囊使用「春秋蝉」刻录光阴锚点（余 %d/3 次），退出时自动留存单槽休眠暂存。" % rem_fy)
			return
		if Game != null and Game.event_ctx != null and not RogueSystemScript.can_manual_save(Game.event_ctx.base):
			var rem: int = RogueSystemScript.picks_until_save(Game.event_ctx.base)
			_flash_hint("娱乐模式需再胜 %d 场重置卡池后才可存档（或在行囊使用「如梦令」强制开启存档）" % rem)
			return
	if _system_panel != null and _system_panel.visible:
		_close_system()
	if _settings_panel != null and _settings_panel.visible:
		_settings_panel.hide()
	if status_panel != null and status_panel.visible:
		status_panel.hide()
	if transport_panel != null and transport_panel.visible:
		transport_panel.hide()
	if event_panel != null and event_panel.visible:
		event_panel.hide()
	_cancel_route()
	_mouse_down = false
	var hud: Control = get_node_or_null("UILayer/HUD") as Control
	if hud != null:
		hud.visible = false
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return
	var thumb_img: Image = _capture_thumb_image()
	if save_load_panel != null:
		save_load_panel.call("set_pending_thumb", thumb_img)
		save_load_panel.open("save")

func _open_load() -> void:
	if not CheatSystemScript.is_flag("unlock_save_anywhere"):
		if Game != null and Game.event_ctx != null and FangyuanSystemScript.is_fangyuan(Game.event_ctx.base):
			_flash_hint("天外之魔禁止自由读档 SL！若已刻录光阴锚点，可在行囊催动「春秋蝉」逆转光阴。")
			return
	if _system_panel != null and _system_panel.visible:
		_close_system()
	if _settings_panel != null and _settings_panel.visible:
		_settings_panel.hide()
	if status_panel != null and status_panel.visible:
		status_panel.hide()
	if transport_panel != null and transport_panel.visible:
		transport_panel.hide()
	if event_panel != null and event_panel.visible:
		event_panel.hide()
	_cancel_route()
	_mouse_down = false
	if save_load_panel != null:
		save_load_panel.open("load")

func _capture_thumb_image() -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	var vp := get_viewport()
	if vp == null:
		return null
	var tex := vp.get_texture()
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null or img.is_empty():
		return null
	return img

func _toggle_minimap() -> void:
	Game.settings.show_minimap = not Game.settings.show_minimap
	Game.settings.save()
	_sync_hud_visibility()
	_flash_hint("小地图：%s" % ("开" if Game.settings.show_minimap else "关"))

# ---------------- HUD 构建 ----------------

func _build_hud() -> void:
	var hud: Control = $UILayer/HUD
	var theme := UITheme.make_sw_theme()
	hud.theme = theme

	# 顶部居中：宋瓷月白金边地名药丸（自适应贴字紧凑宽，大地图隐藏、子地图仅显示干净子地图名）
	var loc := PanelContainer.new()
	loc.name = "Location"
	_loc_panel = loc
	loc.anchor_left = 0.5
	loc.anchor_right = 0.5
	loc.anchor_top = 0.0
	loc.anchor_bottom = 0.0
	loc.offset_left = 0.0
	loc.offset_right = 0.0
	loc.offset_top = 18.0
	loc.offset_bottom = 52.0
	loc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	loc.custom_minimum_size = Vector2(0, 34)
	loc.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.88), Color(0.769, 0.604, 0.322, 0.45), 1, 14, 5))
	hud.add_child(loc)
	var loc_row := HBoxContainer.new()
	loc_row.add_theme_constant_override("separation", 8)
	loc_row.alignment = BoxContainer.ALIGNMENT_CENTER
	loc.add_child(loc_row)
	var red_dot := PanelContainer.new()
	red_dot.custom_minimum_size = Vector2(8, 8)
	red_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	red_dot.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_CINNABAR, UITheme.SW_CINNABAR, 0, 0, 0))
	loc_row.add_child(red_dot)
	_loc_name = Label.new()
	_loc_name.add_theme_font_size_override("font_size", 16)
	_loc_name.add_theme_color_override("font_color", UITheme.SW_INK)
	_loc_name.add_theme_font_override("font", UITheme.load_font())
	loc_row.add_child(_loc_name)
	var loc_sub := Label.new()
	_loc_sub = loc_sub
	loc_sub.add_theme_font_size_override("font_size", 12)
	loc_sub.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	loc_sub.visible = _is_debug_mode() and _is_submap()
	loc_row.add_child(loc_sub)
	loc.visible = _is_submap()

	# 入图场景名浮标（对齐原版 My_Enter_SubScene DrawStringsBox 1.5s，src: dream_v2_zh.lua:35334-35337）
	var banner := PanelContainer.new()
	banner.name = "SceneEntryBanner"
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.anchor_left = 0.5
	banner.anchor_right = 0.5
	banner.anchor_top = 0.0
	banner.anchor_bottom = 0.0
	banner.offset_left = 0.0
	banner.offset_right = 0.0
	banner.offset_top = 66.0
	banner.offset_bottom = 110.0
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.custom_minimum_size = Vector2(180, 44)
	banner.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.94),
		Color(UITheme.SW_BRASS, 0.80), 1, 28, 8, 12, 4))
	hud.add_child(banner)
	var banner_lbl := Label.new()
	banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_lbl.add_theme_font_size_override("font_size", 22)
	banner_lbl.add_theme_color_override("font_color", UITheme.SW_INK)
	banner_lbl.add_theme_font_override("font", UITheme.load_font())
	banner.add_child(banner_lbl)
	banner.hide()
	_scene_banner = banner
	_scene_banner_label = banner_lbl

	# 右上极简月白悬浮快捷工具栏
	var top_actions := HBoxContainer.new()
	top_actions.name = "TopActions"
	top_actions.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_actions.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top_actions.offset_right = -20.0
	top_actions.offset_top = 18.0
	top_actions.offset_bottom = 52.0
	top_actions.add_theme_constant_override("separation", 6)
	hud.add_child(top_actions)

	_return_btn = _hud_btn("回大地图", func(): _return_main(false), "ink")
	top_actions.add_child(_return_btn)
	top_actions.add_child(_hud_btn("存档", _open_save, "cinnabar"))
	top_actions.add_child(_hud_btn("读档", _open_load, "normal"))
	top_actions.add_child(_hud_btn("星盘", _toggle_status, "normal"))
	_transport_btn = _hud_btn("马车", _toggle_transport, "normal")
	top_actions.add_child(_transport_btn)
	top_actions.add_child(_hud_btn("舆图", _toggle_minimap, "normal"))
	top_actions.add_child(_hud_btn("系统", _toggle_system, "normal"))

	# 左上角：娱乐/肉鸽模式状态条（原版左上角绿/红「娱乐」存档状态徽记 + 当前天候 + 生效词条）
	_rogue_hud = HBoxContainer.new()
	_rogue_hud.name = "RogueHudStrip"
	_rogue_hud.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_rogue_hud.offset_left = 20.0
	_rogue_hud.offset_top = 18.0
	_rogue_hud.offset_bottom = 52.0
	_rogue_hud.add_theme_constant_override("separation", 6)
	_rogue_hud.visible = false
	hud.add_child(_rogue_hud)

	_rogue_save_pill = PanelContainer.new()
	_rogue_save_pill.custom_minimum_size = Vector2(0, 32)
	_rogue_hud.add_child(_rogue_save_pill)
	_rogue_save_label = Label.new()
	_rogue_save_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rogue_save_label.add_theme_font_override("font", UITheme.load_font())
	_rogue_save_label.add_theme_font_size_override("font_size", 13)
	_rogue_save_pill.add_child(_rogue_save_label)

	_rogue_chips_row = HBoxContainer.new()
	_rogue_chips_row.add_theme_constant_override("separation", 5)
	_rogue_hud.add_child(_rogue_chips_row)

	# 右上水镜舆图（按 Game.settings.show_minimap 显隐）
	_minimap = MinimapWidgetScript.new()
	_minimap.name = "Minimap"
	_minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_minimap.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_minimap.offset_right = -24.0
	_minimap.offset_top = 64.0
	_minimap.visible = Game.settings.show_minimap
	_minimap.close_requested.connect(func():
		Game.settings.show_minimap = false
		Game.settings.save()
		_minimap.hide())
	hud.add_child(_minimap)

	# 左下角：宋瓷青玉星盘主角仪（圆形头像徽章 + 轻盈月白半透明江湖丝带，释放左上角地图视野）
	var party := PanelContainer.new()
	party.name = "Party"
	party.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	party.offset_left = 20.0
	party.offset_right = 410.0
	party.offset_top = -138.0
	party.offset_bottom = -18.0
	party.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.88), Color(0.769, 0.604, 0.322, 0.50), 1, 14, 10, 26, 4))
	hud.add_child(party)

	var party_row := HBoxContainer.new()
	party_row.add_theme_constant_override("separation", 12)
	party_row.alignment = BoxContainer.ALIGNMENT_CENTER
	party.add_child(party_row)

	var av_btn := Button.new()
	av_btn.custom_minimum_size = Vector2(76, 76)
	av_btn.tooltip_text = "点击展开周天星盘 (Esc)"
	av_btn.add_theme_stylebox_override("normal", UITheme.sw_disc_style(false, false, true))
	av_btn.add_theme_stylebox_override("hover", UITheme.sw_disc_style(false, true, true))
	av_btn.add_theme_stylebox_override("pressed", UITheme.sw_disc_style(true, true, true))
	av_btn.pressed.connect(_toggle_status)
	party_row.add_child(av_btn)
	var avatar := TextureRect.new()
	avatar.set_anchors_preset(Control.PRESET_FULL_RECT)
	avatar.offset_left = 6
	avatar.offset_right = -6
	avatar.offset_top = 6
	avatar.offset_bottom = -6
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_party_avatar = avatar
	av_btn.add_child(avatar)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 4)
	party_row.add_child(info)
	_party_name = Label.new()
	_party_name.add_theme_font_size_override("font_size", 16)
	_party_name.add_theme_color_override("font_color", UITheme.SW_INK)
	info.add_child(_party_name)
	_hp_bar = ProgressBar.new()
	_hp_bar.custom_minimum_size = Vector2(210, 8)
	_hp_bar.show_percentage = false
	_style_hud_bar(_hp_bar, UITheme.SW_CINNABAR)
	info.add_child(_hp_bar)
	_mp_bar = ProgressBar.new()
	_mp_bar.custom_minimum_size = Vector2(210, 8)
	_mp_bar.show_percentage = false
	_style_hud_bar(_mp_bar, UITheme.SW_INK_SOFT)
	info.add_child(_mp_bar)
	_overview_row1 = Label.new()
	_overview_row1.add_theme_font_size_override("font_size", 12)
	_overview_row1.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	info.add_child(_overview_row1)
	_overview_row2 = Label.new()
	_overview_row2.add_theme_font_size_override("font_size", 11)
	_overview_row2.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	info.add_child(_overview_row2)

	# 右下：调试坐标卡（仅 --debug 显示）
	var coord_box := PanelContainer.new()
	coord_box.name = "Coord"
	_coord_box = coord_box
	coord_box.anchor_left = 1.0
	coord_box.anchor_top = 1.0
	coord_box.anchor_right = 1.0
	coord_box.anchor_bottom = 1.0
	coord_box.offset_left = -226
	coord_box.offset_top = -70
	coord_box.offset_right = -24
	coord_box.offset_bottom = -18
	coord_box.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.86), Color(0.769, 0.604, 0.322, 0.45), 1, 14, 8, 16, 3))
	coord_box.visible = _is_debug_mode()
	hud.add_child(coord_box)
	var coord_col := VBoxContainer.new()
	coord_col.add_theme_constant_override("separation", 2)
	coord_box.add_child(coord_col)
	_coord_label = Label.new()
	_coord_label.add_theme_font_size_override("font_size", 14)
	_coord_label.add_theme_color_override("font_color", UITheme.SW_INK)
	coord_col.add_child(_coord_label)
	_cell_label = Label.new()
	_cell_label.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	_cell_label.add_theme_font_size_override("font_size", 11)
	coord_col.add_child(_cell_label)

	# 底部居中：轻盈半透明快捷键提示条
	var hint_bar := PanelContainer.new()
	hint_bar.name = "Hint"
	hint_bar.anchor_left = 0.5
	hint_bar.anchor_right = 0.5
	hint_bar.anchor_top = 1.0
	hint_bar.anchor_bottom = 1.0
	hint_bar.offset_left = -316
	hint_bar.offset_right = 316
	hint_bar.offset_top = -58
	hint_bar.offset_bottom = -18
	hint_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint_bar.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY_PURE, 0.95), Color(UITheme.SW_BRASS, 0.58), 1, 16, 6))
	hud.add_child(hint_bar)
	_hint_groups = VBoxContainer.new()
	_hint_groups.add_theme_constant_override("separation", 4)
	hint_bar.add_child(_hint_groups)
	_hint_keys = HBoxContainer.new()
	_hint_keys.alignment = BoxContainer.ALIGNMENT_CENTER
	_hint_keys.add_theme_constant_override("separation", 19)
	_hint_groups.add_child(_hint_keys)
	_hint_optional_keys = HBoxContainer.new()
	_hint_optional_keys.alignment = BoxContainer.ALIGNMENT_CENTER
	_hint_optional_keys.add_theme_constant_override("separation", 14)
	_hint_groups.add_child(_hint_optional_keys)
	_refresh_key_hints()
	_hint_label = Label.new()
	_hint_label.hide()
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint_label.add_theme_font_size_override("font_size", 14)
	_hint_label.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	hint_bar.add_child(_hint_label)
	if MobileUI.active:
		MobileUI.protect_edges(hud)
		MobileUI.readable(top_actions, MobileUI.size_for(26, 21), MobileUI.size_for(72, 56))
		top_actions.offset_bottom = top_actions.offset_top + MobileUI.size_for(72, 56)
		_minimap.offset_top = top_actions.offset_bottom + 12
		party.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		party.offset_left = 20
		party.offset_top = 18
		party.offset_right = 420
		party.offset_bottom = 122
		_overview_row2.hide()
		_rogue_hud.offset_top = 165
		_rogue_hud.offset_bottom = 207
		_loc_name.add_theme_font_size_override("font_size", MobileUI.size_for(26, 21))
		MobileUI.readable(party, MobileUI.size_for(23, 18))
		_hint_label.add_theme_font_size_override("font_size", MobileUI.size_for(26, 20))
		_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint_bar.offset_left = -272
		hint_bar.offset_right = 272
		var actions := HBoxContainer.new()
		_touch_actions = actions
		_stick = preload("res://scripts/ui/touch_stick.gd").new()
		hud.add_child(_stick)
		actions.name = "TouchActions"
		actions.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		actions.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		actions.grow_vertical = Control.GROW_DIRECTION_BEGIN
		actions.offset_right = -48
		actions.offset_bottom = -52
		actions.add_theme_constant_override("separation", 18)
		hud.add_child(actions)
		var mode_btn := _hud_btn("摇杆", _cycle_touch_mode)
		_touch_mode_btn = mode_btn
		mode_btn.custom_minimum_size = Vector2(114, 78) if MobileUI.phone else Vector2(104, 70)
		mode_btn.size_flags_vertical = Control.SIZE_SHRINK_END
		mode_btn.modulate.a = 0.80
		actions.add_child(mode_btn)
		var home := _hud_btn("回阁", _return_home)
		home.custom_minimum_size = Vector2(118, 78) if MobileUI.phone else Vector2(108, 70)
		home.size_flags_vertical = Control.SIZE_SHRINK_END
		home.modulate.a = 0.78
		actions.add_child(home)
		var interact := _hud_btn("互动", _check_active_event, "cinnabar")
		_tap_action = interact
		interact.custom_minimum_size = Vector2(154, 114) if MobileUI.phone else Vector2(138, 94)
		interact.modulate.a = 0.88
		actions.add_child(interact)
		MobileUI.readable(actions, MobileUI.size_for(30, 24))
		_sync_touch_mode()
		_refresh_key_hints()

func _refresh_key_hints() -> void:
	if _hint_keys == null:
		return
	if Game.controls.pad_active:
		for child in _hint_keys.get_children():
			_hint_keys.remove_child(child)
			child.queue_free()
		var pad_hint := Label.new()
		pad_hint.text = "A 互动   X 星盘   Y 行囊   Start 系统"
		pad_hint.add_theme_font_size_override("font_size", 24 if MobileUI.active else 17)
		_hint_keys.add_child(pad_hint)
		_hint_optional_keys.hide()
		return
	if MobileUI.active:
		if _hint_keys.get_child_count() == 0:
			var tip := Label.new()
			_hint_keys.add_child(tip)
			_hint_optional_keys.hide()
		var tip_lbl := _hint_keys.get_child(0) as Label
		if tip_lbl != null:
			tip_lbl.add_theme_font_size_override("font_size", MobileUI.size_for(24, 19))
			var mode_hints := [
				"摇杆移动 · 右下互动",
				"点地寻路 · 点人互动",
				"摇杆移动 · 轻点寻路",
			]
			tip_lbl.text = mode_hints[_touch_mode()]
		return
	_rebuild_key_hint_row(_hint_keys, SettingsPanelScript.exploration_keys())
	_rebuild_key_hint_row(_hint_optional_keys, SettingsPanelScript.optional_keys())
	_hint_optional_keys.visible = _hint_optional_keys.get_child_count() > 0

func _rebuild_key_hint_row(row: HBoxContainer, pairs: Array) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()
	for pair in pairs:
		var group := HBoxContainer.new()
		group.add_theme_constant_override("separation", 6)
		row.add_child(group)
		var key := Label.new()
		key.text = pair[1]
		key.add_theme_font_size_override("font_size", 14)
		key.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
		key.add_theme_stylebox_override("normal", UITheme.sw_pill_style(
			UITheme.SW_INK_SOFT, Color.TRANSPARENT, 0, 8, 3))
		group.add_child(key)
		var title := Label.new()
		title.text = pair[0]
		title.add_theme_font_size_override("font_size", 15)
		title.add_theme_color_override("font_color", UITheme.SW_INK)
		group.add_child(title)

func _refresh_hud() -> void:
	var st := Game.state
	var h := ContentDB.get_hero()
	if h.is_empty():
		h = ContentDB.get_role("0")
	var hattr: Dictionary = h.get("attrs", {})
	var hname := ContentDB.display(h.get("name", st.name))
	var hlevel := int(h.get("level", st.level))
	var hp := _hud_int(hattr, "生命", st.hp)
	var hp_max := _hud_int(hattr, "生命最大值", st.hp_max)
	var mp := _hud_int(hattr, "内力", st.mp)
	var mp_max := _hud_int(hattr, "内力最大值", st.mp_max)
	if Game.event_ctx != null and Game.event_ctx.persons.has(0):
		var p0: Dictionary = Game.event_ctx.persons[0]
		if not String(p0.get("姓名", "")).is_empty():
			hname = String(p0["姓名"])
		hlevel = int(p0.get("等级", hlevel))
		hp = int(p0.get("生命", hp))
		hp_max = int(p0.get("生命最大值", hp_max))
		mp = int(p0.get("内力", mp))
		mp_max = int(p0.get("内力最大值", mp_max))
	if Game.event_ctx != null and FangyuanSystemScript.is_fangyuan(Game.event_ctx.base):
		var fy_rank := FangyuanSystemScript.rank_short(FangyuanSystemScript.current_rank(Game.event_ctx.base))
		_party_name.text = "%s · %s  Lv %d" % [hname, fy_rank, hlevel]
	else:
		_party_name.text = "%s  Lv %d" % [hname, hlevel]
	_refresh_hero_avatar()
	_hp_bar.max_value = maxi(hp_max, 1)
	_hp_bar.value = hp
	_mp_bar.max_value = maxi(mp_max, 1)
	_mp_bar.value = mp
	_loc_name.text = _current_scene_name()
	_return_btn.visible = _is_submap() and Game.current_submap_id != "104"
	_transport_btn.visible = not _is_submap()
	var p := map_view.player_cell
	var ship_tag := " · 乘船" if map_view.player_on_ship else ""
	_coord_label.text = "X %d · Y %d%s" % [p.x, p.y, ship_tag]
	var eid := map_view.data.earth_id(p.x, p.y)
	var sid := map_view.data.surface_id(p.x, p.y)
	var bid := map_view.data.building_id(p.x, p.y)
	_cell_label.text = "earth %d · surface %d · building %d" % [eid, sid, bid]
	if _minimap != null:
		_minimap.bind(map_view, _current_scene_name())
	_refresh_overview_labels()
	_refresh_rogue_hud()

func _refresh_rogue_hud() -> void:
	if _rogue_hud == null:
		return
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx != null and FangyuanSystemScript.is_fangyuan(ctx.base):
		_rogue_hud.visible = true
		var font_fy: Font = UITheme.load_font()
		var p0_fy: Dictionary = ctx.person(0)
		var rem_fy: int = FangyuanSystemScript.remaining_cicada_inscriptions(ctx.base)
		var has_anc: bool = FangyuanSystemScript.has_active_anchor(ctx.base)
		_rogue_save_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
			Color(0.11, 0.24, 0.22, 0.94) if has_anc else Color(0.18, 0.14, 0.18, 0.94),
			UITheme.SW_BRASS_LIGHT, 1, 12, 4))
		_rogue_save_label.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
		_rogue_save_label.text = "天外之魔 · %s" % FangyuanSystemScript.hud_summary(ctx.base, p0_fy)
		_rogue_save_pill.tooltip_text = "古月方源铁人模式：禁自由存档，行囊用「春秋蝉」刻录/回溯（余%d/3次）。已集凡蛊 %d/15、天书 %d/14。" % [
			rem_fy, FangyuanSystemScript.count_mortal_gu(ctx), FangyuanSystemScript.count_books(ctx)]
		for ch in _rogue_chips_row.get_children():
			_rogue_chips_row.remove_child(ch)
			ch.queue_free()
		var gu_chip := PanelContainer.new()
		gu_chip.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
			Color(UITheme.SW_IVORY_PURE, 0.90), UITheme.SW_CELADON_DEEP, 1, 9, 4))
		var gcl := Label.new()
		gcl.text = "凡蛊 %d/15 · 天书 %d/14" % [FangyuanSystemScript.count_mortal_gu(ctx), FangyuanSystemScript.count_books(ctx)]
		gcl.add_theme_font_override("font", font_fy)
		gcl.add_theme_font_size_override("font_size", 12)
		gcl.add_theme_color_override("font_color", UITheme.SW_INK)
		gu_chip.add_child(gcl)
		_rogue_chips_row.add_child(gu_chip)
		if _is_submap():
			var gu_spot := FangyuanStoryScript.active_scene_gu_slot(ctx, int(Game.current_submap_id))
			if not gu_spot.is_empty():
				var sc_chip := PanelContainer.new()
				sc_chip.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
					Color(0.86, 0.96, 0.90, 0.94), Color(0.14, 0.56, 0.42), 1, 9, 4))
				var scl := Label.new()
				scl.text = "◆ 感应到此地有异蛊灵机"
				scl.add_theme_font_override("font", font_fy)
				scl.add_theme_font_size_override("font_size", 12)
				scl.add_theme_color_override("font_color", Color(0.08, 0.36, 0.26))
				sc_chip.add_child(scl)
				_rogue_chips_row.add_child(sc_chip)
		return
	if ctx == null or not RogueSystemScript.is_rogue_mode(ctx.base):
		_rogue_hud.visible = false
		return
	_rogue_hud.visible = true
	var font: Font = UITheme.load_font()
	var can_save: bool = RogueSystemScript.can_manual_save(ctx.base)
	var rem: int = RogueSystemScript.picks_until_save(ctx.base)
	var mode_tag: String = "娱单" if int(ctx.base.get("模式", 0)) == 3 else "娱乐"
	if can_save:
		_rogue_save_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
			Color(0.12, 0.44, 0.28, 0.92), UITheme.SW_BRASS_LIGHT, 1, 12, 4))
		_rogue_save_label.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
		_rogue_save_label.text = "%s · 可存档" % mode_tag
		_rogue_save_pill.tooltip_text = "当前处于娱乐模式可存档窗口，可自由存盘。"
	else:
		_rogue_save_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
			Color(UITheme.SW_CINNABAR, 0.92), UITheme.SW_BRASS_LIGHT, 1, 12, 4))
		_rogue_save_label.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
		_rogue_save_label.text = "%s · 禁存档(余%d战)" % [mode_tag, rem]
		_rogue_save_pill.tooltip_text = "再胜 %d 场完成肉鸽卡池重置后解锁存档，或在行囊中使用「如梦令」强制开启存档。" % rem

	for ch in _rogue_chips_row.get_children():
		_rogue_chips_row.remove_child(ch)
		ch.queue_free()

	var scene_status: int = 4 if _is_submap() else 2
	var sid_int: int = int(Game.current_submap_id) if _is_submap() and String(Game.current_submap_id).is_valid_int() else -1
	var w_id: int = RogueSystemScript.active_weather(ctx.base, scene_status, sid_int)
	if w_id >= 0:
		var wp := PanelContainer.new()
		wp.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
			Color(UITheme.SW_IVORY_PURE, 0.90), UITheme.SW_CELADON_DEEP, 1, 10, 4))
		wp.tooltip_text = RogueSystemScript.weather_hint(w_id)
		var wl := Label.new()
		wl.text = "天候·%s" % RogueSystemScript.weather_name(w_id)
		wl.add_theme_font_override("font", font)
		wl.add_theme_font_size_override("font_size", 12)
		wl.add_theme_color_override("font_color", UITheme.SW_INK)
		wp.add_child(wl)
		_rogue_chips_row.add_child(wp)

	for cid in RogueSystemScript.active_effects(ctx.base):
		var tier: String = String(RogueSystemScript.card_info(cid).get("tier", "normal"))
		var bg := Color(0.96, 0.90, 0.72, 0.92) if tier == "gold" else (Color(0.97, 0.86, 0.85, 0.92) if tier == "curse" else Color(UITheme.SW_IVORY_PURE, 0.90))
		var bd := UITheme.SW_BRASS if tier == "gold" else (UITheme.SW_CINNABAR if tier == "curse" else UITheme.SW_CELADON_DEEP)
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", UITheme.sw_pill_style(bg, bd, 1, 9, 4))
		chip.tooltip_text = RogueSystemScript.card_tooltip(cid)
		var cl := Label.new()
		cl.text = RogueSystemScript.card_name(cid)
		cl.add_theme_font_override("font", font)
		cl.add_theme_font_size_override("font_size", 12)
		cl.add_theme_color_override("font_color", UITheme.SW_INK)
		chip.add_child(cl)
		_rogue_chips_row.add_child(chip)

func _resolve_hero_head_id() -> String:
	if Game.event_ctx != null:
		var p0: Dictionary = Game.event_ctx.person(0)
		var raw_hid: Variant = p0.get("头像代号", -1)
		var hid_val: int = int(raw_hid) if raw_hid != null else -1
		if hid_val >= 0:
			return str(hid_val)
		var raw_sex: Variant = p0.get("性别", 0)
		var sex0: int = int(raw_sex) if raw_sex != null else 0
		var raw_bz: Variant = Game.event_ctx.base.get("标准", 0)
		var bz: int = int(raw_bz) if raw_bz != null else 0
		if bz > 0:
			return str((500 if sex0 == 1 else 280) + bz)
		var raw_sp: Variant = Game.event_ctx.base.get("特殊", 0)
		var sp: int = int(raw_sp) if raw_sp != null else 0
		if sp == 1:
			return "290" if sex0 == 0 else "368"
	var hero_raw: Variant = ContentDB.get_hero().get("head_id", "")
	var hero_hid: String = str(hero_raw).strip_edges() if hero_raw != null else ""
	if not hero_hid.is_empty():
		return hero_hid
	var role_raw: Variant = ContentDB.get_role("0").get("head_id", "")
	return str(role_raw).strip_edges() if role_raw != null else ""

func _refresh_hero_avatar() -> void:
	if _party_avatar == null:
		return
	var hid: String = _resolve_hero_head_id()
	if hid == _party_avatar_id and _party_avatar.texture != null:
		return
	_party_avatar_id = hid
	if hid.is_empty():
		_party_avatar.texture = null
		return
	var portrait: Texture2D = AssetLoader.load_first(PackedStringArray(["portraits/head/%s.png" % hid]))
	_party_avatar.texture = portrait

func _refresh_overview_labels() -> void:
	if _overview_row1 == null or _overview_row2 == null:
		return
	var morality := 50
	var gold := 0
	var tianshu := 0
	if Game.event_ctx != null:
		gold = Game.event_ctx.gold
		tianshu = int(Game.event_ctx.base.get("天书数量", 0))
		if Game.event_ctx.persons.has(0):
			morality = int(Game.event_ctx.persons[0].get("品德", 50))
	var diff := String(Game.new_game_config.get("difficulty", "入门"))
	var week := int(Game.new_game_config.get("week", 1))
	var hkind := String(Game.new_game_config.get("hero_kind", "标准"))
	var mode := String(Game.new_game_config.get("mode", "普通"))
	_overview_row1.text = "正邪 %d  ·  银两 %d  ·  江湖 %s" % [morality, gold, Game.format_play_time()]
	_overview_row2.text = "%s · %d周目 · 天书 %d · %s/%s" % [diff, week, tianshu, hkind, mode]
	if MobileUI.active:
		_overview_row1.text = "银两 %d · 天书 %d · %s" % [gold, tianshu, diff]

func _style_hud_bar(bar: ProgressBar, fill_col: Color) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.88, 0.86, 0.81, 0.94)
	bg.border_color = Color(0.769, 0.604, 0.322, 0.35)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(999)
	var fl := StyleBoxFlat.new()
	fl.bg_color = fill_col
	fl.set_corner_radius_all(999)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fl)

func _hud_btn(label: String, cb: Callable, kind: String = "normal") -> Button:
	var b := Button.new()
	b.text = label
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 34)
	b.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(b, kind, 11, 5)
	b.pressed.connect(cb)
	return b

func _flash_hint(text: String) -> void:
	if _hint_label:
		_hint_groups.hide()
		_hint_label.text = text.replace("空格 / Enter  互动", "点互动交谈").replace("空格 / Enter  ", "点互动 ").replace("鼠标点击", "点选") if MobileUI.active else text
		_hint_label.show()
		_hint_remaining = 2.5

func _show_scene_banner(scene_name: String) -> void:
	if _scene_banner == null or _scene_banner_label == null or scene_name.strip_edges().is_empty():
		return
	_scene_banner_label.text = scene_name
	_scene_banner.modulate.a = 1.0
	_scene_banner.show()
	_banner_remaining = SCENE_BANNER_DUR

func _is_debug_mode() -> bool:
	return OS.get_cmdline_args().has("--debug") or OS.get_cmdline_user_args().has("--debug")

func _has_text_input_focus() -> bool:
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	var fo: Control = vp.gui_get_focus_owner()
	if fo == null:
		return false
	if fo is LineEdit or fo is TextEdit or fo is SpinBox:
		return true
	return fo.get_parent() is SpinBox

func _is_modal_open() -> bool:
	return (status_panel != null and status_panel.visible) \
		or (transport_panel != null and transport_panel.visible) \
		or (event_panel != null and event_panel.visible) \
		or (save_load_panel != null and save_load_panel.visible) \
		or (_system_panel != null and _system_panel.visible) \
		or (_settings_panel != null and _settings_panel.visible) \
		or (Game != null and Game.is_cheat_panel_open()) \
		or _is_team_select_open() \
		or (_gameplay != null and _gameplay.dialogue != null and is_instance_valid(_gameplay.dialogue) and _gameplay.dialogue.is_history_open())

func _is_team_select_open() -> bool:
	return _team_select_panel != null and is_instance_valid(_team_select_panel) \
		and _team_select_panel.has_method("is_open") and bool(_team_select_panel.is_open())

# ---------------- 队伍跟随系统 ----------------

func _sync_followers_roster(reset_positions: bool = false) -> void:
	if map_view == null or map_view.data == null:
		return
	if Game.event_ctx == null:
		map_view.followers = []
		_trail.clear()
		_follower_lerps.clear()
		map_view.queue_redraw()
		return
	var cap: int = Game.settings.follow_sub if _is_submap() else Game.settings.follow_main
	cap = maxi(0, cap)
	var prev_by_pid: Dictionary = {}
	if not reset_positions:
		for old_v in map_view.followers:
			if old_v is Dictionary:
				var old_d: Dictionary = old_v
				prev_by_pid[int(old_d.get("pid", -1))] = old_d
	var next_followers: Array = []
	for slot_i in range(2, EventContext.TEAM_NUM + 1):
		if next_followers.size() >= cap:
			break
		var pid: int = Game.event_ctx.party_at(slot_i)
		if pid <= 0:
			continue
		var p: Dictionary = Game.event_ctx.person(pid)
		var raw_hid: Variant = p.get("头像代号", -1)
		var hid_num: int = int(raw_hid) if raw_hid != null else -1
		var head_id: String = str(hid_num) if hid_num >= 0 else ""
		var role: Dictionary = ContentDB.get_role(str(pid))
		if head_id.is_empty():
			head_id = str(role.get("head_id", "")).strip_edges()
		var raw_sex: Variant = p.get("性别", null)
		var sex: int = int(raw_sex) if raw_sex != null else int(role.get("sex", 0))
		var fcell: Vector2i = map_view.player_cell
		var fworld: Vector2 = map_view.player_world
		var fdir: int = map_view.player_dir
		var fstep: int = 0
		var fmoving: bool = false
		var fi: int = next_followers.size()
		if not reset_positions:
			if prev_by_pid.has(pid):
				var old_d: Dictionary = prev_by_pid[pid]
				var oc_v: Variant = old_d.get("cell", map_view.player_cell)
				var ow_v: Variant = old_d.get("world", map_view.player_world)
				fcell = oc_v if oc_v is Vector2i else map_view.player_cell
				fworld = ow_v if ow_v is Vector2 else map_view.player_world
				fdir = int(old_d.get("dir", map_view.player_dir))
				fstep = int(old_d.get("step", 0))
				fmoving = bool(old_d.get("moving", false))
			elif fi < _trail.size():
				var tr: Dictionary = _trail[fi]
				var tc_v: Variant = tr.get("cell", map_view.player_cell)
				fcell = tc_v if tc_v is Vector2i else map_view.player_cell
				fworld = map_view.cell_anchor(fcell.x, fcell.y)
				fdir = int(tr.get("dir", map_view.player_dir))
		next_followers.append({
			"pid": pid,
			"head_id": head_id,
			"sex": sex,
			"cell": fcell,
			"world": fworld,
			"dir": fdir,
			"step": fstep,
			"moving": fmoving,
		})
	if reset_positions:
		_trail.clear()
		_follower_lerps.clear()
	map_view.followers = next_followers
	map_view.queue_redraw()

func _start_step_followers(move_dir: int) -> void:
	if map_view == null or map_view.data == null:
		return
	_trail.push_front({"cell": map_view.player_cell, "dir": move_dir})
	if _trail.size() > 16:
		_trail.resize(16)
	_follower_lerps.clear()
	for k in range(map_view.followers.size()):
		var f_v: Variant = map_view.followers[k]
		if not (f_v is Dictionary):
			_follower_lerps.append({"from": Vector2.ZERO, "to": Vector2.ZERO, "cell": map_view.player_cell, "dir": move_dir})
			continue
		var f: Dictionary = f_v
		var fw_v: Variant = f.get("world", map_view.player_world)
		var from_w: Vector2 = fw_v if fw_v is Vector2 else map_view.player_world
		var target_cell: Vector2i = map_view.player_cell
		var target_dir: int = move_dir
		if k < _trail.size():
			var tr: Dictionary = _trail[k]
			var tc_v: Variant = tr.get("cell", map_view.player_cell)
			target_cell = tc_v if tc_v is Vector2i else map_view.player_cell
			target_dir = int(tr.get("dir", move_dir))
		else:
			var fc_v: Variant = f.get("cell", map_view.player_cell)
			target_cell = fc_v if fc_v is Vector2i else map_view.player_cell
			target_dir = int(f.get("dir", move_dir))
		var to_w: Vector2 = map_view.cell_anchor(target_cell.x, target_cell.y)
		var is_moving: bool = from_w.distance_squared_to(to_w) > 1.0
		f["dir"] = target_dir
		f["moving"] = is_moving
		_follower_lerps.append({
			"from": from_w,
			"to": to_w,
			"cell": target_cell,
			"dir": target_dir,
		})

func _lerp_followers(t: float) -> void:
	if map_view == null:
		return
	var n: int = mini(map_view.followers.size(), _follower_lerps.size())
	for k in range(n):
		var f_v: Variant = map_view.followers[k]
		if not (f_v is Dictionary):
			continue
		var f: Dictionary = f_v
		var ld: Dictionary = _follower_lerps[k]
		var from_v: Variant = ld.get("from", Vector2.ZERO)
		var to_v: Variant = ld.get("to", Vector2.ZERO)
		var from_w: Vector2 = from_v if from_v is Vector2 else Vector2.ZERO
		var to_w: Vector2 = to_v if to_v is Vector2 else Vector2.ZERO
		if from_w.distance_squared_to(to_w) > 1.0:
			f["world"] = from_w.lerp(to_w, t)

func _finish_follower_step() -> void:
	if map_view == null:
		return
	var n: int = mini(map_view.followers.size(), _follower_lerps.size())
	for k in range(n):
		var f_v: Variant = map_view.followers[k]
		if not (f_v is Dictionary):
			continue
		var f: Dictionary = f_v
		var ld: Dictionary = _follower_lerps[k]
		var to_v: Variant = ld.get("to", map_view.player_world)
		var cell_v: Variant = ld.get("cell", map_view.player_cell)
		f["world"] = to_v if to_v is Vector2 else map_view.player_world
		f["cell"] = cell_v if cell_v is Vector2i else map_view.player_cell
		f["moving"] = false
	map_view.queue_redraw()

func clear_followers() -> void:
	_trail.clear()
	_follower_lerps.clear()
	if map_view == null:
		return
	for fi in range(map_view.followers.size()):
		var f_v: Variant = map_view.followers[fi]
		if not (f_v is Dictionary):
			continue
		var f: Dictionary = f_v
		f["cell"] = map_view.player_cell
		f["world"] = map_view.player_world
		f["dir"] = map_view.player_dir
		f["step"] = 0
		f["moving"] = false
	map_view.queue_redraw()

# ---------------- 剧情导演接口（供 EventGameplay 调度） ----------------

func cutscene_begin() -> void:
	if map_view == null:
		return
	map_view.followers_visible = false

func cutscene_matches_scene(sid: int) -> bool:
	return Game.current_submap_id == str(sid) if sid >= 0 else not _is_submap()

func cutscene_set_grid(sid: int, x: int, y: int, level: int, raw_pic: int) -> void:
	if map_view != null and cutscene_matches_scene(sid):
		map_view.apply_scene_grid(x, y, level, raw_pic)

## 剧情途中载入目标子地图，继续在同一 Explore 节点及 EventGameplay 上运行。
## 与正常进图不同，入口槽、出口、鼠标寻路和开场事件一律不自动触发。
func cutscene_init_scene(sid: int, x: int, y: int, dir: int, show_name: int, skipping: bool = false) -> bool:
	if map_view == null or sid < 0:
		return false
	var block := str(sid)
	var rel := "maps/sub/%s/map.json" % block
	if not FileAccess.file_exists(AssetLoader.resolve(rel)):
		return false
	if not _is_submap():
		Game.return_main_pos = map_view.player_cell
		Game.return_main_scene_id = block
		Game.return_main_label = ""
	else:
		var target: Dictionary = ContentDB.get_scene(block)
		if bool(target.get("has_main_map_entrance", false)) and block != Game.return_main_scene_id:
			Game.return_main_pos = Vector2i(-1, -1)
			Game.return_main_scene_id = ""
	if _cutscene_cam_tween != null and is_instance_valid(_cutscene_cam_tween):
		_cutscene_cam_tween.kill()
	_cutscene_cam_tween = null
	_cutscene_cam_active = false
	_cutscene_cam_offset = Vector2.ZERO
	_cutscene_pan_delta = Vector2i.ZERO
	_cancel_route()
	_mouse_down = false
	_step_active = false
	_moving = false
	_cutscene_walk_active = false
	Game.current_submap_id = block
	Game.pending_main_pos = Vector2i(-1, -1)
	Game.pending_submap_pos = Vector2i(x, y)
	Game.pending_submap_dir = -1
	Game.pending_enter_trigger = false
	map_view.events = []
	map_view.load_map(rel)
	var landing := Vector2i(x, y)
	if map_view.data.in_bounds(x, y):
		map_view.place_player(landing, map_view.cell_anchor(x, y))
	map_view.player_dir = clampi(dir, 0, DIRS.size() - 1)
	map_view.player_step = 0
	map_view.player_moving = false
	_cutscene_hide_hero = Game.event_ctx != null and Game.event_ctx.my_pic < 0.0
	map_view.player_visible = not _cutscene_hide_hero
	map_view.followers_visible = false
	_arrive_cell = map_view.player_cell
	_portal_armed = false
	_refresh_event_slots()
	_sync_followers_roster(true)
	_sync_ctx_player()
	if dir < 0 and Game.event_ctx != null:
		Game.event_ctx.base["人方向"] = dir
	if camera != null:
		camera.position_smoothing_enabled = false
		camera.global_position = map_view.player_world
		camera.reset_smoothing()
		_cam_snap_frames = 3
	_cutscene_cam_world = map_view.player_world
	_play_bgm_for_scene()
	_refresh_hud()
	_sync_hud_visibility()
	if show_name == 1 and not skipping and DisplayServer.get_name() != "headless":
		await get_tree().process_frame
	return true

func cutscene_player_visible(show_player: bool) -> void:
	if map_view == null:
		return
	_cutscene_hide_hero = not show_player
	map_view.player_visible = show_player

func cutscene_refresh_slots() -> void:
	_refresh_event_slots()
	if map_view != null:
		map_view.queue_redraw()
	_sync_followers_roster(false)

func cutscene_teleport(x: int, y: int) -> void:
	if map_view == null or map_view.data == null:
		return
	if _cutscene_cam_tween != null and is_instance_valid(_cutscene_cam_tween):
		_cutscene_cam_tween.kill()
		_cutscene_cam_tween = null
	_cutscene_pan_delta = Vector2i.ZERO
	_cutscene_cam_active = false
	_cutscene_cam_offset = Vector2.ZERO
	var max_idx: int = maxi(0, map_view.data.size - 1)
	var tx: int = clampi(x, 0, max_idx)
	var ty: int = clampi(y, 0, max_idx)
	var cell := Vector2i(tx, ty)
	map_view.place_player(cell, map_view.cell_anchor(tx, ty))
	_arrive_cell = cell
	_portal_armed = false
	if camera != null:
		camera.global_position = map_view.player_world
		camera.reset_smoothing()
	_sync_ctx_player()
	_sync_followers_roster(true)

func cutscene_face(dir_v: int) -> void:
	if map_view == null:
		return
	if dir_v < 0:
		cutscene_player_visible(false)
		return
	cutscene_player_visible(true)
	map_view.player_dir = clampi(dir_v, 0, DIRS.size() - 1)
	map_view.queue_redraw()
	if Game.event_ctx != null:
		Game.event_ctx.base["人方向"] = map_view.player_dir

func cutscene_pan(from_x: int, from_y: int, to_x: int, to_y: int, duration: float = 0.55) -> void:
	if map_view == null or map_view.data == null:
		return
	var step_delta: Vector2i = Vector2i(to_x - from_x, to_y - from_y)
	_cutscene_pan_delta += step_delta
	if _gameplay != null and _gameplay.is_busy() and Game.event_ctx != null \
			and Game.event_ctx.scene_x == 0 and Game.event_ctx.scene_y == 0:
		_cutscene_pan_delta = Vector2i.ZERO
	var max_idx: int = maxi(0, map_view.data.size - 1)
	var target_raw: Vector2i = map_view.player_cell + _cutscene_pan_delta
	var tx: int = clampi(target_raw.x, 0, max_idx)
	var ty: int = clampi(target_raw.y, 0, max_idx)
	var to_cell := Vector2i(tx, ty)
	var to_world: Vector2 = map_view.cell_anchor(tx, ty)
	var returning_to_hero: bool = _cutscene_pan_delta == Vector2i.ZERO or to_cell == map_view.player_cell

	if _cutscene_cam_tween != null and is_instance_valid(_cutscene_cam_tween):
		_cutscene_cam_tween.kill()
		_cutscene_cam_tween = null

	if DisplayServer.get_name() == "headless" or duration <= 0.0:
		if returning_to_hero:
			_cutscene_pan_delta = Vector2i.ZERO
			_cutscene_cam_active = false
			_cutscene_cam_offset = Vector2.ZERO
			_cutscene_cam_world = map_view.player_world
		else:
			_cutscene_cam_active = true
			_cutscene_cam_world = to_world
			_cutscene_cam_offset = to_world - map_view.player_world
		if camera != null:
			camera.global_position = _cutscene_cam_world if _cutscene_cam_active else map_view.player_world
			camera.reset_smoothing()
		return

	var start_world: Vector2 = _cutscene_cam_world if _cutscene_cam_active else (
		camera.global_position if camera != null else map_view.player_world
	)
	_cutscene_cam_active = true
	_cutscene_cam_world = start_world
	_cutscene_cam_offset = to_world - map_view.player_world

	if start_world.distance_squared_to(to_world) > 1.0:
		var tw: Tween = create_tween()
		_cutscene_cam_tween = tw
		tw.set_trans(Tween.TRANS_SINE)
		tw.set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(self, "_cutscene_cam_world", to_world, maxf(0.15, duration))
		await tw.finished
		if not is_inside_tree():
			return
		_cutscene_cam_tween = null
	else:
		_cutscene_cam_world = to_world

	if returning_to_hero:
		_cutscene_pan_delta = Vector2i.ZERO
		_cutscene_cam_active = false
		_cutscene_cam_offset = Vector2.ZERO
		if camera != null:
			camera.global_position = map_view.player_world
			camera.reset_smoothing()

func cutscene_reset_camera() -> void:
	if _cutscene_cam_tween != null and is_instance_valid(_cutscene_cam_tween):
		_cutscene_cam_tween.kill()
	_cutscene_cam_tween = null
	_cutscene_pan_delta = Vector2i.ZERO
	if Game.event_ctx != null:
		Game.event_ctx.scene_x = 0
		Game.event_ctx.scene_y = 0
	var was_panned: bool = _cutscene_cam_active
	var from_world: Vector2 = _cutscene_cam_world
	_cutscene_cam_active = false
	_cutscene_hide_hero = false
	if map_view != null:
		map_view.player_visible = true
		map_view.followers_visible = true
		map_view.queue_redraw()
		_sync_followers_roster(true)
	if DisplayServer.get_name() != "headless" and was_panned and map_view != null \
			and from_world.distance_squared_to(map_view.player_world) > 4.0 and is_inside_tree():
		_cutscene_cam_offset = from_world - map_view.player_world
		_cutscene_cam_world = Vector2.ZERO
		var tw: Tween = create_tween()
		_cutscene_cam_tween = tw
		tw.set_trans(Tween.TRANS_SINE)
		tw.set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "_cutscene_cam_offset", Vector2.ZERO, 0.35)
		tw.finished.connect(func() -> void:
			_cutscene_cam_offset = Vector2.ZERO
			if _cutscene_cam_tween == tw:
				_cutscene_cam_tween = null
		)
	else:
		_cutscene_cam_offset = Vector2.ZERO
		_cutscene_cam_world = Vector2.ZERO
		if camera != null and map_view != null:
			camera.global_position = map_view.player_world
			camera.reset_smoothing()

func cutscene_walk(x1: int, y1: int, x2: int, y2: int) -> void:
	if map_view == null or map_view.data == null:
		return
	_cutscene_walk_active = true
	_cutscene_pan_delta = Vector2i.ZERO
	_cutscene_hide_hero = false
	map_view.player_visible = true
	_cutscene_cam_active = false
	_cutscene_cam_offset = Vector2.ZERO
	if _cutscene_cam_tween != null and is_instance_valid(_cutscene_cam_tween):
		_cutscene_cam_tween.kill()
		_cutscene_cam_tween = null
	# 原版 instruct_30 使用两对参数的差值，从当前主角格逐步尝试通行。
	var instant: bool = DisplayServer.get_name() == "headless" or (_gameplay != null and _gameplay.is_skipping())
	var steps: Array[Vector2i] = []
	var dx: int = x2 - x1
	var dy: int = y2 - y1
	if Game.event_ctx != null:
		var actor_cell := Vector2i(int(Game.event_ctx.base.get("人X1", map_view.player_cell.x)), int(Game.event_ctx.base.get("人Y1", map_view.player_cell.y)))
		if actor_cell != map_view.player_cell and map_view.data.in_bounds(actor_cell.x, actor_cell.y):
			map_view.place_player(actor_cell, map_view.cell_anchor(actor_cell.x, actor_cell.y))
	for _i in range(absi(dx)):
		steps.append(Vector2i(signi(dx), 0))
	for _i in range(absi(dy)):
		steps.append(Vector2i(0, signi(dy)))
	for delta in steps:
		if not is_inside_tree():
			_cutscene_walk_active = false
			return
		var next_cell: Vector2i = map_view.player_cell + delta
		if _is_submap():
			next_cell.x = clampi(next_cell.x, 1, map_view.data.size - 2)
			next_cell.y = clampi(next_cell.y, 1, map_view.data.size - 2)
		var move_dir: int = map_view.player_dir
		for i in range(DIRS.size()):
			var d_row: Dictionary = DIRS[i]
			var d_vec: Variant = d_row.get("delta", Vector2i.ZERO)
			if d_vec is Vector2i and (d_vec as Vector2i) == delta:
				move_dir = i
				break
		map_view.player_dir = move_dir
		if not map_view.can_walk(next_cell.x, next_cell.y):
			continue
		if instant:
			map_view.place_player(next_cell, map_view.cell_anchor(next_cell.x, next_cell.y))
			continue
		map_view.player_moving = true
		var from_pos: Vector2 = map_view.player_world
		var to_pos: Vector2 = map_view.cell_anchor(next_cell.x, next_cell.y)
		var elapsed: float = 0.0
		var step_dur: float = 0.095
		while elapsed < step_dur:
			if not is_inside_tree():
				_cutscene_walk_active = false
				return
			await get_tree().process_frame
			if not is_inside_tree():
				_cutscene_walk_active = false
				return
			elapsed += get_process_delta_time()
			var frac: float = clampf(elapsed / step_dur, 0.0, 1.0)
			map_view.player_world = from_pos.lerp(to_pos, frac)
			if camera != null:
				camera.global_position = map_view.player_world
		map_view.place_player(next_cell, to_pos)
		if camera != null:
			camera.global_position = map_view.player_world
	map_view.player_moving = false
	_cutscene_walk_active = false
	_arrive_cell = map_view.player_cell
	_portal_armed = false
	_sync_ctx_player()
	if Game.event_ctx != null:
		Game.event_ctx.my_pic = float(map_view.player_dir * 7)
	map_view.queue_redraw()

func _find_event_slot(slot_id: int) -> Dictionary:
	if map_view == null:
		return {}
	var target_id: int = slot_id
	if target_id == -2 and Game.event_ctx != null:
		target_id = Game.event_ctx.cur_event
	for ev_v in map_view.events:
		if ev_v is Dictionary:
			var ev: Dictionary = ev_v
			if int(ev.get("slot", -1)) == target_id:
				return ev
	return {}

func _build_anim_seq(start_pic: int, end_pic: int) -> Array[int]:
	var seq: Array[int] = []
	if start_pic <= 0 or end_pic <= 0:
		return seq
	if start_pic == end_pic:
		seq.append(start_pic)
		return seq
	var diff: int = end_pic - start_pic
	var step: int = (2 if (diff & 1) == 0 else 1) * signi(diff)
	var cur: int = start_pic
	while seq.size() < 20:
		seq.append(cur)
		if cur == end_pic:
			break
		cur += step
		if (step > 0 and cur > end_pic) or (step < 0 and cur < end_pic):
			break
	return seq

func cutscene_animate(slot1: int, s1: int, e1: int, slot2: int = -1, s2: int = 0, e2: int = 0) -> void:
	if DisplayServer.get_name() == "headless" or (_gameplay != null and _gameplay.is_skipping()) or map_view == null:
		return
	var ev1: Dictionary = _find_event_slot(slot1)
	var ev2: Dictionary = _find_event_slot(slot2) if slot2 >= 0 else {}
	var seq1: Array[int] = _build_anim_seq(s1, e1) if not ev1.is_empty() else ([] as Array[int])
	var seq2: Array[int] = _build_anim_seq(s2, e2) if not ev2.is_empty() else ([] as Array[int])
	var total: int = mini(20, maxi(seq1.size(), seq2.size()))
	if total <= 0:
		return
	for i in range(total):
		if not is_inside_tree():
			return
		if not ev1.is_empty() and not seq1.is_empty():
			var p1: int = seq1[mini(i, seq1.size() - 1)]
			ev1["current_pic"] = p1
			ev1["begin_pic"] = p1
			ev1["end_pic"] = p1
		if not ev2.is_empty() and not seq2.is_empty():
			var p2: int = seq2[mini(i, seq2.size() - 1)]
			ev2["current_pic"] = p2
			ev2["begin_pic"] = p2
			ev2["end_pic"] = p2
		map_view.queue_redraw()
		await get_tree().create_timer(0.06).timeout
	if is_inside_tree():
		_refresh_event_slots()
		map_view.queue_redraw()

## 过场钩子：主角原地出招动作（fightaction 的轻量演出；无独立战斗帧表时做一次短促帧闪烁）。
func cutscene_fightaction() -> void:
	if DisplayServer.get_name() == "headless" or map_view == null:
		return
	if _gameplay != null and _gameplay.is_skipping():
		return
	for _i in 4:
		if not is_inside_tree():
			return
		map_view.queue_redraw()
		await get_tree().create_timer(0.09).timeout

# ---------------- 系统菜单与内嵌设置 ----------------

func _build_system_panel() -> void:
	var ui_layer: Node = get_node_or_null("UILayer")
	if ui_layer == null:
		return
	_system_panel = Control.new()
	_system_panel.name = "SystemPanel"
	_system_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_system_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_system_panel.theme = UITheme.make_sw_theme()
	_system_panel.hide()
	ui_layer.add_child(_system_panel)

	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.078, 0.145, 0.157, 0.45)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	_system_panel.add_child(veil)

	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.custom_minimum_size = Vector2(400, 0)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.97), UITheme.SW_BRASS, 1, 28, 24, 18, 8))
	_system_panel.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	card.add_child(col)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(hdr)
	var dot := PanelContainer.new()
	dot.custom_minimum_size = Vector2(8, 8)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_CINNABAR, UITheme.SW_CINNABAR, 0, 0, 0))
	hdr.add_child(dot)
	var title := Label.new()
	title.text = "江湖系统"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	hdr.add_child(title)

	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.color = Color(0.769, 0.604, 0.322, 0.35)
	col.add_child(sep)

	col.add_child(_sys_menu_btn("游戏设置", _open_settings_from_system, "celadon"))
	col.add_child(_sys_menu_btn("留卷存档", _open_save, "cinnabar"))
	col.add_child(_sys_menu_btn("启卷读档", _open_load, "normal"))
	# 原版大地图菜单（MMenu / Menu_Teaminfo / Menu_Thing）：医疗、解毒、队伍排序、物品整理
	col.add_child(_sys_menu_btn("医疗", _on_system_doctor, "normal"))
	col.add_child(_sys_menu_btn("解毒", _on_system_dec_poison, "normal"))
	col.add_child(_sys_menu_btn("队伍排序", _on_system_team_sort, "normal"))
	col.add_child(_sys_menu_btn("物品整理", _on_system_bag_sort, "normal"))
	col.add_child(_sys_menu_btn("同伴离队", _on_system_leave_team, "normal"))
	col.add_child(_sys_menu_btn("返回主菜单", func(): _show_system_confirm("main_menu", "确认返回主菜单？未保存进度将丢失"), "normal"))
	col.add_child(_sys_menu_btn("退出游戏", func(): _show_system_confirm("quit", "确认退出《逐梦江湖行》？"), "normal"))

	_sys_confirm_box = PanelContainer.new()
	_sys_confirm_box.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(0.96, 0.94, 0.89, 0.95), UITheme.SW_CINNABAR, 1, 14, 10, 12, 0))
	_sys_confirm_box.hide()
	col.add_child(_sys_confirm_box)
	var ccol := VBoxContainer.new()
	ccol.add_theme_constant_override("separation", 8)
	_sys_confirm_box.add_child(ccol)
	_sys_confirm_label = Label.new()
	_sys_confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sys_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sys_confirm_label.add_theme_font_size_override("font_size", 14)
	_sys_confirm_label.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	ccol.add_child(_sys_confirm_label)
	var crow := HBoxContainer.new()
	crow.alignment = BoxContainer.ALIGNMENT_CENTER
	crow.add_theme_constant_override("separation", 12)
	ccol.add_child(crow)
	var btn_ok := _hud_btn("确认", _confirm_system_action, "cinnabar")
	btn_ok.custom_minimum_size = Vector2(96, 34)
	var btn_cancel := _hud_btn("取消", _hide_system_confirm, "normal")
	btn_cancel.custom_minimum_size = Vector2(96, 34)
	crow.add_child(btn_ok)
	crow.add_child(btn_cancel)

	var resume_button := _sys_menu_btn("继续江湖 (Esc)", _close_system, "ink")
	col.add_child(resume_button)
	if MobileUI.active:
		resume_button.text = "继续江湖"
		card.custom_minimum_size.x = 720
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 18)
		grid.add_theme_constant_override("v_separation", 12)
		col.add_child(grid)
		col.move_child(grid, _sys_confirm_box.get_index())
		for item in col.get_children():
			if item is Button and item != resume_button:
				item.reparent(grid, false)
				item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		MobileUI.readable(card, MobileUI.size_for(25, 22), MobileUI.size_for(70, 60))
		btn_ok.custom_minimum_size.x = 200
		btn_cancel.custom_minimum_size.x = 200

	_settings_panel = SettingsPanelScript.new()
	_settings_panel.name = "ExploreSettingsPanel"
	_settings_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_settings_panel.visibility_changed.connect(_on_settings_panel_visibility_changed)
	_settings_panel.hide()
	ui_layer.add_child(_settings_panel)

func _sys_menu_btn(label: String, cb: Callable, kind: String = "normal") -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(0, 40)
	b.add_theme_font_size_override("font_size", 16)
	UITheme.style_sw_button(b, kind, 16, 8)
	b.pressed.connect(cb)
	return b

func _open_system() -> void:
	if _system_panel == null:
		return
	if status_panel != null and status_panel.visible:
		status_panel.hide()
	if transport_panel != null and transport_panel.visible:
		transport_panel.hide()
	if event_panel != null and event_panel.visible:
		event_panel.hide()
	if save_load_panel != null and save_load_panel.visible:
		save_load_panel.hide()
	_cancel_route()
	_mouse_down = false
	_hide_system_confirm()
	_system_panel.show()
	_sync_hud_visibility()

func _close_system() -> void:
	_hide_system_confirm()
	if _system_panel != null:
		_system_panel.hide()
	_sync_hud_visibility()

func _toggle_system() -> void:
	if _settings_panel != null and _settings_panel.visible:
		_settings_panel.hide()
		return
	if _system_panel != null and _system_panel.visible:
		_close_system()
	else:
		_open_system()

func _open_settings_from_system() -> void:
	if _settings_panel == null:
		return
	_hide_system_confirm()
	_settings_panel.show()
	_sync_hud_visibility()

func _on_settings_panel_visibility_changed() -> void:
	if _settings_panel != null and not _settings_panel.visible:
		_settings_closed_frame = int(Engine.get_process_frames())
	_sync_hud_visibility()

func _show_system_confirm(action: String, msg: String) -> void:
	_sys_confirm_action = action
	if _sys_confirm_label != null:
		_sys_confirm_label.text = msg
	if _sys_confirm_box != null:
		_sys_confirm_box.show()

func _hide_system_confirm() -> void:
	_sys_confirm_action = ""
	if _sys_confirm_box != null:
		_sys_confirm_box.hide()

func _confirm_system_action() -> void:
	var action: String = _sys_confirm_action
	_close_system()
	if Game != null and Game.event_ctx != null and FangyuanSystemScript.is_fangyuan(Game.event_ctx.base):
		var susp_payload: Dictionary = Game.capture_save_payload(
			_current_scene_name(), map_view.data.map_name, map_view.player_cell, map_view.player_dir)
		FangyuanSystemScript.save_exit_suspend(susp_payload, _capture_thumb_image())
	if action == "main_menu":
		Game.change_scene("res://scenes/main_menu.tscn")
	elif action == "quit":
		if Game.has_method("quit_game"):
			Game.call("quit_game")
		else:
			Game.request_quit()

## 古月方源：刻录春秋蝉光阴锚点（消耗 1 次次数，全流程限 3 次）
func fangyuan_inscribe_cicada() -> Dictionary:
	if Game == null or Game.event_ctx == null or map_view == null or map_view.data == null:
		return {"ok": false, "reason": "当前场景未就绪"}
	var payload: Dictionary = Game.capture_save_payload(
		_current_scene_name(), map_view.data.map_name, map_view.player_cell, map_view.player_dir)
	var res: Dictionary = FangyuanSystemScript.inscribe_anchor(Game.event_ctx, payload, _capture_thumb_image())
	_refresh_hud()
	return res

## 古月方源：催动春秋蝉逆转光阴（回档并施加黑棺厄运+天意狙击+银两折半）
func fangyuan_trigger_cicada_reversal() -> Dictionary:
	if Game == null or Game.event_ctx == null:
		return {"ok": false, "reason": "当前上下文不可用"}
	var res: Dictionary = FangyuanSystemScript.trigger_time_reversal(Game.event_ctx.base)
	if bool(res.get("ok", false)):
		var pl: Dictionary = res.get("payload", {})
		if not pl.is_empty():
			Game.apply_save_payload(pl, true)
	return res

# ---------------- 要求谁离队（原版 Menu_PersonExit → SelectTeamMenu → LeaveTeam(r, 2)） ----------------

func _on_system_leave_team() -> void:
	_close_system()
	await _open_leave_team_panel()

func _open_leave_team_panel() -> void:
	if _gameplay == null or Game.event_ctx == null:
		return
	if _is_team_select_open() or _moving or _step_active:
		return
	var ctx: EventContext = Game.event_ctx
	var team_ids: Array = []
	var names: Dictionary = {}
	var lives: Dictionary = {}
	for i in range(1, EventContext.TEAM_NUM + 1):
		var pid := ctx.party_at(i)
		team_ids.append(pid)
		if pid >= 0:
			names[pid] = ctx.person_name(pid)
			lives[pid] = ctx.attrib(pid, "生命")
	var entries: Array = MenuPanelActionsScript.team_entries(team_ids, names, lives, EventContext.TEAM_NUM)
	var layer: Node = get_node_or_null("UILayer")
	var host: Node = layer if layer != null else self
	var panel: Variant = TeamPanelScript.new()
	panel.name = "TeamSelectPanel"
	host.add_child(panel)
	_team_select_panel = panel
	_sync_hud_visibility()
	var slot: int = await panel.choose_team(entries, "要求谁离队", true)
	if _team_select_panel != null and is_instance_valid(_team_select_panel):
		_team_select_panel.queue_free()
	_team_select_panel = null
	_sync_hud_visibility()
	if slot <= 0:
		return
	await _do_leave_team(slot)

func _do_leave_team(slot: int) -> void:
	if _gameplay == null:
		return
	_gameplay.sync_scene(Game.current_submap_id, map_view.player_cell.x, map_view.player_cell.y, map_view.player_dir)
	_sync_hud_visibility()
	var res: Dictionary = await _gameplay.run_leave_team(slot)
	if not bool(res.get("ok", false)):
		_flash_hint(String(res.get("message", "")))
		return
	_refresh_event_slots()
	_sync_followers_roster(false)
	_refresh_hud()
	_sync_hud_visibility()

# ---------------- 大地图菜单：医疗 / 解毒 / 队伍排序 / 物品整理（Round 16） ----------------

## 弹出队伍选择面板（SelectTeamMenu 语义），返回 1 基槽号；取消返回 0。
## entry 可带 label 字段覆盖显示文本（原版 "%-10s%4d" 格式）。
func _pick_map_team_slot(entries: Array, title: String) -> int:
	if entries.is_empty():
		return 0
	if _is_team_select_open() or _moving or _step_active:
		return 0
	var layer: Node = get_node_or_null("UILayer")
	var host: Node = layer if layer != null else self
	var panel: Variant = TeamPanelScript.new()
	panel.name = "TeamSelectPanel"
	host.add_child(panel)
	_team_select_panel = panel
	_sync_hud_visibility()
	var slot: int = await panel.choose_team(entries, title, true)
	if _team_select_panel != null and is_instance_valid(_team_select_panel):
		_team_select_panel.queue_free()
	_team_select_panel = null
	_sync_hud_visibility()
	return slot

func _refresh_map_persons(reset_roster: bool = false) -> void:
	if reset_roster:
		_sync_followers_roster(true)
	else:
		_sync_followers_roster(false)
	_refresh_hud()
	if status_panel != null and status_panel.visible and status_panel.has_method("refresh"):
		status_panel.refresh()

func _on_system_doctor() -> void:
	_close_system()
	await _open_doctor_panel()

## 原版 Menu_Doctor（dream_v2_zh.lua:13141-13190）：
## 选 医疗能力>=20 的施术者 → 选目标 → ExecDoctor → 回复生命>0 时施术者体力 -2 → 结果提示。
func _open_doctor_panel() -> void:
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx == null or _gameplay == null:
		return
	var actors: Array = MapMenuActionsScript.doctor_actor_entries(ctx)
	var actor_slot: int = await _pick_map_team_slot(actors, "谁要使用医术")
	if actor_slot <= 0:
		return
	var actor_pid: int = ctx.party_at(actor_slot)
	if actor_pid < 0:
		return
	var targets: Array = MapMenuActionsScript.doctor_target_entries(ctx)
	var target_slot: int = await _pick_map_team_slot(targets, "要医治谁")
	if target_slot <= 0:
		return
	var target_pid: int = ctx.party_at(target_slot)
	if target_pid < 0:
		return
	var res: Dictionary = MapMenuActionsScript.exec_doctor(ctx, actor_pid, target_pid)
	_refresh_map_persons(false)
	_flash_hint(String(res.get("message", "")))
	await _gameplay.show_map_wait(String(res.get("message", "")))
	_sync_hud_visibility()

func _on_system_dec_poison() -> void:
	_close_system()
	await _open_dec_poison_panel()

## 原版 Menu_DecPoison（dream_v2_zh.lua:13191-13240）：
## 选 解毒能力>=20 的施术者 → 选目标 → ExecDecPoison → 结果提示（不扣体力）。
func _open_dec_poison_panel() -> void:
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx == null or _gameplay == null:
		return
	var actors: Array = MapMenuActionsScript.dec_poison_actor_entries(ctx)
	var actor_slot: int = await _pick_map_team_slot(actors, "谁要帮人解毒")
	if actor_slot <= 0:
		return
	var actor_pid: int = ctx.party_at(actor_slot)
	if actor_pid < 0:
		return
	var targets: Array = MapMenuActionsScript.dec_poison_target_entries(ctx)
	var target_slot: int = await _pick_map_team_slot(targets, "替谁解毒")
	if target_slot <= 0:
		return
	var target_pid: int = ctx.party_at(target_slot)
	if target_pid < 0:
		return
	var res: Dictionary = MapMenuActionsScript.exec_dec_poison(ctx, actor_pid, target_pid)
	_refresh_map_persons(false)
	_flash_hint(String(res.get("message", "")))
	await _gameplay.show_map_wait(String(res.get("message", "")))
	_sync_hud_visibility()

func _on_system_team_sort() -> void:
	_close_system()
	await _open_team_sort_panel()

## 原版 Menu_TZDY（dream_v2_zh.lua:7652-7713）：
## 队伍3>0 时选第一人（id>0、非锁定、生命>0）→ 选第二人（去掉第一人）→ 交换槽位并提示。
func _open_team_sort_panel() -> void:
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx == null or _gameplay == null:
		return
	var entries: Array = MapMenuActionsScript.team_sort_entries(ctx)
	if entries.is_empty():
		_flash_hint("队伍不足三人，或无人可调整位置")
		return
	var slot_a: int = await _pick_map_team_slot(entries, "需要调整谁的位置")
	if slot_a <= 0:
		return
	var pid_a: int = ctx.party_at(slot_a)
	var name_a: String = ctx.person_name(pid_a) if pid_a >= 0 else ""
	var entries2: Array = MapMenuActionsScript.team_sort_entries(ctx, slot_a)
	var slot_b: int = await _pick_map_team_slot(entries2, "%s和谁交换位置" % name_a)
	if slot_b <= 0 or slot_b == slot_a:
		return
	var res: Dictionary = MapMenuActionsScript.swap_team_slots(ctx, slot_a, slot_b)
	if not bool(res.get("changed", false)):
		return
	_refresh_map_persons(true)
	var msg: String = String(res.get("message", ""))
	_flash_hint(msg)
	await _gameplay.show_map_talk(msg, int(res.get("speaker_head", 0)), 1,
		String(res.get("speaker_name", "")), 1)
	_sync_hud_visibility()

func _on_system_bag_sort() -> void:
	_close_system()
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx == null or _gameplay == null:
		return
	var res: Dictionary = MapMenuActionsScript.organize_bag(ctx)
	var msgs: Array = res.get("messages", [])
	var msg: String = str(msgs[0]) if not msgs.is_empty() else "行囊整理完毕"
	_refresh_map_persons(false)
	_flash_hint(msg)
	await _gameplay.show_map_wait(msg)
	_sync_hud_visibility()

# ---------------- 内置修改器桥接接口 ----------------

func cheat_refresh_world() -> void:
	_refresh_event_slots()
	_sync_followers_roster(false)
	_refresh_hud()
	if status_panel != null and status_panel.visible and status_panel.has_method("refresh"):
		status_panel.refresh()

func cheat_teleport_submap(scene_id: String) -> void:
	if scene_id.is_empty():
		return
	_on_pick_scene(scene_id)

func cheat_return_main() -> void:
	if _is_submap():
		var saved_sub := Game.current_submap_id
		Game.pending_main_pos = _scene_exit_main_pos(saved_sub, false)
	Game.return_main_label = ""
	Game.current_submap_id = ""
	Game.pending_submap_pos = Vector2i(-1, -1)
	Game.pending_enter_trigger = false
	Game.change_scene("res://scenes/explore.tscn")

func cheat_teleport_cell(cell: Vector2i) -> void:
	if map_view == null or map_view.data == null:
		return
	var max_idx: int = maxi(0, map_view.data.size - 1)
	var tx: int = clampi(cell.x, 0, max_idx)
	var ty: int = clampi(cell.y, 0, max_idx)
	var dst := Vector2i(tx, ty)
	_cancel_route()
	_step_active = false
	_moving = false
	map_view.place_player(dst, map_view.cell_anchor(tx, ty))
	_arrive_cell = dst
	_portal_armed = false
	if camera != null:
		camera.global_position = map_view.player_world
		camera.reset_smoothing()
	_sync_ctx_player()
	_sync_followers_roster(true)
	_refresh_hud()
