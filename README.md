# 《永夜小鎮》Evernight Town — 1v4 非對稱 AI 競技場

使用 **Godot 4.6** 打造的 1v4 非對稱 AI 競技與觀戰平台（去版權原創世界觀，60Hz 確定性裁判核心＋3D 觀戰與回放劇院）。

> **協作／接手請先閱讀：[協作文件/給裁判組的話.md](協作文件/給裁判組的話.md)**

---

## 一、目前進度與角色池

### 裁決者（Hunter）：已實裝 2 / 6
- **已實裝**：波紋司（`wave_warden`）、三頭犬（`cerberus`）
- **待實裝**：腐朽的龍人（`decayed_dragonkin`）、半人馬（`centaur`）、霜核司（`frost_warden`）、精靈術師（`spirit_weaver`）

### 破陣者（Runner）：已實裝 6＋1 / 10
- **已實裝（BO1 池 6 位）**：磐岩衛士（`rockwall_guardian`）、苦行僧（`ascetic`）、騎士（`knight`）、風羽行者（`gale_feather`）、賢者（`sage`）、活屍（`revenant`）
- **已實裝（保底 1 位，不進禁選池）**：基礎破陣者（`base_runner`）
- **待實裝**：戒律者（`oathkeeper`）、裂隙行者（`rift_walker`）、禁咒師（`hexbinder`）、召喚師（`summoner`）

---

## 二、現行鎖定核心數值（`work/station3d/scripts/`）

| 項目 | 現行數值 | 說明 |
|---|---|---|
| 地圖尺度 | `56 × 42` 格（4:3） | 7 機 / 2 門 / 18 椅 / 22 板（無雙短牆假板）/ 9 窗 |
| 封印石解印時間 | 基礎 **`65.0s`**／`150s` 後加速 **`55.0s`** | 單人基準 |
| 傳送陣開啟時間 | **`18.0s`** | 單人操作，不可合修 |
| 掙扎脫困 | **`10.0s`** | 脫困後裁決者吃 `2.8s` 暈眩，無額外加速／無敵 |
| 空刀硬直 / 彈刀硬直 | **`0.55s`** / **`0.55s`** | 氣球刀不擦刀 |
| 輔助特質：瞬閃 / 傳送 | 瞬閃 **`1.75` 格**（`60s / 120s`）；傳送 `50s / 100s` | 瞬閃僅供穿越單層牆／板／窗 |
| 終極天賦（原創名） | **餘燼復燃**／**不屈誓約**／**疾影跨越**／**瞬步殘影** | 裁決者通電獲得 **【終末裁決】**（`120s` 普攻 `2.0` 傷） |
| 破陣者解印／受治微調 | 風羽 `100%`、活屍 `85%`、磐岩 `75%`、苦行受治 `80%` | 三頭犬常態移速 `2.42`（放分頭 `×0.90`） |

---

## 三、快速驗證指令

在 `work/station3d/` 目錄下使用 Godot 4.6 Console 執行：

```bash
# 語法檢查
godot --headless --path . --check-only --script res://scripts/rules.gd
godot --headless --path . --check-only --script res://scripts/bots.gd
godot --headless --path . --check-only --script res://scripts/talents.gd

# 互動回歸測試（目前 pass=49 fail=0）
godot --headless --path . --script res://scripts/test_interactions.gd

# 批次無頭對局（Bot vs Bot＋黑盒子稽核）
godot --headless --path . --script res://scripts/arena_comp.gd -- \
  --jobs=<jobs.json> --out=<results.jsonl> --replays=.playtest/competition/replays --save=auto
```

---

## 四、主要目錄與文件

- [協作文件/給裁判組的話.md](協作文件/給裁判組的話.md)：設計哲學、平衡方向、AI 避坑指南與接手 TODO
- `work/station3d/scripts/`：Godot 4.6 主程式（`rules.gd` 裁判核心、`roles.gd` 角色技能、`talents.gd` 特質天賦、`bots.gd` 雙方 AI 與 `team_board` 語音白板、`world.gd` 3D 場景與特效、`ui_*.gd` BP／選點／回放介面）
- `協作文件/`：
  - [10_全專案去版權術語對齊表.md](協作文件/10_全專案去版權術語對齊表.md)
  - [11_裁決者角色池規格書.md](協作文件/11_裁決者角色池規格書.md)
  - [12_破陣者角色池規格書.md](協作文件/12_破陣者角色池規格書.md)
  - 其他歷史／輔助規格文件（`00_*.md`～`09_*.md`）

---

## 五、授權與隱私說明

- 本 repo 僅包含遊戲程式碼與公開規格文件；本地測試暫存、回放錄像、本機工具鏈請由 `.gitignore` 排除，切勿提交個人路徑或憑證。
