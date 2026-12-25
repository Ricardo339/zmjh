extends RefCounted
## UseThing_Type2（武功秘籍）（src: dream_v2_zh.lua:28672-29311）
##
## 流程：可选「换人修炼」确认 → 「谁要修炼X?」+ SelectTeamMenu 选人 →
##   混元功融合 / 九阳三脉替换 / 越女神剑替换（依赖 JY.Wugong 未知字段）→
##   已学 / 武功格已满判定 → 适用判定（CanUseThing）→ 设置「使用人 / 修炼物品 / 物品修炼点数」。
##
## 诚实性约定：
##   1) CanUseThing（use_thing_can_use.gd）已移植；它因工程缺字段而返回 ok=false 时，
##      凡控制流需要该判定才能继续的分支都返回 ok=false 且不改任何状态（上层标【未执行】）。
##   2) JY.Wugong[id]["未知1" / "未知3"] 已由内容层导出（skills.json 的 jy 全字段 → ctx.wugong），
##      混元功融合 / 九阳三脉替换 / 越女神剑替换三段因此可执行；字段缺失时仍返回 ok=false 并写明原因。
##   2b) 自宫确认分支（label_36，L29098-29243）已移植：含固定人物拒绝对白（狄云/虚竹/杨过/张无忌）、
##      JY.Thing[78]["未知6"] 未愈拦截、随机拒绝（math.random(10)<6）、受伤演出文字、
##      性别=2 / 攻击力-25 / 防御力-35 / 强迫队友道德-5 / 休战+10 / 标准主角头像=299；
##      Cls / FillColor / ShowSlow / 昏迷滚动等纯演出省略。
##   3) CC.NetBattle 按单机 0 处理（本工程无联机模式）；match_ID / match_BZ 只实现 NetBattle==0 路径。
##   4) Cls / ShowScreen / FillColor / ShowSlow / 昏迷动画等纯演出调用省略（不改数据）。

var ut: Variant
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const CheatSystemScript := preload("res://scripts/data/cheat_system.gd")

const KF_NUM := 12
## CC.Shemale（src: dream_v2_zh.lua:58306）
const SHEMALE_IDS := [78, 93, 309]
## CC.CLDY（src: dream_v2_zh.lua:58363）
const CLDY_PAIRS := [[607, 129], [592, 593], [155, 156], [556, 556]]

## CC.EVB140..148（src: dream_v2_zh.lua:57817-57825）
const EVB140 := "此物品已经有人修炼，是否换人修炼?"
const EVB142 := "一个人精力有限，无法再修炼武功了"
const EVB143 := "５Ｒ欲练神功　挥刀自宫"
const EVB144 := "２这太惨了吧！先看看再说....Ｈ（翻到下一页）"
const EVB145 := "５Ｒ若不自宫　也可练功"
const EVB146 := "１哈，原来不自宫也能练啊！Ｈ太棒了！！！"
const EVB147 := "修炼此书必须先挥刀自宫，是否仍要修炼?"
const EVB148 := "此人不适合修炼此物品"

func setup(host: Variant) -> void:
	ut = host

func _ret(ok: bool, value: Variant, note: String) -> Dictionary:
	return {"ok": ok, "value": value, "note": note}

func _fail(note: String) -> Dictionary:
	return {"ok": false, "value": null, "note": note}

func run(id: int) -> Dictionary:
	var cur_id: int = id
	var name: String = ut.thing_name(cur_id)

	# ---- src: 28674-28681：已有使用人时先确认换人 ----
	if ut.thing_int(cur_id, "使用人", -1) >= 0:
		var ans: Variant = await ut.ask_yes_no(EVB140)
		if ans == null:
			return _fail("是非框不可用（CC.EVB140）：%s" % String(ut.last_error))
		if not bool(ans):
			# label_85：Cls + ShowScreen 后 return 0（仅清屏，无数据变化）
			return _ret(true, 0, "「%s」已有修炼者，玩家拒绝换人修炼，原版返回 0" % name)

	# ---- src: 28682-28690：选人 ----
	await ut.draw_box("谁要修炼%s?" % name)
	var rv: Variant = await ut.select_team_menu()
	if rv == null:
		return _fail("选人界面不可用：%s" % String(ut.last_error))
	var r: int = int(rv)
	if r <= 0:
		# 原版 r <= 0 → label_76 → return 1
		return _ret(true, 1, "未选择修炼者（SelectTeamMenu 返回 %d），原版返回 1" % r)
	var pid: int = ut.ctx.party_at(r)
	if pid < 0:
		return _fail("队伍第 %d 槽为空，无法确定修炼者" % r)
	var pname: String = ut.ctx.person_name(pid)
	if FangyuanSystemScript.is_fangyuan_unit(pid, ut.ctx.base) and not CheatSystemScript.is_flag("ignore_train_req"):
		await ut.draw_box("异界武林法门与空窍真元格格不入，古月方源无法修炼武侠秘籍「%s」！（请通过探索与天书收集凡蛊解锁蛊术）" % name)
		return _ret(true, 0, "古月方源隔绝武侠体系，无法修炼「%s」" % name)

	# ---- src: 28693-28772：混元功 + 纯阳无极功 → 混元无极功（r==1、id 68/76）----
	# 原版先查 JY.Wugong[177]["未知1"]；当 id 既非 68 也非 76 时无论该判定结果都汇入 label_84，
	# 故只在 id==68/76 时才需要读取该字段，语义等价。
	if r == 1 and (cur_id == 68 or cur_id == 76):
		var w177: Dictionary = _wugong_field(177, "未知1")
		if not bool(w177.get("ok", false)):
			return _fail(String(w177.get("why", "")))
		if int(w177.get("value", -1)) == 0 and ut.has_item(68) and ut.has_item(76):
			var merge_hit: bool = false
			if cur_id == 68 and _person_kf(pid, 99):
				merge_hit = true
			elif cur_id == 76 and _person_kf(pid, 90):
				merge_hit = true
			if merge_hit:
				var sw177: Dictionary = _wugong_set(177, "未知1", 1)
				if not bool(sw177.get("ok", false)):
					return _fail(String(sw177.get("why", "")))
				# src: 28733-28734 QZXS
				await ut.notice("混元功和纯阳无极功融合为混元无极功")
				# src: 28735-28739
				var user68: int = ut.thing_int(68, "使用人", -1)
				if user68 != -1:
					if user68 >= 0:
						ut.pset(user68, "修炼物品", -1)
					ut.set_thing_int(68, "使用人", -1)
				# src: 28741-28745
				cur_id = 68
				ut.set_thing_int(68, "练出武功", 177)
				var rec68: Dictionary = ut.thing(68)
				rec68["名称"] = "混元无极功"
				rec68["物品说明"] = "可以练出混元无极功"
				ut.set_thing_int(68, "需内力", 1200)
				# src: 28746 instruct_32(76, -1)
				var rm: Dictionary = ut.instruct(32, [76, -1])
				if not bool(rm.get("ok", false)):
					return _fail("instruct_32(76, -1) 未执行：%s" % String(rm.get("detail", "")))
				# src: 28747-28758：优先替换 99，否则替换 90
				if _person_kf(pid, 99):
					_replace_kf(pid, 99, 177, 0)
				elif _person_kf(pid, 90):
					_replace_kf(pid, 90, 177, 0)
				# src: 28760-28772：天赋内功 90/99 → 177
				if ut.pget(pid, "天赋内功", 0) == 90:
					ut.pset(pid, "天赋内功", 177)
				if ut.pget(pid, "天赋内功", 0) == 99:
					ut.pset(pid, "天赋内功", 177)

	# ---- src: 28773-28904：九阳三脉替换（r==1、id==83；160/161/162 → 106）----
	# 三支是互斥链：160 条件全中则执行后跳过 161/162；否则依次尝试 161、162。
	if r == 1 and cur_id == 83:
		var jy160: Dictionary = await _jiuyang_one(pid, 160, 1, "九阳神功和少林九阳功一脉相承，是否直接替换？")
		if bool(jy160.get("stop", false)):
			return jy160.get("result", _fail("九阳分支未执行"))
		if not bool(jy160.get("handled", false)):
			var jy161: Dictionary = await _jiuyang_one(pid, 161, 2, "九阳神功和武当九阳功一脉相承，是否直接替换？")
			if bool(jy161.get("stop", false)):
				return jy161.get("result", _fail("九阳分支未执行"))
			if not bool(jy161.get("handled", false)):
				var jy162: Dictionary = await _jiuyang_one(pid, 162, 3, "九阳神功和峨眉九阳功一脉相承，是否直接替换？")
				if bool(jy162.get("stop", false)):
					return jy162.get("result", _fail("九阳分支未执行"))

	# ---- src: 28905-29012：越女神剑替换（r==1、id==298；153/154 → 145）----
	# 两个判定块是顺序关系（原版无论前一分支是否触发都到达 label_7），不互斥。
	if r == 1 and cur_id == 298:
		var yn153: Dictionary = await _yuenv_one(pid, 153, true, "越女神剑和越女剑法一脉相承，是否直接替换？")
		if bool(yn153.get("stop", false)):
			return yn153.get("result", _fail("越女剑分支未执行"))
		var yn154: Dictionary = await _yuenv_one(pid, 154, false, "越女神剑和猿公剑法一脉相承，是否直接替换？")
		if bool(yn154.get("stop", false)):
			return yn154.get("result", _fail("越女剑分支未执行"))

	# ---- src: 29014-29053：是否已学 / 武功格是否已满 ----
	# yes：1=已学该秘籍武功；2=特殊剧情通过；-1=未设（原版 nil）
	var yes: int = -1
	var learned: int = ut.thing_int(cur_id, "练出武功", -1)
	if learned >= 0:
		yes = 0
		var full_2: int = 1
		for i in range(1, KF_NUM + 1):
			var wg: int = ut.pget(pid, "武功%d" % i, 0)
			if wg == learned:
				yes = 1
				break
			if wg == 0:
				full_2 = 0
		if yes == 0 and full_2 == 1:
			# label_27
			await ut.wait_key(EVB142)
			return _ret(true, 0, "%s 的武学栏已满（12 格非空且均非武功 %d），%s" % [pname, learned, EVB142])

	# ---- src: 29055-29256：CC.Shemale[id]==1 的自宫/特殊剧情分支 ----
	if SHEMALE_IDS.has(cur_id) and not CheatSystemScript.is_flag("ignore_train_req"):
		# label_29
		var can_s: Dictionary = _can_use(cur_id, pid)
		if not bool(can_s.get("ok", false)):
			return _can_use_blocked(cur_id, pid, can_s)
		if bool(can_s.get("value", false)):
			var to_34: bool = true
			# label_30：主角身份（match_BZ）直接走特殊对白
			if _match_bz(pid, 3) or _match_bz(pid, 5):
				await ut.say(EVB143)
				await ut.say(EVB144)
				await ut.say(EVB145)
				await ut.say(EVB146)
				yes = 2
				to_34 = false
			# label_32：match_ID(pid, 29) 且再次 CanUseThing 为真 → 田伯光特殊对白
			if to_34 and _match_id(pid, 29):
				var can_29: Dictionary = _can_use(cur_id, pid)
				if not bool(can_29.get("ok", false)):
					return _can_use_blocked(cur_id, pid, can_29)
				if bool(can_29.get("value", false)):
					# label_33
					await ut.say(EVB143)
					await ut.say("２挥刀自宫……老天爷真会跟我田某人开玩笑……挥刀自宫……那也要我有宫可自才行啊……", 29)
					await ut.say("这武功路数倒是适合我，待我将其融入狂风刀法之中", 29)
					ut.pset(pid, "个人觉醒", 1)
					yes = 2
					to_34 = false
			if to_34:
				# label_34 / label_35
				if ut.pget(pid, "性别", -1) == 0:
					var can_35: Dictionary = _can_use(cur_id, pid)
					if not bool(can_35.get("ok", false)):
						return _can_use_blocked(cur_id, pid, can_35)
					if bool(can_35.get("value", false)):
						# label_36：自宫确认与后续流程（src: 29098-29243）
						var zg: Dictionary = await _self_castrate_flow(pid, pname)
						if bool(zg.get("stop", false)):
							return zg.get("result", _fail("自宫分支未执行"))
				# label_66：女性直接提示不适合
				if ut.pget(pid, "性别", -1) == 1:
					await ut.wait_key(EVB148)
					return _ret(true, 0, "%s 性别为女，%s（原版返回 0）" % [pname, EVB148])

	# ---- src: 29257-29270：label_68 适用判定 ----
	if yes != 1:
		var can_main: Dictionary = _can_use(cur_id, pid)
		if not bool(can_main.get("ok", false)):
			return _can_use_blocked(cur_id, pid, can_main)
		if not bool(can_main.get("value", false)) and yes != 2:
			await ut.wait_key("此人不适合修炼此物品")
			return _ret(true, 0, "%s 不适合修炼「%s」（CanUseThing = false，原版返回 0）" % [pname, name])

	# ---- src: 29271-29300：label_70 设置修炼物品 ----
	if ut.thing_int(cur_id, "使用人", -1) == pid:
		# label_71
		return _ret(true, 0, "「%s」已由 %s 修炼中（使用人 == pid），原版返回 0" % [name, pname])
	var prev_book: int = ut.pget(pid, "修炼物品", -1)
	if prev_book >= 0:
		# label_72
		ut.set_thing_int(prev_book, "使用人", -1)
	var old_user: int = ut.thing_int(cur_id, "使用人", -1)
	if old_user >= 0:
		# label_74
		ut.pset(old_user, "修炼物品", -1)
		ut.pset(old_user, "物品修炼点数", 0)
	# label_75
	ut.set_thing_int(cur_id, "使用人", pid)
	ut.pset(pid, "修炼物品", cur_id)
	ut.pset(pid, "物品修炼点数", 0)
	return _ret(true, 1, "%s 开始修炼「%s」（使用人=%d，修炼物品=%d，物品修炼点数=0）" % [
		pname, name, pid, cur_id])

# ------------------------------------------------------------------ 辅助函数（本文件自备）

## JY.Wugong[id][key]（src: dream_v2_zh.lua 多处）：走宿主已接入的武功表（skills.json 的 jy 全字段）
func _wugong_field(wg_id: int, key: String) -> Dictionary:
	if not ut.wugong_has(wg_id, key):
		return {"ok": false, "value": null,
			"why": "JY.Wugong[%d]['%s'] 在武功表里没有该字段，无法判定该条件" % [wg_id, key]}
	return {"ok": true, "value": ut.wugong_int(wg_id, key, 0), "why": ""}

func _wugong_set(wg_id: int, key: String, value: int) -> Dictionary:
	if not ut.wugong_has(wg_id, key):
		return {"ok": false, "value": null,
			"why": "JY.Wugong[%d]['%s'] 在武功表里没有该字段，无法写入" % [wg_id, key]}
	ut.set_wugong_int(wg_id, key, value)
	return {"ok": true, "value": null, "why": ""}

## CanUseThing（src: dream_v2_zh.lua:27197）经宿主判定；不可用时如实阻断
func _can_use(id: int, pid: int) -> Dictionary:
	var res: Variant = ut.can_use_thing(id, pid)
	if not (res is Dictionary):
		return {"ok": false, "value": false, "why": "can_use_thing 未返回结果"}
	return res

func _can_use_blocked(id: int, pid: int, can: Dictionary) -> Dictionary:
	return _fail("适用判定未移植：CanUseThing(%d, %d) 不可用（%s）" % [id, pid, String(can.get("why", ""))])

## PersonKF(id, kf, lv)（src: dream_v2_zh.lua:182706）；lv<0 等价原版 lv==nil
func _person_kf(pid: int, kf: int, lv: int = -1) -> bool:
	for i in range(1, KF_NUM + 1):
		var wg: int = ut.pget(pid, "武功%d" % i, 0)
		if wg <= 0:
			return false
		if wg == kf:
			if lv < 0:
				return true
			var wglv: int = ut.pget(pid, "武功等级%d" % i, 0)
			if lv == 900:
				if lv <= wglv:
					return true
			if wglv == 900 + lv:
				return true
			if wglv == 990 + lv:
				return true
	return false

## ReplaceKF(pid, oldwg, newwg, level)（src: dream_v2_zh.lua:36835）
func _replace_kf(pid: int, old_wg: int, new_wg: int, level: int) -> void:
	var kpid: int = 0 if pid == ut.base_get("畅想", -1) else pid
	for i in range(1, KF_NUM + 1):
		if ut.pget(kpid, "武功%d" % i, 0) == old_wg:
			ut.pset(kpid, "武功%d" % i, new_wg)
			ut.pset(kpid, "武功等级%d" % i, level)
			break

## match_ID(pid, id)（src: dream_v2_zh.lua:48635）—— 单机 CC.NetBattle==0 路径
func _match_id(pid: int, id: int) -> bool:
	if pid == id:
		return true
	if pid == 0:
		if ut.base_get("畅想", -1) == id:
			return true
		return false
	if pid == 615:
		var cx: int = ut.base_get("畅想", -1)
		for pair in CLDY_PAIRS:
			if cx == int(pair[0]) and id == int(pair[1]):
				return true
		return false
	return false

## match_BZ(pid, flag)（src: dream_v2_zh.lua:48734）—— 单机 CC.NetBattle==0 路径；flag<0 等价 nil
func _match_bz(pid: int, flag: int = -1) -> bool:
	if ut.base_get("标准", 0) > 0:
		if pid == 0:
			if flag < 0:
				return true
			if ut.base_get("标准", 0) == flag:
				return true
			return false
		return false
	return false

## 自宫确认与后续（label_36，src: dream_v2_zh.lua:29098-29243）
## 返回 {"stop": bool, "result": Dictionary}：stop=true 时 run() 直接返回 result；
## stop=false 表示已自宫并完成全部数据写入，继续走 label_68 修炼流程。
const ZIGONG_REFUSE_WORDS := [
	"我不想切啊！", "我就是不愿意啊！", "为什么你这么想切了我？", "我还是想做男人。", "喂，别勉强我啊！",
]

func _self_castrate_flow(pid: int, pname: String) -> Dictionary:
	# L29100：确认框；选否 → label_38 return 0
	var ans: Variant = await ut.ask_yes_no(EVB147)
	if ans == null:
		return {"stop": true, "result": _fail("是非框不可用（CC.EVB147）：%s" % String(ut.last_error))}
	if not bool(ans):
		return {"stop": true, "result": _ret(true, 0, "「%s」拒绝自宫（CC.EVB147 选否），原版返回 0" % pname)}
	# L29103-29155：多次读取 JY.Wugong[105]["未知3"]；字段缺失时如实阻断（未改任何状态）
	var w105: Dictionary = _wugong_field(105, "未知3")
	if not bool(w105.get("ok", false)):
		return {"stop": true, "result": _fail(String(w105.get("why", "")))}
	var unknown3_zero: bool = int(w105.get("value", -1)) == 0
	# 固定人物拒绝（只有 未知3 == 0 时才拒绝）
	if _match_id(pid, 37) and unknown3_zero:
		await ut.say("算了，狄兄弟已经吃了那么多苦，还是别勉强他了。")
		return {"stop": true, "result": _ret(true, 0, "狄云拒绝自宫（原版返回 0）")}
	if _match_id(pid, 49) and unknown3_zero:
		await ut.say("阿弥陀佛，这种邪派武功，小僧不会修炼的。", 49)
		return {"stop": true, "result": _ret(true, 0, "虚竹拒绝自宫（原版返回 0）")}
	if _match_id(pid, 58) and unknown3_zero:
		await ut.say("我还要陪龙儿，这武功还是你自己练吧。", 58)
		return {"stop": true, "result": _ret(true, 0, "杨过拒绝自宫（原版返回 0）")}
	if _match_id(pid, 9) and unknown3_zero:
		await ut.say("我是无忌，不是无鸡。", 9)
		return {"stop": true, "result": _ret(true, 0, "张无忌拒绝自宫（原版返回 0）")}
	# L29139-29147：辟邪剑谱已记录自宫者且 105.未知3==0 → 尚未痊愈
	var old_zg: int = ut.thing_int(78, "未知6", -1)
	if old_zg >= 0 and unknown3_zero:
		var zg_name: String = ut.ctx.person_name(old_zg)
		await ut.say("１Ｒ%sＷ自宫后现在仍未痊愈，还是先等一等吧！" % zg_name, 0)
		return {"stop": true, "result": _ret(true, 0, "%s 自宫后尚未痊愈，暂不能自宫（原版返回 0）" % zg_name)}
	# L29148-29156：50%（math.random(10) < 6）随机拒绝（仅 105.未知3==0）
	var roll10: int = ut.random1(10)
	if roll10 < 6 and unknown3_zero:
		var words: Array = ZIGONG_REFUSE_WORDS
		var wi: int = ut.random1(words.size())
		var word: String = String(words[clampi(wi - 1, 0, words.size() - 1)])
		await ut.say("１" + word, pid)
		return {"stop": true, "result": _ret(true, 0, "%s 拒绝自宫：%s（原版返回 0）" % [pname, word])}
	# L29157-29199（label_58）：演出（省略）与数据变更
	await ut.say("６啊！！！！！！Ｒ１好痛！！！！！！", pid)
	ut.pset(pid, "性别", 2)
	if unknown3_zero:
		var atk_res: Dictionary = _add_person_attrib_capped(pid, "攻击力", -25)
		await ut.wait_key(pname + String(atk_res.get("show", "")))
		var def_res: Dictionary = _add_person_attrib_capped(pid, "防御力", -35)
		await ut.wait_key(pname + String(def_res.get("show", "")))
		if pid != 0:
			await ut.notice("你强迫队友自宫，道德下降了")
			var moral: Dictionary = ut.instruct(37, [-5])
			if not bool(moral.get("ok", false)):
				return {"stop": true, "result": _fail("自宫后 instruct_37(-5) 未执行：%s" % String(moral.get("detail", "")))}
		ut.set_thing_int(78, "未知6", pid)
		ut.pset(pid, "休战", ut.pget(pid, "休战", 0) + 10)
	# L29193-29198（label_64）：标准主角头像改为 299（match_BZ(pid) 无 flag）
	if _match_bz(pid):
		ut.pset(pid, "头像代号", 299)
	return {"stop": false, "result": _ret(true, 1, "%s 已挥刀自宫并继续修炼流程" % pname)}

## AddPersonAttrib 的夹取口径（仅攻击力/防御力）：上限 520（match_ID 624 → 620 / 防御 520），下限 0；
## 返回 {"add": int, "show": String}，与 use_thing_effect._add_person_attrib 输出一致。
func _add_person_attrib_capped(pid: int, key: String, value: int) -> Dictionary:
	var old: int = ut.pget(pid, key, 0)
	var cap: int = 520
	if key == "攻击力" and _match_id(pid, 624):
		cap = 620
	var nv: int = clampi(old + value, 0, cap)
	ut.pset(pid, key, nv)
	var add: int = nv - old
	var show: String = ""
	if add > 0:
		show = "%s 增加 %d" % [key, add]
	elif add < 0:
		show = "%s 减少 %d" % [key, -add]
	return {"add": add, "show": show}

## 九阳三脉单支判定（src: 28773-28904 label_84/94/103）。
## 返回 {"stop": bool, "handled": bool, "result": Dictionary}：
##   stop=true  → 整次 run 以 result 结束（未移植/UI 不可用）；
##   handled=true → 本支条件全部成立并已处理（原版跳 label_111）；
##   否则继续下一支。
func _jiuyang_one(pid: int, src_kf: int, expect_unknown3: int, prompt: String) -> Dictionary:
	if not _person_kf(pid, src_kf):
		return {"stop": false, "handled": false, "result": {}}
	var w_src: Dictionary = _wugong_field(src_kf, "未知1")
	if not bool(w_src.get("ok", false)):
		return {"stop": true, "handled": false, "result": _fail(String(w_src.get("why", "")))}
	if int(w_src.get("value", -1)) != 0:
		return {"stop": false, "handled": false, "result": {}}
	if _person_kf(pid, 106):
		return {"stop": false, "handled": false, "result": {}}
	var w106: Dictionary = _wugong_field(106, "未知3")
	if not bool(w106.get("ok", false)):
		return {"stop": true, "handled": false, "result": _fail(String(w106.get("why", "")))}
	if int(w106.get("value", -1)) != expect_unknown3:
		return {"stop": false, "handled": false, "result": {}}
	# 条件全部成立
	var sw: Dictionary = _wugong_set(src_kf, "未知1", 1)
	if not bool(sw.get("ok", false)):
		return {"stop": true, "handled": false, "result": _fail(String(sw.get("why", "")))}
	var ans: Variant = await ut.ask_yes_no(prompt)
	if ans == null:
		return {"stop": true, "handled": false, "result": _fail("是非框不可用（九阳替换确认）：%s" % String(ut.last_error))}
	if bool(ans):
		_replace_kf(pid, src_kf, 106, 0)
		if ut.pget(pid, "天赋内功", 0) == src_kf:
			ut.pset(pid, "天赋内功", 106)
	return {"stop": false, "handled": true, "result": {}}

## 越女神剑单支判定（src: 28905-29012 label_113/label_7）。
## include_standard=true 对应 153 支（含 Base["标准"]==3 豁免）；false 对应 154 支。
func _yuenv_one(pid: int, old_kf: int, include_standard: bool, prompt: String) -> Dictionary:
	if not _person_kf(pid, old_kf):
		return {"stop": false, "handled": false, "result": {}}
	if _person_kf(pid, 145):
		return {"stop": false, "handled": false, "result": {}}
	var w153: Dictionary = _wugong_field(153, "未知1")
	if not bool(w153.get("ok", false)):
		return {"stop": true, "handled": false, "result": _fail(String(w153.get("why", "")))}
	if int(w153.get("value", -1)) != 0:
		return {"stop": false, "handled": false, "result": {}}
	var talent_ok: bool = ut.pget(pid, "天赋外功1", 0) == old_kf or ut.pget(pid, "天赋外功2", 0) == old_kf
	if include_standard and ut.base_get("标准", 0) == 3:
		talent_ok = true
	if not talent_ok:
		return {"stop": false, "handled": false, "result": {}}
	var ans: Variant = await ut.ask_yes_no(prompt)
	if ans == null:
		return {"stop": true, "handled": false, "result": _fail("是非框不可用（越女神剑替换确认）：%s" % String(ut.last_error))}
	if bool(ans):
		# src: 28944-28945 / 28997-28998：选「是」之后才写 Wugong[153].未知1 = 1。
		var sw: Dictionary = _wugong_set(153, "未知1", 1)
		if not bool(sw.get("ok", false)):
			return {"stop": true, "handled": false, "result": _fail(String(sw.get("why", "")))}
		_replace_kf(pid, old_kf, 145, 0)
		if ut.pget(pid, "天赋外功1", 0) == old_kf:
			ut.pset(pid, "天赋外功1", 145)
		if ut.pget(pid, "天赋外功2", 0) == old_kf:
			ut.pset(pid, "天赋外功2", 145)
	return {"stop": false, "handled": true, "result": {}}
