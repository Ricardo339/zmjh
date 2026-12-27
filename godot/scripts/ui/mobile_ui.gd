## 安卓使用独立的操作尺寸，地图坐标和战斗格子仍由原来的 1600×900 视口处理。
class_name MobileUI
extends RefCounted

static var active := OS.has_feature("android")
static var phone := false

static func configure() -> void:
	if not active:
		return
	var pixels := DisplayServer.window_get_size()
	if mini(pixels.x, pixels.y) <= 0:
		pixels = DisplayServer.screen_get_size()
	var dpi := DisplayServer.screen_get_dpi()
	var short_side := mini(pixels.x, pixels.y)
	# 部分设备的物理 DPI 与显示缩放不匹配，长宽比很大的横屏优先保证字号。
	phone = maxi(pixels.x, pixels.y) >= short_side * 1.9
	if not phone:
		phone = float(short_side) * 160.0 / dpi < 600.0 if dpi > 0 else maxi(pixels.x, pixels.y) > short_side * 1.75

static func size_for(small_screen: int, large_screen: int) -> int:
	return small_screen if phone else large_screen

## 放大轨道的触摸宽度。说明文字把手势交给父滚动区，保留可编辑输入框。
static func touch_scroll(scroll: ScrollContainer) -> void:
	scroll.scroll_deadzone = 12
	scroll.follow_focus = true
	scroll.get_v_scroll_bar().custom_minimum_size.x = size_for(28, 20)

## 只在控件创建后对选定的自适应容器设置下限，保留原有标题字号与自绘部件。
static func readable(root: Control, min_font: int, target_height: int = 0) -> void:
	for child in root.get_children():
		if not child is Control or child.is_queued_for_deletion():
			continue
		if child is ScrollContainer:
			touch_scroll(child)
		elif child is PanelContainer and child.mouse_filter == Control.MOUSE_FILTER_STOP:
			# 静态卡片可能嵌套多层。让原生 ScrollContainer 收到按下、移动与抬起。
			child.mouse_filter = Control.MOUSE_FILTER_PASS
		if child is RichTextLabel:
			if child.fit_content and not child.scroll_active:
				child.mouse_filter = Control.MOUSE_FILTER_IGNORE
				child.selection_enabled = false
			for key in [&"normal_font_size", &"bold_font_size"]:
				if child.get_theme_font_size(key) < min_font:
					child.add_theme_font_size_override(key, min_font)
		elif child is Label or child is Button or child is LineEdit:
			if child.get_theme_font_size(&"font_size") < min_font:
				child.add_theme_font_size_override(&"font_size", min_font)
		if target_height > 0 and (child is Button or child is LineEdit or child is HSlider):
			child.custom_minimum_size.y = maxf(child.custom_minimum_size.y, target_height)
		if child is OptionButton:
			child.get_popup().add_theme_font_size_override(&"font_size", min_font)
			child.get_popup().add_theme_constant_override(&"v_separation", 18)
		if child is SpinBox:
			var le := (child as SpinBox).get_line_edit()
			if le != null and le.get_theme_font_size(&"font_size") < min_font:
				le.add_theme_font_size_override(&"font_size", min_font)
			if target_height > 0:
				child.custom_minimum_size.y = maxf(child.custom_minimum_size.y, target_height)
		if child is Container or child is SpinBox:
			readable(child, min_font, target_height)

## 仅挂在全屏 UI 根上。边距由屏幕像素转换为画布坐标，背景图与棋盘仍铺满屏幕。
static func protect_edges(root: Control) -> void:
	if active:
		root.add_child(SafeEdges.new())

class SafeEdges extends Node:
	func _ready() -> void:
		get_viewport().size_changed.connect(_update)
		_update()

	func _update() -> void:
		if not OS.has_feature("android"):
			return
		var vp := get_viewport()
		var screen := vp.get_visible_rect()
		var safe := (vp.get_screen_transform().affine_inverse() * Rect2(DisplayServer.get_display_safe_area())).intersection(screen)
		if not safe.has_area():
			return
		var root := get_parent() as Control
		root.offset_left = safe.position.x
		root.offset_top = safe.position.y
		root.offset_right = safe.end.x - screen.end.x
		root.offset_bottom = safe.end.y - screen.end.y

static func back(viewport: Viewport) -> void:
	var focused := viewport.gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit:
		focused.release_focus()
		DisplayServer.virtual_keyboard_hide()
		return
	# 原有剧情菜单和战斗分别处理 Esc 与 ui_cancel，统一送进现有事件分发链。
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_ESCAPE
		key.physical_keycode = KEY_ESCAPE
		key.pressed = down
		Input.parse_input_event(key)
