## 实时小地图控件：支持 480×480 主地图（局部跟随 / 全景切换 + 悬停查地标）与 64×64 子地图（建筑/出口/NPC 实时标绘）。
## 地形底图按 map_rel 静态烘焙一次并缓存，帧间只重绘轻量叠加层，零卡顿。
class_name MinimapWidget
extends PanelContainer

signal close_requested

const CANVAS_SIZE := 212
const LOCAL_SPAN := 140.0

static var _tex_cache: Dictionary = {}

var map_view: MapView
var _map_rel: String = ""
var _base_tex: Texture2D = null
var _full_view: bool = false
var _entrances: Array = []   # 主地图入口列表：[{name, x, y, unlocked, scene_id}]
var _exits: Array = []       # 子地图出口 / 跳转点：[{x, y, kind}]
var _hover_text: String = ""
var _pulse: float = 0.0
var _pulse_redraw_acc: float = 0.0
var _last_footer_text: String = ""
var _last_footer_color: Color = Color(-1.0, -1.0, -1.0, -1.0)
var _last_player_cell: Vector2i = Vector2i(-9999, -9999)
var _last_on_ship: bool = false
var _last_hover_text: String = ""

var _canvas_size: int = CANVAS_SIZE
var _title_lbl: Label
var _mode_btn: Button
var _canvas: Control
var _footer_lbl: Label

func _compute_canvas_size() -> int:
	var sz := 30
	if Game != null and Game.settings != null:
		sz = int(Game.settings.minimap_size)
	# 默认 minimap_size=30 对应 212px，与既有布局 1:1 一致；范围限制在 148..360 防顶栏挤压或越界
	return clampi(int(round(float(CANVAS_SIZE) * float(sz) / 30.0)), 148, 360)

func apply_settings_size() -> void:
	var next := _compute_canvas_size()
	if next == _canvas_size and _canvas != null and int(round(_canvas.custom_minimum_size.x)) == next:
		return
	_canvas_size = next
	custom_minimum_size = Vector2(_canvas_size + 24, _canvas_size + 68)
	if _canvas != null:
		_canvas.custom_minimum_size = Vector2(_canvas_size, _canvas_size)
		_canvas.queue_redraw()
	reset_size()

func _ready() -> void:
	theme = UITheme.make_sw_theme()
	_canvas_size = _compute_canvas_size()
	custom_minimum_size = Vector2(_canvas_size + 24, _canvas_size + 68)
	var sb := UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.92),
		Color(UITheme.SW_BRASS, 0.65), 1, 10, 8, 12, 4)
	add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	add_child(col)

	# 顶栏：标题 + 全景/局部切换 + 关闭按钮
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(top)

	_title_lbl = Label.new()
	_title_lbl.text = "小地图"
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_lbl.clip_text = true
	_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_lbl.add_theme_font_size_override("font_size", 14)
	_title_lbl.add_theme_color_override("font_color", UITheme.SW_INK)
	top.add_child(_title_lbl)

	_mode_btn = Button.new()
	_mode_btn.text = "全景"
	_mode_btn.custom_minimum_size = Vector2(46, 24)
	_mode_btn.add_theme_font_size_override("font_size", 12)
	_style_tiny_btn(_mode_btn)
	_mode_btn.pressed.connect(_toggle_mode)
	top.add_child(_mode_btn)

	var hide_btn := Button.new()
	hide_btn.text = "×"
	hide_btn.custom_minimum_size = Vector2(24, 24)
	hide_btn.add_theme_font_size_override("font_size", 13)
	_style_tiny_btn(hide_btn)
	hide_btn.pressed.connect(func(): close_requested.emit())
	top.add_child(hide_btn)

	# 地图画布（带细框）
	var frame := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color(0.90, 0.87, 0.80, 0.96)
	fsb.border_color = Color(UITheme.SW_BRASS, 0.55)
	fsb.set_border_width_all(1)
	fsb.set_corner_radius_all(6)
	fsb.content_margin_left = 2
	fsb.content_margin_right = 2
	fsb.content_margin_top = 2
	fsb.content_margin_bottom = 2
	frame.add_theme_stylebox_override("panel", fsb)
	col.add_child(frame)

	_canvas = Control.new()
	_canvas.custom_minimum_size = Vector2(_canvas_size, _canvas_size)
	_canvas.clip_contents = true
	_canvas.draw.connect(_draw_canvas)
	_canvas.gui_input.connect(_on_canvas_input)
	_canvas.mouse_exited.connect(func(): _hover_text = "")
	frame.add_child(_canvas)

	# 底部信息栏（悬停地标或当前坐标/乘船态）
	_footer_lbl = Label.new()
	_footer_lbl.text = "X 0 · Y 0"
	_footer_lbl.clip_text = true
	_footer_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_footer_lbl.add_theme_font_size_override("font_size", 12)
	_footer_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	col.add_child(_footer_lbl)
	if MobileUI.active:
		MobileUI.readable(col, MobileUI.size_for(22, 18), MobileUI.size_for(46, 38))
		hide_btn.custom_minimum_size.x = hide_btn.custom_minimum_size.y
		_footer_lbl.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)

func _style_tiny_btn(btn: Button) -> void:
	UITheme.style_sw_button(btn, "normal", 6, 2)

func bind(mv: MapView, scene_name: String) -> void:
	map_view = mv
	apply_settings_size()
	if _title_lbl != null:
		_title_lbl.text = scene_name if not scene_name.is_empty() else "小地图"
	if mv == null or mv.data == null:
		return
	var rel := mv.data.map_rel
	if rel != _map_rel or _base_tex == null:
		_map_rel = rel
		_base_tex = _get_or_bake_texture(mv.data)
		_rebuild_markers()
	if _mode_btn != null:
		_mode_btn.visible = not mv.data.is_submap
		_mode_btn.text = "局部" if _full_view else "全景"
	if _canvas != null:
		_canvas.queue_redraw()

func _toggle_mode() -> void:
	_full_view = not _full_view
	if _mode_btn != null:
		_mode_btn.text = "局部" if _full_view else "全景"
	if _canvas != null:
		_canvas.queue_redraw()

func _process(delta: float) -> void:
	if not visible or map_view == null or map_view.data == null:
		return
	_pulse += delta * 4.0
	_pulse_redraw_acc += delta
	var p := map_view.player_cell
	var on_ship := map_view.player_on_ship
	var changed := (p != _last_player_cell) or (on_ship != _last_on_ship) or (_hover_text != _last_hover_text)
	if changed:
		_last_player_cell = p
		_last_on_ship = on_ship
		_last_hover_text = _hover_text
	if _footer_lbl != null and (changed or _last_footer_text.is_empty()):
		var next_text: String
		var next_col: Color
		if not _hover_text.is_empty():
			next_text = _hover_text
			next_col = UITheme.SW_CINNABAR
		else:
			var ship_tag := " · 乘船" if on_ship else ""
			next_text = "X %d · Y %d%s" % [p.x, p.y, ship_tag]
			next_col = Color(0.18, 0.44, 0.62) if on_ship else (UITheme.SW_INK_SOFT if MobileUI.active else UITheme.SW_INK_MUTED)
		if next_text != _last_footer_text:
			_last_footer_text = next_text
			_footer_lbl.text = next_text
		if next_col != _last_footer_color:
			_last_footer_color = next_col
			_footer_lbl.add_theme_color_override("font_color", next_col)
	if _canvas != null and (changed or _pulse_redraw_acc >= 0.10):
		_pulse_redraw_acc = 0.0
		_canvas.queue_redraw()

# ---------------- 底图烘焙与缓存 ----------------

func _get_or_bake_texture(md: MapData) -> Texture2D:
	if _tex_cache.has(md.map_rel):
		return _tex_cache[md.map_rel]
	var tex: Texture2D
	if md.is_submap:
		tex = _bake_submap(md)
	else:
		tex = _bake_main_map(md)
	_tex_cache[md.map_rel] = tex
	return tex

func _bake_main_map(md: MapData) -> Texture2D:
	var dim := 240
	var step := maxi(1, md.size / dim)
	var img := Image.create_empty(dim, dim, false, Image.FORMAT_RGBA8)
	var c_deep_water := Color(0.11, 0.23, 0.39, 1.0)
	var c_water := Color(0.18, 0.37, 0.58, 1.0)
	var c_grass := Color(0.30, 0.44, 0.27, 1.0)
	var c_grass_alt := Color(0.36, 0.49, 0.31, 1.0)
	var c_sand := Color(0.68, 0.56, 0.36, 1.0)
	var c_snow := Color(0.76, 0.78, 0.82, 1.0)
	var c_rock := Color(0.29, 0.26, 0.22, 1.0)
	var c_building := Color(0.84, 0.62, 0.34, 1.0)

	for py in dim:
		var wy := py * step
		for px in dim:
			var wx := px * step
			var col := c_grass
			var has_bld := false
			var has_water := false
			var has_deep := false
			var has_blk := false
			var eid_sample := 0
			for dy in step:
				for dx in step:
					var cx := wx + dx
					var cy := wy + dy
					if md.building_id(cx, cy) > 0:
						has_bld = true
					elif md.is_main_water(cx, cy):
						has_water = true
						var we := md.earth_id(cx, cy)
						if we == 260 or we == 335:
							has_deep = true
					elif md.is_blocked(cx, cy):
						has_blk = true
					if eid_sample == 0:
						eid_sample = md.earth_id(cx, cy)
			if has_bld:
				col = c_building
			elif has_water:
				col = c_deep_water if has_deep else c_water
			elif has_blk:
				col = c_rock
			elif eid_sample >= 393 and eid_sample <= 478:
				col = c_snow
			elif eid_sample == 122 or eid_sample == 151 or (eid_sample >= 67 and eid_sample <= 76):
				col = c_sand
			elif eid_sample == 32 or eid_sample == 36:
				col = c_grass_alt
			img.set_pixel(px, py, col)
	return ImageTexture.create_from_image(img)

func _bake_submap(md: MapData) -> Texture2D:
	var n := md.size
	var scale := 3
	var img := Image.create_empty(n * scale, n * scale, false, Image.FORMAT_RGBA8)
	var c_void := Color(0.11, 0.09, 0.08, 1.0)
	var c_floor := Color(0.46, 0.41, 0.34, 1.0)
	var c_wall := Color(0.24, 0.20, 0.17, 1.0)
	var c_water := Color(0.18, 0.39, 0.62, 1.0)
	for y in n:
		for x in n:
			var eid := md.earth_id(x, y)
			var col := c_void
			if eid != 0 or md.building_id(x, y) > 0:
				if md.is_water(x, y):
					col = c_water
				elif md.is_blocked(x, y):
					col = c_wall
				else:
					col = c_floor
			var bx := x * scale
			var by := y * scale
			for dy in scale:
				for dx in scale:
					img.set_pixel(bx + dx, by + dy, col)
	return ImageTexture.create_from_image(img)

func _rebuild_markers() -> void:
	_entrances.clear()
	_exits.clear()
	if map_view == null or map_view.data == null:
		return
	if not map_view.data.is_submap:
		var seen: Dictionary = {}
		for s in ContentDB.get_scenes():
			var sid := str(s.get("block", s.get("id", "")))
			var sname := String(s.get("name", sid))
			var pts: Variant = s.get("main_map_entrance_points", [])
			if not (pts is Array) or (pts as Array).is_empty():
				continue
			var first: Variant = (pts as Array)[0]
			if not (first is Dictionary):
				continue
			var ex := int((first as Dictionary).get("x", -1))
			var ey := int((first as Dictionary).get("y", -1))
			if ex < 0 or ey < 0:
				continue
			var key := "%d,%d" % [ex, ey]
			if seen.has(key):
				continue
			seen[key] = true
			_entrances.append({"name": sname, "x": ex, "y": ey, "scene_id": int(sid) if sid.is_valid_int() else -1})
	else:
		var s := ContentDB.get_scene(Game.current_submap_id)
		for pt in s.get("exits", []):
			if pt is Dictionary:
				_exits.append({"x": int((pt as Dictionary).get("x", -1)), "y": int((pt as Dictionary).get("y", -1)), "kind": "exit"})
		var jp: Variant = s.get("jump_portal", null)
		var js := str(s.get("jump_submap", ""))
		if jp is Dictionary and js != "" and js != "null":
			_exits.append({"x": int((jp as Dictionary).get("x", -1)), "y": int((jp as Dictionary).get("y", -1)), "kind": "jump"})

# ---------------- 绘制与悬停交互 ----------------

func _view_window() -> Rect2:
	var n := float(map_view.data.size)
	if map_view.data.is_submap or _full_view:
		return Rect2(0.0, 0.0, n, n)
	var half := LOCAL_SPAN * 0.5
	var cx := clampf(float(map_view.player_cell.x), half, n - half)
	var cy := clampf(float(map_view.player_cell.y), half, n - half)
	return Rect2(cx - half, cy - half, LOCAL_SPAN, LOCAL_SPAN)

func _cell_to_canvas(cx: float, cy: float, win: Rect2) -> Vector2:
	var u := (cx - win.position.x) / maxf(win.size.x, 1.0)
	var v := (cy - win.position.y) / maxf(win.size.y, 1.0)
	return Vector2(u * _canvas_size, v * _canvas_size)

func _draw_canvas() -> void:
	if map_view == null or map_view.data == null or _base_tex == null:
		return
	var win := _view_window()
	var n := float(map_view.data.size)
	var tw := float(_base_tex.get_width())
	var th := float(_base_tex.get_height())
	var src := Rect2(
		win.position.x / n * tw,
		win.position.y / n * th,
		win.size.x / n * tw,
		win.size.y / n * th)
	_canvas.draw_texture_rect_region(_base_tex, Rect2(0, 0, _canvas_size, _canvas_size), src)

	if not map_view.data.is_submap:
		# 主地图：标绘可进/未解锁场景点
		var ctx: EventContext = Game.event_ctx if Game != null else null
		for en in _entrances:
			var ex := float(en["x"])
			var ey := float(en["y"])
			if not win.has_point(Vector2(ex, ey)):
				continue
			var pos := _cell_to_canvas(ex, ey, win)
			var unlocked := true
			if ctx != null and int(en["scene_id"]) >= 0:
				unlocked = ctx.scene_enter_cond(int(en["scene_id"])) == 0
			var r := 2.4 if _full_view else 3.6
			var c := Color(0.98, 0.84, 0.42, 0.95) if unlocked else Color(0.58, 0.56, 0.52, 0.65)
			_canvas.draw_circle(pos, r, c)
	else:
		# 子地图：出口（翠绿）+ 跳转点（青蓝）+ NPC（琥珀）
		for ex in _exits:
			var pos := _cell_to_canvas(float(ex["x"]), float(ex["y"]), win)
			var col := Color(0.36, 0.90, 0.58, 0.95) if String(ex["kind"]) == "exit" else Color(0.42, 0.80, 0.98, 0.95)
			_canvas.draw_rect(Rect2(pos - Vector2(3.5, 3.5), Vector2(7, 7)), col, true)
		for ev in map_view.events:
			if not (ev is Dictionary):
				continue
			var nx := int((ev as Dictionary).get("x", -1))
			var ny := int((ev as Dictionary).get("y", -1))
			if nx <= 0 or ny <= 0:
				continue
			var cp := int((ev as Dictionary).get("current_pic", 0))
			var e1 := int((ev as Dictionary).get("event1", 0))
			if cp <= 0 and e1 <= 0:
				continue
			var npos := _cell_to_canvas(float(nx), float(ny), win)
			_canvas.draw_circle(npos, 2.8, Color(0.98, 0.72, 0.30, 0.92))

	# 主角定位标记（脉动光环 + 方向三角）
	var ppos := _cell_to_canvas(float(map_view.player_cell.x), float(map_view.player_cell.y), win)
	var pulse_r := 6.5 + sin(_pulse) * 2.0
	var ring_col := Color(0.45, 0.82, 1.0, 0.65) if map_view.player_on_ship else Color(1.0, 0.94, 0.72, 0.55)
	_canvas.draw_arc(ppos, pulse_r, 0.0, TAU, 20, ring_col, 1.6, true)

	var dir_vecs := [Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1)]
	var fwd: Vector2 = dir_vecs[clampi(map_view.player_dir, 0, 3)]
	var side := Vector2(-fwd.y, fwd.x)
	var pts := PackedVector2Array([
		ppos + fwd * 6.5,
		ppos - fwd * 4.5 + side * 4.2,
		ppos - fwd * 4.5 - side * 4.2,
	])
	_canvas.draw_colored_polygon(pts, Color(1.0, 0.98, 0.90, 1.0))

func _on_canvas_input(event: InputEvent) -> void:
	if map_view == null or map_view.data == null:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and not map_view.data.is_submap:
			_toggle_mode()
			_canvas.accept_event()
		return
	if event is InputEventMouseMotion:
		var mp: Vector2 = (event as InputEventMouseMotion).position
		var win := _view_window()
		if not map_view.data.is_submap:
			var best_name := ""
			var best_dist := 11.0
			for en in _entrances:
				var ex := float(en["x"])
				var ey := float(en["y"])
				if not win.has_point(Vector2(ex, ey)):
					continue
				var d := _cell_to_canvas(ex, ey, win).distance_to(mp)
				if d < best_dist:
					best_dist = d
					best_name = "%s (%d, %d)" % [String(en["name"]), int(en["x"]), int(en["y"])]
			_hover_text = best_name
		else:
			var gx := int(roundf(win.position.x + mp.x / float(maxi(_canvas_size, 1)) * win.size.x))
			var gy := int(roundf(win.position.y + mp.y / float(maxi(_canvas_size, 1)) * win.size.y))
			_hover_text = "坐标 (%d, %d)" % [gx, gy]
