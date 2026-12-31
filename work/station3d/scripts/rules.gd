class_name StationRules
extends RefCounted
## 失序氣象站 v0.2.2｜非對稱 1v4 規則引擎（三級牆體分級＋雙方不對稱視角邊界）
## ------------------------------------------------------------
## 三級牆體分級（地圖拓撲與視角共用同一套尺）：
##   '#' 高牆（Tier 3）：封死雙方視線與透視，擋移動與攻擊（大房外殼、地圖邊界、關鍵轉點）
##   '=' 低牆／半高牆（Tier 2）：擋 Runner 視線、擋移動與攻擊；Hunter 高視角可透視輪廓／動態但不可穿打
##   'o' 矮墩／柱體（Tier 1）：雙向可直視，純走位與卡位（繞柱、騙刀、拉視角）
## 互動與場景物件：
##   'W' 窗戶（擋一般移動、不擋視線、可翻越；嚴格夾牆）
##   'P' 木板（未放可通行；放倒後擋移動，求生可翻越、監管可踩碎；分安全／博弈／危險板，嚴格夾牆）
##   'M' 機台／密碼機（7 台，修好 5 台供電開啟大門；皆不置於無敵房內部）
##   'C' 拘束椅（倒地 → 牽起 → 掛椅，60 秒淘汰）
##   'G' 逃生門（2 扇，通電後開門 18 秒；與無敵房脫鉤）
##   '.' 可通行地面

const VERSION := "0.3.0"
const W := 56
const H := 42
const Roles := preload("res://scripts/roles.gd")
const Talents := preload("res://scripts/talents.gd")

const WALL_NONE := 0
const WALL_BOLLARD := 1 # 'o' 矮墩／柱體：雙向可看、純卡位
const WALL_HALF := 2    # '=' 低牆／半高牆：Runner 遮擋、Hunter 輪廓透視、不可穿打
const WALL_HIGH := 3    # '#' 高牆：雙方封死視線與透視、不可穿打

# 4 組經過幾何驗證的分區出生點方案（Map v2 密集廢墟版）：
# - 4 名破陣者分散在 4 個不同非無敵分區（無群聚、不刷無敵房與死角、距主屋 >= 6.5 格）
# - 裁決者與任一破陣者之間開局皆隔 '#' 高垣（零直線無遮蔽視距，has_los == false）
const SPAWN_PRESETS := [
	{
		"id": "P1", "name": "北控對角局",
		"hunter": {"x": 27.5, "y": 8.5},
		"survivors": [[8.5, 27.5], [50.5, 7.5], [33.5, 33.5], [47.5, 24.5]]
	},
	{
		"id": "P2", "name": "南場起追局",
		"hunter": {"x": 26.5, "y": 31.5},
		"survivors": [[35.5, 8.5], [47.5, 11.5], [9.5, 18.5], [47.5, 21.5]]
	},
	{
		"id": "P3", "name": "西路施壓局",
		"hunter": {"x": 11.5, "y": 28.5},
		"survivors": [[28.5, 8.5], [47.5, 11.5], [33.5, 31.5], [47.5, 24.5]]
	},
	{
		"id": "P4", "name": "東路施壓局",
		"hunter": {"x": 43.5, "y": 13.5},
		"survivors": [[11.5, 21.5], [32.5, 27.5], [17.5, 33.5], [19.5, 3.5]]
	}
]

const SURV_SPAWNS := [[8.5, 27.5], [50.5, 7.5], [33.5, 33.5], [47.5, 24.5]]
const REGULATOR_SPAWN := {"x": 27.5, "y": 8.5}

const CONFIG := {
	"version": VERSION,
	"time_limit": 600.0,
	"machines_needed": 5,
	"survivor_speed": 2.32,
	"regulator_speed": 2.37,
	"carry_speed_mul": 0.86,
	"injured_speed_mul": 0.96,
	"radius": 0.20,
	# 核心進度時間（65 秒單人解印一台；2 分半後加速為 55 秒一台）
	"machine_decode_time": 65.0,
	"machine_decode_accel_start": 150.0,
	"machine_decode_accel_time": 55.0,
	"gate_open_time": 18.0,
	"struggle_max": 10.0,
	"chair_time": 60.0,
	"bleedout_time": 240.0,
	# 互動時間與距離（嚴格對齊 3.0m 單格尺度，拒絕遠距空氣交互！）
	"interact_range": 1.45,
	"chair_interact_range": 1.08,
	"pickup_range": 1.05,
	"pickup_time": 1.40,
	"chair_anim_time": 1.20,
	"rescue_time": 0.72,
	"heal_time": 12.0,
	"pallet_drop_range": 1.45,
	"pallet_stun_range": 0.78,
	"pallet_stun_time": 3.5,
	"pallet_break_time": 2.0,
	"window_vault_surv_time": 0.87,
	"window_vault_reg_time": 1.60,
	"pallet_vault_surv_time": 1.17,
	"signal_linger": 3.2,
	# 攻擊、擦刀與受擊
	"attack_range": 1.55,
	"attack_half_angle_deg": 55.0,
	"attack_hit_recovery": 3.5,    # 擦刀硬直（不可移動／攻擊）
	"attack_bounce_recovery": 0.55, # 彈刀硬直（刀刃砍中建築／牆面／倒板，與空刀齊平 0.55s）
	"attack_miss_recovery": 0.55,  # 空刀硬直（由 0.75s 調快 0.2s）
	"attack_anim": 0.24,
	"hit_boost_time": 2.0,
	"hit_boost_mul": 1.56,
	"hit_invuln": 1.1,
	"rescue_invuln": 2.0,
	# 視野與警戒（雙方不對稱視角邊界）
	# - 求生者：心跳 11 格 + 3 格預警緩衝（精準直視上限 14 格）；超出僅公開事件提示
	# - 監管者：直線除高牆 '#' 外全圖可見（無遮蔽／矮墩 → clear，低牆 '=' → silhouette，高牆 '#' → hidden 僅留 4s 殘影）
	"reg_vision": 999.0,
	"reg_lowwall_range": 999.0,
	"reg_last_known_ttl": 4.0,
	"heartbeat_range": 11.0,
	"surv_buffer_range": 3.0,
	"surv_vision": 14.0,
	# 足跡系統（心跳範圍內破陣者移動留痕；裁決者可見，公開資訊永不暴露身分）
	"footprint_lifetime": 5.0,
	"footprint_stride": 0.52,
	"footprint_mix_radius": 1.55,
	"footprint_max": 96
}

const REGION_COLORS := {
	"basement_nw": Color("1e142c"), # 西北深淵地下室（黑曜紫晶密室）
	"basement_se": Color("1e142c"), # 東南深淵地下室（黑曜紫晶密室）
	"strong_nw": Color("473f46"),   # 核心主屋 A：西北灰褐石堡
	"strong_se": Color("3b424c"),   # 核心主屋 B：東南冷鐵鑄造廳
	"mid_loop": Color("3e4c5e"),    # 中板區 A：中場月銀石磚廢墟
	"east_loop": Color("374a49"),   # 中板區 B：東側青苔古廊廢墟
	"corner_w": Color("46453f"),    # 邊角區 A：西側風化岩木儲坪
	"corner_ne": Color("354354"),   # 邊角區 B：東北深藍灰祭壇坪
	"weak_north": Color("2d3b3c"),  # 北過渡弱區（冷夜苔原石地）
	"weak_south": Color("2b373a")   # 南過渡弱區（冷夜苔原石地）
}

# 明確標記每塊封鎖板的戰術層級（Map v2：4 安全 / 11 博弈 / 3 危險 = 18 塊板，皆以 BFS 繞行長度驗證）
const PALLET_TIERS := {
	"11,19": "safe",      # 西側集裝箱深折角安全板
	"11,33": "safe",      # 西南外緣長矮牆安全板（外緣交互點！）
	"34,36": "safe",      # 南東長牆轉點安全板
	"16,13": "mindgame",  # NW 主屋東南門廊博弈板（精簡門廊後不再過長）
	"39,28": "mindgame",  # SE 廠房西北門廊博弈板（精簡門廊後不再過長）
	"11,9":  "mindgame",  # NW 馬廄中央短矮牆博弈板
	"17,2":  "mindgame",  # 北西外緣矮牆板
	"44,32": "mindgame",  # SE 廠房內部短矮牆博弈板
	"26,15": "mindgame",  # 中場三板廢墟北口雙牆板
	"34,20": "mindgame",  # 中場三板廢墟東口高牆板
	"30,26": "mindgame",  # 中場三板廢墟南口高矮合壁板
	"37,18": "mindgame",  # 東側三板廢墟西口高牆板
	"41,17": "mindgame",  # 東側三板廢墟內圈短 U 矮牆板
	"46,23": "mindgame",  # 東側三板廢墟南轉角板
	"14,27": "mindgame",  # 西側儲備坪高牆轉角板
	"44,8":  "mindgame",  # 東北發電坪 L 牆機位板
	"28,12": "mindgame",  # 北過渡帶唯一短矮牆過渡板
	"52,3":  "unsafe",    # 東北死角單向危險板（緊鄰 C3）
	"4,37":  "unsafe",    # 西南死角單向危險板（緊鄰 C5）
	"27,33": "mindgame"   # 南弱區單側長牆博弈板（西側延伸至 24..26）
}

static var MAP_ROWS: Array = []
static var WINDOW_DEFS: Array = []
static var PALLET_DEFS: Array = []
static var MACHINE_DEFS: Array = []
static var CHAIR_DEFS: Array = []
static var BASEMENT_CHAIR_DEFS: Array = []
static var GATE_DEFS: Array = []
static var _PROP_GRID: Array = []
static var _PROP_SIGHT_GRID: Array = []
static var _init_done := false

static func _static_init() -> void:
	ensure_map()

static func ensure_map() -> void:
	if _init_done:
		return
	_init_done = true
	var g: Array = []
	for y in range(H):
		var row: Array = []
		row.resize(W)
		row.fill(".")
		g.append(row)
	# 外圍高牆
	for x in range(W):
		g[0][x] = "#"
		g[H - 1][x] = "#"
	for y in range(H):
		g[y][0] = "#"
		g[y][W - 1] = "#"

	# =====================================================================
	# Map v2｜7 大戰術分區（56×42 密集廢墟＋卡位窄道＋防斜線直衝大房）
	#   對標《第五人格》軍工廠／紅教堂空間密度與巷戰體感：
	#   - 兩座大房外圍加設錯位防斜線門廊與 1 格卡位窄門（零斜線直衝大房！）
	#   - 中場與東側改為真正「三板廢墟」L/U 牆群，西側為「集裝箱長巷」
	#   - 南北過渡弱區收緊並加入錯位短牆／矮墩，無強循環但保留切線卡位結構
	# =====================================================================

	# 1) strong_nw：西北馬廄主屋（精簡為 2 窗＋1 內板＋1 外門廊安全板，移除多餘外圍雜牆）+ NW 下沉深淵地下室 (x=1..5, y=1..4)
	_rect_wall(g, 6, 6, 15, 13, "#")
	g[6][9] = "."                   # 北偏西 1 格卡位窄門
	g[6][7] = "."                   # 通往 NW 地下室的唯一 1 格窄梯口（未啟用時封死）
	g[10][15] = "."                 # 東側 1 格卡位窄門
	g[12][6] = "."                  # 西南側破口（打破西窗無限繞點！）
	g[9][6] = "W"                   # 西窗
	g[13][10] = "W"                 # 南窗
	_line(g, 9, 9, 10, 9, "=")
	_line(g, 12, 9, 13, 9, "=")
	g[9][11] = "P"                  # [mindgame] 馬廄中央博弈板
	# 東外門廊（僅留一道直牆配安全轉點板，移除北伸卡角牆！）
	_line(g, 17, 9, 17, 13, "#")
	g[13][16] = "P"                 # [safe] NW 東南門廊長牆安全板
	# 南外防斜線擋垣
	_line(g, 8, 15, 12, 15, "#")
	# NW 深淵地下室圍垣（嚴格單一出入口：(7,6)->(7,5)->(7,4)->(6,4)）
	_line(g, 1, 5, 6, 5, "#")
	_line(g, 8, 1, 8, 5, "#")
	_line(g, 6, 1, 6, 3, "#")
	_line(g, 7, 1, 7, 3, "#")

	# 2) strong_se：東南事務所主屋（精簡為 2 窗＋1 內板＋1 外門廊安全板，移除多餘外圍雜牆）+ SE 下沉深淵地下室 (x=50..54, y=37..40)
	_rect_wall(g, 40, 28, 49, 35, "#")
	g[35][46] = "."                 # 南偏東 1 格卡位窄門
	g[35][48] = "."                 # 通往 SE 地下室的唯一 1 格窄梯口（未啟用時封死）
	g[31][40] = "."                 # 西側 1 格卡位窄門
	g[29][49] = "."                 # 東北側破口（打破東窗無限繞點！）
	g[32][49] = "W"                 # 東窗
	g[28][45] = "W"                 # 北東窗
	_line(g, 42, 32, 43, 32, "=")
	_line(g, 45, 32, 46, 32, "=")
	g[32][44] = "P"                 # [mindgame] SE 廠房內博弈板
	# 西外門廊（僅留一道直牆配安全轉點板）
	_line(g, 38, 28, 38, 32, "#")
	g[28][39] = "P"                 # [safe] SE 西北門廊長牆安全板
	# 北外防斜線擋垣
	_line(g, 43, 26, 47, 26, "#")
	# SE 深淵地下室圍垣（嚴格單一出入口：(48,35)->(48,36)->(48,37)->(49,37)）
	_line(g, 49, 36, 54, 36, "#")
	_line(g, 47, 36, 47, 40, "#")
	_line(g, 48, 38, 48, 40, "#")
	_line(g, 49, 38, 49, 40, "#")

	# 3) mid_loop：中場核心（2 窗分居左右＋3 板，刪去過密南窗與內側多餘短牆，視野清爽！）
	_line(g, 21, 15, 25, 15, "#")
	_line(g, 21, 15, 21, 19, "#")
	g[17][21] = "W"                 # 中場西窗
	_line(g, 21, 21, 21, 23, "=")
	_line(g, 21, 23, 24, 23, "=")
	_line(g, 27, 15, 29, 15, "=")
	g[15][26] = "P"                 # [mindgame] 中場北雙牆板
	# 中右屋子
	_line(g, 34, 15, 34, 19, "#")
	_line(g, 34, 15, 35, 15, "#")
	g[17][34] = "W"                 # 中右屋子窗
	_line(g, 34, 21, 34, 24, "=")
	g[20][34] = "P"                 # [mindgame] 中場東雙矮牆板
	_line(g, 26, 26, 29, 26, "=")
	_line(g, 31, 26, 33, 26, "=")
	g[26][30] = "P"                 # [mindgame] 中場南博弈板

	# 4) east_loop：東側「三板殘垣廢墟」(x=37..53, y=12..24) — 僅留東窗 L 牆為高牆，其餘半高矮垣
	_line(g, 37, 14, 37, 17, "=")
	_line(g, 37, 19, 37, 23, "=")
	_line(g, 37, 23, 39, 23, "=")
	g[18][37] = "P"                 # [mindgame] 東廢墟西口板
	_line(g, 41, 15, 43, 15, "=")
	_line(g, 41, 15, 41, 16, "=")
	_line(g, 41, 18, 41, 20, "=")
	_line(g, 41, 20, 43, 20, "=")
	g[17][41] = "P"                 # [mindgame] 東廢墟內圈短 U 矮牆板
	_line(g, 48, 14, 48, 20, "#")
	_line(g, 48, 14, 51, 14, "#")
	g[17][48] = "W"                 # 東側殘垣窗
	_line(g, 52, 16, 52, 20, "=")
	_line(g, 42, 23, 45, 23, "=")
	_line(g, 47, 23, 50, 23, "=")
	_line(g, 50, 22, 50, 23, "=")
	g[23][46] = "P"                 # [mindgame] 東廢墟南轉角板

	# 5) corner_w：西側儲備坪「集裝箱長巷＋雙板轉點區」(x=2..19, y=18..31)
	_line(g, 4, 19, 10, 19, "#")
	_line(g, 4, 19, 4, 22, "#")
	_line(g, 12, 19, 17, 19, "#")
	_line(g, 17, 19, 17, 22, "#")
	g[19][11] = "P"                 # [safe] 西路集裝箱深折角安全板
	_line(g, 6, 17, 8, 17, "=")
	_line(g, 7, 22, 10, 22, "=")
	_line(g, 13, 22, 15, 22, "=")
	_line(g, 4, 25, 4, 29, "=")
	_line(g, 4, 29, 7, 29, "=")
	g[27][4] = "W"                  # 西外側窗
	_line(g, 14, 25, 14, 26, "=")
	_line(g, 14, 28, 14, 30, "=")
	_line(g, 14, 30, 17, 30, "=")
	g[27][14] = "P"                 # [mindgame] 西側機位轉角板
	_line(g, 18, 25, 18, 27, "=")

	# 6) corner_ne：東北發電坪「機位廢墟＋死角危險板」(x=36..54, y=2..11)
	_line(g, 38, 4, 38, 8, "=")
	_line(g, 38, 4, 41, 4, "=")
	g[6][38] = "W"                  # 東北坪西窗
	_line(g, 41, 8, 43, 8, "=")
	_line(g, 45, 8, 47, 8, "=")
	_line(g, 47, 5, 47, 8, "=")
	g[8][44] = "P"                  # [mindgame] 東北機位 L 牆博弈板
	_line(g, 44, 3, 48, 3, "=")
	_line(g, 51, 1, 51, 3, "=")
	_line(g, 53, 3, 54, 3, "=")
	g[3][52] = "P"                  # [unsafe] 東北死角危險板

	# 7) weak_north / weak_south：開闊過渡帶（改半高矮垣為主，讓裁決者低牆透視與 3D 視野大幅改善！）
	_line(g, 21, 3, 21, 6, "=")
	_line(g, 21, 3, 24, 3, "=")
	_line(g, 26, 5, 29, 5, "=")
	_line(g, 29, 5, 29, 7, "=")
	_line(g, 23, 9, 26, 9, "#")
	_line(g, 23, 9, 23, 11, "#")
	_line(g, 31, 9, 34, 9, "=")
	_line(g, 34, 9, 34, 11, "=")
	_line(g, 31, 4, 35, 4, "=")     # G1 南側矮護擋
	_line(g, 26, 12, 27, 12, "=")
	_line(g, 29, 12, 30, 12, "=")
	g[12][28] = "P"                 # [mindgame] 北過渡口短矮牆博弈板

	# 西南外緣互動區（補齊邊緣板窗資源，避免資源全擠無敵點！）
	_line(g, 1, 37, 3, 37, "=")
	_line(g, 5, 37, 5, 40, "=")
	g[37][4] = "P"                  # [unsafe] 西南死角危險板
	_line(g, 7, 33, 10, 33, "=")
	_line(g, 7, 33, 7, 36, "=")
	_line(g, 12, 33, 15, 33, "=")
	_line(g, 15, 33, 15, 37, "=")
	g[33][11] = "P"                 # [mindgame] 西南外緣雙矮牆博弈板
	_line(g, 9, 39, 13, 39, "=")
	# 南中段過渡陣（G2 北護擋＋高風險假板）
	_line(g, 19, 37, 23, 37, "=")   # G2 北側矮護擋
	_line(g, 19, 32, 19, 34, "=")
	_line(g, 22, 30, 25, 30, "=")
	_line(g, 24, 33, 26, 33, "=")
	g[33][28] = "="
	g[33][27] = "P"                 # [mindgame] 南弱區單側長牆博弈板
	# 南東深折角長牆轉點安全板
	_line(g, 31, 30, 35, 30, "#")
	_line(g, 31, 30, 31, 35, "#")
	_line(g, 31, 35, 34, 35, "#")
	_line(g, 34, 37, 34, 40, "#")
	g[36][34] = "P"                 # [safe] 南東長牆轉點安全板
	# 北西外緣與東外緣補互動點（只留合理博弈板，絕不在邊界 1 格處硬插無意義死窗！）
	_line(g, 15, 2, 16, 2, "=")
	_line(g, 18, 2, 19, 2, "=")
	g[2][17] = "P"                  # [mindgame] 北西外緣矮牆板
	_line(g, 52, 24, 52, 27, "=")
	_line(g, 41, 38, 44, 38, "=")
	# 7.5) 外圍空區板區（東北空區＋北中過渡）
	_line(g, 39, 8, 39, 9, "=")
	_line(g, 39, 11, 39, 12, "=")
	g[10][39] = "P"                 # 東北空區雙矮牆板
	_line(g, 30, 8, 30, 9, "=")
	_line(g, 30, 11, 30, 12, "=")
	g[10][30] = "P"                 # 北中過渡雙矮牆板

	# 8) 7 台封印石（修 5 台供電；左 3 中 1 右 3，任意兩台間隔 >= 16.0 格防三連機干擾，無一台置於無敵房內部）
	var m_pts := [
		["M1", "北西坪封印石", 11, 2],
		["M2", "東北發電封印石", 49, 3],
		["M3", "西側儲備封印石", 6, 22],
		["M4", "中場核心封印石", 26, 20],
		["M5", "東側殘垣封印石", 44, 24],
		["M6", "西南殘垣封印石", 7, 38],
		["M7", "南東過渡封印石", 36, 38]
	]
	for mp in m_pts:
		g[mp[3]][mp[2]] = "M"

	# 9) 2 座傳送陣（皆與兩座主結界屋脫鉤，門前設護擋形成拉扯窄口）
	var g_pts := [
		["G1", "北東傳送陣", 33, 1],
		["G2", "南西傳送陣", 21, 40]
	]
	for gp in g_pts:
		g[gp[3]][gp[2]] = "G"

	# 10) 10 座地面戰術封印尖刺（全數遠離兩座無敵房窗戶 >= 6 格，避免掛椅走一步進無敵窗！）
	var c_pts := [
		["C1", 3, 18],   # 西側集裝箱長巷椅（遠離 NW 西窗 >= 9 格）
		["C2", 18, 4],   # 北西過渡（控 M1＋NW 北門外）
		["C3", 28, 7],   # 北中過渡（控 G1＋北中轉點）
		["C4", 49, 7],   # 東北發電坪（控 M2＋東北死角板）
		["C5", 12, 23],  # 西側儲備坪（四面開闊，與 M3 保持 6.1 格防誤按防卡位！）
		["C6", 23, 24],  # 中場核心遺產椅（與 M4 保持 >= 4 格防誤按！）
		["C7", 39, 19],  # 中東雙控遺產椅（雙控 M4＋M5＋東廢墟口！）
		["C8", 50, 18],  # 東側殘垣椅（控 M5 東口＋東窄巷）
		["C9", 16, 38],  # 西南殘垣椅（與 M6 保持 >= 4 格防誤按！）
		["C10", 29, 34], # 南中轉陣椅（控 G2＋M7＋南假板）
		["C11", 20, 12], # 北西中段椅（補北西過渡死區）
		["C12", 38, 8],  # 北東過渡椅（補東北與北門之間死區）
		["C13", 11, 31], # 南西過渡椅（填補西南空白區、拆開 C6–C13 過近群聚）
		["C14", 43, 12]  # 東北中段椅（拆開 C8–C14 過近群聚，遠離事務所窗戶 >= 6 格！）
	]
	for cp in c_pts:
		g[cp[2]][cp[1]] = "C"

	# 11) 深淵地下室 VIP 4 連封印尖刺（每局隨機啟用 NW 或 SE 其中一座，提供裁決者翻盤密室！）
	var b_pts := [
		["BN1", 2, 1, "nw"], ["BN2", 4, 1, "nw"], ["BN3", 2, 4, "nw"], ["BN4", 4, 4, "nw"],
		["BS1", 51, 37, "se"], ["BS2", 53, 37, "se"], ["BS3", 51, 40, "se"], ["BS4", 53, 40, "se"]
	]
	for bp in b_pts:
		g[bp[2]][bp[1]] = "B"

	MAP_ROWS.clear()
	WINDOW_DEFS.clear()
	PALLET_DEFS.clear()
	MACHINE_DEFS.clear()
	CHAIR_DEFS.clear()
	BASEMENT_CHAIR_DEFS.clear()
	GATE_DEFS.clear()

	for y in range(H):
		var s := ""
		for x in range(W):
			var ch: String = str(g[y][x])
			s += ch
			if ch == "W":
				var orient_w := "ns" if (y > 0 and y < H - 1 and is_wall_char(str(g[y - 1][x])) and is_wall_char(str(g[y + 1][x]))) else "ew"
				WINDOW_DEFS.append({"id": "W%d" % WINDOW_DEFS.size(), "tx": x, "ty": y, "x": float(x) + 0.5, "y": float(y) + 0.5, "orient": orient_w})
			elif ch == "P":
				var orient_p := "ns" if (y > 0 and y < H - 1 and is_wall_char(str(g[y - 1][x])) and is_wall_char(str(g[y + 1][x]))) else "ew"
				var tier_p: String = str(PALLET_TIERS.get("%d,%d" % [x, y], "mindgame"))
				PALLET_DEFS.append({"id": "P%d" % PALLET_DEFS.size(), "tx": x, "ty": y, "x": float(x) + 0.5, "y": float(y) + 0.5, "orient": orient_p, "tier": tier_p})
		MAP_ROWS.append(s)

	for mp in m_pts:
		MACHINE_DEFS.append({"id": mp[0], "label": mp[1], "tx": mp[2], "ty": mp[3], "x": float(mp[2]) + 0.5, "y": float(mp[3]) + 0.5})
	for gp in g_pts:
		GATE_DEFS.append({"id": gp[0], "label": gp[1], "tx": gp[2], "ty": gp[3], "x": float(gp[2]) + 0.5, "y": float(gp[3]) + 0.5})
	for cp in c_pts:
		CHAIR_DEFS.append({"id": cp[0], "tx": cp[1], "ty": cp[2], "x": float(cp[1]) + 0.5, "y": float(cp[2]) + 0.5, "basement": false, "vault": ""})
	for bp in b_pts:
		BASEMENT_CHAIR_DEFS.append({"id": bp[0], "tx": bp[1], "ty": bp[2], "x": float(bp[1]) + 0.5, "y": float(bp[2]) + 0.5, "basement": true, "vault": bp[3]})
	# 建立 3D 實體物件扁平陣列空間索引（零 Dictionary hash 開銷，維持 1000+ TPS！）
	_PROP_GRID.resize(W * H)
	_PROP_SIGHT_GRID.resize(W * H)
	for gi in range(W * H):
		_PROP_GRID[gi] = null
		_PROP_SIGHT_GRID[gi] = null
	for pr in WORLD_PROPS:
		var px: float = float(pr["x"])
		var py: float = float(pr["y"])
		var pad: float = 1.05
		var x0: int = maxi(0, int(floor(px - pad)))
		var x1: int = mini(W - 1, int(floor(px + pad)))
		var y0: int = maxi(0, int(floor(py - pad)))
		var y1: int = mini(H - 1, int(floor(py + pad)))
		var has_s: bool = int(pr["sight"]) > WALL_NONE
		for gy in range(y0, y1 + 1):
			for gx in range(x0, x1 + 1):
				var key: int = gy * W + gx
				if _PROP_GRID[key] == null:
					_PROP_GRID[key] = []
				_PROP_GRID[key].append(pr)
				if has_s:
					if _PROP_SIGHT_GRID[key] == null:
						_PROP_SIGHT_GRID[key] = []
					_PROP_SIGHT_GRID[key].append(pr)

static func _rect_wall(g: Array, x1: int, y1: int, x2: int, y2: int, ch: String) -> void:
	for x in range(x1, x2 + 1):
		g[y1][x] = ch
		g[y2][x] = ch
	for y in range(y1, y2 + 1):
		g[y][x1] = ch
		g[y][x2] = ch

static func _line(g: Array, x1: int, y1: int, x2: int, y2: int, ch: String) -> void:
	if x1 == x2:
		for y in range(mini(y1, y2), maxi(y1, y2) + 1):
			g[y][x1] = ch
	elif y1 == y2:
		for x in range(mini(x1, x2), maxi(x1, x2) + 1):
			g[y1][x] = ch

static func is_basement_nw(tx: int, ty: int) -> bool:
	if tx >= 1 and tx <= 5 and ty >= 1 and ty <= 4:
		return true
	return (tx == 6 and ty == 4) or (tx == 7 and ty == 4) or (tx == 7 and ty == 5)

static func is_basement_se(tx: int, ty: int) -> bool:
	if tx >= 50 and tx <= 54 and ty >= 37 and ty <= 40:
		return true
	return (tx == 49 and ty == 37) or (tx == 48 and ty == 37) or (tx == 48 and ty == 36)

static func is_basement_door_sealed(state, tx: int, ty: int) -> bool:
	if state == null:
		return false
	var ab: String = str(state.get("active_basement", "nw"))
	if ab != "nw" and ((tx == 7 and ty == 6) or is_basement_nw(tx, ty)):
		return true
	if ab != "se" and ((tx == 48 and ty == 35) or is_basement_se(tx, ty)):
		return true
	return false

# 3D 下沉地下室階梯平滑高程（平地 0.0m → 階梯三段緩降 → 地下室 -2.0m）
static func elevation_at(x: float, y: float) -> float:
	var tx := int(floor(x))
	var ty := int(floor(y))
	if tx >= 1 and tx <= 5 and ty >= 1 and ty <= 4:
		return -2.0
	if tx >= 50 and tx <= 54 and ty >= 37 and ty <= 40:
		return -2.0
	if tx == 7 and ty == 5:
		return lerpf(0.0, -0.75, clampf(6.0 - y, 0.0, 1.0))
	if tx == 7 and ty == 4:
		return lerpf(-0.75, -1.45, clampf(5.0 - y, 0.0, 1.0))
	if tx == 6 and ty == 4:
		return lerpf(-1.45, -2.0, clampf(7.0 - x, 0.0, 1.0))
	if tx == 48 and ty == 36:
		return lerpf(0.0, -0.75, clampf(y - 36.0, 0.0, 1.0))
	if tx == 48 and ty == 37:
		return lerpf(-0.75, -1.45, clampf(y - 37.0, 0.0, 1.0))
	if tx == 49 and ty == 37:
		return lerpf(-1.45, -2.0, clampf(x - 49.0, 0.0, 1.0))
	return 0.0

static func region_of(tx: int, ty: int) -> String:
	if is_basement_nw(tx, ty):
		return "basement_nw"
	if is_basement_se(tx, ty):
		return "basement_se"
	if tx >= 5 and tx <= 19 and ty >= 5 and ty <= 16:
		return "strong_nw"
	if tx >= 36 and tx <= 50 and ty >= 25 and ty <= 36:
		return "strong_se"
	if tx >= 20 and tx <= 35 and ty >= 14 and ty <= 27:
		return "mid_loop"
	if tx >= 37 and tx <= 53 and ty >= 12 and ty <= 24:
		return "east_loop"
	if tx >= 2 and tx <= 19 and ty >= 18 and ty <= 31:
		return "corner_w"
	if tx >= 36 and tx <= 54 and ty >= 2 and ty <= 11:
		return "corner_ne"
	if ty <= 14:
		return "weak_north"
	return "weak_south"

# ---------- 地圖查詢 ----------
static func in_bounds(tx: int, ty: int) -> bool:
	return tx >= 0 and ty >= 0 and tx < W and ty < H

static func tile_at(tx: int, ty: int) -> String:
	ensure_map()
	if not in_bounds(tx, ty):
		return "#"
	return MAP_ROWS[ty][tx]

static func _pallet_at_state(state, tx: int, ty: int) -> Variant:
	if state == null:
		return null
	for pal in state["pallets"]:
		if int(pal["tx"]) == tx and int(pal["ty"]) == ty:
			return pal
	return null

static func is_wall_char(c: String) -> bool:
	return c == "#" or c == "=" or c == "o"

static func wall_tier_char(c: String) -> int:
	if c == "#":
		return WALL_HIGH
	if c == "=":
		return WALL_HALF
	if c == "o":
		return WALL_BOLLARD
	return WALL_NONE

static func wall_tier(tx: int, ty: int) -> int:
	return wall_tier_char(tile_at(tx, ty))

static func _gate_open_at_state(state, tx: int, ty: int) -> bool:
	if state == null:
		return false
	for g in state["gates"]:
		if int(g["tx"]) == tx and int(g["ty"]) == ty and bool(g["open"]):
			return true
	return false

# 非預設地圖由對局持有；不修改舊圖的全域格網或薄牆索引。
static func map_tile_at(state: Variant, tx: int, ty: int) -> String:
	if state == null or not state.has("match_map"):
		return tile_at(tx, ty)
	var map: Dictionary = state["match_map"]
	if tx < 0 or ty < 0 or tx >= int(map["width"]) or ty >= int(map["height"]):
		return "#"
	return map["rows"][ty][tx]

static func _map_cell_blocks(state: Dictionary, cell: Vector2i, interactions: bool, allow_pallet: bool, allow_window: bool) -> bool:
	var glyph := map_tile_at(state, cell.x, cell.y)
	if glyph == "#":
		return true
	if not interactions:
		return false
	if glyph == "W":
		return not allow_window
	if glyph == "P" and not allow_pallet:
		var pallet: Variant = _pallet_at_state(state, cell.x, cell.y)
		return pallet != null and pallet["state"] == "dropped"
	return false

# 逐格遍歷視線；斜線恰好經過角點時也檢查兩側相鄰格。
static func _map_line_clear(state: Dictionary, a: Vector2, b: Vector2, interactions: bool, allow_pallet: bool = false, allow_window: bool = false) -> bool:
	var cell := Vector2i(a.floor())
	var target := Vector2i(b.floor())
	var d := b - a
	var step := Vector2i(int(signf(d.x)), int(signf(d.y)))
	var tx := INF if step.x == 0 else (float(cell.x + (1 if step.x > 0 else 0)) - a.x) / d.x
	var ty := INF if step.y == 0 else (float(cell.y + (1 if step.y > 0 else 0)) - a.y) / d.y
	var dx := INF if step.x == 0 else absf(1.0 / d.x)
	var dy := INF if step.y == 0 else absf(1.0 / d.y)
	for unused in range(absi(target.x - cell.x) + absi(target.y - cell.y) + 1):
		if _map_cell_blocks(state, cell, interactions, allow_pallet, allow_window):
			return false
		if cell == target:
			return true
		if cell.x == target.x or (cell.y != target.y and ty + 0.000001 < tx):
			cell.y += step.y
			ty += dy
		elif cell.y == target.y or tx + 0.000001 < ty:
			cell.x += step.x
			tx += dx
		else:
			if _map_cell_blocks(state, cell + Vector2i(step.x, 0), interactions, allow_pallet, allow_window) or _map_cell_blocks(state, cell + Vector2i(0, step.y), interactions, allow_pallet, allow_window):
				return false
			cell += step
			tx += dx
			ty += dy
	return false

static func _can_stand_on_match_map(state: Dictionary, x: float, y: float, r: float, ignore_windows: bool) -> bool:
	for ty in range(floori(y - r), floori(y + r) + 1):
		for tx in range(floori(x - r), floori(x + r) + 1):
			if not is_solid_for(state, tx, ty, ignore_windows):
				continue
			var dx := x - clampf(x, float(tx), float(tx + 1))
			var dy := y - clampf(y, float(ty), float(ty + 1))
			if dx * dx + dy * dy <= r * r:
				return false
	return true

static func is_solid_for(state, tx: int, ty: int, ignore_windows: bool = false) -> bool:
	if (state == null or not state.has("match_map")) and is_basement_door_sealed(state, tx, ty):
		return true
	var c := map_tile_at(state, tx, ty)
	if is_wall_char(c) or c == "M" or c == "C" or c == "B":
		return true
	# 傳送陣未開啟時為實體陣碑；解除開啟後「陣眼」打開為可步入通道，必須親自走進陣眼才算撤離！
	if c == "G":
		return not _gate_open_at_state(state, tx, ty)
	if c == "W" and not ignore_windows:
		return true
	if c == "P" and state != null:
		var pal = _pallet_at_state(state, tx, ty)
		if pal != null and pal["state"] == "dropped":
			return true
	return false

# 全場 3D 場景實體物件單一真相表（rules.gd 碰撞＋視線遮擋與 world.gd 3D 渲染 100% 共用，絕不再出現無碰撞箱幽靈物件！）
# - shape="circle": 以 r（格）為半徑（會自動乘上 scale）
# - shape="obb": 以 hx, hy（格，半寬／半深）與 rot（弧度，與 Godot rotation.y 一致）做精準旋轉矩形碰撞
# - sight: 0=不擋視線 / 2=半高牆遮擋(WALL_HALF) / 3=高牆全封視線(WALL_HIGH)
const WORLD_PROPS := [
	# 天然玄武巨石（精簡為 6 座，均置於開闊過渡區做遠景視野遮擋，絕不擠在門廊／板口卡腳！）
	{"kind": "boulder_rock", "x": 23.5, "y": 5.5, "rot": 0.4, "scale": 1.45, "shape": "circle", "r": 0.43, "sight": WALL_HIGH, "vis_end": 86.0, "shadow": true},
	{"kind": "boulder_rock", "x": 36.5, "y": 10.5, "rot": 1.7, "scale": 1.40, "shape": "circle", "r": 0.43, "sight": WALL_HIGH, "vis_end": 86.0, "shadow": true},
	{"kind": "boulder_rock", "x": 44.5, "y": 21.5, "rot": 0.8, "scale": 1.08, "shape": "circle", "r": 0.43, "sight": WALL_HIGH, "vis_end": 86.0, "shadow": true},
	{"kind": "boulder_rock", "x": 8.5, "y": 23.5, "rot": -1.4, "scale": 1.05, "shape": "circle", "r": 0.43, "sight": WALL_HIGH, "vis_end": 86.0, "shadow": true},
	{"kind": "boulder_rock", "x": 26.5, "y": 29.5, "rot": 1.2, "scale": 1.45, "shape": "circle", "r": 0.43, "sight": WALL_HIGH, "vis_end": 86.0, "shadow": true},
	{"kind": "boulder_rock", "x": 48.5, "y": 11.5, "rot": -2.0, "scale": 1.06, "shape": "circle", "r": 0.43, "sight": WALL_HIGH, "vis_end": 86.0, "shadow": true},
	# 暗黑樹脂枯樹（精簡為 4 棵，移出窄門與轉角避免卡人！）
	{"kind": "resin_tree", "x": 36.8, "y": 6.4, "rot": 1.9, "scale": 0.95, "shape": "circle", "r": 0.17, "sight": WALL_NONE, "vis_end": 92.0, "shadow": true},
	{"kind": "resin_tree", "x": 6.2, "y": 24.5, "rot": 2.6, "scale": 1.05, "shape": "circle", "r": 0.17, "sight": WALL_NONE, "vis_end": 92.0, "shadow": true},
	{"kind": "resin_tree", "x": 50.2, "y": 20.5, "rot": -0.8, "scale": 1.02, "shape": "circle", "r": 0.17, "sight": WALL_NONE, "vis_end": 92.0, "shadow": true},
	{"kind": "resin_tree", "x": 21.5, "y": 35.8, "rot": 1.1, "scale": 0.96, "shape": "circle", "r": 0.17, "sight": WALL_NONE, "vis_end": 92.0, "shadow": true},
	# 馬廄乾草堆（精簡為 2 座）
	{"kind": "hay_bale", "x": 8.2, "y": 7.6, "rot": 0.35, "scale": 1.0, "shape": "obb", "hx": 0.26, "hy": 0.16, "sight": WALL_NONE, "vis_end": 74.0, "shadow": false},
	{"kind": "hay_bale", "x": 14.3, "y": 7.4, "rot": -0.52, "scale": 1.0, "shape": "obb", "hx": 0.26, "hy": 0.16, "sight": WALL_NONE, "vis_end": 74.0, "shadow": false},
	# 事務所長木桌（精簡為 2 座）
	{"kind": "office_table", "x": 42.2, "y": 29.6, "rot": 0.22, "scale": 1.0, "shape": "obb", "hx": 0.32, "hy": 0.16, "sight": WALL_NONE, "vis_end": 74.0, "shadow": false},
	{"kind": "office_table", "x": 47.4, "y": 29.8, "rot": -0.35, "scale": 1.0, "shape": "obb", "hx": 0.32, "hy": 0.16, "sight": WALL_NONE, "vis_end": 74.0, "shadow": false},
	# 斜向木柵視線遮蔽（6 座，打破全場橫平豎直，全數置於開闊過渡區、距板窗門廊 >= 2.2 格，1:1 精準 OBB 碰撞＋半高視線遮擋！）
	{"kind": "angled_timber_wall", "x": 18.5, "y": 17.5, "rot": 0.58, "scale": 1.0, "shape": "obb", "hx": 0.72, "hy": 0.13, "sight": WALL_HALF, "vis_end": 82.0, "shadow": true},
	{"kind": "angled_timber_wall", "x": 36.2, "y": 25.5, "rot": -0.62, "scale": 1.0, "shape": "obb", "hx": 0.72, "hy": 0.13, "sight": WALL_HALF, "vis_end": 82.0, "shadow": true},
	{"kind": "angled_timber_wall", "x": 25.5, "y": 10.8, "rot": -0.48, "scale": 1.0, "shape": "obb", "hx": 0.72, "hy": 0.13, "sight": WALL_HALF, "vis_end": 82.0, "shadow": true},
	{"kind": "angled_timber_wall", "x": 43.5, "y": 10.6, "rot": 0.66, "scale": 1.0, "shape": "obb", "hx": 0.72, "hy": 0.13, "sight": WALL_HALF, "vis_end": 82.0, "shadow": true},
	{"kind": "angled_timber_wall", "x": 11.5, "y": 29.0, "rot": 0.52, "scale": 1.0, "shape": "obb", "hx": 0.72, "hy": 0.13, "sight": WALL_HALF, "vis_end": 82.0, "shadow": true},
	{"kind": "angled_timber_wall", "x": 27.0, "y": 36.8, "rot": -0.55, "scale": 1.0, "shape": "obb", "hx": 0.72, "hy": 0.13, "sight": WALL_HALF, "vis_end": 82.0, "shadow": true}
]

static func _circle_hits_aabb(x: float, y: float, r2: float, x0: float, y0: float, x1: float, y1: float) -> bool:
	var cx: float = clampf(x, x0, x1)
	var cy: float = clampf(y, y0, y1)
	var dx: float = x - cx
	var dy: float = y - cy
	return dx * dx + dy * dy < r2

static func _circle_hits_obb(x: float, y: float, r2: float, cx: float, cy: float, hx: float, hy: float, rot: float) -> bool:
	var dx: float = x - cx
	var dy: float = y - cy
	var c: float = cos(rot)
	var s: float = sin(rot)
	# Godot Y-up rotation.y 的逆轉換：world (dx, dz) → prop local (lx, lz)
	var lx: float = dx * c - dy * s
	var ly: float = dx * s + dy * c
	var px: float = clampf(lx, -hx, hx)
	var py: float = clampf(ly, -hy, hy)
	var ex: float = lx - px
	var ey: float = ly - py
	return ex * ex + ey * ey < r2

static func _is_slim_wall_conn(tx: int, ty: int) -> bool:
	if not in_bounds(tx, ty):
		return false
	var c := tile_at(tx, ty)
	return c == "#" or c == "=" or c == "W" or c == "P"

static func can_stand_state(state, x: float, y: float, r: float, ignore_windows: bool = false) -> bool:
	if state != null and state.has("match_map"):
		return _can_stand_on_match_map(state, x, y, r, ignore_windows)
	if not in_bounds(int(floor(x)), int(floor(y))):
		return false
	var r2: float = r * r - 1e-9
	var min_tx := int(floor(x - r))
	var max_tx := int(floor(x + r))
	var min_ty := int(floor(y - r))
	var max_ty := int(floor(y + r))
	for ty in range(min_ty, max_ty + 1):
		for tx in range(min_tx, max_tx + 1):
			if not is_solid_for(state, tx, ty, ignore_windows):
				continue
			var fx := float(tx)
			var fy := float(ty)
			var c := tile_at(tx, ty)
			# 外圍圍牆、地下室實心厚牆、未啟用地下室封門 → 滿格碰撞
			var is_outer := (tx == 0 or ty == 0 or tx == W - 1 or ty == H - 1)
			var is_base_wall := (c == "#" and ((tx <= 8 and ty <= 5) or (tx >= 47 and ty >= 36)))
			if is_outer or is_base_wall or is_basement_door_sealed(state, tx, ty):
				if _circle_hits_aabb(x, y, r2, fx, fy, fx + 1.0, fy + 1.0):
					return false
				continue
			# 內部高牆 '#'（0.62m → ht=0.088）與半高牆 '='（0.52m → ht=0.075）1:1 精準薄牆碰撞，徹底消除空氣牆！
			if c == "#" or c == "=":
				var ht: float = 0.088 if c == "#" else 0.075
				var cn := _is_slim_wall_conn(tx, ty - 1)
				var cs := _is_slim_wall_conn(tx, ty + 1)
				var cw := _is_slim_wall_conn(tx - 1, ty)
				var ce := _is_slim_wall_conn(tx + 1, ty)
				if _circle_hits_aabb(x, y, r2, fx + 0.5 - ht, fy + 0.5 - ht, fx + 0.5 + ht, fy + 0.5 + ht):
					return false
				if cw and _circle_hits_aabb(x, y, r2, fx, fy + 0.5 - ht, fx + 0.5, fy + 0.5 + ht):
					return false
				if ce and _circle_hits_aabb(x, y, r2, fx + 0.5, fy + 0.5 - ht, fx + 1.0, fy + 0.5 + ht):
					return false
				if cn and _circle_hits_aabb(x, y, r2, fx + 0.5 - ht, fy, fx + 0.5 + ht, fy + 0.5):
					return false
				if cs and _circle_hits_aabb(x, y, r2, fx + 0.5 - ht, fy + 0.5, fx + 0.5 + ht, fy + 1.0):
					return false
				continue
			# 跨越口 'W' → 精準薄窗台碰撞（0.64m → ±0.09 格，貼近窗緣可直接翻窗）
			if c == "W":
				var is_ns_w := _is_slim_wall_conn(tx, ty - 1) and _is_slim_wall_conn(tx, ty + 1)
				if is_ns_w:
					if _circle_hits_aabb(x, y, r2, fx + 0.41, fy, fx + 0.59, fy + 1.0):
						return false
				else:
					if _circle_hits_aabb(x, y, r2, fx, fy + 0.41, fx + 1.0, fy + 0.59):
						return false
				continue
			# 矮墩 'o' → 對齊 0.36m 實物半徑
			if c == "o":
				if _circle_hits_aabb(x, y, r2, fx + 0.36, fy + 0.36, fx + 0.64, fy + 0.64):
					return false
				continue
			# 封印尖刺 'C','B' → 1:1 對齊 0.76m 實物底座（±0.21 格，不再與鄰近矮牆黏成空氣死路！）
			if c == "C" or c == "B":
				if _circle_hits_aabb(x, y, r2, fx + 0.29, fy + 0.29, fx + 0.71, fy + 0.71):
					return false
				continue
			# 封印石 'M' → 1:1 對齊 0.88m 實物底座（±0.25 格）
			if c == "M":
				if _circle_hits_aabb(x, y, r2, fx + 0.25, fy + 0.25, fx + 0.75, fy + 0.75):
					return false
				continue
			# 已放倒封鎖板 'P' / 傳送陣 'G' → 滿格封鎖
			if _circle_hits_aabb(x, y, r2, fx, fy, fx + 1.0, fy + 1.0):
				return false
	# 3D 場景實體物件（巨石、樹脂枯樹、乾草堆、長木桌、斜角殘垣）O(1) 扁平陣列 1:1 碰撞！
	var p_cell = _PROP_GRID[int(floor(y)) * W + int(floor(x))]
	if p_cell != null:
		for pr in p_cell:
			var px: float = float(pr["x"])
			var py: float = float(pr["y"])
			if str(pr["shape"]) == "circle":
				var pr_r: float = float(pr["r"]) * float(pr["scale"]) + r
				var ddx: float = x - px
				var ddy: float = y - py
				if ddx * ddx + ddy * ddy < pr_r * pr_r - 1e-9:
					return false
			else:
				if _circle_hits_obb(x, y, r2, px, py, float(pr["hx"]) * float(pr["scale"]), float(pr["hy"]) * float(pr["scale"]), float(pr["rot"])):
					return false
	return true

static func can_stand(x: float, y: float, r: float) -> bool:
	return can_stand_state(null, x, y, r, false)

# ---------- 統一視線追蹤（與薄牆＋巨石／斜垣 3D 實體 1:1 對齊，絕不再用整格方塊誤擋視線！） ----------
# 回傳單點 (x, y) 是否真正落在實體牆體或遮擋巨石內部
static func point_wall_tier(x: float, y: float) -> int:
	var tx := int(floor(x))
	var ty := int(floor(y))
	if not in_bounds(tx, ty):
		return WALL_HIGH
	var res_wt := WALL_NONE
	var c: String = str(MAP_ROWS[ty][tx])
	var wt := wall_tier_char(c)
	if wt != WALL_NONE:
		if tx == 0 or ty == 0 or tx == W - 1 or ty == H - 1:
			return wt
		if c == "#" and ((tx <= 8 and ty <= 5) or (tx >= 47 and ty >= 36)):
			return wt
		if c == "#" or c == "=":
			var lx := x - float(tx)
			var ly := y - float(ty)
			var ht := 0.090 if c == "#" else 0.078
			if absf(lx - 0.5) <= ht and absf(ly - 0.5) <= ht:
				res_wt = wt
			elif lx < 0.5 and absf(ly - 0.5) <= ht and _is_slim_wall_conn(tx - 1, ty):
				res_wt = wt
			elif lx > 0.5 and absf(ly - 0.5) <= ht and _is_slim_wall_conn(tx + 1, ty):
				res_wt = wt
			elif ly < 0.5 and absf(lx - 0.5) <= ht and _is_slim_wall_conn(tx, ty - 1):
				res_wt = wt
			elif ly > 0.5 and absf(lx - 0.5) <= ht and _is_slim_wall_conn(tx, ty + 1):
				res_wt = wt
		else:
			res_wt = wt
	if res_wt < WALL_HIGH:
		var p_sc = _PROP_SIGHT_GRID[ty * W + tx]
		if p_sc != null:
			for pr in p_sc:
				var sw: int = int(pr["sight"])
				if sw <= res_wt:
					continue
				var px: float = float(pr["x"])
				var py: float = float(pr["y"])
				if str(pr["shape"]) == "circle":
					var rr: float = float(pr["r"]) * float(pr["scale"])
					var ddx: float = x - px
					var ddy: float = y - py
					if ddx * ddx + ddy * ddy <= rr * rr:
						res_wt = sw
						if res_wt >= WALL_HIGH:
							break
				else:
					if _circle_hits_obb(x, y, 1e-6, px, py, float(pr["hx"]) * float(pr["scale"]), float(pr["hy"]) * float(pr["scale"]), float(pr["rot"])):
						res_wt = sw
	return res_wt

static func trace_sight(x1: float, y1: float, x2: float, y2: float) -> int:
	ensure_map()
	var dx: float = x2 - x1
	var dy: float = y2 - y1
	var dist := sqrt(dx * dx + dy * dy)
	if dist < 1e-6:
		return WALL_NONE
	var steps := maxi(2, int(ceil(dist / 0.14)))
	var inv_s := 1.0 / float(steps)
	var max_block := WALL_NONE
	for i in range(1, steps):
		var t := float(i) * inv_s
		var px := x1 + dx * t
		var py := y1 + dy * t
		var tx := int(floor(px))
		var ty := int(floor(py))
		if tx < 0 or ty < 0 or tx >= W or ty >= H:
			return WALL_HIGH
		var p_sc2 = _PROP_SIGHT_GRID[ty * W + tx]
		if p_sc2 != null:
			for pr2 in p_sc2:
				var sw2: int = int(pr2["sight"])
				if sw2 <= max_block:
					continue
				var prx: float = float(pr2["x"])
				var pry: float = float(pr2["y"])
				if str(pr2["shape"]) == "circle":
					var rr2: float = float(pr2["r"]) * float(pr2["scale"])
					var ddx2: float = px - prx
					var ddy2: float = py - pry
					if ddx2 * ddx2 + ddy2 * ddy2 <= rr2 * rr2:
						max_block = sw2
						if max_block >= WALL_HIGH:
							return WALL_HIGH
				else:
					if _circle_hits_obb(px, py, 1e-6, prx, pry, float(pr2["hx"]) * float(pr2["scale"]), float(pr2["hy"]) * float(pr2["scale"]), float(pr2["rot"])):
						max_block = sw2
		var c: String = MAP_ROWS[ty][tx]
		if c != "#" and c != "=":
			continue
		var wt := WALL_HIGH if c == "#" else WALL_HALF
		if wt <= max_block:
			continue
		if tx == 0 or ty == 0 or tx == W - 1 or ty == H - 1:
			if wt >= WALL_HIGH:
				return WALL_HIGH
			max_block = wt
			continue
		if c == "#" and ((tx <= 8 and ty <= 5) or (tx >= 47 and ty >= 36)):
			return WALL_HIGH
		var lx := px - float(tx)
		var ly := py - float(ty)
		var hit_slim := false
		if absf(lx - 0.5) <= 0.115 and absf(ly - 0.5) <= 0.115:
			hit_slim = true
		elif lx < 0.5 and absf(ly - 0.5) <= 0.115 and _is_slim_wall_conn(tx - 1, ty):
			hit_slim = true
		elif lx > 0.5 and absf(ly - 0.5) <= 0.115 and _is_slim_wall_conn(tx + 1, ty):
			hit_slim = true
		elif ly < 0.5 and absf(lx - 0.5) <= 0.115 and _is_slim_wall_conn(tx, ty - 1):
			hit_slim = true
		elif ly > 0.5 and absf(lx - 0.5) <= 0.115 and _is_slim_wall_conn(tx, ty + 1):
			hit_slim = true
		if hit_slim:
			if wt >= WALL_HIGH:
				return WALL_HIGH
			max_block = wt
	return max_block

# 高牆無遮蔽檢查（開局視距與低牆穿透基準）
static func has_los(_state, x1: float, y1: float, x2: float, y2: float) -> bool:
	if _state != null and _state.has("match_map"):
		return _map_line_clear(_state, Vector2(x1, y1), Vector2(x2, y2), false)
	return trace_sight(x1, y1, x2, y2) < WALL_HIGH

# 完全直視檢查（高牆 '#' 與半高牆 '=' 皆會阻擋；矮墩 'o' 雙向可看）
static func has_clear_los(_state, x1: float, y1: float, x2: float, y2: float) -> bool:
	return trace_sight(x1, y1, x2, y2) < WALL_HALF

# 統一互動／隔板阻擋檢查：高牆 '#'、半高牆 '='、已放倒封鎖板 'P'、跨越口 'W' 一律阻擋隔空牽人／治療／救人／掛椅／修機！
static func has_interact_los(state, x1: float, y1: float, x2: float, y2: float, allow_dropped_pallet: bool = false, allow_windows: bool = false) -> bool:
	if state != null and state.has("match_map"):
		return _map_line_clear(state, Vector2(x1, y1), Vector2(x2, y2), true, allow_dropped_pallet, allow_windows)
	if trace_sight(x1, y1, x2, y2) >= WALL_HALF:
		return false
	if state == null:
		return true
	var dx: float = x2 - x1
	var dy: float = y2 - y1
	var dist := sqrt(dx * dx + dy * dy)
	if dist < 1e-5:
		return true
	var steps := maxi(2, int(ceil(dist / 0.14)))
	var inv_s := 1.0 / float(steps)
	for i in range(1, steps):
		var t := float(i) * inv_s
		var tx := int(floor(x1 + dx * t))
		var ty := int(floor(y1 + dy * t))
		if not in_bounds(tx, ty):
			return false
		var c: String = MAP_ROWS[ty][tx]
		if not allow_windows and c == "W":
			return false
		if not allow_dropped_pallet and c == "P":
			var pal = _pallet_at_state(state, tx, ty)
			if pal != null and pal["state"] == "dropped":
				return false
	return true

# 攻擊穿透檢查（高牆 '#'、半高牆 '=' 與已放倒封鎖板 'P' 均不可隔物穿打；翻窗／翻板中目標另於 _do_attack 放行斷招重創）
static func has_attack_los(state, x1: float, y1: float, x2: float, y2: float, allow_dropped_pallet: bool = false) -> bool:
	return has_interact_los(state, x1, y1, x2, y2, allow_dropped_pallet, true)

# 監管者對求生者的三層視線分級："clear" | "silhouette" | "hidden"
# 規則：直線只要沒有高牆 '#' 阻擋皆可見——無遮蔽／僅矮墩 'o' 為 clear，經半高牆 '=' 為 silhouette，遇高牆 '#' 為 hidden
static func classify_regulator_sight(state, reg, surv) -> String:
	if reg == null or surv == null:
		return "hidden"
	if surv["state"] == "escaped" or surv["state"] == "eliminated":
		return "hidden"
	if surv["state"] == "chaired" or surv["state"] == "downed":
		return "clear"
	var rx := float(reg["x"])
	var ry := float(reg["y"])
	var sx := float(surv["x"])
	var sy := float(surv["y"])
	var block := trace_sight(rx, ry, sx, sy)
	if block >= WALL_HIGH:
		return "hidden" # 高牆封死視線與透視
	if block == WALL_HALF:
		return "silhouette" # 低牆／半高牆穿透：看得到輪廓與動態，不可穿打
	return "clear" # 直線無高／低牆遮蔽：全圖清晰可見

static func can_regulator_see(state, reg, surv) -> bool:
	return classify_regulator_sight(state, reg, surv) == "clear"

static func can_regulator_sense_silhouette(state, reg, surv) -> bool:
	var tier := classify_regulator_sight(state, reg, surv)
	return tier == "clear" or tier == "silhouette"

# 求生者對監管者的視角分級："clear"（心跳+緩衝內無高低牆遮擋） | "heartbeat"（心跳內隔牆模糊感應） | "none"
static func classify_survivor_sight(state, surv, reg) -> String:
	if reg == null or surv == null:
		return "none"
	if surv["state"] == "escaped" or surv["state"] == "eliminated":
		return "none"
	var cfg: Dictionary = state["config"]
	var hb_r := float(cfg.get("heartbeat_range", 11.0))
	var outer_r := hb_r + float(cfg.get("surv_buffer_range", 3.0))
	var sx := float(surv["x"])
	var sy := float(surv["y"])
	var rx := float(reg["x"])
	var ry := float(reg["y"])
	var dist := _dist(sx, sy, rx, ry)
	if dist <= outer_r and trace_sight(sx, sy, rx, ry) < WALL_HALF:
		return "clear"
	if dist <= hb_r:
		return "heartbeat"
	return "none"

static func can_survivor_see_regulator(state, surv, reg) -> bool:
	return classify_survivor_sight(state, surv, reg) == "clear"

static func heartbeat_on(state, surv, reg) -> bool:
	if surv == null or reg == null:
		return false
	if surv["state"] == "escaped" or surv["state"] == "eliminated":
		return false
	return _dist(float(surv["x"]), float(surv["y"]), float(reg["x"]), float(reg["y"])) <= float(state["config"]["heartbeat_range"])

# ---------- 亂數（mulberry32） ----------
static func _rng_next(state: Dictionary) -> float:
	var a: int = (int(state["_rng"]) + 0x6D2B79F5) & 0xFFFFFFFF
	state["_rng"] = a
	var t := ((a ^ (a >> 15)) * (1 | a)) & 0xFFFFFFFF
	t = (t + (((t ^ (t >> 7)) * (61 | t)) & 0xFFFFFFFF)) ^ t
	t = t & 0xFFFFFFFF
	return float((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0

# ---------- 建立對局 ----------
static func create_match(opts: Dictionary = {}) -> Dictionary:
	ensure_map()
	var town_map: Dictionary = {}
	var requested_map := str(opts.get("map_id", ""))
	if requested_map in ["town_v01", "town_v02"]:
		var layout := preload("res://scripts/town_layout.gd").new()
		if layout.load_layout() == OK:
			town_map = layout.match_map(requested_map == "town_v02")
		if town_map.is_empty():
			push_error("無法建立 %s 對局：地圖資料載入失敗" % requested_map)
			return {}
	var is_town := not town_map.is_empty()
	var cfg: Dictionary = CONFIG.duplicate()
	var over: Dictionary = opts.get("config", {})
	for k in over:
		cfg[k] = over[k]
	var seed_val := 1
	if opts.has("seed") and opts["seed"] != null:
		seed_val = int(opts["seed"])
	var human_side = opts.get("human_side", null)

	# BO1 禁選（資料驅動）：6 名破陣者池由裁決者禁用 2 名→4 名出戰；2 名裁決者池由破陣者禁用 1 名→1 名出戰
	var eff_opts: Dictionary = opts.duplicate()
	var bo1_res = null
	if bool(opts.get("bo1", false)):
		bo1_res = Roles.resolve_bo1_bans(seed_val, {
			"hunter_bans": opts.get("hunter_bans", null),
			"survivor_bans": opts.get("survivor_bans", null),
			"protected_survivor": opts.get("protected_survivor", ""),
			"protected_hunter": opts.get("protected_hunter", "")
		})
		eff_opts["hunter_role"] = str(bo1_res["hunter"])
		var bo1_arr: Array = bo1_res["survivors"]
		eff_opts["survivor_roles"] = bo1_arr.duplicate()

	var state := {
		"version": VERSION,
		"bo1": bo1_res,
		"config": cfg,
		"seed": seed_val & 0xFFFFFFFF,
		"_rng": (seed_val ^ 0x9E3779B9) & 0xFFFFFFFF,
		"tick": 0,
		"time": 0.0,
		"phase": "playing",
		"result": null,
		"reason": null,
		"ended_at": null,
		"machines_done": 0,
		"gates_powered": false,
		"escaped": 0,
		"eliminated": 0,
		"time_limit": float(cfg["time_limit"]),
		"machines": [],
		"gates": [],
		"chairs": [],
		"pallets": [],
		"windows": [],
		"events": [],
		"reg_last_known": {},
		"footprints": [],
		"stats": {
			"hits": 0, "terror_shocks": 0, "downs": 0, "chairs": 0,
			"rescues": 0, "heals": 0, "pallets_dropped": 0, "pallet_stuns": 0,
			"pallets_broken": 0, "vaults": 0, "machines_done": 0, "gates_opened": 0,
			"escapes": 0, "eliminated": 0, "attacks": 0
		},
		"players": []
	}

	# 裂隙（地窖）2 處固定隨機刷新點（修完 2 座封印石顯現、僅剩 1 名破陣者時敞開逃生！）
	var hatch_defs := [
		{"id": "H1", "label": "中場北裂隙", "x": 26.5, "y": 13.5},
		{"id": "H2", "label": "西廊南裂隙", "x": 15.5, "y": 29.5}
	]
	if is_town:
		state["map_id"] = town_map["id"]
		state["match_map"] = town_map
		hatch_defs = [
			{"id": "H1", "label": "小鎮北廣場裂隙", "x": 41.5, "y": 25.5},
			{"id": "H2", "label": "小鎮西街裂隙", "x": 14.5, "y": 31.5}
		]
	var h_pick: Dictionary = hatch_defs[int(absi(seed_val)) % hatch_defs.size()].duplicate()
	h_pick["state"] = "hidden" # hidden / closed / open
	state["hatch"] = h_pick
	state["reveal_pings"] = []

	# 每局隨機（或依 opts["basement"] 指定）啟用 NW 或 SE 深淵地下室之一（未啟用側封死門洞）
	var active_basement: String = "nw" if (int(absi(seed_val)) % 2 == 0) else "se"
	if opts.has("basement") and str(opts["basement"]) in ["nw", "se"]:
		active_basement = str(opts["basement"])
	state["active_basement"] = "" if is_town else active_basement

	for md in (town_map["machines"] if is_town else MACHINE_DEFS):
		state["machines"].append({
			"id": md["id"], "label": md["label"],
			"tx": md["tx"], "ty": md["ty"], "x": md["x"], "y": md["y"],
			"progress": 0.0, "done": false, "workers": 0, "worker_rate": 0.0, "ping": 0.0
		})
	for gd in (town_map["gates"] if is_town else GATE_DEFS):
		state["gates"].append({
			"id": gd["id"], "label": gd["label"],
			"tx": gd["tx"], "ty": gd["ty"], "x": gd["x"], "y": gd["y"],
			"progress": 0.0, "open": false, "ping": 0.0
		})
	for cd in (town_map["chairs"] if is_town else CHAIR_DEFS):
		state["chairs"].append({
			"id": cd["id"], "tx": cd["tx"], "ty": cd["ty"], "x": cd["x"], "y": cd["y"],
			"basement": false, "vault": "", "occupant": null, "ping": 0.0
		})
	for bd in ([] if is_town else BASEMENT_CHAIR_DEFS):
		if str(bd["vault"]) == active_basement:
			state["chairs"].append({
				"id": bd["id"], "tx": bd["tx"], "ty": bd["ty"], "x": bd["x"], "y": bd["y"],
				"basement": true, "vault": active_basement, "occupant": null, "ping": 0.0
			})
	for pd in (town_map["pallets"] if is_town else PALLET_DEFS):
		state["pallets"].append({
			"id": pd["id"], "tx": pd["tx"], "ty": pd["ty"], "x": pd["x"], "y": pd["y"],
			"orient": pd["orient"], "tier": pd["tier"],
			"state": "upright" # upright / dropped / broken
		})
	for wd in (town_map["windows"] if is_town else WINDOW_DEFS):
		state["windows"].append({
			"id": wd["id"], "tx": wd["tx"], "ty": wd["ty"], "x": wd["x"], "y": wd["y"],
			"orient": wd["orient"]
		})

	# 依種子（或 opts["spawn_preset"] / 12 格先後手區域選點 surv_cells+hunter_cell）決定開局落點
	var h_sp: Dictionary = {}
	var s_sps: Array = []
	if is_town:
		var hunter: Vector2 = town_map["hunter_spawn"]
		h_sp = {"x": hunter.x, "y": hunter.y}
		for runner: Vector2 in town_map["survivor_spawns"]:
			s_sps.append([runner.x, runner.y])
		state["spawn_preset"] = str(town_map["id"]).to_upper()
		state["spawn_preset_name"] = "小鎮固定點"
	else:
		var preset_idx := int(absi(seed_val)) % SPAWN_PRESETS.size()
		if opts.has("spawn_preset") and opts["spawn_preset"] != null and int(opts["spawn_preset"]) >= 0:
			preset_idx = posmod(int(opts["spawn_preset"]), SPAWN_PRESETS.size())
		var preset: Dictionary = SPAWN_PRESETS[preset_idx]
		state["spawn_preset"] = preset["id"]
		state["spawn_preset_name"] = preset["name"]
		state["grid_deploy"] = {}
		h_sp = preset["hunter"]
		s_sps = preset["survivors"]
		if opts.has("surv_cells") and opts["surv_cells"] is Array and (opts["surv_cells"] as Array).size() > 0:
			var hc_in: int = int(opts.get("hunter_cell", -1))
			var gd_res: Dictionary = Roles.resolve_grid_deploy(opts["surv_cells"], hc_in, seed_val)
			var hv_g: Vector2 = gd_res["hunter"]
			h_sp = {"x": hv_g.x, "y": hv_g.y}
			s_sps = gd_res["survivors"]
			state["grid_deploy"] = gd_res
			state["spawn_preset"] = "GRID12"
			state["spawn_preset_name"] = "12格區域選點（裁決:%s）" % str(gd_res["hunter_label"])
		elif opts.has("deploy_zones") and opts["deploy_zones"] is Dictionary:
			var dz: Dictionary = opts["deploy_zones"]
			if dz.has("hunter") and dz["hunter"] is Vector2:
				var hv: Vector2 = dz["hunter"]
				h_sp = {"x": hv.x, "y": hv.y}
			if dz.has("survivors") and dz["survivors"] is Array and (dz["survivors"] as Array).size() == 4:
				s_sps = dz["survivors"]

	# 裁決者 (index 0) — 出生點終極保底校正，杜絕任何模式刷進牆或石頭裡卡死！
	var r_init: float = float(cfg["radius"])
	var h_pos := Vector2(float(h_sp["x"]), float(h_sp["y"]))
	if not can_stand_state(state, h_pos.x, h_pos.y, r_init):
		h_pos = Roles.find_safe_stand_pos(state, h_pos.x, h_pos.y, r_init)
	state["players"].append({
		"id": "R", "name": "裁決者", "role": "regulator",
		"is_human": human_side == "regulator",
		"x": h_pos.x, "y": h_pos.y,
		"vx": 0.0, "vy": 0.0,
		"facing": -PI * 0.5,
		"state": "active",
		"recovery": 0.0,      # 收勢／揮空／暈眩 硬直時間
		"stun_t": 0.0,        # 封鎖板震暈剩餘
		"attack_anim": 0.0,
		"atk_seq": 0,
		"carrying_id": null,  # 攝縛押送中的倒地破陣者 ID
		"action": null        # break_pallet / vault_window / null
	})

	# 4 名破陣者 (index 1..4) — 出生點終極保底校正
	for i in range(4):
		var sp = s_sps[i]
		var s_pos := Vector2(float(sp[0]), float(sp[1]))
		if not can_stand_state(state, s_pos.x, s_pos.y, r_init):
			s_pos = Roles.find_safe_stand_pos(state, s_pos.x, s_pos.y, r_init)
		state["players"].append({
			"id": "S%d" % (i + 1), "name": "破陣者 %d" % (i + 1), "role": "survivor",
			"is_human": human_side == "survivor" and i == 0,
			"x": s_pos.x, "y": s_pos.y,
			"vx": 0.0, "vy": 0.0,
			"facing": 0.0 if i % 2 == 0 else PI,
			"state": "healthy",   # healthy / injured / downed / carried / chaired / escaped / eliminated
			"boost": 0.0,
			"invuln": 0.0,
			"bleedout": float(cfg["bleedout_time"]),
			"heal_progress": 0.0, # 累計調息進度（被打斷保留）
			"chair_time": 0.0,    # 累計封印尖刺拘束時間（0..60）
			"chair_count": 0,     # 拘束次數（1=一拘, 2=二拘, 3=秒封）
			"chair_half_passed": false, # 是否已過半封線（>=50%）
			"chair_id": null,
			"action": null        # decode / gate / rescue / heal / vault_window / vault_pallet
		})

	Roles.init_match_role_state(state, eff_opts)
	add_event(state, "start", "對局開始（%s %s）：4 名破陣者 vs %s（解封 5 座封印石激活傳送陣）" % [str(state["spawn_preset"]), str(state["spawn_preset_name"]), str(state["players"][0]["name"])])
	if bo1_res != null:
		var hb_names: Array = []
		for sid_b in bo1_res["hunter_bans"]:
			hb_names.append(str(Roles.survivor_info(str(sid_b))["name"]))
		var sb_names: Array = []
		for hid_b in bo1_res["survivor_bans"]:
			sb_names.append(str(Roles.hunter_info(str(hid_b))["name"]))
		var field_names: Array = []
		for fs in state["players"]:
			if str(fs["role"]) == "survivor":
				field_names.append(str(fs.get("char_name", "")))
		add_event(state, "bo1_bans", "BO1 禁選：裁決者禁用 %s；破陣者禁用 %s → 出戰 %s vs %s" % [
			"、".join(PackedStringArray(hb_names)),
			"、".join(PackedStringArray(sb_names)),
			str(state["players"][0]["char_name"]),
			"/".join(PackedStringArray(field_names))
		])
	return state

static func get_player(state: Dictionary, id: String) -> Dictionary:
	for p in state["players"]:
		if p["id"] == id:
			return p
	return {}

static func regulator_of(state: Dictionary) -> Dictionary:
	return state["players"][0]

static func survivor_list(state: Dictionary) -> Array:
	var out: Array = []
	for i in range(1, state["players"].size()):
		out.append(state["players"][i])
	return out

static func add_event(state: Dictionary, kind: String, text: String, extra: Dictionary = {}) -> void:
	var ev := {"tick": state["tick"], "time": state["time"], "kind": kind, "text": text}
	for k in extra:
		ev[k] = extra[k]
	state["events"].append(ev)
	if state["events"].size() > 260:
		state["events"].pop_front()

static func _num(v) -> float:
	if v == null:
		return 0.0
	return float(v)

static func _dist(ax: float, ay: float, bx: float, by: float) -> float:
	var dx := bx - ax
	var dy := by - ay
	return sqrt(dx * dx + dy * dy)

static func _can_body_stand(state: Dictionary, actor: Dictionary, nx: float, ny: float, r: float) -> bool:
	if not can_stand_state(state, nx, ny, r):
		return false
	# 裁決者 ↔ 站立破陣者之間的實戰卡位碰撞（1 格窄道／門洞可真正擋人／扛刀卡位）
	# 破陣者受擊或獲救無敵期間 (invuln > 0)、或裁決者暈眩中 (stun_t > 0) 放行，避免死角永久卡死
	var role_a: String = str(actor.get("role", ""))
	var cx: float = float(actor["x"])
	var cy: float = float(actor["y"])
	var min_sep: float = r * 2.0
	if role_a == "regulator":
		if float(actor.get("stun_t", 0.0)) > 0.0:
			return true
		for s in survivor_list(state):
			var st_s: String = str(s["state"])
			if st_s != "healthy" and st_s != "injured":
				continue
			if float(s.get("invuln", 0.0)) > 0.0:
				continue
			var ox: float = float(s["x"])
			var oy: float = float(s["y"])
			var nd: float = _dist(nx, ny, ox, oy)
			if nd < min_sep:
				var cd: float = _dist(cx, cy, ox, oy)
				if nd < cd - 1e-4:
					return false
	elif role_a == "survivor":
		var st_a: String = str(actor["state"])
		if (st_a != "healthy" and st_a != "injured") or float(actor.get("invuln", 0.0)) > 0.0:
			return true
		var reg: Dictionary = regulator_of(state)
		if float(reg.get("stun_t", 0.0)) > 0.0:
			return true
		var rx: float = float(reg["x"])
		var ry: float = float(reg["y"])
		var nd2: float = _dist(nx, ny, rx, ry)
		if nd2 < min_sep:
			var cd2: float = _dist(cx, cy, rx, ry)
			if nd2 < cd2 - 1e-4:
				return false
		# 三頭犬合獵分頭實體卡位（窄口擋人！）
		for hd in state.get("cerberus_heads", []):
			var ndh: float = _dist(nx, ny, float(hd["x"]), float(hd["y"]))
			if ndh < min_sep:
				var cdh: float = _dist(cx, cy, float(hd["x"]), float(hd["y"]))
				if ndh < cdh - 1e-4:
					return false
	return true

static func _try_move(state: Dictionary, p: Dictionary, dx: float, dy: float) -> bool:
	var r: float = float(state["config"]["radius"])
	# 防禦保底：若角色因任何極端位移或擊退誤入實心格，立即自動脫困回最近可站點，永不永久卡死！
	if not can_stand_state(state, float(p["x"]), float(p["y"]), r):
		var rescued: Vector2 = Roles.find_safe_stand_pos(state, float(p["x"]), float(p["y"]), r)
		p["x"] = rescued.x
		p["y"] = rescued.y
	var nx: float = float(p["x"]) + dx
	var ny: float = float(p["y"]) + dy
	if _can_body_stand(state, p, nx, ny, r):
		p["x"] = nx
		p["y"] = ny
		return true
	var moved := false
	if absf(dx) > 1e-6 and _can_body_stand(state, p, float(p["x"]) + dx, float(p["y"]), r):
		p["x"] = float(p["x"]) + dx
		moved = true
	if absf(dy) > 1e-6 and _can_body_stand(state, p, float(p["x"]), float(p["y"]) + dy, r):
		p["y"] = float(p["y"]) + dy
		moved = true
	return moved

static func _step_angle(a: float, b: float) -> float:
	var d := fmod(b - a + PI, TAU)
	if d < 0.0:
		d += TAU
	return d - PI

# ---------- 尋找互動目標（全部強制距離＋無隔牆／隔板阻擋檢查！） ----------
static func find_machine_near(state: Dictionary, p: Dictionary) -> Variant:
	var rng: float = float(state["config"]["interact_range"])
	var best = null
	var bd := rng + 1e-6
	for m in state["machines"]:
		if m["done"]:
			continue
		var d := _dist(p["x"], p["y"], m["x"], m["y"])
		if d <= bd and has_interact_los(state, float(p["x"]), float(p["y"]), float(m["x"]), float(m["y"])):
			bd = d
			best = m
	return best

static func find_gate_near(state: Dictionary, p: Dictionary) -> Variant:
	if not bool(state["gates_powered"]):
		return null
	var rng: float = float(state["config"]["interact_range"]) + 0.10
	for g in state["gates"]:
		if _dist(p["x"], p["y"], g["x"], g["y"]) <= rng and has_interact_los(state, float(p["x"]), float(p["y"]), float(g["x"]), float(g["y"])):
			return g
	return null

static func find_chair_near(state: Dictionary, p: Dictionary, want_occupied: bool) -> Variant:
	var rng: float = float(state["config"].get("chair_interact_range", 1.08))
	var best = null
	var bd := rng + 1e-6
	for c in state["chairs"]:
		if bool(c.get("broken", false)):
			continue
		var occ: bool = c["occupant"] != null
		if occ != want_occupied:
			continue
		var d := _dist(p["x"], p["y"], c["x"], c["y"])
		if d <= bd and has_interact_los(state, float(p["x"]), float(p["y"]), float(c["x"]), float(c["y"])):
			bd = d
			best = c
	return best

static func _is_pallet_vaulted_by_survivor(state: Dictionary, pal_id: String) -> bool:
	for s in survivor_list(state):
		var a = s.get("action", null)
		if a is Dictionary and str(a.get("type", "")) == "vault_pallet" and str(a.get("target_id", "")) == pal_id:
			return true
	return false

static func _is_pallet_broken_by_regulator(state: Dictionary, pal_id: String) -> bool:
	var reg := regulator_of(state)
	var a = reg.get("action", null)
	return (a is Dictionary and str(a.get("type", "")) == "break_pallet" and str(a.get("target_id", "")) == pal_id)

static func find_pallet_near(state: Dictionary, p: Dictionary, want_state: String) -> Variant:
	var rng: float = float(state["config"]["pallet_drop_range"])
	var best = null
	var bd := rng + 1e-6
	for pal in state["pallets"]:
		if pal["state"] != want_state:
			continue
		var d := _dist(p["x"], p["y"], pal["x"], pal["y"])
		if d <= bd and trace_sight(float(p["x"]), float(p["y"]), float(pal["x"]), float(pal["y"])) < WALL_HALF:
			bd = d
			best = pal
	return best

static func find_window_near(state: Dictionary, p: Dictionary) -> Variant:
	var rng := 1.35
	var best = null
	var bd := rng + 1e-6
	var px: float = float(p["x"])
	var py: float = float(p["y"])
	for w in state["windows"]:
		var wx: float = float(w["x"])
		var wy: float = float(w["y"])
		var d := _dist(px, py, wx, wy)
		if d > bd:
			continue
		# 防穿牆誤吸窗：檢查玩家至該窗較近開放面的視線不可被任何牆體隔斷
		var orient: String = str(w.get("orient", "ew"))
		var near_face: Vector2
		if orient == "ns":
			near_face = Vector2(wx + (1.0 if px >= wx else -1.0), wy)
		else:
			near_face = Vector2(wx, wy + (1.0 if py >= wy else -1.0))
		if trace_sight(px, py, near_face.x, near_face.y) >= WALL_HALF:
			continue
		bd = d
		best = w
	return best

static func find_heal_target_near(state: Dictionary, p: Dictionary) -> Variant:
	var rng := 1.35
	var best = null
	var best_score := 9999.0
	for s in survivor_list(state):
		if s["id"] == p["id"]:
			continue
		if s["state"] != "downed" and s["state"] != "injured":
			continue
		if bool(s.get("burrowed", false)) or float(s.get("oath_guard_t", 0.0)) > 0.0:
			continue
		var d := _dist(p["x"], p["y"], s["x"], s["y"])
		if d <= rng and has_interact_los(state, float(p["x"]), float(p["y"]), float(s["x"]), float(s["y"])):
			# 優先摸起倒地隊友，再治療受傷隊友
			var sc := d - (5.0 if s["state"] == "downed" else 0.0)
			if sc < best_score:
				best_score = sc
				best = s
	return best

static func _push_off_pallet(state: Dictionary, actor: Dictionary, pal: Dictionary, prefer_away_from: Variant = null) -> void:
	var r: float = float(state["config"]["radius"])
	var px := float(actor["x"])
	var py := float(actor["y"])
	var ox := float(pal["x"])
	var oy := float(pal["y"])
	if can_stand_state(state, px, py, r):
		return
	var orient: String = str(pal.get("orient", "ew"))
	var cands: Array = []
	if orient == "ew":
		cands = [Vector2(ox, oy - 1.0), Vector2(ox, oy + 1.0)]
	else:
		cands = [Vector2(ox - 1.0, oy), Vector2(ox + 1.0, oy)]
	var best_pos: Vector2 = Roles.find_safe_stand_pos(state, px, py, r)
	var best_sc := 999999.0
	for c in cands:
		var cv: Vector2 = c
		if not can_stand_state(state, cv.x, cv.y, r):
			continue
		var sc: float = cv.distance_to(Vector2(px, py))
		if prefer_away_from != null:
			var av: Vector2 = prefer_away_from
			sc -= cv.distance_to(av) * 1.5
		if sc < best_sc:
			best_sc = sc
			best_pos = cv
	actor["x"] = best_pos.x
	actor["y"] = best_pos.y

static func _vault_entry(obj: Dictionary, dest: Vector2) -> Vector2:
	# 無論角色從窗／板哪個側邊按下翻越，強制先對齊到洞口正前方的垂直進窗點，確保模型永遠「正著翻過窗／板」、不斜穿牆框！
	var ox := float(obj["x"])
	var oy := float(obj["y"])
	var orient: String = str(obj.get("orient", "ew"))
	if orient == "ns":
		var sx := 1.0 if dest.x >= ox else -1.0
		return Vector2(ox - sx * 0.72, oy)
	var sy := 1.0 if dest.y >= oy else -1.0
	return Vector2(ox, oy - sy * 0.72)

static func _vault_landing(state: Dictionary, p: Dictionary, obj: Dictionary) -> Vector2:
	# 嚴格依照窗／板實際夾牆方向 orient ("ew" 牆在左右→南北翻；"ns" 牆在上下→東西翻) 決定落點！
	# 絕不因斜角靠近 (|dx| > |dy|) 往左右實牆裡翻，且精準落於鄰格正中心 (+-1.0)＋安全校正保底防卡死！
	var r: float = float(state["config"]["radius"])
	var ox := float(obj["x"])
	var oy := float(obj["y"])
	var orient: String = str(obj.get("orient", "ew"))
	var primary: Vector2
	var fallback: Vector2
	if orient == "ns":
		# 牆在南北，通路在東西
		var sx := 1.0 if (ox - float(p["x"])) >= 0.0 else -1.0
		primary = Vector2(ox + sx * 1.0, oy)
		fallback = Vector2(ox - sx * 1.0, oy)
	else:
		# 牆在東西，通路在南北
		var sy := 1.0 if (oy - float(p["y"])) >= 0.0 else -1.0
		primary = Vector2(ox, oy + sy * 1.0)
		fallback = Vector2(ox, oy - sy * 1.0)
	if can_stand_state(state, primary.x, primary.y, r):
		return primary
	if can_stand_state(state, fallback.x, fallback.y, r):
		return fallback
	return Roles.find_safe_stand_pos(state, primary.x, primary.y, r)

# ---------- 主模擬步進 ----------
static func step(state: Dictionary, inputs: Dictionary, dt: float = 1.0 / 60.0) -> void:
	if state["phase"] != "playing":
		return
	state["tick"] = int(state["tick"]) + 1
	state["time"] = float(state["time"]) + dt

	# 公開訊號倒數
	for m in state["machines"]:
		if float(m["ping"]) > 0.0:
			m["ping"] = maxf(0.0, float(m["ping"]) - dt)
		m["workers"] = 0
		m["worker_rate"] = 0.0
	for g in state["gates"]:
		if float(g["ping"]) > 0.0:
			g["ping"] = maxf(0.0, float(g["ping"]) - dt)
	for c in state["chairs"]:
		if float(c["ping"]) > 0.0:
			c["ping"] = maxf(0.0, float(c["ping"]) - dt)

	var prev_pos := {}
	for p in state["players"]:
		prev_pos[p["id"]] = Vector2(float(p["x"]), float(p["y"]))

	# 1) 調節者
	_step_regulator(state, inputs.get("R", {}), dt)
	# 2) 巡測員
	for i in range(1, state["players"].size()):
		var p: Dictionary = state["players"][i]
		_step_survivor(state, p, inputs.get(p["id"], {}), dt)
	# 2.5) 階段二角色技能、彈道、烈波、爆波、分頭、死靈法杖、土堡與活屍自癒推進
	Roles.step_roles(state, dt)
	# 2.6) 足跡系統：心跳範圍內移動的破陣者留痕（多人交疊標記為混雜）
	Roles.step_footprints(state, prev_pos, dt)
	# 更新速度向量與監管者最後已知位置記憶
	var inv_dt := 1.0 / maxf(dt, 1e-4)
	for p in state["players"]:
		var old_p: Vector2 = prev_pos[p["id"]]
		p["vx"] = (float(p["x"]) - old_p.x) * inv_dt
		p["vy"] = (float(p["y"]) - old_p.y) * inv_dt
	_update_reg_memory(state)
	# 3) 結算同時修機效率
	_apply_machine_progress(state, dt)
	# 3.2) 裂隙（地窖）狀態推進：修完 2 機顯現、僅剩 1 名破陣者時敞開、走入直接撤離！
	_step_hatch(state)
	_step_idle_reveal(state, dt)
	# 3.5) 若場上所有未逃生/未淘汰者皆已上椅（無人能救，含最後 1 人上椅），立即放飛結算
	_check_all_chaired_elimination(state)
	# 4) 勝負檢查
	_check_end(state)

static func _step_idle_reveal(state: Dictionary, dt: float) -> void:
	# 殘局未修機／治療隊友超過 30 秒，每隔 3 秒向裁決者報點！
	var pings: Array = state.get("reveal_pings", [])
	for i in range(pings.size() - 1, -1, -1):
		var pg: Dictionary = pings[i]
		pg["t_left"] = float(pg.get("t_left", 0.0)) - dt
		if float(pg["t_left"]) <= 0.0:
			pings.remove_at(i)
	state["reveal_pings"] = pings
	var reg := regulator_of(state)
	for s in survivor_list(state):
		if str(s["state"]) not in ["healthy", "injured"]:
			s["idle_no_obj_t"] = 0.0
			s["reveal_ping_cd"] = 0.0
			continue
		var act = s.get("action", null)
		var at: String = str(act.get("type", "")) if act is Dictionary else ""
		var near_reg: bool = _dist(float(s["x"]), float(s["y"]), float(reg["x"]), float(reg["y"])) <= 10.0
		if at in ["decode", "heal", "open_gate", "rescue", "infuse_machine"] or near_reg:
			s["idle_no_obj_t"] = 0.0
			s["reveal_ping_cd"] = 0.0
		else:
			s["idle_no_obj_t"] = float(s.get("idle_no_obj_t", 0.0)) + dt
			if float(s["idle_no_obj_t"]) >= 30.0:
				s["reveal_ping_cd"] = float(s.get("reveal_ping_cd", 0.0)) - dt
				if float(s["reveal_ping_cd"]) <= 0.0:
					s["reveal_ping_cd"] = 3.0
					pings.append({"who": str(s["id"]), "name": str(s["name"]), "x": float(s["x"]), "y": float(s["y"]), "t_left": 2.6})
					add_event(state, "reveal_ping", "【報點】%s 超過 30s 未修機／治療，暴露位置！" % str(s["name"]), {"who": s["id"], "x": s["x"], "y": s["y"]})
	state["reveal_pings"] = pings

static func _step_hatch(state: Dictionary) -> void:
	var h: Dictionary = state.get("hatch", {})
	if h.is_empty():
		return
	var alive := 0
	var last_s: Dictionary = {}
	for s in survivor_list(state):
		var st_s: String = str(s["state"])
		if st_s != "escaped" and st_s != "eliminated":
			alive += 1
			last_s = s
	var hs: String = str(h.get("state", "hidden"))
	if hs == "hidden" and (int(state["machines_done"]) >= 2 or alive <= 1):
		h["state"] = "closed"
		hs = "closed"
		add_event(state, "hatch_reveal", "空間【裂隙】已於 " + str(h["label"]) + " 顯現！（僅剩 1 人時敞開）", {"x": h["x"], "y": h["y"]})
	if hs == "closed" and alive == 1:
		h["state"] = "open"
		hs = "open"
		add_event(state, "hatch_open", "空間【裂隙】已敞開！最後一名破陣者可直奔撤離！", {"x": h["x"], "y": h["y"]})
	if hs == "open" and alive == 1 and not last_s.is_empty():
		if str(last_s["state"]) in ["healthy", "injured", "downed"] and _dist(float(last_s["x"]), float(last_s["y"]), float(h["x"]), float(h["y"])) <= 0.85:
			last_s["state"] = "escaped"
			last_s["action"] = null
			state["escaped"] = int(state["escaped"]) + 1
			state["stats"]["escapes"] = int(state["stats"]["escapes"]) + 1
			add_event(state, "hatch_escape", str(last_s["name"]) + " 躍入【裂隙】成功逃脫！", {"who": last_s["id"], "x": h["x"], "y": h["y"]})

static func _check_all_chaired_elimination(state: Dictionary) -> void:
	var chaired_list: Array = []
	var can_rescue_exists := false
	for s in survivor_list(state):
		var st_s: String = str(s["state"])
		if st_s == "escaped" or st_s == "eliminated":
			continue
		if st_s == "chaired":
			chaired_list.append(s)
		else:
			can_rescue_exists = true
	if chaired_list.size() > 0 and not can_rescue_exists:
		var cmax := float(state["config"]["chair_time"])
		for s2 in chaired_list:
			s2["chair_time"] = cmax
			s2["chair_half_passed"] = true
			s2["state"] = "eliminated"
			s2["action"] = null
			for c in state["chairs"]:
				if c["id"] == s2["chair_id"]:
					c["occupant"] = null
					break
			s2["chair_id"] = null
			state["eliminated"] = int(state["eliminated"]) + 1
			state["stats"]["eliminated"] = int(state["stats"]["eliminated"]) + 1
			add_event(state, "eliminated", str(s2["name"]) + " 無人可救直接封逐", {"who": s2["id"], "x": s2["x"], "y": s2["y"]})

static func _update_reg_memory(state: Dictionary) -> void:
	var reg := regulator_of(state)
	var mem: Dictionary = state["reg_last_known"]
	var now_t := float(state["time"])
	var ttl := float(state["config"].get("reg_last_known_ttl", 4.0))
	for s in survivor_list(state):
		var sid := str(s["id"])
		if s["state"] == "escaped" or s["state"] == "eliminated":
			mem.erase(sid)
			continue
		var tier := classify_regulator_sight(state, reg, s)
		if tier == "clear" or tier == "silhouette":
			mem[sid] = {"id": sid, "x": float(s["x"]), "y": float(s["y"]), "t": now_t, "zone": region_of(int(floor(float(s["x"]))), int(floor(float(s["y"]))))}
		elif mem.has(sid):
			if now_t - float(mem[sid]["t"]) > ttl:
				mem.erase(sid)

static func _step_regulator(state: Dictionary, inp: Dictionary, dt: float) -> void:
	var reg: Dictionary = state["players"][0]
	var cfg: Dictionary = state["config"]
	if float(reg["attack_anim"]) > 0.0:
		reg["attack_anim"] = maxf(0.0, float(reg["attack_anim"]) - dt)
	if float(reg["stun_t"]) > 0.0:
		Talents.cancel_teleport_if_active(state, reg)
		reg["stun_t"] = maxf(0.0, float(reg["stun_t"]) - dt)
	if float(reg["recovery"]) > 0.0:
		reg["recovery"] = maxf(0.0, float(reg["recovery"]) - dt)
		return # 擦刀／空刀／暈眩中不可移動與操作

	# 同步牽起倒地求生者位置
	if reg["carrying_id"] != null:
		var carried := get_player(state, str(reg["carrying_id"]))
		if carried.is_empty() or carried["state"] != "carried":
			reg["carrying_id"] = null
		else:
			# 掙扎系統（地圖緊湊：搖滿 10.0s 自動掙脫受傷並震暈裁決者 2.8s，不額外給無敵與加速！）
			carried["struggle"] = float(carried.get("struggle", 0.0)) + dt
			if float(carried["struggle"]) >= float(cfg.get("struggle_max", 7.0)):
				carried["struggle"] = 0.0
				carried["state"] = "injured"
				carried["hp"] = 1.0
				carried["invuln"] = 0.0
				carried["boost"] = 0.0
				var esc_p := Roles.find_safe_stand_pos(state, float(reg["x"]), float(reg["y"]), 0.30)
				carried["x"] = esc_p.x; carried["y"] = esc_p.y
				reg["carrying_id"] = null
				reg["stun_t"] = maxf(float(reg["stun_t"]), 2.8)
				reg["recovery"] = maxf(float(reg["recovery"]), 2.8)
				add_event(state, "struggle_escape", "%s 掙扎脫困！震暈裁決者 2.8s！" % str(carried["name"]), {"who": carried["id"], "x": carried["x"], "y": carried["y"]})

	if inp.has("aim") and inp["aim"] != null:
		reg["facing"] = float(inp["aim"])

	# 進行中的踩板／翻窗／施法／三頭犬滑模飛掠
	if reg["action"] != null:
		var act: Dictionary = reg["action"]
		if str(act["type"]) == "cerberus_lunge":
			Roles.step_cerberus_lunge(state, reg, act, dt)
			return
		act["progress"] = float(act["progress"]) + dt
		if float(act["progress"]) >= float(act["duration"]):
			if act["type"] == "break_pallet":
				for pal in state["pallets"]:
					if pal["id"] == act["target_id"]:
						pal["state"] = "broken"
						state["stats"]["pallets_broken"] += 1
						add_event(state, "pallet_break", "裁決者擊碎了封鎖板", {"x": pal["x"], "y": pal["y"]})
						break
			elif act["type"] == "vault_window":
				var dest: Vector2 = act["dest"]
				var r_v: float = float(cfg["radius"])
				if not can_stand_state(state, dest.x, dest.y, r_v):
					dest = Roles.find_safe_stand_pos(state, dest.x, dest.y, r_v)
				reg["x"] = dest.x
				reg["y"] = dest.y
			elif act["type"] == "cast_wave":
				Roles.release_wave_projectile(state, reg, float(act.get("aim", reg["facing"])), int(act.get("level", 3)))
			elif act["type"] == "cast_zone_wave":
				Roles.release_zone_wave(state, reg, act.get("target", {}), bool(act.get("tier2", false)))
			elif act["type"] == "cast_burst":
				Roles.set_recovery(reg, 1.40)
			elif act["type"] == "cast_teleport":
				Talents.finish_teleport(state, reg, act)
			elif act["type"] == "pickup_downed":
				var pv := get_player(state, str(act.get("target_id", "")))
				if not pv.is_empty() and str(pv["state"]) == "downed" and not bool(pv.get("burrowed", false)) and _dist(reg["x"], reg["y"], pv["x"], pv["y"]) <= float(cfg.get("pickup_range", 1.05)) + 0.35:
					pv["state"] = "carried"
					pv["action"] = null
					reg["carrying_id"] = pv["id"]
					add_event(state, "pickup", "裁決者攝縛了 " + str(pv["name"]), {"who": pv["id"], "x": pv["x"], "y": pv["y"]})
			elif act["type"] == "chair_survivor":
				var ch_id_a: String = str(act.get("target_id", ""))
				var empty_ch2: Dictionary = {}
				for ce in state["chairs"]:
					if str(ce["id"]) == ch_id_a and ce["occupant"] == null:
						empty_ch2 = ce
						break
				if reg["carrying_id"] != null and not empty_ch2.is_empty():
					var victim := get_player(state, str(reg["carrying_id"]))
					var chair_max := float(cfg["chair_time"])
					var half_t := chair_max * 0.5
					victim["chair_count"] = int(victim.get("chair_count", 0)) + 1
					victim["struggle"] = 0.0
					var cnt := int(victim["chair_count"])
					reg["carrying_id"] = null
					state["stats"]["chairs"] += 1
					if bool(victim.get("chair_half_passed", false)) or cnt >= 3:
						victim["chair_time"] = chair_max
						victim["chair_half_passed"] = true
						victim["state"] = "eliminated"
						victim["chair_id"] = null
						victim["action"] = null
						victim["x"] = empty_ch2["x"]
						victim["y"] = empty_ch2["y"]
						empty_ch2["occupant"] = null
						if not bool(empty_ch2.get("basement", false)):
							empty_ch2["broken"] = true
						empty_ch2["ping"] = float(cfg["signal_linger"])
						state["eliminated"] += 1
						state["stats"]["eliminated"] += 1
						add_event(state, "eliminated", str(victim["name"]) + " 再次拘束直接封逐（已過半封線/三拘）", {"who": victim["id"], "x": empty_ch2["x"], "y": empty_ch2["y"]})
					else:
						if cnt == 2:
							victim["chair_time"] = maxf(float(victim["chair_time"]), half_t)
							victim["chair_half_passed"] = true
						victim["state"] = "chaired"
						victim["chair_id"] = empty_ch2["id"]
						victim["x"] = empty_ch2["x"]
						victim["y"] = empty_ch2["y"]
						empty_ch2["occupant"] = victim["id"]
						empty_ch2["ping"] = float(cfg["signal_linger"])
						var stage_txt := "（二拘已過半封線！）" if cnt == 2 else "（一拘）"
						add_event(state, "chair", str(victim["name"]) + " 被拘束於封印尖刺" + stage_txt, {"who": victim["id"], "x": empty_ch2["x"], "y": empty_ch2["y"]})
			reg["action"] = null
		return

	var mx := _num(inp.get("move_x", 0.0))
	var my := _num(inp.get("move_y", 0.0))
	var mag := sqrt(mx * mx + my * my)
	if mag > 1e-6:
		mx /= mag
		my /= mag
	var moving := mag > 0.05

	# 交互鍵（牽人／掛椅／踩板／翻窗）
	if bool(inp.get("interact", false)):
		if reg["carrying_id"] != null:
			var empty_ch = find_chair_near(state, reg, false)
			if empty_ch != null:
				var c_dur: float = float(cfg.get("chair_anim_time", 1.20))
				reg["action"] = {"type": "chair_survivor", "target_id": str(empty_ch["id"]), "progress": 0.0, "duration": c_dur}
				return
		else:
			# 優先攝縛倒地者（收緊距離至 1.05 格＋強制 1.40s 牽起動畫！）
			var pk_rng: float = float(cfg.get("pickup_range", 1.05))
			for s in survivor_list(state):
				if s["state"] == "downed" and not bool(s.get("burrowed", false)) and _dist(reg["x"], reg["y"], s["x"], s["y"]) <= pk_rng and has_interact_los(state, float(reg["x"]), float(reg["y"]), float(s["x"]), float(s["y"])):
					var pk_dur: float = float(cfg.get("pickup_time", 1.40))
					reg["action"] = {"type": "pickup_downed", "target_id": str(s["id"]), "progress": 0.0, "duration": pk_dur}
					return
			# 踩碎已放倒的木板（破陣者正在翻板時不可同時踩板！）
			var pal = find_pallet_near(state, reg, "dropped")
			if pal != null and not _is_pallet_vaulted_by_survivor(state, str(pal["id"])):
				reg["action"] = {"type": "break_pallet", "target_id": pal["id"], "progress": 0.0, "duration": float(cfg["pallet_break_time"])}
				return
			# 翻窗（強制對齊洞口正前方並鎖定垂直朝向，側邊按過窗也會正著翻過！）
			var win = find_window_near(state, reg)
			if win != null:
				var dest := _vault_landing(state, reg, win)
				var raw_sp := Vector2(float(reg["x"]), float(reg["y"]))
				var entry_w := _vault_entry(win, dest)
				reg["facing"] = atan2(dest.y - entry_w.y, dest.x - entry_w.x)
				reg["action"] = {"type": "vault_window", "target_id": win["id"], "progress": 0.0, "duration": float(cfg["window_vault_reg_time"]), "raw_start": raw_sp, "start": entry_w, "dest": dest}
				return

	# 輔助特質（瞬閃 Blink／虛空傳送 Teleport，按鍵 V）＋ 角色主動技能（Q/R/F）
	if Talents.try_use_hunter_trait(state, reg, inp):
		return
	Roles.handle_regulator_skills(state, reg, inp)
	if float(reg["recovery"]) > 0.0 or reg["action"] != null:
		return

	# 移動
	if moving:
		var slow_mul: float = 0.30 if float(reg.get("sage_slow_t", 0.0)) > 0.0 else 1.0
		var head_out_mul: float = 0.90 if (str(reg.get("char_id", "")) == "cerberus" and not state.get("cerberus_heads", []).is_empty()) else 1.0
		var spd: float = float(reg.get("base_speed", cfg["regulator_speed"])) * (float(cfg["carry_speed_mul"]) if reg["carrying_id"] != null else 1.0) * slow_mul * head_out_mul
		_try_move(state, reg, mx * spd * dt, my * spd * dt)
		if not inp.has("aim") or inp["aim"] == null:
			reg["facing"] = atan2(my, mx)
		if reg["carrying_id"] != null:
			var c2 := get_player(state, str(reg["carrying_id"]))
			if not c2.is_empty():
				c2["x"] = reg["x"]
				c2["y"] = reg["y"]

	# 攻擊（含恐懼震懾、擦刀硬直，以及攝縛押送中的近距「氣球刀」防堵路卡死！）
	if bool(inp.get("attack", false)):
		_do_attack(state, reg)

static func _do_attack(state: Dictionary, reg: Dictionary) -> void:
	var cfg: Dictionary = state["config"]
	state["stats"]["attacks"] += 1
	reg["atk_seq"] = int(reg.get("atk_seq", 0)) + 1
	reg["attack_anim"] = float(cfg["attack_anim"])
	var base_rng: float = 1.25 if reg["carrying_id"] != null else float(cfg["attack_range"])
	var rng: float = base_rng + float(cfg["radius"])
	var half_rad := deg_to_rad(float(cfg["attack_half_angle_deg"]))
	var hit_target = null
	var best_d := rng + 1e-6

	for s in survivor_list(state):
		if s["state"] != "healthy" and s["state"] != "injured":
			continue
		if float(s["invuln"]) > 0.0 or float(s.get("gale_dash_t", 0.0)) > 0.0 or bool(s.get("on_bastion", false)):
			continue
		var d := _dist(reg["x"], reg["y"], s["x"], s["y"])
		var s_act_t: String = str(s["action"].get("type", "")) if s["action"] is Dictionary else ""
		var is_vault_shock: bool = (s_act_t == "vault_window" or s_act_t == "vault_pallet")
		# 打交互震懾（尤其翻板／翻窗）：裁決者必須貼近交互點（<= 1.30 格），絕不可隔遠空揮打震懾！
		var eff_rng: float = minf(rng, 1.30) if is_vault_shock else rng
		if d > eff_rng:
			continue
		var ang := atan2(float(s["y"]) - float(reg["y"]), float(s["x"]) - float(reg["x"]))
		if absf(_step_angle(float(reg["facing"]), ang)) > half_rad:
			continue
		var vaulting_pal: bool = (s_act_t == "vault_pallet")
		if not has_attack_los(state, float(reg["x"]), float(reg["y"]), float(s["x"]), float(s["y"]), vaulting_pal):
			continue
		if d < best_d:
			best_d = d
			hit_target = s

	if hit_target == null:
		# 彈刀判定：揮刀扇形內砍到建築／高牆／矮牆／已放倒封鎖板 → 觸發彈刀火花與 1.45s 硬直！
		var hit_wall := false
		var bounce_pt := Vector2(float(reg["x"]) + cos(float(reg["facing"])) * base_rng, float(reg["y"]) + sin(float(reg["facing"])) * base_rng)
		var rx_a: float = float(reg["x"])
		var ry_a: float = float(reg["y"])
		for off_f in [-0.85, -0.42, 0.0, 0.42, 0.85]:
			var ray_ang: float = float(reg["facing"]) + half_rad * float(off_f)
			var rdx: float = cos(ray_ang)
			var rdy: float = sin(ray_ang)
			var max_rd: float = base_rng + 0.15
			for step_i in range(1, 9):
				var td: float = max_rd * (float(step_i) / 8.0)
				var sx: float = rx_a + rdx * td
				var sy: float = ry_a + rdy * td
				var pt_wt := point_wall_tier(sx, sy)
				var pt_pal = _pallet_at_state(state, int(floor(sx)), int(floor(sy)))
				var hit_drop_pal: bool = (pt_pal != null and str(pt_pal["state"]) == "dropped")
				if pt_wt >= WALL_HALF or hit_drop_pal:
					hit_wall = true
					bounce_pt = Vector2(sx, sy)
					break
			if hit_wall:
				break
		if hit_wall:
			Roles.set_recovery(reg, float(cfg.get("attack_bounce_recovery", 1.45)))
			add_event(state, "attack_bounce", "彈刀！刀刃擊中建築／障礙", {"x": bounce_pt.x, "y": bounce_pt.y})
		else:
			Roles.set_recovery(reg, float(cfg["attack_miss_recovery"]))
			add_event(state, "attack_miss", "裁決者揮空", {"x": reg["x"], "y": reg["y"]})
		return

	state["stats"]["hits"] += 1
	var is_balloon_hit: bool = (reg["carrying_id"] != null)
	var base_dmg: float = float(reg.get("basic_damage", 1.0))
	if float(reg.get("final_verdict_t", 0.0)) > 0.0:
		base_dmg = maxf(base_dmg, 2.0) # 【終末裁決】（去版權一刀斬）：通電後 120s 內普攻必為 2.0 一擊倒地
	var base_rec: float = float(reg.get("hit_recovery", cfg["attack_hit_recovery"]))
	var dmg_res: Dictionary = Roles.apply_damage(state, reg, hit_target, base_dmg, "basic_attack", {"allow_terror_shock": true})
	# 氣球刀（攝縛押送中命中）不擦刀！一般普攻命中（含打中騎士盾牌）一律吃完整擦刀硬直！
	if not is_balloon_hit:
		Roles.set_recovery(reg, base_rec)

static func _step_survivor(state: Dictionary, p: Dictionary, inp: Dictionary, dt: float) -> void:
	var cfg: Dictionary = state["config"]
	if p["state"] == "escaped" or p["state"] == "eliminated" or p["state"] == "carried":
		return
	if float(p["boost"]) > 0.0:
		p["boost"] = maxf(0.0, float(p["boost"]) - dt)
	if float(p["invuln"]) > 0.0:
		p["invuln"] = maxf(0.0, float(p["invuln"]) - dt)

	# 風羽行者【旋風突進】中：強制高速位移（無視輸入、不觸發一般互動），全程無敵由 Roles.apply_damage 判定
	if float(p.get("gale_dash_t", 0.0)) > 0.0 and (p["state"] == "healthy" or p["state"] == "injured"):
		Roles.step_gale_dash(state, p, dt)
		return

	if p["state"] == "chaired":
		var prev_ct := float(p["chair_time"])
		var chair_max := float(cfg["chair_time"])
		var half_t := chair_max * 0.5
		var c_rate: float = 0.91 if Talents.has_minor(p, "slow_chair") else 1.0
		p["chair_time"] = prev_ct + dt * c_rate
		if not bool(p.get("chair_half_passed", false)) and float(p["chair_time"]) >= half_t:
			p["chair_half_passed"] = true
			add_event(state, "chair_half", str(p["name"]) + " 封禁過半！（再拘將直接封逐）", {"who": p["id"], "x": p["x"], "y": p["y"]})
		if float(p["chair_time"]) >= chair_max:
			p["chair_time"] = chair_max
			p["state"] = "eliminated"
			p["action"] = null
			for c in state["chairs"]:
				if c["id"] == p["chair_id"]:
					c["occupant"] = null
					if not bool(c.get("basement", false)):
						c["broken"] = true
					break
			p["chair_id"] = null
			state["eliminated"] += 1
			state["stats"]["eliminated"] += 1
			add_event(state, "eliminated", str(p["name"]) + " 已被封逐", {"who": p["id"], "x": p["x"], "y": p["y"]})
		return

	if p["state"] == "downed":
		# 先觸發活屍埋地等倒地可用技能，再嚴格先結算放血（埋地 1.25×；歸零立即淘汰絕不死人賴場！）
		Roles.handle_survivor_skills(state, p, inp)
		if not bool(p.get("burrowed", false)):
			var dmx := _num(inp.get("move_x", 0.0))
			var dmy := _num(inp.get("move_y", 0.0))
			var dmag := sqrt(dmx * dmx + dmy * dmy)
			if dmag > 0.05:
				var crawl_spd: float = 0.30 * (1.60 if Talents.has_minor(p, "iron_will") else 1.0)
				_try_move(state, p, (dmx / dmag) * crawl_spd * dt, (dmy / dmag) * crawl_spd * dt)
				p["facing"] = atan2(dmy, dmx)
		var b_rate: float = 1.25 if bool(p.get("burrowed", false)) else 1.0
		p["bleedout"] = float(p["bleedout"]) - dt * b_rate
		if float(p["bleedout"]) <= 0.0:
			p["bleedout"] = 0.0
			p["burrowed"] = false
			p["burrow_t"] = 0.0
			p["state"] = "eliminated"
			state["eliminated"] += 1
			state["stats"]["eliminated"] += 1
			add_event(state, "eliminated", str(p["name"]) + " 力竭封逐", {"who": p["id"], "x": p["x"], "y": p["y"]})
		return

	# 死靈法杖插地讀條（0.85s 期間可遭打斷而不扣次數；讀滿插穩即不可破壞、5s 必救！）
	if p["action"] != null and str(p["action"]["type"]) == "plant_staff":
		var sa: Dictionary = p["action"]
		sa["progress"] = float(sa["progress"]) + dt
		if float(sa["progress"]) >= float(sa["duration"]):
			p["staff_charges"] = maxi(0, int(p["staff_charges"]) - 1)
			p["staff_cd"] = 25.0
			state["necro_staffs"].append({
				"owner_id": p["id"],
				"target_chair_id": sa["target_chair_id"],
				"target_occupant_id": sa["target_occupant_id"],
				"x": float(p["x"]),
				"y": float(p["y"]),
				"elapsed": 0.0,
				"t_left": 5.0,
				"indestructible": true
			})
			p["action"] = null
			add_event(state, "staff_planted", str(p["name"]) + " 插穩【不可破壞死靈法杖】！（5s 後必定隔空救人）", {"who": p["id"], "x": p["x"], "y": p["y"]})
		return

	# 苦行僧／受贈隊友【苦行灌注】0.60s 讀條（本人 +20%、受贈隊友 +12%）
	if p["action"] != null and str(p["action"]["type"]) == "infuse_machine":
		var ia: Dictionary = p["action"]
		ia["progress"] = float(ia["progress"]) + dt
		if float(ia["progress"]) >= float(ia["duration"]):
			var is_gifted: bool = bool(ia.get("gifted", false))
			var need_t_i: float = float(cfg["machine_decode_time"])
			var add_pct: float = maxf(0.10, float(p.get("ascetic_gifted_pct", 0.10))) if is_gifted else 0.20
			for m_i in state["machines"]:
				if str(m_i["id"]) == str(ia["target_id"]) and not bool(m_i["done"]):
					if is_gifted:
						p["ascetic_gifted_bars"] = 0
						p["ascetic_gifted_pct"] = 0.0
					else:
						p["ascetic_bars"] = maxf(0.0, float(p.get("ascetic_bars", 0.0)) - 1.0)
					p["ascetic_infuse_cd"] = 3.0
					m_i["progress"] = minf(need_t_i, float(m_i["progress"]) + need_t_i * add_pct)
					add_event(state, "ascetic_infuse", "%s 灌注 %s +%d%%！" % [str(p["name"]), str(m_i["id"]), int(round(add_pct * 100.0))], {"who": p["id"], "x": m_i["x"], "y": m_i["y"]})
					if float(m_i["progress"]) >= need_t_i:
						m_i["done"] = true
						m_i["ping"] = float(cfg["signal_linger"])
						state["machines_done"] = int(state["machines_done"]) + 1
						state["stats"]["machines_done"] += 1
						add_event(state, "machine_done", str(m_i["label"]) + " 已解封（%d/%d）" % [int(state["machines_done"]), int(cfg["machines_needed"])], {"x": m_i["x"], "y": m_i["y"]})
						if int(state["machines_done"]) >= int(cfg["machines_needed"]) and not bool(state["gates_powered"]):
							state["gates_powered"] = true
							for g_i in state["gates"]:
								g_i["ping"] = float(cfg["signal_linger"])
							add_event(state, "gates_powered", "5 座封印石已解封！北／南兩座傳送陣已激活！")
							Talents.trigger_last_spark_all(state)
					break
			p["action"] = null
		return

	# 破陣者主動技能（Q/R/F -> skill1/2/3）
	Roles.handle_survivor_skills(state, p, inp)
	if p["action"] != null and str(p["action"]["type"]) in ["plant_staff", "infuse_machine"]:
		return
	# 飛輪效應（0.40s 免傷免控短衝刺）
	if float(p.get("phase_dash_t", 0.0)) > 0.0 and (p["state"] == "healthy" or p["state"] == "injured"):
		Talents.step_phase_dash(state, p, dt)
		return
	# 風羽行者：技能觸發當拍即進入旋風突進（不執行一般移動／互動）
	if float(p.get("gale_dash_t", 0.0)) > 0.0 and (p["state"] == "healthy" or p["state"] == "injured"):
		Roles.step_gale_dash(state, p, dt)
		return
	# 風羽行者：落地收勢 0.15s（不可移動／互動／翻越）
	if float(p.get("gale_land_t", 0.0)) > 0.0:
		p["gale_land_t"] = maxf(0.0, float(p.get("gale_land_t", 0.0)) - dt)
		return
	if bool(p.get("on_bastion", false)):
		return

	# 翻窗／翻板中（不可移動）
	if p["action"] != null and (p["action"]["type"] == "vault_window" or p["action"]["type"] == "vault_pallet"):
		var va: Dictionary = p["action"]
		va["progress"] = float(va["progress"]) + dt
		if float(va["progress"]) >= float(va["duration"]):
			var dest: Vector2 = va["dest"]
			var r_vs: float = float(cfg["radius"])
			if not can_stand_state(state, dest.x, dest.y, r_vs):
				dest = Roles.find_safe_stand_pos(state, dest.x, dest.y, r_vs)
			p["x"] = dest.x
			p["y"] = dest.y
			var was_win: bool = (va["type"] == "vault_window")
			p["action"] = null
			state["stats"]["vaults"] += 1
			Talents.trigger_wind_vault(state, p, was_win)
		return

	# 解除傳送陣開啟後，必須真正走到圓形「陣眼中央」（距離 <= 0.38 格）才算撤離成功！
	if bool(state["gates_powered"]):
		for g in state["gates"]:
			if g["open"] and _dist(p["x"], p["y"], g["x"], g["y"]) <= 0.38:
				p["state"] = "escaped"
				p["action"] = null
				state["escaped"] += 1
				state["stats"]["escapes"] += 1
				add_event(state, "escape", str(p["name"]) + " 步入" + str(g["label"]) + "陣眼成功撤離！", {"who": p["id"], "x": g["x"], "y": g["y"]})
				return

	var mx := _num(inp.get("move_x", 0.0))
	var my := _num(inp.get("move_y", 0.0))
	var mag := sqrt(mx * mx + my * my)
	if mag > 1e-6:
		mx /= mag
		my /= mag
	var moving := mag > 0.05
	var want_e := bool(inp.get("interact", false))

	if want_e and not moving:
		# 1) 救椅上隊友
		var occ_ch = find_chair_near(state, p, true)
		if occ_ch != null:
			if p["action"] == null or p["action"]["type"] != "rescue" or p["action"]["target_id"] != occ_ch["id"]:
				p["action"] = {"type": "rescue", "target_id": occ_ch["id"], "progress": 0.0, "duration": float(cfg["rescue_time"])}
			p["action"]["progress"] = float(p["action"]["progress"]) + dt
			if float(p["action"]["progress"]) >= float(p["action"]["duration"]):
				var saved := get_player(state, str(occ_ch["occupant"]))
				occ_ch["occupant"] = null
				saved["state"] = "injured"
				saved["hp"] = 1.0
				saved["chair_id"] = null
				saved["invuln"] = float(cfg["rescue_invuln"])
				saved["x"] = p["x"]
				saved["y"] = p["y"]
				state["stats"]["rescues"] += 1
				add_event(state, "rescue", str(p["name"]) + " 救下了 " + str(saved["name"]), {"who": saved["id"], "x": occ_ch["x"], "y": occ_ch["y"]})
				Talents.trigger_oath_guard(state, p, saved)
				p["action"] = null
			return
		# 2) 放倒木板（全員推離防卡板＋檢查砸暈調節者＋氣球砸救）
		var up_pal = find_pallet_near(state, p, "upright")
		if up_pal != null:
			up_pal["state"] = "dropped"
			state["stats"]["pallets_dropped"] += 1
			_push_off_pallet(state, p, up_pal)
			for other_s in survivor_list(state):
				if other_s["id"] != p["id"] and other_s["state"] in ["healthy", "injured", "downed"]:
					_push_off_pallet(state, other_s, up_pal)
			var reg: Dictionary = state["players"][0]
			if _dist(reg["x"], reg["y"], up_pal["x"], up_pal["y"]) <= float(cfg["pallet_stun_range"]):
				_push_off_pallet(state, reg, up_pal, Vector2(float(p["x"]), float(p["y"])))
				var stun_dur: float = float(cfg["pallet_stun_time"]) * (1.20 if Talents.has_minor(p, "heavy_slam") else 1.0)
				reg["stun_t"] = stun_dur
				reg["recovery"] = maxf(float(reg["recovery"]), stun_dur)
				reg["action"] = null
				state["stats"]["pallet_stuns"] += 1
				# 氣球砸救：監管牽人時被板砸暈 → 被牽求生者立即掙脫落地受傷＋無敵加速
				if reg["carrying_id"] != null:
					var freed := get_player(state, str(reg["carrying_id"]))
					reg["carrying_id"] = null
					if not freed.is_empty() and freed["state"] == "carried":
						freed["state"] = "injured"
						freed["hp"] = 1.0
						freed["invuln"] = float(cfg["rescue_invuln"])
						freed["boost"] = float(cfg["hit_boost_time"])
						freed["x"] = p["x"]
						freed["y"] = p["y"]
						state["stats"]["rescues"] += 1
						add_event(state, "rescue", str(p["name"]) + " 震斷攝縛，救下 " + str(freed["name"]) + "！", {"who": freed["id"], "x": up_pal["x"], "y": up_pal["y"]})
				add_event(state, "pallet_stun", str(p["name"]) + " 放下封鎖板震退了裁決者！", {"who": p["id"], "x": up_pal["x"], "y": up_pal["y"]})
			else:
				_push_off_pallet(state, reg, up_pal, Vector2(float(p["x"]), float(p["y"])))
				add_event(state, "pallet_drop", str(p["name"]) + " 放下了封鎖板", {"who": p["id"], "x": up_pal["x"], "y": up_pal["y"]})
			p["action"] = null
			return
		# 2.5) 治療倒地／受傷隊友（進度保留、吃受治倍率如活屍 2.0×、單次滿調息固定回 +1.0 血上限 2.0）
		var heal_t = find_heal_target_near(state, p)
		if heal_t != null:
			var h_dur: float = float(cfg["heal_time"])
			var h_mul: float = float(heal_t.get("heal_received_mul", 1.0)) * (1.20 if Talents.has_minor(p, "quick_heal") else 1.0)
			var h_prog: float = float(heal_t.get("heal_progress", 0.0)) + dt * h_mul
			heal_t["heal_progress"] = h_prog
			p["action"] = {"type": "heal", "target_id": heal_t["id"], "progress": h_prog, "duration": h_dur}
			if h_prog >= h_dur:
				heal_t["heal_progress"] = 0.0
				var cur_hp: float = 0.0 if heal_t["state"] == "downed" else float(heal_t.get("hp", 1.0))
				var new_hp: float = minf(2.0, roundf((cur_hp + 1.0) * 2.0) * 0.5)
				heal_t["hp"] = new_hp
				if heal_t["state"] == "downed":
					heal_t["state"] = "injured"
					heal_t["invuln"] = float(cfg["hit_invuln"])
				elif new_hp >= 1.99:
					heal_t["state"] = "healthy"
				else:
					heal_t["state"] = "injured"
				state["stats"]["heals"] += 1
				add_event(state, "heal", "%s 調息治癒了 %s（目前 %.1f/2.0）" % [str(p["name"]), str(heal_t["name"]), new_hp], {"who": heal_t["id"], "x": heal_t["x"], "y": heal_t["y"]})
				p["action"] = null
			return
		# 3) 開逃生門（門不能合修：同一時間只能有 1 名破陣者點門！）
		var gate = find_gate_near(state, p)
		if gate != null and not bool(gate["open"]):
			var gate_busy := false
			for other_s in survivor_list(state):
				if str(other_s["id"]) == str(p["id"]):
					continue
				var o_act = other_s.get("action", null)
				if o_act is Dictionary and str(o_act.get("type", "")) == "gate" and str(o_act.get("target_id", "")) == str(gate["id"]):
					gate_busy = true
					break
			if gate_busy:
				if p["action"] != null and str(p["action"].get("type", "")) == "gate":
					p["action"] = null
				return
			p["action"] = {"type": "gate", "target_id": gate["id"], "progress": float(gate["progress"]), "duration": float(cfg["gate_open_time"])}
			gate["progress"] = float(gate["progress"]) + dt
			gate["ping"] = 0.25
			p["action"]["progress"] = float(gate["progress"])
			if float(gate["progress"]) >= float(cfg["gate_open_time"]):
				gate["open"] = true
				gate["ping"] = float(cfg["signal_linger"])
				state["stats"]["gates_opened"] += 1
				add_event(state, "gate_open", str(gate["label"]) + " 已開啟！", {"x": gate["x"], "y": gate["y"]})
				p["action"] = null
			return
		# 4) 修機台（實際進度在 _apply_machine_progress 依人數遞減＋角色 decode_mul 結算）
		var mach = find_machine_near(state, p)
		if mach != null and not bool(state["gates_powered"]):
			p["action"] = {"type": "decode", "target_id": mach["id"], "progress": float(mach["progress"]), "duration": float(cfg["machine_decode_time"])}
			mach["workers"] = int(mach["workers"]) + 1
			var dec_rate: float = float(p.get("decode_mul", 1.0))
			# 苦行僧被動【越修越快】：95% + 每層 10%（最高 135%）
			if str(p.get("char_id", "")) == "ascetic":
				dec_rate = 0.95 + 0.10 * float(mini(4, int(p.get("ascetic_stacks", 0))))
			# 賢者【自修律動】：15s 內自身解印 +30%（130%）
			if float(p.get("sage_self_t", 0.0)) > 0.0:
				dec_rate *= 1.30
			mach["worker_rate"] = float(mach.get("worker_rate", 0.0)) + dec_rate
			return
	elif want_e and moving:
		# 移動時按 E 可快速翻窗／翻已放倒的板（賢者 -12%、苦行僧 -15%）
		var cid_v: String = str(p.get("char_id", ""))
		var vault_mul: float = 1.12 if cid_v == "sage" else (1.15 if cid_v == "ascetic" else 1.0)
		var win = find_window_near(state, p)
		if win != null:
			var dest := _vault_landing(state, p, win)
			var raw_sw := Vector2(float(p["x"]), float(p["y"]))
			var entry_sw := _vault_entry(win, dest)
			p["facing"] = atan2(dest.y - entry_sw.y, dest.x - entry_sw.x)
			p["action"] = {"type": "vault_window", "target_id": win["id"], "progress": 0.0, "duration": float(cfg["window_vault_surv_time"]) * vault_mul, "raw_start": raw_sw, "start": entry_sw, "dest": dest}
			return
		var dr_pal = find_pallet_near(state, p, "dropped")
		if dr_pal != null and not _is_pallet_broken_by_regulator(state, str(dr_pal["id"])):
			var dest2 := _vault_landing(state, p, dr_pal)
			var raw_sp2 := Vector2(float(p["x"]), float(p["y"]))
			var entry_sp2 := _vault_entry(dr_pal, dest2)
			p["facing"] = atan2(dest2.y - entry_sp2.y, dest2.x - entry_sp2.x)
			p["action"] = {"type": "vault_pallet", "target_id": dr_pal["id"], "progress": 0.0, "duration": float(cfg["pallet_vault_surv_time"]) * vault_mul, "raw_start": raw_sp2, "start": entry_sp2, "dest": dest2}
			return

	# 非持續交互 → 取消當前動作（機台／大門進度會保留在物件本身！）
	if p["action"] != null:
		p["action"] = null

	if moving:
		var t_boost: float = float(p.get("talent_boost_mul", 1.0)) if float(p.get("talent_boost_t", 0.0)) > 0.0 else 1.0
		var spd: float = float(cfg["survivor_speed"]) \
			* (float(cfg["injured_speed_mul"]) if p["state"] == "injured" else 1.0) \
			* (float(cfg["hit_boost_mul"]) if float(p["boost"]) > 0.0 else 1.0) \
			* t_boost
		_try_move(state, p, mx * spd * dt, my * spd * dt)
		p["facing"] = atan2(my, mx)

static func _apply_machine_progress(state: Dictionary, dt: float) -> void:
	var cfg: Dictionary = state["config"]
	var need_t: float = float(cfg["machine_decode_time"])
	var accel_start: float = float(cfg.get("machine_decode_accel_start", 150.0))
	var accel_time: float = float(cfg.get("machine_decode_accel_time", 55.0))
	var accel_mul: float = (need_t / accel_time) if (float(state["time"]) >= accel_start and accel_time > 0.0) else 1.0
	var mul_table := [0.0, 1.0, 1.33, 1.65, 1.95]
	for m in state["machines"]:
		if m["done"]:
			continue
		var w := int(m["workers"])
		if w <= 0:
			continue
		var avg_mul: float = float(m.get("worker_rate", float(w))) / float(w)
		var eff: float = mul_table[mini(w, 4)] * avg_mul * accel_mul
		m["progress"] = float(m["progress"]) + dt * eff
		if float(m["progress"]) >= need_t:
			m["progress"] = need_t
			m["done"] = true
			m["ping"] = float(cfg["signal_linger"])
			state["machines_done"] = int(state["machines_done"]) + 1
			state["stats"]["machines_done"] += 1
			add_event(state, "machine_done", str(m["label"]) + " 已解封（%d/%d）" % [int(state["machines_done"]), int(cfg["machines_needed"])], {"x": m["x"], "y": m["y"]})
			if int(state["machines_done"]) >= int(cfg["machines_needed"]) and not bool(state["gates_powered"]):
				state["gates_powered"] = true
				for g in state["gates"]:
					g["ping"] = float(cfg["signal_linger"])
				add_event(state, "gates_powered", "5 座封印石已解封！北／南兩座傳送陣已激活！")
				Talents.trigger_last_spark_all(state)

static func _check_end(state: Dictionary) -> void:
	# 嚴格對局結算：必須打到 4 人全數結算（逃生 + 淘汰 == 4）或時間上限，絕不在 3 殺／3 跑提前截斷，確保四殺與四跑可完整打出！
	var esc := int(state["escaped"])
	var elim := int(state["eliminated"])
	var left := 4 - esc - elim
	if left == 0:
		_finish_by_counts(state, esc, elim, "all_resolved")
	elif float(state["time"]) >= float(state["time_limit"]):
		_finish_by_counts(state, esc, elim, "timeout")

static func _finish_by_counts(state: Dictionary, esc: int, elim: int, reason: String) -> void:
	var res := "tie"
	var code := "draw_2e2k"
	var label := "平局（2 撤 2 封）"
	if esc == 4:
		res = "surveyors"
		code = "4_escape"
		label = "破陣方全撤完勝（4 撤 0 封）"
	elif esc == 3:
		res = "surveyors"
		code = "3_escape"
		label = "破陣方三撤獲勝（3 撤 %d 封）" % elim
	elif esc == 2:
		res = "tie"
		code = "draw_2e"
		label = "平局（2 撤 %d 封%s）" % [elim, "・超時" if reason == "timeout" else ""]
	elif elim == 4:
		res = "regulator"
		code = "4k"
		label = "裁決者四封完勝（4 封 0 撤）"
	elif elim == 3:
		res = "regulator"
		code = "3k"
		label = "裁決者三封獲勝（3 封 %d 撤%s）" % [esc, "・超時" if reason == "timeout" else ""]
	else:
		res = "regulator"
		code = "timeout_reg_win"
		label = "裁決者超時獲勝（%d 撤 %d 封 %d 未撤）" % [esc, elim, 4 - esc - elim]
	_finish(state, res, reason, code, label)

static func _finish(state: Dictionary, result: String, reason: String, code: String = "", label: String = "") -> void:
	if state["phase"] == "over":
		return
	state["phase"] = "over"
	state["result"] = result
	state["reason"] = reason
	state["outcome_code"] = code
	state["outcome_label"] = label
	state["ended_at"] = state["time"]
	var txt := label if label != "" else ("巡測員陣營勝利" if result == "surveyors" else ("場域調節者勝利" if result == "regulator" else "平手"))
	add_event(state, "end", txt)

static func active_signals(state: Dictionary) -> Array:
	var out: Array = []
	for m in state["machines"]:
		if float(m["ping"]) > 0.0:
			out.append({"kind": "machine", "id": m["id"], "x": m["x"], "y": m["y"], "label": m["label"]})
	for g in state["gates"]:
		if float(g["ping"]) > 0.0:
			out.append({"kind": "gate", "id": g["id"], "x": g["x"], "y": g["y"], "label": g["label"]})
	for c in state["chairs"]:
		if float(c["ping"]) > 0.0:
			out.append({"kind": "chair", "id": c["id"], "x": c["x"], "y": c["y"], "label": "封印尖刺"})
	return out

static func _activity_tag(p: Dictionary) -> String:
	var st := str(p["state"])
	if st == "downed" or st == "chaired" or st == "carried":
		return st
	if p["action"] != null:
		var at := str(p["action"]["type"])
		if at == "decode":
			return "decoding"
		if at == "gate":
			return "opening_gate"
		if at == "rescue":
			return "rescuing"
		if at == "vault_window" or at == "vault_pallet":
			return "vaulting"
		return at
	var spd := sqrt(float(p.get("vx", 0.0)) * float(p.get("vx", 0.0)) + float(p.get("vy", 0.0)) * float(p.get("vy", 0.0)))
	return "moving" if spd > 0.35 else "idle"

static func _quantize_dir_8(dx: float, dy: float) -> Vector2:
	var ang := atan2(dy, dx)
	var snapped := roundf(ang / (PI * 0.25)) * (PI * 0.25)
	return Vector2(cos(snapped), sin(snapped))

# 密碼機相對進度分級（3D 視覺映射為天線抖動強度；Bot 直接讀取幾%到幾%區間）
static func machine_progress_band(progress: float, need: float) -> Dictionary:
	var pct := clampf(progress / maxf(need, 1.0) * 100.0, 0.0, 100.0)
	if pct >= 99.9:
		return {"band": "100%", "min_pct": 100, "max_pct": 100, "shake_level": 0}
	if pct <= 0.1:
		return {"band": "0%", "min_pct": 0, "max_pct": 0, "shake_level": 0}
	if pct <= 25.0:
		return {"band": "1-25%", "min_pct": 1, "max_pct": 25, "shake_level": 1}
	if pct <= 50.0:
		return {"band": "26-50%", "min_pct": 26, "max_pct": 50, "shake_level": 2}
	if pct <= 75.0:
		return {"band": "51-75%", "min_pct": 51, "max_pct": 75, "shake_level": 3}
	return {"band": "76-99%", "min_pct": 76, "max_pct": 99, "shake_level": 4}

static func build_roster_info(state: Dictionary, include_team_activity: bool) -> Array:
	var cfg: Dictionary = state["config"]
	var cmax := float(cfg["chair_time"])
	var bmax := float(cfg["bleedout_time"])
	var out: Array = []
	for s in survivor_list(state):
		var row := {
			"id": s["id"],
			"name": s["name"],
			"char_id": str(s.get("char_id", "base_runner")),
			"char_name": str(s.get("char_name", "破陣者")),
			"state": s["state"],
			"hp": float(s.get("hp", 2.0)),
			"hp_max": float(s.get("hp_max", 2.0)),
			"burrowed": bool(s.get("burrowed", false)),
			"on_bastion": bool(s.get("on_bastion", false)),
			"chair_time": float(s.get("chair_time", 0.0)),
			"chair_max": cmax,
			"chair_count": int(s.get("chair_count", 0)),
			"chair_half_passed": bool(s.get("chair_half_passed", false)),
			"bleedout": float(s.get("bleedout", bmax)),
			"bleedout_max": bmax,
			"activity": ""
		}
		if include_team_activity:
			row["activity"] = _activity_tag(s)
		out.append(row)
	return out

# 足跡公開情報（裁決者視角／Bot 唯一可讀入口）：刻意不含 who / id / 角色，防止從足跡反推身分
static func footprint_intel(state: Dictionary) -> Array:
	var cfg: Dictionary = state["config"]
	var life: float = maxf(float(cfg.get("footprint_lifetime", 5.0)), 0.01)
	var now_t: float = float(state["time"])
	var out: Array = []
	var raw: Array = state.get("footprints", [])
	for f in raw:
		var age: float = maxf(0.0, now_t - float(f["t"]))
		if age >= life:
			continue
		var fresh: float = clampf(1.0 - age / life, 0.0, 1.0)
		out.append({
			"x": float(f["x"]), "y": float(f["y"]),
			"dir_x": float(f["dx"]), "dir_y": float(f["dy"]),
			"age": age, "fresh": fresh,
			"mixed": bool(f.get("mixed", false)),
			"leading": fresh >= 0.80
		})
	return out

static func observe_for_regulator(state: Dictionary, _id: String = "R") -> Dictionary:
	var reg: Dictionary = regulator_of(state)
	var now_t := float(state["time"])
	var ttl := float(state["config"].get("reg_last_known_ttl", 4.0))
	var mem: Dictionary = state.get("reg_last_known", {})
	var vis: Array = []
	var sils: Array = []
	var last_known: Array = []
	var zone_counts := {}

	for s in survivor_list(state):
		var st_s := str(s["state"])
		if st_s == "escaped" or st_s == "eliminated":
			continue
		var sid := str(s["id"])
		var tier := classify_regulator_sight(state, reg, s)
		var act_tag := _activity_tag(s)
		var rz := region_of(int(floor(float(s["x"]))), int(floor(float(s["y"]))))
		if tier == "clear":
			vis.append({
				"id": sid, "x": s["x"], "y": s["y"],
				"facing": s["facing"], "vx": s.get("vx", 0.0), "vy": s.get("vy", 0.0),
				"state": st_s, "activity": act_tag
			})
			zone_counts[rz] = int(zone_counts.get(rz, 0)) + 1
		elif tier == "silhouette":
			# 低牆穿透區／中遠距輪廓：只給輪廓位置、移動向量與狀態標籤，不給精準朝向與交互進度條
			sils.append({
				"id": sid, "x": s["x"], "y": s["y"],
				"vx": s.get("vx", 0.0), "vy": s.get("vy", 0.0),
				"state": st_s, "activity": act_tag
			})
			zone_counts[rz] = int(zone_counts.get(rz, 0)) + 1
		else:
			# 高牆遮蔽區：不給精準實體；若有近期目擊紀錄則給最後已知殘影
			if mem.has(sid):
				var age := now_t - float(mem[sid]["t"])
				if age <= ttl:
					last_known.append({"id": sid, "x": mem[sid]["x"], "y": mem[sid]["y"], "age": age, "zone": mem[sid]["zone"]})
			# 遠距非高牆遮蔽或正在觸發公開機台/大門交互者，納入宏觀分區群聚（高牆內靜止藏匿不暴露）
			var block := trace_sight(float(reg["x"]), float(reg["y"]), float(s["x"]), float(s["y"]))
			if block < WALL_HIGH or act_tag == "decoding" or act_tag == "opening_gate":
				zone_counts[rz] = int(zone_counts.get(rz, 0)) + 1

	var need_t: float = float(state["config"]["machine_decode_time"])
	var active_machines: Array = []
	var machine_intel: Array = []
	for m in state["machines"]:
		var is_done: bool = bool(m["done"])
		var is_act: bool = (not is_done) and int(m["workers"]) > 0
		# 資訊差規則：僅在「正在被解印（workers > 0）」時才抖動並回報相對進度區間；沒人碰時完全靜止（idle）！
		var band_str: String = "idle"
		var min_p: int = -1
		var max_p: int = -1
		var s_lvl: int = 0
		if is_done:
			band_str = "100%"
			min_p = 100
			max_p = 100
			s_lvl = 0
		elif is_act:
			var band_info: Dictionary = machine_progress_band(float(m["progress"]), need_t)
			band_str = str(band_info["band"])
			min_p = int(band_info["min_pct"])
			max_p = int(band_info["max_pct"])
			s_lvl = int(band_info["shake_level"])
		var mrow := {
			"id": m["id"], "label": m["label"],
			"x": m["x"], "y": m["y"],
			"zone": region_of(int(m["tx"]), int(m["ty"])),
			"done": is_done,
			"active": is_act,
			"progress_band": band_str,
			"min_pct": min_p,
			"max_pct": max_p,
			"shake_level": s_lvl
		}
		machine_intel.append(mrow)
		if is_act:
			active_machines.append(mrow)
	var chair_intel: Array = []
	for c in state["chairs"]:
		chair_intel.append({
			"id": c["id"], "x": c["x"], "y": c["y"],
			"occupied": c["occupant"] != null,
			"occupant": c["occupant"]
		})
	var gate_macro: Array = []
	for g in state["gates"]:
		gate_macro.append({
			"id": g["id"], "label": g["label"], "x": g["x"], "y": g["y"],
			"powered": bool(state["gates_powered"]),
			"open": bool(g["open"]),
			"being_opened": float(g["ping"]) > 0.0 and not bool(g["open"])
		})
	var zone_clusters: Array = []
	for zk in zone_counts.keys():
		zone_clusters.append({"zone": zk, "count": zone_counts[zk]})

	return {
		"side": "regulator",
		"self": {"x": reg["x"], "y": reg["y"], "facing": reg["facing"], "recovery": reg["recovery"], "carrying_id": reg["carrying_id"]},
		"visible": vis,
		"silhouettes": sils,
		"last_known": last_known,
		"footprints": footprint_intel(state),
		"roster": build_roster_info(state, false),
		"machines": machine_intel,
		"chairs": chair_intel,
		"macro": {
			"active_machines": active_machines,
			"zone_clusters": zone_clusters,
			"gates": gate_macro
		},
		"signals": active_signals(state),
		"machines_done": state["machines_done"],
		"gates_powered": state["gates_powered"]
	}

static func observe_for_survivor(state: Dictionary, id: String) -> Dictionary:
	var me := get_player(state, id)
	var reg := regulator_of(state)
	var tier := classify_survivor_sight(state, me, reg)
	var rinfo := {
		"tier": tier,
		"visible": tier == "clear",
		"sensed": tier == "clear" or tier == "heartbeat",
		"x": null, "y": null, "facing": null,
		"dist": null, "dist_band": "none",
		"dir_x": 0.0, "dir_y": 0.0
	}
	var dx := float(reg["x"]) - float(me["x"])
	var dy := float(reg["y"]) - float(me["y"])
	var d := maxf(0.001, sqrt(dx * dx + dy * dy))
	if tier == "clear":
		# 心跳外緣＋極短緩衝內且無高/低牆遮擋 → 精準站位與朝向
		rinfo["x"] = reg["x"]
		rinfo["y"] = reg["y"]
		rinfo["facing"] = reg["facing"]
		rinfo["dist"] = d
		rinfo["dist_band"] = "close" if d <= 5.0 else ("mid" if d <= 9.0 else "edge")
		rinfo["dir_x"] = dx / d
		rinfo["dir_y"] = dy / d
	elif tier == "heartbeat":
		# 心跳半徑內但隔牆 → 只給 8 方位模糊方向與距離區間，不給精準座標與朝向
		var qdir := _quantize_dir_8(dx, dy)
		rinfo["dir_x"] = qdir.x
		rinfo["dir_y"] = qdir.y
		rinfo["dist_band"] = "close" if d <= 5.0 else ("mid" if d <= 8.5 else "edge")
	# tier == "none"：超出心跳+緩衝範圍 → 不給站位與朝向，僅靠 signals 取得事件提示

	var allies: Array = []
	for s in survivor_list(state):
		allies.append({"id": s["id"], "x": s["x"], "y": s["y"], "state": s["state"]})
	return {
		"side": "survivor",
		"self": {"id": me["id"], "x": me["x"], "y": me["y"], "state": me["state"], "action": me["action"]},
		"allies": allies,
		"roster": build_roster_info(state, true),
		"regulator": rinfo,
		"signals": active_signals(state),
		"machines_done": state["machines_done"],
		"gates_powered": state["gates_powered"]
	}
