## 隐藏内置修改器面板（「超级无敌修改器」· 宋瓷天青月白鎏金多页签工坊）。
## 由 Game 全局 CanvasLayer(90) 持有；未激活前绝不显示，激活后可跨主菜单 / 建角 / 探索 / 战斗全程调用。
class_name CheatPanel
extends Control

signal closed
signal locked_and_hidden
signal float_button_toggled(visible_flag: bool)

const CheatSystemScript := preload("res://scripts/data/cheat_system.gd")
const RogueSystemScript := preload("res://scripts/data/rogue_system.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const XiangxiangUnlockScript := preload("res://scripts/data/xiangxiang_unlock.gd")
const AchievementsScript := preload("res://scripts/data/achievements_system.gd")

const TABS: Array[Dictionary] = [
	{"id": "cheats", "label": "逆天改命", "sub": "战斗与全局开关"},
	{"id": "attrs",  "label": "人物属性", "sub": "能力 / 觉醒 / 改名"},
	{"id": "skills", "label": "武功绝学", "sub": "12格 / 先天 / 修炼"},
	{"id": "items",  "label": "行囊百宝", "sub": "银两 / 物品 / 礼包"},
	{"id": "party",  "label": "江湖同伴", "sub": "全角色招募与管理"},
	{"id": "world",  "label": "乾坤挪移", "sub": "传送 / 肉鸽 / 解锁"},
]

const WUGONG_CATS: Array[Dictionary] = [
	{"key": "all", "label": "全部"},
	{"key": "1", "label": "拳掌"},
	{"key": "2", "label": "指法"},
	{"key": "3", "label": "剑法"},
	{"key": "4", "label": "刀法"},
	{"key": "5", "label": "奇门"},
	{"key": "12", "label": "内功"},
	{"key": "11", "label": "轻功"},
	{"key": "gu", "label": "蛊术"},
]

const ITEM_CATS: Array[Dictionary] = [
	{"key": "all", "label": "全部"},
	{"key": "秘籍", "label": "秘籍"},
	{"key": "装备", "label": "装备"},
	{"key": "丹药", "label": "丹药"},
	{"key": "暗器", "label": "暗器"},
	{"key": "杂物", "label": "杂物"},
	{"key": "蛊虫", "label": "蛊虫"},
]

var _active_tab: String = "cheats"
var _tab_buttons: Dictionary = {}
var _body_host: VBoxContainer
var _ctx_badge: Label
var _toast_label: Label
var _selected_pid: int = 0
var _show_all_roles_in_attr: bool = false

## 搜索过滤状态（切页签后保留）
var _skill_query: String = ""
var _skill_cat: String = "all"
var _skill_target_slot: int = 0   # 0=自动空位, 1..12=指定格
var _skill_learn_level: int = 990
var _item_query: String = ""
var _item_cat: String = "all"
var _item_qty: int = 1
var _party_query: String = ""
var _scene_query: String = ""

## 搜索结果动态容器（避免每次按键重建 LineEdit 导致中文输入法失焦）
var _skill_count_lbl: Label = null
var _skill_list_col: VBoxContainer = null
var _item_count_lbl: Label = null
var _item_list_col: VBoxContainer = null
var _party_count_lbl: Label = null
var _party_list_col: VBoxContainer = null
var _scene_grid_box: GridContainer = null

## 属性页 SpinBox 引用
var _attr_spins: Dictionary = {}
var _attr_name_edit: LineEdit = null
var _attr_mp_type_opt: OptionButton = null
var _attr_dz_opt: OptionButton = null

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UITheme.make_sw_theme()
	_build_shell()
	hide()

func open_panel() -> void:
	_ensure_valid_pid()
	show()
	_refresh_header()
	_rebuild_tab()
	_set_toast("超级无敌修改器已就绪 · 游戏中随时按 F9 可呼出 / 关闭")

func close_panel() -> void:
	hide()
	closed.emit()

func _ctx() -> EventContext:
	if Game == null:
		return null
	return Game.event_ctx

func _battle() -> Node:
	if Game == null:
		return null
	var b: Node = Game.active_battle_scene
	if b != null and is_instance_valid(b):
		return b
	return null

func _explore_scene() -> Node:
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return null
	var cs: Node = tree.current_scene
	if cs.has_method("cheat_refresh_world"):
		return cs
	return null

func _notify_world_changed() -> void:
	var ex := _explore_scene()
	if ex != null:
		ex.call("cheat_refresh_world")
	var tree := get_tree()
	if tree != null and tree.current_scene != null:
		var cs: Node = tree.current_scene
		if cs.has_method("_populate_clone_options") and cs.has_method("_refresh"):
			cs.call("_populate_clone_options")
			cs.call("_refresh")

func _set_toast(msg: String) -> void:
	if _toast_label != null:
		_toast_label.text = "◆ " + msg

func _ensure_valid_pid() -> void:
	var ctx := _ctx()
	if ctx == null:
		_selected_pid = 0
		return
	if not ctx.persons.has(_selected_pid):
		_selected_pid = 0

# ==============================================================================
# 外壳构建（全屏响应式 MarginContainer + 顶栏 + 左侧导航 + 右侧滚动区 + 底栏提示）
# ==============================================================================

func _build_shell() -> void:
	var veil := ColorRect.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.05, 0.08, 0.09, 0.68)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(veil)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24 if MobileUI.active else 42)
	margin.add_theme_constant_override("margin_right", 24 if MobileUI.active else 42)
	margin.add_theme_constant_override("margin_top", 16 if MobileUI.active else 28)
	margin.add_theme_constant_override("margin_bottom", 16 if MobileUI.active else 28)
	add_child(margin)
	if MobileUI.active:
		MobileUI.protect_edges(margin)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.98),
		UITheme.SW_BRASS, 2, 20, 16, 20, 10))
	margin.add_child(card)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 12)
	root_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_child(root_col)

	# 顶部栏
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	root_col.add_child(head)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(44, 44)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 2, 4, 4))
	head.add_child(seal)
	var seal_lbl := Label.new()
	seal_lbl.text = "改"
	seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_lbl.add_theme_font_size_override("font_size", 20)
	seal_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(seal_lbl)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 2)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_box)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	title_box.add_child(title_row)
	var title := Label.new()
	title.text = "超级无敌修改器"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	title_row.add_child(title)

	var badge_pill := PanelContainer.new()
	badge_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_CELADON, 0.72), UITheme.SW_BRASS, 1, 12, 3))
	title_row.add_child(badge_pill)
	_ctx_badge = Label.new()
	_ctx_badge.add_theme_font_size_override("font_size", 12)
	_ctx_badge.add_theme_color_override("font_color", UITheme.SW_INK)
	badge_pill.add_child(_ctx_badge)

	var sub := Label.new()
	sub.text = "点悬浮窗或返回键呼出与收起 · 改写立即生效" if MobileUI.active else "隐藏内置调试工坊 · 随时按 F9 呼出或收起 · 改写立即生效"
	sub.clip_text = MobileUI.active
	sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if MobileUI.active else TextServer.OVERRUN_NO_TRIMMING
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	title_box.add_child(sub)

	var reset_btn := _make_btn("重置开关", func():
		CheatSystemScript.reset_all_flags()
		_rebuild_tab()
		_set_toast("已关闭全部金手指开关与开局预置"), "normal", 96, 36)
	head.add_child(reset_btn)

	var lock_btn := _make_btn("隐藏" if MobileUI.active else "锁定并隐藏", func():
		CheatSystemScript.lock_and_hide()
		close_panel()
		locked_and_hidden.emit(), "normal", 96 if MobileUI.active else 112, 36)
	head.add_child(lock_btn)

	var close_btn := _make_btn("关闭" if MobileUI.active else "关闭 (Esc/F9)", close_panel, "cinnabar", 96 if MobileUI.active else 136, 36)
	head.add_child(close_btn)

	root_col.add_child(_divider())

	# 中部双栏：左导航 | 右工作区
	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 14)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_col.add_child(mid)

	var nav_card := PanelContainer.new()
	nav_card.custom_minimum_size = Vector2(196, 0)
	nav_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nav_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.90), Color(UITheme.SW_BRASS, 0.44), 1, 10, 12, 16, 2))
	mid.add_child(nav_card)

	var nav_scroll := ScrollContainer.new()
	nav_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nav_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	nav_card.add_child(nav_scroll)

	var nav_col := VBoxContainer.new()
	nav_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_col.add_theme_constant_override("separation", 8)
	nav_scroll.add_child(nav_col)

	_tab_buttons.clear()
	for t_def in TABS:
		var tid: String = String(t_def["id"])
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(170, 56)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = "%s\n%s" % [String(t_def["label"]), String(t_def["sub"])]
		btn.add_theme_font_size_override("font_size", 14)
		btn.pressed.connect(_switch_tab.bind(tid))
		nav_col.add_child(btn)
		_tab_buttons[tid] = btn

	var right_card := PanelContainer.new()
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.72), Color(UITheme.SW_BRASS, 0.42), 1, 14, 12, 16, 2))
	mid.add_child(right_card)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_card.add_child(scroll)

	_body_host = VBoxContainer.new()
	_body_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_host.add_theme_constant_override("separation", 12)
	scroll.add_child(_body_host)

	# 底部即时状态栏
	var foot_pill := PanelContainer.new()
	foot_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_CELADON, 0.42), Color(UITheme.SW_BRASS, 0.45), 1, 16, 6))
	root_col.add_child(foot_pill)

	_toast_label = Label.new()
	_toast_label.text = "◆ 超级无敌修改器已激活"
	_toast_label.add_theme_font_size_override("font_size", 13)
	_toast_label.add_theme_color_override("font_color", UITheme.SW_INK)
	foot_pill.add_child(_toast_label)
	if MobileUI.active:
		nav_card.custom_minimum_size = Vector2(236, 0)
		MobileUI.touch_scroll(nav_scroll)
		MobileUI.touch_scroll(scroll)
		MobileUI.readable(card, MobileUI.size_for(22, 18), MobileUI.size_for(54, 46))

func _refresh_header() -> void:
	if _ctx_badge == null:
		return
	var b := _battle()
	var ctx := _ctx()
	if b != null:
		_ctx_badge.text = "战斗中" if MobileUI.active else "当前状态：战斗进行中（全战斗操控已就绪）"
	elif ctx != null:
		var hero_nm: String = ctx.person_name(0)
		if MobileUI.active:
			_ctx_badge.text = "江湖 · %s · 银两 %d" % [hero_nm if not hero_nm.is_empty() else "主角", ctx.gold]
		else:
			_ctx_badge.text = "当前状态：江湖中 · %s · 银两 %d" % [hero_nm if not hero_nm.is_empty() else "主角", ctx.gold]
	else:
		_ctx_badge.text = "未进存档（可预置）" if MobileUI.active else "当前状态：未进存档（全局开关 / 开局预置 / 全解锁可直接配置）"

func _switch_tab(tab_id: String) -> void:
	_active_tab = tab_id
	_rebuild_tab()

func _refresh_nav_styles() -> void:
	for k in _tab_buttons.keys():
		var tid: String = str(k)
		var btn: Button = _tab_buttons[tid] as Button
		if btn != null:
			UITheme.style_sw_button(btn, "ink" if tid == _active_tab else "normal", 14, 8)

func _clear_body() -> void:
	if _body_host == null:
		return
	for ch in _body_host.get_children():
		_body_host.remove_child(ch)
		ch.queue_free()

func _rebuild_tab() -> void:
	_refresh_header()
	_refresh_nav_styles()
	_clear_body()
	match _active_tab:
		"cheats": _build_tab_cheats()
		"attrs":  _build_tab_attrs()
		"skills": _build_tab_skills()
		"items":  _build_tab_items()
		"party":  _build_tab_party()
		"world":  _build_tab_world()
	if MobileUI.active and _body_host != null:
		MobileUI.readable(_body_host, MobileUI.size_for(22, 18), MobileUI.size_for(54, 46))

# ==============================================================================
# Tab 1: 逆天改命（全局开关 + 实时战斗操控 + 新档开局预置）
# ==============================================================================

func _build_tab_cheats() -> void:
	# 1. 实时战斗操控（仅战斗中可用）
	var battle := _battle()
	var b_card := _section_card(
		"当前战场即时操控" + ("（战斗中）" if battle != null else "（进入战斗后按 F9 即可随时启用）"),
		Color(0.84, 0.92, 0.88, 0.92) if battle != null else Color(UITheme.SW_IVORY_PURE, 0.78))
	var b_flow := HFlowContainer.new()
	b_flow.add_theme_constant_override("h_separation", 10)
	b_flow.add_theme_constant_override("v_separation", 8)
	b_card.add_child(b_flow)

	var btn_win := _make_btn("一键本战必胜", func():
		if CheatSystemScript.battle_instant_win(_battle()):
			_set_toast("已触发一键必胜！正在进入胜利结算")
			close_panel()
		else:
			_set_toast("当前不在可结算的战斗中"), "cinnabar", 148, 38)
	btn_win.disabled = battle == null
	b_flow.add_child(btn_win)

	var btn_heal_b := _make_btn("我方全员满血满内清异常", func():
		var n := CheatSystemScript.battle_restore_allies(_battle())
		_set_toast("已恢复我方 %d 名参战单位状态" % n), "celadon", 188, 38)
	btn_heal_b.disabled = battle == null
	b_flow.add_child(btn_heal_b)

	var btn_rage_b := _make_btn("我方满怒气+满集气", func():
		var n := CheatSystemScript.battle_boost_allies(_battle())
		_set_toast("已拉满我方 %d 名单位怒气与集气" % n), "ink", 168, 38)
	btn_rage_b.disabled = battle == null
	b_flow.add_child(btn_rage_b)

	var btn_weak_b := _make_btn("敌方全员残血 (HP=1)", func():
		var n := CheatSystemScript.battle_weaken_enemies(_battle())
		_set_toast("已将 %d 名敌方单位气血削至 1 点" % n), "normal", 168, 38)
	btn_weak_b.disabled = battle == null
	b_flow.add_child(btn_weak_b)

	var btn_frz_b := _make_btn("敌方集气清零+封穴拉满", func():
		var n := CheatSystemScript.battle_freeze_enemies(_battle())
		_set_toast("已清空 %d 名敌方集气并拉满封穴" % n), "normal", 182, 38)
	btn_frz_b.disabled = battle == null
	b_flow.add_child(btn_frz_b)

	# 2. 全局实时金手指开关
	var g_card := _section_card("全局战斗与系统开关（跨场景实时生效，开局前即可预设）")
	var g_grid := GridContainer.new()
	g_grid.columns = 1 if MobileUI.active else 2
	g_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g_grid.add_theme_constant_override("h_separation", 12)
	g_grid.add_theme_constant_override("v_separation", 8)
	g_card.add_child(g_grid)

	var toggle_defs: Array[Array] = [
		["god_mode", "我方无敌锁血", "战斗中我方承伤归零且不死"],
		["one_hit_kill", "我方一击必杀", "我方攻击命中敌方直接秒杀"],
		["inf_mp", "无限内力", "出招零耗内力，时序自动满内"],
		["inf_stamina", "无限体力", "出招不耗体力，常驻 100 体力"],
		["fast_atb", "我方光速集气", "我方时序集气速度 ×5 抢占先机"],
		["freeze_enemy_atb", "敌方集气冻结", "敌方时序集气完全停滞"],
		["always_crit_combo", "刀刀暴击 + 必连击", "我方出手必定暴击且触发连击"],
		["immune_debuff", "免疫全部异常", "每时序自动清除毒/伤/封/冰/灼/血/魅"],
		["ignore_train_req", "无视秘籍修炼限制", "无视资质/内属/自宫/方源隔离任意练功"],
		["unlock_save_anywhere", "解除自由存读档限制", "娱乐/娱单/古月方源模式也可随时 SL"],
	]
	for td in toggle_defs:
		var fk: String = String(td[0])
		var cb := CheckButton.new()
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if MobileUI.active:
			cb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cb.button_pressed = CheatSystemScript.is_flag(fk)
		cb.text = "%s  —  %s" % [String(td[1]), String(td[2])]
		cb.add_theme_font_size_override("font_size", 13)
		cb.toggled.connect(func(on: bool):
			CheatSystemScript.set_flag(fk, on)
			_set_toast("%s：%s" % [String(td[1]), "已开启" if on else "已关闭"]))
		g_grid.add_child(cb)

	# 战后经验倍率行
	var exp_row := HFlowContainer.new()
	exp_row.add_theme_constant_override("h_separation", 8)
	exp_row.add_theme_constant_override("v_separation", 8)
	g_card.add_child(exp_row)
	var exp_l := Label.new()
	exp_l.text = "战后经验与修炼点数倍率："
	exp_l.add_theme_font_size_override("font_size", 14)
	exp_l.add_theme_color_override("font_color", UITheme.SW_INK)
	exp_row.add_child(exp_l)
	var cur_mul: int = CheatSystemScript.get_exp_mult()
	for mul in [1, 2, 5, 10, 50, 100]:
		var mval: int = mul
		var mb := _make_btn("×%d" % mval, func():
			CheatSystemScript.set_flag("exp_mult", mval)
			_rebuild_tab()
			_set_toast("战后经验倍率已设为 ×%d" % mval),
			"ink" if cur_mul == mval else "normal", 62, 32)
		exp_row.add_child(mb)

	# 3. 新档开局预置礼包（开局面板时尤其方便）
	var p_card := _section_card("新档开局自动注入预置（在创建人物点击「开始闯荡江湖」时自动生效）")
	var p_row1 := HBoxContainer.new()
	p_row1.add_theme_constant_override("separation", 14)
	p_card.add_child(p_row1)

	p_row1.add_child(_inline_label("开局附赠银两："))
	var gold_spin := _make_spin(0, 9999999, 10000, int(CheatSystemScript.new_game_presets.get("bonus_gold", 0)), 140)
	gold_spin.value_changed.connect(func(v: float):
		CheatSystemScript.new_game_presets["bonus_gold"] = int(v))
	p_row1.add_child(gold_spin)
	p_row1.add_child(_make_btn("+10万", func():
		gold_spin.value = gold_spin.value + 100000
		_set_toast("已预设开局附赠银两 %d" % int(gold_spin.value)), "celadon", 76, 32))

	p_row1.add_child(_inline_label("开局自由属性点："))
	var fp_spin := _make_spin(0, 9999, 10, int(CheatSystemScript.new_game_presets.get("bonus_free_points", 0)), 110)
	fp_spin.value_changed.connect(func(v: float):
		CheatSystemScript.new_game_presets["bonus_free_points"] = int(v))
	p_row1.add_child(fp_spin)
	p_row1.add_child(_make_btn("+200", func():
		fp_spin.value = fp_spin.value + 200
		_set_toast("已预设开局自由属性点 %d" % int(fp_spin.value)), "celadon", 70, 32))

	var p_row2 := HFlowContainer.new()
	p_row2.add_theme_constant_override("h_separation", 10)
	p_row2.add_theme_constant_override("v_separation", 8)
	p_card.add_child(p_row2)
	for pdef in [
		["start_max_stats", "开局主角全属性拉满（30级 / 9999血内 / 500攻防轻 / 200六系）"],
		["start_pill_pack", "开局赠送顶级丹药大礼包（六大名药各 ×10）"],
		["start_all_books", "开局自带全部十四本天书"],
	]:
		var pk: String = String(pdef[0])
		var pcb := CheckButton.new()
		pcb.button_pressed = bool(CheatSystemScript.new_game_presets.get(pk, false))
		pcb.text = String(pdef[1])
		pcb.add_theme_font_size_override("font_size", 13)
		pcb.toggled.connect(func(on: bool):
			CheatSystemScript.new_game_presets[pk] = on
			_set_toast("开局预置已更新：%s" % ("开启" if on else "关闭")))
		p_row2.add_child(pcb)

# ==============================================================================
# Tab 2: 人物属性修改
# ==============================================================================

func _build_tab_attrs() -> void:
	var ctx := _ctx()
	if ctx == null:
		_add_no_ctx_notice()
		return
	_ensure_valid_pid()

	# 目标人物选择栏 + 一键快捷按钮
	var top_card := _section_card("选择修改目标与一键强化")
	var pick_row := HBoxContainer.new()
	pick_row.add_theme_constant_override("separation", 10)
	top_card.add_child(pick_row)

	pick_row.add_child(_inline_label("目标人物："))
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.custom_minimum_size = Vector2(260, 36)
	var pid_list: Array[int] = _build_person_selector_list(ctx, _show_all_roles_in_attr)
	var sel_idx: int = 0
	for i in pid_list.size():
		var pid: int = pid_list[i]
		var p: Dictionary = ctx.person(pid)
		var tag: String = "【主角】" if pid == 0 else ("【在队】" if ctx.in_team(pid) else "【NPC】")
		opt.add_item("%s #%d %s (Lv.%d)" % [tag, pid, String(p.get("姓名", "角色#%d" % pid)), int(p.get("等级", 1))])
		if pid == _selected_pid:
			sel_idx = i
	if not pid_list.is_empty():
		opt.select(sel_idx)
		_selected_pid = pid_list[sel_idx]
	opt.item_selected.connect(func(idx: int):
		if idx >= 0 and idx < pid_list.size():
			_selected_pid = pid_list[idx]
			_rebuild_tab())
	pick_row.add_child(opt)

	var all_cb := CheckButton.new()
	all_cb.text = "包含未入队角色"
	all_cb.button_pressed = _show_all_roles_in_attr
	all_cb.add_theme_font_size_override("font_size", 13)
	all_cb.toggled.connect(func(on: bool):
		_show_all_roles_in_attr = on
		_rebuild_tab())
	pick_row.add_child(all_cb)

	var quick_flow := HFlowContainer.new()
	quick_flow.add_theme_constant_override("h_separation", 8)
	quick_flow.add_theme_constant_override("v_separation", 8)
	top_card.add_child(quick_flow)

	quick_flow.add_child(_make_btn("全队回满血内清异常", func():
		var n := CheatSystemScript.heal_party(ctx)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("已恢复全队 %d 人气血、内力与体力" % n), "celadon", 162, 34))
	quick_flow.add_child(_make_btn("当前人物属性拉满", func():
		CheatSystemScript.max_person_stats(ctx, _selected_pid)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("已将 %s 核心与武学属性全部拉满" % ctx.person_name(_selected_pid)), "cinnabar", 150, 34))
	quick_flow.add_child(_make_btn("升级 +1", func():
		var g := CheatSystemScript.level_up_person(ctx, _selected_pid, 1)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("%s 提升 %d 级" % [ctx.person_name(_selected_pid), g]), "ink", 86, 34))
	quick_flow.add_child(_make_btn("升级 +10", func():
		var g := CheatSystemScript.level_up_person(ctx, _selected_pid, 10)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("%s 提升 %d 级" % [ctx.person_name(_selected_pid), g]), "ink", 92, 34))
	quick_flow.add_child(_make_btn("自由点 +100", func():
		CheatSystemScript.set_person_field(ctx, _selected_pid, "自由属性点", ctx.attrib(_selected_pid, "自由属性点") + 100)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("自由属性点 +100"), "normal", 112, 34))
	quick_flow.add_child(_make_btn("修炼点 +10万", func():
		var nxt := ctx.attrib(_selected_pid, "修炼点数") + 100000
		CheatSystemScript.set_person_field(ctx, _selected_pid, "修炼点数", nxt)
		CheatSystemScript.set_person_field(ctx, _selected_pid, "物品修炼点数", ctx.attrib(_selected_pid, "物品修炼点数") + 100000)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("修炼点数与物品修炼点数各 +100000"), "normal", 118, 34))
	quick_flow.add_child(_make_btn("品德 100 (正)", func():
		CheatSystemScript.set_person_field(ctx, _selected_pid, "品德", 100)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("品德已设为 100"), "normal", 112, 34))
	quick_flow.add_child(_make_btn("品德 0 (邪)", func():
		CheatSystemScript.set_person_field(ctx, _selected_pid, "品德", 0)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("品德已设为 0"), "normal", 104, 34))

	# 详细数值表单
	var p: Dictionary = ctx.person(_selected_pid)
	var form_card := _section_card("精细数值编辑（修改后点击下方「保存应用全部属性」）")
	_attr_spins.clear()

	# 姓名 / 内力性质 / 斗转逆转 行
	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 12)
	form_card.add_child(id_row)
	id_row.add_child(_inline_label("人物姓名："))
	_attr_name_edit = LineEdit.new()
	_attr_name_edit.text = String(p.get("姓名", ""))
	_attr_name_edit.custom_minimum_size = Vector2(160, 34)
	_attr_name_edit.max_length = 12
	id_row.add_child(_attr_name_edit)

	id_row.add_child(_inline_label("内力性质："))
	_attr_mp_type_opt = OptionButton.new()
	_attr_mp_type_opt.custom_minimum_size = Vector2(118, 34)
	for lbl in ["0 · 阴性", "1 · 阳性", "2 · 调和", "3 · 无属性"]:
		_attr_mp_type_opt.add_item(lbl)
	_attr_mp_type_opt.select(clampi(int(p.get("内力性质", 2)), 0, 3))
	id_row.add_child(_attr_mp_type_opt)

	id_row.add_child(_inline_label("斗转/逆转："))
	_attr_dz_opt = OptionButton.new()
	_attr_dz_opt.custom_minimum_size = Vector2(128, 34)
	for lbl2 in ["0 · 无", "1 · 斗转星移", "2 · 逆转乾坤", "3 · 斗转逆转"]:
		_attr_dz_opt.add_item(lbl2)
	_attr_dz_opt.select(clampi(int(p.get("斗转逆转", 0)), 0, 3))
	id_row.add_child(_attr_dz_opt)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 8)
	form_card.add_child(grid)

	var fields: Array[Array] = [
		["等级", "等级", 1, 99, 1],
		["经验", "经验", 0, 9999999, 1000],
		["资质", "资质", 1, 100, 1],
		["生命", "当前生命", 1, 99999, 100],
		["生命最大值", "生命上限", 1, 99999, 100],
		["体力", "体力", 0, 100, 5],
		["内力", "当前内力", 0, 99999, 100],
		["内力最大值", "内力上限", 0, 99999, 100],
		["品德", "正邪品德", 0, 100, 5],
		["攻击力", "攻击力", 0, 9999, 10],
		["防御力", "防御力", 0, 9999, 10],
		["轻功", "轻功", 0, 9999, 10],
		["自由属性点", "自由属性点", 0, 9999, 10],
		["修炼点数", "修炼点数", 0, 9999999, 1000],
		["参悟点", "参悟点", 0, 9999, 5],
		["实战", "实战经验", 0, 9999, 10],
		["声望", "江湖声望", 0, 9999, 10],
		["武学常识", "武学常识", 0, 999, 10],
		["拳掌功夫", "拳掌功夫", 0, 999, 10],
		["指法技巧", "指法技巧", 0, 999, 10],
		["御剑能力", "御剑能力", 0, 999, 10],
		["耍刀技巧", "耍刀技巧", 0, 999, 10],
		["特殊兵器", "特殊兵器", 0, 999, 10],
		["暗器技巧", "暗器技巧", 0, 999, 10],
		["医疗能力", "医疗能力", 0, 999, 10],
		["用毒能力", "用毒能力", 0, 999, 10],
		["解毒能力", "解毒能力", 0, 999, 10],
		["抗毒能力", "抗毒能力", 0, 999, 10],
		["攻击带毒", "攻击带毒", 0, 999, 10],
		["左右互搏", "左右互搏(0/1)", 0, 1, 1],
		["六如觉醒", "六如觉醒(0/1)", 0, 1, 1],
		["个人觉醒", "个人觉醒阶", 0, 15, 1],
		["血量翻倍", "血量翻倍倍率", 1, 10, 1],
		["受伤程度", "受伤程度", 0, 100, 5],
		["中毒程度", "中毒程度", 0, 100, 5],
	]
	for fd in fields:
		var fkey: String = String(fd[0])
		var flbl: String = String(fd[1])
		var fmin: int = int(fd[2])
		var fmax: int = int(fd[3])
		var fstep: int = int(fd[4])
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 6)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(cell)
		var l := Label.new()
		l.text = flbl
		l.custom_minimum_size = Vector2(96, 0)
		l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
		cell.add_child(l)
		var sp := _make_spin(fmin, fmax, fstep, clampi(int(p.get(fkey, fmin)), fmin, fmax), 108)
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_child(sp)
		_attr_spins[fkey] = sp

	var apply_row := HBoxContainer.new()
	apply_row.alignment = BoxContainer.ALIGNMENT_END
	apply_row.add_theme_constant_override("separation", 10)
	form_card.add_child(apply_row)
	apply_row.add_child(_make_btn("保存应用全部属性", func():
		_apply_attr_form(ctx), "cinnabar", 180, 40))

func _apply_attr_form(ctx: EventContext) -> void:
	if _attr_name_edit != null:
		CheatSystemScript.set_person_name(ctx, _selected_pid, _attr_name_edit.text)
	if _attr_mp_type_opt != null:
		CheatSystemScript.set_person_field(ctx, _selected_pid, "内力性质", _attr_mp_type_opt.selected)
	if _attr_dz_opt != null:
		CheatSystemScript.set_person_field(ctx, _selected_pid, "斗转逆转", _attr_dz_opt.selected)
	for fkey in _attr_spins.keys():
		var sp: SpinBox = _attr_spins[fkey] as SpinBox
		if sp != null:
			sp.apply()
			CheatSystemScript.set_person_field(ctx, _selected_pid, String(fkey), int(sp.value))
	CheatSystemScript.sync_hero_mirror(ctx, _selected_pid)
	_notify_world_changed()
	_refresh_header()
	_set_toast("已应用 %s 的全部属性修改！" % ctx.person_name(_selected_pid))

# ==============================================================================
# Tab 3: 武功绝学（12 格编辑 + 全武功库学习 + 六脉先天 + 一键完成修炼）
# ==============================================================================

func _build_tab_skills() -> void:
	var ctx := _ctx()
	if ctx == null:
		_add_no_ctx_notice()
		return
	_ensure_valid_pid()

	# 顶部选人 + 快捷操作
	var head_card := _section_card("目标人物与武功快捷操作")
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	head_card.add_child(top_row)
	top_row.add_child(_inline_label("修改人物："))
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.custom_minimum_size = Vector2(220, 34)
	var pids: Array[int] = _build_person_selector_list(ctx, false)
	var sel_i: int = 0
	for i in pids.size():
		var pid: int = pids[i]
		opt.add_item("#%d %s" % [pid, ctx.person_name(pid)])
		if pid == _selected_pid:
			sel_i = i
	if not pids.is_empty():
		opt.select(sel_i)
		_selected_pid = pids[sel_i]
	opt.item_selected.connect(func(idx: int):
		if idx >= 0 and idx < pids.size():
			_selected_pid = pids[idx]
			_rebuild_tab())
	top_row.add_child(opt)

	top_row.add_child(_make_btn("全部已学武功升极(990)", func():
		var n := CheatSystemScript.max_all_skills(ctx, _selected_pid)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("已将 %d 门武功全部升至极级(990)" % n), "cinnabar", 174, 34))

	top_row.add_child(_make_btn("当前修炼秘籍一键满级", func():
		var res := CheatSystemScript.finish_current_training(ctx, _selected_pid)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast(String(res.get("msg", "完成"))), "celadon", 168, 34))

	# 当前 12 格武功
	var p: Dictionary = ctx.person(_selected_pid)
	var slots_card := _section_card("已习武功栏（12 格）")
	var sgrid := GridContainer.new()
	sgrid.columns = 2
	sgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sgrid.add_theme_constant_override("h_separation", 10)
	sgrid.add_theme_constant_override("v_separation", 6)
	slots_card.add_child(sgrid)

	for slot_i in range(1, EventContext.KF_NUM + 1):
		var sid: int = int(p.get("武功%d" % slot_i, 0))
		var slv: int = int(p.get("武功等级%d" % slot_i, 0))
		var row_card := PanelContainer.new()
		row_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
			Color(UITheme.SW_IVORY_PURE, 0.94), Color(UITheme.SW_BRASS, 0.36), 1, 10, 6, 10, 0))
		sgrid.add_child(row_card)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 6)
		row_card.add_child(r)
		var sk_name: String = _skill_name(sid) if sid > 0 else "（空）"
		var lv_disp: String = ("极(%d)" % slv) if slv >= 990 else ("%d级(%d)" % [int(slv / 100) + 1, slv])
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = "%02d. %s%s" % [slot_i, sk_name, (" · " + lv_disp) if sid > 0 else ""]
		lbl.clip_text = true
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", UITheme.SW_INK if sid > 0 else UITheme.SW_INK_MUTED)
		r.add_child(lbl)

		var idx_cap: int = slot_i
		var b_max := _make_btn("升极", func():
			if sid > 0:
				CheatSystemScript.set_skill_slot(ctx, _selected_pid, idx_cap, sid, 990)
				_notify_world_changed()
				_rebuild_tab()
				_set_toast("%s 已升至极级" % sk_name), "celadon", 52, 26)
		b_max.disabled = sid <= 0
		r.add_child(b_max)

		var b_del := _make_btn("清空", func():
			CheatSystemScript.set_skill_slot(ctx, _selected_pid, idx_cap, 0, 0)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("已清空第 %d 格武功" % idx_cap), "normal", 52, 26)
		b_del.disabled = sid <= 0
		r.add_child(b_del)

	# 六脉先天武学天赋位
	var innate_card := _section_card("先天武学天赋与主运（点击清空，或在下表点「设先天」）")
	var in_grid := GridContainer.new()
	in_grid.columns = 4
	in_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	in_grid.add_theme_constant_override("h_separation", 8)
	in_grid.add_theme_constant_override("v_separation", 6)
	innate_card.add_child(in_grid)
	for ik in ["天赋外功1", "天赋外功2", "天赋外功3", "天赋外功4", "天赋内功", "天赋轻功", "主运内功", "主运轻功"]:
		var ik_s: String = ik
		var cur_sid: int = int(p.get(ik_s, 0))
		var ib := _make_btn("%s：%s" % [ik_s, _skill_name(cur_sid) if cur_sid > 0 else "无"], func():
			CheatSystemScript.set_innate_skill(ctx, _selected_pid, ik_s, 0)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("已清空 %s" % ik_s), "celadon" if cur_sid > 0 else "normal", 160, 30)
		ib.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		in_grid.add_child(ib)

	# 全武功库搜索学习
	var lib_card := _section_card("全武功典籍库（学习任意绝学 / 设为先天武学）")
	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 8)
	lib_card.add_child(ctrl_row)

	var search := LineEdit.new()
	search.placeholder_text = "搜索武功名或编号（如 独孤九剑 / 降龙 / 九阴 / 凌波 / 月刃）"
	search.text = _skill_query
	search.clear_button_enabled = true
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.custom_minimum_size = Vector2(220, 34)
	search.text_changed.connect(func(t: String):
		_skill_query = t
		_refresh_skill_list(ctx))
	ctrl_row.add_child(search)

	ctrl_row.add_child(_inline_label("写入格："))
	var slot_opt := OptionButton.new()
	slot_opt.custom_minimum_size = Vector2(104, 34)
	slot_opt.add_item("自动空位")
	for si in range(1, EventContext.KF_NUM + 1):
		slot_opt.add_item("第 %02d 格" % si)
	slot_opt.select(clampi(_skill_target_slot, 0, EventContext.KF_NUM))
	slot_opt.item_selected.connect(func(i: int): _skill_target_slot = i)
	ctrl_row.add_child(slot_opt)

	ctrl_row.add_child(_inline_label("等级："))
	var lv_opt := OptionButton.new()
	lv_opt.custom_minimum_size = Vector2(96, 34)
	var lv_vals: Array[int] = [990, 900, 500, 0]
	var lv_labels: Array[String] = ["极(990)", "10级(900)", "6级(500)", "1级(0)"]
	for li in lv_labels.size():
		lv_opt.add_item(lv_labels[li])
		if lv_vals[li] == _skill_learn_level:
			lv_opt.select(li)
	lv_opt.item_selected.connect(func(i: int):
		if i >= 0 and i < lv_vals.size():
			_skill_learn_level = lv_vals[i])
	ctrl_row.add_child(lv_opt)

	var cat_flow := HFlowContainer.new()
	cat_flow.add_theme_constant_override("h_separation", 6)
	cat_flow.add_theme_constant_override("v_separation", 6)
	lib_card.add_child(cat_flow)
	for cdef in WUGONG_CATS:
		var ck: String = String(cdef["key"])
		cat_flow.add_child(_make_btn(String(cdef["label"]), func():
			_skill_cat = ck
			_rebuild_tab(), "ink" if _skill_cat == ck else "normal", 66, 28))

	_skill_count_lbl = Label.new()
	_skill_count_lbl.add_theme_font_size_override("font_size", 12)
	_skill_count_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	lib_card.add_child(_skill_count_lbl)

	_skill_list_col = VBoxContainer.new()
	_skill_list_col.add_theme_constant_override("separation", 4)
	lib_card.add_child(_skill_list_col)
	_refresh_skill_list(ctx)

func _refresh_skill_list(ctx: EventContext) -> void:
	if _skill_list_col == null or not is_instance_valid(_skill_list_col):
		return
	for ch in _skill_list_col.get_children():
		_skill_list_col.remove_child(ch)
		ch.queue_free()
	var all_skills: Array = ContentDB.get_skills() if ContentDB != null else []
	var q: String = _skill_query.strip_edges().to_lower()
	var matched: Array = []
	for s_v in all_skills:
		if not (s_v is Dictionary):
			continue
		var sd: Dictionary = s_v as Dictionary
		var sid_str: String = str(sd.get("id", ""))
		if not sid_str.is_valid_int():
			continue
		var sid_i: int = int(sid_str)
		if sid_i <= 0:
			continue
		var nm: String = String(sd.get("name", ""))
		if nm.is_empty() or nm == "无":
			continue
		var jy_v: Variant = sd.get("jy", {})
		var wtype: int = int((jy_v as Dictionary).get("武功类型", 0)) if jy_v is Dictionary else 0
		if not _match_wugong_cat(sid_i, wtype, _skill_cat):
			continue
		if not q.is_empty() and not nm.to_lower().contains(q) and not sid_str.contains(q):
			continue
		matched.append({"id": sid_i, "name": nm, "wtype": wtype})

	if _skill_count_lbl != null and is_instance_valid(_skill_count_lbl):
		_skill_count_lbl.text = "共匹配 %d 门武功（展示前 %d 条）" % [matched.size(), mini(matched.size(), 60)]

	for i in range(mini(matched.size(), 60)):
		var it: Dictionary = matched[i] as Dictionary
		var sid_i: int = int(it["id"])
		var nm: String = String(it["name"])
		var wtype: int = int(it["wtype"])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		_skill_list_col.add_child(row)
		var lb := Label.new()
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.text = "#%03d  %s  [%s]" % [sid_i, nm, _wugong_type_label(sid_i, wtype)]
		lb.add_theme_font_size_override("font_size", 13)
		lb.add_theme_color_override("font_color", UITheme.SW_INK)
		row.add_child(lb)

		row.add_child(_make_btn("习得", func():
			var wrote := CheatSystemScript.learn_skill(ctx, _selected_pid, sid_i, _skill_learn_level, _skill_target_slot)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("已写入第 %d 格：%s" % [wrote, nm]), "cinnabar", 62, 26))

		var innate_key: String = "天赋轻功" if wtype == 11 else ("天赋内功" if wtype in [0, 12, 13] else "天赋外功1")
		row.add_child(_make_btn("设" + innate_key.replace("天赋", ""), func():
			CheatSystemScript.set_innate_skill(ctx, _selected_pid, innate_key, sid_i)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("已将 %s 设为 %s" % [nm, innate_key]), "celadon", 78, 26))

# ==============================================================================
# Tab 4: 行囊百宝（银两 + 超级礼包 + 全 348 物品库发放）
# ==============================================================================

func _build_tab_items() -> void:
	var ctx := _ctx()
	if ctx == null:
		_add_no_ctx_notice()
		return

	# 银两与一键超级礼包
	var gold_card := _section_card("银两与快捷大礼包")
	var g_row := HBoxContainer.new()
	g_row.add_theme_constant_override("separation", 8)
	gold_card.add_child(g_row)

	g_row.add_child(_inline_label("当前银两：%d 两    设定为：" % ctx.gold))
	var g_spin := _make_spin(0, 99999999, 10000, ctx.gold, 150)
	g_row.add_child(g_spin)
	g_row.add_child(_make_btn("应用银两", func():
		g_spin.apply()
		CheatSystemScript.set_gold(ctx, int(g_spin.value))
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("银两已设为 %d 两" % ctx.gold), "cinnabar", 96, 34))
	g_row.add_child(_make_btn("+10万", func():
		CheatSystemScript.set_gold(ctx, ctx.gold + 100000)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("银两 +100000，当前 %d 两" % ctx.gold), "celadon", 76, 34))
	g_row.add_child(_make_btn("+100万", func():
		CheatSystemScript.set_gold(ctx, ctx.gold + 1000000)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("银两 +1000000，当前 %d 两" % ctx.gold), "ink", 84, 34))

	var pack_flow := HFlowContainer.new()
	pack_flow.add_theme_constant_override("h_separation", 8)
	pack_flow.add_theme_constant_override("v_separation", 8)
	gold_card.add_child(pack_flow)

	pack_flow.add_child(_make_btn("一键全套十四天书", func():
		var n := CheatSystemScript.grant_all_books(ctx)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("已补发 %d 本天书（当前天书数 %d）" % [n, int(ctx.base.get("天书数量", 0))]), "cinnabar", 154, 34))
	pack_flow.add_child(_make_btn("顶级神药礼包 ×10", func():
		var n := CheatSystemScript.grant_pill_pack(ctx, 10)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("已发放 %d 种顶级丹药各 10 份" % n), "celadon", 150, 34))
	pack_flow.add_child(_make_btn("如梦令 ×10 (娱乐存档)", func():
		CheatSystemScript.give_item(ctx, 326, 10)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("已发放 如梦令 ×10"), "normal", 162, 34))
	pack_flow.add_child(_make_btn("古月方源·15凡蛊+春秋蝉", func():
		var n := CheatSystemScript.grant_all_fangyuan_gu(ctx)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("已补齐 %d 只蛊虫并同步方源蛊术" % n), "ink", 184, 34))

	# 全物品库搜索发放
	var item_card := _section_card("全物品典藏库（支持搜索发放任意秘籍 / 装备 / 丹药 / 暗器 / 杂物 / 蛊虫）")
	var f_row := HBoxContainer.new()
	f_row.add_theme_constant_override("separation", 8)
	item_card.add_child(f_row)

	var search := LineEdit.new()
	search.placeholder_text = "搜索物品名称或编号（如 九阴 / 倚天剑 / 软猬甲 / 黑玉 / 月光蛊）"
	search.text = _item_query
	search.clear_button_enabled = true
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.custom_minimum_size = Vector2(240, 34)
	search.text_changed.connect(func(t: String):
		_item_query = t
		_refresh_item_list(ctx))
	f_row.add_child(search)

	f_row.add_child(_inline_label("发放数量："))
	var qty_spin := _make_spin(1, 999, 1, _item_qty, 88)
	qty_spin.value_changed.connect(func(v: float):
		_item_qty = int(v)
		_refresh_item_list(ctx))
	f_row.add_child(qty_spin)
	for qv in [1, 10, 99]:
		var qv_i: int = qv
		f_row.add_child(_make_btn("×%d" % qv_i, func():
			_item_qty = qv_i
			qty_spin.value = qv_i, "normal", 50, 30))

	var cat_flow := HFlowContainer.new()
	cat_flow.add_theme_constant_override("h_separation", 6)
	cat_flow.add_theme_constant_override("v_separation", 6)
	item_card.add_child(cat_flow)
	for ic in ITEM_CATS:
		var ck: String = String(ic["key"])
		cat_flow.add_child(_make_btn(String(ic["label"]), func():
			_item_cat = ck
			_rebuild_tab(), "ink" if _item_cat == ck else "normal", 66, 28))

	_item_count_lbl = Label.new()
	_item_count_lbl.add_theme_font_size_override("font_size", 12)
	_item_count_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	item_card.add_child(_item_count_lbl)

	_item_list_col = VBoxContainer.new()
	_item_list_col.add_theme_constant_override("separation", 4)
	item_card.add_child(_item_list_col)
	_refresh_item_list(ctx)

func _refresh_item_list(ctx: EventContext) -> void:
	if _item_list_col == null or not is_instance_valid(_item_list_col):
		return
	for ch in _item_list_col.get_children():
		_item_list_col.remove_child(ch)
		ch.queue_free()
	var all_items: Array = ContentDB.get_items() if ContentDB != null else []
	var q: String = _item_query.strip_edges().to_lower()
	var matched: Array = []
	for it_v in all_items:
		if not (it_v is Dictionary):
			continue
		var itd: Dictionary = it_v as Dictionary
		var id_s: String = str(itd.get("id", ""))
		if not id_s.is_valid_int():
			continue
		var tid_i: int = int(id_s)
		var nm: String = String(itd.get("name", ""))
		var kind_s: String = String(itd.get("kind", ""))
		if nm.is_empty():
			continue
		if _item_cat != "all" and kind_s != _item_cat:
			continue
		if not q.is_empty() and not nm.to_lower().contains(q) and not id_s.contains(q):
			continue
		matched.append({"id": tid_i, "name": nm, "kind": kind_s})

	if _item_count_lbl != null and is_instance_valid(_item_count_lbl):
		_item_count_lbl.text = "共匹配 %d 件物品（展示前 %d 条）" % [matched.size(), mini(matched.size(), 70)]

	for i in range(mini(matched.size(), 70)):
		var row_d: Dictionary = matched[i] as Dictionary
		var tid_i: int = int(row_d["id"])
		var nm: String = String(row_d["name"])
		var kind_s: String = String(row_d["kind"])
		var held: int = CheatSystemScript.get_item_count(ctx, tid_i)

		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 6)
		_item_list_col.add_child(r)

		var lb := Label.new()
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.text = "#%03d  %s  [%s]%s" % [tid_i, nm, kind_s, ("  · 持有 %d" % held) if held > 0 else ""]
		lb.add_theme_font_size_override("font_size", 13)
		lb.add_theme_color_override("font_color", UITheme.SW_CINNABAR if held > 0 else UITheme.SW_INK)
		r.add_child(lb)

		r.add_child(_make_btn("发放 +%d" % _item_qty, func():
			var res := CheatSystemScript.give_item(ctx, tid_i, _item_qty)
			_notify_world_changed()
			_refresh_header()
			_refresh_item_list(ctx)
			_set_toast(String(res.get("detail", "已发放 %s ×%d" % [nm, _item_qty]))), "cinnabar", 88, 26))

		var rm_btn := _make_btn("移除", func():
			CheatSystemScript.set_item_count(ctx, tid_i, 0)
			_notify_world_changed()
			_refresh_header()
			_refresh_item_list(ctx)
			_set_toast("已从背包移除 %s" % nm), "normal", 54, 26)
		rm_btn.disabled = held <= 0
		r.add_child(rm_btn)

# ==============================================================================
# Tab 5: 江湖同伴（队伍管理 + 全角色库任意招募）
# ==============================================================================

func _build_tab_party() -> void:
	var ctx := _ctx()
	if ctx == null:
		_add_no_ctx_notice()
		return

	var cur_card := _section_card("当前队伍成员（上限 %d 人）" % EventContext.TEAM_NUM)
	var cur_col := VBoxContainer.new()
	cur_col.add_theme_constant_override("separation", 5)
	cur_card.add_child(cur_col)

	for slot_i in range(1, EventContext.TEAM_NUM + 1):
		var pid: int = ctx.party_at(slot_i)
		if pid < 0:
			continue
		var p: Dictionary = ctx.person(pid)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 8)
		cur_col.add_child(r)
		var lbl := Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.text = "第 %02d 位 · #%d %s  Lv.%d  血 %d/%d  内 %d/%d" % [
			slot_i, pid, String(p.get("姓名", "?")), int(p.get("等级", 1)),
			int(p.get("生命", 0)), int(p.get("生命最大值", 0)),
			int(p.get("内力", 0)), int(p.get("内力最大值", 0))]
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", UITheme.SW_CINNABAR if pid == 0 else UITheme.SW_INK)
		r.add_child(lbl)

		var p_cap: int = pid
		var s_cap: int = slot_i
		r.add_child(_make_btn("编辑属性", func():
			_selected_pid = p_cap
			_switch_tab("attrs"), "celadon", 82, 26))
		r.add_child(_make_btn("满状态", func():
			CheatSystemScript.heal_person(ctx, p_cap)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("%s 状态已回满" % ctx.person_name(p_cap)), "normal", 66, 26))
		var kick_btn := _make_btn("离队", func():
			if CheatSystemScript.remove_party_member(ctx, s_cap):
				_notify_world_changed()
				_rebuild_tab()
				_set_toast("已将第 %d 位同伴移出队伍" % s_cap), "normal", 56, 26)
		kick_btn.disabled = (slot_i == 1 or pid == 0)
		r.add_child(kick_btn)

	# 全角色招募库
	var rec_card := _section_card("全江湖人物招募（可搜索任意侠客或 Boss 一键拉入队伍）")
	var search := LineEdit.new()
	search.placeholder_text = "搜索人物姓名或编号（如 乔峰 / 郭靖 / 杨过 / 小龙女 / 令狐冲 / 扫地僧 / 张无忌）"
	search.text = _party_query
	search.clear_button_enabled = true
	search.custom_minimum_size = Vector2(0, 34)
	search.text_changed.connect(func(t: String):
		_party_query = t
		_refresh_party_recruit_list(ctx))
	rec_card.add_child(search)

	_party_count_lbl = Label.new()
	_party_count_lbl.add_theme_font_size_override("font_size", 12)
	_party_count_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	rec_card.add_child(_party_count_lbl)

	_party_list_col = VBoxContainer.new()
	_party_list_col.add_theme_constant_override("separation", 4)
	rec_card.add_child(_party_list_col)
	_refresh_party_recruit_list(ctx)

func _refresh_party_recruit_list(ctx: EventContext) -> void:
	if _party_list_col == null or not is_instance_valid(_party_list_col):
		return
	for ch in _party_list_col.get_children():
		_party_list_col.remove_child(ch)
		ch.queue_free()
	var all_roles: Array = ContentDB.get_roles() if ContentDB != null else []
	var q: String = _party_query.strip_edges().to_lower()
	var matched: Array = []
	for rv in all_roles:
		if not (rv is Dictionary):
			continue
		var rd: Dictionary = rv as Dictionary
		var id_s: String = str(rd.get("id", ""))
		if not id_s.is_valid_int():
			continue
		var rid: int = int(id_s)
		if rid <= 0:
			continue
		var nm: String = String(rd.get("name", ""))
		if nm.is_empty() or nm == "占位":
			continue
		if not q.is_empty() and not nm.to_lower().contains(q) and not id_s.contains(q):
			continue
		matched.append({"id": rid, "name": nm, "title": String(rd.get("title", "")), "lv": int(rd.get("level", 1))})

	if _party_count_lbl != null and is_instance_valid(_party_count_lbl):
		_party_count_lbl.text = "共匹配 %d 位人物（展示前 %d 条）" % [matched.size(), mini(matched.size(), 60)]

	for i in range(mini(matched.size(), 60)):
		var rd: Dictionary = matched[i] as Dictionary
		var rid: int = int(rd["id"])
		var nm: String = String(rd["name"])
		var ttl: String = String(rd["title"])
		var already: bool = ctx.in_team(rid)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 6)
		_party_list_col.add_child(r)
		var lb := Label.new()
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.text = "#%03d  %s%s  (初始 Lv.%d)" % [rid, nm, (" · " + ttl) if not ttl.is_empty() and ttl != "—" else "", int(rd["lv"])]
		lb.add_theme_font_size_override("font_size", 13)
		lb.add_theme_color_override("font_color", UITheme.SW_CINNABAR if already else UITheme.SW_INK)
		r.add_child(lb)

		var add_b := _make_btn("已在队" if already else "一键入队", func():
			var res := CheatSystemScript.add_party_member(ctx, rid)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast(String(res.get("msg", ""))), "normal" if already else "cinnabar", 88, 26)
		add_b.disabled = already
		r.add_child(add_b)

# ==============================================================================
# Tab 6: 乾坤挪移（全场景传送 / 坐标瞬移 / 难度模式 / 肉鸽 / 方源 / 全解锁 / 修改器设置）
# ==============================================================================

func _build_tab_world() -> void:
	var ctx := _ctx()
	var ex := _explore_scene()

	# 1. 全局持久化解锁 & 修改器自身设置（无论是否进档均可用！）
	var unlock_card := _section_card("全局解锁与修改器自身设置（主菜单 / 建角界面即可直接操作）")
	var u_flow := HFlowContainer.new()
	u_flow.add_theme_constant_override("h_separation", 8)
	u_flow.add_theme_constant_override("v_separation", 8)
	unlock_card.add_child(u_flow)

	var ua_on: bool = XiangxiangUnlockScript.is_unlock_all()
	u_flow.add_child(_make_btn("畅想全阶：" + ("已全开 (点此还原)" if ua_on else "一键全部解锁"), func():
		XiangxiangUnlockScript.set_unlock_all(not XiangxiangUnlockScript.is_unlock_all())
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("畅想科技树全解锁已" + ("开启" if XiangxiangUnlockScript.is_unlock_all() else "还原正常进度")),
		"celadon" if ua_on else "cinnabar", 190, 34))

	var fy_on: bool = XiangxiangUnlockScript.is_secret_unlocked(FangyuanSystemScript.PID)
	u_flow.add_child(_make_btn("隐藏「古月方源」：" + ("已解锁" if fy_on else "一键解锁"), func():
		XiangxiangUnlockScript.unlock_secret(FangyuanSystemScript.PID)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("隐藏人物「古月方源」已解锁！"),
		"normal" if fy_on else "ink", 180, 34))

	u_flow.add_child(_make_btn("江湖浮生 · 全部成就解锁", func():
		var n := CheatSystemScript.unlock_all_achievements(ctx)
		_set_toast("已一键解锁全部江湖浮生成就（新增 %d 项）" % n), "cinnabar", 182, 34))

	var pref_row := HBoxContainer.new()
	pref_row.add_theme_constant_override("separation", 16)
	unlock_card.add_child(pref_row)

	var float_cb := CheckButton.new()
	float_cb.text = "激活后在屏幕右上角显示悬浮快捷钮「修改器 [F9]」"
	float_cb.button_pressed = CheatSystemScript.show_float_button
	float_cb.add_theme_font_size_override("font_size", 13)
	float_cb.toggled.connect(func(on: bool):
		CheatSystemScript.show_float_button = on
		CheatSystemScript.save_config()
		float_button_toggled.emit(on)
		_set_toast("悬浮快捷钮已" + ("显示" if on else "隐藏（仍可按 F9 呼出）")))
	pref_row.add_child(float_cb)

	var rem_cb := CheckButton.new()
	rem_cb.text = "下次重启游戏自动保持激活（默认关闭以保持隐藏）"
	rem_cb.button_pressed = CheatSystemScript.remember_unlock
	rem_cb.add_theme_font_size_override("font_size", 13)
	rem_cb.toggled.connect(func(on: bool):
		CheatSystemScript.remember_unlock = on
		CheatSystemScript.save_config()
		_set_toast("启动记忆已" + ("开启" if on else "关闭（下次启动需重新输入口令）")))
	pref_row.add_child(rem_cb)

	if ctx == null:
		_add_no_ctx_notice()
		return

	# 2. 难度 / 模式 / 周目 / 一梦 / 天书数量
	var rule_card := _section_card("当前存档规则调节")
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 6)
	rule_card.add_child(diff_row)
	diff_row.add_child(_inline_label("游戏难度："))
	var cur_diff: int = clampi(int(ctx.base.get("难度", 1)), 1, 7)
	var diffs: Array = Game.difficulty_options()
	for di in diffs.size():
		var dno: int = di + 1
		diff_row.add_child(_make_btn("%d·%s" % [dno, str(diffs[di])], func():
			CheatSystemScript.set_game_difficulty(ctx, dno)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("游戏难度已切换为难 %d（%s）" % [dno, str(diffs[di])]),
			"ink" if cur_diff == dno else "normal", 76, 30))

	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	rule_card.add_child(mode_row)
	mode_row.add_child(_inline_label("游戏模式："))
	var cur_mode: int = clampi(int(ctx.base.get("模式", 0)), 0, 3)
	var modes: Array = Game.mode_options()
	for mi in modes.size():
		var mno: int = mi
		mode_row.add_child(_make_btn(str(modes[mi]), func():
			CheatSystemScript.set_game_mode(ctx, mno)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("游戏模式已切换为「%s」" % str(modes[mi])),
			"ink" if cur_mode == mno else "normal", 76, 30))

	mode_row.add_child(_inline_label("  一梦模式："))
	var ym_on: bool = int(ctx.base.get("一梦", 0)) == 1
	mode_row.add_child(_make_btn("一梦：开" if ym_on else "一梦：关", func():
		ctx.base["一梦"] = 0 if ym_on else 1
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("一梦模式已" + ("关闭" if ym_on else "开启")),
		"cinnabar" if ym_on else "normal", 88, 30))

	# 3. 肉鸽模式专控（始终可用，方便随时搭配 22 张肉鸽金卡与天候）
	var rogue_card := _section_card("肉鸽天候与 22 秘策自由装配（娱乐 / 娱单 / 黄粱惊梦实时生效）")
	var w_flow := HFlowContainer.new()
	w_flow.add_theme_constant_override("h_separation", 6)
	w_flow.add_theme_constant_override("v_separation", 6)
	rogue_card.add_child(w_flow)
	var cur_w: int = int(ctx.base.get("RogueWeather", -1))
	w_flow.add_child(_make_btn("无天候", func():
		CheatSystemScript.set_rogue_weather(ctx, -1)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("已清除天候"), "ink" if cur_w < 0 else "normal", 70, 28))
	for wid in range(0, 11):
		var w_cap: int = wid
		w_flow.add_child(_make_btn(RogueSystemScript.weather_name(w_cap), func():
			CheatSystemScript.set_rogue_weather(ctx, w_cap)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("天候已切换为「%s」" % RogueSystemScript.weather_name(w_cap)),
			"ink" if cur_w == w_cap else "normal", 56, 28))

	w_flow.add_child(_make_btn("重置卡池(解锁存档)", func():
		ctx.rogue_restore(false)
		_notify_world_changed()
		_rebuild_tab()
		_set_toast("肉鸽卡池已重置，当前可自由存档！"), "celadon", 140, 28))

	var active_cards: Array[int] = RogueSystemScript.active_effects(ctx.base)
	var card_flow := HFlowContainer.new()
	card_flow.add_theme_constant_override("h_separation", 6)
	card_flow.add_theme_constant_override("v_separation", 6)
	rogue_card.add_child(card_flow)
	for cid in range(1, RogueSystemScript.POOL_SIZE + 1):
		var cid_cap: int = cid
		var is_on: bool = cid_cap in active_cards
		var cb := _make_btn(RogueSystemScript.card_name(cid_cap), func():
			var now_on := CheatSystemScript.toggle_rogue_card(ctx, cid_cap)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("肉鸽秘策「%s」已%s" % [RogueSystemScript.card_name(cid_cap), "装配" if now_on else "卸下"]),
			"cinnabar" if is_on else "normal", 88, 28)
		cb.tooltip_text = RogueSystemScript.card_tooltip(cid_cap)
		card_flow.add_child(cb)

	# 4. 古月方源专控（若当前档为方源线）
	if FangyuanSystemScript.is_fangyuan(ctx.base):
		var fy_card := _section_card("古月方源 · 异界空窍专控", Color(0.84, 0.94, 0.90, 0.92))
		var fy_row := HFlowContainer.new()
		fy_row.add_theme_constant_override("h_separation", 8)
		fy_row.add_theme_constant_override("v_separation", 8)
		fy_card.add_child(fy_row)
		var cur_r: int = FangyuanSystemScript.current_rank(ctx.base)
		for rk in range(1, 6):
			var rk_cap: int = rk
			fy_row.add_child(_make_btn(FangyuanSystemScript.rank_short(rk_cap), func():
				CheatSystemScript.set_fangyuan_rank(ctx, rk_cap)
				_notify_world_changed()
				_rebuild_tab()
				_set_toast("空窍境界已调至 %s" % FangyuanSystemScript.rank_name(rk_cap)),
				"ink" if cur_r == rk_cap else "normal", 88, 32))
		fy_row.add_child(_make_btn("春秋蝉回满3次 + 清厄运/天意", func():
			CheatSystemScript.reset_fangyuan_cicada(ctx)
			_notify_world_changed()
			_rebuild_tab()
			_set_toast("春秋蝉余次已重置为 3/3，黑棺厄运与天意狙击已清除"), "cinnabar", 210, 32))

	# 5. 全场景任意传送与坐标瞬移
	var tp_card := _section_card("乾坤挪移 · 无视门禁任意传送")
	var tp_top := HFlowContainer.new()
	tp_top.add_theme_constant_override("h_separation", 8)
	tp_top.add_theme_constant_override("v_separation", 8)
	tp_card.add_child(tp_top)

	var btn_main := _make_btn("瞬移回大地图", func():
		if ex != null:
			close_panel()
			ex.call("cheat_return_main"), "ink", 122, 34)
	btn_main.disabled = ex == null
	tp_top.add_child(btn_main)

	var btn_home := _make_btn("瞬移回寻梦阁(70)", func():
		if ex != null:
			close_panel()
			ex.call("cheat_teleport_submap", "70"), "celadon", 142, 34)
	btn_home.disabled = ex == null
	tp_top.add_child(btn_home)

	tp_top.add_child(_make_btn("一键解锁全地图入口", func():
		var n := CheatSystemScript.unlock_all_scenes(ctx)
		_set_toast("已开放全部场景入口（本次新解锁 %d 处）" % n), "cinnabar", 160, 34))

	tp_top.add_child(_make_btn("执行拜师常规开放", func():
		ctx.apply_bai_shi()
		_set_toast("已执行原版 BaiShi() 解锁常规江湖场景"), "normal", 142, 34))

	if ex != null:
		var mv: Variant = ex.get("map_view")
		if mv != null:
			var cur_cell: Vector2i = mv.get("player_cell")
			var xy_row := HBoxContainer.new()
			xy_row.add_theme_constant_override("separation", 8)
			tp_card.add_child(xy_row)
			xy_row.add_child(_inline_label("当前坐标 (%d, %d)  →  瞬移至 X：" % [cur_cell.x, cur_cell.y]))
			var x_sp := _make_spin(0, 479, 1, cur_cell.x, 82)
			xy_row.add_child(x_sp)
			xy_row.add_child(_inline_label("Y："))
			var y_sp := _make_spin(0, 479, 1, cur_cell.y, 82)
			xy_row.add_child(y_sp)
			xy_row.add_child(_make_btn("坐标瞬移", func():
				x_sp.apply()
				y_sp.apply()
				ex.call("cheat_teleport_cell", Vector2i(int(x_sp.value), int(y_sp.value)))
				_set_toast("已瞬移至 (%d, %d)" % [int(x_sp.value), int(y_sp.value)]), "ink", 92, 32))
			var on_ship: bool = bool(mv.get("player_on_ship"))
			xy_row.add_child(_make_btn("下船" if on_ship else "乘船穿水", func():
				mv.set("player_on_ship", not on_ship)
				mv.call("queue_redraw")
				_notify_world_changed()
				_rebuild_tab()
				_set_toast("乘船状态已" + ("关闭" if on_ship else "开启")), "celadon" if on_ship else "normal", 96, 32))

	var s_search := LineEdit.new()
	s_search.placeholder_text = "搜索任意子地图名称或编号（如 少林 / 武当 / 华山 / 襄阳 / 桃花岛 / 70）"
	s_search.text = _scene_query
	s_search.clear_button_enabled = true
	s_search.custom_minimum_size = Vector2(0, 34)
	s_search.text_changed.connect(func(t: String):
		_scene_query = t
		_refresh_scene_grid(ex))
	tp_card.add_child(s_search)

	_scene_grid_box = GridContainer.new()
	_scene_grid_box.columns = 3
	_scene_grid_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scene_grid_box.add_theme_constant_override("h_separation", 8)
	_scene_grid_box.add_theme_constant_override("v_separation", 6)
	tp_card.add_child(_scene_grid_box)
	_refresh_scene_grid(ex)

func _refresh_scene_grid(ex: Node) -> void:
	if _scene_grid_box == null or not is_instance_valid(_scene_grid_box):
		return
	for ch in _scene_grid_box.get_children():
		_scene_grid_box.remove_child(ch)
		ch.queue_free()
	var all_scenes: Array = ContentDB.get_scenes() if ContentDB != null else []
	var sq: String = _scene_query.strip_edges().to_lower()
	var shown_sc: int = 0
	for sc_v in all_scenes:
		if shown_sc >= 60:
			break
		if not (sc_v is Dictionary):
			continue
		var sc: Dictionary = sc_v as Dictionary
		var blk: String = str(sc.get("block", sc.get("id", "")))
		var nm: String = String(sc.get("name", blk))
		if nm.is_empty():
			continue
		if not sq.is_empty() and not nm.to_lower().contains(sq) and not blk.contains(sq):
			continue
		var sb := _make_btn("%03d · %s" % [int(blk) if blk.is_valid_int() else 0, nm], func():
			if ex != null:
				close_panel()
				ex.call("cheat_teleport_submap", blk), "normal", 0, 32)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sb.clip_text = true
		sb.disabled = ex == null
		_scene_grid_box.add_child(sb)
		shown_sc += 1

# ==============================================================================
# 辅助 UI 工厂与查询
# ==============================================================================

func _add_no_ctx_notice() -> void:
	var card := _section_card("尚未载入游戏存档", Color(0.95, 0.91, 0.80, 0.92))
	var l := Label.new()
	l.text = "当前位于主菜单或建角界面，尚未进入江湖世界。\n您可以先在「逆天改命」开启全局战斗开关/新档开局礼包，或在「乾坤挪移」一键解锁全部畅想角色、古月方源与江湖浮生成就；\n进入新游戏或读档进入江湖后，随时按 F9 即可修改实时人物、武功、行囊、队友与传送！"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	card.add_child(l)

func _section_card(title: String, bg: Color = Color(UITheme.SW_IVORY_PURE, 0.94)) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		bg, Color(UITheme.SW_BRASS, 0.46), 1, 14, 12, 14, 2))
	_body_host.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(col)
	var hdr := Label.new()
	hdr.text = "◆ " + title
	hdr.add_theme_font_size_override("font_size", 15)
	hdr.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	col.add_child(hdr)
	return col

func _divider() -> ColorRect:
	var d := ColorRect.new()
	d.custom_minimum_size = Vector2(0, 1)
	d.color = Color(0.769, 0.604, 0.322, 0.45)
	return d

func _inline_label(txt: String) -> Label:
	var l := Label.new()
	l.text = txt
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	return l

func _make_btn(label: String, cb: Callable, kind: String = "normal", min_w: int = 80, min_h: int = 32) -> Button:
	var b := Button.new()
	b.text = label
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(b, kind, 10, 4)
	b.pressed.connect(cb)
	return b

func _make_spin(min_v: int, max_v: int, step_v: int, cur_v: int, min_w: int = 100) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = min_v
	sp.max_value = max_v
	sp.step = step_v
	sp.value = clampi(cur_v, min_v, max_v)
	sp.custom_minimum_size = Vector2(min_w, 32)
	return sp

func _build_person_selector_list(ctx: EventContext, include_all: bool) -> Array[int]:
	var out: Array[int] = CheatSystemScript.party_member_ids(ctx)
	if include_all:
		var keys: Array[int] = []
		for k in ctx.persons.keys():
			var pid: int = int(k)
			if pid >= 0 and not (pid in out):
				var nm: String = ctx.person_name(pid)
				if not nm.is_empty() and nm != "占位":
					keys.append(pid)
		keys.sort()
		out.append_array(keys)
	return out

func _skill_name(sid: int) -> String:
	if sid <= 0:
		return "无"
	if ContentDB != null:
		var sk: Dictionary = ContentDB.get_skill(str(sid))
		var nm: String = String(sk.get("name", ""))
		if not nm.is_empty():
			return nm
	return "武功#%d" % sid

func _match_wugong_cat(sid: int, wtype: int, cat: String) -> bool:
	if cat == "all":
		return true
	if cat == "gu":
		return FangyuanSystemScript.is_gu_skill(sid)
	if cat == "12":
		return wtype in [0, 12, 13]
	return str(wtype) == cat

func _wugong_type_label(sid: int, wtype: int) -> String:
	if FangyuanSystemScript.is_gu_skill(sid):
		return "蛊术"
	match wtype:
		1: return "拳掌"
		2: return "指法"
		3: return "剑法"
		4: return "刀法"
		5: return "奇门"
		6: return "暗器"
		11: return "轻功"
		0, 12, 13: return "内功"
		_: return "绝学"
