extends RefCounted
## 装备 / 秘籍适用判定及其依赖（只读参考 src: dream_v2_zh.lua）
##   CanUseThing(id, personid_2)   L27197-L28069
##   DoubleWeapon(pid)             L39531-L39566
##   match_ID                      L48635-L48715（CC.NetBattle == 0 的单机分支；
##                                  原版联机 CC.NetBattle == 1 分支工程未接线，不进入）
##   match_ID_awakened             L48716-L48724
##   match_ZJ                      L48776-L48790
##   CheckCouple                   L48791-L48799
##   match_BZ                      L48734-L48766（CC.NetBattle == 0）
##   InArray_id                    L36468-L36499（CC.NetBattle == 0）
##   PersonKF                      L182706-L182731
##   InArray                       L36460-L36467
##   CC.CLDY / CC.COUPLEID         L58363 / L58383-L58387
##   CC.XNHY                       L58323、FlashLady L15777-L15780（92 号姓名为「阿九」时追加 92）
##
## 诚实性约定：
##   - 被引用的原版表字段在工程里缺失或不可读时，返回 ok=false 并在 why 写明缺哪个字段，
##     不猜默认值；ok=true 时 value 才是按原版算出的真实判定。
##   - JY.Base["标准"] 已按原版初始化表写入 0（EventContext._init_base；未选择标准主角时为 0），
##     match_BZ 路径可正常判定（标准=0 时按原版返回 false）；该键若被移除会重新退化为 ok=false。

const CheatSystemScript := preload("res://scripts/data/cheat_system.gd")

static func can_use_thing(ut: Variant, id: int, pid: int) -> Dictionary:
	if CheatSystemScript.is_flag("ignore_train_req"):
		return _yes()
	var ev: Eval = Eval.new(ut)

	# L27200-L27207：秘籍（类型 2）且 match_ID(pid, 76) → 直接可用
	var ttype: int = ev.tf(id, "类型")
	if ev.err != "":
		return _unknown(ev.err)
	if ttype == 2:
		var m76: bool = ev.match_id(pid, 76)
		if ev.err != "":
			return _unknown(ev.err)
		if m76:
			return _yes()

	# L27208-L27249：85/64（75 仅 pid != 0）且 资质 < 21 的低资质限制
	var low_check: bool = (id == 85 or id == 64 or (id == 75 and pid != 0))
	if low_check:
		var zizhi: int = ev.pf(pid, "资质")
		if ev.err != "":
			return _unknown(ev.err)
		if zizhi < 21:
			var tn: int = ev.pf(pid, "天赋内功")
			if ev.err != "":
				return _unknown(ev.err)
			if tn != 101:
				var pk88: bool = ev.person_kf(pid, 88)
				if ev.err != "":
					return _unknown(ev.err)
				if pk88:
					var pk101: bool = ev.person_kf(pid, 101)
					if ev.err != "":
						return _unknown(ev.err)
					if pk101:
						var nx: int = ev.pf(pid, "内力性质")
						if ev.err != "":
							return _unknown(ev.err)
						if nx == 3:
							return _no()

	# L27250-L27275：秘籍觉醒限制（645）
	if ttype == 2:
		var w5: int = ev.tf(id, "未知5")
		if ev.err != "":
			return _unknown(ev.err)
		if w5 != 12 and w5 != 13 and id != 235:
			var m645: bool = ev.match_id(pid, 645)
			if ev.err != "":
				return _unknown(ev.err)
			if m645:
				var ma: bool = ev.match_id_awakened(pid, 645, 1)
				if ev.err != "":
					return _unknown(ev.err)
				if not ma:
					return _no()

	# L27276-L27285：未知5 > 10 且 match_ID(pid, 624) → 不可用
	var w5b: int = ev.tf(id, "未知5")
	if ev.err != "":
		return _unknown(ev.err)
	if 10 < w5b:
		var m624: bool = ev.match_id(pid, 624)
		if ev.err != "":
			return _unknown(ev.err)
		if m624:
			return _no()

	# L27286-L27296：id 328 资质区间 50 < 资质 < 80 不可用
	if id == 328:
		var zz328: int = ev.pf(pid, "资质")
		if ev.err != "":
			return _unknown(ev.err)
		if zz328 <= 50 or 80 <= zz328:
			return _no()

	# L27297-L27369：若干专属人物/觉醒直接可用
	if id == 218:
		var m154: bool = ev.match_id(pid, 154)
		if ev.err != "":
			return _unknown(ev.err)
		if m154:
			return _yes()
	if id == 43:
		var m13: bool = ev.match_id(pid, 13)
		if ev.err != "":
			return _unknown(ev.err)
		if m13:
			return _yes()
	if id == 37:
		var m646: bool = ev.match_id_awakened(pid, 646, 2)
		if ev.err != "":
			return _unknown(ev.err)
		if m646:
			return _yes()
	if id == 277:
		var m59_607: bool = ev.match_id(pid, 59) or ev.match_id(pid, 607)
		if ev.err != "":
			return _unknown(ev.err)
		if m59_607:
			return _yes()
	if id == 202:
		var m72: bool = ev.match_id(pid, 72)
		if ev.err != "":
			return _unknown(ev.err)
		if m72:
			return _yes()
	if id == 278:
		var m616_644: bool = ev.match_id(pid, 616) or ev.match_id(pid, 644)
		if ev.err != "":
			return _unknown(ev.err)
		if m616_644:
			return _yes()
	if id == 200:
		var m116: bool = ev.match_id(pid, 116)
		if ev.err != "":
			return _unknown(ev.err)
		if m116:
			return _yes()

	# L27366-L27384：id 67 / 64 会特定武功直接可用
	if id == 67:
		var pk105: bool = ev.person_kf(pid, 105)
		if ev.err != "":
			return _unknown(ev.err)
		if pk105:
			return _yes()
	if id == 64:
		var pk108: bool = ev.person_kf(pid, 108)
		if ev.err != "":
			return _unknown(ev.err)
		if pk108:
			return _yes()

	# L27385-L27412：id 237 标准主角分支
	if id == 237:
		var bz0: bool = ev.match_bz(pid, 0)
		if ev.err != "":
			return _unknown(ev.err)
		if bz0:
			var yj237: int = ev.pf(pid, "御剑能力")
			if ev.err != "":
				return _unknown(ev.err)
			if 180 <= yj237:
				var nlmx237: int = ev.pf(pid, "内力最大值")
				if ev.err != "":
					return _unknown(ev.err)
				if 9800 <= nlmx237:
					return _yes()
		var bz2a: bool = ev.match_bz(pid, 2)
		if ev.err != "":
			return _unknown(ev.err)
		if bz2a:
			var zf237: int = ev.pf(pid, "指法技巧")
			if ev.err != "":
				return _unknown(ev.err)
			if 140 <= zf237:
				return _yes()

	# L27413-L27426：id 267/285 仅男性（性别 == 1）
	if id == 267 or id == 285:
		var sex1: int = ev.pf(pid, "性别")
		if ev.err != "":
			return _unknown(ev.err)
		if sex1 != 1:
			return _no()

	# L27427-L27447：id 73/93/78/309/284 女性（性别 == 1）不可用
	if id == 73 or id == 93 or id == 78 or id == 309 or id == 284:
		var sex2: int = ev.pf(pid, "性别")
		if ev.err != "":
			return _unknown(ev.err)
		if sex2 == 1:
			return _no()

	# L27448-L27478：仅修炼人物
	var only: int = ev.tf(id, "仅修炼人物")
	if ev.err != "":
		return _unknown(ev.err)
	if 0 <= only and only != pid:
		if pid == 0:
			var cx_only: int = ev.base_req("畅想")
			if ev.err != "":
				return _unknown(ev.err)
			if only != cx_only:
				return _no()
		else:
			return _no()

	# L27479-L27586：需内力性质 / 练出武功与天赋内功、天赋外功 1..4、特定 id
	var req_nx: int = ev.tf(id, "需内力性质")
	if ev.err != "":
		return _unknown(ev.err)
	var nx_pass: bool = false
	if req_nx == 2:
		nx_pass = true
	else:
		var pnx: int = ev.pf(pid, "内力性质")
		if ev.err != "":
			return _unknown(ev.err)
		if pnx == 2 or pnx == 3 or req_nx == pnx:
			nx_pass = true
	if not nx_pass:
		var cond: int = 1
		var lcwg: int = ev.tf(id, "练出武功")
		var tn2: int = ev.pf(pid, "天赋内功")
		if ev.err != "":
			return _unknown(ev.err)
		if lcwg == tn2:
			cond = 2
		if cond == 1 and id == 86:
			var zj86: bool = ev.match_zj(pid)
			if ev.err != "":
				return _unknown(ev.err)
			if zj86:
				cond = 2
		if cond == 1 and id == 240:
			var zj240: bool = ev.match_zj(pid)
			if ev.err != "":
				return _unknown(ev.err)
			if zj240:
				cond = 2
		if cond == 1 and id == 89:
			var m186: bool = ev.match_id(pid, 186)
			if ev.err != "":
				return _unknown(ev.err)
			if m186:
				cond = 2
		if cond == 1 and (id == 101 or id == 123):
			var ia: bool = ev.in_array_id(pid, [56, 57, 63])
			if ev.err != "":
				return _unknown(ev.err)
			if ia:
				cond = 2
		if cond == 1 and (id == 135 or id == 305):
			var zj135: bool = ev.match_zj(pid)
			if ev.err != "":
				return _unknown(ev.err)
			if zj135:
				cond = 2
		if cond == 1:
			for i in range(1, 5):
				var tfw: int = ev.pf(pid, "天赋外功%d" % i)
				if ev.err != "":
					return _unknown(ev.err)
				if lcwg == tfw:
					cond = 2
					break
		if cond == 1:
			return _no()

	# L27587-L27605：基础属性门槛
	var p_nlmx: int = ev.pf(pid, "内力最大值")
	var t_xnl: int = ev.tf(id, "需内力")
	if ev.err != "":
		return _unknown(ev.err)
	if p_nlmx < t_xnl:
		return _no()
	var p_gj: int = ev.pf(pid, "攻击力")
	var t_xgj: int = ev.tf(id, "需攻击力")
	if ev.err != "":
		return _unknown(ev.err)
	if p_gj < t_xgj:
		return _no()
	var p_qg: int = ev.pf(pid, "轻功")
	var t_xqg: int = ev.tf(id, "需轻功")
	if ev.err != "":
		return _unknown(ev.err)
	if p_qg < t_xqg:
		return _no()
	var p_yd: int = ev.pf(pid, "用毒能力")
	var t_xyd: int = ev.tf(id, "需用毒能力")
	if ev.err != "":
		return _unknown(ev.err)
	if p_yd < t_xyd:
		return _no()
	var p_yl: int = ev.pf(pid, "医疗能力")
	var t_xyl: int = ev.tf(id, "需医疗能力")
	if ev.err != "":
		return _unknown(ev.err)
	if p_yl < t_xyl:
		return _no()
	var p_jd: int = ev.pf(pid, "解毒能力")
	var t_xjd: int = ev.tf(id, "需解毒能力")
	if ev.err != "":
		return _unknown(ev.err)
	if p_jd < t_xjd:
		return _no()

	# L27606-L27753：lv / tslv 加成
	var lv: int = 0
	var tslv: int = 0
	var pk98: bool = ev.person_kf(pid, 98)
	if ev.err != "":
		return _unknown(ev.err)
	if pk98:
		lv = 10
	var m556: bool = ev.match_id(pid, 556)
	if ev.err != "":
		return _unknown(ev.err)
	if m556:
		var cw5: int = ev.pf(pid, "参悟5")
		var cw10: int = ev.pf(pid, "参悟10")
		var cw15: int = ev.pf(pid, "参悟15")
		if ev.err != "":
			return _unknown(ev.err)
		if cw5 == 1:
			tslv += 20
		if cw10 == 1:
			tslv += 20
		if cw15 == 1:
			tslv += 20
	if id == 117:
		var pk67: bool = ev.person_kf(pid, 67)
		if ev.err != "":
			return _unknown(ev.err)
		if pk67:
			var zj117: bool = ev.match_zj(pid)
			if ev.err != "":
				return _unknown(ev.err)
			if zj117:
				lv += 40
	if id == 136:
		var pk44: bool = ev.person_kf(pid, 44)
		if ev.err != "":
			return _unknown(ev.err)
		if pk44:
			var zj136: bool = ev.match_zj(pid)
			if ev.err != "":
				return _unknown(ev.err)
			if zj136:
				lv += 80
	var bz1: bool = ev.match_bz(pid, 1)
	if ev.err != "":
		return _unknown(ev.err)
	if bz1 and id == 167:
		var pk26: bool = ev.person_kf(pid, 26)
		if ev.err != "":
			return _unknown(ev.err)
		if pk26:
			lv += 60
	var bz5: bool = ev.match_bz(pid, 5)
	if ev.err != "":
		return _unknown(ev.err)
	if bz5 and id == 86:
		var pk80: bool = ev.person_kf(pid, 80)
		if ev.err != "":
			return _unknown(ev.err)
		if pk80:
			lv += 60
	var bz2: bool = ev.match_bz(pid, 2)
	if ev.err != "":
		return _unknown(ev.err)
	if bz2 and (id == 135 or id == 305):
		var pk49_128: bool = ev.person_kf(pid, 49) or ev.person_kf(pid, 128)
		if ev.err != "":
			return _unknown(ev.err)
		if pk49_128:
			lv += 60
	var bz4: bool = ev.match_bz(pid, 4)
	if ev.err != "":
		return _unknown(ev.err)
	if bz4 and (id == 237 or id == 238):
		var pk66_163: bool = ev.person_kf(pid, 66) or ev.person_kf(pid, 163)
		if ev.err != "":
			return _unknown(ev.err)
		if pk66_163:
			lv += 60

	# L27754-L27772：技巧门槛（含 lv / tslv）
	var p_qz: int = ev.pf(pid, "拳掌功夫")
	var t_xqz: int = ev.tf(id, "需拳掌功夫")
	if ev.err != "":
		return _unknown(ev.err)
	if p_qz + lv < t_xqz:
		return _no()
	var p_zf: int = ev.pf(pid, "指法技巧")
	var t_xzf: int = ev.tf(id, "需指法技巧")
	if ev.err != "":
		return _unknown(ev.err)
	if p_zf + lv < t_xzf:
		return _no()
	var p_yj: int = ev.pf(pid, "御剑能力")
	var t_xyj: int = ev.tf(id, "需御剑能力")
	if ev.err != "":
		return _unknown(ev.err)
	if p_yj + lv < t_xyj:
		return _no()
	var p_sd: int = ev.pf(pid, "耍刀技巧")
	var t_xsd: int = ev.tf(id, "需耍刀技巧")
	if ev.err != "":
		return _unknown(ev.err)
	if p_sd + lv < t_xsd:
		return _no()
	var p_ts: int = ev.pf(pid, "特殊兵器")
	var t_xts: int = ev.tf(id, "需特殊兵器")
	if ev.err != "":
		return _unknown(ev.err)
	if p_ts + lv + tslv < t_xts:
		return _no()
	var p_aq: int = ev.pf(pid, "暗器技巧")
	var t_xaq: int = ev.tf(id, "需暗器技巧")
	if ev.err != "":
		return _unknown(ev.err)
	if p_aq < t_xaq:
		return _no()

	# L27773-L27847：需资质（正数下限 / 负数上限）与豁免
	var req_zz: int = ev.tf(id, "需资质")
	if ev.err != "":
		return _unknown(ev.err)
	if 0 <= req_zz:
		var zz_a: int = ev.pf(pid, "资质")
		if ev.err != "":
			return _unknown(ev.err)
		if zz_a < req_zz:
			var cond_2: int = 1
			if pid == 0 and id == 114:
				cond_2 = 2
			if cond_2 == 1:
				var bz7: bool = ev.match_bz(pid, 7)
				if ev.err != "":
					return _unknown(ev.err)
				if bz7 and id == 64:
					cond_2 = 2
			if cond_2 == 1:
				var bz8: bool = ev.match_bz(pid, 8)
				if ev.err != "":
					return _unknown(ev.err)
				if bz8 and id == 65:
					cond_2 = 2
			if cond_2 == 1 and id == 79:
				var pk88b: bool = ev.person_kf(pid, 88)
				if ev.err != "":
					return _unknown(ev.err)
				if pk88b:
					var nx79: int = ev.pf(pid, "内力性质")
					if ev.err != "":
						return _unknown(ev.err)
					if nx79 == 3:
						cond_2 = 2
			if cond_2 == 1:
				return _no()
	else:
		var zz_b: int = ev.pf(pid, "资质")
		if ev.err != "":
			return _unknown(ev.err)
		if -req_zz < zz_b:
			return _no()

	# L27848-L27965：id 118 / 176 / 277 / 320 的最终技巧判定
	if id == 118:
		var w_qz: int = ev.pf(pid, "拳掌功夫")
		var w_zf: int = ev.pf(pid, "指法技巧")
		var w_yj: int = ev.pf(pid, "御剑能力")
		var w_sd: int = ev.pf(pid, "耍刀技巧")
		var w_ts: int = ev.pf(pid, "特殊兵器")
		if ev.err != "":
			return _unknown(ev.err)
		var wp: int = w_qz + w_zf + w_yj + w_sd + w_ts
		if 150 <= wp:
			return _yes()
		if 100 <= wp:
			var pk98_118: bool = ev.person_kf(pid, 98)
			if ev.err != "":
				return _unknown(ev.err)
			if pk98_118:
				return _yes()
		return _no()
	if id == 176:
		var pk98_176: bool = ev.person_kf(pid, 98)
		if ev.err != "":
			return _unknown(ev.err)
		var xs_176: int = 120 if pk98_176 else 140
		var yj_176: int = ev.pf(pid, "御剑能力")
		var sd_176: int = ev.pf(pid, "耍刀技巧")
		if ev.err != "":
			return _unknown(ev.err)
		if xs_176 <= yj_176 + sd_176:
			return _yes()
		return _no()
	if id == 277:
		var pk98_277: bool = ev.person_kf(pid, 98)
		if ev.err != "":
			return _unknown(ev.err)
		var xs_277: int = 90 if pk98_277 else 100
		var qz_277: int = ev.pf(pid, "拳掌功夫")
		var zf_277: int = ev.pf(pid, "指法技巧")
		if ev.err != "":
			return _unknown(ev.err)
		if xs_277 <= qz_277 or xs_277 <= zf_277:
			return _yes()
		return _no()
	if id == 320:
		var pk98_320: bool = ev.person_kf(pid, 98)
		if ev.err != "":
			return _unknown(ev.err)
		var xs_320: int = 170 if pk98_320 else 180
		var qz_320: int = ev.pf(pid, "拳掌功夫")
		var zf_320: int = ev.pf(pid, "指法技巧")
		if ev.err != "":
			return _unknown(ev.err)
		if xs_320 <= qz_320 or xs_320 <= zf_320:
			return _yes()
		return _no()

	# L27860-L27862：其余全部可用
	return _yes()


static func double_weapon(ut: Variant, pid: int) -> Dictionary:
	var ev: Eval = Eval.new(ut)
	# L39531-L39566
	var lr: int = ev.pf(pid, "左右互搏")
	if ev.err != "":
		return _unknown(ev.err)
	if lr == 1:
		var zj: bool = ev.match_zj(pid)
		if ev.err != "":
			return _unknown(ev.err)
		if zj:
			var xnh: Array = _xnhy(ev)
			if ev.err != "":
				return _unknown(ev.err)
			var inx: bool = ev.in_array_id(pid, xnh)
			if ev.err != "":
				return _unknown(ev.err)
			if inx:
				var m154: bool = ev.match_id(pid, 154)
				if ev.err != "":
					return _unknown(ev.err)
				if m154:
					return _yes()
				return _no()
			return _yes()
		var m59: bool = ev.match_id(pid, 59)
		if ev.err != "":
			return _unknown(ev.err)
		if m59:
			var tz: int = ev.pf(pid, "特色指令")
			if ev.err != "":
				return _unknown(ev.err)
			if tz == 1:
				var xnh2: Array = _xnhy(ev)
				if ev.err != "":
					return _unknown(ev.err)
				var inx2: bool = ev.in_array_id(pid, xnh2)
				if ev.err != "":
					return _unknown(ev.err)
				if inx2:
					var m154b: bool = ev.match_id(pid, 154)
					if ev.err != "":
						return _unknown(ev.err)
					if m154b:
						return _yes()
					return _no()
				return _yes()
			var m154c: bool = ev.match_id(pid, 154)
			if ev.err != "":
				return _unknown(ev.err)
			if m154c:
				return _yes()
			return _no()
		var m154d: bool = ev.match_id(pid, 154)
		if ev.err != "":
			return _unknown(ev.err)
		if m154d:
			return _yes()
		return _no()
	var m154e: bool = ev.match_id(pid, 154)
	if ev.err != "":
		return _unknown(ev.err)
	if m154e:
		return _yes()
	return _no()


# ------------------------------------------------------------------ 结果构造

static func _yes() -> Dictionary:
	return {"ok": true, "value": true, "why": ""}


static func _no() -> Dictionary:
	return {"ok": true, "value": false, "why": ""}


static func _unknown(why: String) -> Dictionary:
	return {"ok": false, "value": false, "why": why}


## CC.XNHY：初始 {58,152,645}（L58323 / L15777）；FlashLady 在 92 号姓名 ==「阿九」时追加 92（L15778-L15780）
static func _xnhy(ev: Eval) -> Array:
	var xnh: Array = [58, 152, 645]
	if ev.err != "":
		return xnh
	var pv: Variant = ev.ut.ctx.person(92)
	if not (pv is Dictionary):
		ev.err = "JY.Person[92] 不可读（CC.XNHY 需判断 92 号是否阿九）"
		return xnh
	var rec: Dictionary = pv
	if not rec.has("姓名"):
		ev.err = "JY.Person[92] 缺字段「姓名」（CC.XNHY 需判断是否阿九）"
		return xnh
	if String(rec["姓名"]) == "阿九":
		xnh.append(92)
	return xnh


# ------------------------------------------------------------------ 原版辅助函数

class Eval:
	extends RefCounted

	## CC.CLDY（src: dream_v2_zh.lua:58363）
	const CLDY := [[607, 129], [592, 593], [155, 156], [556, 556]]
	## CC.COUPLEID（src: dream_v2_zh.lua:58383-58387）
	const COUPLEID := {
		143: [144, 145, 146, 147, 148],
		155: [615],
		585: [586, 587],
		592: [615],
	}
	## CC.KfNum（武功格数）
	const KF_NUM := 12

	var ut: Variant
	var err: String = ""

	func _init(u: Variant) -> void:
		ut = u

	func _int_of(v: Variant, where: String) -> int:
		if v is bool:
			return 1 if bool(v) else 0
		if v is int or v is float:
			return int(v)
		if v is String:
			var s: String = String(v)
			if s.is_valid_int():
				return int(s)
		err = "%s 不是数值（实际类型 %s）" % [where, type_string(typeof(v))]
		return 0

	## JY.Person[pid][key]
	func pf(pid: int, key: String) -> int:
		if err != "":
			return 0
		var pv: Variant = ut.person(pid)
		if not (pv is Dictionary):
			err = "JY.Person[%d] 不可读" % pid
			return 0
		var rec: Dictionary = pv
		if not rec.has(key):
			err = "JY.Person[%d] 缺字段「%s」" % [pid, key]
			return 0
		return _int_of(rec[key], "JY.Person[%d][\"%s\"]" % [pid, key])

	## JY.Thing[id][key]
	func tf(id: int, key: String) -> int:
		if err != "":
			return 0
		var tv: Variant = ut.ctx.things
		if not (tv is Dictionary):
			err = "JY.Thing 不可读"
			return 0
		var things: Dictionary = tv
		if not things.has(id):
			err = "JY.Thing[%d] 不存在" % id
			return 0
		var thing_v: Variant = things[id]
		if not (thing_v is Dictionary):
			err = "JY.Thing[%d] 不可读" % id
			return 0
		var rec: Dictionary = thing_v
		if not rec.has(key):
			err = "JY.Thing[%d] 缺字段「%s」" % [id, key]
			return 0
		return _int_of(rec[key], "JY.Thing[%d][\"%s\"]" % [id, key])

	## JY.Base[key]（缺失即视为不可判定，不猜默认值）
	func base_req(key: String) -> int:
		if err != "":
			return 0
		var bv: Variant = ut.ctx.base
		if not (bv is Dictionary):
			err = "JY.Base 不可读"
			return 0
		var base: Dictionary = bv
		if not base.has(key):
			err = "JY.Base 缺字段「%s」" % key
			return 0
		return _int_of(base[key], "JY.Base[\"%s\"]" % key)

	## match_ID(personid_2, id)（L48635；CC.NetBattle == 0 单机分支）
	func match_id(pid: int, id: int) -> bool:
		if err != "":
			return false
		if pid == id:
			return true
		if pid == 0:
			var cx: int = base_req("畅想")
			if err != "":
				return false
			if cx == id:
				return true
			# 原版此行内另有 personid_2 == 615 的循环，但外层已限定 pid == 0，恒不成立
			return false
		if pid == 615:
			var cx2: int = base_req("畅想")
			if err != "":
				return false
			for pair in CLDY:
				var row: Array = pair
				if cx2 == int(row[0]) and id == int(row[1]):
					return true
			return false
		return false

	## match_ID_awakened(personid_2, id, awkntimes)（L48716）
	func match_id_awakened(pid: int, id: int, awkntimes: int) -> bool:
		if err != "":
			return false
		var awk: int = pf(pid, "个人觉醒")
		if err != "":
			return false
		if awkntimes <= awk:
			return match_id(pid, id)
		return false

	## match_ZJ(personid_2)（L48776；CC.NetBattle == 0 分支）
	func match_zj(pid: int) -> bool:
		if err != "":
			return false
		if pid == 0:
			return true
		return _check_couple(pid)

	## CheckCouple(personid_2)（L48791）
	func _check_couple(pid: int) -> bool:
		var cx: int = base_req("畅想")
		if err != "":
			return false
		if not COUPLEID.has(cx):
			return false
		var arr: Array = COUPLEID[cx]
		for v in arr:
			if int(v) == pid:
				return true
		return false

	## match_BZ(personid_2, flag)（L48734；CC.NetBattle == 0 分支）
	## flag == 0 代表原版 flag == nil（合法 flag 仅 1..10）。
	func match_bz(pid: int, flag: int) -> bool:
		if err != "":
			return false
		var stdv: int = base_req("标准")
		if err != "":
			return false
		if 0 < stdv:
			if pid == 0:
				if flag == 0:
					return true
				if stdv == flag:
					return true
				return false
			return false
		return false

	## InArray_id(value, table1)（L36468；CC.NetBattle == 0 分支）
	func in_array_id(value: int, arr: Array) -> bool:
		if err != "":
			return false
		var v: int = value
		if v == 0:
			var cx: int = base_req("畅想")
			if err != "":
				return false
			if 0 < cx:
				v = cx
		if v == 615:
			var cx2: int = base_req("畅想")
			if err != "":
				return false
			for pair in CLDY:
				var row: Array = pair
				if cx2 == int(row[0]):
					v = int(row[1])
					break
		for x in arr:
			if int(x) == v:
				return true
		return false

	## PersonKF(id, kf, lv)（L182706）；lv == -1 代表原版 lv == nil
	func person_kf(pid: int, kf: int, lv: int = -1) -> bool:
		if err != "":
			return false
		for i in range(1, KF_NUM + 1):
			var wg: int = pf(pid, "武功%d" % i)
			if err != "":
				return false
			var wglv: int = pf(pid, "武功等级%d" % i)
			if err != "":
				return false
			if wg <= 0:
				return false
			if wg == kf:
				if lv < 0:
					return true
				if lv == 900:
					if lv <= wglv:
						return true
				if wglv == 900 + lv:
					return true
				if wglv == 990 + lv:
					return true
		return false
