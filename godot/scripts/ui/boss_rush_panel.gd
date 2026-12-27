## 单人 BossRush 八连战面板：「黄粱惊梦」（对齐原版 dream_v2_zh.lua:53876-53887）。
##
## 规则要点：
##   · 依次挑战原版 warid 102..109（黄粱惊梦一 ~ 黄粱惊梦八）；
##   · 仅主角一人参战，独立隔离临时 EventContext，绝不改写任何玩家存档；
##   · 支持「宗师试炼主角」（零存档即开即玩）或从任意已有玩家存档深拷贝主角出战；
##   · 每战胜利后自动全满生命/内力/体力并清零内伤中毒（instruct_12），进入肉鸽三选一；
##   · 任一战败北或撤退则结束本轮挑战；全部 8 战告捷触发通关祝贺。
class_name BossRushPanel
extends Control

signal closed

const WarTableScript := preload("res://scripts/battle/war_table.gd")
const BridgeScript := preload("res://scripts/events/event_battle_bridge.gd")
const RogueSystemScript := preload("res://scripts/data/rogue_system.gd")
const RogueSelectionPanelScript := preload("res://scripts/ui/rogue_selection_panel.gd")
const BATTLE_SCENE := "res://scenes/battle.tscn"

const STAGE_WARS: Array[int] = [102, 103, 104, 105, 106, 107, 108, 109]
const DIFF_OPTIONS := [
	{"id": 3, "label": "难三"},
	{"id": 4, "label": "难四"},
	{"id": 5, "label": "难五"},
	{"id": 6, "label": "难六"},
	{"id": 7, "label": "难七"},
]

var _built := false
var _running := false
var _selected_slot: int = 0          # 0 = 默认宗师试炼主角；>0 = 玩家存档槽位
var _selected_diff: int = 5
var _source_list: VBoxContainer
var _source_btns: Dictionary = {}
var _diff_btns: Dictionary = {}
var _hero_preview_lbl: Label
var _start_btn: Button
var _result_overlay: Control = null

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.make_sw_theme()
	_build()
	_built = true
	refresh()

func open() -> void:
	if not _built:
		_build()
		_built = true
	refresh()
	show()
	modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.16)

## 构造「宗师试炼主角」独立隔离上下文（无须既有存档即可直接体验八连战）。
static func build_trial_ctx(difficulty: int = 5) -> EventContext:
	var ctx := EventContext.new()
	ctx.apply_npc_defaults()
	for si in range(1, EventContext.TEAM_NUM + 1):
		ctx.set_party_at(si, 0 if si == 1 else -1)
	var hero: Dictionary = ctx.person(0)
	hero["姓名"] = "陆离"
	hero["外号"] = "黄粱试炼宗师"
	hero["等级"] = 30
	hero["生命"] = 5200
	hero["生命最大值"] = 5200
	hero["内力"] = 6000
	hero["内力最大值"] = 6000
	hero["内力性质"] = 2
	hero["体力"] = 100
	hero["攻击力"] = 320
	hero["防御力"] = 300
	hero["轻功"] = 310
	hero["拳掌功夫"] = 260
	hero["御剑能力"] = 260
	hero["耍刀技巧"] = 220
	hero["特殊兵器"] = 220
	hero["暗器技巧"] = 200
	hero["资质"] = 85
	hero["受伤程度"] = 0
	hero["中毒程度"] = 0
	hero["武功1"] = 26; hero["武功等级1"] = 1099      # 降龙十八掌 极
	hero["武功2"] = 47; hero["武功等级2"] = 1099      # 独孤九剑 极
	hero["武功3"] = 108; hero["武功等级3"] = 1099     # 易筋神功 极
	hero["武功4"] = 106; hero["武功等级4"] = 1099     # 九阳神功 极
	hero["武功5"] = 107; hero["武功等级5"] = 1099     # 九阴神功 极
	hero["武功6"] = 139; hero["武功等级6"] = 1099     # 凌波微步 极
	hero["主运内功"] = 108
	hero["主运轻功"] = 139
	ctx.persons[0] = hero

	for bi in range(1, EventContext.MY_THING_NUM + 1):
		ctx.set_bag_at(bi, -1, 0)
	ctx.set_bag_at(1, 5, 8)     # 九花玉露丸 ×8
	ctx.set_bag_at(2, 2, 8)     # 黑玉断续膏 ×8
	ctx.set_bag_at(3, 17, 6)    # 天山雪莲 ×6
	ctx.set_bag_at(4, 7, 6)     # 无常丹 ×6
	ctx.set_bag_at(5, 96, 3)    # 生生造化丹 ×3

	ctx.base["标准"] = 1
	ctx.base["难度"] = clampi(difficulty, 1, 7)
	ctx.base["模式"] = 3
	ctx.base["BossRush"] = 1
	ctx.base["天书数量"] = 14
	ctx.status = 5
	RogueSystemScript.reset_all(ctx)
	return ctx

## 从已有玩家存档槽位深拷贝只读快照构造独立上下文（原存档文件绝不被修改）。
static func build_ctx_from_slot(slot: int, difficulty_override: int = -1) -> EventContext:
	var payload: Dictionary = SaveSystem.load_slot(slot)
	if payload.is_empty():
		return build_trial_ctx(difficulty_override if difficulty_override > 0 else 5)
	var ctx := EventContext.new()
	var ec_v: Variant = payload.get("event_ctx", {})
	if ec_v is Dictionary and not (ec_v as Dictionary).is_empty():
		ctx.from_save_dict((ec_v as Dictionary).duplicate(true))
	else:
		return build_trial_ctx(difficulty_override if difficulty_override > 0 else 5)
	ctx.apply_npc_defaults()
	for si in range(1, EventContext.TEAM_NUM + 1):
		ctx.set_party_at(si, 0 if si == 1 else -1)
	ctx.restore_party_member(0)
	if difficulty_override > 0:
		ctx.base["难度"] = clampi(difficulty_override, 1, 7)
	elif int(ctx.base.get("难度", 0)) <= 0:
		ctx.base["难度"] = 5
	ctx.base["模式"] = 3
	ctx.base["BossRush"] = 1
	ctx.status = 5
	RogueSystemScript.reset_all(ctx)
	return ctx

## 组装第 stage_idx 战（0..7 对应 warid 102..109）的单人 BossRush 战斗请求。
static func build_stage_request(ctx: EventContext, stage_idx: int) -> Dictionary:
	var idx: int = clampi(stage_idx, 0, STAGE_WARS.size() - 1)
	var warid: int = STAGE_WARS[idx]
	var built: Dictionary = BridgeScript._build_request(ctx, warid, 0)
	if not bool(built.get("ok", false)):
		return {}
	var req: Dictionary = (built.get("request", {}) as Dictionary).duplicate(true)
	# 强制仅主角出战（单人 BossRush，不弹选人面板）
	var allies: Array = req.get("allies", [])
	var hero_only: Array = []
	for a in allies:
		if a is Dictionary and int((a as Dictionary).get("person_id", -1)) == 0:
			hero_only.append(a)
			break
	if hero_only.is_empty():
		var war := WarTableScript.get_war(warid)
		var ax: Array = war.get("ally_x", [])
		var ay: Array = war.get("ally_y", [])
		hero_only.append(BridgeScript._ally_spec(
			ctx, 0,
			int(ax[0]) if ax.size() > 0 else 28,
			int(ay[0]) if ay.size() > 0 else 28,
			1, "auto", true))
	req["allies"] = hero_only
	if req.get("prep", null) is Dictionary:
		(req["prep"] as Dictionary)["show_prep"] = false
	var raw_title := String(req.get("title", "黄粱惊梦"))
	req["title"] = "黄粱惊梦 · 第 %d / %d 战 · %s" % [idx + 1, STAGE_WARS.size(), raw_title]
	req["weather"] = RogueSystemScript.active_weather(ctx.base, 5, -1)
	return req

func _build() -> void:
	var font := UITheme.load_font()
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.035, 0.06, 0.072, 0.74)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 72)
	margin.add_theme_constant_override("margin_right", 72)
	margin.add_theme_constant_override("margin_top", 40)
	margin.add_theme_constant_override("margin_bottom", 36)
	add_child(margin)

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE, 0.97), UITheme.SW_BRASS, 2, 34, 26, 22, 10))
	margin.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	card.add_child(col)

	# 顶部栏
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(head)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(40, 40)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 1, 4, 2))
	head.add_child(seal)
	var seal_l := Label.new()
	seal_l.text = "梦"
	seal_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_l.add_theme_font_override("font", font)
	seal_l.add_theme_font_size_override("font_size", 20)
	seal_l.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(seal_l)

	var title := Label.new()
	title.text = "黄粱惊梦 · 单人八连战"
	title.add_theme_font_override("font", font)
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	head.add_child(title)

	var tag := PanelContainer.new()
	tag.add_theme_stylebox_override("panel", UITheme.sw_pill_style(Color(UITheme.SW_CELADON, 0.28), UITheme.SW_CELADON_DEEP, 1, 10, 3))
	var tag_l := Label.new()
	tag_l.text = "单人肉鸽挑战 · 不改原档"
	tag_l.add_theme_font_override("font", font)
	tag_l.add_theme_font_size_override("font_size", 13)
	tag_l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	tag.add_child(tag_l)
	head.add_child(tag)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)

	var close_btn := Button.new()
	close_btn.text = "关闭 (Esc)"
	UITheme.style_sw_button(close_btn, "normal", 16, 6)
	close_btn.pressed.connect(_close)
	head.add_child(close_btn)

	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = Color(UITheme.SW_BRASS, 0.55)
	col.add_child(rule)

	# 主体双栏：左选主角与难度 / 右览八连战赛程
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 22)
	col.add_child(body)

	# 左栏：出战主角与难度
	var left_card := PanelContainer.new()
	left_card.custom_minimum_size = Vector2(390, 0)
	left_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.92), Color(UITheme.SW_BRASS, 0.40), 1, 16, 14, 14, 2))
	body.add_child(left_card)

	var left_col := VBoxContainer.new()
	left_col.add_theme_constant_override("separation", 10)
	left_card.add_child(left_col)

	var src_head := Label.new()
	src_head.text = "一、选择出战主角"
	src_head.add_theme_font_override("font", font)
	src_head.add_theme_font_size_override("font_size", 17)
	src_head.add_theme_color_override("font_color", UITheme.SW_INK)
	left_col.add_child(src_head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_col.add_child(scroll)

	_source_list = VBoxContainer.new()
	_source_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_source_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_source_list)

	var diff_head := Label.new()
	diff_head.text = "二、挑战难度"
	diff_head.add_theme_font_override("font", font)
	diff_head.add_theme_font_size_override("font_size", 17)
	diff_head.add_theme_color_override("font_color", UITheme.SW_INK)
	left_col.add_child(diff_head)

	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 6)
	left_col.add_child(diff_row)
	_diff_btns.clear()
	for opt in DIFF_OPTIONS:
		var did: int = int(opt["id"])
		var db := Button.new()
		db.text = String(opt["label"])
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		db.custom_minimum_size = Vector2(0, 34)
		db.add_theme_font_size_override("font_size", 14)
		db.pressed.connect(func():
			_selected_diff = did
			_refresh_styles())
		diff_row.add_child(db)
		_diff_btns[did] = db

	# 右栏：赛程与规则
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 12)
	body.add_child(right_col)

	var rules_box := PanelContainer.new()
	rules_box.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_CELADON, 0.18), Color(UITheme.SW_CELADON_DEEP, 0.55), 1, 14, 8))
	right_col.add_child(rules_box)
	var rules_lbl := Label.new()
	rules_lbl.text = "挑战规则：单人出战连续迎敌八阵 · 每胜一战自动回满生命、内力与体力并抽取 1 张肉鸽秘策（最多同时生效 3 张）· 战败即止步，全部八战皆胜即成就「黄粱惊梦」。"
	rules_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_lbl.add_theme_font_override("font", font)
	rules_lbl.add_theme_font_size_override("font_size", 13)
	rules_lbl.add_theme_color_override("font_color", UITheme.SW_INK)
	rules_box.add_child(rules_lbl)

	var ladder_head := Label.new()
	ladder_head.text = "八连战群雄阵图"
	ladder_head.add_theme_font_override("font", font)
	ladder_head.add_theme_font_size_override("font_size", 17)
	ladder_head.add_theme_color_override("font_color", UITheme.SW_INK)
	right_col.add_child(ladder_head)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	right_col.add_child(grid)

	for i in STAGE_WARS.size():
		var wid: int = STAGE_WARS[i]
		var w: Dictionary = WarTableScript.get_war(wid)
		var wname: String = String(w.get("name", "黄粱惊梦%d" % (i + 1)))
		var en_names: Array[String] = []
		for eid_v in w.get("enemies", []):
			var eid := int(eid_v)
			if eid <= 0:
				continue
			var role: Dictionary = ContentDB.get_role(str(eid))
			var rn: String = ContentDB.display(role.get("name", "#%d" % eid))
			if not rn.is_empty():
				en_names.append(rn)
		var scard := PanelContainer.new()
		scard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scard.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scard.add_theme_stylebox_override("panel", UITheme.sw_card_style(
			Color(UITheme.SW_IVORY, 0.94),
			UITheme.SW_CINNABAR if i == 7 else Color(UITheme.SW_BRASS, 0.45),
			2 if i == 7 else 1, 12, 8, 10, 2))
		grid.add_child(scard)

		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", 3)
		scard.add_child(sv)
		var sh := Label.new()
		sh.text = "第 %d 战 · %s%s" % [i + 1, wname, "  ★ 终局" if i == 7 else ""]
		sh.add_theme_font_override("font", font)
		sh.add_theme_font_size_override("font_size", 15)
		sh.add_theme_color_override("font_color", UITheme.SW_CINNABAR if i == 7 else UITheme.SW_INK)
		sv.add_child(sh)

		var se := Label.new()
		se.text = "强敌：" + ("、".join(en_names) if not en_names.is_empty() else "未知高手")
		se.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		se.add_theme_font_override("font", font)
		se.add_theme_font_size_override("font_size", 12)
		se.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
		sv.add_child(se)

	# 底部预览与开战按钮
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 16)
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(foot)

	_hero_preview_lbl = Label.new()
	_hero_preview_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_preview_lbl.add_theme_font_override("font", font)
	_hero_preview_lbl.add_theme_font_size_override("font_size", 14)
	_hero_preview_lbl.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	foot.add_child(_hero_preview_lbl)

	_start_btn = Button.new()
	_start_btn.text = "开启黄粱惊梦"
	_start_btn.custom_minimum_size = Vector2(220, 46)
	_start_btn.add_theme_font_size_override("font_size", 18)
	UITheme.style_sw_button(_start_btn, "cinnabar", 20, 8)
	_start_btn.pressed.connect(func():
		AudioManager.play_sfx("Atk00")
		start_boss_rush())
	foot.add_child(_start_btn)
	if MobileUI.active:
		MobileUI.protect_edges(margin)
		close_btn.text = "返回"
		left_card.custom_minimum_size.x = 480
		_hero_preview_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		MobileUI.readable(col, MobileUI.size_for(22, 19), 56)
		_start_btn.custom_minimum_size.y = 68
		_start_btn.add_theme_font_size_override("font_size", MobileUI.size_for(26, 22))

func refresh() -> void:
	if _source_list == null:
		return
	for ch in _source_list.get_children():
		_source_list.remove_child(ch)
		ch.queue_free()
	_source_btns.clear()

	# 选项 0：宗师试炼主角
	_add_source_option(0, "宗师试炼主角 · 陆离 Lv.30", "内置满级绝学与丹药，随时开战")

	# 已有玩家存档
	for slot in SaveSystem.list_player_slots():
		if not SaveSystem.has_slot(slot):
			continue
		var meta: Dictionary = SaveSystem.get_slot_summary(slot)
		var label := "%s · %s Lv.%d" % [
			SaveSystem.slot_title(slot),
			String(meta.get("hero_name", "陆离")),
			int(meta.get("level", 1)),
		]
		var sub := "%s · 只读拷贝出战" % String(meta.get("scene_name", "大地图"))
		_add_source_option(slot, label, sub)

	if not _source_btns.has(_selected_slot):
		_selected_slot = 0
	_refresh_styles()

func _add_source_option(slot: int, title_txt: String, sub_txt: String) -> void:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 52)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.text = "%s\n%s" % [title_txt, sub_txt]
	btn.add_theme_font_size_override("font_size", 13)
	btn.pressed.connect(func():
		_selected_slot = slot
		_refresh_styles())
	_source_list.add_child(btn)
	if MobileUI.active:
		btn.add_theme_font_size_override("font_size", MobileUI.size_for(23, 19))
		btn.custom_minimum_size.y = 84
	_source_btns[slot] = btn

func _refresh_styles() -> void:
	for s_key in _source_btns.keys():
		var b: Button = _source_btns[s_key] as Button
		UITheme.style_sw_button(b, "ink" if int(s_key) == _selected_slot else "normal", 12, 6)
	for d_key in _diff_btns.keys():
		var b2: Button = _diff_btns[d_key] as Button
		UITheme.style_sw_button(b2, "cinnabar" if int(d_key) == _selected_diff else "normal", 8, 4)
	if _hero_preview_lbl != null:
		var preview_ctx: EventContext = build_trial_ctx(_selected_diff) if _selected_slot == 0 else build_ctx_from_slot(_selected_slot, _selected_diff)
		var h: Dictionary = preview_ctx.person(0)
		_hero_preview_lbl.text = "出战侠客：%s Lv.%d · 生命 %d · 内力 %d · 攻 %d / 防 %d / 轻 %d · 难度：难%s" % [
			String(h.get("姓名", "陆离")), int(h.get("等级", 1)),
			int(h.get("生命最大值", 0)), int(h.get("内力最大值", 0)),
			int(h.get("攻击力", 0)), int(h.get("防御力", 0)), int(h.get("轻功", 0)),
			["一", "二", "三", "四", "五", "六", "七"][clampi(_selected_diff - 1, 0, 6)],
		]

func start_boss_rush() -> void:
	if _running:
		return
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	_running = true
	var ctx: EventContext = build_trial_ctx(_selected_diff) if _selected_slot == 0 else build_ctx_from_slot(_selected_slot, _selected_diff)
	var prev_ctx: EventContext = Game.event_ctx
	Game.event_ctx = ctx

	var hidden_host: CanvasItem = null
	var hidden_layers: Array = []
	var cur := tree.current_scene
	if cur is CanvasItem and cur != self:
		hidden_host = cur as CanvasItem
		hidden_host.hide()
		for ch in cur.get_children():
			if ch is CanvasLayer and (ch as CanvasLayer).visible:
				(ch as CanvasLayer).visible = false
				hidden_layers.append(ch)
	hide()

	var cleared: int = 0
	var defeated_stage_name: String = ""
	var aborted := false

	for stage_idx in STAGE_WARS.size():
		var req: Dictionary = build_stage_request(ctx, stage_idx)
		if req.is_empty():
			aborted = true
			break
		var outcome: Dictionary = await _run_single_stage(tree, ctx, req)
		if not bool(outcome.get("ok", false)):
			aborted = true
			break
		var won: bool = bool(outcome.get("win", false)) or int(outcome.get("outcome", 0)) == 1
		if not won:
			defeated_stage_name = String(req.get("title", "第 %d 战" % (stage_idx + 1)))
			break
		cleared = stage_idx + 1
		ctx.restore_party_member(0)
		if stage_idx < STAGE_WARS.size() - 1:
			var choices: Array[int] = RogueSystemScript.draw_choices(ctx.base)
			if not choices.is_empty():
				var picked: int = await RogueSelectionPanelScript.choose_card(
					choices, ctx.base, "黄粱惊梦 · 第 %d / %d 战胜利" % [cleared, STAGE_WARS.size()])
				if picked > 0:
					RogueSystemScript.apply_pick(ctx, picked)

	var final_effects: Array[int] = RogueSystemScript.active_effects(ctx.base)
	RogueSystemScript.reset_all(ctx)
	Game.event_ctx = prev_ctx
	if is_instance_valid(hidden_host):
		hidden_host.show()
	for hl in hidden_layers:
		if is_instance_valid(hl):
			(hl as CanvasLayer).visible = true
	if AudioManager != null and AudioManager.has_method("play_main_menu_bgm"):
		AudioManager.play_main_menu_bgm()
	_running = false
	show()
	if not aborted:
		_show_result_modal(cleared, defeated_stage_name, final_effects)

func _run_single_stage(tree: SceneTree, ctx: EventContext, req: Dictionary) -> Dictionary:
	var packed: PackedScene = load(BATTLE_SCENE)
	if packed == null:
		return {"ok": false}
	var battle := packed.instantiate()
	if battle == null or not battle.has_method("configure") or not battle.has_signal("battle_finished"):
		if battle != null:
			battle.queue_free()
		return {"ok": false}
	var before_inv: Array = req.get("inventory", [])
	battle.call("configure", req)
	var box := {"done": false, "result": {}}
	battle.connect("battle_finished", func(r: Variant):
		box["done"] = true
		box["result"] = r if r is Dictionary else {}
	, CONNECT_ONE_SHOT)
	tree.root.add_child(battle)
	while not bool(box["done"]):
		if not is_instance_valid(battle) or battle.is_queued_for_deletion():
			return {"ok": false}
		await tree.process_frame
	if is_instance_valid(battle):
		battle.queue_free()
	var res: Dictionary = box["result"]
	BridgeScript._apply_inventory(ctx, before_inv, res.get("inventory", []))
	res["ok"] = true
	return res

func _show_result_modal(cleared: int, defeated_stage_name: String, final_effects: Array[int]) -> void:
	if is_instance_valid(_result_overlay):
		_result_overlay.queue_free()
	var font := UITheme.load_font()
	var victory := (cleared >= STAGE_WARS.size())

	var overlay := ColorRect.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.03, 0.05, 0.06, 0.72)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	_result_overlay = overlay

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var modal := PanelContainer.new()
	modal.custom_minimum_size = Vector2(MobileUI.size_for(780, 660) if MobileUI.active else 560, 0)
	modal.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE, 0.98),
		UITheme.SW_BRASS if victory else UITheme.SW_CINNABAR,
		2, 30, 26, 18, 10))
	center.add_child(modal)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	modal.add_child(v)

	var t := Label.new()
	t.text = "恭喜你完成「黄粱惊梦」特殊挑战！" if victory else ("黄粱一梦 · 止步第 %d / %d 战" % [cleared + 1, STAGE_WARS.size()])
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.add_theme_font_override("font", font)
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", UITheme.SW_CINNABAR if victory else UITheme.SW_INK)
	v.add_child(t)

	var sub := Label.new()
	sub.text = "连克八阵群雄，笑傲江湖绝顶！" if victory else ("已连胜 %d 场 · 败阵于：%s" % [cleared, defeated_stage_name])
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_override("font", font)
	sub.add_theme_font_size_override("font_size", 15)
	sub.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	v.add_child(sub)

	if not final_effects.is_empty():
		var eff_names: Array[String] = []
		for cid in final_effects:
			eff_names.append(RogueSystemScript.card_name(cid))
		var eff_l := Label.new()
		eff_l.text = "本轮最终肉鸽秘策：" + " · ".join(eff_names)
		eff_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		eff_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		eff_l.add_theme_font_override("font", font)
		eff_l.add_theme_font_size_override("font_size", 14)
		eff_l.add_theme_color_override("font_color", UITheme.SW_BRASS)
		v.add_child(eff_l)

	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	btns.add_theme_constant_override("separation", 16)
	v.add_child(btns)

	var retry := Button.new()
	retry.text = "再次挑战"
	retry.custom_minimum_size = Vector2(140, 40)
	UITheme.style_sw_button(retry, "cinnabar", 16, 6)
	retry.pressed.connect(func():
		overlay.queue_free()
		_result_overlay = null
		start_boss_rush())
	btns.add_child(retry)

	var back := Button.new()
	back.text = "返回面板"
	back.custom_minimum_size = Vector2(140, 40)
	UITheme.style_sw_button(back, "normal", 16, 6)
	back.pressed.connect(func():
		overlay.queue_free()
		_result_overlay = null)
	btns.add_child(back)
	if MobileUI.active:
		MobileUI.readable(modal, MobileUI.size_for(23, 19), MobileUI.size_for(60, 50))

func _close() -> void:
	if _running:
		return
	if is_instance_valid(_result_overlay):
		_result_overlay.queue_free()
		_result_overlay = null
	hide()
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not visible or _running:
		return
	if event.is_action_pressed("ui_cancel"):
		if is_instance_valid(_result_overlay):
			_result_overlay.queue_free()
			_result_overlay = null
		else:
			_close()
		get_viewport().set_input_as_handled()
