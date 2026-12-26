## 开局 · 创建人物（宋瓷天青月白 · 周天星盘三栏人物工坊）。
## 选项集取自原版创建人物闭包 main.22 与 GAME_START1 菜单表：
## 姓名 / 性别 / 主角 / 武功模板 / 天赋轻功 / 模式 / 难度 / 内力性质 / 人物资质。
class_name NewGamePanel
extends Control

const XiangxiangStart := preload("res://scripts/data/xiangxiang_start.gd")
const XiangxiangUnlock := preload("res://scripts/data/xiangxiang_unlock.gd")
const CheatSystemScript := preload("res://scripts/data/cheat_system.gd")

const SEXES := ["男性", "女性"]
const HERO_KINDS := ["标准", "畅想"]
## Round 94：资质改为直接输入 1..100（原版四档区间菜单冗余）；特殊武功 / 内力上限 / 修炼倍率按原版公式自动匹配

const MODE_DESC := {
	"普通": "我方队友可以参加战斗，我方战场上场上限为六人。此模式为正常模式，一切以此模式为基准，难七为骨灰难度，慎重。",
	"单通": "所有战斗只有主角可以参战。此模式为自虐模式，不作为任何游戏平衡性的参考，若是造成无法游戏的后果，请勿抱怨。",
	"娱乐": "普通模式基础上增加肉鸽系统，战斗结束后会进行三选一选择，十次选择后进行重置。只有肉鸽重置时可以进行存档操作。",
	"娱单": "单通模式基础上增加肉鸽系统，战斗结束后会进行三选一选择，十次选择后进行重置。只有肉鸽重置时可以进行存档操作。",
}

const MP_DESC := {
	"阴性": "阴性内力重在攻击，搭配九阴神功，时序回血、回体，另外九阴可与逆运神功、先天神功组成搭配。",
	"阳性": "阳性内力重在防御，搭配九阳神功，时序回内、回复冲穴，三分九阳可以带来更丰富的选择。",
	"调和": "调和内力是最均衡的属性，可以无视内属限制学习绝大部分武学，通常搭配易筋经和北冥神功。",
}

const SW_LUA_COLORS: Dictionary = {
	"Ｌ": "#1B7356",
	"Ｒ": "#C44536",
	"Ｇ": "#9C6E19",
	"Ｄ": "#1C6A96",
	"Ｚ": "#6E3A8E",
	"Ｏ": "#B55A14",
	"Ｗ": "#142528",
	"Ｙ": "#9C6E19",
	"Ｋ": "#A83B68",
	"Ｂ": "#60787B",
}

class StarwheelStudioBackdrop extends Control:
	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, UITheme.SW_IVORY)
		draw_circle(Vector2(size.x * 0.84, size.y * 0.16), size.x * 0.34,
			Color(UITheme.SW_CELADON, 0.32))
		draw_circle(Vector2(size.x * 0.14, size.y * 0.88), size.x * 0.30,
			Color(UITheme.SW_CELADON, 0.24))
		var center := Vector2(size.x * 0.17, size.y * 0.48)
		for r in [160.0, 260.0, 380.0]:
			draw_arc(center, r, 0.0, TAU, 72, Color(0.769, 0.604, 0.322, 0.14), 1.0, true)

## 初值按原版 GAME_START1 进入面板时的状态：模式 普通 / 难度 入门 / 内力性质 阴性 / 资质 1。
var _sel: Dictionary = {
	"sex": 0, "hero": 0, "mode": 0, "diff": 0, "mp": 0,
	"template": 0, "talent_agility": 0, "clone_pid": 1, "clone_tier": 0,
	"xx_choice": 0, "weapon_comp": 0,
}
var _name_row: Control
var _name_edit: LineEdit
var _last_normal_name: String = "陆离"
var _sex_row: Control
var _mp_row: Control
var _secret_banner: PanelContainer
var _secret_banner_lbl: Label
var _iq_spin: SpinBox
var _desc_mode: Label
var _mp_card_title: Label
var _desc_mp: Label
var _desc_hero: Label
var _awaken_title: Label
var _awaken_value: Label
var _special_title: Label
var _special_value: Label
var _summary: Label
var _talent_agility_row: Control
var _template_row: Control
var _clone_row: Control
var _clone_option: OptionButton
var _clone_unlock_row: HBoxContainer
var _clone_unlock_label: Label
var _clone_unlock_btn: Button
var _clone_rollback_btn: Button
var _clone_restore_btn: Button
var _clone_ids: Array = []
var _start_btn: Button = null
var _clone_tier_row: Control
var _xx_choice_row: Control
var _weapon_comp_row: Control

var _portrait_rect: TextureRect
var _portrait_name_label: Label
var _portrait_sub_label: Label
var _attrs_rtl: RichTextLabel
var _talent_title_label: Label
var _talent_rtl: RichTextLabel
var _iq_bound_hint: Label
var _choice_buttons: Dictionary = {}

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	theme = UITheme.make_sw_theme()
	_build()
	_refresh()

func _build() -> void:
	var bg := StarwheelStudioBackdrop.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 14)
	margin.add_child(root_col)

	# 顶部栏
	var head_card := PanelContainer.new()
	head_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.96),
		UITheme.SW_BRASS, 1, 22, 12, 18, 4))
	root_col.add_child(head_card)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	head_card.add_child(head)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(40, 40)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 1, 4, 4))
	head.add_child(seal)
	var seal_lbl := Label.new()
	seal_lbl.text = "创"
	seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_lbl.add_theme_font_size_override("font_size", 18)
	seal_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(seal_lbl)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 1)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_box)
	var title := Label.new()
	title.text = "开局 · 创建人物"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	title_box.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "周天星盘 · 十绝模板与命格推演"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	title_box.add_child(subtitle)

	var back := Button.new()
	back.text = "返回主菜单 (Esc)"
	back.custom_minimum_size = Vector2(154, 38)
	back.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(back, "normal", 16, 8)
	back.pressed.connect(func(): Game.change_scene("res://scenes/main_menu.tscn"))
	head.add_child(back)

	# 三栏主体：左栏立绘预览 | 中栏选项工坊 | 右栏星盘详述
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_col.add_child(body)

	_build_left_column(body)
	_build_center_column(body)
	_build_right_column(body)
	if MobileUI.active:
		MobileUI.protect_edges(margin)
		back.text = "返回主菜单"
		subtitle.hide()
		MobileUI.readable(margin, MobileUI.size_for(27, 20), MobileUI.size_for(68, 52))
		_talent_rtl.add_theme_font_size_override("normal_font_size", MobileUI.size_for(28, 21))
		_start_btn.custom_minimum_size.y = MobileUI.size_for(82, 64)
		_start_btn.add_theme_font_size_override("font_size", MobileUI.size_for(31, 24))
		_name_edit.virtual_keyboard_enabled = true
		_iq_spin.get_line_edit().virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		_portrait_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_talent_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_portrait_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_clone_option.fit_to_longest_item = false
		_clone_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL

func _build_left_column(parent: HBoxContainer) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(436 if MobileUI.active and MobileUI.phone else 332, 0)
	card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.96),
		UITheme.SW_BRASS, 2, 18, 16, 22, 6))
	parent.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	card.add_child(col)

	var sec := Label.new()
	sec.text = "人物仪容 · 初入江湖"
	sec.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sec.add_theme_font_size_override("font_size", 15)
	sec.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	col.add_child(sec)

	# 黄铜镶边天青圆形/拱形画框
	var frame_center := CenterContainer.new()
	col.add_child(frame_center)

	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(236, 246)
	frame.clip_contents = true
	frame.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_CELADON, 0.72),
		UITheme.SW_BRASS, 2, 10, 10, 28, 4))
	frame_center.add_child(frame)

	_portrait_rect = TextureRect.new()
	_portrait_rect.custom_minimum_size = Vector2(212, 222)
	_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(_portrait_rect)

	_portrait_name_label = Label.new()
	_portrait_name_label.text = "陆离"
	_portrait_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_name_label.add_theme_font_size_override("font_size", 24)
	_portrait_name_label.add_theme_color_override("font_color", UITheme.SW_INK)
	col.add_child(_portrait_name_label)

	var sub_pill := PanelContainer.new()
	sub_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_CELADON, 0.48),
		Color(UITheme.SW_BRASS, 0.45), 1, 14, 5))
	col.add_child(sub_pill)
	_portrait_sub_label = Label.new()
	_portrait_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_sub_label.add_theme_font_size_override("font_size", 13)
	_portrait_sub_label.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	sub_pill.add_child(_portrait_sub_label)

	# 觉醒血量 & 特殊武功双徽章（选中古月方源时自动切换为 空窍境界上限 & 本命奇蛊）
	var badge_grid := VBoxContainer.new()
	badge_grid.add_theme_constant_override("separation", 6)
	col.add_child(badge_grid)
	var b1 := _badge_row_pair(badge_grid, "觉醒血量", UITheme.SW_CINNABAR_SOFT, UITheme.SW_CINNABAR)
	_awaken_title = b1[0]
	_awaken_value = b1[1]
	var b2 := _badge_row_pair(badge_grid, "特殊武功", Color(UITheme.SW_CELADON, 0.45), UITheme.SW_INK)
	_special_title = b2[0]
	_special_value = b2[1]

	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(0, 1)
	div.color = Color(0.769, 0.604, 0.322, 0.45)
	col.add_child(div)

	var attr_head := Label.new()
	attr_head.text = "初始属性预览"
	attr_head.add_theme_font_size_override("font_size", 14)
	attr_head.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	col.add_child(attr_head)

	_attrs_rtl = RichTextLabel.new()
	_attrs_rtl.bbcode_enabled = true
	_attrs_rtl.fit_content = false
	_attrs_rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_attrs_rtl.add_theme_font_size_override("normal_font_size", 14)
	_attrs_rtl.add_theme_color_override("default_color", UITheme.SW_INK)
	col.add_child(_attrs_rtl)

func _build_center_column(parent: HBoxContainer) -> void:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.96),
		UITheme.SW_BRASS, 1, 20, 16, 22, 6))
	parent.add_child(card)

	var outer_col := VBoxContainer.new()
	outer_col.add_theme_constant_override("separation", 10)
	card.add_child(outer_col)

	var head_row := HBoxContainer.new()
	outer_col.add_child(head_row)
	var form_title := Label.new()
	form_title.text = "侠客履历设定"
	form_title.add_theme_font_size_override("font_size", 18)
	form_title.add_theme_color_override("font_color", UITheme.SW_INK)
	form_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(form_title)
	var form_tip := Label.new()
	form_tip.text = "择定出身、模板与资质"
	form_tip.add_theme_font_size_override("font_size", 12)
	form_tip.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	head_row.add_child(form_tip)
	if MobileUI.active and MobileUI.phone:
		form_tip.hide()

	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(0, 1)
	div.color = Color(0.769, 0.604, 0.322, 0.42)
	outer_col.add_child(div)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer_col.add_child(scroll)

	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 11)
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(form)

	# 姓名（仅标准主角模式显示；畅想模式自带人物姓名，隐藏此栏；标准模式下输入「古月方源」解锁隐藏人物）
	_name_row = HBoxContainer.new()
	(_name_row as HBoxContainer).add_theme_constant_override("separation", 10)
	form.add_child(_name_row)
	var name_l := _row_label("姓名")
	_name_row.add_child(name_l)
	_name_edit = LineEdit.new()
	_name_edit.text = str(ContentDB.get_config("Sys.PlayName", "陆离"))
	_last_normal_name = _name_edit.text if not _name_edit.text.strip_edges().is_empty() else "陆离"
	_name_edit.max_length = 12
	_name_edit.custom_minimum_size = Vector2(260, 38)
	_name_edit.placeholder_text = "输入侠名（默认陆离）"
	_name_edit.text_changed.connect(_on_name_text_changed)
	_name_edit.text_submitted.connect(_on_name_text_changed)
	_name_row.add_child(_name_edit)

	# 隐藏人物解锁提示条（输入「古月方源」触发解锁时弹出）
	_secret_banner = PanelContainer.new()
	_secret_banner.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(0.84, 0.95, 0.90, 0.96), Color(0.14, 0.56, 0.42, 0.92), 1, 12, 8, 12, 0))
	_secret_banner_lbl = Label.new()
	_secret_banner_lbl.add_theme_font_size_override("font_size", 13)
	_secret_banner_lbl.add_theme_color_override("font_color", Color(0.08, 0.36, 0.26))
	_secret_banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_secret_banner.add_child(_secret_banner_lbl)
	_secret_banner.hide()
	form.add_child(_secret_banner)

	_sex_row = _choice_row("sex", "性别", SEXES)
	form.add_child(_sex_row)
	form.add_child(_choice_row("hero", "主角", HERO_KINDS))
	_template_row = _choice_row("template", "武功模板", Game.standard_template_options())
	form.add_child(_template_row)
	_build_clone_row(form)
	_clone_tier_row = _choice_row("clone_tier", "畅想阶数", ["1", "2", "3", "4", "5", "6"])
	_clone_tier_row.hide()
	form.add_child(_clone_tier_row)
	_xx_choice_row = _choice_row("xx_choice", "专属选项", ["1", "2", "3", "4", "5"])
	_xx_choice_row.hide()
	form.add_child(_xx_choice_row)
	_weapon_comp_row = _choice_row("weapon_comp", "兵器补偿", ["拳法", "指法", "剑法", "刀法", "奇门"])
	_weapon_comp_row.hide()
	form.add_child(_weapon_comp_row)

	_talent_agility_row = _choice_row("talent_agility", "天赋轻功", Game.talent_agility_options())
	_talent_agility_row.hide()
	form.add_child(_talent_agility_row)

	form.add_child(_choice_row("mode", "模式", Game.mode_options()))
	form.add_child(_choice_row("diff", "难度", Game.difficulty_options()))
	_mp_row = _choice_row("mp", "内力性质", Game.mp_type_options())
	form.add_child(_mp_row)

	# Round 94：人物资质直接输入 1..100（去掉四档区间按钮）；加成按原版公式自动匹配
	var iq_spin_row := HBoxContainer.new()
	iq_spin_row.add_theme_constant_override("separation", 10)
	form.add_child(iq_spin_row)
	iq_spin_row.add_child(_row_label("人物资质"))

	_iq_spin = SpinBox.new()
	_iq_spin.custom_minimum_size = Vector2(128, 36)
	_iq_spin.min_value = 1
	_iq_spin.max_value = 100
	_iq_spin.step = 1
	_iq_spin.value = 1
	_iq_spin.get_line_edit().text_changed.connect(func(_text): _refresh())
	_iq_spin.value_changed.connect(func(_v): _refresh())
	iq_spin_row.add_child(_iq_spin)

	var min_btn := Button.new()
	min_btn.text = "最小"
	min_btn.custom_minimum_size = Vector2(68, 34)
	min_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(min_btn, "celadon", 12, 6)
	min_btn.pressed.connect(func(): _iq_spin.value = 1)
	iq_spin_row.add_child(min_btn)

	var max_btn := Button.new()
	max_btn.text = "最大"
	max_btn.custom_minimum_size = Vector2(68, 34)
	max_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(max_btn, "celadon", 12, 6)
	max_btn.pressed.connect(func(): _iq_spin.value = 100)
	iq_spin_row.add_child(max_btn)

	_iq_bound_hint = Label.new()
	_iq_bound_hint.add_theme_font_size_override("font_size", 13)
	_iq_bound_hint.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	_iq_bound_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_iq_bound_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var iq_hint_row := HBoxContainer.new()
	iq_hint_row.add_theme_constant_override("separation", 10)
	var iq_hint_spacer := Control.new()
	iq_hint_spacer.custom_minimum_size = Vector2(104, 0)
	iq_hint_row.add_child(iq_hint_spacer)
	iq_hint_row.add_child(_iq_bound_hint)
	form.add_child(iq_hint_row)

	var is_debug: bool = OS.get_cmdline_args().has("--debug") or OS.get_cmdline_user_args().has("--debug")
	var note := Label.new()
	note.text = "注：标准主角走十绝模板；畅想主角按原版 ClonePerson(flag=1)+ROLEVAULE+专属分支复制所选人物，并写入 Base[畅想]/层数。" if is_debug else "注：姓名、性别、资质、内力性质、难度、模式与初始武学模板均将在开局生效；畅想主角会复制所选人物并进入专属剧情。"
	note.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	note.add_theme_font_size_override("font_size", 12)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(note)

func _build_right_column(parent: HBoxContainer) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(clampf(get_viewport_rect().size.x * 0.295, 456, 640) if MobileUI.active and MobileUI.phone else 416, 0)
	card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.96),
		UITheme.SW_BRASS, 2, 20, 16, 22, 6))
	parent.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	card.add_child(col)

	var title := Label.new()
	title.text = "星盘推演 · 模板与规则"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	col.add_child(title)

	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(0, 1)
	div.color = Color(0.769, 0.604, 0.322, 0.42)
	col.add_child(div)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	var info_col := VBoxContainer.new()
	info_col.add_theme_constant_override("separation", 10)
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(info_col)

	# 模板天赋详述卡
	var talent_box := PanelContainer.new()
	talent_box.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_CELADON, 0.56),
		Color(UITheme.SW_BRASS, 0.46), 1, 14, 12, 14, 0))
	info_col.add_child(talent_box)

	var tcol := VBoxContainer.new()
	tcol.add_theme_constant_override("separation", 6)
	talent_box.add_child(tcol)

	_talent_title_label = Label.new()
	_talent_title_label.add_theme_font_size_override("font_size", 16)
	_talent_title_label.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	tcol.add_child(_talent_title_label)

	_desc_hero = _desc_label()
	tcol.add_child(_desc_hero)

	_talent_rtl = RichTextLabel.new()
	_talent_rtl.bbcode_enabled = true
	_talent_rtl.fit_content = true
	_talent_rtl.scroll_active = false
	_talent_rtl.add_theme_font_size_override("normal_font_size", 14)
	_talent_rtl.add_theme_color_override("default_color", UITheme.SW_INK)
	tcol.add_child(_talent_rtl)

	# 模式说明卡
	var mode_box := PanelContainer.new()
	mode_box.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.88),
		Color(UITheme.SW_BRASS, 0.36), 1, 14, 10, 14, 0))
	info_col.add_child(mode_box)
	var mcol := VBoxContainer.new()
	mcol.add_theme_constant_override("separation", 4)
	mode_box.add_child(mcol)
	var mh := Label.new()
	mh.text = "模式说明"
	mh.add_theme_font_size_override("font_size", 14)
	mh.add_theme_color_override("font_color", UITheme.SW_INK)
	mcol.add_child(mh)
	_desc_mode = _desc_label()
	mcol.add_child(_desc_mode)

	# 内力说明卡（方源自动切换为「空窍真元」说明）
	var mp_box := PanelContainer.new()
	mp_box.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.88),
		Color(UITheme.SW_BRASS, 0.36), 1, 14, 10, 14, 0))
	info_col.add_child(mp_box)
	var mpcol := VBoxContainer.new()
	mpcol.add_theme_constant_override("separation", 4)
	mp_box.add_child(mpcol)
	_mp_card_title = Label.new()
	_mp_card_title.text = "内力性质"
	_mp_card_title.add_theme_font_size_override("font_size", 14)
	_mp_card_title.add_theme_color_override("font_color", UITheme.SW_INK)
	mpcol.add_child(_mp_card_title)
	_desc_mp = _desc_label()
	mpcol.add_child(_desc_mp)

	# 摘要核对卡
	var sum_box := PanelContainer.new()
	sum_box.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.84),
		Color(UITheme.SW_BRASS, 0.32), 1, 14, 10, 14, 0))
	info_col.add_child(sum_box)
	_summary = Label.new()
	_summary.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	_summary.add_theme_font_size_override("font_size", 13)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sum_box.add_child(_summary)

	# 底部主 CTA 按钮
	var start := Button.new()
	start.text = "开始闯荡江湖"
	start.custom_minimum_size = Vector2(0, 52)
	start.add_theme_font_size_override("font_size", 20)
	UITheme.style_sw_button(start, "cinnabar", 20, 12)
	start.pressed.connect(_on_start)
	col.add_child(start)
	_start_btn = start

func _row_label(title: String) -> Label:
	var l := Label.new()
	l.text = title
	l.custom_minimum_size = Vector2(104, 34)
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l

func _build_clone_row(form: VBoxContainer) -> void:
	_clone_row = HBoxContainer.new()
	_clone_row.add_theme_constant_override("separation", 10)
	_clone_row.add_child(_row_label("畅想人物"))
	_clone_option = OptionButton.new()
	_clone_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clone_option.custom_minimum_size = Vector2(220, 36)
	_clone_option.clip_text = true
	_clone_option.add_theme_font_size_override("font_size", 14)
	_clone_option.item_selected.connect(func(idx: int):
		if idx >= 0 and idx < _clone_ids.size():
			var picked_pid := int(_clone_ids[idx])
			_sel["clone_pid"] = picked_pid
			_sel["clone_tier"] = clampi(XiangxiangUnlock.role_tier(picked_pid) - 1, 0, 5)
			_refresh())
	_clone_row.add_child(_clone_option)
	_clone_row.hide()
	form.add_child(_clone_row)

	# 科技树解锁栏：默认从一阶逐步通关解锁；提供无损「一键解锁全部」开关与「回退至一阶 / 恢复进度」
	_clone_unlock_row = HBoxContainer.new()
	_clone_unlock_row.add_theme_constant_override("separation", 10)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(104, 0)
	_clone_unlock_row.add_child(sp)
	var unlock_box := VBoxContainer.new()
	unlock_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	unlock_box.add_theme_constant_override("separation", 6)
	_clone_unlock_row.add_child(unlock_box)
	_clone_unlock_label = Label.new()
	_clone_unlock_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clone_unlock_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_clone_unlock_label.add_theme_font_size_override("font_size", 12)
	_clone_unlock_label.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	unlock_box.add_child(_clone_unlock_label)
	var btn_flow := HFlowContainer.new()
	btn_flow.add_theme_constant_override("h_separation", 8)
	btn_flow.add_theme_constant_override("v_separation", 6)
	unlock_box.add_child(btn_flow)
	_clone_unlock_btn = Button.new()
	_clone_unlock_btn.custom_minimum_size = Vector2(130, 30)
	_clone_unlock_btn.add_theme_font_size_override("font_size", 12)
	_clone_unlock_btn.pressed.connect(func() -> void:
		XiangxiangUnlock.set_unlock_all(not XiangxiangUnlock.is_unlock_all())
		_populate_clone_options()
		_refresh())
	btn_flow.add_child(_clone_unlock_btn)
	_clone_rollback_btn = Button.new()
	_clone_rollback_btn.text = "回退至一阶"
	_clone_rollback_btn.custom_minimum_size = Vector2(96, 30)
	_clone_rollback_btn.add_theme_font_size_override("font_size", 12)
	_clone_rollback_btn.pressed.connect(func() -> void:
		XiangxiangUnlock.reset_to_tier1()
		_populate_clone_options()
		_refresh())
	btn_flow.add_child(_clone_rollback_btn)
	_clone_restore_btn = Button.new()
	_clone_restore_btn.text = "恢复原进度"
	_clone_restore_btn.custom_minimum_size = Vector2(96, 30)
	_clone_restore_btn.add_theme_font_size_override("font_size", 12)
	_clone_restore_btn.pressed.connect(func() -> void:
		XiangxiangUnlock.restore_backup_progress()
		_populate_clone_options()
		_refresh())
	btn_flow.add_child(_clone_restore_btn)
	_clone_unlock_row.hide()
	form.add_child(_clone_unlock_row)
	_populate_clone_options()

func _populate_clone_options() -> void:
	if _clone_option == null:
		return
	var prev_pid := int(_sel.get("clone_pid", 4))
	_clone_option.clear()
	_clone_ids.clear()
	var roles: Array = ContentDB.get_roles() if ContentDB != null else []
	var items: Array = []
	var unlocked_cnt := 0
	for r in roles:
		if not (r is Dictionary):
			continue
		var rd: Dictionary = r
		var rid := str(rd.get("id", ""))
		if not rid.is_valid_int():
			continue
		var pid := int(rid)
		if pid <= 0 or pid == 615:
			continue
		var is_sec := XiangxiangUnlock.is_secret_role(pid)
		if is_sec:
			if not XiangxiangUnlock.is_secret_unlocked(pid):
				continue
		elif not XiangxiangUnlock.is_in_tree(pid):
			continue
		var nm := str(rd.get("name", "?"))
		nm = str(XiangxiangStart.ROLE_ALIAS.get(pid, nm))
		var tier := XiangxiangUnlock.role_tier(pid)
		var ul := XiangxiangUnlock.is_unlocked(pid)
		if ul and not is_sec:
			unlocked_cnt += 1
		var in_tree := XiangxiangUnlock.is_in_tree(pid)
		var book := int(rd.get("book_affiliation", 99))
		items.append({"pid": pid, "name": nm, "tier": tier, "unlocked": ul, "in_tree": in_tree, "book": book, "secret": is_sec})
	items.sort_custom(func(a, b):
		if int(a.pid) == 684 or int(b.pid) == 684:
			return int(a.pid) == 684
		if bool(a.unlocked) != bool(b.unlocked):
			return bool(a.unlocked)
		if bool(a.in_tree) != bool(b.in_tree):
			return bool(a.in_tree)
		if int(a.tier) != int(b.tier):
			return int(a.tier) < int(b.tier)
		if int(a.book) != int(b.book):
			return int(a.book) < int(b.book)
		return int(a.pid) < int(b.pid))
	var normal_total := 0
	for it in items:
		var pid := int(it.pid)
		if not bool(it.secret):
			normal_total += 1
		var tag := "[隐藏·异界畅想]" if pid == 684 else ("[%d阶]" % int(it.tier) if bool(it.unlocked) else "[未解锁·%d阶]" % int(it.tier))
		_clone_ids.append(pid)
		_clone_option.add_item("%s %d · %s" % [tag, pid, String(it.name)])
	var def_idx := _clone_ids.find(prev_pid)
	if def_idx < 0:
		def_idx = 0
		if not _clone_ids.is_empty():
			_sel["clone_pid"] = int(_clone_ids[0])
	_clone_option.select(def_idx)
	if _clone_unlock_label != null:
		var ua := XiangxiangUnlock.is_unlock_all()
		var cleared := XiangxiangUnlock.get_cleared_ids().size()
		_clone_unlock_label.text = ("已开启一键全解锁（畅想共 %d 人）· 可随时点「恢复正常解锁」退回原进度" % normal_total) if ua else ("正常进度：已解锁 %d / %d 人（已通关记录 %d 人）" % [unlocked_cnt, normal_total, cleared])
	if _clone_unlock_btn != null:
		var ua2 := XiangxiangUnlock.is_unlock_all()
		_clone_unlock_btn.text = "恢复正常解锁" if ua2 else "一键解锁全部"
		UITheme.style_sw_button(_clone_unlock_btn, "celadon" if ua2 else "cinnabar", 10, 4)
	if _clone_rollback_btn != null:
		var has_cl := not XiangxiangUnlock.get_cleared_ids().is_empty()
		_clone_rollback_btn.disabled = not has_cl and not XiangxiangUnlock.is_unlock_all()
		UITheme.style_sw_button(_clone_rollback_btn, "normal", 8, 4)
	if _clone_restore_btn != null:
		var has_bk := XiangxiangUnlock.has_backup_progress()
		_clone_restore_btn.visible = has_bk
		UITheme.style_sw_button(_clone_restore_btn, "celadon", 8, 4)

func _lookup_role_name(pid: int) -> String:
	if ContentDB == null:
		return ""
	var r: Dictionary = ContentDB.get_role(str(pid))
	var nm := String(r.get("name", ""))
	return String(XiangxiangStart.ROLE_ALIAS.get(pid, nm))

func _choice_row(key: String, title: String, options: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_row_label(title))

	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(flow)

	var btns: Array = []
	for i in options.size():
		var b := Button.new()
		b.text = str(options[i])
		b.custom_minimum_size = Vector2(78, 34)
		b.add_theme_font_size_override("font_size", 14)
		var idx: int = i
		b.pressed.connect(func():
			_sel[key] = idx
			if key == "hero" and idx == 0 and _name_edit != null and _name_edit.text.strip_edges() == "古月方源":
				_name_edit.text = str(ContentDB.get_config("Sys.PlayName", "陆离"))
			if key == "hero" and idx == 1 and _secret_banner != null and not XiangxiangUnlock.is_secret_unlocked(684):
				_secret_banner.hide()
			_refresh())
		flow.add_child(b)
		btns.append(b)
	_choice_buttons[key] = btns
	return row

func _badge_row_pair(parent: VBoxContainer, title: String, bg: Color, fg: Color) -> Array[Label]:
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		bg, Color(0.769, 0.604, 0.322, 0.40), 1, 12, 6, 12, 0))
	parent.add_child(pill)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	pill.add_child(row)

	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)

	var v := Label.new()
	v.add_theme_font_size_override("font_size", 14)
	v.add_theme_color_override("font_color", fg)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	return [l, v]

func _on_name_text_changed(new_text: String) -> void:
	var trimmed: String = new_text.strip_edges()
	if trimmed == CheatSystemScript.SECRET_CODE:
		var restore_name: String = _last_normal_name if not _last_normal_name.strip_edges().is_empty() else "陆离"
		if _name_edit != null:
			_name_edit.text = restore_name
			_name_edit.caret_column = restore_name.length()
			_name_edit.release_focus()
		if Game != null and Game.has_method("unlock_and_open_cheat_panel"):
			Game.call("unlock_and_open_cheat_panel")
		_refresh()
		return
	if trimmed == "古月方源":
		var newly := XiangxiangUnlock.unlock_secret(684)
		_sel["hero"] = 1
		_sel["clone_pid"] = 684
		_sel["clone_tier"] = 0
		_populate_clone_options()
		var idx684 := _clone_ids.find(684)
		if idx684 >= 0 and _clone_option != null:
			_clone_option.select(idx684)
		if _secret_banner != null and _secret_banner_lbl != null:
			_secret_banner_lbl.text = "◆ 隐藏人物「古月方源」已解锁！已自动切换至畅想人物，后续可在畅想列表随时选用。" if newly else "◆ 已呼出隐藏人物「古月方源」！"
			_secret_banner.show()
	elif not trimmed.is_empty():
		_last_normal_name = trimmed
	_refresh()

func _desc_label() -> Label:
	var l := Label.new()
	l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	l.add_theme_font_size_override("font_size", 13)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l



## 组装开局选项快照；觉醒血量与特殊武功填推导值（原版同源公式）。
func _build_config() -> Dictionary:
	var is_xx_cfg: bool = str(HERO_KINDS[int(_sel["hero"])]) == "畅想"
	var nm: String = _lookup_role_name(int(_sel.get("clone_pid", 1))) if is_xx_cfg else _name_edit.text.strip_edges()
	if nm == "":
		nm = "陆离"
	var modes: Array = Game.mode_options()
	var diffs: Array = Game.difficulty_options()
	var mps: Array = Game.mp_type_options()
	var cfg: Dictionary = {
		"name": nm,
		"sex": str(SEXES[int(_sel["sex"])]),
		"hero_kind": str(HERO_KINDS[int(_sel["hero"])]),
		"mode": str(modes[int(_sel["mode"])]),
		"difficulty": str(diffs[int(_sel["diff"])]),
		"awaken_hp": "—",
		"mp_type": str(mps[int(_sel["mp"])]),
		"iq": _preview_iq(),
		"special_skill": "—",
		"week": 1,
		"clear_count": 0,
		"best_difficulty": "暂无",
		"template": int(_sel["template"]) + 1,
		"talent_agility_skill": 138 + int(_sel["talent_agility"]),
	}
	if str(cfg.get("hero_kind", "标准")) == "畅想":
		cfg["clone_pid"] = clampi(int(_sel.get("clone_pid", 1)), 1, 999)
		cfg["clone_tier"] = clampi(int(_sel.get("clone_tier", 0)) + 1, 1, 10)
		cfg["xx_choice"] = clampi(int(_sel.get("xx_choice", 0)) + 1, 1, 3 if cfg.clone_pid == 105 else 5)
		cfg["weapon_comp"] = clampi(int(_sel.get("weapon_comp", 0)) + 1, 1, 5)
	var d: Dictionary = Game.derive_new_game_effects(cfg)
	cfg["awaken_hp"] = str(d.get("awaken_label", "—"))
	cfg["special_skill"] = str(d.get("special_skill", "—"))
	return cfg

func _refresh() -> void:
	if _desc_mode == null:
		return
	# 2593–2601: the second talent has exactly three choices for this character.
	var arts := int(_sel.get("clone_pid",1)) == 105
	if arts: _sel.xx_choice = clampi(int(_sel.get("xx_choice",0)),0,2)
	var choices: Array = _choice_buttons.get("xx_choice",[])
	for i in choices.size():
		var btn: Button = choices[i]
		btn.visible = not arts or i < 3
		btn.text = ["棋","书","画"][i] if arts and i < 3 else str(i+1)
	_refresh_button_styles()

	var cfg: Dictionary = _build_config()
	var d: Dictionary = Game.derive_new_game_effects(cfg)
	# 121/143 畅想会把模式强制为单通/娱单；右栏说明必须用派生后的实际模式，
	# 否则同一面板会一边写“仅主角参战/肉鸽开启”、一边写“普通/娱乐”。
	var mode_no: int = clampi(int(d.get("mode_no", 0)), 0, Game.MODES.size() - 1)
	var mode: String = str(Game.MODES[mode_no])
	var mp_opts: Array = Game.mp_type_options()
	var mp: String = str(mp_opts[clampi(int(d.get("mp_type", 0)), 0, mp_opts.size() - 1)])
	var tpl_no: int = int(cfg.get("template", 1))
	var sex_idx: int = int(_sel.get("sex", 0))
	var hero_kind: String = str(cfg.get("hero_kind", "标准"))
	var tpl_name: String = str(d.get("template_name", ""))

	# 左侧实时立绘预览：女 500 + template，其余 280 + template；畅想取克隆人物头像代号。
	var pid_num: int = (500 if sex_idx == 1 else 280) + tpl_no
	if hero_kind == "畅想":
		pid_num = int(d.get("head_id", pid_num))
	var portrait_tex: Texture2D = AssetLoader.load_first(PackedStringArray([
		"portraits/body/%d.png" % pid_num,
		"portraits/head/%d.png" % pid_num,
	]))
	_portrait_rect.texture = portrait_tex
	var is_xx: bool = hero_kind == "畅想"
	var is_fy: bool = is_xx and int(d.get("clone_pid", 0)) == 684
	if is_xx:
		_portrait_name_label.text = str(d.get("hero_name", cfg.get("name", "陆离")))
		_portrait_sub_label.text = "男 · 异界隐藏畅想 · 天外之魔" if is_fy else ("%s · 畅想主角 · %s" % [str(d.get("sex_label", "男")), tpl_name])
	else:
		_portrait_name_label.text = str(cfg.get("name", "陆离"))
		_portrait_sub_label.text = "%s · %s主角 · %s" % [str(cfg.get("sex", "男性")), hero_kind, tpl_name]

	# 畅想模式自带角色姓名与性别，隐藏人名与性别栏；古月方源另隐藏无关的阶数/兵器补偿/武林内力行
	if _name_row != null:
		_name_row.visible = not is_xx
	if _secret_banner != null and not is_fy:
		_secret_banner.hide()
	if _sex_row != null:
		_sex_row.visible = not is_xx
	if _template_row != null:
		_template_row.visible = not is_xx
	if _clone_row != null:
		_clone_row.visible = is_xx
	if _clone_unlock_row != null:
		_clone_unlock_row.visible = is_xx
	if _clone_tier_row != null:
		_clone_tier_row.visible = is_xx and not is_fy
	if _xx_choice_row != null:
		_xx_choice_row.visible = is_xx and not is_fy
	if _weapon_comp_row != null:
		_weapon_comp_row.visible = is_xx and not is_fy
	if _mp_row != null:
		_mp_row.visible = not is_fy
	_talent_agility_row.visible = (not is_xx) and tpl_no == 10
	if _clone_option != null and is_xx:
		var sel_idx_sync := _clone_ids.find(int(d.get("clone_pid", 0)))
		if sel_idx_sync >= 0 and _clone_option.selected != sel_idx_sync:
			_clone_option.select(sel_idx_sync)
	if is_fy:
		if _awaken_title != null:
			_awaken_title.text = "空窍上限"
		_awaken_value.text = "五转·紫晶巅峰（六转以下）"
		if _special_title != null:
			_special_title.text = "本命奇蛊"
		_special_value.text = "春秋蝉（光阴回档限3次）"
	else:
		if _awaken_title != null:
			_awaken_title.text = "觉醒血量"
		_awaken_value.text = "%s（×%d +%d）" % [
			str(d.get("awaken_label", "—")),
			int(d.get("hp_factor", 2)),
			int(d.get("hp_bonus_flat", 201)),
		]
		if _special_title != null:
			_special_title.text = "特殊武功"
		_special_value.text = str(d.get("special_skill", "—"))

	var team_text: String = "仅主角参战" if bool(d.get("solo_battle", false)) else ("队友可参战（上限 %d 人）" % int(d.get("team_limit", 6)))
	var rouge_text: String = "开启（战后三选一，十次重置）" if bool(d.get("roguelike", false)) else "关闭"
	var penalty_count: int = int(d.get("penalty_item_count", 0))
	var penalty_text: String = "无" if penalty_count <= 0 else ("道具 326 ×%d" % penalty_count)
	var inner_cap_preview: int = int(Game.preview_inner_cap(cfg, d))
	var inner_cap_base: int = int(d.get("inner_cap", 2999))

	var mp_name_lbl := "空窍真元" if is_fy else "内力"
	var mp_attr_lbl := "空窍境界" if is_fy else "内属"
	var mp_val_text := "一转·青铜真元" if is_fy else mp
	_attrs_rtl.text = "\n".join([
		"[color=#60787B]等级[/color] 1    [color=#60787B]资质[/color] [color=#C44536][b]%d[/b][/color]    [color=#60787B]%s[/color] %s" % [int(d.get("iq", 1)), mp_attr_lbl, mp_val_text],
		"[color=#60787B]气血[/color] %d    [color=#60787B]%s[/color] %d    [color=#60787B]体力[/color] %d" % [
			int(d.get("hp_max", 50)), mp_name_lbl, int(d.get("mp_max", 100)), int(d.get("stamina", 100))],
		"[color=#60787B]攻击[/color] %d    [color=#60787B]防御[/color] %d    [color=#60787B]轻功[/color] %d" % [
			int(d.get("atk", 30)), int(d.get("def", 30)), int(d.get("agi", 30))],
		"[color=#60787B]%s上限（预览）[/color] %d    [color=#60787B]基础段[/color] %d" % [mp_name_lbl, inner_cap_preview, inner_cap_base],
		"[color=#60787B]修炼经验系数[/color] ×%.2f" % float(d.get("train_exp_mul", 1.0)),
		"[color=#60787B]参战[/color] %s" % team_text,
		"[color=#60787B]肉鸽[/color] %s" % rouge_text,
	])

	_iq_bound_hint.text = "%s上限（预览）%d（资质基础段 %d，未含加成）· 修炼所需经验系数 ×%.2f" % [
		mp_name_lbl, inner_cap_preview, inner_cap_base, float(d.get("train_exp_mul", 1.0))]

	# 右栏描述
	_desc_mode.text = str(MODE_DESC.get(mode, ""))
	if _mp_card_title != null:
		_mp_card_title.text = "空窍真元（异界体系）" if is_fy else "内力性质"
	_desc_mp.text = "无武林内力之说，以一转青铜至五转紫晶空窍真元催动凡蛊，天生调和百无禁忌；彻底隔绝武侠秘籍，须凭探索寻蛊、十四天书破转与百蛊淬体成长。" if is_fy else str(MP_DESC.get(mp, ""))
	var is_debug: bool = OS.get_cmdline_args().has("--debug") or OS.get_cmdline_user_args().has("--debug")

	# 关键修正：畅想模式必须将 ctx_base["标准"] 置 0，否则 ContentDB._resolve_talent_key 会误读标准模板 1（盖世神拳）！
	var talent_name: String = "—"
	var title_name: String = "—"
	var talent_lines: Array = []
	var ctx_base: Dictionary = {"标准": (0 if is_xx else tpl_no), "畅想": (int(d.get("clone_pid", 0)) if is_xx else 0)}
	if ContentDB != null and ContentDB.has_method("get_talent_name"):
		talent_name = String(ContentDB.call("get_talent_name", 0, {}, ctx_base))
	if ContentDB != null and ContentDB.has_method("get_title_name"):
		title_name = String(ContentDB.call("get_title_name", 0, {}, ctx_base))
	if ContentDB != null and ContentDB.has_method("get_talent_desc_lines"):
		var raw_lines: Variant = ContentDB.call("get_talent_desc_lines", 0, {}, ctx_base, false)
		if raw_lines is Array:
			talent_lines = raw_lines as Array
	var tpl_effects_v: Variant = d.get("template_effects", {})
	var tpl_effects: Dictionary = tpl_effects_v if tpl_effects_v is Dictionary else {}
	if is_xx:
		var cpid := int(d.get("clone_pid", 1))
		var c_tier_true := XiangxiangUnlock.role_tier(cpid)
		var c_unlocked := XiangxiangUnlock.is_unlocked(cpid)
		var c_hint := XiangxiangUnlock.unlock_hint(cpid, _lookup_role_name)
		var mrt: Array = d.get("martial", [0, 0, 0, 0, 0])
		var mvals := [0, 0, 0, 0, 0]
		for mi in mini(mrt.size(), 5):
			mvals[mi] = int(mrt[mi])
		var status_col := "#1F7A4C" if c_unlocked else "#C44536"
		if is_fy:
			_talent_title_label.text = "异界隐藏人物 · 古月方源"
			_desc_hero.text = "称号：天外之魔（炼天魔尊 / 大爱仙尊） · 天赋：%s" % talent_name
			var fy_parts: PackedStringArray = PackedStringArray([
				"[color=#1F7A4C][b]【隐藏解锁】[/b]已解锁 · 异界破界硬核线（无常规存档，春秋蝉限三次光阴锚点）[/color]",
				"[color=#1C6A96][b]【称号态】[/b][/color]常态·天外之魔 ｜ 品德≤40·炼天魔尊 ｜ 品德≥70·大爱仙尊",
				"",
			])
			if not talent_lines.is_empty():
				fy_parts.append(_lua_lines_to_bbcode(talent_lines))
			_talent_rtl.text = "\n".join(fy_parts)
		else:
			_talent_title_label.text = "畅想角色 · %s（%d阶）" % [tpl_name, c_tier_true]
			var t_disp := title_name if not title_name.is_empty() else "—"
			_desc_hero.text = ("称号：%s · 天赋：%s（#%d %s）" % [t_disp, talent_name, cpid, tpl_name]) if is_debug else ("称号：%s · 天赋：%s" % [t_disp, talent_name])
			var xx_parts: PackedStringArray = PackedStringArray([
				"[color=%s][b]【解锁状态】[/b]%s[/color]" % [status_col, c_hint],
				"[color=#1C6A96][b]【兵器值】[/b][/color]拳掌 %d / 指法 %d / 御剑 %d / 耍刀 %d / 奇兵 %d" % [
					mvals[0], mvals[1], mvals[2], mvals[3], mvals[4]],
			])
			if not talent_lines.is_empty():
				xx_parts.append("")
				xx_parts.append(_lua_lines_to_bbcode(talent_lines))
			_talent_rtl.text = "\n".join(xx_parts)
		if _start_btn != null:
			_start_btn.disabled = not c_unlocked
			_start_btn.text = "开始闯荡江湖" if c_unlocked else "该角色未解锁（可一键解锁）"
	else:
		_desc_hero.text = ("标准主角模板：%s（属性按原版 ChooseBZ 写入）。" % tpl_name) if is_debug else ("标准主角模板：%s。" % tpl_name)
		if _start_btn != null:
			_start_btn.disabled = false
			_start_btn.text = "开始闯荡江湖"
		_talent_title_label.text = "模板天赋 · %s" % talent_name
		var template_effect_text: String = _format_template_effects(tpl_effects)
		var rtl_parts: PackedStringArray = PackedStringArray()
		rtl_parts.append("[color=#1C6A96][b]【初始加成】[/b][/color]%s" % template_effect_text)
		if not talent_lines.is_empty():
			rtl_parts.append(_lua_lines_to_bbcode(talent_lines))
		else:
			rtl_parts.append("[color=#60787B]暂无详细天赋说明。[/color]")
		_talent_rtl.text = "\n".join(rtl_parts)

	_summary.text = "难度 %d · %s · 娱乐额外道具：%s · 周目 1（新建）" % [
		int(d.get("difficulty_no", 1)),
		str(cfg.get("difficulty", "入门")),
		penalty_text,
	]

func _refresh_button_styles() -> void:
	for key_v in _choice_buttons:
		var key: String = str(key_v)
		var btns_v: Variant = _choice_buttons.get(key, [])
		if not (btns_v is Array):
			continue
		var btns: Array = btns_v as Array
		var active_idx: int = int(_sel.get(key, 0))
		for i in btns.size():
			var b: Button = btns[i] as Button
			if b != null:
				UITheme.style_sw_button(b, "ink" if i == active_idx else "normal", 12, 6)


func _format_template_effects(effects: Dictionary) -> String:
	var parts: Array[String] = []
	var agi_opts: Array = Game.talent_agility_options()
	var mp_names := ["阴性", "阳性", "调和"]
	for key in effects:
		var label: String = str(key)
		var val_text: String = str(effects[key])
		if label == "天赋轻功":
			var skill_id: int = clampi(int(effects[key]) - 138, 0, agi_opts.size() - 1)
			label = "天赋轻功·%s" % str(agi_opts[skill_id])
		elif label == "天赋内功":
			var sk: Dictionary = ContentDB.get_skill(str(int(effects[key]))) if ContentDB != null else {}
			var sk_name: String = str(sk.get("name", ""))
			label = "天赋内功·%s" % (sk_name if not sk_name.is_empty() else str(effects[key]))
		elif label == "内力性质":
			var idx: int = clampi(int(effects[key]), 0, 2)
			val_text = mp_names[idx]
		parts.append("%s %s" % [label, val_text])
	return "、".join(parts) if not parts.is_empty() else "无"

static func _lua_lines_to_bbcode(lines: Array) -> String:
	var out: PackedStringArray = PackedStringArray()
	for line_v in lines:
		var line: String = String(line_v)
		if line == "Ｎ" or line.strip_edges().is_empty():
			out.append("")
			continue
		out.append(_convert_lua_line(line))
	return "\n".join(out)

static func _convert_lua_line(raw: String) -> String:
	var bb: String = ""
	var cur_col: String = ""
	var n: int = raw.length()
	var i: int = 0
	while i < n:
		var ch: String = raw.substr(i, 1)
		if ch == "Ｎ":
			if not cur_col.is_empty():
				bb += "[/color]"
				cur_col = ""
			bb += "\n"
			i += 1
			continue
		if ch == "Ｈ":
			bb += "\n"
			i += 1
			continue
		if SW_LUA_COLORS.has(ch):
			var nxt: String = String(SW_LUA_COLORS[ch])
			if nxt != cur_col:
				if not cur_col.is_empty():
					bb += "[/color]"
				cur_col = nxt
				if not cur_col.is_empty():
					bb += "[color=%s]" % cur_col
			i += 1
			continue
		if ch == "[":
			bb += "[lb]"
		else:
			bb += ch
		i += 1
	if not cur_col.is_empty():
		bb += "[/color]"
	return bb

# 编辑中允许清空、逐位输入，不把中间值写回输入框。
func _preview_iq() -> int:
	var edit := _iq_spin.get_line_edit()
	if edit.has_focus() and edit.text.is_valid_int():
		return clampi(edit.text.to_int(), 1, 100)
	return int(_iq_spin.value)

func _input(event: InputEvent) -> void:
	if _iq_spin == null:
		return
	var edit := _iq_spin.get_line_edit()
	if not edit.has_focus():
		return
	if event is InputEventKey and event.pressed and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		get_viewport().set_input_as_handled()
	elif not (event is InputEventMouseButton and event.pressed and not _iq_spin.get_global_rect().has_point(event.position)):
		return
	_iq_spin.apply()
	edit.release_focus()
	_refresh()

func _on_start() -> void:
	_iq_spin.apply()
	_iq_spin.get_line_edit().release_focus()
	var cfg := _build_config()
	if str(cfg.get("hero_kind", "标准")) == "畅想":
		var cpid := int(cfg.get("clone_pid", 0))
		if not XiangxiangUnlock.is_unlocked(cpid):
			_refresh()
			return
	DialogueBox.clear_history()
	Game.apply_new_game(cfg)
	Game.change_scene("res://scenes/explore.tscn")

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Game.change_scene("res://scenes/main_menu.tscn")
