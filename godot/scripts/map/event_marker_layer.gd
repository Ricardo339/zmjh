## 世界地图标记层：
## 1) 大地图自动绘制建筑旁的竖排地名牌（天宁寺 / 寻梦阁 / 悦来客栈 等，参考原版大地图地标提示）；
## 2) 事件槽调试菱形标记（F2 开关，show_events 默认关闭）。
class_name EventMarkerLayer
extends Control

var map_view: MapView = null
var _main_labels: Array = []
var _labels_ready: bool = false
var _sign_hits: Dictionary = {}
var destination := Vector2i(-1, -1)

func sign_at(point: Vector2) -> Vector2i:
	for box: Rect2 in _sign_hits:
		if box.has_point(point):
			return _sign_hits[box]
	return Vector2i(-1, -1)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0

func _ensure_main_labels() -> void:
	if _labels_ready:
		return
	_labels_ready = true
	_main_labels.clear()
	var seen_xy: Dictionary = {}
	for s in ContentDB.get_scenes():
		var sid_s := str(s.get("block", s.get("id", "")))
		var sname := String(s.get("name", "")).strip_edges()
		if sname.is_empty():
			continue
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
		if seen_xy.has(key):
			continue
		seen_xy[key] = true
		_main_labels.append({
			"name": sname,
			"x": ex,
			"y": ey,
			"scene_id": int(sid_s) if sid_s.is_valid_int() else -1,
		})

func _draw() -> void:
	if map_view == null or map_view.data == null:
		return
	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var vp := get_viewport_rect().size
	var cam_center := cam.get_screen_center_position()

	_sign_hits.clear()
	if destination.x >= 0:
		var xf := map_view.get_global_transform_with_canvas()
		var dest := xf * map_view.ground_center(destination)
		var x := xf.x * map_view.data.cell_w * map_view.S * 0.5
		var y := xf.y * map_view.data.cell_h * map_view.S * 0.5
		var ring := PackedVector2Array([dest - x, dest - y, dest + x, dest + y, dest - x])
		draw_polyline(ring, Color(0.03, 0.12, 0.11, 0.80), 6, true)
		draw_polyline(ring, Color(1.0, 0.85, 0.42), 3, true)
	# 1. 大地图建筑旁竖排地名牌
	if not map_view.data.is_submap:
		_draw_main_map_signs(cam_center, vp)

	# 1b. 古月方源专属「异蛊灵机」探索光球（常驻可见，不受 F2 调试开关隐藏）
	if map_view.data.is_submap:
		_draw_fangyuan_gu_orbs(cam_center, vp)

	# 2. 事件槽调试标记（F2 开关）
	if not map_view.show_events:
		return
	var dbg_xf := map_view.get_global_transform_with_canvas()
	for e in map_view.events:
		var kind := MapView._event_kind(e)
		if kind == "":
			continue
		var x := int(e.get("x", 0))
		var y := int(e.get("y", 0))
		if not map_view.data.in_bounds(x, y):
			continue
		var center := dbg_xf * map_view.cell_anchor(x, y)
		var r := 9.0
		var pts := PackedVector2Array([
			center + Vector2(0, -r), center + Vector2(r, 0),
			center + Vector2(0, r), center + Vector2(-r, 0)])
		var color: Color = {"active": UITheme.SW_BRASS_LIGHT, "item": Color(0.18, 0.44, 0.62), "pass": UITheme.SW_CELADON_DEEP}[kind]
		draw_colored_polygon(pts, color)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0, 0, 0, 0.7), 1.5)

func _draw_fangyuan_gu_orbs(cam_center: Vector2, vp: Vector2) -> void:
	var font := UITheme.load_font()
	if font == null:
		font = ThemeDB.fallback_font
	var t := float(Time.get_ticks_msec()) * 0.004
	var pulse := 0.78 + 0.22 * sin(t)
	var orb_xf := map_view.get_global_transform_with_canvas()
	for e in map_view.events:
		if not (e is Dictionary) or not bool((e as Dictionary).get("fangyuan_gu", false)):
			continue
		var x := int(e.get("x", 0))
		var y := int(e.get("y", 0))
		if not map_view.data.in_bounds(x, y):
			continue
		var center := orb_xf * map_view.cell_anchor(x, y) + Vector2(0, -18.0 - 4.0 * sin(t * 1.3))
		# 外层幽翠灵晕 + 核心青金蛊芒
		draw_circle(center, 18.0 * pulse, Color(0.18, 0.76, 0.56, 0.22))
		draw_circle(center, 11.0 * pulse, Color(0.32, 0.90, 0.68, 0.45))
		draw_circle(center, 5.5, Color(0.88, 1.0, 0.92, 0.95))
		draw_arc(center, 14.0, 0.0, TAU, 24, Color(0.85, 0.72, 0.36, 0.80), 1.4, true)
		var tag := "◆ 异蛊灵机(%d转)" % int(e.get("gu_rank", 1))
		var tw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 14.0
		var box := Rect2(center.x - tw * 0.5, center.y - 38.0, tw, 22.0)
		draw_rect(box, Color(0.08, 0.17, 0.16, 0.88), true)
		draw_rect(box, Color(0.78, 0.65, 0.34, 0.88), false, 1.2)
		draw_string(font, Vector2(box.position.x + 7.0, box.position.y + 15.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.84, 0.98, 0.90))

func _draw_main_map_signs(cam_center: Vector2, vp: Vector2) -> void:
	_ensure_main_labels()
	var font := UITheme.load_font()
	if font == null:
		font = ThemeDB.fallback_font
	var ctx: EventContext = Game.event_ctx if Game != null else null
	var placed_rects: Array = []

	for it in _main_labels:
		var ex: int = int(it["x"])
		var ey: int = int(it["y"])
		var world := map_view.cell_anchor(ex, ey)
		var screen_pt := map_view.get_global_transform_with_canvas() * world
		if screen_pt.x < -80.0 or screen_pt.x > vp.x + 80.0 or screen_pt.y < -140.0 or screen_pt.y > vp.y + 120.0:
			continue
		var sid: int = int(it["scene_id"])
		var unlocked := true
		if ctx != null and sid >= 0:
			var cond := ctx.scene_enter_cond(sid)
			if cond == 2:
				continue
			unlocked = cond == 0

		var label_text: String = String(it["name"])
		var char_count := label_text.length()
		var font_size := MobileUI.size_for(23, 18) if MobileUI.active else 15
		var char_h := float(font_size + 3)
		var box_w := float(font_size + 11)
		var box_h := float(char_count) * char_h + 18.0
		# 置于建筑左上侧，避免遮挡入口门格
		var rect := Rect2(screen_pt.x - 52.0, screen_pt.y - box_h - 10.0, box_w, box_h)

		# 若与已画地名牌重叠，微调右移避免叠字
		for pr in placed_rects:
			if (pr as Rect2).intersects(rect):
				rect.position.x = (pr as Rect2).end.x + 4.0
		placed_rects.append(rect)
		_sign_hits[rect.grow(4.0)] = Vector2i(ex, ey)

		# 宋瓷月白金边竖排地名牌：柔和阴影 + 月白/淡青底 + 铜金细边 + 朱砂顶饰 + 墨色竖排字
		var shadow_r := Rect2(rect.position + Vector2(2, 2), rect.size)
		draw_rect(shadow_r, Color(0.08, 0.12, 0.13, 0.28), true)
		var bg := Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.92) if unlocked else Color(0.84, 0.82, 0.77, 0.80)
		var border := Color(UITheme.SW_BRASS, 0.82) if unlocked else Color(0.55, 0.52, 0.46, 0.55)
		draw_rect(rect, bg, true)
		draw_rect(rect, border, false, 1.4)
		# 顶部朱砂印条
		if unlocked:
			draw_rect(Rect2(rect.position.x + 3, rect.position.y + 3, rect.size.x - 6, 4.0), UITheme.SW_CINNABAR, true)

		var text_col := UITheme.SW_INK if unlocked else UITheme.SW_INK_MUTED
		for ci in char_count:
			var ch := label_text.substr(ci, 1)
			var cy := rect.position.y + font_size + 6.0 + float(ci) * char_h
			draw_string(font, Vector2(rect.position.x, cy), ch, HORIZONTAL_ALIGNMENT_CENTER, box_w, font_size, text_col)
