## 人物状态界面（周天星盘 · 宋瓷天青月白风格，Demo UI #1）：
## 宣纸月白底 + 天青柔光 + 古铜金天文星盘圈线 + 身体锚定环形装备 + 经脉轨武学与实时演武阵 + 青瓷百宝匣 + 自由属性点加点。
## 完整保留 G4/R1/R3 校验接口（TABS / DEBUG_TABS / _active_tabs / switch_tab / _bag_entries / _on_use_selected）。
class_name StatusPanel
extends Control

const DialogueTextParser := preload("res://scripts/ui/dialogue_text_parser.gd")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const TalentDetailPopupScript := preload("res://scripts/ui/talent_detail_popup.gd")
const RogueSystemScript := preload("res://scripts/data/rogue_system.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")

signal save_requested
signal load_requested
signal save_load_requested
signal system_requested

## 正式版页签：装备 / 属性 / 武功 / 包裹。
const TABS := ["equip", "attr", "kungfu", "bag"]
## 调试页签（资料视图，不是游戏功能）：只在命令行带 `--debug` 时出现，正常游玩不显示。
const DEBUG_TABS := ["story", "beats"]
const TAB_LABELS := {"equip": "周身装备", "attr": "属性加点", "kungfu": "经脉武学", "bag": "行囊百宝", "story": "脚本", "beats": "片段"}

const BAG_FILTERS := [
	{"key": "all", "label": "全部"},
	{"key": "book", "label": "秘籍"},
	{"key": "pill", "label": "丹药"},
	{"key": "equip", "label": "装备"},
	{"key": "misc", "label": "杂物"},
]

const ATTACK_RANGE_NAMES := {
	0: "点攻",
	1: "线攻",
	2: "十字",
	3: "面攻",
}

const WUGONG_TYPE_NAMES := {
	0: "内功",
	1: "拳掌",
	2: "指法",
	3: "剑法",
	4: "刀法",
	5: "奇门",
	6: "暗器",
	11: "轻功",
	12: "内功",
	13: "内功",
}

## 古旧茶宣周天星盘护眼深水墨遮罩背景层（细线星轨 + 十二方位刻度 + 柔雾光晕）
class StarwheelBackdrop:
	extends Control
	func _draw() -> void:
		var w := size.x
		var h := size.y
		draw_rect(Rect2(0, 0, w, h), Color(0.05, 0.08, 0.09, 0.62), true)
		var cx := w * 0.5
		var cy := h * 0.50
		draw_circle(Vector2(cx, cy), minf(w, h) * 0.42, Color(UITheme.SW_CELADON, 0.08))
		draw_circle(Vector2(cx, cy), minf(w, h) * 0.28, Color(UITheme.SW_IVORY, 0.06))
		var r_outer := minf(w, h) * 0.43
		var r_mid := minf(w, h) * 0.32
		draw_arc(Vector2(cx, cy), r_outer, 0.0, TAU, 96, Color(UITheme.SW_BRASS, 0.26), 1.2, true)
		draw_arc(Vector2(cx, cy), r_mid, 0.0, TAU, 72, Color(UITheme.SW_CELADON_DEEP, 0.28), 1.0, true)
		for i in range(12):
			var ang := float(i) * TAU / 12.0
			var p1 := Vector2(cx, cy) + Vector2(cos(ang), sin(ang)) * (r_outer - 8.0)
			var p2 := Vector2(cx, cy) + Vector2(cos(ang), sin(ang)) * (r_outer + 6.0)
			draw_line(p1, p2, Color(UITheme.SW_BRASS, 0.34), 1.2, true)

## 中央宋瓷天青周天经脉星盘底板（精细贝塞尔内观人形 + 动态真气循环流注 + 丹田吐纳 + 四战备穴位连线）
class EquipAstrolabeStage:
	extends Control
	var selected_slot: String = ""
	var equipped_slots: Dictionary = {}
	var inner_type: int = 2
	var _pulse_t: float = 0.0

	const NODE_ANCHORS := {
		"train": Vector2(0.185, 0.18),
		"weapon": Vector2(0.185, 0.82),
		"armor": Vector2(0.815, 0.18),
		"aux": Vector2(0.815, 0.82),
	}
	const NODE_HALF_W := 104.0
	const BRANCH_LABELS := ["卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥", "子", "丑", "寅"]

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_pulse_t += delta
		queue_redraw()

	func _eval_bezier(p0: Vector2, c1: Vector2, c2: Vector2, p1: Vector2, t: float) -> Vector2:
		var u: float = 1.0 - t
		return (u * u * u) * p0 + (3.0 * u * u * t) * c1 + (3.0 * u * t * t) * c2 + (t * t * t) * p1

	func _sample_bezier_into(out: PackedVector2Array, p0: Vector2, c1: Vector2, c2: Vector2, p1: Vector2, steps: int = 12, include_start: bool = false) -> void:
		var start_i: int = 0 if include_start else 1
		for i in range(start_i, steps + 1):
			var t: float = float(i) / float(steps)
			out.append(_eval_bezier(p0, c1, c2, p1, t))

	func _draw_bezier_curve(p0: Vector2, c1: Vector2, c2: Vector2, p1: Vector2, col: Color, width: float, steps: int = 20) -> void:
		var pts := PackedVector2Array()
		_sample_bezier_into(pts, p0, c1, c2, p1, steps, true)
		draw_polyline(pts, col, width, true)

	func _draw_qi_trail(segs: Array, t_norm: float, orb_col: Color, glow_col: Color, radius: float = 3.8) -> void:
		if segs.is_empty():
			return
		var seg_count: int = segs.size()
		var trail_n: int = 6
		for k in range(trail_n - 1, -1, -1):
			var tk: float = fposmod(t_norm - float(k) * 0.022, 1.0)
			var f_idx: float = tk * float(seg_count)
			var s_idx: int = clampi(int(floor(f_idx)), 0, seg_count - 1)
			var local_t: float = f_idx - float(s_idx)
			var seg: Array = segs[s_idx] as Array
			var pt: Vector2 = _eval_bezier(seg[0] as Vector2, seg[1] as Vector2, seg[2] as Vector2, seg[3] as Vector2, local_t)
			var ratio: float = 1.0 - float(k) / float(trail_n)
			var r_cur: float = lerpf(1.2, radius, ratio)
			var a_cur: float = lerpf(0.12, 0.88, ratio * ratio)
			if k == 0:
				draw_circle(pt, r_cur * 2.1, Color(glow_col.r, glow_col.g, glow_col.b, 0.24))
				draw_circle(pt, r_cur, Color(orb_col.r, orb_col.g, orb_col.b, 0.96))
				draw_circle(pt, r_cur * 0.45, Color(1.0, 0.98, 0.90, 0.95))
			else:
				draw_circle(pt, r_cur, Color(glow_col.r, glow_col.g, glow_col.b, a_cur))

	func _draw_acupoint(pos: Vector2, label_txt: String, slot_key: String, label_offset: Vector2, font: Font) -> void:
		var is_sel: bool = (not slot_key.is_empty()) and (slot_key == selected_slot)
		var is_eq: bool = (not slot_key.is_empty()) and bool(equipped_slots.get(slot_key, false))
		var pulse: float = 0.78 + 0.22 * sin(_pulse_t * 2.4 + pos.y * 0.02)
		if is_sel:
			draw_circle(pos, 11.5, Color(0.769, 0.271, 0.212, 0.22 * pulse))
			draw_arc(pos, 10.5, 0.0, TAU, 24, UITheme.SW_CINNABAR, 1.8, true)
			draw_arc(pos, 7.0, 0.0, TAU, 20, UITheme.SW_BRASS_LIGHT, 1.3, true)
			draw_circle(pos, 4.6, UITheme.SW_CINNABAR)
		elif is_eq:
			draw_circle(pos, 9.5, Color(0.16, 0.62, 0.49, 0.18 * pulse))
			draw_arc(pos, 8.2, 0.0, TAU, 24, Color(0.769, 0.604, 0.322, 0.85), 1.4, true)
			draw_circle(pos, 4.2, Color(0.15, 0.56, 0.45, 0.96))
			draw_circle(pos, 1.6, UITheme.SW_BRASS_LIGHT)
		else:
			draw_arc(pos, 6.8, 0.0, TAU, 20, Color(0.769, 0.604, 0.322, 0.46), 1.0, true)
			draw_circle(pos, 3.2, Color(0.561, 0.722, 0.682, 0.82))
		if font != null and not label_txt.is_empty():
			var txt_col: Color = UITheme.SW_CINNABAR if is_sel else (Color(0.10, 0.38, 0.31, 0.92) if is_eq else Color(0.24, 0.35, 0.37, 0.78))
			draw_string(font, pos + label_offset, label_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, txt_col)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w <= 20.0 or h <= 20.0:
			return
		var cx: float = w * 0.5
		var cy: float = h * 0.50
		var r1: float = minf(w * 0.36, h * 0.42)
		var r2: float = r1 * 0.74
		var r3: float = r2 * 0.76
		var center: Vector2 = Vector2(cx, cy)
		var font: Font = UITheme.load_font()

		# 1. 古旧茶宣烟青晕染盘面与古铜十二时辰微刻刻度
		draw_circle(center, r1, Color(UITheme.SW_CELADON, 0.26))
		draw_circle(center, r2, Color(UITheme.SW_IVORY_PURE, 0.56))
		draw_circle(center, r3, Color(UITheme.SW_IVORY, 0.76))
		draw_arc(center, r1, 0.0, TAU, 96, Color(0.769, 0.604, 0.322, 0.46), 1.4, true)
		draw_arc(center, r1 - 7.0, 0.0, TAU, 96, Color(0.561, 0.722, 0.682, 0.32), 1.0, true)
		draw_arc(center, r2, 0.0, TAU, 80, Color(0.561, 0.722, 0.682, 0.55), 1.3, true)
		draw_arc(center, r3, 0.0, TAU, 64, Color(0.769, 0.604, 0.322, 0.36), 1.1, true)
		for i in range(48):
			var ang: float = float(i) * TAU / 48.0
			var is_hour: bool = (i % 4 == 0)
			var is_half: bool = (i % 2 == 0)
			var tick_in: float = r1 - (9.0 if is_hour else (5.0 if is_half else 3.0))
			var tick_out: float = r1 + (4.0 if is_hour else 1.5)
			var p_in: Vector2 = center + Vector2(cos(ang), sin(ang)) * tick_in
			var p_out: Vector2 = center + Vector2(cos(ang), sin(ang)) * tick_out
			var t_alpha: float = 0.52 if is_hour else (0.28 if is_half else 0.16)
			draw_line(p_in, p_out, Color(0.769, 0.604, 0.322, t_alpha), 1.3 if is_hour else 0.9, true)
			if is_hour:
				var spoke_in: Vector2 = center + Vector2(cos(ang), sin(ang)) * (r3 + 6.0)
				draw_line(spoke_in, p_in, Color(0.561, 0.722, 0.682, 0.16), 0.9, true)
				if font != null:
					var lbl_idx: int = int(i / 4) % 12
					var lbl_pt: Vector2 = center + Vector2(cos(ang), sin(ang)) * (r1 + 14.0) + Vector2(-5.0, 4.0)
					draw_string(font, lbl_pt, BRANCH_LABELS[lbl_idx], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.45, 0.38, 0.24, 0.52))

		# 2. 精细贝塞尔盘坐内观人形（发冠、面首、垂肩袖臂结印、莲台双膝）
		var fig_h: float = clampf(h * 0.44, 176.0, 290.0)
		var sc: float = fig_h / 250.0
		var body_fill: Color = Color(0.76, 0.870, 0.845, 0.30)
		var body_line: Color = Color(0.16, 0.28, 0.30, 0.52)
		var lotus_fill: Color = Color(0.78, 0.885, 0.855, 0.24)

		# 莲台底座
		var lotus_y: float = cy + 92.0 * sc
		for p_i in range(-2, 3):
			var px: float = cx + float(p_i) * 26.0 * sc
			var pw: float = 24.0 * sc
			var ph: float = (18.0 - absf(float(p_i)) * 2.5) * sc
			var petal := PackedVector2Array()
			_sample_bezier_into(petal, Vector2(px - pw, lotus_y), Vector2(px - pw * 0.6, lotus_y + ph), Vector2(px + pw * 0.6, lotus_y + ph), Vector2(px + pw, lotus_y), 10, true)
			_sample_bezier_into(petal, Vector2(px + pw, lotus_y), Vector2(px + pw * 0.4, lotus_y - ph * 0.35), Vector2(px - pw * 0.4, lotus_y - ph * 0.35), Vector2(px - pw, lotus_y), 10, false)
			draw_colored_polygon(petal, lotus_fill)
			draw_polyline(petal, Color(0.561, 0.722, 0.682, 0.42), 1.1, true)

		# 发冠与发簪
		var crown_c: Vector2 = Vector2(cx, cy - 114.0 * sc)
		draw_circle(crown_c, 7.5 * sc, body_fill)
		draw_arc(crown_c, 7.5 * sc, 0.0, TAU, 20, body_line, 1.3, true)
		draw_line(Vector2(cx - 12.5 * sc, crown_c.y - 1.5 * sc), Vector2(cx + 12.5 * sc, crown_c.y - 1.5 * sc), Color(0.769, 0.604, 0.322, 0.72), 1.4, true)

		# 头部椭弧
		var head_top: Vector2 = Vector2(cx, cy - 109.0 * sc)
		var head_bot: Vector2 = Vector2(cx, cy - 70.0 * sc)
		var head_poly := PackedVector2Array()
		_sample_bezier_into(head_poly, head_top, Vector2(cx - 21.0 * sc, cy - 109.0 * sc), Vector2(cx - 20.0 * sc, cy - 72.0 * sc), head_bot, 14, true)
		_sample_bezier_into(head_poly, head_bot, Vector2(cx + 20.0 * sc, cy - 72.0 * sc), Vector2(cx + 21.0 * sc, cy - 109.0 * sc), head_top, 14, false)
		draw_colored_polygon(head_poly, body_fill)
		draw_polyline(head_poly, body_line, 1.5, true)

		# 身躯、垂袖臂膀、抱元结印、盘坐双膝（平滑贝塞尔左右对称合并轮廓）
		var left_segs: Array = [
			# 颈部 -> 左肩
			[Vector2(cx - 8.5 * sc, cy - 71.0 * sc), Vector2(cx - 11.0 * sc, cy - 60.0 * sc), Vector2(cx - 28.0 * sc, cy - 56.0 * sc), Vector2(cx - 42.0 * sc, cy - 46.0 * sc)],
			# 左肩 -> 外袖垂肘
			[Vector2(cx - 42.0 * sc, cy - 46.0 * sc), Vector2(cx - 56.0 * sc, cy - 32.0 * sc), Vector2(cx - 60.0 * sc, cy - 4.0 * sc), Vector2(cx - 52.0 * sc, cy + 16.0 * sc)],
			# 垂袖肘 -> 腕部与抱元手印
			[Vector2(cx - 52.0 * sc, cy + 16.0 * sc), Vector2(cx - 44.0 * sc, cy + 28.0 * sc), Vector2(cx - 32.0 * sc, cy + 32.0 * sc), Vector2(cx - 26.0 * sc, cy + 30.0 * sc)],
			# 腋侧衣褶收腰 -> 盘坐左膝外弧
			[Vector2(cx - 26.0 * sc, cy + 30.0 * sc), Vector2(cx - 36.0 * sc, cy + 44.0 * sc), Vector2(cx - 78.0 * sc, cy + 58.0 * sc), Vector2(cx - 74.0 * sc, cy + 78.0 * sc)],
			# 左膝外弧 -> 盘腿前足中心
			[Vector2(cx - 74.0 * sc, cy + 78.0 * sc), Vector2(cx - 70.0 * sc, cy + 96.0 * sc), Vector2(cx - 28.0 * sc, cy + 96.0 * sc), Vector2(cx, cy + 94.0 * sc)],
		]
		var left_pts := PackedVector2Array()
		for si in range(left_segs.size()):
			var seg: Array = left_segs[si] as Array
			_sample_bezier_into(left_pts, seg[0] as Vector2, seg[1] as Vector2, seg[2] as Vector2, seg[3] as Vector2, 12, si == 0)
		var right_pts := PackedVector2Array()
		for i in range(left_pts.size()):
			var pt: Vector2 = left_pts[i]
			right_pts.append(Vector2(2.0 * cx - pt.x, pt.y))
		var full_body := PackedVector2Array()
		for i in range(left_pts.size()):
			full_body.append(left_pts[i])
		for i in range(right_pts.size() - 1, -1, -1):
			full_body.append(right_pts[i])
		draw_colored_polygon(full_body, body_fill)
		draw_polyline(left_pts, body_line, 1.5, true)
		draw_polyline(right_pts, body_line, 1.5, true)
		# 胸襟交领与丹田结印内袖弧线（让身姿层次更立体）
		_draw_bezier_curve(Vector2(cx - 14.0 * sc, cy - 62.0 * sc), Vector2(cx - 8.0 * sc, cy - 42.0 * sc), Vector2(cx - 2.0 * sc, cy - 32.0 * sc), Vector2(cx + 8.0 * sc, cy - 22.0 * sc), Color(0.16, 0.28, 0.30, 0.30), 1.1, 14)
		_draw_bezier_curve(Vector2(cx + 14.0 * sc, cy - 62.0 * sc), Vector2(cx + 8.0 * sc, cy - 44.0 * sc), Vector2(cx + 2.0 * sc, cy - 36.0 * sc), Vector2(cx - 6.0 * sc, cy - 28.0 * sc), Color(0.16, 0.28, 0.30, 0.24), 1.0, 14)
		_draw_bezier_curve(Vector2(cx - 28.0 * sc, cy + 28.0 * sc), Vector2(cx - 12.0 * sc, cy + 38.0 * sc), Vector2(cx + 12.0 * sc, cy + 38.0 * sc), Vector2(cx + 28.0 * sc, cy + 28.0 * sc), Color(0.16, 0.28, 0.30, 0.36), 1.2, 16)

		# 3. 内力属性色系 + 丹田气海吐纳 + 任督二脉与手足经脉动态流注
		var qi_pulse: float = 0.70 + 0.30 * sin(_pulse_t * 2.1)
		var qi_col: Color
		var qi_glow: Color
		if inner_type == 0:
			qi_col = Color(0.14, 0.58, 0.78)
			qi_glow = Color(0.28, 0.78, 0.92)
		elif inner_type == 1:
			qi_col = Color(0.84, 0.36, 0.18)
			qi_glow = Color(0.96, 0.62, 0.28)
		else:
			qi_col = Color(0.14, 0.58, 0.44)
			qi_glow = Color(0.84, 0.68, 0.30)

		var pt_baihui: Vector2 = Vector2(cx, cy - 110.0 * sc)
		var pt_niwan: Vector2 = Vector2(cx, cy - 90.0 * sc)
		var pt_shanzhong: Vector2 = Vector2(cx, cy - 36.0 * sc)
		var pt_dantian: Vector2 = Vector2(cx, cy + 16.0 * sc)
		var pt_huiyin: Vector2 = Vector2(cx, cy + 56.0 * sc)
		var pt_palm_l: Vector2 = Vector2(cx - 46.0 * sc, cy + 18.0 * sc)
		var pt_palm_r: Vector2 = Vector2(cx + 46.0 * sc, cy + 18.0 * sc)
		var pt_yongquan_l: Vector2 = Vector2(cx - 56.0 * sc, cy + 78.0 * sc)
		var pt_yongquan_r: Vector2 = Vector2(cx + 56.0 * sc, cy + 78.0 * sc)

		# 丹田气海微光吐纳
		draw_circle(pt_dantian, (26.0 + 6.0 * qi_pulse) * sc, Color(qi_glow.r, qi_glow.g, qi_glow.b, 0.14 * qi_pulse))
		draw_circle(pt_dantian, (16.0 + 3.5 * qi_pulse) * sc, Color(qi_col.r, qi_col.g, qi_col.b, 0.24 * qi_pulse))
		draw_arc(pt_dantian, (18.0 + 4.0 * qi_pulse) * sc, 0.0, TAU, 28, Color(qi_glow.r, qi_glow.g, qi_glow.b, 0.42 * qi_pulse), 1.1, true)

		# 中轴督脉（古铜金）
		draw_line(pt_huiyin, pt_baihui, Color(0.769, 0.604, 0.322, 0.68 * qi_pulse), 1.8, true)
		# 任督双弧周天经脉
		var col_ren: Color = Color(qi_col.r, qi_col.g, qi_col.b, 0.72 * qi_pulse)
		var col_du: Color = Color(0.769, 0.604, 0.322, 0.72 * qi_pulse)
		var ren_l: Array = [pt_baihui, Vector2(cx - 26.0 * sc, cy - 68.0 * sc), Vector2(cx - 24.0 * sc, cy - 6.0 * sc), pt_huiyin]
		var ren_r: Array = [pt_baihui, Vector2(cx + 26.0 * sc, cy - 68.0 * sc), Vector2(cx + 24.0 * sc, cy - 6.0 * sc), pt_huiyin]
		_draw_bezier_curve(ren_l[0] as Vector2, ren_l[1] as Vector2, ren_l[2] as Vector2, ren_l[3] as Vector2, col_ren, 1.6)
		_draw_bezier_curve(ren_r[0] as Vector2, ren_r[1] as Vector2, ren_r[2] as Vector2, ren_r[3] as Vector2, col_du, 1.6)

		# 内周天双波纹
		_draw_bezier_curve(pt_niwan, Vector2(cx + 15.0 * sc, cy - 64.0 * sc), Vector2(cx - 15.0 * sc, cy - 16.0 * sc), pt_dantian, Color(qi_glow.r, qi_glow.g, qi_glow.b, 0.46), 1.2)
		_draw_bezier_curve(pt_niwan, Vector2(cx - 15.0 * sc, cy - 64.0 * sc), Vector2(cx + 15.0 * sc, cy - 16.0 * sc), pt_dantian, Color(0.769, 0.604, 0.322, 0.42), 1.2)

		# 手足经脉曲线
		var hand_l: Array = [pt_shanzhong, Vector2(cx - 38.0 * sc, cy - 42.0 * sc), Vector2(cx - 52.0 * sc, cy - 10.0 * sc), pt_palm_l]
		var hand_r: Array = [pt_shanzhong, Vector2(cx + 38.0 * sc, cy - 42.0 * sc), Vector2(cx + 52.0 * sc, cy - 10.0 * sc), pt_palm_r]
		var leg_l: Array = [pt_dantian, Vector2(cx - 28.0 * sc, cy + 48.0 * sc), Vector2(cx - 58.0 * sc, cy + 64.0 * sc), pt_yongquan_l]
		var leg_r: Array = [pt_dantian, Vector2(cx + 28.0 * sc, cy + 48.0 * sc), Vector2(cx + 58.0 * sc, cy + 64.0 * sc), pt_yongquan_r]
		_draw_bezier_curve(hand_l[0] as Vector2, hand_l[1] as Vector2, hand_l[2] as Vector2, hand_l[3] as Vector2, col_ren, 1.5)
		_draw_bezier_curve(hand_r[0] as Vector2, hand_r[1] as Vector2, hand_r[2] as Vector2, hand_r[3] as Vector2, col_ren, 1.5)
		_draw_bezier_curve(leg_l[0] as Vector2, leg_l[1] as Vector2, leg_l[2] as Vector2, leg_l[3] as Vector2, Color(qi_col.r, qi_col.g, qi_col.b, 0.64), 1.4)
		_draw_bezier_curve(leg_r[0] as Vector2, leg_r[1] as Vector2, leg_r[2] as Vector2, leg_r[3] as Vector2, Color(qi_col.r, qi_col.g, qi_col.b, 0.64), 1.4)

		# 经脉真气循环流注光点（拖尾气珠）
		var du_up_seg: Array = [pt_huiyin, Vector2(cx, cy + 16.0 * sc), Vector2(cx, cy - 52.0 * sc), pt_baihui]
		var orbit_l: Array = [du_up_seg, ren_l]
		var orbit_r: Array = [du_up_seg, ren_r]
		_draw_qi_trail(orbit_l, fmod(_pulse_t * 0.34, 1.0), qi_col, qi_glow, 4.0)
		_draw_qi_trail(orbit_r, fmod(_pulse_t * 0.34 + 0.5, 1.0), qi_glow, qi_col, 4.0)
		_draw_qi_trail([hand_l], fmod(_pulse_t * 0.45 + 0.15, 1.0), qi_col, qi_glow, 3.2)
		_draw_qi_trail([hand_r], fmod(_pulse_t * 0.45 + 0.15, 1.0), qi_col, qi_glow, 3.2)
		_draw_qi_trail([leg_l], fmod(_pulse_t * 0.42 + 0.65, 1.0), qi_glow, qi_col, 3.0)
		_draw_qi_trail([leg_r], fmod(_pulse_t * 0.42 + 0.65, 1.0), qi_glow, qi_col, 3.0)

		# 4. 四条穴位 → 战备节点连线（与中栏四槽位锚点严格对齐）
		var tethers: Array = [
			["train", pt_niwan, Vector2(w * (NODE_ANCHORS["train"] as Vector2).x + NODE_HALF_W, h * (NODE_ANCHORS["train"] as Vector2).y)],
			["weapon", pt_palm_l, Vector2(w * (NODE_ANCHORS["weapon"] as Vector2).x + NODE_HALF_W, h * (NODE_ANCHORS["weapon"] as Vector2).y)],
			["armor", pt_shanzhong, Vector2(w * (NODE_ANCHORS["armor"] as Vector2).x - NODE_HALF_W, h * (NODE_ANCHORS["armor"] as Vector2).y)],
			["aux", pt_dantian, Vector2(w * (NODE_ANCHORS["aux"] as Vector2).x - NODE_HALF_W, h * (NODE_ANCHORS["aux"] as Vector2).y)],
		]
		for t_v in tethers:
			var t: Array = t_v as Array
			var key: String = String(t[0])
			var p_start: Vector2 = t[1] as Vector2
			var p_end: Vector2 = t[2] as Vector2
			var mid_x: float = lerpf(p_start.x, p_end.x, 0.50)
			var p_mid: Vector2 = Vector2(mid_x, p_start.y)
			var pts := PackedVector2Array([p_start, p_mid, p_end])
			var active: bool = (key == selected_slot)
			var equipped: bool = bool(equipped_slots.get(key, false))
			var line_col: Color = UITheme.SW_CINNABAR if active else (Color(0.18, 0.58, 0.46, 0.78) if equipped else Color(0.769, 0.604, 0.322, 0.56))
			draw_polyline(pts, line_col, 2.4 if active else 1.4, true)
			draw_circle(p_end, 4.2 if active else 3.0, line_col)
			if active:
				var st_t: float = fmod(_pulse_t * 0.85, 1.0)
				var spark: Vector2 = p_start.lerp(p_mid, st_t * 2.0) if st_t < 0.5 else p_mid.lerp(p_end, (st_t - 0.5) * 2.0)
				draw_circle(spark, 3.6, UITheme.SW_CINNABAR)
				draw_circle(spark, 1.8, UITheme.SW_BRASS_LIGHT)

		# 5. 关键穴位玉辉节点与铭文标注
		_draw_acupoint(pt_baihui, "百会", "", Vector2(10.0, -2.0), font)
		_draw_acupoint(pt_niwan, "泥丸", "train", Vector2(12.0, 4.0), font)
		_draw_acupoint(pt_shanzhong, "膻中", "armor", Vector2(12.0, 4.0), font)
		_draw_acupoint(pt_dantian, "丹田", "aux", Vector2(12.0, 4.0), font)
		_draw_acupoint(pt_palm_l, "神门", "weapon", Vector2(-36.0, 4.0), font)
		_draw_acupoint(pt_palm_r, "掌心", "", Vector2(10.0, 4.0), font)
		_draw_acupoint(pt_yongquan_l, "涌泉", "", Vector2(-36.0, 6.0), font)
		_draw_acupoint(pt_yongquan_r, "涌泉", "", Vector2(10.0, 6.0), font)

## 圆形 / 圆台实时循环播放的侠客战斗出招精灵演示（支持 eft 武功特效叠加演示与点击切招式）
class HeroFightPreview:
	extends Control
	static var _cache: Dictionary = {}
	static var _fx_cache: Dictionary = {}
	var _fight_key: String = ""
	var _tex: Texture2D = null
	var _frames: Array = []
	var _style_len: int = 10
	var _style_start := 0
	var _timing := BattleRules.fight_timing(10, 5, 0.36)
	var _casting := false
	var _stance_idx: int = 0
	var _anim_t: float = 0.0
	var _cur_frame: int = 0
	var _fx_id: String = ""
	var _fx_tex: Texture2D = null
	var _fx_frames: Array = []
	var _fx_playing: bool = false
	var _fx_loop: bool = false
	var _fx_t: float = 0.0
	var _fx_cur_frame: int = 0
	var circle_arena: bool = true

	func _ready() -> void:
		custom_minimum_size = Vector2(180, 180)
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = "点击演示当前武功，再次点击切换朝向"

	func set_hero_fight(head_id: String, stance: int = -1) -> void:
		var fk: String = "fight%03d" % int(head_id) if head_id.is_valid_int() else "fight000"
		var entry: Dictionary = _load_atlas(fk)
		var tex_v: Variant = entry.get("tex", null)
		if tex_v == null:
			fk = "fight000"
			entry = _load_atlas(fk)
			tex_v = entry.get("tex", null)
		_fight_key = fk
		_tex = tex_v as Texture2D if tex_v is Texture2D else null
		var frames_v: Variant = entry.get("frames", [])
		_frames = frames_v as Array if frames_v is Array else []
		if stance >= 0:
			_stance_idx = stance
			_anim_t = 0.0
		queue_redraw()

	func set_skill_style(props: Dictionary, role: Dictionary, skill: Dictionary) -> void:
		var frames := []
		var delays := []
		for i in range(1, 6):
			var key := "出招动画帧数%d" % i
			var delay_key := "出招动画延迟%d" % i
			frames.append(int(props.get(key, role.get(key, 0))))
			delays.append(int(props.get(delay_key, role.get(delay_key, 0))))
		var style := BattleRules.fight_anim_pick(frames, delays, BattleRules.skill_jy_int(skill, "武功类型", 0))
		if style.frames > 0 and style.start + 4 * style.frames <= _frames.size():
			_style_start = style.start
			_style_len = style.frames
			_timing = BattleRules.fight_timing(_style_len, style.delay, 0.36, _fight_key, _style_start)

	func set_effect(effect_id: String, autoplay: bool = false, loop: bool = false) -> void:
		_fx_id = effect_id.strip_edges()
		var entry: Dictionary = _load_eft_atlas(_fx_id)
		var tex_v: Variant = entry.get("tex", null)
		_fx_tex = tex_v as Texture2D if tex_v is Texture2D else null
		var frames_v: Variant = entry.get("frames", [])
		_fx_frames = frames_v as Array if frames_v is Array else []
		_fx_loop = loop
		_fx_t = 0.0
		_fx_cur_frame = 0
		_fx_playing = false
		if autoplay:
			play_demo(false)
		queue_redraw()

	func play_demo(cycle_stance: bool = true) -> void:
		if cycle_stance:
			_stance_idx = (_stance_idx + 1) % 4
		_anim_t = 0.0
		_cur_frame = 0
		_casting = true
		_fx_playing = false
		_fx_t = 0.0
		_fx_cur_frame = 0
		queue_redraw()

	func next_stance() -> void:
		play_demo(true)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				play_demo(true)
				accept_event()

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		var dirty: bool = false
		if _casting:
			var previous := _anim_t
			_anim_t += delta
			if previous < _timing.before and _anim_t >= _timing.before:
				_fx_playing = _fx_tex != null and not _fx_frames.is_empty()
				_fx_t = (previous - float(_timing.before)) * 15.0
			_casting = _anim_t < _timing.duration
			var nf := BattleRules.fight_frame_at(_timing, _anim_t) if _casting else 0
			if nf != _cur_frame:
				_cur_frame = nf
				dirty = true
		if _fx_playing:
			if _fx_tex != null and not _fx_frames.is_empty():
				_fx_t += delta * 15.0
				var fidx: int = int(floor(_fx_t))
				if fidx >= _fx_frames.size():
					if _fx_loop:
						_fx_t = 0.0
						fidx = 0
					else:
						_fx_playing = false
						fidx = _fx_frames.size() - 1
						dirty = true
				if fidx != _fx_cur_frame:
					_fx_cur_frame = fidx
					dirty = true
			else:
				_fx_playing = false
				dirty = true
		if dirty:
			queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if circle_arena:
			var rad: float = minf(w, h) * 0.48
			var center: Vector2 = Vector2(w * 0.5, h * 0.5)
			draw_circle(center, rad, Color(UITheme.SW_IVORY, 0.92))
			draw_arc(center, rad, 0.0, TAU, 64, UITheme.SW_BRASS, 1.5, true)
			draw_arc(center, rad - 8.0, 0.0, TAU, 56, Color(0.561, 0.722, 0.682, 0.55), 1.0, true)
		if _tex != null and not _frames.is_empty():
			var n: int = _frames.size()
			var base_idx: int = _style_start + _stance_idx * _style_len
			if base_idx + _style_len > n:
				base_idx = 10 if n >= 20 else 0
			var idx: int = clampi(base_idx + (_cur_frame % mini(_style_len, n)), 0, n - 1)
			var fr_v: Variant = _frames[idx]
			if fr_v is Dictionary:
				var fr: Dictionary = fr_v as Dictionary
				var fw: float = float(fr.get("w", 0))
				var fh: float = float(fr.get("h", 0))
				if fw > 0.0 and fh > 0.0:
					var src: Rect2 = Rect2(float(fr.get("x", 0)), float(fr.get("y", 0)), fw, fh)
					var sc: float = minf((w - 28.0) / fw, (h - 32.0) / fh)
					var dw: float = fw * sc
					var dh: float = fh * sc
					var dest: Rect2 = Rect2((w - dw) * 0.5, (h - dh) * 0.5 + 4.0, dw, dh)
					var shadow_y: float = dest.end.y - 10.0
					var shadow_rx: float = clampf(dw * 0.30, 32.0, w * 0.34)
					draw_set_transform(Vector2(w * 0.5, shadow_y), 0.0, Vector2(1.0, 0.32))
					draw_circle(Vector2.ZERO, shadow_rx, Color(0.561, 0.722, 0.682, 0.32))
					draw_circle(Vector2.ZERO, shadow_rx * 0.68, Color(0.561, 0.722, 0.682, 0.24))
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
					draw_texture_rect_region(_tex, dest, src)
		if _fx_playing and _fx_tex != null and not _fx_frames.is_empty():
			var fx_idx: int = clampi(_fx_cur_frame, 0, _fx_frames.size() - 1)
			var fx_v: Variant = _fx_frames[fx_idx]
			if fx_v is Dictionary:
				var fx_fr: Dictionary = fx_v as Dictionary
				var efw: float = float(fx_fr.get("w", 0))
				var efh: float = float(fx_fr.get("h", 0))
				if efw > 0.0 and efh > 0.0:
					var fx_src: Rect2 = Rect2(float(fx_fr.get("x", 0)), float(fx_fr.get("y", 0)), efw, efh)
					var fx_sc: float = clampf(minf((w * 0.74) / efw, (h * 0.74) / efh), 0.6, 3.0)
					var edw: float = efw * fx_sc
					var edh: float = efh * fx_sc
					var fx_dest: Rect2 = Rect2((w - edw) * 0.5, (h - edh) * 0.5, edw, edh)
					draw_texture_rect_region(_fx_tex, fx_dest, fx_src, Color(1.0, 1.0, 1.0, 0.94), false)

	static func _load_atlas(fk: String) -> Dictionary:
		if _cache.has(fk):
			return _cache[fk] as Dictionary
		var out: Dictionary = {"tex": null, "frames": []}
		var jpath: String = AssetLoader.resolve("fight/%s.json" % fk)
		if FileAccess.file_exists(jpath):
			var f: FileAccess = FileAccess.open(jpath, FileAccess.READ)
			if f != null:
				var parsed: Variant = JSON.parse_string(f.get_as_text())
				f.close()
				if parsed is Dictionary:
					var frames_v: Variant = (parsed as Dictionary).get("frames", [])
					out["frames"] = frames_v as Array if frames_v is Array else []
					var tpath: String = AssetLoader.resolve("fight/%s.png" % fk)
					if ResourceLoader.exists(tpath):
						out["tex"] = load(tpath)
		_cache[fk] = out
		return out

	static func _load_eft_atlas(eid: String) -> Dictionary:
		if eid.is_empty():
			return {"tex": null, "frames": []}
		if _fx_cache.has(eid):
			return _fx_cache[eid] as Dictionary
		var out: Dictionary = {"tex": null, "frames": []}
		var candidates: PackedStringArray = PackedStringArray()
		if eid.is_valid_int() and int(eid) >= 0:
			candidates.append("eft/etf%03d" % int(eid))
		if eid.begins_with("etf"):
			candidates.append("eft/" + eid)
		candidates.append("eft/" + eid)
		for stem in candidates:
			var jpath: String = AssetLoader.resolve(stem + ".json")
			if FileAccess.file_exists(jpath):
				var f: FileAccess = FileAccess.open(jpath, FileAccess.READ)
				if f != null:
					var parsed: Variant = JSON.parse_string(f.get_as_text())
					f.close()
					if parsed is Dictionary:
						var frames_v: Variant = (parsed as Dictionary).get("frames", [])
						out["frames"] = frames_v as Array if frames_v is Array else []
						var tpath: String = AssetLoader.resolve(stem + ".png")
						if ResourceLoader.exists(tpath):
							out["tex"] = load(tpath)
						break
		_fx_cache[eid] = out
		return out

## 武功选点与杀伤预览共用实战范围，方向技默认向右。
class SkillRangeMiniGrid:
	extends Control
	var skill_dict: Dictionary = {}
	var display_lv: int = 1
	var profile: Dictionary = {}

	func _draw() -> void:
		var prof := profile if not profile.is_empty() else BattleRules.calc_skill_range_profile(skill_dict, display_lv)
		var r_need := maxi(3, maxi(prof.cast_range, prof.aoe_range))
		var grid_n := 2 * r_need + 1
		var center_pt := Vector2i(r_need, r_need)
		var aim := center_pt + Vector2i.RIGHT if prof.directional else center_pt
		var aoe_set := {}
		for c in BattleRules.range_cells(center_pt, aim, prof, grid_n):
			aoe_set[c] = true
		var gap := 1.0 if grid_n >= 15 else 2.0
		var side := minf(size.x, size.y)
		var cell := maxf(1.0, floorf((side - 12.0 - gap * (grid_n - 1)) / grid_n))
		var total_px: float = float(grid_n) * cell + float(grid_n - 1) * gap
		var ox: float = (size.x - total_px) * 0.5
		var oy: float = (size.y - total_px) * 0.5

		for gy in range(grid_n):
			for gx in range(grid_n):
				var cell_pos: Vector2i = Vector2i(gx, gy)
				var dx: int = gx - r_need
				var dy: int = gy - r_need
				var r: Rect2 = Rect2(ox + float(gx) * (cell + gap), oy + float(gy) * (cell + gap), cell, cell)
				var is_origin: bool = (dx == 0 and dy == 0)
				var is_aoe: bool = aoe_set.has(cell_pos)
				var is_castable := BattleRules.can_aim_at(prof, Vector2i(dx, dy))
				var col: Color = Color(0.89, 0.87, 0.82, 0.85)
				var border_col: Color = Color(0.769, 0.604, 0.322, 0.38)
				var border_w: float = 1.0
				if is_origin:
					col = UITheme.SW_INK
					border_col = UITheme.SW_BRASS
					border_w = 1.5
				elif is_aoe:
					col = Color(0.769, 0.271, 0.212, 0.86)
					border_col = UITheme.SW_BRASS
					border_w = 1.4
				elif is_castable:
					col = Color(0.32, 0.68, 0.72, 0.42)
					border_col = Color(0.32, 0.68, 0.72, 0.68)
				draw_rect(r, col, true)
				draw_rect(r, border_col, false, border_w)
				if is_origin and is_aoe:
					draw_circle(r.get_center(), maxf(2.5, cell * 0.20), UITheme.SW_CINNABAR)

var state: GameState
var current_tab := "equip"
var _selected_bag_id: int = -1
var _bag_filter: String = "all"
var _bag_notice: String = ""
var _selected_equip_id: int = -1
var _selected_equip_slot: String = "weapon"   # "train" | "weapon" | "offhand" | "armor" | "aux"
var _equip_notice: String = ""
var _selected_skill_id: String = ""
var _selected_pid: int = 0
var _preview_skill_level: int = 0
var _auto_play_skill_fx: bool = false
var _attr_detail_mode: String = "talent"   # "talent" | "title"
var _attr_detail_pinned_top: bool = false
var _range_compare_mode: bool = true
var _pending_alloc: Dictionary = {"生命最大值": 0, "内力最大值": 0, "攻击力": 0, "防御力": 0, "轻功": 0}
var _party_bar_wrap: PanelContainer = null
var _party_bar_row: HBoxContainer = null
var _rogue_bar_wrap: PanelContainer = null
var _rogue_bar_row: HBoxContainer = null
var _talent_popup: Control = null

## 当前实际显示的页签：正式版 4 项；命令行带 --debug 时追加调试页签。
func _active_tabs() -> Array:
	var out: Array = TABS.duplicate()
	if _debug_tabs_enabled():
		out.append_array(DEBUG_TABS)
	return out

func _debug_tabs_enabled() -> bool:
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	return "--debug" in args

var _tab_buttons: Dictionary = {}
var _who_name: Label
var _who_title: Label
var _mobile_summaries := PackedStringArray()
var _who_fp_badge: Label
var _who_train_badge: Label
var _mp_seal_char: Label
var _main_area: Control

## 剧情片段页（story_beats.json）
var _beat_list: VBoxContainer
var _beat_detail: VBoxContainer
var _filter_conf: OptionButton
var _filter_cat: OptionButton
var _selected_beat: Dictionary = {}
var _disclaimer: Label
var _layout_built := false

func _ready() -> void:
	theme = UITheme.make_sw_theme()
	_build_layout()
	_layout_built = true
	_refresh()

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _layout_built:
		if is_visible_in_tree():
			_refresh()
		else:
			_reset_pending_alloc()

func setup(p_state: GameState) -> void:
	self.state = p_state
	if is_inside_tree():
		_refresh()

func refresh() -> void:
	_refresh()

func switch_tab(tab: String) -> void:
	if tab in _active_tabs():
		current_tab = tab
		_refresh()

func _gui_input(event: InputEvent) -> void:
	if _handle_right_click_inspect(event):
		accept_event()

func _input(event: InputEvent) -> void:
	if not visible or not is_visible_in_tree():
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			if get_global_rect().has_point(mb.global_position) and _handle_right_click_inspect(event):
				get_viewport().set_input_as_handled()

func _handle_right_click_inspect(event: InputEvent) -> bool:
	if not visible or not (current_tab == "equip" or current_tab == "attr"):
		return false
	if _talent_popup != null and _talent_popup.visible:
		return false
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			if current_tab == "attr":
				_attr_detail_mode = "talent"
				_attr_detail_pinned_top = true
				_refresh()
				return true
			_open_talent_popup()
			return true
	return false

# ---------------- 周天星盘样式辅助 ----------------

func _card_style(bg: Color = UITheme.SW_IVORY_PURE, border: Color = Color(0.769, 0.604, 0.322, 0.48),
		border_w: int = 1, pad_x: int = 18, pad_y: int = 14) -> StyleBoxFlat:
	return UITheme.sw_card_style(bg, border, border_w, pad_x, pad_y, 20, 4)

func _subcard_style(bg: Color = Color(UITheme.SW_IVORY, 0.90), border: Color = Color(UITheme.SW_BRASS, 0.35),
		pad_x: int = 12, pad_y: int = 10) -> StyleBoxFlat:
	return UITheme.sw_card_style(bg, border, 1, pad_x, pad_y, 14, 2)

func _slot_btn_style(selected: bool, hovered: bool) -> StyleBoxFlat:
	return UITheme.sw_disc_style(selected, hovered, true)

func _style_button(btn: Button, active: bool = false, danger: bool = false) -> void:
	var kind := "cinnabar" if danger else ("ink" if active else "normal")
	UITheme.style_sw_button(btn, kind, 14, 7)

func _bar_bg_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.80, 0.77, 0.70, 0.95)
	sb.border_color = Color(0.769, 0.604, 0.322, 0.35)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(999)
	return sb

func _bar_fill_style(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(999)
	return sb

# ---------------- 布局 ----------------

func _build_layout() -> void:
	var backdrop := StarwheelBackdrop.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var outer := VBoxContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_theme_constant_override("separation", 14)
	margin.add_child(outer)

	# 顶部轻盈月白悬浮导航栏
	var topbar := PanelContainer.new()
	topbar.custom_minimum_size = Vector2(0, 68)
	topbar.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY_PURE, 0.94), Color(UITheme.SW_BRASS, 0.52), 1, 20, 8))
	outer.add_child(topbar)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 14)
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	topbar.add_child(top_row)

	# 朱砂内力性质圆印
	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(40, 40)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_IVORY, UITheme.SW_BRASS, 1, 4, 4))
	top_row.add_child(seal)
	_mp_seal_char = Label.new()
	_mp_seal_char.text = "和"
	_mp_seal_char.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mp_seal_char.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_mp_seal_char.add_theme_font_size_override("font_size", 18)
	_mp_seal_char.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	seal.add_child(_mp_seal_char)

	var who := HBoxContainer.new()
	who.add_theme_constant_override("separation", 12)
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	top_row.add_child(who)

	_who_name = Label.new()
	_who_name.name = "WhoName"
	_who_name.add_theme_font_size_override("font_size", 26)
	_who_name.add_theme_color_override("font_color", UITheme.SW_INK)
	who.add_child(_who_name)

	_who_title = Label.new()
	_who_title.name = "WhoTitle"
	_who_title.add_theme_font_size_override("font_size", 14)
	_who_title.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	who.add_child(_who_title)

	_who_fp_badge = Label.new()
	_who_fp_badge.add_theme_font_size_override("font_size", 13)
	_who_fp_badge.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	_who_fp_badge.visible = false
	who.add_child(_who_fp_badge)

	_who_train_badge = Label.new()
	_who_train_badge.add_theme_font_size_override("font_size", 13)
	_who_train_badge.add_theme_color_override("font_color", UITheme.SW_BRASS)
	_who_train_badge.visible = false
	who.add_child(_who_train_badge)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(spacer)

	var tabs_row := HBoxContainer.new()
	tabs_row.add_theme_constant_override("separation", 8)
	top_row.add_child(tabs_row)
	for tab in _active_tabs():
		var tab_key: String = str(tab)
		var btn := Button.new()
		btn.text = TAB_LABELS[tab_key]
		btn.custom_minimum_size = Vector2(92, 40)
		btn.add_theme_font_size_override("font_size", 15)
		btn.pressed.connect(func(): switch_tab(tab_key))
		tabs_row.add_child(btn)
		_tab_buttons[tab_key] = btn

	var sep_v := VSeparator.new()
	sep_v.modulate = Color(0.769, 0.604, 0.322, 0.45)
	tabs_row.add_child(sep_v)

	var save_btn := Button.new()
	save_btn.text = "留卷存档"
	save_btn.custom_minimum_size = Vector2(94, 40)
	save_btn.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(save_btn, "celadon", 12, 6)
	save_btn.pressed.connect(func():
		hide()
		save_requested.emit())
	tabs_row.add_child(save_btn)

	var load_btn := Button.new()
	load_btn.text = "启卷读档"
	load_btn.custom_minimum_size = Vector2(94, 40)
	load_btn.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(load_btn, "normal", 12, 6)
	load_btn.pressed.connect(func():
		hide()
		load_requested.emit())
	tabs_row.add_child(load_btn)

	var sys_btn := Button.new()
	sys_btn.text = "系统"
	sys_btn.custom_minimum_size = Vector2(72, 40)
	sys_btn.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(sys_btn, "normal", 12, 6)
	sys_btn.pressed.connect(func():
		hide()
		system_requested.emit())
	tabs_row.add_child(sys_btn)

	var close_btn := Button.new()
	close_btn.text = "返江湖 (Esc)"
	close_btn.custom_minimum_size = Vector2(104, 40)
	close_btn.add_theme_font_size_override("font_size", 14)
	_style_button(close_btn, false, true)
	close_btn.pressed.connect(func(): hide())
	tabs_row.add_child(close_btn)
	if MobileUI.active:
		MobileUI.protect_edges(margin)
		close_btn.text = "返江湖"
		save_btn.text = "存档"
		load_btn.text = "读档"
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_who_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_who_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_who_title.resized.connect(_fit_mobile_summary)
		_who_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_who_name.custom_minimum_size.x = 144
		spacer.hide()
		MobileUI.readable(top_row, MobileUI.size_for(26, 19), MobileUI.size_for(72, 54))

	# 队伍角色切换条（读取 Game.event_ctx 队伍1..15）
	_party_bar_wrap = PanelContainer.new()
	_party_bar_wrap.custom_minimum_size = Vector2(0, 40)
	_party_bar_wrap.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY, 0.92), Color(UITheme.SW_BRASS, 0.42), 1, 16, 4))
	_party_bar_wrap.visible = false
	outer.add_child(_party_bar_wrap)
	_party_bar_row = HBoxContainer.new()
	_party_bar_row.add_theme_constant_override("separation", 8)
	_party_bar_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	_party_bar_wrap.add_child(_party_bar_row)

	# 娱乐/肉鸽模式专属词条与天候摘要条（非肉鸽模式完全隐藏，零额外占位）
	_rogue_bar_wrap = PanelContainer.new()
	_rogue_bar_wrap.custom_minimum_size = Vector2(0, 36)
	_rogue_bar_wrap.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY_PURE, 0.92), Color(UITheme.SW_BRASS, 0.45), 1, 16, 4))
	_rogue_bar_wrap.visible = false
	outer.add_child(_rogue_bar_wrap)
	_rogue_bar_row = HBoxContainer.new()
	_rogue_bar_row.add_theme_constant_override("separation", 8)
	_rogue_bar_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	_rogue_bar_wrap.add_child(_rogue_bar_row)

	# 主体自由画布容器（各页签按周天星盘原型自由布局）
	_main_area = Control.new()
	_main_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(_main_area)

	_disclaimer = Label.new()
	_disclaimer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_disclaimer.offset_left = 36.0
	_disclaimer.offset_right = -36.0
	_disclaimer.offset_top = -22.0
	_disclaimer.offset_bottom = -4.0
	_disclaimer.add_theme_color_override("font_color", Color(UITheme.SW_IVORY, 0.82))
	_disclaimer.add_theme_font_size_override("font_size", 12)
	_disclaimer.text = "调试视图（--debug）" if _debug_tabs_enabled() else ""
	_disclaimer.visible = false
	add_child(_disclaimer)

	_talent_popup = TalentDetailPopupScript.new()
	add_child(_talent_popup)

# ---------------- 刷新 ----------------

func _clear_main_area() -> void:
	if _main_area == null:
		return
	for c in _main_area.get_children():
		c.queue_free()

func _refresh() -> void:
	if state == null or _main_area == null:
		return
	_populate_topbar()
	_clear_main_area()
	match current_tab:
		"equip":
			_populate_equip()
		"attr":
			_populate_attr()
		"kungfu":
			_populate_kungfu()
		"bag":
			_populate_bag()
		"story":
			_populate_story()
		"beats":
			_populate_beats()
	for tab in _active_tabs():
		var tab_key: String = str(tab)
		var btn: Button = _tab_buttons[tab_key]
		_style_button(btn, tab_key == current_tab, false)
	_disclaimer.visible = _debug_tabs_enabled() and current_tab == "beats"
	if MobileUI.active:
		MobileUI.readable(_main_area, MobileUI.size_for(24, 18), MobileUI.size_for(60, 46))
		MobileUI.readable(_party_bar_wrap, MobileUI.size_for(25, 19), 56)

func _populate_topbar() -> void:
	_sync_party_selector()
	_sync_rogue_bar()
	var h := _hero()
	_who_name.text = ContentDB.display(h.get("name", ""))
	var title_str := ContentDB.display(h.get("title", ""))
	var lv := _hero_level(h)
	var sex_text := str(h.get("sex_label", ""))
	var hp_v := _attr_int(h, "生命")
	var hp_m := maxi(1, _attr_int(h, "生命最大值", 1))
	var mp_v := _attr_int(h, "内力")
	var mp_m := maxi(1, _attr_int(h, "内力最大值", 1))
	var ctx_fy: EventContext = Game.event_ctx if Game != null else null
	var is_fy_hero: bool = ctx_fy != null and FangyuanSystemScript.is_fangyuan_unit(_selected_pid, ctx_fy.base)
	var mp_tag_str := "空窍真元" if is_fy_hero else "内力"
	_who_title.text = "%s%sLv.%d · 气血 %d/%d · %s %d/%d · 资质 %d" % [
		title_str + " · " if not title_str.is_empty() and title_str != "—" else "",
		sex_text + " · " if sex_text != "" else "",
		lv, hp_v, hp_m, mp_tag_str, mp_v, mp_m, _attr_int(h, "资质")]
	var mp_lbl := _inner_type_label(h)
	_mp_seal_char.text = "蛊" if is_fy_hero else (mp_lbl.substr(0, 1) if not mp_lbl.is_empty() else "和")
	var fp := int(h.get("free_points", 0))
	if fp > 0:
		_who_fp_badge.text = "✦ 可分配属性 %d 点" % fp
		_who_fp_badge.visible = true
	else:
		_who_fp_badge.visible = false
	var train_tid := int(h.get("train_item_id", -1))
	if train_tid >= 0:
		var t_base := ContentDB.get_item(str(train_tid))
		_who_train_badge.text = "修炼：%s" % String(t_base.get("name", "秘籍#%d" % train_tid))
		_who_train_badge.visible = true
	else:
		_who_train_badge.visible = false
	if MobileUI.active:
		# 优先完整显示数值。修炼书名在装备栏内可查，顶部不再挤占标签页。
		_who_train_badge.hide()
		if fp > 0:
			_who_fp_badge.text = "可加 %d 点" % fp
		_mobile_summaries = PackedStringArray([
			"Lv.%d · 气血 %d/%d · %s %d/%d" % [lv, hp_v, hp_m, mp_tag_str, mp_v, mp_m],
			"Lv.%d · 气血 %d · %s %d" % [lv, hp_v, mp_tag_str, mp_v],
			"Lv.%d" % lv,
		])
		_fit_mobile_summary()

func _fit_mobile_summary() -> void:
	var font := _who_title.get_theme_font("font")
	var px := _who_title.get_theme_font_size("font_size")
	for summary in _mobile_summaries:
		if font.get_string_size(summary, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= _who_title.size.x - 4:
			_who_title.text = summary
			return
	_who_title.text = ""

func _party_pids() -> Array[int]:
	var pids: Array[int] = []
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx != null:
		for i in range(1, EventContext.TEAM_NUM + 1):
			var pid: int = ctx.party_at(i)
			if pid >= 0 and not (pid in pids):
				pids.append(pid)
	if pids.is_empty():
		pids.append(0)
	return pids

func _ensure_valid_selected_pid() -> void:
	var pids: Array[int] = _party_pids()
	if not (_selected_pid in pids):
		_selected_pid = pids[0]
		_reset_pending_alloc()
		_selected_skill_id = ""
		_preview_skill_level = 0
		_attr_detail_pinned_top = false

func _select_party_member(pid: int) -> void:
	if pid == _selected_pid:
		return
	_selected_pid = pid
	_reset_pending_alloc()
	_selected_skill_id = ""
	_preview_skill_level = 0
	_equip_notice = ""
	_selected_equip_id = -1
	_attr_detail_pinned_top = false
	_refresh()

func _sync_rogue_bar() -> void:
	if _rogue_bar_wrap == null or _rogue_bar_row == null:
		return
	for c in _rogue_bar_row.get_children():
		_rogue_bar_row.remove_child(c)
		c.queue_free()
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx != null and FangyuanSystemScript.is_fangyuan(ctx.base):
		_rogue_bar_wrap.visible = true
		var font_fy: Font = UITheme.load_font()
		var p0_fy: Dictionary = ctx.person(0)
		var fy_cap := Label.new()
		fy_cap.text = "异界蛊师状态："
		fy_cap.add_theme_font_override("font", font_fy)
		fy_cap.add_theme_font_size_override("font_size", 13)
		fy_cap.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		_rogue_bar_row.add_child(fy_cap)
		var fy_pill := PanelContainer.new()
		fy_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
			Color(0.11, 0.25, 0.22, 0.92), UITheme.SW_BRASS_LIGHT, 1, 10, 2))
		var fyl := Label.new()
		fyl.text = FangyuanSystemScript.hud_summary(ctx.base, p0_fy)
		fyl.add_theme_font_override("font", font_fy)
		fyl.add_theme_font_size_override("font_size", 12)
		fyl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
		fy_pill.add_child(fyl)
		_rogue_bar_row.add_child(fy_pill)
		var gu_pill := PanelContainer.new()
		gu_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
			Color(UITheme.SW_CELADON, 0.28), UITheme.SW_CELADON_DEEP, 1, 9, 2))
		var gul := Label.new()
		gul.text = "凡蛊 %d/15 · 天书 %d/14" % [FangyuanSystemScript.count_mortal_gu(ctx), FangyuanSystemScript.count_books(ctx)]
		gul.add_theme_font_override("font", font_fy)
		gul.add_theme_font_size_override("font_size", 12)
		gul.add_theme_color_override("font_color", UITheme.SW_INK)
		gu_pill.add_child(gul)
		_rogue_bar_row.add_child(gu_pill)
		return
	if ctx == null or not RogueSystemScript.is_rogue_mode(ctx.base):
		_rogue_bar_wrap.visible = false
		return
	_rogue_bar_wrap.visible = true
	var font: Font = UITheme.load_font()
	var base: Dictionary = ctx.base
	var can_save: bool = RogueSystemScript.can_manual_save(base)
	var rem: int = RogueSystemScript.picks_until_save(base)
	var limit: int = RogueSystemScript.slot_limit(base)
	var active: Array[int] = RogueSystemScript.active_effects(base)
	var cap := Label.new()
	cap.text = "肉鸽词条 (%d/%d)：" % [active.size(), limit]
	cap.add_theme_font_override("font", font)
	cap.add_theme_font_size_override("font_size", 13)
	cap.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	_rogue_bar_row.add_child(cap)
	var save_pill := PanelContainer.new()
	save_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(0.12, 0.44, 0.28, 0.90) if can_save else Color(UITheme.SW_CINNABAR, 0.90),
		UITheme.SW_BRASS_LIGHT, 1, 9, 2))
	var sl := Label.new()
	sl.text = "可存档" if can_save else "禁存档·余%d战" % rem
	sl.add_theme_font_override("font", font)
	sl.add_theme_font_size_override("font_size", 12)
	sl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	save_pill.add_child(sl)
	_rogue_bar_row.add_child(save_pill)
	var w_id: int = int(base.get("RogueWeather", -1))
	if w_id >= 0:
		var wp := PanelContainer.new()
		wp.add_theme_stylebox_override("panel", UITheme.sw_pill_style(Color(UITheme.SW_CELADON, 0.25), UITheme.SW_CELADON_DEEP, 1, 9, 2))
		wp.tooltip_text = RogueSystemScript.weather_hint(w_id)
		var wl := Label.new()
		wl.text = "天候·%s" % RogueSystemScript.weather_name(w_id)
		wl.add_theme_font_override("font", font)
		wl.add_theme_font_size_override("font_size", 12)
		wl.add_theme_color_override("font_color", UITheme.SW_INK)
		wp.add_child(wl)
		_rogue_bar_row.add_child(wp)
	if active.is_empty():
		var none_l := Label.new()
		none_l.text = "尚未抽取战后词条"
		none_l.add_theme_font_override("font", font)
		none_l.add_theme_font_size_override("font_size", 12)
		none_l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
		_rogue_bar_row.add_child(none_l)
	else:
		for cid in active:
			var tier: String = String(RogueSystemScript.card_info(cid).get("tier", "normal"))
			var bg := Color(0.96, 0.90, 0.72, 0.95) if tier == "gold" else (Color(0.97, 0.86, 0.85, 0.95) if tier == "curse" else Color(UITheme.SW_IVORY, 0.95))
			var bd := UITheme.SW_BRASS if tier == "gold" else (UITheme.SW_CINNABAR if tier == "curse" else UITheme.SW_CELADON_DEEP)
			var chip := PanelContainer.new()
			chip.add_theme_stylebox_override("panel", UITheme.sw_pill_style(bg, bd, 1, 9, 2))
			chip.tooltip_text = RogueSystemScript.card_tooltip(cid)
			var cl := Label.new()
			cl.text = RogueSystemScript.card_name(cid)
			cl.add_theme_font_override("font", font)
			cl.add_theme_font_size_override("font_size", 12)
			cl.add_theme_color_override("font_color", UITheme.SW_INK)
			chip.add_child(cl)
			_rogue_bar_row.add_child(chip)

func _sync_party_selector() -> void:
	_ensure_valid_selected_pid()
	if _party_bar_wrap == null or _party_bar_row == null:
		return
	for c in _party_bar_row.get_children():
		c.queue_free()
	var pids: Array[int] = _party_pids()
	_party_bar_wrap.visible = pids.size() > 1
	if not _party_bar_wrap.visible:
		return
	var cap := Label.new()
	cap.text = "同行侠客："
	cap.add_theme_font_size_override("font_size", 13)
	cap.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	_party_bar_row.add_child(cap)
	var ctx: EventContext = Game.event_ctx if Game != null else null
	for pid in pids:
		var pname: String = ""
		var lv: int = 1
		if ctx != null and ctx.persons.has(pid):
			var p: Dictionary = ctx.persons[pid] as Dictionary
			pname = String(p.get("姓名", ""))
			lv = int(p.get("等级", 1))
		if pname.is_empty():
			var role: Dictionary = ContentDB.get_hero() if pid == 0 else ContentDB.get_role(str(pid))
			pname = String(role.get("name", "侠客#%d" % pid))
			lv = int(role.get("level", 1))
		pname = ContentDB.display(pname)
		var btn := Button.new()
		btn.text = "%s%s · Lv.%d" % [pname, " (主)" if pid == 0 else "", lv]
		btn.custom_minimum_size = Vector2(0, 28)
		btn.add_theme_font_size_override("font_size", 13)
		UITheme.style_sw_button(btn, "ink" if pid == _selected_pid else "normal", 12, 3)
		btn.pressed.connect(_select_party_member.bind(pid))
		_party_bar_row.add_child(btn)

# ---------------- 1. 三栏实用战备与动态精细经脉首页 ----------------

func _populate_equip() -> void:
	var h: Dictionary = _hero()
	var pid: int = int(h.get("pid", _selected_pid))
	var live_slots: Array = _live_equipped_slots(h)
	var all_bag: Array = _bag_entries()
	var bag_equips: Array = []
	var bag_books: Array = []
	for entry in all_bag:
		var ed: Dictionary = entry as Dictionary
		if _is_equip_entry(ed):
			bag_equips.append(ed)
		elif _matches_bag_filter(ed, "book"):
			bag_books.append(ed)

	var train_tid: int = int(h.get("train_item_id", -1))
	var slot_map: Dictionary = {
		"weapon": int(h.get("weapon_id", -1)),
		"offhand": int(h.get("offhand_id", -1)),
		"armor": int(h.get("armor_id", -1)),
		"aux": int(h.get("aux_id", -1)),
	}
	var active_slot: String = _selected_equip_slot if not _selected_equip_slot.is_empty() else "weapon"
	_selected_equip_slot = active_slot

	var body := HBoxContainer.new()
	body.set_anchors_preset(Control.PRESET_FULL_RECT)
	body.add_theme_constant_override("separation", 14)
	_main_area.add_child(body)

	# ============ 左栏：战备总览 · 实战收益 ============
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(426 if MobileUI.active and MobileUI.phone else 360, 0)
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_theme_stylebox_override("panel", _card_style(UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.50), 1, 14, 12))
	body.add_child(left_panel)
	var lroot: VBoxContainer = _scroll_box(left_panel, 10, 10)
	lroot.add_child(_section_header("战备总览 · 实战收益", 16))

	# 生命 / 内力条
	var hp_v: int = _attr_int(h, "生命")
	var hp_m: int = maxi(1, _attr_int(h, "生命最大值", 1))
	var mp_v: int = _attr_int(h, "内力")
	var mp_m: int = maxi(1, _attr_int(h, "内力最大值", 1))
	var inner_t: int = _attr_int(h, "内力性质", 2)
	var mp_bar_col: Color = Color(0.14, 0.58, 0.78) if inner_t == 0 else (Color(0.84, 0.36, 0.18) if inner_t == 1 else Color(0.16, 0.56, 0.44))

	var vit_card := PanelContainer.new()
	vit_card.add_theme_stylebox_override("panel", _subcard_style(Color(UITheme.SW_IVORY, 0.90), Color(UITheme.SW_BRASS, 0.38), 10, 8))
	lroot.add_child(vit_card)
	var vit_col := VBoxContainer.new()
	vit_col.add_theme_constant_override("separation", 6)
	vit_card.add_child(vit_col)
	_equip_vital_bar(vit_col, "气血", hp_v, hp_m, UITheme.SW_CINNABAR)
	_equip_vital_bar(vit_col, "内力", mp_v, mp_m, mp_bar_col)

	# 核心面板数值 + 装备合计实时增益
	var triple: Array = _attr_triple(h)
	var eq_tot: Dictionary = _total_equip_bonuses(h)
	var eq_atk: int = int(eq_tot.get("atk", 0))
	var eq_def: int = int(eq_tot.get("def", 0))
	var eq_agi: int = int(eq_tot.get("agi", 0))
	var stamina_v: int = _attr_int(h, "体力")
	var iq_v: int = _attr_int(h, "资质")

	var stat_card := PanelContainer.new()
	stat_card.add_theme_stylebox_override("panel", _subcard_style(UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.42), 10, 8))
	lroot.add_child(stat_card)
	var stat_col := VBoxContainer.new()
	stat_col.add_theme_constant_override("separation", 6)
	stat_card.add_child(stat_col)

	var core_grid := GridContainer.new()
	core_grid.columns = 3
	core_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	core_grid.add_theme_constant_override("h_separation", 8)
	core_grid.add_theme_constant_override("v_separation", 6)
	stat_col.add_child(core_grid)

	var core_items: Array = [
		["攻击", int(triple[0]), eq_atk, UITheme.SW_CINNABAR],
		["防御", int(triple[1]), eq_def, UITheme.SW_INK],
		["轻功", int(triple[2]), eq_agi, UITheme.SW_INK_SOFT],
	]
	for ci_v in core_items:
		var ci: Array = ci_v as Array
		var cell := PanelContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_stylebox_override("panel", _subcard_style(Color(0.81, 0.85, 0.82, 0.90), Color(UITheme.SW_BRASS, 0.30), 6, 5))
		core_grid.add_child(cell)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 1)
		cell.add_child(cv)
		var kl := Label.new()
		kl.text = String(ci[0])
		kl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		kl.add_theme_font_size_override("font_size", 14)
		kl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		cv.add_child(kl)
		var vl := Label.new()
		var base_val: int = int(ci[1])
		var bonus_val: int = int(ci[2])
		vl.text = "%d" % (base_val + bonus_val)
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vl.add_theme_font_size_override("font_size", 19)
		vl.add_theme_color_override("font_color", ci[3] as Color)
		cv.add_child(vl)
		var bl := Label.new()
		bl.text = ("(+%d装)" % bonus_val) if bonus_val > 0 else "无加成"
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bl.add_theme_font_size_override("font_size", 13)
		bl.add_theme_color_override("font_color", Color(0.10, 0.45, 0.34) if bonus_val > 0 else UITheme.SW_INK_MUTED)
		cv.add_child(bl)

	var extra_row := HBoxContainer.new()
	extra_row.add_theme_constant_override("separation", 12)
	extra_row.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_col.add_child(extra_row)
	for ep_v in [["体力", str(stamina_v)], ["资质", str(iq_v)], ["内功", _inner_type_label(h)]]:
		var ep: Array = ep_v as Array
		var el := Label.new()
		el.text = "%s %s" % [String(ep[0]), String(ep[1])]
		el.add_theme_font_size_override("font_size", 14)
		el.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
		extra_row.add_child(el)

	# 装备总加成汇总条
	var bonus_banner := PanelContainer.new()
	bonus_banner.add_theme_stylebox_override("panel", _subcard_style(
		Color(0.77, 0.84, 0.80, 0.92) if (eq_atk + eq_def + eq_agi > 0) else Color(UITheme.SW_IVORY, 0.88),
		Color(0.16, 0.54, 0.43, 0.52) if (eq_atk + eq_def + eq_agi > 0) else Color(UITheme.SW_BRASS, 0.35), 10, 7))
	lroot.add_child(bonus_banner)
	var b_lbl := Label.new()
	if eq_atk + eq_def + eq_agi > 0:
		b_lbl.text = "兵器+护甲+辅助 总加成：攻击 +%d · 防御 +%d · 轻功 +%d" % [eq_atk, eq_def, eq_agi]
		b_lbl.add_theme_color_override("font_color", Color(0.08, 0.36, 0.28))
	else:
		b_lbl.text = "当前穿戴总加成：暂无（穿戴兵器/护甲/辅助立即生效）"
		b_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	b_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b_lbl.add_theme_font_size_override("font_size", 13)
	bonus_banner.add_child(b_lbl)

	# 兵器六艺造诣摘要
	lroot.add_child(_section_header("兵器六艺造诣", 15))
	var art_card := PanelContainer.new()
	art_card.add_theme_stylebox_override("panel", _subcard_style(Color(UITheme.SW_IVORY, 0.90), Color(UITheme.SW_BRASS, 0.35), 10, 8))
	lroot.add_child(art_card)
	var art_grid := GridContainer.new()
	art_grid.columns = 2
	art_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art_grid.add_theme_constant_override("h_separation", 12)
	art_grid.add_theme_constant_override("v_separation", 5)
	art_card.add_child(art_grid)
	var arts: Array = [
		["拳掌", _attr_int(h, "拳掌功夫")],
		["指法", _attr_int(h, "指法技巧", _attr_int(h, "指法"))],
		["御剑", _attr_int(h, "御剑能力", _attr_int(h, "剑法"))],
		["耍刀", _attr_int(h, "耍刀技巧", _attr_int(h, "刀法"))],
		["奇门", _attr_int(h, "特殊兵器")],
		["暗器", _attr_int(h, "暗器技巧", _attr_int(h, "暗器"))],
	]
	for ar_v in arts:
		var ar: Array = ar_v as Array
		var r_box := HBoxContainer.new()
		r_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		art_grid.add_child(r_box)
		var ak := Label.new()
		ak.text = String(ar[0])
		ak.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ak.add_theme_font_size_override("font_size", 14)
		ak.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
		r_box.add_child(ak)
		var av := Label.new()
		av.text = str(int(ar[1]))
		av.add_theme_font_size_override("font_size", 15)
		av.add_theme_color_override("font_color", UITheme.SW_CINNABAR if int(ar[1]) >= 80 else UITheme.SW_INK)
		r_box.add_child(av)

	# 当前修炼武功进度条
	lroot.add_child(_section_header("当前修炼进度", 15))
	var train_card := PanelContainer.new()
	train_card.add_theme_stylebox_override("panel", _subcard_style(Color(0.80, 0.85, 0.82, 0.92), UITheme.SW_BRASS, 10, 8))
	lroot.add_child(train_card)
	var tr_col := VBoxContainer.new()
	tr_col.add_theme_constant_override("separation", 6)
	train_card.add_child(tr_col)
	var train_prog: Dictionary = _training_progress_info(pid, h)
	if train_tid >= 0:
		var tr_top := HBoxContainer.new()
		tr_top.add_theme_constant_override("separation", 8)
		tr_col.add_child(tr_top)
		tr_top.add_child(_framed_icon(str(train_tid), Vector2(32, 32)))
		var tr_info := VBoxContainer.new()
		tr_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tr_top.add_child(tr_info)
		var tr_nm := Label.new()
		tr_nm.text = String(train_prog.get("book_name", "秘籍"))
		tr_nm.clip_text = true
		tr_nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tr_nm.add_theme_font_size_override("font_size", 14)
		tr_nm.add_theme_color_override("font_color", UITheme.SW_INK)
		tr_info.add_child(tr_nm)
		var tr_sub := Label.new()
		tr_sub.text = String(train_prog.get("status_text", ""))
		tr_sub.add_theme_font_size_override("font_size", 13)
		tr_sub.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
		tr_info.add_child(tr_sub)

		var pct: float = float(train_prog.get("ratio", 0.0))
		var p_bar := ProgressBar.new()
		p_bar.custom_minimum_size = Vector2(0, 12)
		p_bar.max_value = 100.0
		p_bar.value = clampf(pct * 100.0, 0.0, 100.0)
		p_bar.show_percentage = false
		p_bar.add_theme_stylebox_override("background", _bar_bg_style())
		p_bar.add_theme_stylebox_override("fill", _bar_fill_style(Color(0.15, 0.56, 0.45)))
		tr_col.add_child(p_bar)
	else:
		var no_tr := Label.new()
		no_tr.text = "尚未指定修炼秘籍（点击中栏「泥丸」穴位或下方按钮选取）"
		no_tr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		no_tr.add_theme_font_size_override("font_size", 13)
		no_tr.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		tr_col.add_child(no_tr)
		var pick_book_btn := Button.new()
		pick_book_btn.text = "选择秘籍修炼"
		pick_book_btn.custom_minimum_size = Vector2(0, 32)
		pick_book_btn.add_theme_font_size_override("font_size", 13)
		UITheme.style_sw_button(pick_book_btn, "celadon", 10, 4)
		pick_book_btn.pressed.connect(func():
			_selected_equip_slot = "train"
			_equip_notice = ""
			_refresh())
		tr_col.add_child(pick_book_btn)

	# ============ 中栏：精细宋瓷内景经脉 + 4 战备穴位节点 ============
	var center_panel := PanelContainer.new()
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_panel.custom_minimum_size = Vector2(540, 0)
	center_panel.add_theme_stylebox_override("panel", _card_style(Color(UITheme.SW_IVORY_PURE, 0.90), Color(UITheme.SW_BRASS, 0.44), 1, 8, 8))
	body.add_child(center_panel)

	var center_canvas := Control.new()
	center_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_panel.add_child(center_canvas)

	var stage := EquipAstrolabeStage.new()
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.selected_slot = active_slot
	stage.inner_type = inner_t
	stage.equipped_slots = {
		"train": train_tid >= 0,
		"weapon": int(slot_map["weapon"]) >= 0,
		"armor": int(slot_map["armor"]) >= 0,
		"aux": int(slot_map["aux"]) >= 0,
	}
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_canvas.add_child(stage)

	var stage_pill := PanelContainer.new()
	stage_pill.set_anchors_preset(Control.PRESET_CENTER_TOP)
	stage_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	stage_pill.offset_top = 8
	stage_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(Color(UITheme.SW_IVORY_PURE, 0.90), Color(UITheme.SW_BRASS, 0.42), 1, 14, 4))
	stage_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center_canvas.add_child(stage_pill)
	var stage_lbl := Label.new()
	stage_lbl.text = "周天内景经脉 · %s气海流注" % _inner_type_label(h)
	stage_lbl.add_theme_font_size_override("font_size", MobileUI.size_for(21, 17) if MobileUI.active else 13)
	stage_lbl.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	stage_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_pill.add_child(stage_lbl)

	var nodes_def: Array = [
		{"key": "train", "label": "修典 · 泥丸", "tid": train_tid, "ax": 0.185, "ay": 0.18},
		{"key": "weapon", "label": "兵刃 · 神门", "tid": int(slot_map["weapon"]), "ax": 0.185, "ay": 0.82},
		{"key": "armor", "label": "护甲 · 膻中", "tid": int(slot_map["armor"]), "ax": 0.815, "ay": 0.18},
		{"key": "aux", "label": "辅助 · 丹田", "tid": int(slot_map["aux"]), "ax": 0.815, "ay": 0.82},
	]
	for nd_v in nodes_def:
		var nd: Dictionary = nd_v as Dictionary
		var skey: String = String(nd["key"])
		var tid: int = int(nd["tid"])
		var util_tag: String = _slot_utility_badge(skey, tid, pid, h)
		var node_btn: Button = _make_radial_equip_node(skey, String(nd["label"]), tid, util_tag)
		node_btn.anchor_left = float(nd["ax"])
		node_btn.anchor_right = float(nd["ax"])
		node_btn.anchor_top = float(nd["ay"])
		node_btn.anchor_bottom = float(nd["ay"])
		node_btn.offset_left = -108
		node_btn.offset_right = 108
		var half_h := 56 if MobileUI.active and MobileUI.phone else 46
		node_btn.offset_top = -half_h
		node_btn.offset_bottom = half_h
		center_canvas.add_child(node_btn)

	var hint_w := Label.new()
	hint_w.text = "点击四处战备穴位节点，即可在右侧对比差值并速换/卸下"
	hint_w.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_w.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_w.offset_top = -26
	hint_w.offset_bottom = -4
	hint_w.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_w.add_theme_font_size_override("font_size", 13)
	if MobileUI.active:
		hint_w.text = "点按穴位，在右侧更换装备"
		hint_w.offset_top = -36
		hint_w.add_theme_font_size_override("font_size", MobileUI.size_for(21, 17))
	hint_w.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	center_canvas.add_child(hint_w)

	# ============ 右栏：部位详情与行囊速换 ============
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(458 if MobileUI.active and MobileUI.phone else 400, 0)
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", _card_style(UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.56), 1, 14, 12))
	body.add_child(right_panel)

	var d_scroll: VBoxContainer = _scroll_box(right_panel, 10, 12)
	var d_head := HBoxContainer.new()
	d_head.add_theme_constant_override("separation", 8)
	d_scroll.add_child(d_head)
	d_head.add_child(_section_header(_drawer_title_for_slot(active_slot), 17))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d_head.add_child(sp)
	var slot_badge := PanelContainer.new()
	slot_badge.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_CELADON_MIST, UITheme.SW_BRASS, 1, 10, 2))
	d_head.add_child(slot_badge)
	var sb_l := Label.new()
	sb_l.text = "当前部位"
	sb_l.add_theme_font_size_override("font_size", 13)
	sb_l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	slot_badge.add_child(sb_l)

	if active_slot == "train":
		if train_tid >= 0:
			var tb: Dictionary = _bag_entry(train_tid, 1)
			_detail_block(d_scroll, ContentDB.display(tb.get("name", "")),
				ContentDB.display(tb.get("desc", "")), "当前修炼秘籍 · %s" % String(train_prog.get("status_text", "")), _icon_id(tb), tb.get("stat", []))
			var un_tr_btn := Button.new()
			un_tr_btn.text = "卸下当前修炼秘籍"
			un_tr_btn.custom_minimum_size = Vector2(0, 34)
			_style_button(un_tr_btn, false, true)
			un_tr_btn.pressed.connect(_on_unequip_slot.bind("train"))
			d_scroll.add_child(un_tr_btn)
		else:
			var emp_tr := PanelContainer.new()
			emp_tr.add_theme_stylebox_override("panel", _subcard_style(Color(UITheme.SW_IVORY, 0.88), Color(UITheme.SW_BRASS, 0.35), 12, 10))
			d_scroll.add_child(emp_tr)
			var et_l := Label.new()
			et_l.text = "当前未研习任何秘籍。可从下方行囊秘籍中直接速修，或前往行囊百宝筛选。"
			et_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			et_l.add_theme_font_size_override("font_size", 13)
			et_l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
			emp_tr.add_child(et_l)

		d_scroll.add_child(_section_header("行囊可用秘籍（%d）" % bag_books.size(), 15))
		if bag_books.is_empty():
			var emp_b := Label.new()
			emp_b.text = "行囊中暂无武功秘籍。"
			emp_b.add_theme_font_size_override("font_size", 13)
			emp_b.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
			d_scroll.add_child(emp_b)
		else:
			for b_v in bag_books:
				_equip_bag_row(d_scroll, b_v as Dictionary, -1, true)

		var go_bag := Button.new()
		go_bag.text = "前往行囊百宝筛选秘籍"
		go_bag.custom_minimum_size = Vector2(0, 36)
		_style_button(go_bag, false, false)
		go_bag.pressed.connect(func():
			_bag_filter = "book"
			switch_tab("bag"))
		d_scroll.add_child(go_bag)
	else:
		var cur_tid: int = int(slot_map.get(active_slot, -1))
		var cur_stats: Dictionary = _item_equip_stats(cur_tid) if cur_tid >= 0 else {"atk": 0, "def": 0, "agi": 0, "hp": 0, "mp": 0}
		if cur_tid >= 0:
			var cur_item: Dictionary = _bag_entry(cur_tid, 1)
			var cur_card := PanelContainer.new()
			cur_card.add_theme_stylebox_override("panel", _subcard_style(Color(0.78, 0.85, 0.81, 0.94), Color(0.16, 0.54, 0.43, 0.55), 12, 10))
			d_scroll.add_child(cur_card)
			var cur_col := VBoxContainer.new()
			cur_col.add_theme_constant_override("separation", 6)
			cur_card.add_child(cur_col)
			var cur_top := HBoxContainer.new()
			cur_top.add_theme_constant_override("separation", 10)
			cur_col.add_child(cur_top)
			cur_top.add_child(_framed_icon(_icon_id(cur_item), Vector2(44, 44)))
			var cur_txt := VBoxContainer.new()
			cur_txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cur_top.add_child(cur_txt)
			var cn := Label.new()
			cn.text = "已穿戴：%s" % ContentDB.display(cur_item.get("name", "—"))
			cn.add_theme_font_size_override("font_size", 15)
			cn.add_theme_color_override("font_color", UITheme.SW_INK)
			cur_txt.add_child(cn)
			var cs := Label.new()
			cs.text = _stat_summary(cur_item)
			cs.add_theme_font_size_override("font_size", 13)
			cs.add_theme_color_override("font_color", Color(0.10, 0.42, 0.32))
			cur_txt.add_child(cs)
			var un_btn := Button.new()
			un_btn.text = "卸下"
			un_btn.custom_minimum_size = Vector2(68, 32)
			un_btn.add_theme_font_size_override("font_size", 13)
			UITheme.style_sw_button(un_btn, "cinnabar", 10, 4)
			un_btn.pressed.connect(_on_unequip_slot.bind(active_slot))
			cur_top.add_child(un_btn)
		else:
			var empty_slot_card := PanelContainer.new()
			empty_slot_card.add_theme_stylebox_override("panel", _subcard_style(Color(UITheme.SW_IVORY, 0.88), Color(UITheme.SW_BRASS, 0.35), 12, 8))
			d_scroll.add_child(empty_slot_card)
			var es_l := Label.new()
			es_l.text = "当前部位尚未穿戴装备，可从下方行囊速换。"
			es_l.add_theme_font_size_override("font_size", 13)
			es_l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
			empty_slot_card.add_child(es_l)

		var filtered_eq: Array = _filter_equips_for_slot(bag_equips, active_slot)
		var sel_item: Dictionary = _find_equip_item(_selected_equip_id, live_slots, filtered_eq)
		if sel_item.is_empty():
			if not filtered_eq.is_empty():
				_selected_equip_id = int((filtered_eq[0] as Dictionary).get("thing_id", -1))
				sel_item = _find_equip_item(_selected_equip_id, live_slots, filtered_eq)
			elif cur_tid >= 0:
				_selected_equip_id = cur_tid
				sel_item = _find_equip_item(_selected_equip_id, live_slots, bag_equips)

		if not sel_item.is_empty():
			var sel_tid: int = int(sel_item.get("thing_id", _selected_equip_id))
			_detail_block(d_scroll, ContentDB.display(sel_item.get("name", "—")),
				ContentDB.display(sel_item.get("desc", "")), _equip_sub_label(sel_item), _icon_id(sel_item), sel_item.get("stat", []))
			if sel_tid != cur_tid:
				_add_equip_diff_card(d_scroll, cur_stats, _item_equip_stats(sel_tid))
			if not _entry_by_id(bag_equips, sel_tid).is_empty() and sel_tid != cur_tid:
				var eq_btn := Button.new()
				eq_btn.text = "装备 / 更换"
				eq_btn.custom_minimum_size = Vector2(0, 38)
				_style_button(eq_btn, true, false)
				eq_btn.pressed.connect(_on_equip_selected)
				d_scroll.add_child(eq_btn)

		d_scroll.add_child(_section_header("行囊可用装备（%d）" % filtered_eq.size(), 15))
		if filtered_eq.is_empty():
			var emp := Label.new()
			emp.text = "行囊中暂无对应部位的装备。"
			emp.add_theme_font_size_override("font_size", 13)
			emp.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
			d_scroll.add_child(emp)
		else:
			for entry in filtered_eq:
				_equip_bag_row(d_scroll, entry as Dictionary, cur_tid, false)

	if not _equip_notice.is_empty():
		d_scroll.add_child(_notice_box(_equip_notice))

func _equip_vital_bar(parent: Container, label_txt: String, cur_v: int, max_v: int, fill_col: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(row)
	var kl := Label.new()
	kl.text = label_txt
	kl.custom_minimum_size = Vector2(40, 0)
	kl.add_theme_font_size_override("font_size", 14)
	kl.add_theme_color_override("font_color", UITheme.SW_INK)
	row.add_child(kl)
	var bar := ProgressBar.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size = Vector2(0, 11)
	bar.max_value = float(maxi(1, max_v))
	bar.value = float(clampi(cur_v, 0, maxi(1, max_v)))
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", _bar_bg_style())
	bar.add_theme_stylebox_override("fill", _bar_fill_style(fill_col))
	row.add_child(bar)
	var vl := Label.new()
	vl.text = "%d/%d" % [cur_v, max_v]
	vl.custom_minimum_size = Vector2(82, 0)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vl.add_theme_font_size_override("font_size", 13)
	vl.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	row.add_child(vl)

func _item_equip_stats(tid: int) -> Dictionary:
	if tid < 0:
		return {"atk": 0, "def": 0, "agi": 0, "hp": 0, "mp": 0}
	var jy: Dictionary = {}
	if Game != null and Game.event_ctx != null and Game.event_ctx.things.has(tid):
		var rec: Variant = Game.event_ctx.things[tid]
		if rec is Dictionary:
			jy = rec as Dictionary
	if jy.is_empty():
		var item: Dictionary = ContentDB.get_item(str(tid))
		var jy_v: Variant = item.get("jy", {})
		if jy_v is Dictionary:
			jy = jy_v as Dictionary
	return {
		"atk": int(jy.get("加攻击力", 0)),
		"def": int(jy.get("加防御力", 0)),
		"agi": int(jy.get("加轻功", 0)),
		"hp": int(jy.get("加生命最大值", 0)),
		"mp": int(jy.get("加内力最大值", 0)),
	}

func _total_equip_bonuses(h: Dictionary) -> Dictionary:
	var tot_atk: int = 0
	var tot_def: int = 0
	var tot_agi: int = 0
	var slot_defs: Array = [
		[int(h.get("weapon_id", -1)), 1.0],
		[int(h.get("offhand_id", -1)), 0.5],
		[int(h.get("armor_id", -1)), 1.0],
		[int(h.get("aux_id", -1)), 1.0],
	]
	for sd_v in slot_defs:
		var sd: Array = sd_v as Array
		var tid: int = int(sd[0])
		var mul: float = float(sd[1])
		if tid < 0:
			continue
		var st: Dictionary = _item_equip_stats(tid)
		tot_atk += int(floorf(float(int(st.get("atk", 0))) * mul))
		tot_def += int(floorf(float(int(st.get("def", 0))) * mul))
		tot_agi += int(floorf(float(int(st.get("agi", 0))) * mul))
	return {"atk": tot_atk, "def": tot_def, "agi": tot_agi}

func _training_progress_info(pid: int, h: Dictionary) -> Dictionary:
	var train_tid: int = int(h.get("train_item_id", -1))
	if train_tid < 0:
		return {"book_name": "", "status_text": "未指定", "ratio": 0.0, "pct": 0, "maxed": false}
	var t_base: Dictionary = ContentDB.get_item(str(train_tid))
	var t_name: String = ContentDB.display(t_base.get("name", "秘籍#%d" % train_tid))
	var t_pts: int = int(h.get("train_points", 0))
	var need: int = 0
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx != null:
		need = BattleRules.train_need_exp(ctx, pid)
	if need <= 0:
		var tjy: Variant = t_base.get("jy", {})
		if tjy is Dictionary:
			need = int((tjy as Dictionary).get("需经验", 0))
	if need >= 2147483647:
		return {"book_name": t_name, "status_text": "已达满重", "ratio": 1.0, "pct": 100, "maxed": true}
	if need <= 0:
		return {"book_name": t_name, "status_text": "修炼点数 %d" % t_pts, "ratio": 0.0, "pct": 0, "maxed": false}
	var ratio: float = clampf(float(t_pts) / float(need), 0.0, 1.0)
	var pct: int = int(round(ratio * 100.0))
	return {
		"book_name": t_name,
		"status_text": "%d / %d (%d%%)" % [t_pts, need, pct],
		"ratio": ratio,
		"pct": pct,
		"maxed": false,
	}

func _slot_utility_badge(skey: String, tid: int, pid: int, h: Dictionary) -> String:
	if skey == "train":
		if tid < 0:
			return "未修"
		var tp: Dictionary = _training_progress_info(pid, h)
		if bool(tp.get("maxed", false)):
			return "已满"
		return "%d%%" % int(tp.get("pct", 0))
	if tid < 0:
		return "空位"
	var st: Dictionary = _item_equip_stats(tid)
	var parts: Array[String] = []
	var a: int = int(st.get("atk", 0))
	var d: int = int(st.get("def", 0))
	var g: int = int(st.get("agi", 0))
	if a != 0:
		parts.append("%+d攻" % a)
	if d != 0:
		parts.append("%+d防" % d)
	if g != 0:
		parts.append("%+d轻" % g)
	if parts.is_empty():
		return "已佩戴"
	return " ".join(parts.slice(0, 2))

func _add_equip_diff_card(parent: Container, cur_st: Dictionary, cand_st: Dictionary) -> void:
	var diff_box := PanelContainer.new()
	diff_box.add_theme_stylebox_override("panel", _subcard_style(Color(0.80, 0.85, 0.82, 0.92), Color(UITheme.SW_BRASS, 0.45), 10, 8))
	parent.add_child(diff_box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	diff_box.add_child(col)
	var hdr := Label.new()
	hdr.text = "同槽位更换差值对比"
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	col.add_child(hdr)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	for kp_v in [["攻击", "atk"], ["防御", "def"], ["轻功", "agi"]]:
		var kp: Array = kp_v as Array
		var k_lbl: String = String(kp[0])
		var k_key: String = String(kp[1])
		var dv: int = int(cand_st.get(k_key, 0)) - int(cur_st.get(k_key, 0))
		var lbl := Label.new()
		if dv > 0:
			lbl.text = "%s +%d ↑" % [k_lbl, dv]
			lbl.add_theme_color_override("font_color", Color(0.08, 0.48, 0.35))
		elif dv < 0:
			lbl.text = "%s %d ↓" % [k_lbl, dv]
			lbl.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
		else:
			lbl.text = "%s ±0" % k_lbl
			lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		lbl.add_theme_font_size_override("font_size", 14)
		row.add_child(lbl)

func _on_unequip_slot(skey: String) -> void:
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx == null or not ctx.persons.has(_selected_pid):
		_equip_notice = "当前无有效角色上下文，无法卸下"
		_refresh()
		return
	var slot_keys: Dictionary = {
		"weapon": "武器",
		"offhand": "副手",
		"armor": "防具",
		"aux": "辅助装备",
		"train": "修炼物品",
	}
	var p_key: String = String(slot_keys.get(skey, ""))
	if p_key.is_empty():
		return
	var p: Dictionary = ctx.persons[_selected_pid] as Dictionary
	var old_tid: int = int(p.get(p_key, -1))
	if old_tid < 0:
		_equip_notice = "该部位本就空置"
		_refresh()
		return
	p[p_key] = -1
	if ctx.things.has(old_tid):
		var th: Dictionary = ctx.things[old_tid] as Dictionary
		if int(th.get("使用人", -1)) == _selected_pid:
			th["使用人"] = -1
	var item_nm: String = ContentDB.display(ContentDB.get_item(str(old_tid)).get("name", "物品#%d" % old_tid))
	_equip_notice = "已卸下「%s」" % item_nm
	if _selected_equip_id == old_tid:
		_selected_equip_id = -1
	_refresh()

func _make_radial_equip_node(skey: String, title_txt: String, tid: int, util_tag: String = "") -> Button:
	var is_sel: bool = _selected_equip_slot == skey
	var btn := Button.new()
	btn.add_theme_stylebox_override("normal", UITheme.sw_disc_style(is_sel, false, tid >= 0))
	btn.add_theme_stylebox_override("hover", UITheme.sw_disc_style(is_sel, true, tid >= 0))
	btn.add_theme_stylebox_override("pressed", UITheme.sw_disc_style(true, true, tid >= 0))
	btn.pressed.connect(func():
		_selected_equip_slot = skey
		if tid >= 0 and skey != "train":
			_selected_equip_id = tid
		_equip_notice = ""
		_refresh())
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -8
	row.offset_top = 6
	row.offset_bottom = -6
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)

	var ic_bg := PanelContainer.new()
	ic_bg.custom_minimum_size = Vector2(40, 40)
	ic_bg.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_CELADON_MIST, UITheme.SW_BRASS, 1, 3, 3))
	ic_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(ic_bg)
	if tid >= 0:
		var ic: TextureRect = _icon_rect(str(tid), Vector2(32, 32))
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic_bg.add_child(ic)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var t_lbl := Label.new()
	t_lbl.text = title_txt
	t_lbl.add_theme_font_size_override("font_size", MobileUI.size_for(22, 18) if MobileUI.active else 13)
	t_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(t_lbl)
	var nm_lbl := Label.new()
	if tid >= 0:
		var it: Dictionary = _bag_entry(tid, 1)
		nm_lbl.text = ContentDB.display(it.get("name", "已装备"))
		nm_lbl.add_theme_color_override("font_color", UITheme.SW_INK)
	else:
		nm_lbl.text = "未指定" if skey == "train" else "未装备"
		nm_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	nm_lbl.clip_text = true
	nm_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm_lbl.add_theme_font_size_override("font_size", MobileUI.size_for(23, 19) if MobileUI.active else 14)
	nm_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(nm_lbl)

	if not util_tag.is_empty():
		var tag_row := HBoxContainer.new()
		tag_row.alignment = BoxContainer.ALIGNMENT_END
		tag_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(tag_row)
		var tag_pill := PanelContainer.new()
		var has_val: bool = tid >= 0
		tag_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
			Color(0.77, 0.84, 0.80, 0.95) if has_val else Color(UITheme.SW_IVORY, 0.80),
			UITheme.SW_CINNABAR if is_sel else (Color(0.16, 0.54, 0.43, 0.45) if has_val else Color(0.60, 0.62, 0.60, 0.30)),
			1, 7, 1))
		tag_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag_row.add_child(tag_pill)
		var u_lbl := Label.new()
		u_lbl.text = util_tag
		u_lbl.add_theme_font_size_override("font_size", MobileUI.size_for(20, 16) if MobileUI.active else 12)
		u_lbl.add_theme_color_override("font_color", UITheme.SW_CINNABAR if is_sel else (Color(0.08, 0.42, 0.32) if has_val else UITheme.SW_INK_MUTED))
		u_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag_pill.add_child(u_lbl)
	return btn

func _drawer_title_for_slot(skey: String) -> String:
	match skey:
		"train": return "修炼秘籍 · 泥丸"
		"weapon": return "兵刃详情 · 速换"
		"offhand": return "副手兵器"
		"armor": return "护甲详情 · 速换"
		"aux": return "辅助腰佩 · 速换"
		_: return "周身换装"

func _filter_equips_for_slot(bag_equips: Array, skey: String) -> Array:
	if skey == "" or skey == "train":
		return bag_equips
	var target_et: int = -1
	if skey == "weapon" or skey == "offhand":
		target_et = 0
	elif skey == "armor":
		target_et = 1
	elif skey == "aux":
		target_et = 2
	var out: Array = []
	for e in bag_equips:
		var jy: Variant = (e as Dictionary).get("jy", {})
		var et: int = int((jy as Dictionary).get("装备类型", -1)) if jy is Dictionary else -1
		if et == target_et or et < 0:
			out.append(e)
	return out

func _equip_bag_row(parent: Container, entry: Dictionary, cur_tid: int = -1, is_book: bool = false) -> void:
	var tid: int = int(entry.get("thing_id", -1))
	var is_sel: bool = tid == _selected_equip_id
	var is_equipped: bool = (tid == cur_tid) and (cur_tid >= 0)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 62)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_stylebox_override("normal", _slot_btn_style(is_sel, false))
	btn.add_theme_stylebox_override("hover", _slot_btn_style(is_sel, true))
	btn.add_theme_stylebox_override("pressed", _slot_btn_style(true, true))
	btn.pressed.connect(func():
		_selected_equip_id = tid
		_equip_notice = ""
		_refresh())
	parent.add_child(btn)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -8
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)
	var ic: TextureRect = _icon_rect(_icon_id(entry), Vector2(36, 36))
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(ic)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var nm := Label.new()
	nm.text = "%s ×%d%s" % [ContentDB.display(entry.get("name", "")), int(entry.get("count", 1)), " (已穿)" if is_equipped else ""]
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.add_theme_font_size_override("font_size", 14)
	nm.add_theme_color_override("font_color", UITheme.SW_CINNABAR if is_sel else UITheme.SW_INK)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(nm)
	var st := Label.new()
	st.text = _stat_summary(entry)
	st.clip_text = true
	st.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	st.add_theme_font_size_override("font_size", 13)
	st.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	st.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(st)
	if not is_equipped:
		var quick_btn := Button.new()
		quick_btn.text = "速修" if is_book else "速装"
		quick_btn.custom_minimum_size = Vector2(58, 30)
		quick_btn.add_theme_font_size_override("font_size", 13)
		UITheme.style_sw_button(quick_btn, "celadon", 8, 3)
		quick_btn.pressed.connect(func():
			_selected_equip_id = tid
			_on_equip_selected())
		row.add_child(quick_btn)

# ---------------- 2. 属性与自由加点页 ----------------

func _populate_attr() -> void:
	_ensure_valid_selected_pid()
	var h: Dictionary = _hero()
	var pid: int = _selected_pid
	var raw_p: Dictionary = _raw_person_dict(pid, h)
	var ctx_base: Dictionary = Game.event_ctx.base if (Game != null and Game.event_ctx != null) else {}
	var triple: Array = _attr_triple(h)
	var fp: int = int(h.get("free_points", 0))
	_clamp_pending_alloc(fp, triple)
	var pending_tot: int = _pending_alloc_total()
	var fp_rem: int = maxi(0, fp - pending_tot)
	var rates: Dictionary = BattleRules.calc_secondary_rates(raw_p)
	var innate_slots: Array[Dictionary] = _innate_martial_slots(h, raw_p)

	var body := HBoxContainer.new()
	body.set_anchors_preset(Control.PRESET_FULL_RECT)
	body.add_theme_constant_override("separation", 16)
	_main_area.add_child(body)

	var left_panel := PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_theme_stylebox_override("panel", _card_style())
	body.add_child(left_panel)

	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(590 if MobileUI.active and MobileUI.phone else 468, 0)
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", _card_style())
	body.add_child(right_panel)

	var root := _scroll_box(left_panel, 14)

	if _attr_detail_pinned_top or fp <= 0:
		_build_inline_attr_detail_card(root, pid, h, raw_p, ctx_base, rates, innate_slots)

	root.add_child(_section_header("核心属性与升级自由加点", 18))

	# 自由属性点预分配卡片（支持 -5/-1/+1/+5/全加 与 撤销重来 / 确认分配）
	var alloc_card := PanelContainer.new()
	alloc_card.add_theme_stylebox_override("panel", _subcard_style(
		Color(0.77, 0.84, 0.80, 0.92) if fp > 0 else Color(UITheme.SW_IVORY, 0.88),
		UITheme.SW_CINNABAR if (fp > 0 or pending_tot > 0) else Color(UITheme.SW_BRASS, 0.35), 14, 12))
	root.add_child(alloc_card)
	var alloc_col := VBoxContainer.new()
	alloc_col.add_theme_constant_override("separation", 10)
	alloc_card.add_child(alloc_col)

	var fp_head := Label.new()
	fp_head.text = "可用自由属性点：%d 点 · 待确认 %d 点 · 剩余 %d 点（每升 1 级获得 %d 点）" % [
		fp, pending_tot, fp_rem, BattleRules.FREE_POINTS_PER_LEVEL]
	fp_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fp_head.add_theme_font_size_override("font_size", 15)
	fp_head.add_theme_color_override("font_color", UITheme.SW_CINNABAR if (fp > 0 or pending_tot > 0) else UITheme.SW_INK_MUTED)
	alloc_col.add_child(fp_head)

	var alloc_grid := GridContainer.new()
	alloc_grid.columns = 1 if MobileUI.active else 3
	alloc_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	alloc_grid.add_theme_constant_override("h_separation", 12)
	alloc_col.add_child(alloc_grid)
	var defs: Array = [
		["攻击力", triple[0], UITheme.SW_CINNABAR],
		["防御力", triple[1], UITheme.SW_INK],
		["轻功", triple[2], UITheme.SW_INK_SOFT],
	]
	for d_v in defs:
		var d: Array = d_v as Array
		var kname: String = String(d[0])
		var cur_v: int = int(d[1])
		var attr_cap := BattleRules.get_attrib_max_limit(raw_p, kname, pid, 0, ctx_base)
		var pend_v: int = int(_pending_alloc.get(kname, 0))
		var col_v: Color = d[2] as Color
		var col_b := PanelContainer.new()
		col_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col_b.add_theme_stylebox_override("panel", _subcard_style(UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.45), 12, 10))
		alloc_grid.add_child(col_b)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 6)
		col_b.add_child(vb)
		var kl := Label.new()
		if pend_v > 0:
			kl.text = "%s：%d → %d (+%d) / %d" % [kname, cur_v, cur_v + pend_v, pend_v, attr_cap]
		else:
			kl.text = "%s：%d / %d" % [kname, cur_v, attr_cap]
		kl.add_theme_font_size_override("font_size", 16)
		kl.add_theme_color_override("font_color", UITheme.SW_CINNABAR if pend_v > 0 else col_v)
		vb.add_child(kl)
		var brow := HBoxContainer.new()
		brow.add_theme_constant_override("separation", 4)
		vb.add_child(brow)
		for delta_amt in [-5, -1, 1, 5]:
			var ab := Button.new()
			ab.text = "%+d" % delta_amt
			var is_sub: bool = delta_amt < 0
			ab.disabled = (pend_v <= 0) if is_sub else (fp_rem <= 0 or (cur_v + pend_v) >= attr_cap)
			ab.custom_minimum_size = Vector2(44, 32)
			if MobileUI.active:
				ab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ab.add_theme_font_size_override("font_size", 14)
			UITheme.style_sw_button(ab, "normal" if ab.disabled else ("celadon" if is_sub else "ink"), 6, 4)
			ab.pressed.connect(_on_stage_alloc.bind(kname, delta_amt))
			brow.add_child(ab)
		var ab_all := Button.new()
		ab_all.text = "全加"
		ab_all.disabled = fp_rem <= 0 or (cur_v + pend_v) >= attr_cap
		ab_all.custom_minimum_size = Vector2(54, 32)
		ab_all.add_theme_font_size_override("font_size", 14)
		UITheme.style_sw_button(ab_all, "cinnabar" if not ab_all.disabled else "normal", 6, 4)
		ab_all.pressed.connect(_on_stage_alloc.bind(kname, fp_rem))
		brow.add_child(ab_all)

	var alloc_actions := HBoxContainer.new()
	alloc_actions.add_theme_constant_override("separation", 10)
	alloc_actions.alignment = BoxContainer.ALIGNMENT_END
	alloc_col.add_child(alloc_actions)

	var undo_btn := Button.new()
	undo_btn.text = "撤销重来"
	undo_btn.disabled = pending_tot <= 0
	undo_btn.custom_minimum_size = Vector2(114, 36)
	undo_btn.add_theme_font_size_override("font_size", 15)
	UITheme.style_sw_button(undo_btn, "normal", 12, 4)
	undo_btn.pressed.connect(_on_undo_alloc)
	alloc_actions.add_child(undo_btn)

	var confirm_btn := Button.new()
	confirm_btn.text = "确认分配 (%d)" % pending_tot if pending_tot > 0 else "确认分配"
	confirm_btn.disabled = pending_tot <= 0
	confirm_btn.custom_minimum_size = Vector2(148, 36)
	confirm_btn.add_theme_font_size_override("font_size", 15)
	UITheme.style_sw_button(confirm_btn, "cinnabar" if pending_tot > 0 else "normal", 14, 4)
	confirm_btn.pressed.connect(_on_confirm_alloc)
	alloc_actions.add_child(confirm_btn)

	if not _attr_detail_pinned_top and fp > 0:
		_build_inline_attr_detail_card(root, pid, h, raw_p, ctx_base, rates, innate_slots)

	root.add_child(_section_header("武学造诣", 18))
	var martial_box := PanelContainer.new()
	martial_box.add_theme_stylebox_override("panel", _subcard_style())
	root.add_child(martial_box)
	var m_grid := GridContainer.new()
	m_grid.columns = 2
	m_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_grid.add_theme_constant_override("h_separation", 24)
	m_grid.add_theme_constant_override("v_separation", 10)
	martial_box.add_child(m_grid)
	for item_def in [
		["拳掌功夫", "拳掌功夫", 200, UITheme.SW_CINNABAR],
		["指法技巧", "指法", 200, UITheme.SW_BRASS],
		["御剑能力", "剑法", 200, UITheme.SW_INK],
		["耍刀技巧", "刀法", 200, Color("b45848")],
		["特殊兵器", "特殊兵器", 200, Color("5a6f82")],
		["暗器技巧", "暗器", 200, UITheme.SW_CELADON_DEEP],
	]:
		var val := _attr_int(h, str(item_def[1]), _attr_int(h, str(item_def[0]), 0))
		_stat_bar_cell(m_grid, str(item_def[0]), val, int(item_def[2]), item_def[3])

	root.add_child(_section_header("江湖技艺与素养", 18))
	var skill_box := PanelContainer.new()
	skill_box.add_theme_stylebox_override("panel", _subcard_style())
	root.add_child(skill_box)
	var s_grid := GridContainer.new()
	s_grid.columns = 2
	s_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s_grid.add_theme_constant_override("h_separation", 24)
	s_grid.add_theme_constant_override("v_separation", 10)
	skill_box.add_child(s_grid)
	for item_def in [
		["医疗能力", "医术", 200, UITheme.SW_CELADON_DEEP],
		["用毒能力", "毒术", 200, Color("7f6699")],
		["解毒能力", "解毒能力", 200, UITheme.SW_INK_SOFT],
		["抗毒能力", "抗毒能力", 200, Color("4b8b72")],
		["武学常识", "武学常识", 100, UITheme.SW_BRASS],
		["正邪品德", "品德", 100, UITheme.SW_INK],
	]:
		var val := _attr_int(h, str(item_def[1]), _attr_int(h, str(item_def[0]), 0))
		_stat_bar_cell(s_grid, str(item_def[0]), val, int(item_def[2]), item_def[3])

	var rroot := _scroll_box(right_panel, 12, 20)
	rroot.add_child(_section_header("天赋称号与战斗机率", 18))
	var talent_card := PanelContainer.new()
	talent_card.add_theme_stylebox_override("panel", _subcard_style(
		Color(0.80, 0.85, 0.82, 0.94), Color(UITheme.SW_BRASS, 0.48), 12, 10))
	rroot.add_child(talent_card)
	var talent_col := VBoxContainer.new()
	talent_col.add_theme_constant_override("separation", 10)
	talent_card.add_child(talent_col)

	var talent_name: String = ContentDB.get_talent_name(pid, raw_p, ctx_base)
	var title_name: String = ContentDB.get_title_name(pid, raw_p, ctx_base)
	if title_name.is_empty():
		title_name = "—"

	_make_attr_inspect_btn(talent_col, "先天禀赋", talent_name, Color("#165B44"), "talent")
	_make_attr_inspect_btn(talent_col, "江湖称号", title_name, Color("#8A5D12"), "title")

	var rates_l := Label.new()
	rates_l.text = "连击 %d%%  ·  暴击 %d%%  ·  特效 %d%%  ·  暴伤 %d%%" % [
		int(rates.get("combo", 0)), int(rates.get("crit", 0)),
		int(rates.get("fx", 0)), int(rates.get("crit_dmg", 135))]
	rates_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rates_l.add_theme_font_size_override("font_size", 15)
	rates_l.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	talent_col.add_child(rates_l)

	var inspect_hint := Label.new()
	inspect_hint.text = "点按上方「先天禀赋」或「江湖称号」卡片，即可在左栏展开完整详览"
	inspect_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inspect_hint.add_theme_font_size_override("font_size", 14)
	inspect_hint.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	talent_col.add_child(inspect_hint)

	# 6 个先天武学天赋位（天赋外功 1..4 / 天赋内功 / 天赋轻功）
	rroot.add_child(_section_header("先天武学天赋（六脉天赋位）", 18))
	var innate_card := PanelContainer.new()
	innate_card.add_theme_stylebox_override("panel", _subcard_style(
		Color(UITheme.SW_IVORY, 0.94), Color(UITheme.SW_BRASS, 0.44), 12, 12))
	rroot.add_child(innate_card)
	var innate_col := VBoxContainer.new()
	innate_col.add_theme_constant_override("separation", 8)
	innate_card.add_child(innate_col)
	for slot_info in innate_slots:
		_add_innate_martial_row(innate_col, slot_info)

	rroot.add_child(_section_header("身体与修行状态", 18))
	var cond_card := PanelContainer.new()
	cond_card.add_theme_stylebox_override("panel", _subcard_style())
	rroot.add_child(cond_card)
	var cond_col := VBoxContainer.new()
	cond_col.add_theme_constant_override("separation", 10)
	cond_card.add_child(cond_col)
	var ctx_c: EventContext = Game.event_ctx if Game != null else null
	var is_fy_c: bool = ctx_c != null and FangyuanSystemScript.is_fangyuan_unit(_selected_pid, ctx_c.base)
	_kv_row(cond_col, "空窍境界" if is_fy_c else "内力性质",
		FangyuanSystemScript.rank_name(FangyuanSystemScript.current_rank(ctx_c.base)) if is_fy_c else _inner_type_label(h),
		UITheme.SW_INK)
	_kv_row(cond_col, "当前经验", str(_attr_int(h, "经验")), UITheme.SW_BRASS)
	_kv_row(cond_col, "资质", str(_attr_int(h, "资质")), UITheme.SW_INK)
	_stat_bar_cell(cond_col, "受伤程度", _attr_int(h, "受伤程度", 0), 100, UITheme.SW_CINNABAR)
	_stat_bar_cell(cond_col, "中毒程度", _attr_int(h, "中毒程度", 0), 100, Color("7f6699"))

	rroot.add_child(_section_header("状态与抗性", 18))
	var res_card := PanelContainer.new()
	res_card.add_theme_stylebox_override("panel", _subcard_style())
	rroot.add_child(res_card)
	var res_col := VBoxContainer.new()
	res_col.add_theme_constant_override("separation", 10)
	res_card.add_child(res_col)
	if pid != 0 or state == null or state.status_resist.is_empty():
		var none_l := Label.new()
		none_l.text = "当前脉象平和，无异常状态。"
		none_l.add_theme_font_size_override("font_size", 15)
		none_l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		res_col.add_child(none_l)
	else:
		for sr in state.status_resist:
			_resist_bar_row(res_col, String(sr.get("name", "")),
				String(sr.get("text", "0")), float(sr.get("value", 0.0)))

func _make_attr_inspect_btn(parent: Container, key_lbl: String, val_txt: String, val_col: Color, mode: String) -> void:
	var is_sel: bool = (_attr_detail_mode == mode)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 48)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_stylebox_override("normal", UITheme.sw_disc_style(is_sel, false, true))
	btn.add_theme_stylebox_override("hover", UITheme.sw_disc_style(is_sel, true, true))
	btn.add_theme_stylebox_override("pressed", UITheme.sw_disc_style(true, true, true))
	btn.pressed.connect(func():
		_attr_detail_mode = mode
		_attr_detail_pinned_top = true
		_refresh())
	parent.add_child(btn)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -12
	row.offset_top = 4
	row.offset_bottom = -4
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)

	var kl := Label.new()
	kl.text = key_lbl
	kl.add_theme_font_size_override("font_size", 15)
	kl.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	kl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(kl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sp)

	var vl := Label.new()
	vl.text = val_txt
	vl.add_theme_font_size_override("font_size", 16)
	vl.add_theme_color_override("font_color", val_col)
	vl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(vl)

	var arrow := Label.new()
	arrow.text = "●" if is_sel else "›"
	arrow.add_theme_font_size_override("font_size", 15)
	arrow.add_theme_color_override("font_color", UITheme.SW_CINNABAR if is_sel else UITheme.SW_INK_MUTED)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(arrow)
	if MobileUI.active:
		vl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		sp.hide()
		MobileUI.readable(row, MobileUI.size_for(23, 18))

func _add_innate_martial_row(parent: Container, slot_info: Dictionary) -> void:
	var sid: int = int(slot_info.get("skill_id", 0))
	var learned: bool = bool(slot_info.get("learned", false))
	var slot_lbl: String = String(slot_info.get("slot_label", ""))
	var sk_name: String = String(slot_info.get("skill_name", "未设定"))
	var lv_txt: String = String(slot_info.get("level_text", ""))
	var tag: String = String(slot_info.get("tag", ""))

	var row_box := PanelContainer.new()
	row_box.custom_minimum_size = Vector2(0, 46)
	var bg_col: Color = Color(0.78, 0.85, 0.81, 0.95) if learned else (
		Color(UITheme.SW_IVORY_PURE, 0.92) if sid > 0 else Color(UITheme.SW_IVORY, 0.72))
	var bd_col: Color = Color(0.16, 0.54, 0.43, 0.55) if learned else Color(0.769, 0.604, 0.322, 0.36)
	row_box.add_theme_stylebox_override("panel", _subcard_style(bg_col, bd_col, 12, 9))
	parent.add_child(row_box)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row_box.add_child(row)

	var slot_pill := PanelContainer.new()
	var pill_bg: Color = Color(0.74, 0.83, 0.79, 0.92) if tag == "天赋内功" else (
		Color(0.75, 0.82, 0.86, 0.92) if tag == "天赋轻功" else Color(0.87, 0.82, 0.70, 0.92))
	slot_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(pill_bg, Color(0.769, 0.604, 0.322, 0.45), 1, 10, 4))
	row.add_child(slot_pill)
	var sl_l := Label.new()
	sl_l.text = slot_lbl
	sl_l.add_theme_font_size_override("font_size", 13)
	sl_l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	slot_pill.add_child(sl_l)

	var nm_l := Label.new()
	nm_l.text = sk_name
	nm_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm_l.clip_text = true
	nm_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm_l.add_theme_font_size_override("font_size", 16)
	nm_l.add_theme_color_override("font_color", UITheme.SW_INK if sid > 0 else UITheme.SW_INK_MUTED)
	row.add_child(nm_l)

	var status_pill := PanelContainer.new()
	var st_bg: Color = Color(0.14, 0.48, 0.38, 0.92) if learned else (
		Color(0.769, 0.604, 0.322, 0.22) if sid > 0 else Color(0.88, 0.86, 0.82, 0.60))
	var st_bd: Color = Color(0.10, 0.38, 0.30, 0.85) if learned else Color(0.769, 0.604, 0.322, 0.42)
	status_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(st_bg, st_bd, 1, 10, 4))
	row.add_child(status_pill)
	var st_l := Label.new()
	if learned:
		st_l.text = "已习得 · %s" % lv_txt
		st_l.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	elif sid > 0:
		st_l.text = "未习得"
		st_l.add_theme_color_override("font_color", Color("#8A5D12"))
	else:
		st_l.text = "空位"
		st_l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	st_l.add_theme_font_size_override("font_size", 13)
	status_pill.add_child(st_l)

func _build_inline_attr_detail_card(parent: VBoxContainer, pid: int, h: Dictionary, raw_p: Dictionary,
		ctx_base: Dictionary, rates: Dictionary, innate_slots: Array[Dictionary]) -> void:
	var is_title: bool = (_attr_detail_mode == "title")
	var talent_name: String = ContentDB.get_talent_name(pid, raw_p, ctx_base)
	var title_name: String = ContentDB.get_title_name(pid, raw_p, ctx_base)
	if title_name.is_empty():
		title_name = "—"

	parent.add_child(_section_header("天赋与称号详览", 18))
	var card := PanelContainer.new()
	var border_col: Color = UITheme.SW_CINNABAR if _attr_detail_pinned_top else Color(0.769, 0.604, 0.322, 0.56)
	card.add_theme_stylebox_override("panel", _subcard_style(
		Color(UITheme.SW_IVORY_PURE, 0.96), border_col, 18, 16))
	parent.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	card.add_child(col)

	# 顶部切换与分类标签栏
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 10)
	head_row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(head_row)

	var cat_pill := PanelContainer.new()
	cat_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(0.87, 0.82, 0.70, 0.95) if is_title else Color(UITheme.SW_CELADON, 0.72),
		UITheme.SW_BRASS if is_title else Color(0.106, 0.451, 0.337, 0.65), 1, 12, 4))
	head_row.add_child(cat_pill)
	var cat_l := Label.new()
	cat_l.text = "江湖称号 · 名号加持" if is_title else "先天禀赋 · 角色天赋"
	cat_l.add_theme_font_size_override("font_size", 14)
	cat_l.add_theme_color_override("font_color", Color("#8A5D12") if is_title else Color("#165B44"))
	cat_pill.add_child(cat_l)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(sp)

	for m_pair in [["talent", "先天禀赋"], ["title", "江湖称号"]]:
		var m_key: String = String(m_pair[0])
		var m_lbl: String = String(m_pair[1])
		var m_btn := Button.new()
		m_btn.text = m_lbl
		m_btn.custom_minimum_size = Vector2(98, 34)
		m_btn.add_theme_font_size_override("font_size", 14)
		UITheme.style_sw_button(m_btn, "ink" if _attr_detail_mode == m_key else "normal", 10, 4)
		m_btn.pressed.connect(func():
			_attr_detail_mode = m_key
			_attr_detail_pinned_top = true
			_refresh())
		head_row.add_child(m_btn)

	# 完整名称 + 来源说明
	var display_name: String = title_name if is_title else talent_name
	if display_name.is_empty() or display_name == "—":
		display_name = "初出茅庐（尚未显露专属称号）" if is_title else "初出茅庐（无专属先天天赋词条）"
	var name_l := Label.new()
	name_l.text = display_name
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.add_theme_font_size_override("font_size", 25)
	name_l.add_theme_color_override("font_color", UITheme.SW_INK)
	col.add_child(name_l)

	var src_txt: String = _attr_detail_source_text(pid, h, raw_p, ctx_base, is_title)
	var src_l := Label.new()
	src_l.text = src_txt
	src_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	src_l.add_theme_font_size_override("font_size", 14)
	src_l.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	col.add_child(src_l)

	# 手机端与属性栏共用一条滚动轨道，避免两层容器同时抢手势。
	var body_box := PanelContainer.new()
	body_box.add_theme_stylebox_override("panel", _subcard_style(
		UITheme.SW_IVORY, Color(0.769, 0.604, 0.322, 0.30), 16, 14))
	col.add_child(body_box)

	var body_host: Container = body_box
	if not MobileUI.active:
		var body_scroll := ScrollContainer.new()
		body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_scroll.custom_minimum_size = Vector2(0, 240)
		body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		body_box.add_child(body_scroll)
		body_host = body_scroll

	var body_pad := MarginContainer.new()
	body_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_pad.add_theme_constant_override("margin_right", 8)
	body_pad.add_theme_constant_override("margin_top", 2)
	body_pad.add_theme_constant_override("margin_bottom", 4)
	body_host.add_child(body_pad)

	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.selection_enabled = not MobileUI.active
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE if MobileUI.active else Control.MOUSE_FILTER_PASS
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.add_theme_color_override("default_color", UITheme.SW_INK)
	rtl.add_theme_font_size_override("normal_font_size", 18)
	rtl.add_theme_font_size_override("bold_font_size", 19)
	rtl.add_theme_constant_override("line_separation", 7)
	var font: Font = UITheme.load_font()
	if font != null:
		rtl.add_theme_font_override("normal_font", font)
		rtl.add_theme_font_override("bold_font", font)
	rtl.text = _build_inline_attr_bbcode(pid, raw_p, ctx_base, rates, innate_slots, talent_name, title_name, is_title)
	if MobileUI.active:
		rtl.add_theme_font_size_override("normal_font_size", MobileUI.size_for(28, 21))
		rtl.add_theme_font_size_override("bold_font_size", MobileUI.size_for(29, 22))
	body_pad.add_child(rtl)

func _attr_detail_source_text(pid: int, h: Dictionary, raw_p: Dictionary, ctx_base: Dictionary, is_title: bool) -> String:
	var cname: String = ContentDB.display(h.get("name", "侠客"))
	var awk: int = int(raw_p.get("个人觉醒", 0))
	if is_title:
		if pid == 0 and int(ctx_base.get("标准", 0)) > 0:
			return "来源：六如觉醒称号（觉醒后激活）" if int(raw_p.get("六如觉醒", 0)) > 0 else "来源：江湖历程称号（%s · 标准开局）" % cname
		if pid == 0 and int(ctx_base.get("特殊", 0)) > 0:
			return "来源：特殊开局称号（%s）" % cname
		if awk > 0:
			return "来源：角色觉醒名号（%s · 觉醒第 %d 阶）" % [cname, awk]
		return "来源：人物江湖外号（%s）" % cname
	else:
		var bz: int = int(ctx_base.get("标准", 0))
		if pid == 0 and bz > 0:
			return "来源：开局流派先天禀赋（%s · 天赋线 #%d）" % [cname, bz]
		if pid == 0 and int(ctx_base.get("畅想", -1)) > 0:
			return "来源：畅想人物专属天赋（%s）" % cname
		if awk > 0:
			return "来源：角色觉醒天赋（%s · 觉醒第 %d 阶）" % [cname, awk]
		return "来源：人物先天禀赋（%s）" % cname

func _build_inline_attr_bbcode(pid: int, raw_p: Dictionary, ctx_base: Dictionary, rates: Dictionary,
		innate_slots: Array[Dictionary], talent_name: String, title_name: String, is_title: bool) -> String:
	var raw_lines_v: Variant = ContentDB.get_talent_desc_lines(pid, raw_p, ctx_base)
	var raw_lines: Array = raw_lines_v as Array if raw_lines_v is Array else []
	var sections: Array = []
	var cur_sec: Array = []
	for lv in raw_lines:
		var s: String = String(lv)
		if s == "Ｎ" or s.strip_edges().is_empty():
			if not cur_sec.is_empty():
				sections.append(cur_sec)
				cur_sec = []
		else:
			cur_sec.append(s)
	if not cur_sec.is_empty():
		sections.append(cur_sec)

	var target_key: String = title_name if is_title else talent_name
	var primary_secs: Array = []
	var other_secs: Array = []
	for sec_v in sections:
		var sec: Array = sec_v as Array
		var head_s: String = String(sec[0]) if not sec.is_empty() else ""
		if not target_key.is_empty() and target_key != "—" and head_s.contains(target_key):
			primary_secs.append(sec)
		else:
			other_secs.append(sec)

	var blocks: PackedStringArray = PackedStringArray()
	if not primary_secs.is_empty():
		for sec_v in primary_secs:
			blocks.append(TalentDetailPopupScript._lua_lines_to_bbcode(sec_v as Array))
	elif not is_title and not sections.is_empty():
		# 天赋页默认展示全部有效词条
		for sec_v in sections:
			blocks.append(TalentDetailPopupScript._lua_lines_to_bbcode(sec_v as Array))
	else:
		# 称号无独立 tfjs 段落时，生成清晰的属性/历程加成说明
		if is_title:
			var rep_v: int = int(raw_p.get("声望", 0))
			var moral_v: int = int(raw_p.get("品德", 50))
			var lr_awk: int = int(raw_p.get("六如觉醒", 0))
			blocks.append("[color=#9C6E19][b]【名号与气运加成】[/b][/color]\n当前声望 %d · 正邪品德 %d · 战斗二级机率：连击 %d%% / 暴击 %d%% / 特效 %d%% / 暴伤 %d%%" % [
				rep_v, moral_v, int(rates.get("combo", 0)), int(rates.get("crit", 0)),
				int(rates.get("fx", 0)), int(rates.get("crit_dmg", 135))])
			if pid == 0 and int(ctx_base.get("标准", 0)) > 0:
				if lr_awk > 0:
					blocks.append("[color=#1B7356]六如觉醒已启：[/color]可配合「风林火山功」触发觉醒加成。")
				else:
					blocks.append("[color=#60787B]江湖历程提示：[/color]随剧情推进达成觉醒或取得七本天书后，名号与绝学可进一步蜕变。")

	# 先天武学天赋摘要
	var active_innate: PackedStringArray = PackedStringArray()
	for slot_info in innate_slots:
		var sid: int = int(slot_info.get("skill_id", 0))
		if sid <= 0:
			continue
		var sk_nm: String = String(slot_info.get("skill_name", ""))
		var learned: bool = bool(slot_info.get("learned", false))
		var st_str: String = ("已习得·" + String(slot_info.get("level_text", ""))) if learned else "未习得"
		active_innate.append("%s：%s（%s）" % [String(slot_info.get("slot_label", "")), sk_nm, st_str])
	if not active_innate.is_empty():
		blocks.append("[color=#1C6A96][b]【先天武学天赋】[/b][/color]\n%s" % "  ·  ".join(active_innate))

	var ext_traits: PackedStringArray = PackedStringArray()
	if int(raw_p.get("左右互搏", 0)) == 1:
		ext_traits.append("左右互搏（双倍出招）")
	var wx_val: int = int(raw_p.get("武学常识", 0))
	if wx_val > 0:
		ext_traits.append("武学常识 %d" % wx_val)
	var pd_val: int = int(raw_p.get("攻击带毒", 0))
	if pd_val > 0:
		ext_traits.append("攻击带毒 +%d" % pd_val)
	if not ext_traits.is_empty():
		blocks.append("[color=#1B7356][b]【战斗特性】[/b][/color] %s" % "  ·  ".join(ext_traits))

	if not primary_secs.is_empty() and not other_secs.is_empty():
		blocks.append("[color=#60787B][b]【兼修特性与江湖际遇】[/b][/color]")
		for sec_v in other_secs:
			blocks.append(TalentDetailPopupScript._lua_lines_to_bbcode(sec_v as Array))
	elif is_title and primary_secs.is_empty() and not sections.is_empty():
		blocks.append("[color=#60787B][b]【关联天赋机制】[/b][/color]")
		for sec_v in sections:
			blocks.append(TalentDetailPopupScript._lua_lines_to_bbcode(sec_v as Array))

	if blocks.is_empty():
		return "[color=#60787B]当前人物暂无额外机制说明。[/color]"
	return "\n\n".join(blocks)

func _reset_pending_alloc() -> void:
	for k in _pending_alloc.keys():
		_pending_alloc[k] = 0

func _pending_alloc_total() -> int:
	var tot: int = 0
	for k in _pending_alloc.keys():
		tot += int(_pending_alloc.get(k, 0))
	return tot

func _clamp_pending_alloc(fp: int, triple: Array) -> void:
	var base: Dictionary = Game.event_ctx.base if Game != null and Game.event_ctx != null else {}
	var caps: Dictionary = {
		"攻击力": maxi(0, BattleRules.get_attrib_max_limit({}, "攻击力", _selected_pid, 0, base) - int(triple[0])),
		"防御力": maxi(0, BattleRules.get_attrib_max_limit({}, "防御力", _selected_pid, 0, base) - int(triple[1])),
		"轻功": maxi(0, BattleRules.get_attrib_max_limit({}, "轻功", _selected_pid, 0, base) - int(triple[2])),
	}
	var rem: int = maxi(0, fp)
	for k in ["攻击力", "防御力", "轻功"]:
		var cur_p: int = clampi(int(_pending_alloc.get(k, 0)), 0, mini(rem, int(caps.get(k, 0))))
		_pending_alloc[k] = cur_p
		rem -= cur_p

func _on_stage_alloc(attr_key: String, delta: int) -> void:
	var h: Dictionary = _hero()
	var fp: int = int(h.get("free_points", 0))
	var triple: Array = _attr_triple(h)
	var cur_val: int = 0
	match attr_key:
		"攻击力": cur_val = int(triple[0])
		"防御力": cur_val = int(triple[1])
		"轻功": cur_val = int(triple[2])
		_: return
	var cur_pend: int = int(_pending_alloc.get(attr_key, 0))
	var rem: int = maxi(0, fp - _pending_alloc_total())
	if delta > 0:
		var base: Dictionary = Game.event_ctx.base if Game != null and Game.event_ctx != null else {}
		var cap_add: int = maxi(0, BattleRules.get_attrib_max_limit({}, attr_key, _selected_pid, 0, base) - (cur_val + cur_pend))
		var add_amt: int = mini(mini(delta, rem), cap_add)
		if add_amt > 0:
			_pending_alloc[attr_key] = cur_pend + add_amt
	elif delta < 0:
		var sub_amt: int = mini(-delta, cur_pend)
		if sub_amt > 0:
			_pending_alloc[attr_key] = cur_pend - sub_amt
	_refresh()

func _on_undo_alloc() -> void:
	_reset_pending_alloc()
	_refresh()

func _on_confirm_alloc() -> void:
	if Game == null or Game.event_ctx == null:
		return
	var any_ok: bool = false
	for attr_key in ["攻击力", "防御力", "轻功"]:
		var amt: int = int(_pending_alloc.get(attr_key, 0))
		if amt > 0:
			var res: Dictionary = BattleRules.allocate_free_point(Game.event_ctx, _selected_pid, attr_key, amt)
			if bool(res.get("ok", false)):
				any_ok = true
	_reset_pending_alloc()
	if any_ok or true:
		_refresh()

func _open_talent_popup() -> void:
	if _talent_popup == null:
		return
	_ensure_valid_selected_pid()
	var h: Dictionary = _hero()
	var pdict: Dictionary = _raw_person_dict(_selected_pid, h)
	var ctx_base: Dictionary = Game.event_ctx.base if (Game != null and Game.event_ctx != null) else {}
	var rates: Dictionary = BattleRules.calc_secondary_rates(pdict)
	_talent_popup.call("open_person", _selected_pid, pdict, ctx_base, rates)

func _raw_person_dict(pid: int, h_fallback: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx != null and ctx.persons.has(pid):
		var src: Dictionary = ctx.persons[pid] as Dictionary
		out = src.duplicate(true)
	var jy_v: Variant = h_fallback.get("jy", {})
	if jy_v is Dictionary:
		var jy: Dictionary = jy_v as Dictionary
		for jk in ["天赋外功1", "天赋外功2", "天赋外功3", "天赋外功4", "天赋内功", "天赋轻功",
				"左右互搏", "武学常识", "声望", "个人觉醒", "六如觉醒", "主运内功", "主运轻功"]:
			if not out.has(jk) and jy.has(jk):
				out[jk] = jy[jk]
		for slot_i in range(1, 13):
			var wk: String = "武功%d" % slot_i
			var lk: String = "武功等级%d" % slot_i
			if not out.has(wk) and jy.has(wk):
				out[wk] = jy[wk]
			if not out.has(lk) and jy.has(lk):
				out[lk] = jy[lk]
	var triple: Array = _attr_triple(h_fallback)
	if not out.has("姓名"):
		out["姓名"] = String(h_fallback.get("name", "侠客"))
	if not out.has("头像代号"):
		out["头像代号"] = int(String(h_fallback.get("head_id", "0"))) if String(h_fallback.get("head_id", "0")).is_valid_int() else 0
	if not out.has("等级"):
		out["等级"] = _hero_level(h_fallback)
	if not out.has("生命"):
		out["生命"] = _attr_int(h_fallback, "生命", 100)
	if not out.has("生命最大值"):
		out["生命最大值"] = maxi(1, _attr_int(h_fallback, "生命最大值", 100))
	if not out.has("内力"):
		out["内力"] = _attr_int(h_fallback, "内力", 100)
	if not out.has("内力最大值"):
		out["内力最大值"] = maxi(1, _attr_int(h_fallback, "内力最大值", 100))
	if not out.has("资质"):
		out["资质"] = _attr_int(h_fallback, "资质", 50)
	if not out.has("攻击力"):
		out["攻击力"] = int(triple[0])
	if not out.has("防御力"):
		out["防御力"] = int(triple[1])
	if not out.has("轻功"):
		out["轻功"] = int(triple[2])
	out["is_party"] = true
	return out

func _innate_martial_slots(h: Dictionary, raw_p: Dictionary) -> Array[Dictionary]:
	var learned_lv_by_id: Dictionary = {}
	var sk_list_v: Variant = h.get("skills", [])
	if sk_list_v is Array:
		for sk_v in (sk_list_v as Array):
			if not (sk_v is Dictionary):
				continue
			var sk: Dictionary = sk_v as Dictionary
			var sid_i: int = int(sk.get("id", 0))
			if sid_i <= 0:
				continue
			var lv_i: int = BattleRules.skill_level_of(int(sk.get("raw_level", 0))) if sk.has("raw_level") else clampi(int(sk.get("level", 1)), 1, 11)
			learned_lv_by_id[sid_i] = lv_i
	for slot_i in range(1, 13):
		var wgid: int = int(raw_p.get("武功%d" % slot_i, 0))
		if wgid > 0 and not learned_lv_by_id.has(wgid):
			var raw_lv: int = int(raw_p.get("武功等级%d" % slot_i, 0))
			learned_lv_by_id[wgid] = BattleRules.skill_level_of(raw_lv)

	var jy_fb: Dictionary = h.get("jy", {}) as Dictionary if h.get("jy", null) is Dictionary else {}
	var defs: Array = [
		["天赋外功1", "天赋外功一", "天赋外功"],
		["天赋外功2", "天赋外功二", "天赋外功"],
		["天赋外功3", "天赋外功三", "天赋外功"],
		["天赋外功4", "天赋外功四", "天赋外功"],
		["天赋内功", "天赋内功", "天赋内功"],
		["天赋轻功", "天赋轻功", "天赋轻功"],
	]
	var out: Array[Dictionary] = []
	for d_v in defs:
		var d: Array = d_v as Array
		var key: String = String(d[0])
		var slot_label: String = String(d[1])
		var tag: String = String(d[2])
		var wgid: int = int(raw_p.get(key, jy_fb.get(key, 0)))
		var sk_name: String = "未设定"
		if wgid > 0:
			var sk_base: Dictionary = ContentDB.get_skill(str(wgid))
			sk_name = ContentDB.display(sk_base.get("name", "武功#%d" % wgid)) if not sk_base.is_empty() else "武功#%d" % wgid
		var is_learned: bool = wgid > 0 and learned_lv_by_id.has(wgid)
		var lv_val: int = int(learned_lv_by_id.get(wgid, 0)) if is_learned else 0
		var lv_text: String = ("极" if lv_val >= 11 else "第%d重" % lv_val) if is_learned else ""
		out.append({
			"key": key,
			"slot_label": slot_label,
			"tag": tag,
			"skill_id": wgid,
			"skill_name": sk_name,
			"learned": is_learned,
			"level": lv_val,
			"level_text": lv_text,
		})
	return out

# ---------------- 3. 经脉轨武功页 + 演武阵 ----------------

func _populate_kungfu() -> void:
	var h: Dictionary = _hero()
	var pid: int = _selected_pid
	var raw_p: Dictionary = _raw_person_dict(pid, h)
	var innate_slots: Array[Dictionary] = _innate_martial_slots(h, raw_p)
	var innate_tag_by_id: Dictionary = {}
	for slot_info in innate_slots:
		var isid: int = int(slot_info.get("skill_id", 0))
		if isid > 0:
			var sid_s: String = str(isid)
			if not innate_tag_by_id.has(sid_s):
				innate_tag_by_id[sid_s] = String(slot_info.get("tag", ""))

	var joined: Array = []
	var skills_v: Variant = h.get("skills", [])
	var skills_arr: Array = skills_v as Array if skills_v is Array else []
	for sk_v in skills_arr:
		if not (sk_v is Dictionary):
			continue
		var sk: Dictionary = sk_v as Dictionary
		var sid: String = str(sk.get("id", ""))
		var base: Dictionary = ContentDB.get_skill(sid)
		var lvl: int = BattleRules.skill_level_of(int(sk.get("raw_level", 0))) if sk.has("raw_level") else clampi(int(sk.get("level", 1)), 1, 11)
		if base.is_empty():
			base = {"id": sid, "name": sid, "kind": "", "power": 0, "icon": "", "desc": ""}
		joined.append({"id": sid, "base": base, "level": lvl})

	var selected_entry: Dictionary = {}
	for it in joined:
		if String(it["id"]) == _selected_skill_id:
			selected_entry = it
			break
	if selected_entry.is_empty() and not joined.is_empty():
		selected_entry = joined[0]
		_selected_skill_id = String(selected_entry["id"])

	var body := HBoxContainer.new()
	body.set_anchors_preset(Control.PRESET_FULL_RECT)
	body.add_theme_constant_override("separation", 18)
	_main_area.add_child(body)

	# 左侧：经脉轨已学武功列表
	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(440, 0)
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_theme_stylebox_override("panel", _card_style())
	body.add_child(left_panel)

	var lroot := _scroll_box(left_panel, 10)
	var train_tid := int(h.get("train_item_id", -1))
	if train_tid >= 0:
		var t_base := ContentDB.get_item(str(train_tid))
		var t_name := String(t_base.get("name", "秘籍#%d" % train_tid))
		var t_pts := int(h.get("train_points", 0))
		var t_need := 0
		var tjy: Variant = t_base.get("jy", {})
		if tjy is Dictionary:
			t_need = int((tjy as Dictionary).get("需经验", 0))
		var banner := PanelContainer.new()
		banner.add_theme_stylebox_override("panel", _subcard_style(Color(0.77, 0.84, 0.80, 0.94), UITheme.SW_BRASS, 12, 10))
		lroot.add_child(banner)
		var b_row := HBoxContainer.new()
		b_row.add_theme_constant_override("separation", 10)
		banner.add_child(b_row)
		b_row.add_child(_framed_icon(str(train_tid), Vector2(44, 44)))
		var b_col := VBoxContainer.new()
		b_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b_row.add_child(b_col)
		var bt := Label.new()
		bt.text = "正在修炼：%s" % t_name
		bt.add_theme_font_size_override("font_size", 15)
		bt.add_theme_color_override("font_color", UITheme.SW_INK)
		b_col.add_child(bt)
		var bp := Label.new()
		bp.text = "修炼点数：%d / %d" % [t_pts, t_need] if t_need > 0 else "当前修炼点数：%d" % t_pts
		bp.add_theme_font_size_override("font_size", 14)
		bp.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
		b_col.add_child(bp)

	lroot.add_child(_section_header("周天经脉 · 所习武学（%d）" % joined.size(), 18))
	if joined.is_empty():
		var empty_sk := Label.new()
		empty_sk.text = "尚未习得任何武功，可先在行囊百宝中研习秘籍。"
		empty_sk.add_theme_font_size_override("font_size", 15)
		empty_sk.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		lroot.add_child(empty_sk)
	else:
		for idx_i in joined.size():
			var ent: Dictionary = joined[idx_i] as Dictionary
			var itag: String = String(innate_tag_by_id.get(String(ent["id"]), ""))
			_kungfu_card(lroot, ent, idx_i, itag)

	# 右侧：大字号对比主舞台 + 施展范围格 + 实时演武阵
	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", _card_style())
	body.add_child(right_panel)

	var rroot := _scroll_box(right_panel, 14, 16)
	if selected_entry.is_empty():
		var hint := Label.new()
		hint.text = "点击左侧任意已修武功查看招式威力、真气消耗、施展范围与实时演武。"
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_font_size_override("font_size", 15)
		hint.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		rroot.add_child(hint)
		return

	var base: Dictionary = selected_entry["base"] as Dictionary
	var sel_sid: String = String(selected_entry["id"])
	var sel_innate_tag: String = String(innate_tag_by_id.get(sel_sid, ""))
	var lvl: int = clampi(int(selected_entry["level"]), 1, 11)
	if _preview_skill_level < 1 or _preview_skill_level > 11:
		_preview_skill_level = lvl
	var preview_lvl: int = clampi(_preview_skill_level, 1, 11)
	var kind_txt: String = _skill_kind_label(base)
	var rank_char: String = "极" if preview_lvl >= 11 else "%d" % preview_lvl

	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 14)
	head_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rroot.add_child(head_row)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(48, 48)
	seal.add_theme_stylebox_override("panel", UITheme.sw_card_style(UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 1, 6, 6, 12, 3))
	head_row.add_child(seal)
	var seal_l := Label.new()
	seal_l.text = rank_char
	seal_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_l.add_theme_font_size_override("font_size", 24)
	seal_l.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(seal_l)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(title_col)
	var title_top := HBoxContainer.new()
	title_top.add_theme_constant_override("separation", 10)
	title_top.alignment = BoxContainer.ALIGNMENT_BEGIN
	title_col.add_child(title_top)
	var sk_title := Label.new()
	sk_title.text = ContentDB.display(base.get("name", "—"))
	sk_title.add_theme_font_size_override("font_size", 30)
	sk_title.add_theme_color_override("font_color", UITheme.SW_INK)
	title_top.add_child(sk_title)
	if not sel_innate_tag.is_empty():
		var t_pill := _make_innate_pill(sel_innate_tag)
		t_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_top.add_child(t_pill)

	var sk_sub := Label.new()
	var learned_tag: String = "极境" if lvl >= 11 else "第 %d 重" % lvl
	var prev_tag: String = "极境" if preview_lvl >= 11 else "第 %d 重" % preview_lvl
	if preview_lvl == lvl:
		sk_sub.text = "%s · 已修%s（共 10 重 · 极）" % [kind_txt, learned_tag]
	else:
		sk_sub.text = "%s · 推演%s（已修%s）" % [kind_txt, prev_tag, learned_tag]
	sk_sub.add_theme_font_size_override("font_size", 14)
	sk_sub.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	title_col.add_child(sk_sub)

	var demo_btn := Button.new()
	demo_btn.text = "演武试招 ✦"
	demo_btn.custom_minimum_size = Vector2(118, 38)
	UITheme.style_sw_button(demo_btn, "ink", 14, 6)
	head_row.add_child(demo_btn)

	# 1重 ~ 10重 ~ 极(11) 境界推演选择条
	var realm_flow := HFlowContainer.new()
	realm_flow.add_theme_constant_override("h_separation", 6)
	realm_flow.add_theme_constant_override("v_separation", 6)
	rroot.add_child(realm_flow)
	var realm_lbl := Label.new()
	realm_lbl.text = "境界推演："
	realm_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	realm_lbl.custom_minimum_size = Vector2(0, 30)
	realm_lbl.add_theme_font_size_override("font_size", 14)
	realm_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	realm_flow.add_child(realm_lbl)
	for lv_i in range(1, 12):
		var p_btn := Button.new()
		var p_txt: String = "极" if lv_i >= 11 else "%d重" % lv_i
		if lv_i == lvl:
			p_txt = p_txt + "·修"
		p_btn.text = p_txt
		p_btn.custom_minimum_size = Vector2(52, 32)
		p_btn.add_theme_font_size_override("font_size", 13)
		var is_p_sel: bool = (lv_i == preview_lvl)
		UITheme.style_sw_button(p_btn, "cinnabar" if is_p_sel else ("celadon" if lv_i == lvl else "normal"), 8, 3)
		p_btn.pressed.connect(func():
			_preview_skill_level = lv_i
			_auto_play_skill_fx = true
			_refresh())
		realm_flow.add_child(p_btn)

	# 巨字号数值对比区（随推演境界实时变化）
	var prof_prev: Dictionary = _skill_range_profile(base, preview_lvl)
	var pwr: int = _skill_power(base, preview_lvl)
	var mp_cost: int = _skill_mp_cost(base)
	var move_r: int = int(prof_prev.get("cast_range", 1))
	var aoe_r: int = int(prof_prev.get("aoe_range", 0))
	var shape_txt: String = _skill_range_shape_for_level(base, preview_lvl)
	var metric_row := HBoxContainer.new()
	metric_row.add_theme_constant_override("separation", 30)
	rroot.add_child(metric_row)
	_big_metric_block(metric_row, "招式威力", str(pwr), UITheme.SW_INK, 44)
	_big_metric_block(metric_row, "极境耗内", str(mp_cost), UITheme.SW_INK_SOFT, 36)
	_big_metric_block(metric_row, "选点 / 杀伤", "%d / %d" % [move_r, aoe_r], UITheme.SW_CELADON_DEEP, 28)
	_big_metric_block(metric_row, "招式范围", shape_txt, UITheme.SW_CINNABAR, 24)

	var desc_box := PanelContainer.new()
	desc_box.add_theme_stylebox_override("panel", _subcard_style(UITheme.SW_IVORY, Color(0.769, 0.604, 0.322, 0.28), 14, 10))
	rroot.add_child(desc_box)
	var desc_l := Label.new()
	var d_txt := ContentDB.display(base.get("desc", ""))
	desc_l.text = d_txt if not d_txt.is_empty() else "行气周天，招随意发。"
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_l.add_theme_font_size_override("font_size", 15)
	desc_l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	desc_box.add_child(desc_l)

	# 下方：动态施展范围示意图（支持当前境界 vs 极(满) 并排对比） + 实时演武阵
	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 20)
	bottom_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rroot.add_child(bottom_row)

	var range_card := PanelContainer.new()
	range_card.add_theme_stylebox_override("panel", _subcard_style())
	bottom_row.add_child(range_card)
	var range_col := VBoxContainer.new()
	range_col.add_theme_constant_override("separation", 8)
	range_col.alignment = BoxContainer.ALIGNMENT_CENTER
	range_card.add_child(range_col)

	var range_hdr := HBoxContainer.new()
	range_hdr.add_theme_constant_override("separation", 8)
	range_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	range_col.add_child(range_hdr)
	var rl := Label.new()
	rl.text = "施展范围：%s（%d / %d）" % [shape_txt, move_r, aoe_r]
	rl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rl.add_theme_font_size_override("font_size", 14)
	rl.add_theme_color_override("font_color", UITheme.SW_INK)
	range_hdr.add_child(rl)
	var cmp_btn := Button.new()
	cmp_btn.text = "单图放大" if _range_compare_mode else "对比极境"
	cmp_btn.custom_minimum_size = Vector2(88, 30)
	cmp_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(cmp_btn, "celadon" if _range_compare_mode else "normal", 8, 2)
	cmp_btn.pressed.connect(func():
		_range_compare_mode = not _range_compare_mode
		_refresh())
	range_hdr.add_child(cmp_btn)

	if _range_compare_mode:
		var grids_row := HBoxContainer.new()
		grids_row.add_theme_constant_override("separation", 14)
		grids_row.alignment = BoxContainer.ALIGNMENT_CENTER
		range_col.add_child(grids_row)

		var prev_box := _build_range_grid_cell(base, preview_lvl, "推演 · %s" % prev_tag, Vector2(168, 168))
		grids_row.add_child(prev_box)

		var ji_box := _build_range_grid_cell(base, 11, "极(满) · 满级", Vector2(168, 168))
		grids_row.add_child(ji_box)
	else:
		var single_box := _build_range_grid_cell(base, preview_lvl, "%s（%s）" % [prev_tag, shape_txt], Vector2(224, 224))
		range_col.add_child(single_box)

	var legend_l := Label.new()
	legend_l.text = "墨点为自身 · 青色可选 · 红色为示例杀伤范围"
	legend_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	legend_l.add_theme_font_size_override("font_size", 13)
	legend_l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	range_col.add_child(legend_l)

	var m1: int = _skill_move_range(base, 1)
	var a1: int = _skill_aoe_range(base, 1)
	var p1: int = _skill_power(base, 1)
	var m11: int = _skill_move_range(base, 11)
	var a11: int = _skill_aoe_range(base, 11)
	var p11: int = _skill_power(base, 11)
	var ji_cnt: int = _skill_aoe_cell_count(base, 11)
	var cur_cnt: int = _skill_aoe_cell_count(base, preview_lvl)
	var grows_range: bool = (m11 > m1) or (a11 > a1) or (ji_cnt > cur_cnt)
	var prog_note := Label.new()
	prog_note.text = "1重 %d/%d(威%d) → 推演 %d/%d(威%d) → 极 %d/%d(威%d · %d格) · %s" % [
		m1, a1, p1, move_r, aoe_r, pwr, m11, a11, p11, ji_cnt,
		"高重/极境范围拓展" if grows_range else "以各重演示为准"]
	prog_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prog_note.custom_minimum_size = Vector2(360 if _range_compare_mode else 290, 0)
	prog_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prog_note.add_theme_font_size_override("font_size", 13)
	prog_note.add_theme_color_override("font_color", UITheme.SW_CINNABAR if grows_range else UITheme.SW_INK_SOFT)
	range_col.add_child(prog_note)

	var arena_wrap := VBoxContainer.new()
	arena_wrap.add_theme_constant_override("separation", 6)
	arena_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_row.add_child(arena_wrap)
	var fight_arena := HeroFightPreview.new()
	fight_arena.circle_arena = true
	fight_arena.custom_minimum_size = Vector2(220 if _range_compare_mode else 248, 220 if _range_compare_mode else 248)
	fight_arena.set_hero_fight(str(h.get("head_id", "0")))
	var eid: String = str(base.get("effect_id", ""))
	fight_arena.set_skill_style(raw_p, ContentDB.get_role(str(pid)).get("jy", {}), base)
	fight_arena.set_effect(eid, _auto_play_skill_fx, false)
	_auto_play_skill_fx = false
	arena_wrap.add_child(fight_arena)
	demo_btn.pressed.connect(func(): fight_arena.play_demo(true))
	var arena_cap := Label.new()
	if _debug_tabs_enabled():
		arena_cap.text = "实时演武阵（点击切招式 · 特效 #%s）" % (eid if not eid.is_empty() else "无")
	else:
		arena_cap.text = "实时演武阵（点按演示，切换朝向）"
	arena_cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	arena_cap.add_theme_font_size_override("font_size", 13)
	arena_cap.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	arena_wrap.add_child(arena_cap)

func _build_range_grid_cell(base: Dictionary, lv: int, cap_txt: String, grid_px: Vector2) -> VBoxContainer:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER

	var cap := Label.new()
	var cnt: int = _skill_aoe_cell_count(base, lv)
	cap.text = "%s（%d 格）" % [cap_txt, cnt]
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_font_size_override("font_size", 13)
	cap.add_theme_color_override("font_color", UITheme.SW_CINNABAR if lv >= 11 else UITheme.SW_INK_SOFT)
	vb.add_child(cap)

	var prof: Dictionary = _skill_range_profile(base, lv)
	var rgrid := SkillRangeMiniGrid.new()
	rgrid.custom_minimum_size = grid_px
	rgrid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rgrid.skill_dict = base
	rgrid.display_lv = clampi(lv, 1, 11)
	rgrid.profile = prof
	vb.add_child(rgrid)
	return vb

func _make_innate_pill(innate_tag: String) -> PanelContainer:
	var pill := PanelContainer.new()
	var bg: Color = Color(0.74, 0.83, 0.79, 0.96) if innate_tag == "天赋内功" else (
		Color(0.75, 0.82, 0.86, 0.96) if innate_tag == "天赋轻功" else Color(0.87, 0.82, 0.70, 0.98))
	var bd: Color = Color("#1B7356") if innate_tag == "天赋内功" else (
		Color("#1C6A96") if innate_tag == "天赋轻功" else UITheme.SW_BRASS)
	var fc: Color = Color("#165B44") if innate_tag == "天赋内功" else (
		Color("#1C6A96") if innate_tag == "天赋轻功" else Color("#8A5D12"))
	pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(bg, bd, 1, 10, 3))
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = innate_tag
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", fc)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(l)
	return pill

func _big_metric_block(parent: Container, title_txt: String, val_txt: String, col: Color, fsize: int) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	parent.add_child(vb)
	var t := Label.new()
	t.text = title_txt
	t.add_theme_font_size_override("font_size", 14)
	t.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	vb.add_child(t)
	var v := Label.new()
	v.text = val_txt
	v.add_theme_font_size_override("font_size", fsize)
	v.add_theme_color_override("font_color", col)
	vb.add_child(v)

# ---------------- 4. 青瓷百宝匣包裹页 ----------------

func _populate_bag() -> void:
	var all_entries := _bag_entries()
	var filtered: Array = []
	for entry in all_entries:
		if _matches_bag_filter(entry, _bag_filter):
			filtered.append(entry)

	if _selected_bag_id >= 0 and _entry_by_id(filtered, _selected_bag_id).is_empty():
		_selected_bag_id = -1
	if _selected_bag_id < 0 and not filtered.is_empty():
		_selected_bag_id = int(filtered[0].get("thing_id", -1))

	var body := HBoxContainer.new()
	body.set_anchors_preset(Control.PRESET_FULL_RECT)
	body.add_theme_constant_override("separation", 18)
	_main_area.add_child(body)

	var left_panel := PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_theme_stylebox_override("panel", _card_style())
	body.add_child(left_panel)

	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(390, 0)
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", _card_style())
	body.add_child(right_panel)

	var root := _scroll_box(left_panel, 12)
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 8)
	head_row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(head_row)

	var gold_v := Game.event_ctx.gold if Game != null and Game.event_ctx != null else 0
	head_row.add_child(_section_header("青瓷百宝匣（%d / %d） · 银两 %d" % [filtered.size(), all_entries.size(), gold_v], 18))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(sp)

	for f_def in BAG_FILTERS:
		var f_key: String = str(f_def["key"])
		var f_btn := Button.new()
		f_btn.text = str(f_def["label"])
		f_btn.custom_minimum_size = Vector2(64, 34)
		f_btn.add_theme_font_size_override("font_size", 13)
		_style_button(f_btn, _bag_filter == f_key, false)
		f_btn.pressed.connect(func():
			_bag_filter = f_key
			_bag_notice = ""
			_refresh())
		head_row.add_child(f_btn)

	if filtered.is_empty():
		var empty_l := Label.new()
		empty_l.text = "当前分类下没有物品。"
		empty_l.add_theme_font_size_override("font_size", 15)
		empty_l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		root.add_child(empty_l)
	else:
		var grid := GridContainer.new()
		grid.columns = 4 if MobileUI.active and MobileUI.phone else 5
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 12)
		root.add_child(grid)
		for entry in filtered:
			_bag_slot(grid, entry)

	var rroot := _scroll_box(right_panel, 14, 16)
	rroot.add_child(_section_header("物品鉴赏与使用", 18))
	var sel: Dictionary = _entry_by_id(filtered, _selected_bag_id)
	if sel.is_empty():
		var hint := Label.new()
		hint.text = "点击左侧任意青瓷圆盘查看详情并使用。"
		hint.add_theme_font_size_override("font_size", 15)
		hint.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		rroot.add_child(hint)
	else:
		var sub_txt := "%s · 持有 %d" % [_item_category_label(sel), int(sel.get("count", 0))]
		_detail_block(rroot, ContentDB.display(sel.get("name", "—")),
			ContentDB.display(sel.get("desc", "")), sub_txt, _icon_id(sel), sel.get("stat", []))
		var use_btn := Button.new()
		use_btn.text = _use_button_label(sel)
		use_btn.custom_minimum_size = Vector2(0, 44)
		use_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		use_btn.add_theme_font_size_override("font_size", 16)
		_style_button(use_btn, true, false)
		use_btn.pressed.connect(_on_use_selected)
		rroot.add_child(use_btn)
	if not _bag_notice.is_empty():
		rroot.add_child(_notice_box(_bag_notice))

# ---------------- 调试页签（仅 --debug 显示） ----------------

func _make_two_pane_debug() -> Array:
	var body := HBoxContainer.new()
	body.set_anchors_preset(Control.PRESET_FULL_RECT)
	body.add_theme_constant_override("separation", 16)
	_main_area.add_child(body)
	var mid := PanelContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.add_theme_stylebox_override("panel", _card_style())
	body.add_child(mid)
	var rgt := PanelContainer.new()
	rgt.custom_minimum_size = Vector2(440, 0)
	rgt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rgt.add_theme_stylebox_override("panel", _card_style())
	body.add_child(rgt)
	return [mid, rgt]

func _populate_story() -> void:
	var panes := _make_two_pane_debug()
	var root := _scroll_box(panes[0], 12)
	var scripts := ContentDB.get_script_entries()
	var stories := ContentDB.get_stories()

	root.add_child(_section_header("事件脚本（%d）" % scripts.size(), 18))
	for e in scripts:
		_skill_row(root, ContentDB.display(e.get("id", "")),
			ContentDB.display(e.get("variant", e.get("trigger", ""))),
			ContentDB.script_first_line(e), "")

	root.add_child(_section_header("故事文本（%d）" % stories.size(), 18))
	for e in stories:
		_skill_row(root, ContentDB.display(e.get("id", "")),
			ContentDB.display(e.get("kind", "")),
			_story_first_line(e), "")

	var rroot := _scroll_box(panes[1], 12, 20)
	rroot.add_child(_section_header("脚本/文本详情", 18))
	var first: Dictionary = scripts[0] if not scripts.is_empty() else (stories[0] if not stories.is_empty() else {})
	if not first.is_empty():
		_detail_block(rroot, ContentDB.display(first.get("id", "—")),
			_entry_body(first),
			ContentDB.display(first.get("variant", first.get("kind", ""))), "")

func _story_first_line(e: Dictionary) -> String:
	var t := String(e.get("text", "")).replace("\r", "")
	var lines := t.split("\n")
	return lines[0].strip_edges() if not lines.is_empty() else ""

func _entry_body(e: Dictionary) -> String:
	if e.has("lines"):
		var out: PackedStringArray = []
		var lines: Array = e.get("lines", [])
		for i in mini(6, lines.size()):
			out.append(String(lines[i].get("text", "")))
		return "\n".join(out)
	return String(e.get("text", "")).replace("\r", "")

const BEAT_CATS := [
	{"key": "all", "label": "全部"},
	{"key": "contains_battle", "label": "战斗"},
	{"key": "contains_achievement", "label": "成就"},
	{"key": "contains_system_ui", "label": "系统UI"},
	{"key": "contains_named_item_role_skill", "label": "人物/物品/武功"},
	{"key": "contains_desc", "label": "描述"},
]

func _populate_beats() -> void:
	var panes := _make_two_pane_debug()
	var root := _scroll_box(panes[0], 12)
	var filter_row := HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 16)
	root.add_child(filter_row)

	var conf_l := Label.new()
	conf_l.text = "置信度"
	conf_l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	filter_row.add_child(conf_l)
	_filter_conf = OptionButton.new()
	_filter_conf.add_item("全部", 0)
	_filter_conf.add_item("中", 1)
	_filter_conf.add_item("低", 2)
	_filter_conf.select(0)
	_filter_conf.item_selected.connect(func(_idx: int): _refresh_beat_list(root))
	filter_row.add_child(_filter_conf)

	var cat_l := Label.new()
	cat_l.text = "类别"
	cat_l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	filter_row.add_child(cat_l)
	_filter_cat = OptionButton.new()
	for i in BEAT_CATS.size():
		_filter_cat.add_item(BEAT_CATS[i].label, i)
	_filter_cat.select(0)
	_filter_cat.item_selected.connect(func(_idx: int): _refresh_beat_list(root))
	filter_row.add_child(_filter_cat)

	var list_scroll := ScrollContainer.new()
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(list_scroll)
	_beat_list = VBoxContainer.new()
	_beat_list.add_theme_constant_override("separation", 6)
	_beat_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.add_child(_beat_list)

	var rroot := _scroll_box(panes[1], 10, 20)
	_beat_detail = VBoxContainer.new()
	_beat_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_beat_detail.add_theme_constant_override("separation", 10)
	rroot.add_child(_beat_detail)

	_refresh_beat_list(root)
	var beats := ContentDB.get_beats()
	if not beats.is_empty():
		_selected_beat = beats[0]
	_refresh_beat_detail()

func _refresh_beat_list(_root: VBoxContainer) -> void:
	if _beat_list == null:
		return
	for c in _beat_list.get_children():
		c.queue_free()
	var conf_sel := _filter_conf.selected
	var cat_sel := _filter_cat.selected
	var cat_key: String = BEAT_CATS[cat_sel].key
	for beat in ContentDB.get_beats():
		var conf := String(beat.get("confidence", ""))
		if conf_sel == 1 and conf != "medium":
			continue
		if conf_sel == 2 and conf != "low":
			continue
		if cat_key != "all" and not _beat_flag(beat, cat_key):
			continue
		var role := String(beat.get("role", ""))
		var func_name := String(beat.get("func", ""))
		var row := Button.new()
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.custom_minimum_size = Vector2(0, 40)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.text = "%s　%s　%d 行 · %s" % [func_name, role, int(beat.get("line_count", 0)), conf]
		row.pressed.connect(func():
			_selected_beat = beat
			_refresh_beat_detail())
		_beat_list.add_child(row)

func _beat_flag(beat: Dictionary, key: String) -> bool:
	var v: Variant = beat.get("flags", {}).get(key, 0)
	if v is bool:
		return v
	return int(v) != 0

func _refresh_beat_detail() -> void:
	if _beat_detail == null:
		return
	for c in _beat_detail.get_children():
		c.queue_free()
	if _selected_beat.is_empty():
		var hint := Label.new()
		hint.text = "从左侧选择一个片段查看对白。"
		hint.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		_beat_detail.add_child(hint)
		return
	var head := Label.new()
	head.text = "%s（%s）· %s" % [
		String(_selected_beat.get("func", "")), String(_selected_beat.get("proto", "")),
		String(_selected_beat.get("role", ""))]
	head.add_theme_font_size_override("font_size", 18)
	head.add_theme_color_override("font_color", UITheme.SW_INK)
	_beat_detail.add_child(head)
	for line in _selected_beat.get("lines", []):
		var box := PanelContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_theme_stylebox_override("panel", _subcard_style())
		_beat_detail.add_child(box)
		var text := RichTextLabel.new()
		text.bbcode_enabled = true
		text.fit_content = true
		text.scroll_active = false
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_theme_font_size_override("normal_font_size", 15)
		text.add_theme_color_override("default_color", UITheme.SW_INK)
		text.text = DialogueTextParser.to_bbcode(String(line.get("text", "")), "", true)
		box.add_child(text)

# ---------------- 主角数据 ----------------

func _hero() -> Dictionary:
	_ensure_valid_selected_pid()
	var pid: int = _selected_pid
	var h: Dictionary = ContentDB.get_hero() if pid == 0 else ContentDB.get_role(str(pid))
	if h.is_empty():
		h = ContentDB.get_role("0")
	var out: Dictionary = h.duplicate(true)
	out["pid"] = pid
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx != null and ctx.persons.has(pid):
		var p: Dictionary = ctx.persons[pid] as Dictionary
		if p.has("姓名") and not String(p["姓名"]).is_empty():
			out["name"] = String(p["姓名"])
		if p.has("等级"):
			out["level"] = int(p["等级"])
		if p.has("头像代号"):
			out["head_id"] = str(int(p["头像代号"]))
		if p.has("性别"):
			out["sex_label"] = "女" if int(p["性别"]) == 1 else "男"
		var resolved_title: String = ContentDB.get_title_name(pid, p, ctx.base)
		if not resolved_title.is_empty():
			out["title"] = resolved_title
		elif p.has("外号") and not String(p["外号"]).is_empty():
			out["title"] = String(p["外号"])
		var attrs_v: Variant = out.get("attrs", {})
		var attrs: Dictionary = (attrs_v as Dictionary).duplicate(true) if attrs_v is Dictionary else {}
		for k in ["生命", "生命最大值", "内力", "内力最大值", "体力", "经验", "资质", "品德",
				"内力性质", "受伤程度", "中毒程度",
				"拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器", "暗器技巧",
				"医疗能力", "用毒能力", "解毒能力", "抗毒能力", "武学常识"]:
			if p.has(k):
				attrs[k] = int(p[k])
		if p.has("指法技巧"):
			attrs["指法"] = int(p["指法技巧"])
		if p.has("御剑能力"):
			attrs["剑法"] = int(p["御剑能力"])
		if p.has("耍刀技巧"):
			attrs["刀法"] = int(p["耍刀技巧"])
		if p.has("医疗能力"):
			attrs["医术"] = int(p["医疗能力"])
		if p.has("用毒能力"):
			attrs["毒术"] = int(p["用毒能力"])
		if p.has("暗器技巧"):
			attrs["暗器"] = int(p["暗器技巧"])
		if p.has("攻击力") or p.has("防御力") or p.has("轻功"):
			attrs["攻防轻"] = [int(p.get("攻击力", 0)), int(p.get("防御力", 0)), int(p.get("轻功", 0))]
		out["attrs"] = attrs
		var live_skills: Array = []
		for i in range(1, 13):
			var wgid: int = int(p.get("武功%d" % i, 0))
			if wgid <= 0:
				continue
			var lv_raw: int = int(p.get("武功等级%d" % i, 0))
			var lv_disp: int = BattleRules.skill_level_of(lv_raw)
			live_skills.append({"id": str(wgid), "level": lv_disp, "raw_level": lv_raw})
		out["skills"] = live_skills
		out["train_item_id"] = int(p.get("修炼物品", -1))
		out["train_points"] = int(p.get("修炼点数", p.get("物品修炼点数", 0)))
		out["weapon_id"] = int(p.get("武器", -1))
		out["offhand_id"] = int(p.get("副手", -1))
		out["armor_id"] = int(p.get("防具", -1))
		out["aux_id"] = int(p.get("辅助装备", -1))
		out["free_points"] = int(p.get("自由属性点", 0))
	return out

func _hero_level(h: Dictionary) -> int:
	return int(h.get("level", 1))

func _inner_type_label(h: Dictionary) -> String:
	var t := _attr_int(h, "内力性质", 2)
	if t == 0:
		return "阴性"
	if t == 1:
		return "阳性"
	return "调和"

func _live_equipped_slots(h: Dictionary) -> Array:
	return [
		{"slot": "武器", "thing_id": int(h.get("weapon_id", -1))},
		{"slot": "副手", "thing_id": int(h.get("offhand_id", -1))},
		{"slot": "防具", "thing_id": int(h.get("armor_id", -1))},
		{"slot": "辅助", "thing_id": int(h.get("aux_id", -1))},
	]

func _find_equip_item(tid: int, live_slots: Array, bag_equips: Array) -> Dictionary:
	if tid < 0:
		return {}
	var in_bag := _entry_by_id(bag_equips, tid)
	if not in_bag.is_empty():
		return in_bag
	for s in live_slots:
		if int(s.get("thing_id", -1)) == tid:
			return _bag_entry(tid, 1)
	return {}

func _attr_int(h: Dictionary, key: String, default: int = 0) -> int:
	var attrs: Dictionary = h.get("attrs", {})
	var v: Variant = attrs.get(key, default)
	if v is Array:
		return int(v[0]) if not (v as Array).is_empty() else default
	if v == null:
		return default
	return int(v)

func _attr_triple(h: Dictionary) -> Array:
	var attrs: Dictionary = h.get("attrs", {})
	var arr: Variant = attrs.get("攻防轻", [])
	var atk := 0
	var def := 0
	var agi := 0
	if arr is Array and (arr as Array).size() >= 3:
		atk = int((arr as Array)[0])
		def = int((arr as Array)[1])
		agi = int((arr as Array)[2])
	return [atk, def, agi]

func _inventory_entry(inv: Dictionary) -> Dictionary:
	var iid := str(inv.get("id", ""))
	var base := ContentDB.get_item(iid)
	if base.is_empty():
		base = {"id": iid, "icon": iid, "name": String(inv.get("name", iid)),
			"desc": "", "kind": "", "stat": []}
	var entry := base.duplicate(true)
	entry["name"] = inv.get("name", base.get("name", iid))
	entry["count"] = inv.get("count", 1)
	entry["icon"] = iid
	return entry

func _skill_power(base: Dictionary, lvl: int) -> int:
	var ctx: EventContext = Game.event_ctx
	if ctx == null:
		return BattleRules.skill_power_of(base, clampi(lvl, 1, 11))
	var props: Dictionary = ctx.persons.get(_selected_pid, {})
	if props.is_empty():
		return BattleRules.skill_power_of(base, clampi(lvl, 1, 11))
	var sid := int(base.get("id", 0))
	var raw_level := 990 if lvl >= 11 else (lvl - 1) * 100
	if lvl >= 11:
		for slot in range(1, 13):
			if int(props.get("武功%d" % slot, 0)) == sid:
				raw_level = maxi(raw_level, int(props.get("武功等级%d" % slot, 0)))
				break
	var actor := {"person_id": _selected_pid, "raw_props": props, "is_party": true}
	return BattleRules.resolved_skill_power(actor, base, clampi(lvl, 1, 11), ctx.base,
		{"battle": false, "preview": true, "raw_kungfulv": raw_level,
		"reputation_625": int(ctx.person(625).get("声望", 0))})

func _skill_mp_cost(base: Dictionary) -> int:
	var ctx: EventContext = Game.event_ctx
	return BattleRules.listed_skill_mp(base, _selected_pid, ctx.base if ctx != null else {})

func _skill_kind_label(base: Dictionary) -> String:
	var jy: Variant = base.get("jy", {})
	if jy is Dictionary and (jy as Dictionary).has("武功类型"):
		var t := int((jy as Dictionary).get("武功类型", 0))
		if WUGONG_TYPE_NAMES.has(t):
			return String(WUGONG_TYPE_NAMES[t])
	var k := ContentDB.display(base.get("kind", ""))
	return k if not k.is_empty() and k != "—" else "武学"

func _skill_range_profile(base: Dictionary, lvl: int) -> Dictionary:
	var ctx: EventContext = Game.event_ctx
	var props: Dictionary = ctx.persons.get(_selected_pid, {}) if ctx != null else {}
	var u := {"person_id":_selected_pid, "raw_props":props, "skill_level":lvl, "is_party":true}
	if int(base.get("id", 0)) == 67:
		for slot in range(1, 13):
			if int(props.get("武功%d" % slot, 0)) == 67:
				u["skill_raw_level"] = int(props.get("武功等级%d" % slot, 0))
				break
	var opts := BattleRules.range_options(u, base, ctx.base if ctx != null else {})
	return BattleRules.calc_skill_range_profile(base, lvl, opts)

func _skill_range_shape(base: Dictionary) -> String:
	var jy: Variant = base.get("jy", {})
	if jy is Dictionary and (jy as Dictionary).has("攻击范围"):
		var r := int((jy as Dictionary).get("攻击范围", 0))
		return String(ATTACK_RANGE_NAMES.get(r, "点攻"))
	return "点攻"

func _skill_range_shape_for_level(base: Dictionary, lvl: int) -> String:
	var prof: Dictionary = _skill_range_profile(base, lvl)
	var aoe_shape: String = String(prof.get("aoe_shape", ""))
	match aoe_shape:
		"mi":
			return "米字面攻"
		"sword":
			return "剑形" if int(prof.b) > 0 else "直线"
		"blade":
			return "刀形"
		"fan":
			return "扇形"
		"rect":
			return "方阵"
		"grid":
			return "田字"
		"wide_cross":
			return "宽十字"
		"moving_cross":
			return "变距井字"
		"diagonal_grid":
			return "田字加斜线"
		"double_cross":
			return "井字"
		"spiral":
			return "回旋"
		"nine":
			return "九剑米字"
		"cross":
			return "十字"
		"diamond":
			return "面攻"
		"single":
			return "点攻"
	var rk: int = int(prof.get("kind", 0))
	return String(ATTACK_RANGE_NAMES.get(rk, _skill_range_shape(base)))

func _skill_aoe_cell_count(base: Dictionary, lvl: int) -> int:
	var prof := _skill_range_profile(base, lvl)
	var center := Vector2i(32, 32)
	var aim := center + Vector2i.RIGHT if prof.directional else center
	return BattleRules.range_cells(center, aim, prof, 64).size()

func _skill_move_range(base: Dictionary, lvl: int) -> int:
	var prof: Dictionary = _skill_range_profile(base, lvl)
	return maxi(0, int(prof.get("cast_range", 1)))

func _skill_aoe_range(base: Dictionary, lvl: int) -> int:
	var prof: Dictionary = _skill_range_profile(base, lvl)
	return maxi(0, int(prof.get("aoe_range", 0)))

# ---------------- 子构件 ----------------

func _scroll_box(panel: PanelContainer, separation: int = 12, bottom_pad: int = 8) -> VBoxContainer:
	for c in panel.get_children():
		c.queue_free()
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_right", MobileUI.size_for(32, 24) if MobileUI.active else 6)
	pad.add_theme_constant_override("margin_bottom", bottom_pad)
	scroll.add_child(pad)
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", separation)
	pad.add_child(vbox)
	return vbox

func _section_header(text: String, font_size: int = 18) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(4, float(font_size) + 2.0)
	bar.color = UITheme.SW_BRASS
	row.add_child(bar)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", UITheme.SW_INK)
	row.add_child(l)
	return row

func _kungfu_card(parent: Container, entry: Dictionary, _idx_i: int, innate_tag: String = "") -> void:
	var sid: String = String(entry["id"])
	var base: Dictionary = entry["base"]
	var lvl: int = clampi(int(entry["level"]), 1, 11)
	var is_sel: bool = sid == _selected_skill_id

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, MobileUI.size_for(96, 84) if MobileUI.active else 74)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_stylebox_override("normal", UITheme.sw_disc_style(is_sel, false, true))
	btn.add_theme_stylebox_override("hover", UITheme.sw_disc_style(is_sel, true, true))
	btn.add_theme_stylebox_override("pressed", UITheme.sw_disc_style(true, true, true))
	btn.pressed.connect(func():
		_selected_skill_id = sid
		_preview_skill_level = clampi(lvl, 1, 11)
		_auto_play_skill_fx = true
		_refresh())
	parent.add_child(btn)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 12
	row.offset_right = -12
	row.offset_top = 8
	row.offset_bottom = -8
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)

	var ic := _framed_icon(_icon_id(base), Vector2(46, 46))
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(ic)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var nm := Label.new()
	nm.text = ContentDB.display(base.get("name", sid))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.add_theme_font_size_override("font_size", MobileUI.size_for(23, 20) if MobileUI.active else 16)
	nm.add_theme_color_override("font_color", UITheme.SW_INK)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(nm)
	if not innate_tag.is_empty():
		var ipill := _make_innate_pill(innate_tag)
		top.add_child(ipill)
	var lv_l := Label.new()
	lv_l.text = "极" if lvl >= 11 else "第%d重" % lvl
	lv_l.add_theme_font_size_override("font_size", MobileUI.size_for(20, 18) if MobileUI.active else 14)
	lv_l.add_theme_color_override("font_color", UITheme.SW_CINNABAR if lvl >= 11 else UITheme.SW_BRASS)
	lv_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(lv_l)

	var meta := Label.new()
	meta.text = "%s · 威力 %d · 极境耗内 %d" % [_skill_kind_label(base), _skill_power(base, lvl), _skill_mp_cost(base)]
	meta.clip_text = MobileUI.active
	meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if MobileUI.active else TextServer.OVERRUN_NO_TRIMMING
	meta.add_theme_font_size_override("font_size", MobileUI.size_for(19, 17) if MobileUI.active else 13)
	meta.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(meta)

func _stat_bar_cell(parent: Container, label: String, value: int, max_v: int, color: Color) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(row)

	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(88, 0)
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", UITheme.SW_INK)
	row.add_child(l)

	var bar := ProgressBar.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size = Vector2(96, 10)
	bar.max_value = max(max_v, 1)
	bar.value = clampi(value, 0, max(max_v, 1))
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", _bar_bg_style())
	bar.add_theme_stylebox_override("fill", _bar_fill_style(color))
	row.add_child(bar)

	var v := Label.new()
	v.text = str(value)
	v.custom_minimum_size = Vector2(48, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_theme_font_size_override("font_size", 16)
	v.add_theme_color_override("font_color", UITheme.SW_INK)
	row.add_child(v)

func _resist_bar_row(parent: Container, label: String, text_val: String, ratio: float) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(row)

	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(92, 0)
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", UITheme.SW_INK)
	row.add_child(l)

	var bar := ProgressBar.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size = Vector2(120, 10)
	bar.max_value = 1.0
	bar.value = clampf(ratio, 0.0, 1.0)
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", _bar_bg_style())
	bar.add_theme_stylebox_override("fill", _bar_fill_style(UITheme.SW_CELADON_DEEP))
	row.add_child(bar)

	var v := Label.new()
	v.text = text_val
	v.custom_minimum_size = Vector2(58, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_theme_font_size_override("font_size", 15)
	v.add_theme_color_override("font_color", UITheme.SW_INK)
	row.add_child(v)

func _kv_row(parent: Container, k: String, v: String, val_color: Color) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)
	var kl := Label.new()
	kl.text = k
	kl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kl.add_theme_font_size_override("font_size", 15)
	kl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	row.add_child(kl)
	var vl := Label.new()
	vl.text = v
	vl.add_theme_font_size_override("font_size", 16)
	vl.add_theme_color_override("font_color", val_color)
	row.add_child(vl)

func _skill_row(parent: VBoxContainer, item_name: String, kind: String, desc: String, icon_id: String) -> void:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", _subcard_style())
	parent.add_child(box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	box.add_child(row)
	if icon_id != "":
		row.add_child(_icon_rect(icon_id, Vector2(48, 48)))
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var nm := Label.new()
	nm.text = item_name
	nm.add_theme_font_size_override("font_size", 15)
	nm.add_theme_color_override("font_color", UITheme.SW_INK)
	col.add_child(nm)
	var kd := Label.new()
	kd.text = kind
	kd.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	kd.add_theme_font_size_override("font_size", 12)
	col.add_child(kd)
	var ds := Label.new()
	ds.text = desc
	ds.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	ds.add_theme_font_size_override("font_size", 13)
	col.add_child(ds)

func _bag_slot(parent: GridContainer, item: Dictionary) -> void:
	var tid := int(item.get("thing_id", -1))
	var is_sel := tid == _selected_bag_id
	var box := Button.new()
	box.custom_minimum_size = Vector2(114, 114)
	if MobileUI.active:
		box.custom_minimum_size.y = MobileUI.size_for(140, 124)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_stylebox_override("normal", UITheme.sw_disc_style(is_sel, false, true))
	box.add_theme_stylebox_override("hover", UITheme.sw_disc_style(is_sel, true, true))
	box.add_theme_stylebox_override("pressed", UITheme.sw_disc_style(true, true, true))
	box.pressed.connect(func():
		_selected_bag_id = tid
		_bag_notice = ""
		_refresh())
	parent.add_child(box)

	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 6
	vb.offset_right = -6
	vb.offset_top = 8
	vb.offset_bottom = -6
	vb.add_theme_constant_override("separation", 5)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(vb)

	var icon_wrap := Control.new()
	icon_wrap.custom_minimum_size = Vector2(68, 68)
	icon_wrap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(icon_wrap)

	var icon_bg := PanelContainer.new()
	icon_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	icon_bg.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(0.81, 0.85, 0.82, 0.95), Color(UITheme.SW_BRASS, 0.45), 1, 5, 5))
	icon_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_wrap.add_child(icon_bg)

	var icon := _icon_rect(_icon_id(item), Vector2(52, 52))
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_bg.add_child(icon)

	var raw_count: Variant = item.get("count", 1)
	var cnt_text := "—" if ContentDB.is_todo(raw_count) else "×%d" % int(raw_count)
	var badge := PanelContainer.new()
	badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	badge.grow_vertical = Control.GROW_DIRECTION_BEGIN
	badge.offset_right = -2
	badge.offset_bottom = -2
	badge.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		UITheme.SW_CINNABAR if is_sel else UITheme.SW_INK, UITheme.SW_BRASS_LIGHT, 1, 5, 1))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_wrap.add_child(badge)

	var cnt := Label.new()
	cnt.text = cnt_text
	cnt.add_theme_font_size_override("font_size", MobileUI.size_for(21, 17) if MobileUI.active else 11)
	cnt.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	cnt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(cnt)

	var nm := Label.new()
	nm.text = ContentDB.display(item.get("name", ""))
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.add_theme_font_size_override("font_size", MobileUI.size_for(21, 17) if MobileUI.active else 13)
	nm.add_theme_color_override("font_color", UITheme.SW_CINNABAR if is_sel else UITheme.SW_INK)
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(nm)

# ---------------- 包裹数据源与操作 ----------------

func _bag_entries() -> Array:
	var out: Array = []
	var ctx: EventContext = Game.event_ctx if Game != null else null
	if ctx != null:
		for i in range(1, EventContext.MY_THING_NUM + 1):
			var tid := ctx.bag_id_at(i)
			if tid < 0:
				continue
			out.append(_bag_entry(tid, ctx.bag_count_at(i)))
		return out
	for inv in ContentDB.get_inventory():
		var e := _inventory_entry(inv)
		var raw := str(inv.get("id", ""))
		e["thing_id"] = int(raw) if raw.is_valid_int() else -1
		out.append(e)
	return out

func _bag_entry(thing_id: int, count: int) -> Dictionary:
	var iid := str(thing_id)
	var base := ContentDB.get_item(iid)
	if base.is_empty():
		base = {"id": iid, "icon": iid, "name": "物品#%d" % thing_id, "desc": "", "kind": "", "stat": []}
	var entry := base.duplicate(true)
	entry["icon"] = iid
	entry["count"] = count
	entry["thing_id"] = thing_id
	return entry

func _entry_by_id(entries: Array, thing_id: int) -> Dictionary:
	for e in entries:
		if e is Dictionary and int((e as Dictionary).get("thing_id", -1)) == thing_id:
			return e
	return {}

func _item_type_int(entry: Dictionary) -> int:
	if entry.has("kind_raw"):
		return int(entry.get("kind_raw", -1))
	var jy: Variant = entry.get("jy", {})
	if jy is Dictionary and (jy as Dictionary).has("类型"):
		return int((jy as Dictionary).get("类型", -1))
	return -1

func _is_equip_entry(entry: Dictionary) -> bool:
	var t := _item_type_int(entry)
	if t >= 0:
		return t == 1
	return _is_equip_kind(String(entry.get("kind", "")))

func _matches_bag_filter(entry: Dictionary, f_key: String) -> bool:
	if f_key == "all":
		return true
	var t := _item_type_int(entry)
	var kind_s := String(entry.get("kind", ""))
	match f_key:
		"book":
			return t == 2 or kind_s.contains("秘籍")
		"pill":
			return t == 3 or kind_s.contains("丹药")
		"equip":
			return t == 1 or _is_equip_kind(kind_s)
		"misc":
			return t == 0 or t == 4 or (t < 0 and not kind_s.contains("秘籍") and not kind_s.contains("丹药") and not _is_equip_kind(kind_s))
	return true

func _item_category_label(entry: Dictionary) -> String:
	var t := _item_type_int(entry)
	match t:
		0: return "剧情 / 杂物"
		1: return _equip_sub_label(entry)
		2: return "武功秘籍"
		3: return "丹药灵珍"
		4: return "暗器"
	var k := ContentDB.display(entry.get("kind", ""))
	return k if not k.is_empty() and k != "—" else "物品"

func _equip_sub_label(entry: Dictionary) -> String:
	var jy: Variant = entry.get("jy", {})
	if jy is Dictionary and (jy as Dictionary).has("装备类型"):
		var et := int((jy as Dictionary).get("装备类型", -1))
		if et == 0:
			return "兵器"
		if et == 1:
			return "防具"
		if et == 2:
			return "辅助装备"
	return "装备"

func _use_button_label(entry: Dictionary) -> String:
	var t := _item_type_int(entry)
	if t == 1:
		return "装备"
	if t == 2:
		return "修炼 / 研习"
	if t == 3:
		return "服用"
	return "使用"

func _stat_summary(entry: Dictionary) -> String:
	var stats: Variant = entry.get("stat", [])
	if stats is Array and not (stats as Array).is_empty():
		var parts: PackedStringArray = []
		for i in mini(2, (stats as Array).size()):
			parts.append(str((stats as Array)[i]))
		return " · ".join(parts)
	return "暂无附加属性"

func _on_use_selected() -> void:
	if _selected_bag_id < 0:
		return
	var gp: Variant = Game.event_gameplay if Game != null else null
	if gp == null or not gp.has_method("run_use_thing"):
		_bag_notice = "当前场景没有事件接入层，无法使用物品"
		_refresh()
		return
	hide()
	var res_v: Variant = await gp.run_use_thing(_selected_bag_id)
	if not is_inside_tree():
		return
	var res: Dictionary = res_v if res_v is Dictionary else {
		"ok": false, "message": "使用物品时内部出错（没有返回结果），未执行"}
	if not String(res.get("terminal", "")).is_empty():
		return
	_bag_notice = _use_result_text(res)
	show()
	_refresh()

func _on_equip_selected() -> void:
	if _selected_equip_id < 0:
		return
	var gp: Variant = Game.event_gameplay if Game != null else null
	if gp == null or not gp.has_method("run_use_thing"):
		_equip_notice = "当前场景没有事件接入层，无法装备物品"
		_refresh()
		return
	hide()
	var res_v: Variant = await gp.run_use_thing(_selected_equip_id)
	if not is_inside_tree():
		return
	var res: Dictionary = res_v if res_v is Dictionary else {
		"ok": false, "message": "装备物品时内部出错（没有返回结果），未执行"}
	if not String(res.get("terminal", "")).is_empty():
		return
	_equip_notice = _use_result_text(res)
	show()
	_refresh()

func _use_result_text(res: Dictionary) -> String:
	var detail := String(res.get("detail", ""))
	var note := String(res.get("note", ""))
	if bool(res.get("ok", false)):
		return detail if note.is_empty() else "%s\n%s" % [detail, note]
	var msg := String(res.get("message", ""))
	if msg.is_empty():
		msg = note
	return "未执行：%s" % msg

func _is_equip_kind(kind: String) -> bool:
	return kind.contains("装备") or kind in ["刀锋", "剑谱", "拳经", "奇门", "心法"]

func _icon_id(entry: Dictionary) -> String:
	return String(entry.get("icon", ""))

func _framed_icon(icon_id: String, icon_size: Vector2) -> PanelContainer:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = icon_size + Vector2(10, 10)
	frame.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(0.81, 0.85, 0.82, 0.95), Color(UITheme.SW_BRASS, 0.48), 1, 5, 5))
	var ic := _icon_rect(icon_id, icon_size)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(ic)
	return frame

func _detail_block(parent: VBoxContainer, item_name: String, desc: String, sub: String,
		icon_id: String = "", stats: Array = []) -> void:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(head)

	if icon_id != "":
		head.add_child(_framed_icon(icon_id, Vector2(72, 72)))
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	head.add_child(col)

	var nm := Label.new()
	nm.text = item_name
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm.add_theme_font_size_override("font_size", 20)
	nm.add_theme_color_override("font_color", UITheme.SW_INK)
	col.add_child(nm)

	if not sub.is_empty():
		var sb := Label.new()
		sb.text = sub
		sb.add_theme_font_size_override("font_size", 13)
		sb.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
		col.add_child(sb)

	if not stats.is_empty():
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 8)
		flow.add_theme_constant_override("v_separation", 6)
		parent.add_child(flow)
		for st in stats:
			var chip := PanelContainer.new()
			chip.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_CELADON_MIST, UITheme.SW_BRASS, 1, 10, 3))
			flow.add_child(chip)
			var stl := Label.new()
			stl.text = str(st)
			stl.add_theme_font_size_override("font_size", 12)
			stl.add_theme_color_override("font_color", UITheme.SW_INK)
			chip.add_child(stl)

	var desc_box := PanelContainer.new()
	desc_box.add_theme_stylebox_override("panel", _subcard_style(UITheme.SW_IVORY, Color(0.769, 0.604, 0.322, 0.28), 12, 10))
	parent.add_child(desc_box)
	var ds := Label.new()
	ds.text = desc if not desc.is_empty() else "暂无说明。"
	ds.add_theme_font_size_override("font_size", 14)
	ds.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	ds.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_box.add_child(ds)

func _notice_box(msg: String) -> PanelContainer:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", _subcard_style(Color(0.89, 0.81, 0.78, 0.96), UITheme.SW_CINNABAR, 12, 10))
	var note := Label.new()
	note.text = msg
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	box.add_child(note)
	return box

func _icon_rect(icon_id: String, icon_size: Vector2) -> TextureRect:
	var tr := TextureRect.new()
	tr.custom_minimum_size = icon_size
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if icon_id != "":
		var tex := AssetLoader.load_texture("items/thing/%s.png" % icon_id)
		if tex:
			tr.texture = tex
			return tr
	tr.modulate = UITheme.SW_CELADON_DEEP
	return tr

func _stat_first(item: Dictionary) -> String:
	var stat: Array = item.get("stat", [])
	return stat[0] if not stat.is_empty() else "—"
