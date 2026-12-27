## 人物天赋与称号卷轴弹窗（宋瓷天青月白风格）
## 右键战场人物 / 状态卡点击打开，展示头像、天赋徽记、称号、二级战斗属性与完整天赋词条。
class_name TalentDetailPopup
extends Control

signal closed

const Rules := preload("res://scripts/battle/battle_rules.gd")

const SW_LUA_COLORS: Dictionary = {
	"Ｌ": "#1B7356",  # 青玉 / 深翠（高对比）
	"Ｒ": "#C44536",  # 朱砂
	"Ｇ": "#9C6E19",  # 鎏金 / 铜金
	"Ｄ": "#1C6A96",  # 靛青 / 天青深蓝
	"Ｚ": "#6E3A8E",  # 紫黛
	"Ｏ": "#B55A14",  # 琥珀 / 赭橙
	"Ｗ": "#142528",  # 墨黑（回归正文墨色）
	"Ｙ": "#9C6E19",  # 淡金转铜金
	"Ｋ": "#A83B68",  # 绛粉
	"Ｂ": "#60787B",  # 淡墨灰
}

var _backdrop: ColorRect
var _card: PanelContainer
var _portrait: TextureRect
var _name_label: Label
var _talent_badge: PanelContainer
var _talent_label: Label
var _title_pill: PanelContainer
var _title_label: Label
var _vitals_label: Label
var _rates_label: Label
var _body_rtl: RichTextLabel
var _close_btn: Button

var _built := false
var _head_cache: Dictionary = {}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UITheme.make_sw_theme()
	_ensure_ui()
	visible = false

func _ensure_ui() -> void:
	if _built:
		return
	_built = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var font: Font = UITheme.load_font()

	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.05, 0.08, 0.09, 0.62)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(_on_backdrop_gui_input)
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(MobileUI.size_for(1220, 1000), MobileUI.size_for(780, 720)) if MobileUI.active else Vector2(760, 580)
	_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.78), 2, 26, 22, 20, 8))
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.gui_input.connect(_on_card_gui_input)
	center.add_child(_card)

	var root_vbox := VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 16)
	_card.add_child(root_vbox)

	# 顶部信息卡（头像 + 姓名 / 天赋 / 称号 / 生命内力 / 二级属性）
	var header_panel := PanelContainer.new()
	header_panel.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.96), Color(UITheme.SW_BRASS, 0.48), 1, 14, 12, 14, 2))
	root_vbox.add_child(header_panel)

	var header_hbox := HBoxContainer.new()
	header_hbox.add_theme_constant_override("separation", 16)
	header_panel.add_child(header_hbox)

	var port_frame := PanelContainer.new()
	port_frame.custom_minimum_size = Vector2(114, 114) if MobileUI.active else Vector2(96, 96)
	port_frame.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		UITheme.SW_IVORY, UITheme.SW_BRASS, 2, 4, 4, 12, 2))
	header_hbox.add_child(port_frame)

	_portrait = TextureRect.new()
	_portrait.custom_minimum_size = Vector2(104, 104) if MobileUI.active else Vector2(86, 86)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	port_frame.add_child(_portrait)

	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", 6)
	header_hbox.add_child(info_vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	info_vbox.add_child(top_row)

	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", MobileUI.size_for(32, 26) if MobileUI.active else 24)
	_name_label.add_theme_color_override("font_color", UITheme.SW_INK)
	if font != null:
		_name_label.add_theme_font_override("font", font)
	top_row.add_child(_name_label)

	_talent_badge = PanelContainer.new()
	_talent_badge.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_CELADON, 0.72), Color(0.106, 0.451, 0.337, 0.65), 1, 12, 4))
	top_row.add_child(_talent_badge)
	_talent_label = Label.new()
	_talent_label.add_theme_font_size_override("font_size", MobileUI.size_for(22, 18) if MobileUI.active else 14)
	_talent_label.add_theme_color_override("font_color", Color("#165B44"))
	if font != null:
		_talent_label.add_theme_font_override("font", font)
	_talent_badge.add_child(_talent_label)

	_title_pill = PanelContainer.new()
	_title_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(0.87, 0.82, 0.70, 0.95), UITheme.SW_BRASS, 1, 12, 4))
	top_row.add_child(_title_pill)
	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", MobileUI.size_for(22, 18) if MobileUI.active else 14)
	_title_label.add_theme_color_override("font_color", Color("#8A5D12"))
	if font != null:
		_title_label.add_theme_font_override("font", font)
	_title_pill.add_child(_title_label)

	_vitals_label = Label.new()
	_vitals_label.add_theme_font_size_override("font_size", MobileUI.size_for(23, 19) if MobileUI.active else 16)
	_vitals_label.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	if MobileUI.active:
		_vitals_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if font != null:
		_vitals_label.add_theme_font_override("font", font)
	info_vbox.add_child(_vitals_label)

	_rates_label = Label.new()
	_rates_label.add_theme_font_size_override("font_size", MobileUI.size_for(22, 18) if MobileUI.active else 15)
	_rates_label.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	if MobileUI.active:
		_rates_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if font != null:
		_rates_label.add_theme_font_override("font", font)
	info_vbox.add_child(_rates_label)

	# 分隔标题
	var sec_hdr := Label.new()
	sec_hdr.text = "天赋秘传 · 武道卷宗"
	sec_hdr.add_theme_font_size_override("font_size", MobileUI.size_for(22, 18) if MobileUI.active else 16)
	sec_hdr.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	if font != null:
		sec_hdr.add_theme_font_override("font", font)
	root_vbox.add_child(sec_hdr)

	# 正文滚动区
	var body_panel := PanelContainer.new()
	body_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_panel.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.94), Color(UITheme.SW_BRASS, 0.36), 1, 18, 16, 12, 1))
	root_vbox.add_child(body_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(680, 300)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_panel.add_child(scroll)

	var body_pad := MarginContainer.new()
	body_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_pad.add_theme_constant_override("margin_right", 8)
	body_pad.add_theme_constant_override("margin_top", 2)
	body_pad.add_theme_constant_override("margin_bottom", 4)
	scroll.add_child(body_pad)

	_body_rtl = RichTextLabel.new()
	_body_rtl.bbcode_enabled = true
	_body_rtl.fit_content = true
	_body_rtl.scroll_active = false
	_body_rtl.selection_enabled = not MobileUI.active
	_body_rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE if MobileUI.active else Control.MOUSE_FILTER_PASS
	_body_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_rtl.add_theme_color_override("default_color", UITheme.SW_INK)
	_body_rtl.add_theme_font_size_override("normal_font_size", 18)
	_body_rtl.add_theme_font_size_override("bold_font_size", 19)
	if MobileUI.active:
		_body_rtl.add_theme_font_size_override("normal_font_size", MobileUI.size_for(28, 21))
		_body_rtl.add_theme_font_size_override("bold_font_size", MobileUI.size_for(29, 22))
		MobileUI.touch_scroll(scroll)
	_body_rtl.add_theme_constant_override("line_separation", 7)
	if font != null:
		_body_rtl.add_theme_font_override("normal_font", font)
		_body_rtl.add_theme_font_override("bold_font", font)
	body_pad.add_child(_body_rtl)

	# 底部栏
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	root_vbox.add_child(foot)

	var hint := Label.new()
	hint.text = "轻触空白处或点合卷关闭" if MobileUI.active else "按 Esc 或右键空白处合卷"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.add_theme_font_size_override("font_size", MobileUI.size_for(20, 17) if MobileUI.active else 14)
	hint.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	if font != null:
		hint.add_theme_font_override("font", font)
	foot.add_child(hint)

	_close_btn = Button.new()
	_close_btn.text = "合卷关闭"
	_close_btn.custom_minimum_size = Vector2(180, MobileUI.size_for(58, 48)) if MobileUI.active else Vector2(140, 40)
	_close_btn.add_theme_font_size_override("font_size", MobileUI.size_for(24, 20) if MobileUI.active else 16)
	UITheme.style_sw_button(_close_btn, "ink", 18, 8)
	_close_btn.pressed.connect(close_popup)
	foot.add_child(_close_btn)

func open_person(person_id: int, person_dict: Dictionary, ctx_base: Dictionary = {}, extra_rates: Dictionary = {}) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ensure_ui()
	var cdb: Node = _content_db()
	var pname: String = String(person_dict.get("姓名", person_dict.get("name", "无名")))
	if cdb != null and cdb.has_method("display"):
		pname = String(cdb.call("display", pname))
	_name_label.text = pname

	var head_id: String = str(int(person_dict.get("头像代号", person_dict.get("head_id", 0))))
	_portrait.texture = _load_head(head_id)

	var talent_name: String = ""
	if cdb != null and cdb.has_method("get_talent_name"):
		talent_name = String(cdb.call("get_talent_name", person_id, person_dict, ctx_base))
	if talent_name.is_empty():
		talent_name = String(person_dict.get("天赋", ""))
	if talent_name.is_empty():
		_talent_badge.visible = false
	else:
		_talent_badge.visible = true
		_talent_label.text = "天赋 · %s" % talent_name

	var title_name: String = ""
	if cdb != null and cdb.has_method("get_title_name"):
		title_name = String(cdb.call("get_title_name", person_id, person_dict, ctx_base))
	if title_name.is_empty():
		title_name = String(person_dict.get("称号", ""))
	if title_name.is_empty():
		_title_pill.visible = false
	else:
		_title_pill.visible = true
		_title_label.text = title_name

	refresh_vitals(person_dict, extra_rates)

	var lines: Array = []
	if cdb != null and cdb.has_method("get_talent_desc_lines"):
		var raw_lines: Variant = cdb.call("get_talent_desc_lines", person_id, person_dict, ctx_base)
		if raw_lines is Array:
			lines = raw_lines as Array
	if not lines.is_empty():
		_body_rtl.text = _lua_lines_to_bbcode(lines)
	else:
		_body_rtl.text = _build_fallback_summary(person_id, person_dict, cdb)

	visible = true

func refresh_vitals(person_dict: Dictionary, extra_rates: Dictionary = {}) -> void:
	var lv: int = int(person_dict.get("等级", person_dict.get("level", 1)))
	var hp: int = int(person_dict.get("生命", person_dict.get("hp", 0)))
	var hp_max: int = int(person_dict.get("生命最大值", person_dict.get("max_hp", maxi(1, hp))))
	var mp: int = int(person_dict.get("内力", person_dict.get("mp", 0)))
	var mp_max: int = int(person_dict.get("内力最大值", person_dict.get("mp_max", maxi(1, mp))))
	var iq: int = int(person_dict.get("资质", person_dict.get("talent", 50)))
	_vitals_label.text = "Lv %d  ·  气血 %d / %d  ·  内力 %d / %d  ·  资质 %d" % [lv, hp, hp_max, mp, mp_max, iq]

	var rates: Dictionary = extra_rates
	if rates.is_empty():
		rates = Rules.calc_secondary_rates(person_dict)
	var r_combo: int = int(rates.get("combo", 0))
	var r_crit: int = int(rates.get("crit", 0))
	var r_fx: int = int(rates.get("fx", 0))
	var r_crit_dmg: int = int(rates.get("crit_dmg", 135))
	_rates_label.text = "连击 %d%%  ·  暴击 %d%%  ·  特效 %d%%  ·  暴伤 %d%%" % [r_combo, r_crit, r_fx, r_crit_dmg]

func close_popup() -> void:
	if not visible:
		return
	visible = false
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_popup()
		return
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo and ek.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close_popup()
			return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			get_viewport().set_input_as_handled()
			close_popup()

func _on_backdrop_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_LEFT):
			close_popup()

func _on_card_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			close_popup()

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

static func _build_fallback_summary(person_id: int, p: Dictionary, cdb: Node) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var atk: int = int(p.get("攻击力", p.get("atk", 0)))
	var def_v: int = int(p.get("防御力", p.get("def", 0)))
	var agi: int = int(p.get("轻功", p.get("agi", 0)))
	parts.append("[color=#1C6A96][b]【基础战力】[/b][/color] 攻击 %d  ·  防御 %d  ·  轻功 %d" % [atk, def_v, agi])

	var masteries: PackedStringArray = PackedStringArray()
	for pair in [["拳掌", "拳掌功夫"], ["指法", "指法技巧"], ["御剑", "御剑能力"], ["耍刀", "耍刀技巧"], ["奇门", "特殊兵器"], ["暗器", "暗器技巧"]]:
		var lbl: String = String(pair[0])
		var key: String = String(pair[1])
		var val: int = int(p.get(key, 0))
		if val > 0:
			masteries.append("%s %d" % [lbl, val])
	if not masteries.is_empty():
		parts.append("[color=#1B7356][b]【兵器造诣】[/b][/color] %s" % "  ·  ".join(masteries))

	var ext_tags: PackedStringArray = PackedStringArray()
	if int(p.get("左右互搏", p.get("double_hit", 0))) == 1:
		ext_tags.append("左右互搏")
	var wuxue: int = int(p.get("武学常识", p.get("wuxue", 0)))
	if wuxue > 0:
		ext_tags.append("武学常识 %d" % wuxue)
	var tf_wg: int = int(p.get("天赋外功", 0))
	if tf_wg > 0:
		ext_tags.append("天赋外功 #%d" % tf_wg)
	if not ext_tags.is_empty():
		parts.append("[color=#9C6E19][b]【先天禀赋】[/b][/color] %s" % "  ·  ".join(ext_tags))

	var wai_list: PackedStringArray = PackedStringArray()
	var nei_list: PackedStringArray = PackedStringArray()
	var qing_list: PackedStringArray = PackedStringArray()
	for slot in range(1, 13):
		var sid: int = int(p.get("武功%d" % slot, 0))
		if sid <= 0:
			continue
		var lv_raw: int = int(p.get("武功等级%d" % slot, 0))
		var lv: int = clampi(int(floorf(float(lv_raw) / 100.0)) + 1, 1, 11)
		var lv_tag: String = "极" if lv_raw >= 990 else ("%d重" % lv)
		var sname: String = "武功#%d" % sid
		var wg_type: int = 0
		if cdb != null and cdb.has_method("get_skill"):
			var sk_v: Variant = cdb.call("get_skill", str(sid))
			if sk_v is Dictionary and not (sk_v as Dictionary).is_empty():
				var sk: Dictionary = sk_v as Dictionary
				sname = String(sk.get("name", sname))
				if cdb.has_method("display"):
					sname = String(cdb.call("display", sname))
				var jy_v: Variant = sk.get("jy", null)
				if jy_v is Dictionary:
					wg_type = int((jy_v as Dictionary).get("武功类型", 0))
		var entry: String = "%s（%s）" % [sname, lv_tag]
		if wg_type == 11:
			nei_list.append(entry)
		elif wg_type == 12 or wg_type == 13:
			qing_list.append(entry)
		else:
			wai_list.append(entry)
	if not wai_list.is_empty():
		parts.append("[color=#C44536][b]【已修外功】[/b][/color] %s" % "、".join(wai_list))
	if not nei_list.is_empty():
		parts.append("[color=#6E3A8E][b]【已修内功】[/b][/color] %s" % "、".join(nei_list))
	if not qing_list.is_empty():
		parts.append("[color=#1C6A96][b]【已修轻功】[/b][/color] %s" % "、".join(qing_list))
	if wai_list.is_empty() and nei_list.is_empty() and qing_list.is_empty():
		parts.append("[color=#60787B]角色 #%d 暂无可展示的武功与专属天赋词条。[/color]" % person_id)
	return "\n\n".join(parts)

func _load_head(head_id: String) -> Texture2D:
	if head_id.is_empty():
		return null
	if _head_cache.has(head_id):
		return _head_cache[head_id] as Texture2D
	var tex: Texture2D = AssetLoader.load_first(PackedStringArray(["portraits/head/%s.png" % head_id]))
	_head_cache[head_id] = tex
	return tex

static func _content_db() -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if not (ml is SceneTree):
		return null
	var tree: SceneTree = ml as SceneTree
	if tree.root == null:
		return null
	return tree.root.get_node_or_null("ContentDB")
