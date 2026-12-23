## 事件指令层的过场 / 绘制覆盖层（eventfx）。
##
## 提供原版事件脚本依赖的三个「画面层」能力的最小可靠实现：
##   · 黑幕淡入淡出（lib.ShowSlow / TurnLight / TurnDark → fade()）
##   · 绘制层：FillColor 矩形、DrawStringV / DrawString 文本（add_rect / add_text / clear_*）
##   · 浮动文字（FloatText，由 EventRunner 分步驱动；本层只负责显示与清除）
##
## 生命周期：由 EventRunner 懒创建，挂到 SceneTree.root（CanvasLayer，layer=20），
## 名称为 "EventFxLayer" 并复用；不改 Explore / EventGameplay，真实地图与 UI 节点在其下方照常渲染。
## 坐标系：原版 1600×900 逻辑坐标（CC.ScreenW / CC.ScreenH），按当前视口等比缩放绘制。
## 无头（--headless）下同样可创建、可 await tween，不依赖渲染服务器。
extends CanvasLayer

const UIThemeScript := preload("res://scripts/ui/ui_theme.gd")
const DialogueTextParser := preload("res://scripts/ui/dialogue_text_parser.gd")

var screen_size: Vector2 = Vector2(1600, 900)
## 帧基准：CC.Frame = Sys.FrameRate(ms)。ShowSlow 的参数按「帧数」换算秒数是依据原版调用习惯的推断。
var frame_ms: float = 30.0

var _veil: ColorRect = null
var _fade_tw: Tween = null
var _canvas: Control = null
var _font: Font = null
## 持久绘制项（直到 Cls / TurnLight 清屏）：
##   {"kind":"rect","rect":Rect2,"color":Color}
##   {"kind":"text","pos":Vector2,"text":String,"color":Color,"size":float}
var _items: Array[Dictionary] = []
## 临时绘制项（FloatText / 物品提示；不持久）
var _ephemeral: Array[Dictionary] = []

# 内部控制：_canvas 的 _draw 回调到外层 _paint()（内层类不能静态引用外层私有符号）
class SurfaceCanvas extends Control:
	var layer_ref = null

	func _draw() -> void:
		if layer_ref != null:
			layer_ref._paint(self)

func _ready() -> void:
	layer = 20
	_ensure_ui()

## 懒创建子节点：--script 自测在 SceneTree._initialize 里 add_child 时 root 可能尚未进树，
## _ready 会推迟到主循环首次运行；各入口先调用本函数，保证首帧前也有一致的画面层。
func _ensure_ui() -> void:
	if _veil == null:
		_veil = ColorRect.new()
		_veil.color = Color(0.0, 0.0, 0.0, 0.0)
		_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_veil)
		_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _canvas == null:
		if _font == null:
			_font = UIThemeScript.load_font()
		_canvas = SurfaceCanvas.new()
		_canvas.layer_ref = self
		_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_canvas)
		_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_canvas.resized.connect(func() -> void: _canvas.queue_redraw())
	# _veil 先于 _canvas 添加，确保黑幕之下不再盖死 FillColor / DrawStringV / FloatText。

# ---------------------------------------------------------------- 黑幕

## 淡入淡出：frames = ShowSlow 的帧数参数；to_dark=true 淡出到黑，false 自黑淡入。
## 依据：lib.ShowSlow 是原版引擎原生函数（不在 Lua 脚本里）；脚本里 ShowSlow(20,1)/ShowSlow(50,0) 等
## 配合 Cls()/Darkness 使用（dream_v2_zh.lua:29156-29205 / 31881-31908），故按「帧数」解释。
func fade(frames: float, to_dark: bool, speed: float = 1.0) -> void:
	_ensure_ui()
	if _veil == null:
		return
	if _fade_tw != null and _fade_tw.is_valid():
		_fade_tw.kill()
		_fade_tw = null
	var target := 1.0 if to_dark else 0.0
	if is_equal_approx(_veil.color.a, target):
		return
	var dur := fade_duration(frames, speed)
	if dur <= 0.0 or not is_inside_tree():
		_veil.color = Color(0.0, 0.0, 0.0, target)
		return
	var tw := create_tween()
	_fade_tw = tw
	tw.tween_property(_veil, "color:a", target, dur)
	await tw.finished
	if _fade_tw == tw:
		_fade_tw = null

## 淡入/淡出时长（秒）：frames 按「帧数×CC.Frame(ms)」换算；speed<=0 时返回 0（瞬时）。
func fade_duration(frames: float, speed: float = 1.0) -> float:
	if frames <= 0.0 or speed <= 0.0:
		return 0.0
	return (frames * frame_ms / 1000.0) / speed

## 当前黑幕透明度（测试 / 诊断用）
func veil_alpha() -> float:
	_ensure_ui()
	return _veil.color.a if _veil != null else 0.0

func reset_veil() -> void:
	if _fade_tw != null and _fade_tw.is_valid():
		_fade_tw.kill()
		_fade_tw = null
	_items.clear()
	_ephemeral.clear()
	if _veil != null:
		_veil.color = Color(0.0, 0.0, 0.0, 0.0)
	_refresh()

# ---------------------------------------------------------------- 绘制层

func add_text(x: float, y: float, text: String, color: Color, size: float) -> void:
	_ensure_ui()
	var plain: String = DialogueTextParser.to_plain(text)
	_items.append({"kind": "text", "pos": Vector2(x, y), "text": plain, "color": color, "size": size})
	_refresh()

func add_rect(x1: float, y1: float, x2: float, y2: float, color: Color, alpha: float = 1.0) -> void:
	_ensure_ui()
	var r: Rect2
	if is_zero_approx(x1) and is_zero_approx(y1) and is_zero_approx(x2) and is_zero_approx(y2):
		r = Rect2(Vector2.ZERO, screen_size)
	else:
		r = Rect2(minf(x1, x2), minf(y1, y2), absf(x2 - x1), absf(y2 - y1))
	var c := color
	c.a *= clampf(alpha, 0.0, 1.0)
	_items.append({"kind": "rect", "rect": r, "color": c})
	_refresh()

## FloatText / 物品提示用：只显示一项临时文字（覆盖上一次临时文字）
func set_ephemeral_text(text: String, x: float, y: float, color: Color, size: float) -> void:
	_ensure_ui()
	var plain: String = DialogueTextParser.to_plain(text)
	_ephemeral.clear()
	_ephemeral.append({"kind": "text", "pos": Vector2(x, y), "text": plain, "color": color, "size": size})
	_refresh()

func clear_ephemeral() -> void:
	if _ephemeral.is_empty():
		return
	_ephemeral.clear()
	_refresh()

## Cls()：清事件绘制层（原版还会重绘场景底图，这里底图由场景节点独立保持，无需重绘）
func clear_all() -> void:
	_ensure_ui()
	_items.clear()
	_ephemeral.clear()
	_refresh()

## Cls(x1,y1,x2,y2)：只清矩形范围内的文字项（近似：按文字锚点判断）
func clear_rect(rect: Rect2) -> void:
	_ensure_ui()
	var kept: Array[Dictionary] = []
	for it in _items:
		if String(it.get("kind", "")) == "text" and not rect.has_point(Vector2(it.get("pos", Vector2.ZERO))):
			kept.append(it)
		elif String(it.get("kind", "")) == "rect":
			kept.append(it)
	_items = kept
	_refresh()

func refresh() -> void:
	_ensure_ui()
	_refresh()

func item_count() -> int:
	return _items.size() + _ephemeral.size()

func _refresh() -> void:
	if _canvas != null:
		_canvas.queue_redraw()

## 画布的实际绘制：逻辑坐标 1600×900 等比映射到当前视口
func _paint(c: Control) -> void:
	if _font == null:
		return
	var vs := c.size
	if vs.x <= 0.0 or vs.y <= 0.0 or screen_size.x <= 0.0 or screen_size.y <= 0.0:
		return
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2(vs.x / screen_size.x, vs.y / screen_size.y))
	for it in _items:
		_paint_item(c, it)
	for it2 in _ephemeral:
		_paint_item(c, it2)

func _paint_item(c: Control, it: Dictionary) -> void:
	match String(it.get("kind", "")):
		"rect":
			c.draw_rect(it.get("rect", Rect2()), it.get("color", Color.BLACK), true)
		"text":
			var pos: Vector2 = it.get("pos", Vector2.ZERO)
			var fsize := maxi(1, int(round(float(it.get("size", 39.0)))))
			var text := String(it.get("text", ""))
			if text.is_empty():
				return
			var color: Color = it.get("color", Color(0.93, 0.78, 0.16))
			# 原版 lib.DrawStr(x, y, ...) 的 y 是文字顶部；draw_string 用基线，故加 ascent。
			var asc := _font.get_ascent(fsize)
			c.draw_string(_font, Vector2(pos.x, pos.y + asc), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, color)
