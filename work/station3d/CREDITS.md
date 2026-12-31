# 致謝與授權（work/station3d）

## 3D 角色模型（CC0 1.0，無需標示；在此自願註明）

| 用途 | 模型 | 套件 | 作者 |
|---|---|---|---|
| 場域調節者（R） | `Skeleton_Mage.glb` | KayKit Character Pack：Skeletons 1.0 | Kay Lousberg（https://www.kaylousberg.com） |
| 巡測員 1（S1） | `Knight.glb` | KayKit：Adventurers Character Pack 1.0 | Kay Lousberg |
| 巡測員 2（S2） | `Mage.glb` | KayKit：Adventurers Character Pack 1.0 | Kay Lousberg |
| 巡測員 3（S3） | `Rogue.glb` | KayKit：Adventurers Character Pack 1.0 | Kay Lousberg |
| 巡測員 4（S4） | `Barbarian.glb` | KayKit：Adventurers Character Pack 1.0 | Kay Lousberg |

- 授權：Creative Commons Zero（CC0 1.0）— http://creativecommons.org/publicdomain/zero/1.0/
- 原始授權文件保留在 `assets/characters/LICENSE_KayKit_Adventurers.txt` 與 `assets/characters/LICENSE_KayKit_Skeletons.txt`，依套件要求未修改。
- 僅使用套件內的模型、貼圖與內建動畫；角色比例、發光疊層、腳底光環、動畫狀態機與所有特效皆由本專案程式碼另外製作。

## 引擎與工具

- **Godot Engine 4.6**（MIT 授權）— https://godotengine.org
- **Node.js**（僅用於 `tools/run_sim.js` 並行模擬與與 2D JS 引擎比對，非遊戲執行期必需）

## 字型

- 未內嵌任何字型檔。UI 與 3D 標籤使用 Godot `SystemFont`，依序尋找 Microsoft JhengHei UI／Microsoft JhengHei／PingFang TC／Heiti TC／Noto Sans CJK TC／Noto Sans TC 等系統字型；這些字型屬於各自作業系統或授權方。

## 原創內容

- 「失序氣象站」世界觀、規則、Bot、平衡數值（v0.1.0）：本專案 `協作文件/` 與 `work/playable/`。
- 3D 場景（地板、牆體、霧氣、取樣站、上傳點、繼電器、撤離平台）、粒子與光效、鏡頭、HUD／小地圖／選單／結算介面、文案：本專案 `work/station3d/scripts/` 原創，未使用任何商業遊戲的名稱、圖像或音訊素材。
- 2D 版 `work/playable/` 的規則引擎（`rules.js`、`bots.js`）為本 3D 版規則的參考實作與逐場比對基準。
