## 世界地图标记层：
## 1) 大地图自动绘制建筑旁的竖排地名牌（天宁寺 / 寻梦阁 / 悦来客栈 等，参考原版大地图地标提示）；
## 2) 事件槽调试菱形标记（F2 开关，show_events 默认关闭）。
class_name EventMarkerLayer
extends Control

var map_view: MapView = null
var _main_labels: Array = []
var _labels_ready: bool = false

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

	# 1. 大地图建筑旁竖排地名牌
	if not map_view.data.is_submap:
		_draw_main_map_signs(cam_center, vp)

	# 2. 事件槽调试标记（F2 开关）
	if not map_view.show_events:
		return
	for e in map_view.events:
		var kind := MapView._event_kind(e)
		if kind == "":
			continue
		var x := int(e.get("x", 0))
		var y := int(e.get("y", 0))
		if not map_view.data.in_bounds(x, y):
			continue
		var world := map_view.cell_anchor(x, y)
		var center := world - cam_center + vp / 2.0
		var r := 9.0
		var pts := PackedVector2Array([
			center + Vector2(0, -r), center + Vector2(r, 0),
			center + Vector2(0, r), center + Vector2(-r, 0)])
		var color: Color = {"active": UITheme.SW_BRASS_LIGHT, "item": Color(0.18, 0.44, 0.62), "pass": UITheme.SW_CELADON_DEEP}[kind]
		draw_colored_polygon(pts, color)
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color(0, 0, 0, 0.7), 1.5)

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
		var screen_pt := world - cam_center + vp * 0.5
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
		var font_size := 15
		var char_h := 18.0
		var box_w := 26.0
		var box_h := float(char_count) * char_h + 18.0
		# 置于建筑左上侧，避免遮挡入口门格
		var rect := Rect2(screen_pt.x - 52.0, screen_pt.y - box_h - 10.0, box_w, box_h)

		# 若与已画地名牌重叠，微调右移避免叠字
		for pr in placed_rects:
			if (pr as Rect2).intersects(rect):
				rect.position.x = (pr as Rect2).end.x + 4.0
		placed_rects.append(rect)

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
			var cy := rect.position.y + 21.0 + float(ci) * char_h
			draw_string(font, Vector2(rect.position.x, cy), ch, HORIZONTAL_ALIGNMENT_CENTER, box_w, font_size, text_col)
