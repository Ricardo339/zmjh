## 统一 UI 主题：Persona 5 × 朱砂水墨高张力风格（曜石黑 + 宣纸白 + 朱砂红 + 鎏金点缀）
## 保留旧常量名（GOLD2 / TEXT / DIM / PANEL 等）以兼容全工程所有已有面板，
## 并提供 P5 锐边卡片、硬投影、斜切红条与高亮交互按钮工厂。
class_name UITheme
extends RefCounted

const FONT_PATH := "res://assets/fonts/NotoSerifSC-VF.ttf"

## ---- Persona 5 × 朱砂水墨核心色板 ----
const P5_BLACK := Color("0b0b0e")
const P5_CHARCOAL := Color("15151a")
const P5_CARD := Color("1c1c23")
const P5_CARD_HI := Color("262630")
const P5_RED := Color("d9232e")
const P5_RED_BRIGHT := Color("ef3542")
const P5_RED_DARK := Color("88111a")
const P5_WHITE := Color("faf8f2")
const P5_GOLD := Color("f4c652")
const P5_MUTED := Color("9ea0aa")

## ---- 兼容旧常量名（全工程面板沿用） ----
const INK := Color("0d0d11")
const PANEL := Color(21.0 / 255.0, 21.0 / 255.0, 26.0 / 255.0, 0.94)
const PANEL2 := Color(34.0 / 255.0, 34.0 / 255.0, 42.0 / 255.0, 0.96)
const PANEL_SOLID := Color(18.0 / 255.0, 18.0 / 255.0, 23.0 / 255.0, 0.98)
const VEIL := Color(10.0 / 255.0, 10.0 / 255.0, 14.0 / 255.0, 0.72)
const VEIL_LIGHT := Color(10.0 / 255.0, 10.0 / 255.0, 14.0 / 255.0, 0.52)
const LINE := Color(250.0 / 255.0, 248.0 / 255.0, 242.0 / 255.0, 0.65)
const LINE2 := Color(250.0 / 255.0, 248.0 / 255.0, 242.0 / 255.0, 0.24)
const GOLD := Color("d4c49e")
const GOLD2 := Color("faf8f2")
const TEXT := Color("f4f2ec")
const DIM := Color("c6c7cf")
const FAINT := Color("8c8e99")
const JADE := Color("4ed8a8")
const CINNABAR := Color("ef3b45")
const AZURE := Color("5ec4ff")

## ---- 周天星盘 · 古旧茶宣 × 烟青瓷釉护眼色板 ----
const SW_IVORY := Color("d9d2c2")
const SW_IVORY_PURE := Color("e4decb")
const SW_CELADON := Color("b4cbc4")
const SW_CELADON_DEEP := Color("769d94")
const SW_CELADON_MIST := Color(0.706, 0.796, 0.769, 0.45)
const SW_INK := Color("162629")
const SW_INK_SOFT := Color("2e474b")
const SW_INK_MUTED := Color("556c70")
const SW_BRASS := Color("a88444")
const SW_BRASS_LIGHT := Color("cfb073")
const SW_CINNABAR := Color("b33c2e")
const SW_CINNABAR_SOFT := Color(179.0 / 255.0, 60.0 / 255.0, 46.0 / 255.0, 0.14)

static var _font: Font = null

static func load_font() -> Font:
	if _font == null:
		_font = load(FONT_PATH)
	return _font

## P5 锐利高对比卡片（硬黑偏移投影 + 锐角白/红边框）
static func p5_card_style(bg: Color = P5_CHARCOAL, border: Color = Color(1, 1, 1, 0.72),
		border_w: int = 2, pad_x: int = 16, pad_y: int = 14, shadow_px: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if shadow_px > 0:
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.85)
		sb.shadow_offset = Vector2(shadow_px, shadow_px)
		sb.shadow_size = 1
	return sb

## P5 按钮样式（normal / hover / active / primary / danger）
static func p5_button_style(kind: String = "normal", hovered: bool = false, pad_x: int = 14, pad_y: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	match kind:
		"active", "primary":
			sb.bg_color = P5_RED_BRIGHT if hovered else P5_RED
			sb.border_color = P5_WHITE
			sb.set_border_width_all(2)
		"white":
			sb.bg_color = P5_WHITE if not hovered else P5_RED_BRIGHT
			sb.border_color = P5_BLACK if not hovered else P5_WHITE
			sb.set_border_width_all(2)
		"danger":
			sb.bg_color = Color("b91c1c") if hovered else Color("4a1218")
			sb.border_color = P5_RED_BRIGHT if hovered else Color(0.95, 0.45, 0.48, 0.65)
			sb.set_border_width_all(2)
		_:
			sb.bg_color = P5_RED if hovered else P5_CARD
			sb.border_color = P5_WHITE if hovered else Color(1, 1, 1, 0.32)
			sb.set_border_width_all(2 if hovered else 1)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.78)
	sb.shadow_offset = Vector2(3, 3)
	sb.shadow_size = 1
	return sb

static func style_p5_button(btn: Button, kind: String = "normal", pad_x: int = 14, pad_y: int = 8) -> void:
	btn.add_theme_stylebox_override("normal", p5_button_style(kind, false, pad_x, pad_y))
	btn.add_theme_stylebox_override("hover", p5_button_style(kind, true, pad_x, pad_y))
	btn.add_theme_stylebox_override("pressed", p5_button_style("primary", true, pad_x, pad_y))
	btn.add_theme_stylebox_override("focus", p5_button_style(kind, true, pad_x, pad_y))
	var fc := P5_BLACK if kind == "white" else P5_WHITE
	btn.add_theme_color_override("font_color", fc)
	btn.add_theme_color_override("font_hover_color", P5_WHITE)
	btn.add_theme_color_override("font_pressed_color", P5_WHITE)

## 默认面板 StyleBox（兼容旧调用）
static func panel_style(filled: bool = true) -> StyleBoxFlat:
	if not filled:
		return p5_card_style(Color(0, 0, 0, 0), LINE, 1, 14, 10, 0)
	return p5_card_style(PANEL, Color(1, 1, 1, 0.55), 2, 16, 12, 5)

## 主菜单 / 通用按钮 StyleBox（兼容旧调用）
static func button_style(hover: bool = false, primary: bool = false) -> StyleBoxFlat:
	return p5_button_style("primary" if primary else "normal", hover, 18, 10)

## 构造默认 Theme，挂到界面根 Control 上
static func make_theme() -> Theme:
	var theme := Theme.new()
	var font := load_font()
	if font:
		theme.default_font = font
	theme.default_font_size = 16

	theme.set_stylebox("panel", "PanelContainer", panel_style(true))

	theme.set_color("font_color", "Button", P5_WHITE)
	theme.set_color("font_hover_color", "Button", P5_WHITE)
	theme.set_color("font_pressed_color", "Button", P5_WHITE)
	theme.set_font_size("font_size", "Button", 18)

	theme.set_stylebox("normal", "Button", p5_button_style("normal", false))
	theme.set_stylebox("hover", "Button", p5_button_style("normal", true))
	theme.set_stylebox("pressed", "Button", p5_button_style("primary", true))
	theme.set_stylebox("disabled", "Button", p5_button_style("normal", false))

	theme.set_color("font_color", "Label", TEXT)
	theme.set_color("font_color", "TabBar", DIM)
	theme.set_color("font_selected_color", "TabBar", P5_WHITE)
	return theme

## ---- 周天星盘（古旧茶宣 × 烟青瓷釉）样式工厂 ----
static func sw_card_style(bg: Color = Color(SW_IVORY_PURE, 0.94),
		border: Color = Color(SW_BRASS, 0.48),
		border_w: int = 1, pad_x: int = 16, pad_y: int = 12,
		radius: int = 18, shadow_px: int = 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	if shadow_px > 0:
		sb.shadow_color = Color(0.078, 0.145, 0.157, 0.16)
		sb.shadow_offset = Vector2(0, float(shadow_px))
		sb.shadow_size = shadow_px * 2
	return sb

static func sw_pill_style(bg: Color = Color(SW_IVORY_PURE, 0.92),
		border: Color = Color(SW_BRASS, 0.50),
		border_w: int = 1, pad_x: int = 14, pad_y: int = 7) -> StyleBoxFlat:
	return sw_card_style(bg, border, border_w, pad_x, pad_y, 999, 2)

static func sw_button_style(kind: String = "normal", hovered: bool = false,
		pad_x: int = 16, pad_y: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	match kind:
		"active", "primary", "ink":
			sb.bg_color = Color("1f3a3e") if hovered else SW_INK
			sb.border_color = SW_BRASS_LIGHT if hovered else SW_BRASS
			sb.set_border_width_all(1)
		"cinnabar":
			sb.bg_color = Color("c6493a") if hovered else SW_CINNABAR
			sb.border_color = SW_BRASS_LIGHT
			sb.set_border_width_all(1)
		"celadon":
			sb.bg_color = SW_CELADON if hovered else Color(SW_CELADON, 0.62)
			sb.border_color = SW_BRASS if hovered else Color(SW_BRASS, 0.42)
			sb.set_border_width_all(1)
		_:
			sb.bg_color = Color(SW_IVORY_PURE, 0.98) if hovered else Color(SW_IVORY, 0.92)
			sb.border_color = SW_BRASS if hovered else Color(SW_BRASS, 0.45)
			sb.set_border_width_all(1)
	sb.set_corner_radius_all(999)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.shadow_color = Color(0.078, 0.145, 0.157, 0.14)
	sb.shadow_offset = Vector2(0, 3)
	sb.shadow_size = 5
	return sb

static func style_sw_button(btn: Button, kind: String = "normal", pad_x: int = 16, pad_y: int = 8) -> void:
	btn.add_theme_stylebox_override("normal", sw_button_style(kind, false, pad_x, pad_y))
	btn.add_theme_stylebox_override("hover", sw_button_style(kind, true, pad_x, pad_y))
	btn.add_theme_stylebox_override("pressed", sw_button_style("ink", true, pad_x, pad_y))
	btn.add_theme_stylebox_override("focus", sw_button_style(kind, true, pad_x, pad_y))
	var dark_bg := kind in ["active", "primary", "ink", "cinnabar"]
	var fc := SW_IVORY_PURE if dark_bg else SW_INK
	btn.add_theme_color_override("font_color", fc)
	btn.add_theme_color_override("font_hover_color", SW_IVORY_PURE if dark_bg else SW_INK)
	btn.add_theme_color_override("font_pressed_color", SW_IVORY_PURE)

static func sw_disc_style(selected: bool, hovered: bool, occupied: bool = true) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if selected:
		sb.bg_color = Color(SW_CELADON, 0.92)
		sb.border_color = SW_CINNABAR
		sb.set_border_width_all(2)
	elif hovered:
		sb.bg_color = Color(SW_IVORY_PURE, 0.98)
		sb.border_color = SW_BRASS
		sb.set_border_width_all(2)
	elif occupied:
		sb.bg_color = Color(0.80, 0.85, 0.82, 0.92)
		sb.border_color = Color(SW_BRASS, 0.56)
		sb.set_border_width_all(1)
	else:
		sb.bg_color = Color(SW_IVORY, 0.84)
		sb.border_color = Color(SW_INK_MUTED, 0.38)
		sb.set_border_width_all(1)
	sb.set_corner_radius_all(22)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_color = Color(0.078, 0.145, 0.157, 0.14)
	sb.shadow_offset = Vector2(0, 4)
	sb.shadow_size = 7
	return sb

static func sw_input_style(focused: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(SW_IVORY_PURE, 0.98) if focused else Color(SW_IVORY, 0.94)
	sb.border_color = SW_BRASS if focused else Color(SW_BRASS, 0.48)
	sb.set_border_width_all(2 if focused else 1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	sb.shadow_color = Color(0.078, 0.145, 0.157, 0.10)
	sb.shadow_offset = Vector2(0, 2)
	sb.shadow_size = 3
	return sb

static func sw_slider_style(fill: bool = false, highlighted: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if fill:
		sb.bg_color = SW_CINNABAR if highlighted else SW_BRASS
		sb.border_color = Color(0.0, 0.0, 0.0, 0.0)
	else:
		sb.bg_color = Color(SW_CELADON, 0.72)
		sb.border_color = Color(SW_BRASS, 0.46)
		sb.set_border_width_all(1)
	sb.set_corner_radius_all(999)
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb

static func make_sw_theme() -> Theme:
	var t: Theme = make_theme()
	t.set_stylebox("panel", "PanelContainer", sw_card_style())

	t.set_color("font_color", "Button", SW_INK)
	t.set_color("font_hover_color", "Button", SW_INK)
	t.set_color("font_pressed_color", "Button", SW_IVORY_PURE)
	t.set_color("font_focus_color", "Button", SW_INK)
	t.set_color("font_disabled_color", "Button", SW_INK_MUTED)
	t.set_stylebox("normal", "Button", sw_button_style("normal", false))
	t.set_stylebox("hover", "Button", sw_button_style("normal", true))
	t.set_stylebox("pressed", "Button", sw_button_style("ink", true))
	t.set_stylebox("focus", "Button", sw_button_style("normal", true))
	t.set_stylebox("disabled", "Button", sw_button_style("normal", false))

	t.set_color("font_color", "Label", SW_INK)
	t.set_color("font_color", "TabBar", SW_INK_MUTED)
	t.set_color("font_selected_color", "TabBar", SW_INK)

	# RichTextLabel
	t.set_color("default_color", "RichTextLabel", SW_INK)
	t.set_color("font_selected_color", "RichTextLabel", SW_IVORY_PURE)
	t.set_color("selection_color", "RichTextLabel", SW_CINNABAR)
	t.set_stylebox("normal", "RichTextLabel", StyleBoxEmpty.new())

	# LineEdit
	t.set_stylebox("normal", "LineEdit", sw_input_style(false))
	t.set_stylebox("focus", "LineEdit", sw_input_style(true))
	t.set_stylebox("read_only", "LineEdit", sw_card_style(Color(SW_IVORY, 0.85), Color(SW_BRASS, 0.35), 1, 12, 7, 10, 0))
	t.set_color("font_color", "LineEdit", SW_INK)
	t.set_color("font_uneditable_color", "LineEdit", SW_INK_MUTED)
	t.set_color("font_placeholder_color", "LineEdit", SW_INK_MUTED)
	t.set_color("font_selected_color", "LineEdit", SW_IVORY_PURE)
	t.set_color("selection_color", "LineEdit", SW_CINNABAR)
	t.set_color("caret_color", "LineEdit", SW_CINNABAR)

	# SpinBox
	t.set_stylebox("up_background", "SpinBox", sw_button_style("celadon", false, 8, 2))
	t.set_stylebox("up_background_hovered", "SpinBox", sw_button_style("celadon", true, 8, 2))
	t.set_stylebox("up_background_pressed", "SpinBox", sw_button_style("ink", true, 8, 2))
	t.set_stylebox("up_background_disabled", "SpinBox", sw_button_style("normal", false, 8, 2))
	t.set_stylebox("down_background", "SpinBox", sw_button_style("celadon", false, 8, 2))
	t.set_stylebox("down_background_hovered", "SpinBox", sw_button_style("celadon", true, 8, 2))
	t.set_stylebox("down_background_pressed", "SpinBox", sw_button_style("ink", true, 8, 2))
	t.set_stylebox("down_background_disabled", "SpinBox", sw_button_style("normal", false, 8, 2))
	t.set_color("up_icon_modulate", "SpinBox", SW_INK)
	t.set_color("up_hover_icon_modulate", "SpinBox", SW_INK)
	t.set_color("up_pressed_icon_modulate", "SpinBox", SW_IVORY_PURE)
	t.set_color("down_icon_modulate", "SpinBox", SW_INK)
	t.set_color("down_hover_icon_modulate", "SpinBox", SW_INK)
	t.set_color("down_pressed_icon_modulate", "SpinBox", SW_IVORY_PURE)
	t.set_constant("field_and_buttons_separation", "SpinBox", 4)

	# CheckButton
	var cb_normal: StyleBoxFlat = sw_card_style(Color(SW_IVORY, 0.90), Color(SW_BRASS, 0.38), 1, 14, 7, 12, 1)
	var cb_hover: StyleBoxFlat = sw_card_style(Color(0.78, 0.84, 0.81, 0.95), SW_BRASS, 1, 14, 7, 12, 2)
	var cb_pressed: StyleBoxFlat = sw_card_style(Color(0.73, 0.81, 0.78, 0.96), SW_BRASS, 1, 14, 7, 12, 2)
	t.set_stylebox("normal", "CheckButton", cb_normal)
	t.set_stylebox("hover", "CheckButton", cb_hover)
	t.set_stylebox("pressed", "CheckButton", cb_pressed)
	t.set_stylebox("hover_pressed", "CheckButton", cb_hover)
	t.set_stylebox("focus", "CheckButton", cb_hover)
	t.set_stylebox("disabled", "CheckButton", cb_normal)
	t.set_color("font_color", "CheckButton", SW_INK)
	t.set_color("font_hover_color", "CheckButton", SW_INK)
	t.set_color("font_pressed_color", "CheckButton", SW_INK)
	t.set_color("font_hover_pressed_color", "CheckButton", SW_INK)
	t.set_color("font_focus_color", "CheckButton", SW_INK)

	# HSlider
	t.set_stylebox("slider", "HSlider", sw_slider_style(false, false))
	t.set_stylebox("grabber_area", "HSlider", sw_slider_style(true, false))
	t.set_stylebox("grabber_area_highlight", "HSlider", sw_slider_style(true, true))

	# OptionButton + PopupMenu
	t.set_stylebox("normal", "OptionButton", sw_button_style("normal", false, 14, 7))
	t.set_stylebox("hover", "OptionButton", sw_button_style("celadon", true, 14, 7))
	t.set_stylebox("pressed", "OptionButton", sw_button_style("ink", true, 14, 7))
	t.set_stylebox("focus", "OptionButton", sw_button_style("celadon", true, 14, 7))
	t.set_stylebox("disabled", "OptionButton", sw_button_style("normal", false, 14, 7))
	t.set_color("font_color", "OptionButton", SW_INK)
	t.set_color("font_hover_color", "OptionButton", SW_INK)
	t.set_color("font_pressed_color", "OptionButton", SW_IVORY_PURE)
	t.set_color("font_focus_color", "OptionButton", SW_INK)
	t.set_constant("arrow_margin", "OptionButton", 8)

	t.set_stylebox("panel", "PopupMenu", sw_card_style(Color(SW_IVORY_PURE, 0.98), SW_BRASS, 1, 8, 8, 12, 6))
	t.set_stylebox("hover", "PopupMenu", sw_pill_style(SW_CELADON, SW_BRASS, 1, 10, 6))
	t.set_color("font_color", "PopupMenu", SW_INK)
	t.set_color("font_hover_color", "PopupMenu", SW_INK)
	t.set_color("font_disabled_color", "PopupMenu", SW_INK_MUTED)
	t.set_color("font_accelerator_color", "PopupMenu", SW_INK_MUTED)
	return t
