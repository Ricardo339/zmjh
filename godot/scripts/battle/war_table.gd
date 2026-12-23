class_name BattleWarTable
extends RefCounted
## 原版 WAR 战斗定义表（CC.WarData_S，444 字节/条，src: dream_v2_zh.lua:58482-58498）。
## 数据来源：明文只读产物 war.data.plain 经一次性转换写入同目录 war_table.json（行号即 warid；
## 原版 WarLoad 用 `LoadFile(data, CC.WarFile, warid * CC.WarDataSize, CC.WarDataSize)` 按 0 基行号取）。
## 字段：地图(战场序号) / 经验 / 音乐；手动参战 30（选人界面预选名单）；自动参战 30（按队伍顺序自动加入）；
## 我方X/Y 30；敌人 30（>0 才参战）；敌方X/Y 30。
## 注意：原版 Lua 的 "手动参战" 与 "自动参战" 命名与旧字段名审计稿相反（旧稿把 24.. 叫「动手反击」、
## 84.. 叫「自动反击」），本表按 Lua 结构体定义纠正，勿混用旧名。

const TABLE_PATH := "res://scripts/battle/war_table.json"
const FIELD_KEYS: Array = ["id", "code", "map", "exp", "music"]
const ARRAY_KEYS: Array = ["manual", "auto", "ally_x", "ally_y", "enemies", "enemy_x", "enemy_y"]

static var _loaded := false
static var _rows: Array = []

static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(TABLE_PATH):
		push_error("BattleWarTable: 缺少 %s（请从明文产物 war.data.plain 重新生成）" % TABLE_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TABLE_PATH))
	if not (parsed is Dictionary) or not (parsed.get("fights", null) is Array):
		push_error("BattleWarTable: %s 结构不合法" % TABLE_PATH)
		return
	for raw in parsed.get("fights", []):
		if not (raw is Dictionary):
			continue
		var row: Dictionary = {}
		for k in FIELD_KEYS:
			row[k] = int(raw.get(k, 0))
		row["name"] = String(raw.get("name", ""))
		for k in ARRAY_KEYS:
			var src: Variant = raw.get(k, [])
			var arr: Array = []
			if src is Array:
				for v in src:
					arr.append(int(v))
			row[k] = arr
		_rows.append(row)

## 表内记录的条数（原版 335，合法 warid 为 0..334）。
static func count() -> int:
	_ensure()
	return _rows.size()

static func has_war(warid: int) -> bool:
	_ensure()
	return warid >= 0 and warid < _rows.size()

## 返回该 warid 的字段表（深拷贝，调用方可改副本做 WarLoad 特例覆盖）；越界返回 {}。
static func get_war(warid: int) -> Dictionary:
	_ensure()
	if warid < 0 or warid >= _rows.size():
		return {}
	return _rows[warid].duplicate(true)
