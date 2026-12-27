## 等距菱形地图渲染器（契约 §1 / §3）
## 自定义 Node2D，按锚点公式与 (x+y, x) 排序，earth → surface → building 三层绘制，
## 主角与其所在格同批排序；只画视口内可见格；全局倍率 S 作用于全部坐标与尺寸。
class_name MapView
extends Node2D

signal player_moved(cell: Vector2i)

var data: MapData
var atlas: AssetLoader.AtlasData

var S: float = 3.0                      # 全局倍率（默认 3）
var anim_fps: float = 6.0               # 多帧贴图（水面等）轮播帧率

## 事件槽调试标记（由探索控制器注入当前场景事件；F2 切换显隐）。
## 正式版默认关闭：玩家看到的只有 NPC 立绘，不画事件槽菱形；F2 仍可临时打开排查。
## 同时维护「不可走」格集合：事件槽 cannot_walk == 1（原版事件记录的可走标志）的格子禁止走上去；
## cannot_walk == -1 / 0 不算阻挡（-1 只出现在图外锚点槽上，原版按不阻挡处理）。
var events: Array:
	get:
		return _events_data
	set(value):
		_events_data = value
		_rebuild_cannot_walk_cells()
		_sync_npc_tracks()
var show_events: bool = false
var _events_data: Array = []
## 事件精灵 / NPC 立绘缓存：current_pic -> {tex, frame}（缺表 / 缺图记 null）。
var _npc_cache: Dictionary = {}
var _cannot_walk_cells: Dictionary = {}
var _active_cells: Dictionary = {}
var _pick_stack: Array[Dictionary] = []
var _pick_bounds := Rect2()
var _alpha_masks: Dictionary = {}
var _npc_tracks: Dictionary = {}
var _npc_tracks_initialized: bool = false

# 主角状态（由探索控制器驱动）
var player_cell := Vector2i(240, 240)
var player_world := Vector2.ZERO:       # 当前渲染世界坐标（补间移动用）
	set(v):
		if player_world != v:
			player_world = v
			queue_redraw()
var player_visible: bool = true:
	set(v):
		if player_visible != v:
			player_visible = v
			queue_redraw()
var player_dir := 0                     # 0 右上 / 1 右下 / 2 左上 / 3 左下（Point.h Towards 序）
var player_step := 0
var player_moving := false
## 大地图水域自动乘船标记（踏入水面自动切换为 ship0=3715 四向四帧行船精灵，上岸自动切回陆行）
var player_on_ship := false
## 队伍跟随角色状态：[{pid, head_id, sex, cell, world, dir, step, moving}]
var followers: Array = []
var followers_visible: bool = true:
	set(v):
		if followers_visible != v:
			followers_visible = v
			queue_redraw()
var _walk_cache: Dictionary = {}
var _follower_anim_time: float = 0.0

const WALK_ANIM_FPS := 12.0             # 连续行走步态帧率（与 0.095s/格 移速匹配，不显得原地快步）
const SHIP_SAIL_FPS := 8.0              # 行船划水帧率（4 帧循环）
const SHIP_IDLE_FPS := 2.4              # 水面停泊轻微水波晃动帧率
const IDLE_RESET_GRACE := 0.05          # 连续步之间短暂宽限，停步后立即回到站立帧 0
var _anim_time := 0.0
var _last_frame := -1
var _walk_anim_time := 0.0
var _ship_anim_time := 0.0
var _ship_frame := 0
var _idle_grace := 0.0
var _last_cam_center := Vector2.INF

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# 倍率必须在 load_map 之前按设置生效：load_map 用 cell_anchor() 算 player_world，
	# 若先按默认 S=3 算好、之后才由 explore 改 S，player_world 会停在旧倍率坐标上，
	# 相机跟着跑到地图边界外（实测 S=2 时相机落在 S=2 坐标的 (480,240)，即越界一格），
	# 表现为「人物出现在地图最边上、走一步才回到初始位置、贴图从边上冒出来」。
	if Game and Game.settings:
		S = float(Game.settings.zoom)
	var rel := "maps/main/map.json"
	if Game and Game.current_submap_id != "":
		var scene := ContentDB.get_scene(Game.current_submap_id)
		if not scene.is_empty() and scene.has("layers"):
			rel = "maps/sub/%s/map.json" % Game.current_submap_id
	load_map(rel)

## 按 rel 加载地图并重建图集；子地图入口坐标在合规边界内未取得，落点取中心附近可通行格。
func load_map(rel: String) -> void:
	data = MapData.new()
	if not data.load(rel):
		push_error("地图数据加载失败，使用空地图")
	_load_atlas_for_precision()
	_npc_cache.clear()
	_npc_tracks.clear()
	_npc_tracks_initialized = false
	player_visible = true
	if not events.is_empty():
		_rebuild_cannot_walk_cells()
		_sync_npc_tracks()
	player_cell = _resolve_start()
	if data.map_rel == "maps/main/map.json":
		Game.pending_main_pos = Vector2i(-1, -1)
		Game.return_main_pos = Vector2i(-1, -1)
		Game.return_main_scene_id = ""
	Game.pending_submap_pos = Vector2i(-1, -1)
	player_world = cell_anchor(player_cell.x, player_cell.y)
	_update_ship_state()
	queue_redraw()

## 原版子图 S 层0地表、1建筑、2装饰，原始图片编号采用双倍值。
func apply_scene_grid(x: int, y: int, level: int, raw_pic: int) -> void:
	if data == null or not data.is_submap or not data.in_bounds(x, y):
		return
	var i: int = data.idx(x, y)
	var pic: int = maxi(0, raw_pic >> 1)
	match level:
		0:
			data.earth[i] = pic
		1:
			data.building[i] = pic
			data.blocked[i] = 1 if pic > 0 else 0
		2:
			data.surface[i] = pic
		_:
			return
	queue_redraw()

## 按设置精度解析图集组：hd → <tile_group>；1x → <tile_group>_1x（缺失则回退本组）。
func _group_for_precision(level: String) -> String:
	if level == "hd":
		return data.tile_group
	var one_x := data.tile_group + "_1x"
	var one_x_json := AssetLoader.resolve("tex/%s/atlas.json" % one_x)
	return one_x if FileAccess.file_exists(one_x_json) else data.tile_group

func _load_atlas_for_precision() -> void:
	_alpha_masks.clear()
	_pick_stack.clear()
	var level := "hd"
	if Game and Game.settings:
		level = Game.settings.precision
	atlas = AssetLoader.load_atlas(_group_for_precision(level))

## 主地图：优先用 Game.pending_main_pos（由子地图 main_map_exit 回传），否则 data.start；
## 子地图：优先用 Game.pending_submap_pos（跳转落点覆盖），否则 scene.entrance{x,y}（0 基），
## 两者越界/阻挡时回退中心附近可通行格。
func _resolve_start() -> Vector2i:
	var want := Vector2i(-1, -1)
	if data.map_rel == "maps/main/map.json":
		want = data.start
		if Game and Game.pending_main_pos.x >= 0 and Game.pending_main_pos.y >= 0:
			want = Game.pending_main_pos
	elif Game and Game.pending_submap_pos.x >= 0 and Game.pending_submap_pos.y >= 0:
		want = Game.pending_submap_pos
	else:
		var scene := ContentDB.get_scene(Game.current_submap_id)
		var ent: Variant = scene.get("entrance", {})
		if ent is Dictionary:
			want = Vector2i(int(ent.get("x", -1)), int(ent.get("y", -1)))
	# 原版落点不做通行检查：My_Enter_SubScene（src: dream_v2.lua:35279）与 Go_SubScene（35341）
	# 直接写坐标，跳转落点同理（15534）。回主地图的「按朝向挪一格」在 explore 退出时就地算好。
	if want.x >= 0 and want.y >= 0 and data.in_bounds(want.x, want.y):
		if not data.is_blocked(want.x, want.y):
			return want
		# 子地图沿用原版 My_Enter_SubScene / Go_SubScene 语义：落点是阻挡格时只要四邻可走就照站过去；
		# 主地图入口格本身是建筑门格，绝不允许人直接站进建筑本体，改由 _nearest_walkable 落到门外邻格。
		if data.is_submap:
			for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1)]:
				var c: Vector2i = want + d
				if data.in_bounds(c.x, c.y) and not data.is_blocked(c.x, c.y):
					return want
	return _nearest_walkable(want)

## 期望落点不可用（越界 / 阻挡）时，取其最近的可通行格；期望点本身越界则从地图中心起算。
## 逐圈外扩（切比雪夫环），保证落点紧贴原目标，而不是跳到地图中心。
func _nearest_walkable(from: Vector2i) -> Vector2i:
	var center := from if data.in_bounds(from.x, from.y) else Vector2i(data.size / 2, data.size / 2)
	if not data.is_blocked(center.x, center.y):
		return center
	# 优先检查四正邻格（东/南/西/北），确保从建筑门格回退时紧贴门前（如寻梦阁 (356,235) → (357,235)）而非斜角
	for d in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
		var n: Vector2i = center + d
		if data.in_bounds(n.x, n.y) and not data.is_blocked(n.x, n.y):
			return n
	for radius in range(1, data.size):
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var c := center + Vector2i(dx, dy)
				if data.in_bounds(c.x, c.y) and not data.is_blocked(c.x, c.y):
					return c
	return center

## 倍率变更后按当前逻辑格重算主角世界坐标。
## 不重算的话 player_world 仍是旧倍率下的值，相机与主角会整体错位（越界时半屏空白）。
func set_map_scale(new_scale: float) -> void:
	S = new_scale
	if data != null:
		player_world = cell_anchor(player_cell.x, player_cell.y)
		for fi in range(followers.size()):
			var f_v: Variant = followers[fi]
			if f_v is Dictionary:
				var f: Dictionary = f_v
				var fc_v: Variant = f.get("cell", player_cell)
				var fc: Vector2i = fc_v if fc_v is Vector2i else player_cell
				f["world"] = cell_anchor(fc.x, fc.y)
		for sk in _npc_tracks:
			var tr: Dictionary = _npc_tracks[sk]
			var nc: Vector2i = tr.get("cell", Vector2i.ZERO)
			var anc: Vector2 = cell_anchor(nc.x, nc.y)
			tr["from_w"] = anc
			tr["to_w"] = anc
			tr["cur_w"] = anc
			tr["moving"] = false
	_update_ship_state()
	queue_redraw()

## 设置改动后切换图集（原始 / 高清）
func set_precision(level: String) -> void:
	_load_atlas_for_precision()
	_npc_cache.clear()
	_npc_tracks.clear()
	_npc_tracks_initialized = false
	player_visible = true
	if not events.is_empty():
		_rebuild_cannot_walk_cells()
		_sync_npc_tracks()
	queue_redraw()

func _process(delta: float) -> void:
	var dirty := false
	_anim_time += delta
	var frame := int(floor(_anim_time * anim_fps))
	if frame != _last_frame:
		_last_frame = frame
		dirty = true

	# 检测大地图水面自动乘船状态（移动中按实时插值世界坐标所在格判断，入水/上岸切换丝滑自然）
	var was_ship := player_on_ship
	_update_ship_state()
	if player_on_ship != was_ship:
		dirty = true

	if player_on_ship:
		_ship_anim_time += delta * (SHIP_SAIL_FPS if player_moving else SHIP_IDLE_FPS)
		var next_sf := int(floor(_ship_anim_time)) % 4
		if next_sf != _ship_frame:
			_ship_frame = next_sf
			dirty = true
		player_step = 0
		_walk_anim_time = 0.0
		_idle_grace = 0.0
	else:
		# 陆地行走帧动画：移动时连续循环迈步帧 1..per_dir-1；停下超过宽限时间立即回到站立帧 0
		var per_dir: int = int(data.man.get("per_dir", 7)) if data != null else 7
		if player_moving:
			_idle_grace = 0.0
			_walk_anim_time += delta
			var stride_frames := maxi(1, per_dir - 1)
			var next_step := 1 + (int(floor(_walk_anim_time * WALK_ANIM_FPS)) % stride_frames)
			if next_step != player_step:
				player_step = next_step
				dirty = true
		else:
			if player_step != 0:
				_idle_grace += delta
				if _idle_grace >= IDLE_RESET_GRACE:
					player_step = 0
					_walk_anim_time = 0.0
					dirty = true

	var any_follower_moving: bool = false
	for fi in range(followers.size()):
		var fd_v: Variant = followers[fi]
		if fd_v is Dictionary and bool((fd_v as Dictionary).get("moving", false)):
			any_follower_moving = true
			break
	if any_follower_moving and not player_on_ship:
		_follower_anim_time += delta
		var next_fstep: int = 1 + (int(floor(_follower_anim_time * WALK_ANIM_FPS)) % 6)
		for fi in range(followers.size()):
			var fd_v: Variant = followers[fi]
			if not (fd_v is Dictionary):
				continue
			var fd: Dictionary = fd_v
			var want_step: int = next_fstep if bool(fd.get("moving", false)) else 0
			if int(fd.get("step", 0)) != want_step:
				fd["step"] = want_step
				dirty = true
	else:
		_follower_anim_time = 0.0
		for fi in range(followers.size()):
			var fd_v: Variant = followers[fi]
			if not (fd_v is Dictionary):
				continue
			var fd: Dictionary = fd_v
			if int(fd.get("step", 0)) != 0:
				fd["step"] = 0
				dirty = true

	for sk in _npc_tracks:
		var tr_v: Variant = _npc_tracks[sk]
		if not (tr_v is Dictionary):
			continue
		var tr: Dictionary = tr_v
		if not bool(tr.get("moving", false)):
			continue
		var t_next: float = float(tr.get("t", 0.0)) + delta
		var dur: float = maxf(0.01, float(tr.get("dur", 0.18)))
		var frac: float = clampf(t_next / dur, 0.0, 1.0)
		var from_w: Vector2 = tr.get("from_w", Vector2.ZERO)
		var to_w: Vector2 = tr.get("to_w", Vector2.ZERO)
		tr["t"] = t_next
		tr["cur_w"] = from_w.lerp(to_w, frac)
		if frac >= 1.0:
			tr["moving"] = false
			tr["cur_w"] = to_w
		dirty = true

	var cam := get_viewport().get_camera_2d()
	if cam != null:
		var cc := cam.get_screen_center_position()
		if cc.distance_squared_to(_last_cam_center) > 0.01:
			_last_cam_center = cc
			dirty = true

	if dirty:
		queue_redraw()

## 契约 §1 锚点公式：P(x,y) = ( (x−y)*cell_w/2 + size*cell_w/2 , (x+y)*cell_h/2 + cell_h )，再乘 S
func cell_anchor(x: int, y: int) -> Vector2:
	var half_w := data.cell_w / 2.0
	var half_h := data.cell_h / 2.0
	return Vector2(
		(x - y) * half_w + data.size * half_w,
		(x + y) * half_h + data.cell_h) * S

## 大地图与子图地砖锚点均在底端。点选和落点标记用菱形中心，人物和行船仍按原锚点定位。
func ground_center(cell: Vector2i) -> Vector2:
	return cell_anchor(cell.x, cell.y) - Vector2(0, data.cell_h * S * 0.5)

func ground_cell(point: Vector2) -> Vector2i:
	return world_to_cell(point + Vector2(0, data.cell_h * S * 0.5))

## 世界坐标反推最近锚点。
func world_to_cell(world_pos: Vector2) -> Vector2i:
	var half_w := data.cell_w / 2.0
	var half_h := data.cell_h / 2.0
	var p := world_pos / S
	var s := (p.y - data.cell_h) / half_h
	var d := (p.x - data.size * half_w) / half_w
	var x := int(round((s + d) / 2.0))
	var y := int(round((s - d) / 2.0))
	return Vector2i(x, y)

func _draw() -> void:
	_pick_stack.clear()
	_pick_bounds = Rect2()
	if data == null or atlas == null:
		return

	var cam := get_viewport().get_camera_2d()
	if cam == null:
		return
	var vp := cam.get_viewport_rect()
	# 必须用 get_screen_center_position()：相机开了 position_smoothing，
	# global_position 是「目标点」而非当前实际屏幕中心；用它裁剪会在相机滞后时
	# 把视口边缘的格子判成不可见，表现为贴图从边上一点点冒出来。
	var world_rect := Rect2(cam.get_screen_center_position() - vp.size / 2.0, vp.size)

	# 按 s = x+y 范围裁剪，避免遍历 480×480 全图；
	# 主地图大建筑只在底角锚点绘制一次（1x 高可达 228px、宽可达 252px），
	# 底部与左右裁剪余量必须覆盖最大建筑偏移，防止滚动时建筑提前消失。
	var half_h := data.cell_h / 2.0
	var half_w := data.cell_w / 2.0
	var margin_w := half_w * S * 16.0
	var margin_h_top := half_h * S * 12.0
	var margin_h_bottom := half_h * S * 32.0
	var s_min := int(floor((world_rect.position.y - margin_h_top - data.cell_h * S) / (half_h * S)))
	var s_max := int(ceil((world_rect.end.y + margin_h_bottom - data.cell_h * S) / (half_h * S)))
	s_min = maxi(0, s_min)
	s_max = mini(data.size * 2 - 2, s_max)

	# Pass 1：直接按 (x+y, x) 顺序绘制全部地面与表面层（解析裁剪 x 区间 + 直读 PackedInt32Array，避免 480×480 视口外空转）
	# Pass 2：仅收集建筑（锚点单次）、主角、子图 NPC 参与深度排序
	var items: Array = []
	var sz: int = data.size
	var earth_arr: PackedInt32Array = data.earth
	var surf_arr: PackedInt32Array = data.surface
	var bld_arr: PackedInt32Array = data.building
	var has_surf: bool = surf_arr.size() >= sz * sz
	var has_bld: bool = bld_arr.size() >= sz * sz
	var half_w_s: float = half_w * S
	var half_h_s: float = half_h * S
	var cell_h_s: float = data.cell_h * S
	var origin_x: float = float(sz) * half_w_s
	var min_px: float = world_rect.position.x - margin_w
	var max_px: float = world_rect.end.x + margin_w
	var d_min: float = (min_px - origin_x) / half_w_s
	var d_max: float = (max_px - origin_x) / half_w_s
	var items_int: Dictionary = atlas.items_int
	var atlas_textures: Array = atlas.textures
	var scale_f: float = S / atlas.tile_scale
	var is_sub: bool = data.is_submap
	var anim_f: int = _last_frame
	for s in range(s_min, s_max + 1):
		var x_lo := maxi(maxi(0, s - (sz - 1)), int(floor((float(s) + d_min) * 0.5)) - 1)
		var x_hi := mini(mini(sz - 1, s), int(ceil((float(s) + d_max) * 0.5)) + 1)
		if x_lo > x_hi:
			continue
		var py := float(s) * half_h_s + cell_h_s
		for x in range(x_lo, x_hi + 1):
			var y := s - x
			var px := float(x - y) * half_w_s + origin_x
			if px < min_px or px > max_px:
				continue
			var cell_idx := y * sz + x
			var eid := earth_arr[cell_idx]
			if eid != 0:
				var e_frames: Variant = items_int.get(eid)
				if e_frames != null:
					var ef_arr: Array = e_frames as Array
					var ef_cnt: int = ef_arr.size()
					if ef_cnt > 0:
						var ef: Dictionary = ef_arr[0] if ef_cnt == 1 else ef_arr[anim_f % ef_cnt]
						var etex: Texture2D = atlas_textures[int(ef["atlas"])]
						if etex != null:
							var ea: Vector2 = ef["anchor"]
							var er: Rect2 = ef["rect"]
							var edest := Rect2(px - ea.x * scale_f, py - ea.y * scale_f, er.size.x * scale_f, er.size.y * scale_f)
							draw_texture_rect_region(etex, edest, er.grow(-0.03125) if is_sub else er)
			if has_surf:
				var sid := surf_arr[cell_idx]
				if sid != 0:
					var s_frames: Variant = items_int.get(sid)
					if s_frames != null:
						var sf_arr: Array = s_frames as Array
						var sf_cnt: int = sf_arr.size()
						if sf_cnt > 0:
							var sf: Dictionary = sf_arr[0] if sf_cnt == 1 else sf_arr[anim_f % sf_cnt]
							var stex: Texture2D = atlas_textures[int(sf["atlas"])]
							if stex != null:
								var sa: Vector2 = sf["anchor"]
								var sr: Rect2 = sf["rect"]
								var sdest := Rect2(px - sa.x * scale_f, py - sa.y * scale_f, sr.size.x * scale_f, sr.size.y * scale_f)
								var sreg := sr.grow(-0.03125) if is_sub else sr
								draw_texture_rect_region(stex, sdest, sreg)
								if is_sub:
									var ev: Dictionary = _active_cells.get(Vector2i(x, y), {})
									_record_sprite(stex, sdest, sreg, ev if int(ev.get("current_pic", 0)) <= 0 else {})
			if has_bld:
				var bid := bld_arr[cell_idx]
				if bid > 0:
					items.append({"s": data.building_depth_s(x, y), "cx": float(x), "layer": 2, "x": x, "y": y, "id": bid})

	# 主角与其所在格同批排序。
	# 排序键必须取 player_world（补间中的实际位置）而不是 player_cell（逻辑格）：
	# 用逻辑格会让主角在移动途中按「起点格」参与排序，被前方格子的建筑层盖住。
	if player_visible:
		var man_pic0: int = int(data.man.get("pic0", 2501))
		var per_dir: int = int(data.man.get("per_dir", 7))
		var draw_id := man_pic0 + player_dir * per_dir + player_step
		if player_on_ship:
			var ship0: int = int(data.man.get("ship0", 3715))
			var ship_id := ship0 + clampi(player_dir, 0, 3) * 4 + (_ship_frame % 4)
			if not atlas.get_frames(ship_id).is_empty():
				draw_id = ship_id
		var pw := player_world / S
		var s_f := (pw.y - data.cell_h) / half_h
		var d_f := (pw.x - data.size * half_w) / half_w
		var x_f := (s_f + d_f) / 2.0
		items.append({"s": s_f, "cx": x_f, "layer": 3,
			"x": player_cell.x, "y": player_cell.y, "id": draw_id})

	if followers_visible and not player_on_ship and not followers.is_empty():
		for fi in range(followers.size()):
			var f_v: Variant = followers[fi]
			if not (f_v is Dictionary):
				continue
			var f: Dictionary = f_v
			var fc_v: Variant = f.get("cell", player_cell)
			var fcell: Vector2i = fc_v if fc_v is Vector2i else player_cell
			var fw_v: Variant = f.get("world", player_world)
			var fworld: Vector2 = fw_v if fw_v is Vector2 else player_world
			var fw: Vector2 = fworld / S
			var sf_val: float = (fw.y - data.cell_h) / half_h
			var df_val: float = (fw.x - data.size * half_w) / half_w
			var xf_val: float = (sf_val + df_val) / 2.0
			items.append({"s": sf_val, "cx": xf_val, "layer": 3,
				"x": fcell.x, "y": fcell.y, "id": -1, "follower_idx": fi})

	# NPC 立绘与主角同批排序（2026-12-15 穿模修复）。
	# 原来 NPC 画在 EventMarkerLayer（挂在 UILayer 的 CanvasLayer 里），永远盖在世界画布之上，
	# 主角横向走过 NPC 时会被整块遮住，看起来像「穿过 NPC 模型」。这里按 NPC 所在格的 (x+y, x)
	# 参与同一轮排序：主角在前就盖住 NPC，在后就让开，与建筑层的遮挡关系一致。
	if Game and Game.current_submap_id != "":
		for e in events:
			var cp := int(e.get("current_pic", -1))
			if cp <= 0:
				continue
			var nx := int(e.get("x", -1))
			var ny := int(e.get("y", -1))
			# 原版 DtoSMap 只把 0 < x 且 0 < y 的槽写进格层（src: dream_v2_zh.lua:15665-15669），
			# 被清空 / 占位的槽（x=y=0）不画。
			if nx <= 0 or ny <= 0 or not data.in_bounds(nx, ny):
				continue
			var draw_pic: int = cp
			var bp: int = int(e.get("begin_pic", 0))
			var ep: int = int(e.get("end_pic", 0))
			var slot_id: int = int(e.get("slot", -1))
			var npc_world: Vector2 = cell_anchor(nx, ny)
			var npc_s: float = float(nx + ny)
			var npc_cx: float = float(nx)
			var npc_moving: bool = false
			if slot_id >= 0 and _npc_tracks.has(slot_id):
				var tr: Dictionary = _npc_tracks[slot_id]
				if bool(tr.get("moving", false)):
					npc_moving = true
					npc_world = tr.get("cur_w", npc_world)
					var nw: Vector2 = npc_world / S
					npc_s = (nw.y - data.cell_h) / half_h
					var nd: float = (nw.x - data.size * half_w) / half_w
					npc_cx = (npc_s + nd) / 2.0
			if bp > 0 and ep > bp and ((ep - bp) & 1) == 0 and cp >= bp and cp <= ep:
				var n_frames: int = ((ep - bp) >> 1) + 1
				var delay_off: int = maxi(0, int(e.get("pic_delay", 0)))
				var cand: int = bp + (posmod(maxi(0, _last_frame) + delay_off, n_frames) << 1)
				if _npc_asset(cand) != null:
					draw_pic = cand
			elif npc_moving:
				var base_id: int = cp >> 1
				if base_id >= 2501 and base_id <= 2528:
					var mdir: int = clampi(int((_npc_tracks[slot_id] as Dictionary).get("dir", 0)), 0, 3)
					var mstep: int = 1 + (int(floor(_anim_time * WALK_ANIM_FPS)) % 6)
					var cand_walk: int = (2501 + mdir * 7 + mstep) << 1
					if _npc_asset(cand_walk) != null:
						draw_pic = cand_walk
			if _npc_asset(draw_pic) == null:
				continue
			items.append({"s": npc_s, "cx": npc_cx, "layer": 3,
				"x": nx, "y": ny, "id": -1, "npc": draw_pic, "world": npc_world, "event": e})

	# 排序：深度 s 升序，同值 x 升序；同格内 building→人物/NPC
	items.sort_custom(func(a, b):
		if not is_equal_approx(a.s, b.s):
			return a.s < b.s
		if not is_equal_approx(a.cx, b.cx):
			return a.cx < b.cx
		if a.layer != b.layer:
			return a.layer < b.layer
		if a.has("follower_idx") != b.has("follower_idx"):
			return a.has("follower_idx")
		return false)

	for it in items:
		if it.has("npc"):
			_draw_npc_item(it)
		elif it.has("follower_idx"):
			_draw_follower_item(it)
		else:
			_draw_item(it)

## 事件分类返回 active / item / pass / ""（无事件号的被动槽）
## cannot_walk 只约束「能否走上去」，不约束主动 / 物品触发：原版主动事件是对着 NPC 按确认，
## 而 NPC 所在格本来就不可走（旧判据把它当「不可触发」，等于主动事件一个都触发不了）。
## 只有「经过」事件要求玩家能踩到该格。
static func _event_kind(e: Dictionary) -> String:
	if int(e.get("event1", -1)) > 0:
		return "active"
	if int(e.get("event2", -1)) > 0:
		return "item"
	if int(e.get("event3", -1)) > 0:
		return "pass" if int(e.get("cannot_walk", 1)) != 1 else ""
	return ""

func _draw_tile(id: int, x: int, y: int, is_player: bool, pickable_layer: bool = false) -> void:
	var frames := atlas.get_frames(id)
	if frames.is_empty():
		return
	var frame_index := 0 if is_player else _last_frame
	var frame: Dictionary = frames[frame_index % frames.size()]
	var tex: Texture2D = atlas.textures[frame.get("atlas", 0)]
	if tex == null:
		return
	var anchor := player_world if is_player else cell_anchor(x, y)
	# 契约 §2.7：目标矩形 = 区域宽高 ÷ tile_scale × S；锚点偏移 = (dx,dy) ÷ tile_scale
	var ts := atlas.tile_scale if atlas else 1.0
	var frame_anchor := Vector2(frame.anchor) / ts
	if is_player and not player_on_ship and data != null and not data.is_submap:
		var man_pic0: int = int(data.man.get("pic0", 2501))
		var per_dir: int = int(data.man.get("per_dir", 7))
		var stand_frames: Array = atlas.get_frames(man_pic0 + player_dir * per_dir)
		if not stand_frames.is_empty():
			var sf: Dictionary = stand_frames[0]
			frame_anchor.y = Vector2(sf.anchor).y / ts
	var top_left: Vector2 = anchor - frame_anchor * S
	var dest := Rect2(top_left, frame.rect.size / ts * S)
	# 非整数缩放和移动时，最外侧采样点偶尔落进图集透明边，露出下一层的亮墙。
	# 只内收源纹理的取样范围，保持拼块的屏幕位置、尺寸和相机补间不变。
	var region: Rect2 = frame.rect
	if data.is_submap and not is_player:
		region = region.grow(-0.03125)
	draw_texture_rect_region(tex, dest, region)
	# 主角与跟随者允许穿透点选，站在物件前面也能继续操作。
	if data.is_submap and pickable_layer and not is_player:
		var ev: Dictionary = _active_cells.get(Vector2i(x, y), {})
		# 水盆一类事件没有独立立绘，直接画在建筑或装饰层。
		_record_sprite(tex, dest, region, ev if int(ev.get("current_pic", 0)) <= 0 else {})

func _draw_item(it: Dictionary) -> void:
	if int(it.layer) == 3 and not player_on_ship and _draw_custom_hero_walk():
		return
	_draw_tile(int(it.id), int(it.x), int(it.y), int(it.layer) == 3, true)

## 古月方源等拥有独立 walk<id>.png 的特殊畅想主角：在大地图与子地图直接渲染专属玄袍行走图。
func _draw_custom_hero_walk() -> bool:
	if Game == null or Game.event_ctx == null:
		return false
	if int(Game.event_ctx.base.get("畅想", -1)) != 684:
		return false
	var sheet: Dictionary = _load_walk_sheet("684", 0)
	if sheet.is_empty():
		return false
	var tex: Texture2D = sheet.get("tex", null) as Texture2D
	if tex == null:
		return false
	var frames_v: Variant = sheet.get("frames", [])
	if not (frames_v is Array) or (frames_v as Array).is_empty():
		return false
	var frames: Array = frames_v
	var dirs: int = maxi(1, int(sheet.get("dirs", 4)))
	var per_dir: int = maxi(1, int(sheet.get("per_dir", 7)))
	var hdir: int = clampi(player_dir, 0, dirs - 1)
	var hstep: int = clampi(player_step, 0, per_dir - 1)
	var idx: int = clampi(hdir * per_dir + hstep, 0, frames.size() - 1)
	var frame: Dictionary = frames[idx] as Dictionary
	var rect := Rect2(
		float(frame.get("x", 0)), float(frame.get("y", 0)),
		float(frame.get("w", 0)), float(frame.get("h", 0)))
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return false
	var f0: Dictionary = frames[0] as Dictionary
	var base_h: float = float(f0.get("dy", f0.get("h", rect.size.y)))
	if base_h <= 1.0:
		base_h = rect.size.y
	var hero_h: float = _hero_logical_height()
	var is_sub: bool = data != null and data.is_submap
	# 原生 1x 像素精灵（~50..72px）在子图上按精确 1.0 倍绘制，保证每个像素点与周边 NPC/地砖 1:1 严格对齐无锯齿拉伸
	var fscale: float = 1.0
	if is_sub:
		if base_h > 76.0 or base_h < 42.0:
			fscale = 60.0 / maxf(1.0, base_h)
	else:
		fscale = hero_h / maxf(1.0, base_h)
	var anchor_off := Vector2(float(frame.get("dx", 0)), float(frame.get("dy", 0)))
	draw_texture_rect_region(tex, Rect2(player_world - anchor_off * fscale * S, rect.size * fscale * S), rect, Color(1, 1, 1, 1), false)
	return true

## 取（并缓存）事件槽精灵：优先 event_sprites.json，未命中则回退当前子图 smap 图集（cp >> 1）。
## 图集尚未就绪（data == null or atlas == null）时不写 null 缓存，防止过早污染缓存。
func _npc_asset(cp: int) -> Variant:
	if _npc_cache.has(cp):
		return _npc_cache[cp]
	var frame: Dictionary = ContentDB.get_event_sprite(cp)
	if not frame.is_empty():
		var image_rel: String = ContentDB.get_event_sprite_image()
		if image_rel != "":
			var tex_path: String = AssetLoader.resolve(image_rel)
			# 导出包里 png 只剩 .import + 导入产物，必须用 ResourceLoader.exists 判存在。
			if ResourceLoader.exists(tex_path):
				var asset: Dictionary = {"tex": load(tex_path), "frame": frame, "tile_scale": 1.0}
				_npc_cache[cp] = asset
				return asset
	if data == null or atlas == null:
		return null
	if data.is_submap:
		var sframes: Array = atlas.get_frames(cp >> 1)
		if not sframes.is_empty():
			var f: Dictionary = sframes[0]
			var aidx: int = int(f.get("atlas", 0))
			if aidx >= 0 and aidx < atlas.textures.size() and atlas.textures[aidx] != null:
				var rect_v: Rect2 = f["rect"]
				var anc_v: Vector2 = f["anchor"]
				var norm_frame: Dictionary = {
					"x": rect_v.position.x,
					"y": rect_v.position.y,
					"w": rect_v.size.x,
					"h": rect_v.size.y,
					"dx": anc_v.x,
					"dy": anc_v.y,
				}
				var smap_asset: Dictionary = {
					"tex": atlas.textures[aidx],
					"frame": norm_frame,
					"tile_scale": atlas.tile_scale,
				}
				_npc_cache[cp] = smap_asset
				return smap_asset
	_npc_cache[cp] = null
	return null

## 画一个 NPC 立绘：锚点 = 该格锚点，按 (dx,dy) / tile_scale 反推左上角，尺寸同比例缩放。
func _draw_npc_item(it: Dictionary) -> void:
	var asset_v: Variant = _npc_asset(int(it.get("npc", -1)))
	if not (asset_v is Dictionary):
		return
	var asset: Dictionary = asset_v
	var tex: Texture2D = asset["tex"]
	if tex == null:
		return
	var frame: Dictionary = asset["frame"]
	var rect := Rect2(float(frame.get("x", 0)), float(frame.get("y", 0)),
		float(frame.get("w", 0)), float(frame.get("h", 0)))
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	var anchor_v: Variant = it.get("world", null)
	var anchor: Vector2 = anchor_v if anchor_v is Vector2 else cell_anchor(int(it["x"]), int(it["y"]))
	var ts: float = maxf(0.001, float(asset.get("tile_scale", 1.0)))
	var fa := Vector2(float(frame.get("dx", 0)), float(frame.get("dy", 0))) / ts
	var dest := Rect2(anchor - fa * S, rect.size / ts * S)
	draw_texture_rect_region(tex, dest, rect)
	_record_sprite(tex, dest, rect, it.event if _event_kind(it.event) == "active" else {})

## 记录当前动画帧和插值位置。只保留可互动对象，以及之后可能遮住它们的前景。
func _record_sprite(tex: Texture2D, dest: Rect2, region: Rect2, ev: Dictionary) -> void:
	if not ev.is_empty():
		_pick_bounds = dest if _pick_stack.is_empty() else _pick_bounds.merge(dest)
	elif _pick_stack.is_empty() or not _pick_bounds.intersects(dest):
		return
	_pick_stack.append({"dest": dest, "region": region, "tex": tex, "event": ev})

## 透明边角仍能点到身后的地面。每张图集只在首次命中时读一次，之后只查一位。
func _opaque_at(tex: Texture2D, pixel: Vector2i) -> bool:
	if not _alpha_masks.has(tex):
		var image := tex.get_image()
		var mask: BitMap
		if image != null and not image.is_empty() and (not image.is_compressed() or image.decompress() == OK):
			mask = BitMap.new()
			mask.create_from_image_alpha(image, 0.1)
		_alpha_masks[tex] = mask
	var alpha: BitMap = _alpha_masks[tex]
	if alpha == null:
		return true
	var sz := alpha.get_size()
	if sz.x <= 0 or sz.y <= 0:
		return false
	var clamped := Vector2i(clampi(pixel.x, 0, sz.x - 1), clampi(pixel.y, 0, sz.y - 1))
	return alpha.get_bitv(clamped)

func active_sprite_at(point: Vector2) -> Dictionary:
	if not _pick_bounds.has_point(point):
		return {}
	for i in range(_pick_stack.size() - 1, -1, -1):
		var it := _pick_stack[i]
		var dest: Rect2 = it.dest
		if dest.size.x <= 0.0 or dest.size.y <= 0.0 or not dest.has_point(point):
			continue
		var region: Rect2 = it.region
		var src := region.position + (point - dest.position) / dest.size * region.size
		if _opaque_at(it.tex, Vector2i(src.floor())):
			return it.event
	return {}

func active_event_at(cell: Vector2i) -> Dictionary:
	return _active_cells.get(cell, {})

func _sync_npc_tracks() -> void:
	if data == null or not data.is_submap:
		_npc_tracks.clear()
		_npc_tracks_initialized = false
		return
	var next_tracks: Dictionary = {}
	for e_v in events:
		if not (e_v is Dictionary):
			continue
		var e: Dictionary = e_v
		var slot_id: int = int(e.get("slot", -1))
		if slot_id < 0:
			continue
		var cp: int = int(e.get("current_pic", -1))
		var nx: int = int(e.get("x", -1))
		var ny: int = int(e.get("y", -1))
		var cell := Vector2i(nx, ny)
		var target_w: Vector2 = cell_anchor(nx, ny) if (nx > 0 and ny > 0 and data.in_bounds(nx, ny)) else Vector2.ZERO
		if _npc_tracks_initialized and _npc_tracks.has(slot_id) and cp > 0 and nx > 0 and ny > 0 and data.in_bounds(nx, ny):
			var prev: Dictionary = _npc_tracks[slot_id]
			var prev_pic: int = int(prev.get("pic", -1))
			var prev_cell: Vector2i = prev.get("cell", Vector2i(-1, -1))
			var dist: int = absi(nx - prev_cell.x) + absi(ny - prev_cell.y)
			if prev_pic > 0 and prev_cell.x > 0 and prev_cell.y > 0 and cell != prev_cell and dist >= 1 and dist <= 12 and DisplayServer.get_name() != "headless":
				var d: Vector2i = cell - prev_cell
				var mdir: int = 1 if (absi(d.x) >= absi(d.y) and d.x > 0) else (2 if (absi(d.x) >= absi(d.y) and d.x < 0) else (3 if d.y > 0 else 0))
				var start_w: Vector2 = prev.get("cur_w", cell_anchor(prev_cell.x, prev_cell.y))
				next_tracks[slot_id] = {
					"cell": cell, "from_w": start_w, "to_w": target_w, "cur_w": start_w,
					"t": 0.0, "dur": clampf(float(dist) * 0.11, 0.14, 0.55),
					"moving": true, "dir": mdir, "pic": cp,
				}
				continue
		next_tracks[slot_id] = {
			"cell": cell, "from_w": target_w, "to_w": target_w, "cur_w": target_w,
			"t": 0.0, "dur": 0.14, "moving": false, "dir": 0, "pic": cp,
		}
	_npc_tracks = next_tracks
	_npc_tracks_initialized = true

## 加载并缓存队友行走图集（chars/walk%03d.json + .png，缺失回退 walk000f / walk000m）。
func _load_walk_sheet(head_id: String, sex: int) -> Dictionary:
	var clean_id: String = head_id.strip_edges()
	var cache_key: String = "%s_%d" % [clean_id, sex]
	if _walk_cache.has(cache_key):
		var cached_v: Variant = _walk_cache[cache_key]
		return cached_v if cached_v is Dictionary else {}
	var candidates: Array[String] = []
	if clean_id.is_valid_int() and int(clean_id) >= 0:
		candidates.append("walk%03d" % int(clean_id))
	candidates.append("walk000f" if sex == 1 else "walk000m")
	if sex == 1:
		candidates.append("walk000m")
	var result: Dictionary = {}
	for stem in candidates:
		var json_path: String = AssetLoader.resolve("chars/%s.json" % stem)
		var png_path: String = AssetLoader.resolve("chars/%s.png" % stem)
		if not FileAccess.file_exists(json_path) or not ResourceLoader.exists(png_path):
			continue
		var f: FileAccess = FileAccess.open(json_path, FileAccess.READ)
		if f == null:
			continue
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if not (parsed is Dictionary):
			continue
		var pd: Dictionary = parsed
		var frames_v: Variant = pd.get("frames", [])
		if not (frames_v is Array) or (frames_v as Array).is_empty():
			continue
		var tex: Texture2D = load(png_path) as Texture2D
		if tex == null:
			continue
		result = {
			"tex": tex,
			"dirs": int(pd.get("dirs", 4)),
			"per_dir": int(pd.get("per_dir", 7)),
			"frames": frames_v,
		}
		break
	_walk_cache[cache_key] = result
	return result

func _hero_logical_height() -> float:
	if data != null and atlas != null:
		var man_pic0: int = int(data.man.get("pic0", 2501))
		var frames: Array = atlas.get_frames(man_pic0)
		if not frames.is_empty():
			var f0_v: Variant = frames[0]
			if f0_v is Dictionary:
				var r0: Variant = (f0_v as Dictionary).get("rect", Rect2())
				if r0 is Rect2:
					var ts: float = maxf(0.001, atlas.tile_scale)
					var h: float = (r0 as Rect2).size.y / ts
					if h > 1.0:
						return h
	return 55.0 if (data != null and data.is_submap) else 41.0

## 绘制单个跟随队友：锚点 = follower.world，按地图主角参照高度与全局倍率 S 等比缩放。
func _draw_follower_item(it: Dictionary) -> void:
	var fi: int = int(it.get("follower_idx", -1))
	if fi < 0 or fi >= followers.size():
		return
	var f_v: Variant = followers[fi]
	if not (f_v is Dictionary):
		return
	var f: Dictionary = f_v
	var head_id: String = str(f.get("head_id", ""))
	var sex: int = int(f.get("sex", 0))
	var sheet: Dictionary = _load_walk_sheet(head_id, sex)
	if sheet.is_empty():
		return
	var tex: Texture2D = sheet.get("tex", null) as Texture2D
	if tex == null:
		return
	var frames_v: Variant = sheet.get("frames", [])
	if not (frames_v is Array):
		return
	var frames: Array = frames_v
	if frames.is_empty():
		return
	var dirs: int = maxi(1, int(sheet.get("dirs", 4)))
	var per_dir: int = maxi(1, int(sheet.get("per_dir", 7)))
	var fdir: int = clampi(int(f.get("dir", 0)), 0, dirs - 1)
	var fstep: int = clampi(int(f.get("step", 0)), 0, per_dir - 1)
	var idx: int = fdir * per_dir + fstep
	if idx < 0 or idx >= frames.size():
		idx = 0
	var frame_v: Variant = frames[idx]
	if not (frame_v is Dictionary):
		return
	var frame: Dictionary = frame_v
	var rect := Rect2(
		float(frame.get("x", 0)), float(frame.get("y", 0)),
		float(frame.get("w", 0)), float(frame.get("h", 0)))
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var base_h: float = rect.size.y
	var f0_v: Variant = frames[0]
	if f0_v is Dictionary:
		var bh: float = float((f0_v as Dictionary).get("h", 0))
		if bh > 1.0:
			base_h = bh
	var hero_h: float = _hero_logical_height()
	var is_sub: bool = data != null and data.is_submap
	var target_h: float = 55.0 if is_sub else (hero_h * 1.02)
	var fscale: float = target_h / maxf(1.0, base_h)
	var anchor_off := Vector2(float(frame.get("dx", 0)), float(frame.get("dy", 0)))
	var world_v: Variant = f.get("world", Vector2.ZERO)
	var anchor: Vector2 = world_v if world_v is Vector2 else Vector2.ZERO
	draw_texture_rect_region(tex, Rect2(anchor - anchor_off * fscale * S, rect.size * fscale * S), rect, Color(1, 1, 1, 1), false)

## 目标格是否可通行（越界 / 阻挡 / 建筑均不可通行）
func can_walk(nx: int, ny: int) -> bool:
	if _cannot_walk_cells.has(Vector2i(nx, ny)):
		return false
	return data != null and not data.is_blocked(nx, ny)

func _rebuild_cannot_walk_cells() -> void:
	_active_cells.clear()
	_pick_stack.clear()
	queue_redraw()
	_cannot_walk_cells.clear()
	for e in events:
		if not (e is Dictionary):
			continue
		var ev: Dictionary = e
		var x := int(ev.get("x", -1))
		var y := int(ev.get("y", -1))
		if x <= 0 or y <= 0:
			continue
		if _event_kind(ev) == "active":
			_active_cells.get_or_add(Vector2i(x, y), ev)
		var blocked := int(ev.get("cannot_walk", 0)) == 1
		if not blocked and int(ev.get("event3", -1)) <= 0:
			# 原版 SceneCanPass 只按 D0 判阻挡（src: dream_v2_zh.lua:15634-15646），但内容层里有
			# 108 个「带立绘却 D0=0」的槽。主角踩上去时与 NPC 同格同排序键，立绘后画，
			# 看起来就是「人钻到 NPC 模型底下」（2026-12-15 试玩反馈的穿模）。
			# 这里按精灵高度兜底：人物尺寸（帧高 >= 45）一律不可走，小物件（门 / 箱 / 机关）照旧可走。
			var cp := int(ev.get("current_pic", 0))
			if cp > 0:
				var asset: Variant = _npc_asset(cp)
				if asset is Dictionary:
					var asset_d: Dictionary = asset
					var ts_f: float = maxf(0.001, float(asset_d.get("tile_scale", 1.0)))
					if float((asset_d["frame"] as Dictionary).get("h", 0)) / ts_f >= 45.0:
						blocked = true
		if blocked:
			_cannot_walk_cells[Vector2i(x, y)] = true

## 控制器下发：直接设定主角格与世界坐标（补间由控制器完成）
func place_player(cell: Vector2i, world: Vector2) -> void:
	player_cell = cell
	player_world = world
	_update_ship_state()
	queue_redraw()

## 按主角当前所在格判定是否位于大地图水面（踏入水面自动乘船，上岸自动切回陆行）
func _update_ship_state() -> void:
	if data == null or data.is_submap:
		player_on_ship = false
		return
	var sample := world_to_cell(player_world) if player_moving else player_cell
	sample.x = clampi(sample.x, 0, data.size - 1)
	sample.y = clampi(sample.y, 0, data.size - 1)
	player_on_ship = data.is_main_water(sample.x, sample.y)

func advance_step() -> void:
	var per_dir: int = int(data.man.get("per_dir", 7)) if data != null else 7
	if per_dir <= 1:
		player_step = 0
		return
	player_step = 1 + (player_step % (per_dir - 1))
