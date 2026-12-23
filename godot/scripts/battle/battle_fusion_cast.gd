extends RefCounted
## 施招爆幕展示层（宋瓷青墨·鎏金卷轴风格 + 全人物自适应 1:1 等比头像裁切）。
##
## 统一承载普通出招（NORMAL）、加力/特效/普通合击（STRONG）与宗师绝技/传奇合击（MASTER）：
## - 始终避让右上角 ATB 时序条（y=8..148）与右下状态卡，无遮挡。
## - 所有人物头像均通过透明边距检测 + 上半头肩质心定位 + 严格 1:1 源/目标等比裁切渲染，
##   彻底消除拉伸压缩、构图偏移、透明抠图与暗底头像风格割裂的问题。

enum Mode { NORMAL, STRONG, MASTER }

var active_mode: int = Mode.NORMAL
var _active := false
var _portrait: Texture2D
var _portrait_meta: Dictionary = {}
var _partner_portrait: Texture2D
var _partner_meta: Dictionary = {}
var _raw_lines: PackedStringArray = []
var _released := false
var _styled := false
var _layout_size := Vector2.ZERO
var _title_font: Font
var _cue_fonts: Array[Font] = []
var _rows: Array[Dictionary] = []

var _layout_width := 620.0
var _layout_height := 118.0
var _text_width := 540.0
var _top := 156.0
var _band_top := 156.0
var _band_height := 118.0
var _center_x_local := 310.0
var _title_y := 14.0
var _divider_y := 66.0
var _portrait_size := 124.0
var _portrait_rect := Rect2()
var _partner_rect := Rect2()
var _title_color := UITheme.SW_IVORY_PURE

## 头像分析缓存（按 Texture2D 实例缓存，避免重复读写 Image 与缩放）
static var _portrait_cache: Dictionary = {}

func start(mode: int, portrait: Texture2D, lines: Array, partner_portrait: Texture2D = null) -> void:
	active_mode = clampi(mode, Mode.NORMAL, Mode.MASTER)
	_active = true
	_released = false
	_styled = false
	_layout_size = Vector2.ZERO
	_raw_lines.clear()
	for slot in 4:
		_raw_lines.append(String(lines[slot]) if slot < lines.size() else "")
	_portrait = null
	_portrait_meta = {}
	_partner_portrait = null
	_partner_meta = {}
	if active_mode != Mode.NORMAL and portrait != null:
		_portrait_meta = _prepare_portrait(portrait)
		_portrait = _portrait_meta.get("tex", portrait) as Texture2D
		if partner_portrait != null:
			_partner_meta = _prepare_portrait(partner_portrait)
			_partner_portrait = _partner_meta.get("tex", partner_portrait) as Texture2D
	if active_mode == Mode.MASTER and _portrait == null:
		active_mode = Mode.STRONG

func clear() -> void:
	_active = false
	active_mode = Mode.NORMAL
	_portrait = null
	_portrait_meta = {}
	_partner_portrait = null
	_partner_meta = {}
	_raw_lines.clear()
	_rows.clear()
	_released = false
	_styled = false
	_layout_size = Vector2.ZERO

func portrait_available() -> bool:
	return _active and _portrait != null

func has_partner_portrait() -> bool:
	return _active and _partner_portrait != null

## 分析单张头像并生成 1:1 严格等比裁切框 + 高清平滑纹理（静态缓存，零运行时卡顿）
static func _prepare_portrait(tex: Texture2D) -> Dictionary:
	if tex == null:
		return {}
	var key := tex.get_instance_id()
	if _portrait_cache.has(key):
		return _portrait_cache[key]
	var orig_size := tex.get_size()
	var w := int(orig_size.x)
	var h := int(orig_size.y)
	var fallback := {"tex": tex, "src": Rect2(0.0, 0.0, maxf(1.0, float(w)), maxf(1.0, float(h))), "cutout": false}
	if w <= 0 or h <= 0:
		return fallback
	var img := tex.get_image()
	if img == null or img.is_empty():
		_portrait_cache[key] = fallback
		return fallback

	# 1) 区分「透明抠图（如 176×176）」与「实底方图（如 512×512）」
	var corner_alpha := 0.0
	var corners := [
		Vector2i(0, 0), Vector2i(w - 1, 0),
		Vector2i(0, h - 1), Vector2i(w - 1, h - 1),
		Vector2i(w / 2, 0), Vector2i(0, h / 2), Vector2i(w - 1, h / 2)
	]
	for pt in corners:
		corner_alpha += img.get_pixel(pt.x, pt.y).a
	var is_cutout := (corner_alpha / float(corners.size())) < 0.35

	# 2) 计算严格 1:1（src_w == src_h）的自适应人像取景框
	var src_rect: Rect2
	var min_dim := float(mini(w, h))
	if not is_cutout:
		# 实底方图/竖图：锁定 1:1 正方形取景；竖图偏上取头肩，方图居中保留完整构图
		var side := min_dim
		var sx := (float(w) - side) * 0.5
		var sy := (float(h) - side) * (0.18 if h > w else 0.5)
		src_rect = Rect2(sx, sy, side, side)
	else:
		# 透明抠图：检测实际不透明包围盒 + 上半区头肩质心，忽略飘发/举袖干扰并温和居中
		var used := img.get_used_rect()
		if used.size.x <= 2 or used.size.y <= 2:
			src_rect = Rect2((float(w) - min_dim) * 0.5, (float(h) - min_dim) * 0.2, min_dim, min_dim)
		else:
			var y_top := used.position.y
			var y_head_lo := clampi(y_top + int(round(float(used.size.y) * 0.08)), 0, h - 1)
			var y_head_hi := clampi(y_top + int(round(float(used.size.y) * 0.56)), y_head_lo + 1, h)
			var step := maxi(1, mini(w, h) / 64)
			var sum_x := 0.0
			var sum_w := 0.0
			for py in range(y_head_lo, y_head_hi, step):
				for px in range(used.position.x, used.end.x, step):
					var a := img.get_pixel(px, py).a
					if a >= 0.72:
						sum_x += float(px) * a
						sum_w += a
			var head_cx := (sum_x / sum_w) if sum_w > 0.01 else (float(used.position.x) + float(used.size.x) * 0.5)
			# 若边缘有大量空白，温和放大至画面主体比例；若已是紧构图，则保持完整不裁头顶
			var desired_side := clampf(maxf(float(used.size.y) * 1.04, float(used.size.x) * 0.88), min_dim * 0.72, min_dim)
			var sx := clampf(head_cx - desired_side * 0.5, 0.0, maxf(0.0, float(w) - desired_side))
			var sy := clampf(float(y_top) - desired_side * 0.05, 0.0, maxf(0.0, float(h) - desired_side))
			src_rect = Rect2(sx, sy, desired_side, desired_side)

	# 3) 对 176×176 等小图做温和 2× Lanczos 插值（不作 6× 过放大），保证框内锐利清晰
	var out_tex := tex
	var scale_mult := 1.0
	if min_dim < 320.0:
		scale_mult = minf(352.0 / min_dim, 2.5)
		var resized := img.duplicate() as Image
		resized.resize(maxi(1, roundi(float(w) * scale_mult)), maxi(1, roundi(float(h) * scale_mult)), Image.INTERPOLATE_LANCZOS)
		out_tex = ImageTexture.create_from_image(resized)
		src_rect = Rect2(src_rect.position * scale_mult, src_rect.size * scale_mult)

	var entry := {"tex": out_tex, "src": src_rect, "cutout": is_cutout}
	if _portrait_cache.size() > 160:
		_portrait_cache.clear()
	_portrait_cache[key] = entry
	return entry

func _setup_fonts(title: Label, count: Label, cues: Array) -> void:
	var base := UITheme.load_font()
	var font := FontVariation.new()
	font.base_font = base
	font.variation_embolden = [0.46, 0.62, 0.72][active_mode]
	_title_font = font
	_title_color = UITheme.SW_IVORY_PURE.lerp(UITheme.SW_BRASS_LIGHT, 0.16) if active_mode == Mode.MASTER else UITheme.SW_IVORY_PURE
	title.add_theme_font_override("font", _title_font)
	title.add_theme_font_size_override("font_size", [38, 44, 50][active_mode])
	title.add_theme_constant_override("outline_size", 4 if active_mode == Mode.NORMAL else 5)
	title.add_theme_color_override("font_outline_color", Color(0.04, 0.07, 0.08, 0.94))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.clip_text = false
	if not count.text.is_empty():
		var seal := UITheme.sw_card_style(UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 2, 10, 4, 4, 0)
		count.add_theme_stylebox_override("normal", seal)
		var seal_font := FontVariation.new()
		seal_font.base_font = base
		seal_font.variation_embolden = 0.40
		count.add_theme_font_override("font", seal_font)
		count.add_theme_font_size_override("font_size", 19 if active_mode == Mode.NORMAL else 20)
		count.add_theme_constant_override("outline_size", 2)
		count.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
		count.add_theme_color_override("font_outline_color", Color(0.18, 0.06, 0.05, 0.85))
	_cue_fonts.clear()
	var main_slot := -1
	for slot in [1, 2, 0, 3]:
		if not _raw_lines[slot].is_empty():
			main_slot = slot
			break
	for slot in 4:
		var cue_font := FontVariation.new()
		cue_font.base_font = base
		cue_font.variation_embolden = 0.28 if slot == main_slot or slot in [1, 2] else 0.12
		_cue_fonts.append(cue_font)
		var label: Label = cues[slot]
		label.add_theme_font_override("font", cue_font)
		label.add_theme_color_override("font_outline_color", Color(0.04, 0.07, 0.08, 0.92))
		label.add_theme_constant_override("outline_size", 4)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.clip_text = false

func _measure(text: String, font: Font, font_size: int) -> float:
	var max_width := 0.0
	for line in text.split("\n", false):
		max_width = maxf(max_width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x)
	return max_width

func _wrap(text: String, font: Font, font_size: int, max_width: float) -> String:
	var rows := PackedStringArray()
	var current := ""
	var terms := text.replace("+", "＋").split("＋", false)
	for term in terms:
		var candidate := term if current.is_empty() else current + "＋" + term
		if _measure(candidate, font, font_size) <= max_width:
			current = candidate
			continue
		var next_term := term
		if not current.is_empty():
			rows.append(current)
			current = ""
			next_term = "＋" + term
		for i in next_term.length():
			var character := next_term.substr(i, 1)
			if character == "\n":
				rows.append(current)
				current = ""
				continue
			if not current.is_empty() and _measure(current + character, font, font_size) > max_width:
				rows.append(current)
				current = ""
			current += character
	if not current.is_empty():
		rows.append(current)
	return "\n".join(rows)

func _append_row(items: Array, width: float, height: float, y: float) -> void:
	_rows.append({"items": items.duplicate(), "width": width, "height": height, "y": y})

func _build_rows(ui_size: Vector2) -> void:
	_layout_size = ui_size
	_rows.clear()
	var vw := ui_size.x
	var vh := ui_size.y
	var has_p := portrait_available()
	var has_pair := has_p and has_partner_portrait()

	# 顶部安全线：严格落在右上 ATB 时序条（y=8..148）下方，永不重叠
	_top = maxf(154.0, vh * 0.172)
	_portrait_rect = Rect2()
	_partner_rect = Rect2()

	var groups: Array = [[3, 0], [1, 2]]
	var first_y := 70.0
	var row_steps := [32.0, 32.0]
	var fontsize := [22, 22]
	var pad_bottom := 14.0

	if active_mode == Mode.NORMAL:
		_layout_width = minf(maxf(320.0, vw - 120.0), 620.0)
		_layout_height = 112.0
		_text_width = _layout_width - 96.0
		_center_x_local = _layout_width * 0.5
		_title_y = 13.0
		_divider_y = 64.0
		first_y = 72.0
		row_steps = [30.0, 30.0]
		fontsize = [22, 21]
		pad_bottom = 14.0
	elif active_mode == Mode.STRONG:
		_portrait_size = 118.0 if has_pair else 124.0
		_layout_width = minf(maxf(440.0, vw - 96.0), 940.0 if has_pair else (840.0 if has_p else 720.0))
		_layout_height = 166.0
		_title_y = 16.0
		_divider_y = 78.0
		first_y = 88.0
		row_steps = [34.0, 32.0, 28.0]
		fontsize = [25, 23, 21]
		groups = [[3], [1, 2], [0]]
		pad_bottom = 20.0
		if has_pair:
			var side_margin := 56.0
			_portrait_rect = Rect2(side_margin, 0.0, _portrait_size, _portrait_size)
			_partner_rect = Rect2(_layout_width - side_margin - _portrait_size, 0.0, _portrait_size, _portrait_size)
			_center_x_local = _layout_width * 0.5
			_text_width = maxf(240.0, _layout_width - 2.0 * (side_margin + _portrait_size + 24.0))
		elif has_p:
			var left_margin := 58.0
			_portrait_rect = Rect2(left_margin, 0.0, _portrait_size, _portrait_size)
			var text_left := left_margin + _portrait_size + 28.0
			var text_right := _layout_width - 54.0
			_text_width = maxf(240.0, text_right - text_left)
			_center_x_local = text_left + _text_width * 0.5
		else:
			_center_x_local = _layout_width * 0.5
			_text_width = _layout_width - 110.0
	else:
		# MASTER：全幅墨卷丝带 + 轻度氛围暗幕（不遮盖顶部 ATB 与底部指令条）
		_portrait_size = 136.0 if has_pair else 142.0
		_layout_width = vw
		_layout_height = 192.0
		_band_top = _top
		_title_y = 18.0
		_divider_y = 88.0
		first_y = 99.0
		row_steps = [36.0, 34.0, 30.0]
		fontsize = [27, 24, 22]
		groups = [[3], [1, 2], [0]]
		pad_bottom = 22.0
		var content_w := minf(vw - 120.0, 980.0 if has_pair else 880.0)
		var content_left := (vw - content_w) * 0.5
		if has_pair:
			_portrait_rect = Rect2(content_left, 0.0, _portrait_size, _portrait_size)
			_partner_rect = Rect2(content_left + content_w - _portrait_size, 0.0, _portrait_size, _portrait_size)
			_center_x_local = vw * 0.5
			_text_width = maxf(260.0, content_w - 2.0 * (_portrait_size + 28.0))
		elif has_p:
			_portrait_rect = Rect2(content_left, 0.0, _portrait_size, _portrait_size)
			var text_left := content_left + _portrait_size + 32.0
			var text_right := content_left + content_w
			_text_width = maxf(260.0, text_right - text_left)
			_center_x_local = text_left + _text_width * 0.5
		else:
			_center_x_local = vw * 0.5
			_text_width = content_w - 80.0

	var y := first_y
	var last_bottom := _divider_y + 10.0
	for group_index in groups.size():
		var items: Array = []
		var row_width := 0.0
		var row_height := 0.0
		var size: int = fontsize[group_index]
		for slot in groups[group_index]:
			if _raw_lines[slot].is_empty():
				continue
			var font: Font = _cue_fonts[slot]
			var wrapped := _wrap(_raw_lines[slot], font, size, maxf(80.0, _text_width - 12.0))
			var item_width := minf(_text_width, _measure(wrapped, font, size) + 12.0)
			var row_count := maxi(1, wrapped.split("\n", true).size())
			var item_height := maxf(float(size) + 10.0, font.get_height(size) + 2.0) * row_count
			if not items.is_empty() and row_width + 12.0 + item_width > _text_width + 0.1:
				_append_row(items, row_width, row_height, y)
				last_bottom = y + row_height
				y += maxf(float(row_steps[group_index]), row_height + 4.0)
				items.clear()
				row_width = 0.0
				row_height = 0.0
			if not items.is_empty():
				row_width += 12.0
			items.append({"slot": slot, "text": wrapped, "size": size, "width": item_width, "height": item_height})
			row_width += item_width
			row_height = maxf(row_height, item_height)
		if not items.is_empty():
			_append_row(items, row_width, row_height, y)
			last_bottom = y + row_height
			y += maxf(float(row_steps[group_index]), row_height + 4.0)

	# 若无加持词，紧凑垂直居中标题与头像
	var has_any_row := not _rows.is_empty()
	var min_h := _portrait_size + 28.0 if has_p else (96.0 if not has_any_row else 112.0)
	_layout_height = maxf(min_h, last_bottom + pad_bottom)
	if not has_any_row:
		_title_y = (_layout_height - float([38, 44, 50][active_mode]) - 10.0) * 0.5
		_divider_y = -1.0
	_band_height = _layout_height
	if has_p:
		var py := (_layout_height - _portrait_size) * 0.5
		_portrait_rect.position.y = (_band_top + py) if active_mode == Mode.MASTER else py
		if has_pair:
			_partner_rect.position.y = _portrait_rect.position.y

func layout(ui_size: Vector2, banner: Control, title: Label, count: Label, cues: Array, plate: Control, _age: float, light_strength: float) -> void:
	if not _active or cues.size() < 4 or not is_instance_valid(plate):
		return
	if not _styled:
		_setup_fonts(title, count, cues)
		banner.reset_size()
		_styled = true
	if _layout_size != ui_size:
		_build_rows(ui_size)
	var has_cue := false
	for label in cues:
		if label.visible:
			has_cue = true
			break
	plate.visible = banner.visible or has_cue
	if not plate.visible:
		return
	var safe_h := maxf(108.0, ui_size.y * 0.30)
	var scale_factor := minf(1.0, safe_h / maxf(1.0, _layout_height))
	var left := (ui_size.x - _layout_width * scale_factor) * 0.5
	var center := left + _center_x_local * scale_factor
	plate.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	plate.modulate.a = 1.0
	if active_mode == Mode.MASTER:
		plate.position = Vector2.ZERO
		plate.size = ui_size
		plate.scale = Vector2.ONE
		center = _center_x_local
		scale_factor = 1.0
	else:
		plate.position = Vector2(left, _top)
		plate.size = Vector2(_layout_width, _layout_height)
		plate.scale = Vector2.ONE * scale_factor
	var title_width := maxf(1.0, _measure(title.text, _title_font, title.get_theme_font_size("font_size")))
	if count.visible and not count.text.is_empty():
		title_width += _measure(count.text, count.get_theme_font("font"), count.get_theme_font_size("font_size")) + 44.0
	var banner_width := maxf(title_width, banner.size.x)
	var banner_scale := scale_factor * minf(1.0, _text_width / banner_width)
	banner.scale = Vector2.ONE * banner_scale
	var base_y := _band_top if active_mode == Mode.MASTER else _top
	banner.position = Vector2(center - banner_width * banner_scale * 0.5, base_y + _title_y * scale_factor)
	title.add_theme_color_override("font_color", _title_color.lerp(UITheme.SW_BRASS_LIGHT, light_strength * 0.22))
	var palette := [UITheme.SW_IVORY, UITheme.SW_BRASS_LIGHT, Color(0.76, 0.89, 0.85), UITheme.SW_IVORY_PURE]
	if active_mode == Mode.NORMAL:
		palette[3] = UITheme.SW_IVORY_PURE.lerp(UITheme.SW_BRASS_LIGHT, 0.32)
	for row in _rows:
		var x := center - float(row.width) * scale_factor * 0.5
		for item in row.items:
			var slot := int(item.slot)
			var label: Label = cues[slot]
			label.add_theme_font_size_override("font_size", int(item.size))
			label.add_theme_color_override("font_color", palette[slot].lerp(UITheme.SW_IVORY_PURE, light_strength * (0.28 if slot in [1, 2] else 0.14)))
			if label.text != item.text:
				label.text = item.text
			label.size = Vector2(float(item.width), float(item.height))
			label.scale = Vector2.ONE * scale_factor
			label.position = Vector2(x, base_y + (float(row.y) + (float(row.height) - float(item.height)) * 0.5) * scale_factor)
			x += (float(item.width) + 12.0) * scale_factor
	plate.queue_redraw()
	if count.visible:
		count.queue_redraw()

func draw(control: Control, age: float, light_at: float, light_strength: float, phase: int, phase_age: float) -> void:
	if not _active or not control.visible or control.size.x < 1.0 or control.size.y < 1.0:
		return
	var released_now := phase == 3
	if released_now:
		_released = true
	elif _released:
		return
	var fade := 1.0 - clampf(phase_age / 0.12, 0.0, 1.0) if released_now else 1.0
	var appear := smoothstep(0.0, 0.12, age)
	var alpha := appear * fade
	if alpha <= 0.002:
		return
	if active_mode == Mode.MASTER:
		_draw_master(control, age, light_at, light_strength, released_now, phase_age, alpha)
	else:
		_draw_scroll(control, age, light_at, light_strength, released_now, phase_age, alpha)

## 绘制两翼柔和渐隐的宋瓷青墨卷轴底带 + 铜金双边线
func _draw_ribbon_band(control: Control, rect: Rect2, alpha: float, wing_ratio: float, master: bool) -> void:
	var x0 := rect.position.x
	var y0 := rect.position.y
	var w := rect.size.x
	var h := rect.size.y
	var wing := w * wing_ratio
	var c_edge := Color(0.055, 0.082, 0.095, 0.0)
	var c_top := Color(0.068, 0.104, 0.118, (0.93 if master else 0.89) * alpha)
	var c_mid := Color(0.050, 0.076, 0.090, (0.95 if master else 0.91) * alpha)
	var c_bot := Color(0.042, 0.062, 0.074, (0.90 if master else 0.85) * alpha)

	# 分三段水平渐变（左翼 → 中段 → 右翼），保证边缘丝滑不生硬、主体高对比
	var xs := [x0, x0 + wing, x0 + w - wing, x0 + w]
	var ys := [y0, y0 + h * 0.48, y0 + h]
	var row_cols := [
		[c_edge, c_top, c_top, c_edge],
		[c_edge, c_mid, c_mid, c_edge],
		[c_edge, c_bot, c_bot, c_edge],
	]
	for r in 2:
		for c in 3:
			var pts := PackedVector2Array([
				Vector2(xs[c], ys[r]), Vector2(xs[c + 1], ys[r]),
				Vector2(xs[c + 1], ys[r + 1]), Vector2(xs[c], ys[r + 1])
			])
			var cols := PackedColorArray([
				row_cols[r][c], row_cols[r][c + 1],
				row_cols[r + 1][c + 1], row_cols[r + 1][c]
			])
			control.draw_polygon(pts, cols)

	# 顶部与底部鎏金细边线（两端随卷轴收尖渐隐）
	var line_l := x0 + wing * 0.45
	var line_r := x0 + w - wing * 0.45
	var brass_hi := Color(UITheme.SW_BRASS_LIGHT, (0.85 if master else 0.72) * alpha)
	var brass_lo := Color(UITheme.SW_BRASS, (0.48 if master else 0.38) * alpha)
	var brass_zero := Color(UITheme.SW_BRASS, 0.0)
	for rule_y in [y0 + 1.0, y0 + h - 1.0]:
		var seg_w := (line_r - line_l) * 0.18
		_draw_grad_line(control, Vector2(line_l, rule_y), Vector2(line_l + seg_w, rule_y), brass_zero, brass_hi, 1.8 if master else 1.4)
		control.draw_line(Vector2(line_l + seg_w, rule_y), Vector2(line_r - seg_w, rule_y), brass_hi, 1.8 if master else 1.4, true)
		_draw_grad_line(control, Vector2(line_r - seg_w, rule_y), Vector2(line_r, rule_y), brass_hi, brass_zero, 1.8 if master else 1.4)
	# 内侧细线（双线宋瓷框韵味）
	for inner_y in [y0 + 5.0, y0 + h - 5.0]:
		control.draw_line(Vector2(line_l + wing * 0.55, inner_y), Vector2(line_r - wing * 0.55, inner_y), brass_lo, 0.9, true)
	# 宗师/传奇级顶部朱砂暗纹细带
	if master:
		var cin := Color(UITheme.SW_CINNABAR, 0.42 * alpha)
		control.draw_line(Vector2(line_l + wing * 0.6, y0 + 3.0), Vector2(line_r - wing * 0.6, y0 + 3.0), cin, 1.2, true)
		control.draw_line(Vector2(line_l + wing * 0.6, y0 + h - 3.0), Vector2(line_r - wing * 0.6, y0 + h - 3.0), cin, 1.2, true)

func _draw_grad_line(control: Control, a: Vector2, b: Vector2, ca: Color, cb: Color, width: float) -> void:
	var n := (b - a).orthogonal().normalized() * (width * 0.5)
	var pts := PackedVector2Array([a - n, b - n, b + n, a + n])
	control.draw_polygon(pts, PackedColorArray([ca, cb, cb, ca]))

## 绘制统一 1:1 宋瓷铜金头像框（透明抠图与实底图统一衬在深青墨底上，永不拉伸、永不漂移）
func _draw_portrait_medallion(control: Control, rect: Rect2, meta: Dictionary, alpha: float, master: bool, light_strength: float) -> void:
	var tex: Texture2D = meta.get("tex", null) as Texture2D
	if tex == null or rect.size.x <= 2.0 or rect.size.y <= 2.0:
		return
	var src: Rect2 = meta.get("src", Rect2(Vector2.ZERO, tex.get_size()))
	# 1) 外阴影 + 深青墨圆润底框（让透明抠图与暗底头像呈现一致质感）
	var shadow_r := Rect2(rect.position + Vector2(0.0, 3.0), rect.size)
	control.draw_rect(shadow_r.grow(3.0), Color(0.01, 0.02, 0.03, 0.52 * alpha), true)
	var bg_top := Color(0.115, 0.172, 0.184, 0.96 * alpha)
	var bg_bot := Color(0.052, 0.080, 0.092, 0.98 * alpha)
	control.draw_polygon(
		PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]),
		PackedColorArray([bg_top, bg_top, bg_bot, bg_bot])
	)
	# 2) 内缩 3px 以严格 1:1 比例绘制头像（保证零压缩）
	var inner := rect.grow(-3.0)
	var tint := Color(1.0, 0.99, 0.97, alpha)
	control.draw_texture_rect_region(tex, inner, src, tint, false)
	# 3) 底部轻微墨韵收边，让半身胸肩自然融入画框底部
	var vig_h := inner.size.y * 0.24
	var vig_top_y := inner.end.y - vig_h
	control.draw_polygon(
		PackedVector2Array([
			Vector2(inner.position.x, vig_top_y), Vector2(inner.end.x, vig_top_y),
			inner.end, Vector2(inner.position.x, inner.end.y)
		]),
		PackedColorArray([
			Color(0.04, 0.06, 0.07, 0.0), Color(0.04, 0.06, 0.07, 0.0),
			Color(0.04, 0.06, 0.07, 0.52 * alpha), Color(0.04, 0.06, 0.07, 0.52 * alpha)
		])
	)
	# 4) 双层鎏金铜框 + 四角精饰
	var border_col := UITheme.SW_BRASS_LIGHT.lerp(UITheme.SW_IVORY_PURE, light_strength * 0.35)
	border_col.a = (0.95 if master else 0.85) * alpha
	control.draw_rect(rect, border_col, false, 2.0 if master else 1.6)
	control.draw_rect(rect.grow(-3.0), Color(UITheme.SW_BRASS, 0.42 * alpha), false, 1.0)
	if master:
		control.draw_rect(rect.grow(3.0), Color(UITheme.SW_BRASS_LIGHT, (0.36 + light_strength * 0.25) * alpha), false, 1.0)
	# 四角小金角标
	var c_len := 10.0 if master else 8.0
	var c_col := Color(UITheme.SW_IVORY_PURE.lerp(UITheme.SW_BRASS_LIGHT, 0.45), 0.92 * alpha)
	var corners := [
		[rect.position, Vector2(c_len, 0), Vector2(0, c_len)],
		[Vector2(rect.end.x, rect.position.y), Vector2(-c_len, 0), Vector2(0, c_len)],
		[Vector2(rect.position.x, rect.end.y), Vector2(c_len, 0), Vector2(0, -c_len)],
		[rect.end, Vector2(-c_len, 0), Vector2(0, -c_len)],
	]
	for cm in corners:
		var o: Vector2 = cm[0]
		control.draw_line(o, o + (cm[1] as Vector2), c_col, 2.0, true)
		control.draw_line(o, o + (cm[2] as Vector2), c_col, 2.0, true)

func _draw_title_divider(control: Control, cx: float, half_w: float, y: float, alpha: float, age: float, light_at: float) -> void:
	if y < 0.0:
		return
	var l := cx - half_w
	var r := cx + half_w
	var fade_w := half_w * 0.28
	var c_mid := Color(UITheme.SW_BRASS_LIGHT, 0.56 * alpha)
	var c_zero := Color(UITheme.SW_BRASS, 0.0)
	_draw_grad_line(control, Vector2(l, y), Vector2(l + fade_w, y), c_zero, c_mid, 1.2)
	control.draw_line(Vector2(l + fade_w, y), Vector2(r - fade_w, y), c_mid, 1.2, true)
	_draw_grad_line(control, Vector2(r - fade_w, y), Vector2(r, y), c_mid, c_zero, 1.2)
	# 中央小菱形金饰
	var d := 3.5
	control.draw_colored_polygon(PackedVector2Array([
		Vector2(cx, y - d), Vector2(cx + d, y), Vector2(cx, y + d), Vector2(cx - d, y)
	]), Color(UITheme.SW_BRASS_LIGHT, 0.85 * alpha))
	# 中段提亮流光
	if light_at >= 0.0:
		var light_age := age - light_at
		if light_age >= 0.0 and light_age < 0.26:
			var t := light_age / 0.26
			var gx := lerpf(l, r, t)
			control.draw_line(Vector2(maxf(l, gx - 48.0), y), Vector2(minf(r, gx + 48.0), y),
				Color(UITheme.SW_IVORY_PURE, 0.85 * (1.0 - t) * alpha), 2.4, true)

func _draw_scroll(control: Control, age: float, light_at: float, light_strength: float, released: bool, phase_age: float, alpha: float) -> void:
	var w := control.size.x
	var h := control.size.y
	var strong := active_mode == Mode.STRONG
	var wing_r := 0.14 if strong else 0.18
	_draw_ribbon_band(control, Rect2(0.0, 0.0, w, h), alpha, wing_r, false)

	if strong and portrait_available():
		_draw_portrait_medallion(control, _portrait_rect, _portrait_meta, alpha, false, light_strength)
		if has_partner_portrait():
			_draw_portrait_medallion(control, _partner_rect, _partner_meta, alpha, false, light_strength)

	_draw_title_divider(control, _center_x_local, minf(_text_width * 0.48, 260.0), _divider_y, alpha, age, light_at)

	if released:
		var t := clampf(phase_age / 0.12, 0.0, 1.0)
		var sx := lerpf(w * 0.12, w * 0.92, t)
		control.draw_line(Vector2(sx + 18.0, 4.0), Vector2(sx - 14.0, h - 4.0), Color(UITheme.SW_IVORY_PURE, 0.72 * (1.0 - t)), 2.2, true)

func _draw_master(control: Control, age: float, light_at: float, light_strength: float, released: bool, phase_age: float, alpha: float) -> void:
	var w := control.size.x
	var h := control.size.y
	# 1) 全屏轻度水墨氛围压暗（保留战场清晰度，不再用浑浊绿幕与模糊巨脸）
	var veil_a := (0.34 + light_strength * 0.05) * alpha
	control.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.03, 0.05, 0.065, veil_a), true)

	# 2) 中上部全宽鎏金青墨丝带卷轴（严格避开顶部 ATB 条）
	var band := Rect2(0.0, _band_top, w, _band_height)
	_draw_ribbon_band(control, band, alpha, 0.10, true)

	# 3) 卷轴外侧轻柔金光晕
	var glow_h := 20.0
	var g_top := Color(UITheme.SW_BRASS_LIGHT, 0.0)
	var g_mid := Color(UITheme.SW_BRASS_LIGHT, (0.14 + light_strength * 0.08) * alpha)
	control.draw_polygon(
		PackedVector2Array([Vector2(0, _band_top - glow_h), Vector2(w, _band_top - glow_h), Vector2(w, _band_top), Vector2(0, _band_top)]),
		PackedColorArray([g_top, g_top, g_mid, g_mid])
	)
	control.draw_polygon(
		PackedVector2Array([Vector2(0, band.end.y), Vector2(w, band.end.y), Vector2(w, band.end.y + glow_h), Vector2(0, band.end.y + glow_h)]),
		PackedColorArray([g_mid, g_mid, g_top, g_top])
	)

	# 4) 自适应 1:1 鎏金头像框（单人左侧 / 传奇合击左右双像呼应）
	if portrait_available():
		_draw_portrait_medallion(control, _portrait_rect, _portrait_meta, alpha, true, light_strength)
		if has_partner_portrait():
			_draw_portrait_medallion(control, _partner_rect, _partner_meta, alpha, true, light_strength)

	# 5) 标题分隔金线与流光
	_draw_title_divider(control, _center_x_local, minf(_text_width * 0.48, 300.0), _band_top + _divider_y, alpha, age, light_at)

	if released:
		var t := clampf(phase_age / 0.12, 0.0, 1.0)
		var sx := lerpf(w * 0.08, w * 0.94, t)
		control.draw_line(Vector2(sx + 24.0, _band_top + 4.0), Vector2(sx - 20.0, band.end.y - 4.0), Color(UITheme.SW_IVORY_PURE, 0.80 * (1.0 - t)), 2.8, true)
