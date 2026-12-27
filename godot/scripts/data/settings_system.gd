## 设置项持久化（里程碑一：音量 / 倍率 / 全屏等）
## 存档位置 user://settings.json；真实设置面板接入后通过 apply() 即时生效。
class_name SettingsSystem
extends RefCounted

const SETTINGS_PATH := "user://settings.json"

# 仅探索使用的物理单键。Esc、方向键与互动键始终保留。
const EXPLORATION_SHORTCUTS := {
	"return_home": ["回寻梦阁", KEY_H],
	"quick_save": ["存档", KEY_F5],
	"quick_load": ["读档", KEY_L],
	"explore_transport": ["马车", KEY_NONE],
	"explore_minimap": ["舆图", KEY_NONE],
	"explore_system": ["系统", KEY_NONE],
	"explore_bag": ["物品", KEY_NONE],
	"explore_kungfu": ["武功", KEY_NONE],
	"explore_equip": ["装备", KEY_NONE],
	"explore_attr": ["属性", KEY_NONE],
}
const RESERVED_KEYS := [KEY_ESCAPE, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT,
	KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META,
	KEY_TAB, KEY_F2, KEY_CAPSLOCK, KEY_NUMLOCK, KEY_SCROLLLOCK, KEY_PRINT, KEY_PAUSE]

var exploration_bindings: Dictionary = {}

func shortcut_code(action: String) -> int:
	return int(exploration_bindings.get(action, EXPLORATION_SHORTCUTS[action][1]))

func shortcut_label(action: String) -> String:
	var code := shortcut_code(action)
	return "未绑定" if code == KEY_NONE else OS.get_keycode_string(code)

func shortcut_error(action: String, code: int) -> String:
	if code == KEY_NONE:
		return "" if EXPLORATION_SHORTCUTS[action][1] == KEY_NONE else "该常用快捷键需要保留"
	if code in RESERVED_KEYS or OS.get_keycode_string(code).is_empty():
		return "该键保留给基础操作，请换一个键"
	for other: String in EXPLORATION_SHORTCUTS:
		if other != action and shortcut_code(other) == code:
			return "已绑定「%s」，请换一个键" % EXPLORATION_SHORTCUTS[other][0]
	return ""

func set_shortcut(action: String, code: int) -> String:
	var error := shortcut_error(action, code)
	if error.is_empty():
		exploration_bindings[action] = code
		apply_shortcuts()
		save()
	return error

func reset_shortcuts() -> void:
	exploration_bindings.clear()
	apply_shortcuts()
	save()

func apply_shortcuts() -> void:
	for action: String in EXPLORATION_SHORTCUTS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		var code := shortcut_code(action)
		if code != KEY_NONE:
			var event := InputEventKey.new()
			event.physical_keycode = code
			InputMap.action_add_event(action, event)

# 旧版设置缺少此字段时使用默认。逐项验证，拒绝重复及保留键。
func _load_shortcuts(raw: Variant) -> void:
	exploration_bindings.clear()
	if raw is Dictionary:
		# 先验证完整候选，支持两项合法互换且不丢失已保存值。
		for action: String in EXPLORATION_SHORTCUTS:
			var value: Variant = raw.get(action)
			if value is float or value is int:
				exploration_bindings[action] = int(value)
		for action: String in EXPLORATION_SHORTCUTS:
			if not shortcut_error(action, shortcut_code(action)).is_empty():
				exploration_bindings.clear()
				break
	apply_shortcuts()

var master_volume: int = 80  # 主音量 0..100
var music_volume: int = 64   # 音乐音量 0..100
var sfx_volume: int = 64    # 音效音量 0..100
var zoom: int = 2           # 全局倍率 S（4× 贴图配 S=2；契约 §2.7）
var fullscreen: bool = false
var show_minimap: bool = true
var minimap_size: int = 30  # Sys.MapSize
## 贴图精度：hd=4× 高清图集，1x=原始 1× 图集（契约 §2.7）。
## 默认 1x：用户实机反馈 4× 重制贴图观感不如原版原始素材，先用原始素材跑通，设置面板可切回 hd。
var precision: String = "1x"

## 喊招语音包（Sys.Shoutlang）：1 国语=guo / 2 粤语=yue / 3 台湾腔=tai / 4 四川话=sch / 5 东北话=dbh
var shoutlang: int = 1
## 喊招模式（Sys.Shouting）：0 不喊 / 1 全部 / 2 天外+实际威力>1000 / 3 只天外
var shouting: int = 2
## 走路方式（Sys.WalkKind）：0 连续 / 1 逐键（原版金群风格）
var walk_kind: int = 0
## 安卓触控移动方式：0 虚拟摇杆（关闭点地寻路，防误触）/ 1 点击寻路（隐藏摇杆）/ 2 双模共存（摇杆区防误触）
var touch_move_mode: int = 0
## 跟随人数上限：大地图 Sys.FallowNum=6；场景内最多 2 人
var follow_main: int = 6
var follow_sub: int = 2
## 主循环每帧毫秒数（Sys.FrameRate=30）；战斗节拍延迟（Sys.BattleDelay=30）
var frame_ms: int = 30
var battle_delay_ms: int = 30

func load() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		_load_shortcuts({})
		return
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		_load_shortcuts({})
		return
	_load_shortcuts(parsed.get("exploration_bindings", {}))
	master_volume = int(parsed.get("master_volume", master_volume))
	music_volume = int(parsed.get("music_volume", music_volume))
	sfx_volume = int(parsed.get("sfx_volume", sfx_volume))
	zoom = int(parsed.get("zoom", zoom))
	fullscreen = bool(parsed.get("fullscreen", fullscreen))
	show_minimap = bool(parsed.get("show_minimap", show_minimap))
	minimap_size = int(parsed.get("minimap_size", minimap_size))
	var prec := str(parsed.get("precision", precision))
	precision = "1x" if prec == "1x" else "hd"
	shoutlang = int(parsed.get("shoutlang", shoutlang))
	shouting = int(parsed.get("shouting", shouting))
	walk_kind = int(parsed.get("walk_kind", walk_kind))
	touch_move_mode = clampi(int(parsed.get("touch_move_mode", touch_move_mode)), 0, 2)
	follow_main = int(parsed.get("follow_main", follow_main))
	follow_sub = int(parsed.get("follow_sub", follow_sub))
	frame_ms = int(parsed.get("frame_ms", frame_ms))
	battle_delay_ms = int(parsed.get("battle_delay_ms", battle_delay_ms))

func save() -> void:
	var data := {
		"master_volume": master_volume,
		"music_volume": music_volume,
		"sfx_volume": sfx_volume,
		"zoom": zoom,
		"fullscreen": fullscreen,
		"show_minimap": show_minimap,
		"minimap_size": minimap_size,
		"precision": precision,
		"shoutlang": shoutlang,
		"shouting": shouting,
		"walk_kind": walk_kind,
		"touch_move_mode": touch_move_mode,
		"follow_main": follow_main,
		"follow_sub": follow_sub,
		"frame_ms": frame_ms,
		"battle_delay_ms": battle_delay_ms,
		"exploration_bindings": exploration_bindings,
	}
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "  "))
	f.close()

## 应用到音频总线（主/音乐/音效）与窗口
func apply() -> void:
	_set_bus("Master", master_volume)
	_set_bus("Music", music_volume)
	_set_bus("SFX", sfx_volume)
	if MobileUI.active:
		return
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

func _set_bus(bus: String, vol: int) -> void:
	var idx := AudioServer.get_bus_index(bus)
	if idx < 0:
		return
	AudioServer.set_bus_volume_db(idx, linear_to_db(clamp(float(vol) / 100.0, 0.0001, 1.0)))
	AudioServer.set_bus_mute(idx, vol <= 0)

func music_db() -> float:
	return linear_to_db(clamp(float(music_volume) / 100.0, 0.0001, 1.0))
