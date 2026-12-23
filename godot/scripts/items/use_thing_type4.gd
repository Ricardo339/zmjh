extends RefCounted
## UseThing_Type4（暗器）（src: dream_v2_zh.lua:31155-31160）
## 原版：
##   if JY.Status == GAME_WMAP then return War_UseAnqi(id) end
##   return 0
## 战斗态（status==5）走 War_UseAnqi → War_ExecuteMenu(4, id)：
##   射程 = 截断(TrueAQ/25)+5（6..15）；选格后由 BattleScene 结算 War_AnqiHurt
##   （伤害/内伤/带毒/AQBS 倍率/AQFZ 7×7 范围，均实现在 battle_rules.gd 与 battle_scene.gd）。
## 非战斗态原版直接返回 0，不改任何状态。

var ut: Variant

func setup(host: Variant) -> void:
	ut = host

func run(id: int) -> Dictionary:
	if int(ut.ctx.status) == 5:
		var res: Dictionary = ut.begin_battle_anqi(id)
		if not bool(res.get("ok", false)):
			return {"ok": false, "value": 0, "note": String(res.get("note", "战斗态暗器流程不可用"))}
		return {"ok": true, "value": int(res.get("value", 1)), "note": String(res.get("note", ""))}
	return {"ok": true, "value": 0, "note": "非战斗状态，原版直接返回 0（暗器只能在战斗中使用）"}
