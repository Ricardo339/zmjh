## 古月方源异界故事线控制器：
##   1. 破界降临专属开场（Event 968400）：将方源精准嵌入《逐梦江湖行》原有的“南贤指引 → 搜集十四天书 → 华山论剑 / 圣堂归途”主线骨架中——
##      南贤以为来者要借十四天书归乡，而方源则凭借前世情报与五百年魔尊心性，把整个江湖势力与十四天书当作“破开此界胎膜、重返蛊界或另寻诸天”的棋盘。
##   2. 15 处由简到难的地图探索寻蛊点（Events 968401..968415）：全部经过 BFS 可达性 + 远离出口/传送格校验，置于宽阔易达区域，支持踏上即收或空格互动。
##   3. 深度咬合游戏原有主线的真实剧情节点反馈（PLOT_EVENT_REACTIONS）：彻底取消割裂的“进图评书/打卡”，只在玩家真正推进原版剧情事件（华山拜岳不群、思过崖见风清扬、黑木崖战东方不败、武当见张三丰、光明顶追成昆、擂鼓山破珍珑、少林见扫地僧、襄阳守城、侠客岛破石壁、南贤集齐十四天书、华山论剑等）后，给出 1~2 句贴合方源务实算计与破界动机的内心推演。
##   4. 14 部天书道痕炼化独白 + 集齐十四天书破界终章（Event 968420）。
class_name FangyuanStory
extends RefCounted

const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")

const OPENING_EVENT_ID := 968400
const GU_EVENT_BASE := 968401
const BREAK_WORLD_EVENT_ID := 968420

## 15 只凡蛊的地图探索点配置（按 0战起步 → 一转 → 五转巅峰 的真实难度曲线排布）
## 全部坐标均经 blocked.bin / building.bin / exits / jump_portal / events_real 安全 BFS 校验：
##   - 位于宽阔主路径或大厅显眼位置（四周无遮挡，o4=4/4，o3=9/9）
##   - 严格远离所有场景出口与传送点，绝不卡死在角落或传送格旁
##   - 支持踏入自动收取（event3）与面向空格收取（event1）双触发
const GU_SPOTS: Array[Dictionary] = [
	{
		"idx": 0, "event_id": 968401, "scene": 70, "scene_name": "寻梦阁", "x": 21, "y": 31,
		"gu_id": 332, "gu_name": "月光蛊", "rank": 1,
		"sense": "空窍微震，院中开阔青石地上隐有一缕清冷月华流动……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "青石院落中竟自行凝结出一丝月华灵机——形制与青茅山古月一族的『月光蛊』已有七分相似。"},
			{"pid": 0, "flag": 1, "text": "兜转五百年重头再来，落在掌心的第一只凡蛊依然是月光蛊。好在足够应手，有了它，我在这方武林总算有了第一份自保手段。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】以一转青铜真元强行炼化，获得一转凡蛊【月光蛊】！解锁蛊术「月刃」。"},
		],
	},
	{
		"idx": 1, "event_id": 968402, "scene": 1, "scene_name": "悦来客栈", "x": 24, "y": 44,
		"gu_id": 333, "gu_name": "酒虫", "rank": 1,
		"sense": "空窍微震，客栈大堂酒香深处传来细微的虫鸣……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "浓烈酒气之中果然藏着灵机——一只通体雪白的一转『酒虫』正潜伏在大堂酒坛旁。"},
			{"pid": 0, "flag": 1, "text": "昔年在青茅山便是借酒虫提纯真元才抢占先机。如今空窍跌回一转，得此食道凡蛊，正好日夜温养精炼真元，省去大量苦工。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服一转食道凡蛊【酒虫】！真元上限大增，战斗每时序自动温养恢复真元。"},
		],
	},
	{
		"idx": 2, "event_id": 968403, "scene": 0, "scene_name": "胡斐居", "x": 26, "y": 44,
		"gu_id": 334, "gu_name": "黑豕蛊", "rank": 1,
		"sense": "空窍微震，雪原庭院中潜藏着一股浑厚蛮力……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "苦寒山野最易滋生力道野蛊。这只『黑豕蛊』虽只是凡品，却能直接淬炼气血筋骨。"},
			{"pid": 0, "flag": 1, "text": "此界武人苦练十余年外功，何如我一蛊入窍，顷刻增添一豕蛮力？"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服一转力道凡蛊【黑豕蛊】！攻击+20、气血上限+80，解锁「蛮豕冲撞」。"},
		],
	},
	{
		"idx": 3, "event_id": 968404, "scene": 65, "scene_name": "唐诗山洞", "x": 30, "y": 30,
		"gu_id": 335, "gu_name": "玉皮蛊", "rank": 2,
		"sense": "空窍微震，洞厅中央地气沉淀处透出一抹温润玉光……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "连城宝藏浸满毒物与贪念怨气，反倒在洞厅地脉交汇处凝成了一只二转『玉皮蛊』。"},
			{"pid": 0, "flag": 1, "text": "涂毒的金银我一分不稀罕，倒是这只玉皮蛊能实打实护住肉身，正合眼下所需。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服二转防道凡蛊【玉皮蛊】！防御+25、气血上限+60、常驻减伤8%，解锁「玉皮护身」。"},
		],
	},
	{
		"idx": 4, "event_id": 968405, "scene": 84, "scene_name": "闯王山洞", "x": 26, "y": 60,
		"gu_id": 336, "gu_name": "血月蛊", "rank": 2,
		"sense": "空窍微震，古洞寒铁血锈之间，一轮暗红月芒悄然浮现……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "闯王旧藏伴着百年白骨与猜忌怨血，恰好催生了月道异变之蛊——二转『血月蛊』。"},
			{"pid": 0, "flag": 1, "text": "血道最擅以战养战、省去丹药耗费，正是我孤身闯荡此界最实用的利器。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服二转血月凡蛊【血月蛊】！解锁范围吸血蛊术「血月刃」。"},
		],
	},
	{
		"idx": 5, "event_id": 968406, "scene": 14, "scene_name": "高昌迷宫", "x": 42, "y": 14,
		"gu_id": 337, "gu_name": "电翼蛊", "rank": 2,
		"sense": "空窍微震，大漠迷宫沙地空旷处噼啪闪烁着细微雷弧……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "高昌迷宫黄沙狂风终年摩擦生电，竟凝出一对轻盈迅捷的二转『电翼蛊』。"},
			{"pid": 0, "flag": 1, "text": "各方势力为这荒漠里的几件旧物争破头，却全错过了真正值钱的东西——江湖轻功草上飞，如何及得上电翼振翅？"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服二转雷翼凡蛊【电翼蛊】！轻功+32，战场移动+2格、集气速度+3。"},
		],
	},
	{
		"idx": 6, "event_id": 968407, "scene": 79, "scene_name": "鸳鸯岛", "x": 28, "y": 43,
		"gu_id": 338, "gu_name": "白豕蛊", "rank": 2,
		"sense": "空窍微震，孤岛沙坪之上隐现一头白豕虚影……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "海外孤岛灵气纯净，竟在沙坪间聚成一只二转『白豕蛊』。"},
			{"pid": 0, "flag": 1, "text": "世人只盯着鸳鸯刀里那句虚无缥缈的『仁者无敌』，我拿走这只白豕蛊凑齐黑白双豕之力，肉身底蕴才算真正立住。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服二转力道凡蛊【白豕蛊】！攻击+35、气血上限+120，解锁「双豕奔雷」。"},
		],
	},
	{
		"idx": 7, "event_id": 968408, "scene": 37, "scene_name": "五毒教", "x": 40, "y": 33,
		"gu_id": 339, "gu_name": "百毒蛊", "rank": 3,
		"sense": "空窍骤震！五毒教庭院百虫瘴气竟与空窍产生强烈共鸣！",
		"lines": [
			{"pid": 0, "flag": 1, "text": "哼，苗疆五毒教所谓的养蛊，不过是粗陋的毒虫互噬——连蛊界一转学徒都算不上，倒正好替我温养出了一只真正的三转『百毒蛊』！"},
			{"pid": 0, "flag": 1, "text": "既然他们有眼不识真蛊，那便由我这位正牌蛊师代为笑纳了。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服三转毒道凡蛊【百毒蛊】！用毒+80，解锁大范围剧毒蛊术「万毒蚀心」。"},
		],
	},
	{
		"idx": 8, "event_id": 968409, "scene": 46, "scene_name": "金蛇山洞", "x": 19, "y": 41,
		"gu_id": 340, "gu_name": "骨枪蛊", "rank": 3,
		"sense": "空窍微震，石窟宽厅中一截螺旋白骨竟自行轻颤……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "夏雪宜半生怨恨留下的骸骨煞气，竟然在此窟中衍化出三转骨道珍品『骨枪蛊』。"},
			{"pid": 0, "flag": 1, "text": "倒让我想起昔年白骨山上的几番布局。白银真元一催，此枪足可洞穿宗师护体罡气！"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服三转骨道凡蛊【骨枪蛊】！攻击+25，解锁超远直线穿透技「螺旋骨枪」。"},
		],
	},
	{
		"idx": 9, "event_id": 968410, "scene": 4, "scene_name": "昆仑仙境", "x": 24, "y": 33,
		"gu_id": 341, "gu_name": "天蓬蛊", "rank": 3,
		"sense": "空窍微震，昆仑幽谷草坪暖泉旁，一团银白甲光静静沉浮……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "这处绝谷灵气充沛，不仅藏着《九阳神功》，更在暖泉边孕生了三转顶阶防御名蛊『天蓬蛊』！"},
			{"pid": 0, "flag": 1, "text": "九阳神功我学不得也无须去学，但这副银甲虚影护身，从今日起寻常围攻已伤我不得。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服三转护甲凡蛊【天蓬蛊】！防御+45、气血上限+150，常驻减伤15%并大幅抗封穴。"},
		],
	},
	{
		"idx": 10, "event_id": 968411, "scene": 7, "scene_name": "神雕洞", "x": 26, "y": 42,
		"gu_id": 342, "gu_name": "全意蛊", "rank": 4,
		"sense": "空窍剧震！古洞腹地兽威浩荡，四转力道灵机呼之欲出！",
		"lines": [
			{"pid": 0, "flag": 1, "text": "独孤求败剑冢与神雕长年盘踞之所，凶悍兽意凝而不散——竟是一只四转『全意蛊』！"},
			{"pid": 0, "flag": 1, "text": "全意一出，兽力虚影重现掌间！这一界武林宗师，该尝尝我力道蛊师的铁拳了。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服四转力道核心【全意蛊】！攻击+30，解锁高连击高气攻绝学「全力以赴」。"},
		],
	},
	{
		"idx": 11, "event_id": 968412, "scene": 81, "scene_name": "思过崖", "x": 44, "y": 35,
		"gu_id": 343, "gu_name": "飞剑蛊", "rank": 4,
		"sense": "空窍剧震！思过崖开阔平台上方剑意凛冽，一点寒芒如剑蜂疾旋……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "五岳剑派与魔教长老留在此崖的凌厉剑意长年激荡，竟在崖台空处交织成了一只四转『飞剑蛊』。"},
			{"pid": 0, "flag": 1, "text": "虽非昔日七转飞剑仙蛊，但以黄金真元御使，破开此界绝顶高手的护体真气已绰绰有余。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服四转剑道凡蛊【飞剑蛊】！攻击+25、轻功+18，解锁超远点杀技「飞剑破罡」。"},
		],
	},
	{
		"idx": 12, "event_id": 968413, "scene": 21, "scene_name": "黑龙潭", "x": 52, "y": 18,
		"gu_id": 344, "gu_name": "噬魂蛊", "rank": 4,
		"sense": "空窍剧震！黑龙潭岸边幽雾翻涌，阴寒怨念凝成一点黑芒……",
		"lines": [
			{"pid": 0, "flag": 1, "text": "瑛姑数十年痴怨阴气沉于泥潭，反倒滋养出了一只罕见的四转魂道『噬魂蛊』。"},
			{"pid": 0, "flag": 1, "text": "此界武人只重气血内力，却几乎不知修魂护魂之法——魂道攻伐落在这里，便是彻底的降维压制。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服四转魂道凡蛊【噬魂蛊】！真元上限+350，解锁大范围削元控场「荡魂啸」。"},
		],
	},
	{
		"idx": 13, "event_id": 968414, "scene": 11, "scene_name": "光明顶", "x": 29, "y": 35,
		"gu_id": 345, "gu_name": "血颅蛊", "rank": 5,
		"sense": "空窍轰鸣！光明顶广场煞气冲天，五转魔道凶蛊正在苏醒！",
		"lines": [
			{"pid": 0, "flag": 1, "text": "六大派围攻光明顶的漫天血煞与圣火余烬交融，竟凝成了一枚五转『血颅蛊』！"},
			{"pid": 0, "flag": 1, "text": "真是老朋友了。昔年在青茅山费尽心机方得血颅，今日在光明顶坐收渔利便囊括五转魔蛊，省心不少。"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服五转血道顶配【血颅蛊】！攻击+45、气血+160、真元+400，解锁「血海焚天」。"},
		],
	},
	{
		"idx": 14, "event_id": 968415, "scene": 74, "scene_name": "侠客岛", "x": 31, "y": 37,
		"gu_id": 346, "gu_name": "落魄蛊", "rank": 5,
		"sense": "空窍轰鸣！侠客岛正殿神念激荡，凡境极致的五转魂蛊已然显形！",
		"lines": [
			{"pid": 0, "flag": 1, "text": "满岛宗师枯坐石壁几十年参悟不透的痴迷神念，竟在此殿聚成了一只五转巅峰的『落魄蛊』。"},
			{"pid": 0, "flag": 1, "text": "此界天地贫瘠，终究容不下六转蛊仙与仙道杀招；但五转紫晶真元配齐凡道杀招，加上十四天书道痕，已足够我去撬开这方世界的界壁了！"},
			{"pid": -1, "flag": 2, "text": "【空窍异动】收服五转魂道顶配【落魄蛊】！防御+35、真元+450，解锁「凡道·落魄印」。"},
		],
	},
]

## 深度嵌入原版主线剧情事件的方源实时推演（key = event_programs.json 真实事件 ID）
## 绝不凭空弹窗“评书”——只有玩家真正触发并推进原版江湖主线时，才在事件落幕后自然补上 1~2 句方源利用局势、谋取天书与破界筹码的务实算计。
const PLOT_EVENT_REACTIONS: Dictionary = {
	# ── 笑傲江湖主线 ──
	740: {
		"flag": "plot_xao_740",
		"lines": [
			"田伯光与令狐冲这一场风波，正巧把华山与恒山的线都牵了出来。顺着令狐冲往下走，省得我自己满江湖打探《笑傲江湖》的下落。",
		],
	},
	747: {
		"flag": "plot_xao_747",
		"lines": [
			"岳不群这副君子皮囊掩得倒严实，眼底那点对辟邪剑谱的贪念却瞒不过我。且先借他华山掌门的身份行个方便，待天书到手，这枚棋子用完即弃。",
		],
	},
	752: {
		"flag": "plot_xao_752",
		"lines": [
			"无招胜有招？这套剑理倒有几分凡道杀招临机应变的味道。可惜我空窍排斥武道内力，学不得剑招——借风清扬把华山线往前推一步便够了。",
		],
	},
	804: {
		"flag": "plot_xao_804",
		"lines": [
			"任我行急着夺回黑木崖大权，正是眼下最顺手的利刃。放他出牢去咬东方不败，我坐观日月神教内耗，正好顺手摘走《笑傲江湖》天书。",
		],
	},
	890: {
		"flag": "plot_xao_dongfang",
		"lines": [
			"葵花宝典的极速着实棘手，好在早就知道她把命门全系在杨莲亭身上。黑木崖一平，《笑傲江湖》这道破界道痕便稳入手中了。",
		],
	},
	3963: {
		"flag": "plot_xao_dongfang",
		"lines": [
			"葵花宝典的极速着实棘手，好在早就知道她把命门全系在杨莲亭身上。黑木崖一平，《笑傲江湖》这道破界道痕便稳入手中了。",
		],
	},
	3971: {
		"flag": "plot_xao_dongfang",
		"lines": [
			"葵花宝典的极速着实棘手，好在早就知道她把命门全系在杨莲亭身上。黑木崖一平，《笑傲江湖》这道破界道痕便稳入手中了。",
		],
	},
	# ── 连城诀 / 飞狐雪山 / 鹿鼎记主线 ──
	39: {
		"flag": "plot_lcj_39",
		"lines": [
			"狄云老实易控，又深知连城宝藏的来龙去脉。留着他带路，那些浸毒的金银财宝我分毫不碰，只取藏在暗处的《连城诀》天书。",
		],
	},
	1559: {
		"flag": "plot_xsfh_1559",
		"lines": [
			"胡斐重情义、守规矩，这类人最容易拿捏与预测。借他解开闯王宝刀的秘辛，宝藏归谁无关紧要，天书道痕到手便是满盘皆赢。",
		],
	},
	62: {
		"flag": "plot_ldj_wxb",
		"lines": [
			"韦小宝圆滑贪财、毫无正邪包袱，偏偏在朝廷与天地会之间左右逢源。拿点蝇头小利吊住他，皇宫里的四十二章经与《鹿鼎记》便不愁门路。",
		],
	},
	89: {
		"flag": "plot_ldj_wxb",
		"lines": [
			"韦小宝圆滑贪财、毫无正邪包袱，偏偏在朝廷与天地会之间左右逢源。拿点蝇头小利吊住他，皇宫里的四十二章经与《鹿鼎记》便不愁门路。",
		],
	},
	# ── 倚天屠龙记主线 ──
	310: {
		"flag": "plot_yttlj_310",
		"lines": [
			"张三丰竟隐隐觉察出我丹田无内力、气机异于常人，眼力果然老辣。好在他不喜多管闲事——既已搭上武当的线，后续周旋六大门派便顺手得多。",
		],
	},
	315: {
		"flag": "plot_yttlj_315",
		"lines": [
			"张无忌身负九阳神功却优柔寡断，明教与六大派的烂摊子迟早要落他头上。紧跟着这条线走，光明顶的《倚天屠龙记》跑不了。",
		],
	},
	264: {
		"flag": "plot_yttlj_264",
		"lines": [
			"成昆躲进明教地道，正是最好的突破口。由小昭在前领路，我既不用硬闯明教大阵，又能借追拿元凶之名顺理成章插手光明顶局势。",
		],
	},
	# ── 天龙八部主线 ──
	519: {
		"flag": "plot_tlbb_duanyu",
		"lines": [
			"段誉这等气运加身之人，走到哪都能撞上机缘。不必与他为敌，顺着他与大理、曼陀山庄的牵连往下摸，正好把天龙一脉的势力脉络全理顺。",
		],
	},
	541: {
		"flag": "plot_tlbb_duanyu",
		"lines": [
			"段誉这等气运加身之人，走到哪都能撞上机缘。不必与他为敌，顺着他与大理、曼陀山庄的牵连往下摸，正好把天龙一脉的势力脉络全理顺。",
		],
	},
	553: {
		"flag": "plot_tlbb_553",
		"lines": [
			"乔峰掌力刚猛、声望极高，但身世隐患已埋在暗处。眼下与他交好，待丐帮与聚贤庄风波炸开，整条天龙线的筹码便都在我手里了。",
		],
	},
	599: {
		"flag": "plot_tlbb_zhenlong",
		"lines": [
			"舍一角死棋换整盘生路——珍珑棋局的破法倒极合我魔道断臂求生的手笔。逍遥派的武功我学不了，正好借虚竹与苏星河打开通往少林的通路。",
		],
	},
	600: {
		"flag": "plot_tlbb_zhenlong",
		"lines": [
			"舍一角死棋换整盘生路——珍珑棋局的破法倒极合我魔道断臂求生的手笔。逍遥派的武功我学不了，正好借虚竹与苏星河打开通往少林的通路。",
		],
	},
	4011: {
		"flag": "plot_tlbb_4011",
		"lines": [
			"中原群雄把乔峰逼入绝境，正邪两面全乱成一锅粥。趁着各方杀得两败俱伤，我正好暗中收拢筹码、直奔少林藏经阁的终局。",
		],
	},
	4015: {
		"flag": "plot_tlbb_4015",
		"lines": [
			"那藏经阁扫地僧一眼便觉察我身上并非武道煞气，幸好他只愿息事宁人。少林一役落幕，天龙气运尽归我手，空窍离破界又近一步。",
		],
	},
	# ── 射雕 / 神雕主线 ──
	458: {
		"flag": "plot_sd_hr",
		"lines": [
			"黄蓉机变多疑，对付她不可硬骗，只需拿出足够换取她利益的筹码。借她与郭靖的关系，桃花岛与武穆遗书的线索都能顺势拿下。",
		],
	},
	466: {
		"flag": "plot_sd_hr",
		"lines": [
			"黄蓉机变多疑，对付她不可硬骗，只需拿出足够换取她利益的筹码。借她与郭靖的关系，桃花岛与武穆遗书的线索都能顺势拿下。",
		],
	},
	210: {
		"flag": "plot_sdxl_yg",
		"lines": [
			"随手救下一头异禽，便换来杨过这个人情——这笔买卖划算得很。古墓与绝情谷向来外人难进，有他带路，神雕一脉的天书便不再设防。",
		],
	},
	215: {
		"flag": "plot_sdxl_yg",
		"lines": [
			"随手救下一头异禽，便换来杨过这个人情——这笔买卖划算得很。古墓与绝情谷向来外人难进，有他带路，神雕一脉的天书便不再设防。",
		],
	},
	8000: {
		"flag": "plot_sdxl_8000",
		"lines": [
			"活死人墓机关重重，好在杨过与小龙女对世俗算计毫无防备。既已踏入古墓，重阳遗刻与后续襄阳局的线索便一并握住了。",
		],
	},
	4160: {
		"flag": "plot_sdxl_4160",
		"lines": [
			"明知大宋气数已尽仍死守孤城——郭靖的执念我不认同，却不妨碍利用这份忠勇稳住中原大局。只要趁乱取走天书，这方王朝兴亡与我何干？",
		],
	},
	# ── 侠客行主线 ──
	398: {
		"flag": "plot_xkx_island",
		"lines": [
			"满岛宗师死抠石壁诗句字面，反倒只有不识字的石破天能顺着劲道线条撞破机关。武功我学不得，只要石壁破开、侠客岛封锁解除，《侠客行》天书便顺理成章归我。",
		],
	},
	416: {
		"flag": "plot_xkx_island",
		"lines": [
			"满岛宗师死抠石壁诗句字面，反倒只有不识字的石破天能顺着劲道线条撞破机关。武功我学不得，只要石壁破开、侠客岛封锁解除，《侠客行》天书便顺理成章归我。",
		],
	},
	428: {
		"flag": "plot_xkx_island",
		"lines": [
			"满岛宗师死抠石壁诗句字面，反倒只有不识字的石破天能顺着劲道线条撞破机关。武功我学不得，只要石壁破开、侠客岛封锁解除，《侠客行》天书便顺理成章归我。",
		],
	},
	# ── 原版主线汇聚：南贤验天书(693) → 华山论剑(928) → 终局(1000) ──
	693: {
		"flag": "plot_main_693",
		"lines": [
			"南贤以为我费尽心机凑齐十四天书，是为了像前人那样借圣堂重返凡俗故乡？呵……我岂会回头再做凡人！",
			"十四道世界法则已在掌中，只要夺下武道大会、掌控界门支点，我便以五转紫晶真元强撕此界胎膜——重返蛊界，或踏入更浩瀚的诸天！",
		],
	},
	928: {
		"flag": "plot_main_928",
		"lines": [
			"所谓武林绝顶，不过一掌之下尽皆俯首。此界再无任何势力能拦我分毫——十四天书共鸣已至顶峰，随时可在行囊中催动春秋蝉撕裂界壁！",
		],
	},
	1000: {
		"flag": "plot_main_1000",
		"lines": [
			"此界风波尘埃落定，所有障碍皆已扫清。该借行囊里的春秋蝉引动十四天书道痕，去看看界壁之外，究竟是熟悉的蛊界五域，还是另一片崭新天地了。",
		],
	},
}

## 十四部天书入手时的方源破界道痕炼化独白（纯局内视角，聚焦天书道痕与破界推演，绝无“评书”口吻）
const BOOK_MONOLOGUES := {
	144: {"book": "飞狐外传", "lines": [
		"《飞狐外传》入手。胡斐与苗人凤的恩怨了结，倒是替我省去了不少周折。",
		"此卷蕴含一丝此界天地道痕——破界所需的十四道标，又稳稳钉下一枚。",
	]},
	145: {"book": "雪山飞狐", "lines": [
		"《雪山飞狐》到手。百年闯王宝藏引得群雄猜忌相残，倒与蛊界各族争夺元泉如出一辙。",
		"局中人争的是黄金刀剑，我要的是其中寄宿的天书道痕——各取所需罢了。",
	]},
	146: {"book": "连城诀", "lines": [
		"《连城诀》入手。师徒反目、父女相欺、满窖剧毒财宝——这局里的算计倒是赤裸痛快。",
		"待血刀老祖与花铁干互相消耗干净，这卷天书道痕便顺手纳入空窍。",
	]},
	147: {"book": "天龙八部", "lines": [
		"《天龙八部》入手。宋辽兵祸、少林变故、各派倾轧——这场大乱里蕴藏的气运着实浑厚。",
		"将此卷道痕炼入空窍后，我已能隐约感应到此界壁垒深处的薄弱裂纹。",
	]},
	148: {"book": "射雕英雄传", "lines": [
		"《射雕英雄传》入手。五绝争锋、家国烽烟皆成过眼云烟，真正留得下来的只有这卷天地道痕。",
		"距离撬动此界胎膜、重返界外虚空又进了一步。",
	]},
	149: {"book": "白马啸西风", "lines": [
		"《白马啸西风》入手。高昌迷宫里外争得头破血流，到头来真正值钱的只有这卷天书与荒漠雷蛊。",
		"此卷道痕虽不算最强，却正好补齐西域一脉的法则空缺。",
	]},
	150: {"book": "鹿鼎记", "lines": [
		"《鹿鼎记》入手。借韦小宝在朝堂与江湖间的路子省下大把功夫，八部经书背后的天书道痕终究落进了我手里。",
		"凡俗富贵留给他们去享，破界筹码由我带走。",
	]},
	151: {"book": "笑傲江湖", "lines": [
		"《笑傲江湖》入手。五岳并派、黑木崖夺权，正邪两道打生打死，最后全替我铺了取书的路。",
		"胜者定规矩，败者成垫脚石——天书道痕再增一卷。",
	]},
	152: {"book": "书剑恩仇录", "lines": [
		"《书剑恩仇录》入手。红花会与朝廷的争斗优柔寡断、成不了大气候，倒方便我从中浑水摸鱼。",
		"又得一卷天书，此界胎膜的法则脉络在我感知中愈发清晰了。",
	]},
	153: {"book": "神雕侠侣", "lines": [
		"《神雕侠侣》入手。古墓、绝情谷、襄阳城这一圈走下来，所有能用的关系都已榨干价值。",
		"光阴长河从不等人，收好这卷道痕，立刻奔赴下一处天书节点。",
	]},
	154: {"book": "侠客行", "lines": [
		"《侠客行》入手。侠客岛三十余年困局一朝破开，岛上积蓄的庞杂武道气运尽数化作了这卷天书道痕。",
		"空窍壁垒嗡鸣作响，离五转巅峰已咫尺之遥。",
	]},
	155: {"book": "倚天屠龙记", "lines": [
		"《倚天屠龙记》入手。刀剑号令天下的虚名引得六大派血流成河，我却趁势把光明顶的五转魔蛊与天书一并收入囊中。",
		"五转紫晶之境与破界之机皆已触手可及！",
	]},
	156: {"book": "碧血剑", "lines": [
		"《碧血剑》入手。江山易主、大厦将倾之际，个人忠义挡不住滚滚大势，正好顺势借力完成布局。",
		"炼化此卷道痕，破界阵图又补上一角。",
	]},
	157: {"book": "鸳鸯刀", "lines": [
		"《鸳鸯刀》入手。世人都在猜『仁者无敌』的虚话，唯独这卷天书里封存的世界道痕货真价实。",
		"空窍再添一分破界底蕴，继续推进！",
	]},
}

static func spot_for_scene(scene_id: int) -> Dictionary:
	for sp in GU_SPOTS:
		if int(sp["scene"]) == scene_id:
			return sp
	return {}

static func spot_by_event(eid: int) -> Dictionary:
	for sp in GU_SPOTS:
		if int(sp["event_id"]) == eid:
			return sp
	return {}

static func is_fangyuan_event(eid: int) -> bool:
	if eid == OPENING_EVENT_ID or eid == BREAK_WORLD_EVENT_ID:
		return true
	if eid >= GU_EVENT_BASE and eid < GU_EVENT_BASE + GU_SPOTS.size():
		return true
	return false

## 向 EventProgramStore 动态注册方源剧情事件（开场 + 15 寻蛊 + 破界终章）
static func ensure_registered(store: EventProgramStore) -> void:
	if store == null:
		return
	if not store.has_program(OPENING_EVENT_ID):
		store.register(OPENING_EVENT_ID, _build_opening_program())
	if not store.has_program(BREAK_WORLD_EVENT_ID):
		store.register(BREAK_WORLD_EVENT_ID, _build_break_world_program())
	for sp in GU_SPOTS:
		var eid := int(sp["event_id"])
		if not store.has_program(eid):
			store.register(eid, _build_gu_spot_program(sp))

static func _build_opening_program() -> Dictionary:
	# 完整保留原版 691 的寻梦阁核心 NPC（双儿/北丑/南贤/初始大地图入口开放）与起步物资，
	# 将古月方源精准置入《逐梦江湖行》的原有主线结构中：利用前世情报与南贤提供的十四天书线索，谋划破开此界胎膜。
	var body: Array = [
		{"t": "call", "op": 3, "args": [-2, 2, 1, 0, 690, 0, 0, 6086, 6086, 6086, -2, -2, -2]},
		{"t": "call", "op": 3, "args": [-2, 4, 1, 0, 695, 0, 0, 8250, 8250, 8250, -2, -2, -2]},
		{"t": "call", "op": 3, "args": [-2, 3, 1, 0, 694, 0, 0, 5098, 5098, 5098, -2, -2, -2]},
		{"t": "call", "op": 3, "args": [-2, 82, 1, 0, 9900, 0, 0, 0, 0, 0, -2, -2, -2]},
		{"t": "call", "op": 3, "args": [-2, 61, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]},
		{"t": "call", "op": 3, "args": [-2, 62, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]},
		{"t": "call", "op": 39, "args": [19]},
		{"t": "call", "op": 39, "args": [101]},
		{"t": "call", "op": 39, "args": [36]},
		{"t": "call", "op": 39, "args": [28]},
		{"t": "call", "op": 39, "args": [93]},
		{"t": "talk", "text": "……嗯？这里既非蛊界五域，也非前世地球。", "pid": 0, "flag": 1, "ishead": 0},
		{"t": "talk", "text": "强行撕裂蛊界胎膜之后，至尊仙窍崩解沉寂，满身仙蛊与凡蛊尽数失落……如今空窍只余一转青铜真元，且此界天地贫瘠、绝无仙元道痕，修为至多只能重修到五转紫晶巅峰，永难再破六转成仙。", "pid": 0, "flag": 1, "ishead": 0},
		{"t": "talk", "text": "唯一尚存一丝残光的，竟只有本命『春秋蝉』……而且灵性耗损殆尽，至多只够再逆转光阴三次。", "pid": 0, "flag": 1, "ishead": 0},
		{"t": "talk", "text": "年轻人……不，老夫看错了。阁下眉宇沉冷如渊，体内更无半点武道内力，反而透着一股不属于此方天地的异数命格！", "pid": 255, "flag": 0, "ishead": 1},
		{"t": "talk", "text": "天外之魔么……老丈眼力倒毒。少说废话，这里便是聚合了武林各派的十四天书之界吧？告诉我，怎样才能打破这方世界的界壁、离开这里？", "pid": 0, "flag": 1, "ishead": 0},
		{"t": "talk", "text": "奇哉怪哉！阁下初来乍到，竟一口道破此界玄机！老夫只知，江湖之上散落着十四部『天书』，唯有集齐十四天书、登临武道大会绝顶，方能引动天地气运交汇，开启圣堂界门、重返归途。", "pid": 255, "flag": 0, "ishead": 1},
		{"t": "talk", "text": "（心中冷笑）原来如此——从地球到蛊界五百年，如今竟落入了这方我早知底细的武侠世界。各大门派的隐秘、藏宝、恩怨与弱点，于我而言便如同当年重生五百年前的先知记忆，全都是现成的筹码！", "pid": 0, "flag": 1, "ishead": 0},
		{"t": "talk", "text": "武林内功与我空窍格格不入，秘籍一概学不得；但刚才已感应到——此界奇洞、毒窟、秘境与各方势力争锋之地，竟受异界道痕牵引，自发孕生出十五只酷似凡蛊的天地灵虫！", "pid": 0, "flag": 1, "ishead": 0},
		{"t": "talk", "text": "既落入这盘棋，便按规矩把棋下赢。南贤以为我要借圣堂回乡，殊不知我古月方源要的是集齐十五凡蛊、搜罗十四天书道痕，借界门之力强撕世界胎膜——或重返蛊界再求永生，或踏往更浩瀚的未知诸天！", "pid": 0, "flag": 1, "ishead": 0},
		{"t": "call", "op": 2, "args": [174, 3000]},
		{"t": "call", "op": 2, "args": [234, 1]},
		{"t": "call", "op": 2, "args": [182, 1]},
		{"t": "call", "op": 2, "args": [347, 1]},
		{"t": "talk", "text": "【异界法则提示】古月方源无法修炼武侠秘籍、无自由存档权；可在行囊使用「春秋蝉」刻录光阴锚点（限3次）或查看「破界推演（凡蛊/天书进度）」。此刻寻梦阁院中开阔青石地上，已有一缕异蛊灵机闪烁，走过去即可收取。", "pid": -1, "flag": 2, "ishead": 0},
	]
	return {"body": body}

static func _build_gu_spot_program(sp: Dictionary) -> Dictionary:
	var body: Array = []
	for ln in (sp.get("lines", []) as Array):
		var ld: Dictionary = ln
		body.append({
			"t": "talk",
			"text": String(ld.get("text", "")),
			"pid": int(ld.get("pid", 0)),
			"flag": int(ld.get("flag", 1)),
			"ishead": 0,
		})
	body.append({"t": "call", "op": 2, "args": [int(sp["gu_id"]), 1]})
	return {"body": body}

static func _build_break_world_program() -> Dictionary:
	var body: Array = [
		{"t": "talk", "text": "十四部天书道痕齐聚空窍——轰隆！！整方江湖的天地法则都在此刻剧烈震颤！", "pid": -1, "flag": 2, "ishead": 0},
		{"t": "talk", "text": "五转紫晶真元催动到极致，十四道天书道痕在虚空中交织成一道漆黑裂隙——那正是此方世界的胎膜裂缝！", "pid": 0, "flag": 1, "ishead": 0},
		{"t": "talk", "text": "裂缝彼端，隐约能感应到两股截然不同的浩瀚气息：一端是熟悉而残酷的蛊界混沌胎膜，另一端则是连前世与蛊界都未曾涉足过的未知诸天……", "pid": 0, "flag": 1, "ishead": 0},
		{"t": "talk", "text": "【破界终章已开启】你已集齐全部 14 部天书！随时可在行囊中催动「春秋蝉 → 以十四天书撕裂界壁」抉择古月方源的破界归宿（重返蛊界 / 踏往诸天万界 / 暂留此界）。", "pid": -1, "flag": 2, "ishead": 0},
	]
	return {"body": body}

## 若方源进入的场景存在尚未收服的专属凡蛊，构建供 Explore 渲染与交互的虚拟事件槽。
## cannot_walk=0 且 event1/event3 双绑定：玩家直接走上光球格即可自动收取，面向按空格也可收取，绝不卡手。
static func active_scene_gu_slot(ctx: Variant, scene_id: int) -> Dictionary:
	if not FangyuanSystemScript.is_fangyuan_ctx(ctx):
		return {}
	var sp := spot_for_scene(scene_id)
	if sp.is_empty():
		return {}
	var gu_id := int(sp["gu_id"])
	if ctx.has_item(gu_id):
		return {}
	var seen: Variant = ctx.base.get("方源已获蛊", [])
	if seen is Array and (gu_id in (seen as Array)):
		return {}
	var eid := int(sp["event_id"])
	return {
		"slot": eid,
		"index": eid,
		"x": int(sp["x"]),
		"y": int(sp["y"]),
		"event1": eid,
		"event2": 0,
		"event3": eid,
		"cannot_walk": 0,
		"current_pic": 0,
		"begin_pic": 0,
		"end_pic": 0,
		"fangyuan_gu": true,
		"gu_name": String(sp["gu_name"]),
		"gu_rank": int(sp["rank"]),
		"sense": String(sp["sense"]),
	}

static func count_plot_reactions(ctx: Variant) -> int:
	if ctx == null:
		return 0
	var sv: Variant = ctx.base.get("方源剧情推演", [])
	return (sv as Array).size() if sv is Array else 0

static func is_break_world_ready(ctx: Variant) -> bool:
	if not FangyuanSystemScript.is_fangyuan_ctx(ctx):
		return false
	return FangyuanSystemScript.count_books(ctx) >= 14

## 为春秋蝉「破界推演」界面生成清晰的境界、凡蛊与天书进度，以及下一处易达寻蛊地点指引
static func sense_world_progress(ctx: Variant) -> String:
	var rank: int = FangyuanSystemScript.current_rank(ctx.base)
	var gu_cnt: int = FangyuanSystemScript.count_mortal_gu(ctx)
	var bk_cnt: int = FangyuanSystemScript.count_books(ctx)
	var ending: String = String(ctx.base.get("方源破界结局", ""))

	var next_gu := "已集齐全部 15 只凡蛊！"
	for sp in GU_SPOTS:
		var gid := int(sp["gu_id"])
		if not ctx.has_item(gid):
			next_gu = "%s（%d转 · 感应位于「%s」）" % [String(sp["gu_name"]), int(sp["rank"]), String(sp["scene_name"])]
			break

	var goal_txt := "已破界离去（%s）" % ending if not ending.is_empty() else (
		"十四天书已齐！随时可催动春秋蝉【以十四天书撕裂界壁】！" if bk_cnt >= 14 else "借各方江湖势力搜集十四部天书道痕，撬开界壁（%d / 14）" % bk_cnt
	)
	return "【空窍推演 · 破界进程】*当前空窍：%s（受此界天地所限，止步五转巅峰）*凡蛊收集：%d / 15　|　天书道痕：%d / 14*下一缕凡蛊感应：%s*破界部署：%s" % [
		FangyuanSystemScript.rank_name(rank),
		gu_cnt, bk_cnt,
		next_gu, goal_txt,
	]

## 任意原版剧情事件 eid 执行完毕后调用：
##   1) 若 eid 属于关键主线剧情节点（PLOT_EVENT_REACTIONS），按唯一 flag 播放一次方源局内算计；
##   2) 若刚获得新天书（144..157），追加天书道痕炼化独白；
##   3) 同步凡蛊与空窍境界进阶提示；集齐 14 天书时触发破界共鸣。
static func consume_post_event_lines(ctx: Variant, eid: int = 0) -> Array:
	if not FangyuanSystemScript.is_fangyuan_ctx(ctx):
		return []
	var lines: Array = []

	# 1. 真实主线剧情节点触发的方源局内推演（按 flag 去重，同一条支线绝不重复）
	if eid > 0 and PLOT_EVENT_REACTIONS.has(eid):
		var reac: Dictionary = PLOT_EVENT_REACTIONS[eid]
		var fkey := String(reac.get("flag", "plot_%d" % eid))
		var seen: Array = []
		var sv: Variant = ctx.base.get("方源剧情推演", [])
		if sv is Array:
			seen = (sv as Array).duplicate()
		if not (fkey in seen):
			seen.append(fkey)
			ctx.base["方源剧情推演"] = seen
			for t in (reac.get("lines", []) as Array):
				lines.append({"text": String(t), "pid": 0, "flag": 1, "ishead": 0})

	# 2. 新入手天书道痕炼化独白 + 状态同步
	var book_lines := consume_new_book_monologues(ctx)
	lines.append_array(book_lines)
	return lines

## 检查方源是否刚拿到新的天书（144..157），返回待播放的对白行数组（同时标记已播，不重复）。
## 若刚集齐第 14 部天书，一并追加破界终章共鸣提示。
static func consume_new_book_monologues(ctx: Variant) -> Array:
	if not FangyuanSystemScript.is_fangyuan_ctx(ctx):
		return []
	var played: Array = []
	var pv: Variant = ctx.base.get("方源天书独白", [])
	if pv is Array:
		played = (pv as Array).duplicate()
	var lines: Array = []
	for bid in FangyuanSystemScript.BOOK_IDS:
		if not ctx.has_item(bid):
			continue
		if bid in played:
			continue
		played.append(bid)
		var info: Dictionary = BOOK_MONOLOGUES.get(bid, {})
		var book_name := String(info.get("book", "天书"))
		var text_list: Array = info.get("lines", [])
		for t in text_list:
			lines.append({"text": String(t), "pid": 0, "flag": 1, "ishead": 0})
		lines.append({
			"text": "【天书共鸣】《%s》破界道痕融入空窍（已集天书 %d/14）。" % [book_name, FangyuanSystemScript.count_books(ctx)],
			"pid": -1, "flag": 2, "ishead": 0,
		})
	ctx.base["方源天书独白"] = played
	var notices := FangyuanSystemScript.sync_fangyuan_state(ctx)
	for n in notices:
		lines.append({"text": n, "pid": -1, "flag": 2, "ishead": 0})
	if FangyuanSystemScript.count_books(ctx) >= 14 and not bool(ctx.base.get("方源破界共鸣已播", false)):
		ctx.base["方源破界共鸣已播"] = true
		lines.append({"text": "十四部天书道痕齐聚空窍——整方江湖的天地胎膜都在轰鸣震颤！", "pid": -1, "flag": 2, "ishead": 0})
		lines.append({"text": "十四道天书支点已全！随时可借行囊中「春秋蝉」引动天书道痕，撕裂此界胎膜——重返蛊界，或踏往更浩瀚的未知诸天！", "pid": 0, "flag": 1, "ishead": 0})
	return lines
