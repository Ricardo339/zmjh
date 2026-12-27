## 音频管理器（autoload 名 AudioManager）
## 负责 BGM 场景映射、交叉淡入淡出、音效池、招式语音匹配、视频播放器接入。
## 音乐映射规则见 `assets/audio/audio_manifest.json`（场景编号=音乐编号；开场 170 / 大地图 171 / 通关 172；
## 战场随机 211–220；固定战场 200–210）。缺曲 / 缺音效时静默跳过，不报错。
extends Node

const BGM_DIR := "audio/bgm"
const SFX_DIR := "audio/sfx"
const SHOUT_DIR := "audio/shout"
const SFX_POOL := 4

## Sys.Shoutlang → 语音包目录：1 国语=guo / 2 粤语=yue / 3 台湾腔=tai / 4 四川话=sch / 5 东北话=dbh
const SHOUT_PACKS := {1: "guo", 2: "yue", 3: "tai", 4: "sch", 5: "dbh"}

var bgm_player: AudioStreamPlayer
var _bgm_tween: Tween = null
var _sfx_pool: Array[AudioStreamPlayer] = []
var _bgm_id := ""
var _pre_battle_bgm_id: int = -1
var _pre_battle_bgm_name: String = ""
var _has_pre_battle_bgm: bool = false
var _in_battle_bgm: bool = false

func _ready() -> void:
	_ensure_buses()
	bgm_player = AudioStreamPlayer.new()
	bgm_player.bus = "Music"
	bgm_player.finished.connect(_on_bgm_finished)
	add_child(bgm_player)
	for i in SFX_POOL:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_sfx_pool.append(p)
	apply_volumes()

# ---------------- 总线与音量 ----------------

func _ensure_buses() -> void:
	if AudioServer.get_bus_index("Music") < 0:
		var idx := AudioServer.get_bus_count()
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, "Music")
	if AudioServer.get_bus_index("SFX") < 0:
		var idx := AudioServer.get_bus_count()
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, "SFX")

func apply_volumes() -> void:
	if Game.settings:
		Game.settings.apply()

# ---------------- BGM 场景映射 ----------------

## 主菜单（开场）GAME170
func play_main_menu_bgm() -> void:
	play_bgm("GAME170")

## 大地图探索 GAME171
func play_main_map_bgm() -> void:
	play_bgm("GAME171")

## 子地图按原版游戏场景编号配乐：bgm/GAME<id>.ogg（场景音乐编号=场景编号）；缺曲静默不报错。
func play_submap_bgm(game_id: String) -> void:
	if game_id == "":
		return
	play_bgm("GAME%s" % game_id)

## 通关 GAME172（通关流程尚未实现，播放器接口先就位）
func play_ending_bgm() -> void:
	play_bgm("GAME172")

## 战场：固定战场按编号（200–210）；否则随机 GAME211–220
func play_battle_bgm(fixed_id: String = "") -> void:
	if not _in_battle_bgm:
		if _bgm_id != "":
			_has_pre_battle_bgm = true
			_pre_battle_bgm_name = _bgm_id
			var digits: String = _bgm_id.strip_edges().trim_prefix("GAME")
			_pre_battle_bgm_id = int(digits) if digits.is_valid_int() else -1
		else:
			_has_pre_battle_bgm = false
			_pre_battle_bgm_name = ""
			_pre_battle_bgm_id = -1
	_in_battle_bgm = true
	if fixed_id != "":
		_play_bgm_internal(fixed_id)
		return
	var n := randi_range(211, 220)
	_play_bgm_internal("GAME%d" % n)

## 退出战斗时恢复战前探索 BGM；若战前无活动 BGM 则停止战斗 BGM
func restore_pre_battle_bgm() -> void:
	if not _in_battle_bgm:
		return
	_in_battle_bgm = false
	var target_name: String = _pre_battle_bgm_name
	var target_id: int = _pre_battle_bgm_id
	var had_prev: bool = _has_pre_battle_bgm
	_pre_battle_bgm_id = -1
	_pre_battle_bgm_name = ""
	_has_pre_battle_bgm = false
	if had_prev and (target_id >= 0 or not target_name.is_empty()):
		var restore_key: String = target_name if not target_name.is_empty() else str(target_id)
		play_bgm(restore_key)
	else:
		stop_bgm()

## 按音乐 id 播放；同曲不重复切；缺文件静默停止
func play_bgm(bgm_id: String) -> void:
	_in_battle_bgm = false
	_has_pre_battle_bgm = false
	_pre_battle_bgm_id = -1
	_pre_battle_bgm_name = ""
	_play_bgm_internal(bgm_id)

func _play_bgm_internal(bgm_id: String) -> void:
	var norm := _normalize_bgm_id(bgm_id)
	if norm == _bgm_id and bgm_player.playing:
		return
	if _bgm_tween != null and _bgm_tween.is_valid():
		_bgm_tween.kill()
		_bgm_tween = null
	var path := AssetLoader.resolve("%s/%s.ogg" % [BGM_DIR, norm])
	if not ResourceLoader.exists(path):
		_bgm_id = ""
		bgm_player.stop()
		return
	var stream: AudioStream = load(path)
	if stream == null:
		_bgm_id = ""
		bgm_player.stop()
		return
	_enable_stream_loop(stream)
	_bgm_id = norm
	bgm_player.stream = stream
	bgm_player.volume_db = -40.0
	bgm_player.play()
	_bgm_tween = create_tween()
	_bgm_tween.tween_property(bgm_player, "volume_db", 0.0, 0.4)

static func _enable_stream_loop(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD

func _on_bgm_finished() -> void:
	if _bgm_id.is_empty() or bgm_player == null or bgm_player.stream == null:
		return
	bgm_player.volume_db = 0.0
	bgm_player.play()

## 归一化音乐 id：接受 "GAME170" / "170" / "0"，统一输出零填充到 2 位的 "GAME<NN>"。
## 资产侧 0..99 是两位补零（`GAME00.ogg` … `GAME99.ogg`），不补零会静默找不到曲子。
static func _normalize_bgm_id(raw: String) -> String:
	var digits := raw.strip_edges().trim_prefix("GAME")
	if digits.is_valid_int():
		return "GAME%02d" % int(digits)
	return raw

## 停止 BGM（切场景等）
func stop_bgm() -> void:
	_in_battle_bgm = false
	_bgm_id = ""
	if _bgm_tween != null and _bgm_tween.is_valid():
		_bgm_tween.kill()
		_bgm_tween = null
	bgm_player.stop()

# ---------------- 音效 / 语音 ----------------

## 播放一个音效（Atk*/E*）；缺失跳过
func play_sfx(sfx_id: String) -> void:
	var path := AssetLoader.resolve("%s/%s.wav" % [SFX_DIR, sfx_id])
	if not ResourceLoader.exists(path):
		return
	var stream: AudioStream = load(path)
	if stream == null:
		return
	var p := _free_sfx_player()
	p.stream = stream
	p.play()

## 当前设置选中的语音包目录（Sys.Shoutlang 映射）；非法值回退国语 guo。
func current_shout_pack() -> String:
	var code := 1
	if Game and Game.settings:
		code = int(Game.settings.shoutlang)
	return SHOUT_PACKS.get(code, "guo")

## 按配音集 + 武功名匹配招式语音（src: dream_v2_zh.lua:23873-23914 / 171039-171070）。
## voice_sex：0 男 / 1 女 / -1 未指定（兼容旧调用，先男后女）。
## 指定性别时只播放该性别文件，缺失不回退另一种性别（与原版一致）。
func play_shout(voice_set: String, skill_name: String, voice_sex: int = -1) -> bool:
	var prefixes: Array = ["男", "女"]
	if voice_sex == 0:
		prefixes = ["男"]
	elif voice_sex == 1:
		prefixes = ["女"]
	for prefix in prefixes:
		var path := AssetLoader.resolve("%s/%s/%s-%s.ogg" % [SHOUT_DIR, voice_set, prefix, skill_name])
		if ResourceLoader.exists(path):
			var stream: AudioStream = load(path)
			if stream != null:
				var p := _free_sfx_player()
				p.stream = stream
				p.play()
				return true
	return false

func _free_sfx_player() -> AudioStreamPlayer:
	for p in _sfx_pool:
		if not p.playing:
			return p
	return _sfx_pool[0]
