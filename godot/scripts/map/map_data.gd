## 地图数据加载（契约 §2.2；Task 2/3 唯一基准）
## earth/surface/building/buildx/buildy：int16 小端，size×size，行优先 index=y*size+x；
## 贴图 id 已 ÷2，0 = 无贴图。
## 主地图：building.bin 仅在建筑锚点格非零（绘制直读，单次绘制）；
##        buildx/buildy 记录每个占地格指向的锚点坐标（仅用于碰撞阻挡与占位中点深度排序）。
## blocked：uint8，1 = 不可通行。
class_name MapData
extends RefCounted

var map_name: String = "main"
var map_rel: String = "maps/main/map.json"
var size: int = 480
var cell_w: int = 36
var cell_h: int = 18
var tile_group: String = "mmap"
var building_rule: String = "direct"
## 子地图 buildx/buildy 为高度层【推断】，不参与主地图式建筑占位查表。
var building_direct: bool = false
var man: Dictionary = {}
var start: Vector2i = Vector2i(240, 240)

var earth := PackedInt32Array()
var surface := PackedInt32Array()
var building := PackedInt32Array()
var build_x := PackedInt32Array()
var build_y := PackedInt32Array()
var blocked := PackedByteArray()
## 主地图建筑锚点的占位中点深度 s = (min_s + max_s) / 2.0；非锚点或无占位记 -1.0。
var _building_sort_s := PackedFloat32Array()
## 事件索引层（原版层 3）：值 = 该格事件槽序号，-1 = 无。子地图 map.json 顶层字段，不在 layers 里。
var event_index := PackedInt32Array()
## 是否子地图：原版水地形判据只作用于子地图（GetS(JY.SubScene, ...)），主地图走 MMapBoat。
var is_submap := false

## 原版 SceneCanPass（src: dream_v2.lua:15634）第三条判据：CC.SceneWater[earth] ~= nil → 不可通行。
## 表来自 src: dream_v2.lua:56691-56707；原表按偶数步进存原始值，而本工程图层 id 已 ÷2，
## 故水地形 id = 原始值 >> 1。
const WATER_RAW_RANGES := [
	[358, 362], [374, 380], [458, 464], [506, 610], [818, 824],
	[838, 838], [934, 936], [1016, 1022], [1324, 1348],
]
## 主地图水面 earth id（已 ÷2）：CC.MMapBoat（src: dream_v2_zh.lua:56678-56689）
## 原始偶数区间 {358..362, 374..380, 458..464, 506..610, 612..670, 1016..1022}；
## 仅用于主地图自动切船与小地图着色，不改变主地图通行性（可自由行船）。
const MAIN_WATER_RANGES := [
	[179, 181], [187, 190], [229, 232], [253, 335], [508, 511],
]
var _water_ids := {}
var _main_water_ids := {}

func load(rel: String = "maps/main/map.json") -> bool:
	map_rel = rel
	var json_path := AssetLoader.resolve(map_rel)
	if not FileAccess.file_exists(json_path):
		push_error("Map json not found: " + json_path)
		return false
	var f := FileAccess.open(json_path, FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Map json invalid: " + json_path)
		return false

	map_name = parsed.get("name", map_name)
	size = int(parsed.get("size", size))
	cell_w = int(parsed.get("cell_w", cell_w))
	cell_h = int(parsed.get("cell_h", cell_h))
	tile_group = parsed.get("tile_group", tile_group)
	building_rule = parsed.get("building_rule", building_rule)
	building_direct = building_rule.find("【推断】") >= 0
	man = parsed.get("man", {})
	if parsed.has("start"):
		var st: Dictionary = parsed["start"]
		start = Vector2i(int(st.get("x", start.x)), int(st.get("y", start.y)))

	var layers: Dictionary = parsed.get("layers", {})
	is_submap = map_rel.begins_with("maps/sub/")
	earth = _read_int16(layers.get("earth", "earth.bin"))
	surface = _read_int16(layers.get("surface", "surface.bin"))
	building = _read_int16(layers.get("building", "building.bin"))
	build_x = PackedInt32Array()
	build_y = PackedInt32Array()
	if not is_submap and not building_direct:
		build_x = _read_int16_opt(layers.get("buildx", "buildx.bin"))
		build_y = _read_int16_opt(layers.get("buildy", "buildy.bin"))
	blocked = _read_u8(parsed.get("blocked", "blocked.bin"))
	event_index = _read_int16_opt(parsed.get("event_index", "event_index.bin"))
	_build_building_sort_depth()
	_build_water_ids()
	return true

## 可选图层：缺失时静默返回空数组（事件索引层并非每张图都有）。
func _read_int16_opt(file_name: String) -> PackedInt32Array:
	var path := _bin_path(file_name)
	if not FileAccess.file_exists(path):
		return PackedInt32Array()
	return _read_int16(file_name)

## 预计算主地图每个建筑锚点的占位中点深度 s = (min_s + max_s) * 0.5：
## 多格建筑锚点位于 (maxx, maxy)，直接按锚点 s 排序会让建筑遮挡站在其侧翼前方的主角；
## 用 buildx/buildy 覆盖范围的中点 s 排序，同时兼容 1x 与 4x 贴图。
func _build_building_sort_depth() -> void:
	_building_sort_s = PackedFloat32Array()
	if is_submap or build_x.is_empty() or build_y.is_empty():
		return
	var total := size * size
	var min_s := PackedInt32Array()
	var max_s := PackedInt32Array()
	min_s.resize(total)
	max_s.resize(total)
	min_s.fill(2147483647)
	max_s.fill(-1)
	for y in size:
		var row := y * size
		for x in size:
			var i := row + x
			var ax := build_x[i]
			var ay := build_y[i]
			if ax == 0 and ay == 0:
				continue
			if ax < 0 or ay < 0 or ax >= size or ay >= size:
				continue
			var ai := ay * size + ax
			if building[ai] <= 0:
				continue
			var s := x + y
			if s < min_s[ai]:
				min_s[ai] = s
			if s > max_s[ai]:
				max_s[ai] = s
	_building_sort_s.resize(total)
	for i in total:
		if max_s[i] >= 0:
			_building_sort_s[i] = (min_s[i] + max_s[i]) * 0.5
		else:
			_building_sort_s[i] = -1.0

func _build_water_ids() -> void:
	_water_ids.clear()
	for r in WATER_RAW_RANGES:
		var raw: int = r[0]
		var last: int = r[1]
		while raw <= last:
			_water_ids[raw >> 1] = true
			raw += 2
	_main_water_ids.clear()
	for mr in MAIN_WATER_RANGES:
		var a: int = mr[0]
		var b: int = mr[1]
		for wid in range(a, b + 1):
			_main_water_ids[wid] = true

## 水地形格（仅子地图）。
func is_water(x: int, y: int) -> bool:
	if not is_submap or not in_bounds(x, y):
		return false
	return _water_ids.has(earth[idx(x, y)])

## 主地图水域格（用于自动乘船与小地图水域着色；有桥面/码头 surface>0 时视为陆行）。
func is_main_water(x: int, y: int) -> bool:
	if is_submap or not in_bounds(x, y):
		return false
	var i := idx(x, y)
	if surface[i] > 0:
		return false
	return _main_water_ids.has(earth[i])

## 该格事件槽序号；无事件索引层或越界返回 0。
func event_index_at(x: int, y: int) -> int:
	if event_index.is_empty() or not in_bounds(x, y):
		return 0
	return event_index[idx(x, y)]

## 图层 bin 路径：值含 "/" 视为 assets 下完整相对路径；否则按 map.json 所在目录拼接。
func _bin_path(name: String) -> String:
	if name.find("/") >= 0:
		return AssetLoader.resolve(name)
	var dir := map_rel.get_base_dir().trim_prefix("res://assets/")
	return AssetLoader.resolve("%s/%s" % [dir, name])

func _read_int16(file_name: String) -> PackedInt32Array:
	var out := PackedInt32Array()
	var path := _bin_path(file_name)
	if not FileAccess.file_exists(path):
		push_warning("Layer bin missing: " + path)
		out.resize(size * size)
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	out.resize(size * size)
	for i in size * size:
		# get_16() 返回无符号；图层按契约是 int16 小端，负值（如 building.bin 的 -1）须还原
		var v := int(f.get_16())
		out[i] = v - 65536 if v >= 32768 else v
	f.close()
	return out

func _read_u8(file_name: String) -> PackedByteArray:
	var out := PackedByteArray()
	var path := _bin_path(file_name)
	if not FileAccess.file_exists(path):
		push_warning("Blocked bin missing: " + path)
		out.resize(size * size)
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	out.resize(size * size)
	for i in size * size:
		out[i] = int(f.get_8())
	f.close()
	return out

func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < size and y < size

func idx(x: int, y: int) -> int:
	return y * size + x

## 是否不可通行：越界 / blocked=1 / 建筑占位 / 水地形（子地图）。
## 主地图建筑占位按 buildx/buildy 指向的锚点判定（对齐 MainScene::isBuilding）；
## 子地图对齐原版 SceneCanPass（src: dream_v2.lua:15634）：建筑层 >0 / 事件槽 cannot_walk / CC.SceneWater。
func is_blocked(x: int, y: int) -> bool:
	if not in_bounds(x, y):
		return true
	var i := idx(x, y)
	if blocked[i] != 0:
		return true
	if is_building_blocked(x, y):
		return true
	if is_water(x, y):
		return true
	return false

## 该格是否被建筑占地阻挡（主地图经 buildx/buildy 查锚点，子地图直判 building[i] > 0）。
func is_building_blocked(x: int, y: int) -> bool:
	if not in_bounds(x, y):
		return false
	var i := idx(x, y)
	if not is_submap and not build_x.is_empty() and not build_y.is_empty():
		var bx := build_x[i]
		var by := build_y[i]
		if bx < 0 or by < 0 or bx >= size or by >= size:
			return false
		return building[by * size + bx] > 0
	return building[i] > 0

## 返回占用该格的建筑锚点坐标；无建筑返回 (-1, -1)。
func building_anchor(x: int, y: int) -> Vector2i:
	if not in_bounds(x, y):
		return Vector2i(-1, -1)
	var i := idx(x, y)
	if not is_submap and not build_x.is_empty() and not build_y.is_empty():
		var bx := build_x[i]
		var by := build_y[i]
		if bx >= 0 and by >= 0 and bx < size and by < size and building[by * size + bx] > 0:
			return Vector2i(bx, by)
		return Vector2i(-1, -1)
	return Vector2i(x, y) if building[i] > 0 else Vector2i(-1, -1)

## 该格绘制用建筑贴图 id：仅返回锚定在本格的贴图 id（>0），不做 buildx/buildy 展开，
## 避免多格建筑在每个占位格重复叠画。
func building_id(x: int, y: int) -> int:
	if not in_bounds(x, y):
		return 0
	return maxi(building[idx(x, y)], 0)

## 该格建筑绘制排序深度 s：主地图取占位中点深度，子地图或无占位取 x+y。
func building_depth_s(x: int, y: int) -> float:
	if not in_bounds(x, y):
		return float(x + y)
	if not _building_sort_s.is_empty():
		var ds := _building_sort_s[idx(x, y)]
		if ds >= 0.0:
			return ds
	return float(x + y)

func earth_id(x: int, y: int) -> int:
	return earth[idx(x, y)] if in_bounds(x, y) else 0

func surface_id(x: int, y: int) -> int:
	return surface[idx(x, y)] if in_bounds(x, y) else 0
