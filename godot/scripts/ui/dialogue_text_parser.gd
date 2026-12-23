## 原版全角控制符对白文本解析器：
## 负责将事件/剧情脚本中的全角颜色、主角名替换、分页、换行、停顿、语速与硬折行 `*`
## 解析为 RichTextLabel 可用的 BBCode、纯文本以及逐字打字机延迟数组。
class_name DialogueTextParser
extends RefCounted

## 颜色全角控制符映射表（对照 chunk_main.json:737-775；空串表示复位默认色）
const COLOR_MAP: Dictionary = {
	"Ｒ": "#FF5252",
	"Ｇ": "#F4C652",
	"Ｗ": "",
	"Ｏ": "#FC9410",
	"Ｌ": "#4ED880",
	"Ｄ": "#5EC4FF",
	"Ｚ": "#C88CFF",
	"Ｙ": "#FFE45E",
	"Ｋ": "#FF9EBB",
	"Ｂ": "#8C8E99",
}

## 语速全角数字 ０-９ 对应的单字打字间隔（秒），默认档位 cur_speed = 1（0.025s）
const SPEED_DELAYS: Array[float] = [
	0.012, 0.025, 0.045, 0.07, 0.10, 0.13, 0.17, 0.22, 0.28, 0.35,
]
const DEFAULT_SPEED: int = 1
const PAUSE_SECONDS: float = 0.35
const SENTENCE_END_CHARS: String = "。！？…\n"

## 解析对白原文为页数组（至少返回 1 页）。
## options 支持：
##   - paginate: bool = true（是否按 `Ｐ` 切页；false 时 `Ｐ` 转为 `\n`）
##   - star_as_newline: bool = false（true 时所有 `*` 转 `\n`；false 时按对白规则处理 `*`/`**`）
## 每页结构：{"bbcode": String, "plain": String, "char_delays": PackedFloat32Array}
static func parse_dialogue(raw: String, hero_name: String = "", options: Dictionary = {}) -> Array[Dictionary]:
	var paginate: bool = bool(options.get("paginate", true))
	var star_as_newline: bool = bool(options.get("star_as_newline", false))
	var resolved_hero: String = _resolve_hero_name(hero_name)

	var pages: Array[Dictionary] = []
	var bb: String = ""
	var plain: String = ""
	var delays: PackedFloat32Array = PackedFloat32Array()
	var cur_color: String = ""
	var cur_speed: int = DEFAULT_SPEED
	var pending_pause: float = 0.0

	var i: int = 0
	var n: int = raw.length()
	while i < n:
		var ch: String = raw.substr(i, 1)
		if ch == "\r":
			if i + 1 < n and raw.substr(i + 1, 1) == "\n":
				i += 1
				continue
			ch = "\n"

		if COLOR_MAP.has(ch):
			var next_color: String = String(COLOR_MAP[ch])
			if next_color != cur_color:
				if not cur_color.is_empty():
					bb += "[/color]"
				cur_color = next_color
				if not cur_color.is_empty():
					bb += "[color=%s]" % cur_color
			i += 1
			continue

		if ch == "ｎ":
			var h_len: int = resolved_hero.length()
			for j in range(h_len):
				var hc: String = resolved_hero.substr(j, 1)
				var hd: float = SPEED_DELAYS[cur_speed] + pending_pause
				pending_pause = 0.0
				delays.append(hd)
				plain += hc
				bb += "[lb]" if hc == "[" else hc
			i += 1
			continue

		if ch == "Ｐ":
			if paginate:
				if not cur_color.is_empty():
					bb += "[/color]"
				pages.append({
					"bbcode": bb,
					"plain": plain,
					"char_delays": delays,
				})
				bb = ""
				plain = ""
				delays = PackedFloat32Array()
				pending_pause = 0.0
				if not cur_color.is_empty():
					bb += "[color=%s]" % cur_color
			else:
				var pd: float = SPEED_DELAYS[cur_speed] + pending_pause
				pending_pause = 0.0
				delays.append(pd)
				plain += "\n"
				bb += "\n"
			i += 1
			continue

		if ch == "Ｈ":
			var nd: float = SPEED_DELAYS[cur_speed] + pending_pause
			pending_pause = 0.0
			delays.append(nd)
			plain += "\n"
			bb += "\n"
			i += 1
			continue

		if ch == "ｐ":
			pending_pause += PAUSE_SECONDS
			i += 1
			continue

		var code: int = ch.unicode_at(0)
		if code >= 0xFF10 and code <= 0xFF19:
			cur_speed = clampi(code - 0xFF10, 0, SPEED_DELAYS.size() - 1)
			i += 1
			continue

		if ch == "*":
			if star_as_newline:
				var sd: float = SPEED_DELAYS[cur_speed] + pending_pause
				pending_pause = 0.0
				delays.append(sd)
				plain += "\n"
				bb += "\n"
				i += 1
				continue
			if i + 1 < n and raw.substr(i + 1, 1) == "*":
				var dd: float = SPEED_DELAYS[cur_speed] + pending_pause
				pending_pause = 0.0
				delays.append(dd)
				plain += "\n"
				bb += "\n"
				i += 2
				continue
			var prev_ch: String = plain.substr(plain.length() - 1, 1) if not plain.is_empty() else ""
			if not prev_ch.is_empty() and SENTENCE_END_CHARS.contains(prev_ch):
				var ed: float = SPEED_DELAYS[cur_speed] + pending_pause
				pending_pause = 0.0
				delays.append(ed)
				plain += "\n"
				bb += "\n"
			i += 1
			continue

		var cd: float = SPEED_DELAYS[cur_speed] + pending_pause
		pending_pause = 0.0
		delays.append(cd)
		plain += ch
		bb += "[lb]" if ch == "[" else ch
		i += 1

	if not cur_color.is_empty():
		bb += "[/color]"
	pages.append({
		"bbcode": bb,
		"plain": plain,
		"char_delays": delays,
	})
	return pages

## 将原文转为带色 BBCode 单串（`Ｐ` 视为 `\n`）。
static func to_bbcode(raw: String, hero_name: String = "", star_as_newline: bool = false) -> String:
	var pages: Array[Dictionary] = parse_dialogue(raw, hero_name, {
		"paginate": false,
		"star_as_newline": star_as_newline,
	})
	return String(pages[0].get("bbcode", ""))

## 将原文清洗为纯文本单串（去除颜色/停顿/语速控制符，`Ｐ` 视为 `\n`）。
static func to_plain(raw: String, hero_name: String = "", star_as_newline: bool = false) -> String:
	var pages: Array[Dictionary] = parse_dialogue(raw, hero_name, {
		"paginate": false,
		"star_as_newline": star_as_newline,
	})
	return String(pages[0].get("plain", ""))

static func _resolve_hero_name(hero_name: String) -> String:
	if not hero_name.is_empty():
		return hero_name
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var game: Node = (ml as SceneTree).root.get_node_or_null("Game")
		if game != null:
			var ctx: Variant = game.get("event_ctx")
			if ctx != null and ctx.has_method("person_name"):
				var nm: String = str(ctx.call("person_name", 0))
				if not nm.is_empty():
					return nm
			var st: Variant = game.get("state")
			if st != null:
				var sn: Variant = st.get("name")
				if sn != null:
					var sname: String = str(sn)
					if not sname.is_empty():
						return sname
	return ""
