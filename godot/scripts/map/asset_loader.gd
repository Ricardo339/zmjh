## 资源解析与图集加载器
## 契约 §3：资源全部走 res://assets/...；本类负责在真实资产缺失时回退到工程内合成 fixture，
## 业务代码不得硬编码 fixture 路径，资产到位后无需改代码即可切换。
class_name AssetLoader
extends RefCounted

const ASSETS_DIR := "res://assets/"
const FIXTURE_DIR := "res://assets_fixture/"

## 解析相对路径：优先 res://assets/<rel>，缺失时回退 res://assets_fixture/<rel>
## 注意：导出包里被导入的资源（png/ogg/wav/ttf/ogv）只剩 `.import` + 导入产物，
## 原始文件不再存在，`FileAccess.file_exists` 会返回 false；必须同时用 `ResourceLoader.exists`
## 走导入重映射表判定，否则导出后所有贴图与音频都会解析失败。
static func resolve(rel: String) -> String:
	var path := ASSETS_DIR + rel
	if FileAccess.file_exists(path) or ResourceLoader.exists(path):
		return path
	return FIXTURE_DIR + rel

## 直接按相对路径加载纹理（不存在返回 null）
static func load_texture(rel: String) -> Texture2D:
	var path := resolve(rel)
	if ResourceLoader.exists(path):
		return load(path)
	return null

## 按候选相对路径顺序取第一张存在的纹理（新素材优先，旧资产兜底）；全部缺失返回 null
static func load_first(candidates: PackedStringArray) -> Texture2D:
	for rel in candidates:
		var path := resolve(rel)
		if ResourceLoader.exists(path):
			return load(path)
	return null

## 加载一个贴图组图集（契约 §2.1）
## 返回 AtlasData：items[id] = 帧数组，每帧 { rect: Rect2, anchor: Vector2, atlas: int }
static func load_atlas(group: String) -> AtlasData:
	var data := AtlasData.new()
	var json_path := resolve("tex/%s/atlas.json" % group)
	if not FileAccess.file_exists(json_path):
		push_warning("Atlas json not found: " + json_path)
		return data

	var f := FileAccess.open(json_path, FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Atlas json invalid: " + json_path)
		return data

	data.tile_scale = float(parsed.get("tile_scale", 1.0))

	# 图集本体：单图集 size 字段；拆分图集 atlases 数组
	if parsed.has("atlases"):
		for entry in parsed["atlases"]:
			var tex_path := resolve("tex/%s/%s" % [group, entry.get("file", "atlas.png")])
			data.textures.append(load(tex_path) if ResourceLoader.exists(tex_path) else null)
	else:
		var tex_path := resolve("tex/%s/atlas.png" % group)
		data.textures.append(load(tex_path) if ResourceLoader.exists(tex_path) else null)

	var items: Dictionary = parsed.get("items", {})
	for id_key in items:
		var entry: Dictionary = items[id_key]
		var frames: Array = []
		for frame in entry.get("frames", []):
			var rect := Rect2(
				float(frame.get("x", 0)), float(frame.get("y", 0)),
				float(frame.get("w", 0)), float(frame.get("h", 0)))
			var anchor := Vector2(float(frame.get("dx", 0)), float(frame.get("dy", 0)))
			frames.append({
				"rect": rect,
				"anchor": anchor,
				"atlas": int(frame.get("atlas", 0)),
			})
		data.items[String(id_key)] = frames
		var s_key := String(id_key)
		if s_key.is_valid_int():
			data.items_int[int(s_key)] = frames
	return data


## 图集解析结果（内部类，便于渲染器按 id 取帧）
class AtlasData:
	var items: Dictionary = {}
	var items_int: Dictionary = {}
	var textures: Array = []
	var tile_scale: float = 1.0   # 高倍贴图倍率（契约 §2.7），缺省 1

	func get_frames(id: int) -> Array:
		if not items_int.is_empty():
			return items_int.get(id, [])
		return items.get(str(id), [])

	func get_frame(id: int, frame_index: int) -> Dictionary:
		var frames := get_frames(id)
		if frames.is_empty():
			return {}
		return frames[posmod(frame_index, frames.size())]
