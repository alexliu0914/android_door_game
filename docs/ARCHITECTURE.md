# Battle Evolution 程式架構

## 1. 核心想法

這款遊戲的技術難點是後期 300 名士兵、500 隻敵人、上千發子彈同時存在時仍維持 60 FPS。
所以架構圍繞一個決定：

> **遊戲玩法是一個純資料、確定性的模擬（sim）。畫面只是把模擬狀態畫出來。**

這個決定同時帶來三件事：

- **效能**：實體是緊湊陣列裡的一列資料，不是場景節點；繪製走 MultiMesh 批次。
- **可測試**：模擬不依賴場景樹，可以無頭執行。Claude 沒有手機，也能用測試與 bot 試玩證明玩法正確。
- **可重現**：相同 seed 加相同輸入得到相同結果，任何 bug 都能用 seed 重播。

## 2. 分層

```
┌────────────────────────────────────────────┐
│ app/    場景切換、模式啟動、Autoload            │
├──────────────┬─────────────────────────────┤
│ ui/  選單、HUD │ view/  3D 繪製、特效、音效、震動 │   ← 只讀 sim 狀態、消費 sim 事件
├──────────────┴─────────────────────────────┤
│ sim/    戰鬥模擬（純邏輯，無 Node）            │   ← 唯一能改戰鬥狀態的地方
├────────────────────────────────────────────┤
│ meta/   永久成長、存檔      data/  JSON 數值   │
└────────────────────────────────────────────┘
```

依賴方向只能由上往下。具體規則：

| 層 | 可以 | 不可以 |
| --- | --- | --- |
| `sim/` | 讀 `data/` 載入後的定義物件；產生事件 | 繼承 `Node`、碰場景樹、讀輸入、播音效、用全域亂數、讀系統時間 |
| `view/` | 讀 sim 狀態陣列、消費事件；用自己的亂數做純視覺變化 | 修改 sim 狀態、決定任何玩法結果 |
| `ui/` | 讀 sim 與 meta 狀態；送出指令（暫停、重來） | 直接改 sim 內部陣列 |
| `meta/` | 讀寫存檔；產生開局參數 `RunConfig` | 依賴 `view/`、`ui/` |

這些規則由 `tools/check_layers.sh` 以字串掃描強制檢查（例如 `sim/` 下不得出現 `extends Node`、
`randf(`、`get_tree(`、`Input.`），納入 `tools/check.sh`。掃描前先去掉註解。目前檢查的項目：

- `sim/`：繼承場景樹型別、碰場景樹、讀輸入、全域亂數、在 `sim/rng.gd` 以外建立 `RandomNumberGenerator`、
  讀系統時間、播音效。
- `view/`、`ui/`：不得存取其他物件的私有成員（`obj._x`；`self._x`、`super._x` 不算），見下方。
- 依賴方向：下層不得以 `res://src/<上層>/` 路徑或上層的 `class_name` 引用上層
  （`sim/` 不得引用 `app/ ui/ view/ meta/ debug/`；`src/data/` 不得引用任何其他層；
  `meta/` 不得引用 `app/ ui/ view/ debug/`；`view/`、`ui/` 不得引用 `app/`）。
- 「`view/`、`ui/` 不得修改 sim 狀態」由兩件事保證（P1 起）：
  - `SimWorld` 把可變狀態（`SimState` 與各 Store）放在私有成員，對外只有唯讀屬性。
    Godot 的 Packed 陣列以參照傳遞，所以陣列屬性回傳的是**複本**（`duplicate()`，1500 個 float 約 0.2 µs），
    改寫複本不影響模擬；純量屬性只有 getter，指派會被忽略。`tests/sim/test_world_read_only.gd` 驗證這點。
  - `check_layers.sh` 禁止 `view/`、`ui/` 存取其他物件的私有成員（`obj._x`），
    所以拿不到 `SimWorld._state`。

  `ui/`、`debug/` 對模擬的指令（生成敵人、無敵）一律放進 `SimInput`，不直接呼叫 sim 的方法，
  因此指令也是可重播的輸入。

`tools/tests/test_check_layers.sh` 用一組刻意違規的範例檔驗證每條規則確實會被抓到。

## 3. 目錄結構

```
/
├── CLAUDE.md
├── README.md
├── project.godot
├── export_presets.cfg
├── .godot-version              釘選的 Godot 版本，CI 與工具腳本都讀它
├── docs/
├── data/                       數值（JSON）
│   ├── units.json
│   ├── enemies.json
│   ├── gates.json
│   ├── bosses.json
│   ├── levels.json
│   ├── tech_tree.json
│   └── schema/                 每個資料檔的結構定義
├── src/
│   ├── app/                    game_app.gd（Autoload）、scene_router.gd
│   ├── data/                   data_registry.gd、各定義類別、驗證器
│   ├── sim/                    見第 4 節
│   ├── view/                   battle_view.gd、*_renderer.gd、army/（士兵，6.1）、camera_*.gd、vfx/、audio/
│   ├── ui/                     menu/、hud/、result/、settings/
│   ├── meta/                   progression.gd、save_store.gd
│   └── debug/                  debug_menu.gd、bot/
├── scenes/                     .tscn（只放組裝，邏輯在 src/）
├── assets/                     infantry/r5/（士兵，6.1）、models/、textures/、audio/、shaders/
├── tests/
│   ├── sim/                    模擬層單元測試
│   ├── data/                   資料驗證測試
│   ├── meta/                   存檔與成長測試
│   ├── prototypes/             原型資產與原型場景的測試
│   └── golden/                 確定性測試的基準雜湊
├── prototypes/                 與正式流程隔離的技術原型；正式 APK 的匯出設定排除整個目錄
│   └── infantry/               P4-A6.0 普通步兵：GLB、原型 shader、預覽場景、截圖與效能工具
├── tools/                      check.sh、test.sh、playtest.sh、bench.sh…
│   ├── capture/                正式遊戲的截圖與影片（P4-A6.1）
│   └── art/                    開發期美術工具（bpy 程序化建模、截圖、原型 APK），遊戲與 CI 不依賴
├── addons/gut/                 測試框架（vendored，版本固定）
└── .github/workflows/          ci.yml、build-android.yml、art-prototype.yml
```

`prototypes/` 的規則：不被 `scenes/`、`src/` 引用，腳本不宣告 `class_name`（不進入遊戲的全域類別表），
可以唯讀使用 `src/` 的類別（相機、隊形座標、既有渲染器），不得修改模擬狀態。原型被採用時才搬進 `src/` 與 `assets/`。

與原始企劃的差異：不再有 `scenes/soldiers/`、`scenes/enemies/` 這類「每種實體一個場景」的目錄，
因為實體不是節點。

## 4. 模擬層

### 4.1 進入點

```gdscript
class_name SimWorld
extends RefCounted

const DT := 1.0 / 60.0
func _init(config: RunConfig, registry: DataRegistry) -> void
func step(input: SimInput) -> void            # 前進一個固定時間步
func state_hash() -> int                      # 確定性測試用
func drain_events(into: SimEventBuffer) -> SimEventBuffer   # 交換緩衝區，見 4.6
var phase: int                                # SimWorld.Phase：RUNNING / LOST（P3 加 BOSS / WON）
# 其餘唯讀屬性：step_index、squad_x、squad_reach（軍團中心能離中央多遠，含貼牆擠壓）、各類實體的 count、位置（本步與上一步，供插值）、
# 敵人最後被命中的步數（閃白用）、預備隊人數、延後生成數、累計擊殺與開火數。
```

- `RunConfig`：seed、模式（`BATTLE` 一般戰鬥／`STRESS` 壓力測試）。之後加入關卡 id 與永久成長的開局加成。
  由呼叫端（P6 起是 `meta/`）產生，所有欄位只有 getter，建立後不可變。
- `SimInput`：本步的軍團橫向位移 `lateral`（一個 float）是玩家對模擬的**唯一**輸入。
  另有兩個 Debug 指令欄位：`spawn_enemies`（本步額外生成幾隻敵人）、`invincible`（本步士兵是否不受傷）。
  它們走同一條輸入路徑，所以 Debug 操作也能被重播。
- 時間步固定為 1/60 秒。`app/battle_app.gd` 在 `_process` 中用累加器驅動：每幀累加 `delta × 遊戲速度`，
  每滿 1/60 秒呼叫一次 `step()`（每幀最多 8 步，避免卡頓後的連鎖延遲），
  剩餘比例 `alpha` 交給 view 在本步與上一步的位置之間插值。
  不用 `_physics_process` 的原因：Debug Menu 的遊戲速度（0.25×～4×）要改變每幀的步數，
  而且插值比例要跟步進用同一個累加器才不會抖動。

### 4.2 子系統

`SimWorld.step()` 依固定順序呼叫各子系統。順序是確定性的一部分，更改要更新基準雜湊。

| 順序 | 子系統 | 職責 |
| --- | --- | --- |
| 1 | `LevelDirector` | 依關卡進度生成敵人波次、門排、觸發 Boss |
| 2 | `SquadSim` | 軍團移動、隊形目標位置、士兵補位、預備隊 |
| 3 | `EnemySim` | 敵人移動與行為、近戰攻擊、遠程開火 |
| 4 | `BossSim` | Boss 階段狀態機、攻擊預警與結算 |
| 5 | `WeaponSim` | 士兵開火計時、選擇目標、產生投射物 |
| 6 | `ProjectileSim` | 投射物移動、命中判定、傷害、爆炸 |
| 7 | `GateSim` | 門的成長、穿門判定、套用效果 |
| 8 | `Cleanup` | 回收死亡實體、結算勝敗 |

P1 實際呼叫的子系統（依上表順序，檔案在 `src/sim/`）：

| 順序 | P1 的實作 | 說明 |
| --- | --- | --- |
| 1 | `SpawnerSim` | `LevelDirector` 的暫代品：依 `data/battle.json` 的 `spawner` 以固定節奏生成普通敵人。P3-2 由 `LevelDirector` 取代 |
| 2 | `SquadSim` | 套用 `SimInput.lateral`、把軍團限制在跑道內、依固定方陣更新士兵位置；之後重建士兵的分桶 |
| 3 | `EnemySim` | 敵人推進；接觸士兵就停下近戰；越過底線就移除。之後重建敵人的分桶 |
| 5 | `WeaponSim` | 士兵開火計時；冷卻好就開火，不看前方有沒有敵人（D19） |
| 6 | `ProjectileSim` | 投射物移動、分桶命中判定、扣血 |
| 8 | `CleanupSim` | 移除血量歸零的敵人與士兵並產生事件；士兵與預備隊都歸零時判定 `LOST` |
| 8′ | `StressSim` | 只在 `STRESS` 模式：把敵人與投射物補到 `data/battle.json` 的 `stress` 目標數量 |

各子系統是只有靜態函式的類別，操作同一個 `SimState`（全部可變狀態的容器，只有 `sim/` 內部使用）。

P2 加入的子系統與改動（完整設計見 4.9）：

| 順序 | 子系統 | P2 的職責 |
| --- | --- | --- |
| 1 | `SpawnerSim` | 不變 |
| 1′ | `GateRowSim`（新） | 門排生成器 v1：依 `data/gates.json` 的節奏與價值預算產生一排門（P2-1、P2-9） |
| 2 | `SquadSim` | 加上自動隊形：需要時重排隊形格位，士兵以固定速度走向自己的格位（P2-4） |
| 3 | `EnemySim` | 不變 |
| 5 | `WeaponSim` | 套用全隊加成；同一兵種、同一欄、同一步的開火超過門檻時合併成一發（P2-6） |
| 6 | `ProjectileSim` | 成長門會擋下並吃掉子彈；命中判定改用敵人本步的移動線段（P2-3、P2-6） |
| 7 | `GateSim`（新） | 門隨捲動前進；門排到達軍團前緣時判定穿過哪一扇並套用效果（P2-1、P2-2） |
| 8 | `CleanupSim` | 士兵陣亡時從預備隊補上（P2-5；Boss 戰中改為延遲補兵與一次緊急增援，見 4.18） |

### 4.3 實體儲存

每一類實體是一個「結構的陣列」（Structure of Arrays），容量固定，用 swap-remove 刪除：

```gdscript
class_name EnemyStore
extends RefCounted

const CAPACITY := 600
var count: int = 0
var type_id: PackedInt32Array      # 對應 EnemyDef 的索引
var pos_x: PackedFloat32Array
var pos_z: PackedFloat32Array
var hp: PackedFloat32Array
var state: PackedInt32Array        # 行為狀態
var timer: PackedFloat32Array
```

`SoldierStore`（容量 300）、`ProjectileStore`（容量 1500）、`GateStore` 同理。
容量是結構性常數；到達容量時的行為必須明確定義（士兵進預備隊、投射物合併、敵人延後生成），不得靜默丟棄。

P1 的欄位（每個 Store 都另有 `prev_x`、`prev_z`：上一步的位置，只給 view 插值用）：

| Store | 欄位 |
| --- | --- |
| `SoldierStore` | `type_id`、`pos_x`、`pos_z`、`offset_x`、`offset_z`（方陣中相對軍團中心的位置）、`hp`、`fire_timer`；P3 加 `trap_step`（這個站位最後一次碰到木桶或伸出的尖刺的步數，見 4.11） |
| `EnemyStore` | `type_id`、`pos_x`、`pos_z`、`hp`、`state`（`ADVANCING`／`MELEE`）、`last_hit_step`（最後被命中的步數，閃白用） |
| `ProjectileStore` | `type_id`（發射的兵種）、`pos_x`、`pos_z`、`speed`、`damage`、`travel_left`（剩餘射程）；P2 加 `visual_count`（這一發代表幾發射擊，一般為 1） |

刪除一律用 swap-remove（最後一列搬到被刪的位置），所以索引不穩定：任何子系統都不得跨步保存索引。

P1 到達容量時的行為（`tests/sim/test_capacity.gd` 逐條測試）：

| Store | 到達容量時 | 備註 |
| --- | --- | --- |
| `SoldierStore` | `add()` 拒絕並回傳 `-1`；`SimWorld` 把多出的人數記入**預備隊**計數 | 預備隊的補位是 P2-5，P1 只保證人數不會消失 |
| `EnemyStore` | 該次生成**延後**：計入 `pending_spawns`，之後每步在有空位時依序生成 | 延後的敵人仍用生成當下的規則決定位置 |
| `ProjectileStore` | P1 是延後開火。**P2 起改為合併**：同一兵種、同一欄、同一步內，前 `merge_threshold` 發各自產生，之後的傷害併入該格本步最後一發（`visual_count` 加一）；容量滿時，該格本步已有子彈就併入，還沒有才延後開火並計入 `projectile_overflow` | 總傷害守恆，見 4.9 |

### 4.4 命中判定

不使用 Godot 物理引擎。跑道是窄長形，所以用一維欄位分桶：

- 把跑道寬度切成固定數量的欄（例如 18 欄，每欄 0.5 公尺）。
- 每步重建「每欄的敵人索引清單」。
- 投射物只檢查自己所在欄與相鄰欄的敵人，以 z 軸距離與半徑判定命中。
- 爆炸以半徑覆蓋的欄範圍查詢。

P1 的實作（`src/sim/column_grid.gd`）：

- 欄寬 0.5 m（結構性常數），欄數由跑道寬度決定（9 m → 18 欄）。
- **欄內再依 z 切成 1 m 的段**，桶是「欄 × 段」。原因：P1 的壓力情境裡敵人會在軍團前方堆積，
  單一欄可能有上百隻敵人；只分欄時每發投射物要掃整欄，分段後只掃投射物本步移動範圍涵蓋的 1～2 段。
  z 範圍由 `arena.spawn_z`、`arena.despawn_z` 決定。
- 重建用計數排序（兩次線性掃描加一次前綴和），不配置記憶體。敵人與士兵各一個 grid。
- 投射物以「上一步位置到本步位置」的線段判定，不會因為移動太快而穿過敵人；
  同時命中多隻時取路徑上最先碰到的那一隻。P2-6 起敵人也用本步的移動線段（`prev_z` 到 `pos_z`），
  見 4.9「U3 實作與上述設計的差異」。血量已歸零（本步稍早被打死）的敵人不再被命中。
  最後一步的線段截短到剩餘射程，射程外的敵人不會被打到。
- 近戰也用 grid：敵人只檢查所在欄與相鄰欄、z 在接觸距離內的士兵。
  若這一步的移動會讓敵人整個越過某個士兵的接觸範圍（速度快、半徑小時可能發生），
  敵人改停在接觸範圍的正中間（停在邊緣會因 float32 捨入落在範圍外），下一步開始近戰。一般數值下每步移動遠小於接觸範圍，不會觸發。

### 4.5 投射物與彈幕合併

- 投射物是資料列：位置、速度、傷害、剩餘穿透數、爆炸半徑。有飛行時間，不是即時命中，
  這樣成長門「吃子彈」與敵人閃避才有意義。
- 當同一兵種在同一欄、同一步內的開火數超過門檻時，合併成一發傷害加總的投射物，
  並標記 `visual_count` 供 view 畫出對應密度的彈道。總傷害守恆，投射物數量有上限。

### 4.6 事件

模擬不直接觸發任何表現，而是把事件寫入緩衝區：

```
ENEMY_HIT(x, z, damage, is_crit)   ENEMY_KILLED(x, z, type_id)
SOLDIER_KILLED(x, z, type_id)      SOLDIERS_ADDED(count, type_id)
GATE_PASSED(gate_kind, value)      GATE_GREW(gate_id, new_value)
EXPLOSION(x, z, radius)            BOSS_PHASE_CHANGED(phase)
BOSS_TELEGRAPH(shape, x, z, duration)   RUN_ENDED(result)
```

view 每幀讀取並清空緩衝區，轉成粒子、音效、傷害數字、震動。
事件緩衝區有容量上限；同類事件過多時 view 端自行合併或抽樣（純表現，不影響玩法）。

P1 的實作（`src/sim/sim_event_buffer.gd`）：

- P1 產生 `ENEMY_HIT`、`ENEMY_KILLED`、`SOLDIER_KILLED`、`RUN_ENDED`。每個事件是 `kind`、`x`、`z`、
  `value`（float）、`ival`（int）五個 Packed 陣列中的一列，容量 4096。
- 一幀可能跑好幾步，所以模擬不自己清空緩衝區。消費端呼叫 `drain_events(empty_buffer)`：
  `SimWorld` 把累積事件的緩衝區交出去，換成呼叫端給的空緩衝區，不複製也不配置。
- 緩衝區滿時，後來的事件不寫入，`dropped` 計數加一。事件只影響表現，不影響玩法與 `state_hash()`。

### 4.7 亂數

`sim/rng.gd` 包裝一個由 seed 初始化的 `RandomNumberGenerator`，並依用途拆成獨立串流
（關卡生成、敵人行為、門生成、暴擊）。拆串流的原因是：改動其中一個系統的抽樣次數時，
不會連帶改變其他系統的結果。

P1 的實作：`SimRng` 有 `SPAWN`、`ENEMY`、`GATE`、`CRIT` 四個串流，每個串流的種子由 run seed 與串流編號
經 SplitMix64 混合而得。P1 只用到 `SPAWN`（生成位置）。各串流的內部狀態納入 `state_hash()`。
D24 加第五個串流 `SCHEDULE`（遭遇排程，開局一次抽完，見 4.12）。
P4-A 加第六個串流 `BOSS`（Boss 的攻擊選擇與移動目標，只在 Boss 戰抽，見 4.13）；既有串流的種子不變。

### 4.8 確定性的邊界

- 保證範圍：同一個建置版本、同一平台上，相同 `RunConfig` 加相同輸入序列得到相同 `state_hash()`。
- 不保證跨平台逐位元相同（浮點實作可能不同）。確定性測試的基準雜湊以 CI 的 Linux 環境為準。

### 4.9 P2：門、軍團與彈幕合併

設計時比較過兩種門的表示法：每扇門一個 `RefCounted` 物件，或是和其他實體一樣的 `GateStore` 結構陣列。
門很少（同時最多幾排），但每步每發子彈都要對門做判定，所以採用 `GateStore`，和其他 Store 一致，
子彈的熱迴圈只讀 Packed 陣列。

**門的資料（`GateStore`，容量 12，到達容量時該排延後到下一步再生成）**

| 欄位 | 說明 |
| --- | --- |
| `row` | 所屬門排的編號；一排只能拿一扇，穿過後整排移除 |
| `effect` | `GateEffect` 列舉：`COUNT`（人數 ±N）、`MULTIPLY`（×M）、`ATK`、`SPD`、`RANGE` |
| `x_min`、`x_max` | 門在跑道上的橫向範圍；同一排的門鋪滿跑道 |
| `z`、`prev_z` | 門排的位置，隨捲動速度朝軍團前進 |
| `base`、`step`、`levels`、`level` | 門的數值階梯（等差數列，D20）：第 `level` 格的值是 `base + level × step`，共 `levels` 格 |
| `level_hp` | 成長門每升一格所需的傷害，生成時依全隊戰力決定（`GAME_BALANCE.md` 5.3） |
| `damage` | 成長門累積、尚未升格的傷害 |

**每扇門都有一條數值階梯**：一般門的階梯只有一格（`levels = 1`），成長門有很多格，每格差一個取整單位
（例如 `−50, −49, …, +30`，D20）。所以「成長門」不是另一種門，而是 `levels > 1` 的門；套用效果時一律讀
`base + level × step`。這樣穿門與套用效果只有一條路徑，不用為成長門另外分支。
階梯是等差數列，所以只存三個數，不存每一格的值；一扇門最多 `growth.max_levels` 格。

**子彈與門**：只有成長門擋子彈。子彈的移動線段若碰到成長門的範圍，且門比路徑上的第一個敵人更早被碰到，
子彈就被門吃掉，傷害累積到 `damage`；每滿 `level_hp` 升一格，一發傷害夠多（合併的子彈）可以一次升好幾格
（到頂後不再吃子彈）。`level_hp` 隨生成時的全隊戰力變大，小隊大約一發一格。
穿透與爆炸是 P4 的兵種特性，屆時再定義它們與門的互動。

**穿門**：門排的 `z` 到達軍團前緣（`z ≥ 0`）時，選與軍團橫向範圍重疊最多的那一扇
（軍團中心落在哪扇門通常就是那扇；壓在交界時取重疊較多者），套用效果，移除整排。
若軍團在門排抵達前長得比一扇門還寬（生成時的估算只算一次倍率，但路上可能還有兩排門），
外側的門就永遠贏不了重疊比較。這時改用保底：把軍團中心在「可移動範圍」內的位置等比例對應到整條跑道，
取那個位置下的門，所以推到最左一定拿到最左那扇。一般情況不會觸發。

**軍團狀態（`SimState`）**

| 狀態 | 說明 |
| --- | --- |
| `reserve_by_type` | 每個兵種的預備隊人數（取代 P1 的單一 `reserve` 計數）。`SimWorld.reserve_count` 是總和 |
| `atk_bonus`、`spd_bonus`、`range_bonus` | 全隊加成，**加法疊加**，上限來自 `data/gates.json`（`GAME_BALANCE.md` 5.4） |
| `formation_dirty` | 人數變動（穿門、陣亡、補位）時設為 true；`SquadSim` 下一次執行時重排格位後清除 |

效果的套用集中在 `ArmyOps`（只有靜態函式）：

- `add_soldiers(type, n)`：先放上場，場上滿了進預備隊。
- `remove_soldiers(n)`：**先扣預備隊，再從隊形最後排扣場上士兵**（負面門懲罰的是總人數，不先削弱火力）。
- `multiply(m)`：每個兵種的總人數（場上加預備隊）乘以 `m`，無條件捨去，新增的人用 `add_soldiers`。
- 加成：`atk_bonus += a` 後套用上限，其餘同理。
- 陣亡補位（`CleanupSim`）：預備隊有同兵種就補同兵種，沒有就補普通步兵（`squad.unit`），
  再沒有就補預備隊裡任何一種（實作加的第三條，否則場上空了、預備隊還有人時遊戲永遠不會結束），預備隊全空才不補。
  補位是**就地替換**：新兵站在陣亡者的位置、血量補滿，同兵種時沒有人需要移動；換了兵種才標 `formation_dirty`。

武器套用加成：單發傷害 × (1 + `atk_bonus`)、冷卻 ÷ (1 + `spd_bonus`)、射程 × (1 + `range_bonus`)。
HUD 的戰力依 `GAME_BALANCE.md` 第 2 節計算，只計場上士兵。

**自動隊形（`SoldierStore` 新增 `slot_x`、`slot_z`）**

- 欄數 = `clamp(ceil(sqrt(n × formation_aspect)), 1, 最大欄數)`，最大欄數由「跑道寬 × `formation_max_width_ratio`」與間距決定；
  人數再多就增加排數。資料在 `data/battle.json` 的 `squad`。
- 重排時，士兵依 `row_priority`（`units.json`）由前到後排；同優先度依目前位置（先前後、再左右）對應到格位，
  所以補位時只有附近的人移動，不會整隊交叉換位。
- `offset_x`、`offset_z` 每步以 `formation_move_speed` 朝 `slot_x`、`slot_z` 移動，不瞬移。新加入的士兵直接出現在自己的格位
  （view 用 `SOLDIERS_ADDED` 事件畫落地效果）。
- 重排只在 `formation_dirty` 時做（需要排序，會配置暫存陣列），不在每步的熱迴圈裡。
  例外：`ArmyOps.add_soldiers` 放上場的新兵要「直接出現在格位」，所以它在加人後立刻呼叫 `Formation.relayout`
  （新兵排在同優先度舊兵之後），不等下一步。扣人、陣亡無補位只標 `formation_dirty`。
- 欄數的上限 `max_columns = floor(跑道寬 × formation_max_width_ratio ÷ 間距) + 1`（9 m、0.8、0.5 m 得 15 欄），
  `BattleDef.columns_for(n)`、`rows_for(n)` 是模擬與資料驗證共用的公式。
  跑道限制取「最外側格位加半徑」（`SimState.formation_extent`）與「士兵目前偏移加半徑」兩者較寬者：
  只看格位時，隊形縮窄瞬間外側士兵還在走回來，會被推出跑道；只看偏移時，隊形變寬會讓限制逐步收緊。
- 開局軍團走 `ArmyOps.add_soldiers`，但 `SimWorld` 建立後清掉事件，所以開局不產生 `SOLDIERS_ADDED`。
- 其他細節：`remove_soldiers` 扣預備隊時依兵種索引由小到大；`add_bonus` 的結果限制在 `[0, 上限]`
  （負值只能抵銷已有加成）；`multiply` 的乘積加 1e-6 再捨去（避免 45 × 1.4 變 62），倍率小於 1 不移除人。
  `GateEffect` 放在 `src/data/`，因為 `GatesDef` 與模擬層共用。

**彈幕合併（`ProjectileStore` 新增 `visual_count`）**

- `WeaponSim` 用一個「兵種 × 欄」的暫存表，記錄本步該格已產生的子彈索引與發數。
- 該格本步的前 `merge_threshold` 發各自產生；之後的開火併入該格本步最後一發：`damage` 相加、`visual_count` 加一。
  本步內子彈只會新增不會移除，所以索引在 `WeaponSim` 執行期間有效。
- 子彈容量滿時同樣先併入該格本步的子彈；該格本步還沒有子彈才延後開火（見 4.3）。
- 合併的子彈命中時一次造成全部傷害。總傷害守恆：`tests/sim/` 以「同一目標承受的總傷害，合併前後相同」驗證。
- 子彈命中判定同時改用敵人本步的移動線段（`prev_z` 到 `pos_z`），寬相、窄相與重新查詢都一樣，
  解決 `BACKLOG.md` 記錄的相對移動穿越問題。

**事件（新增）**：`SHOT_FIRED`（x, z, value = 1, ival = 兵種；每個開火的士兵每次齊射一個，合併與否都一樣）、`GATE_PASSED`（x, z, value = 數值, ival = 效果）、
`GATE_GREW`（x, z, value = 新數值, ival = 效果）、`SOLDIERS_ADDED`（x, z, value = 放上場的人數, ival = 兵種；全進預備隊時不產生）、
`SOLDIER_LANDED`（每個上場的新兵一筆，x, z = 它站的位置，ival = 兵種；P4-A5 起 `value` = 該士兵的 `SoldierStore.ident`）。
view 用它們做槍口閃光、穿門閃光與音效、手機震動、新兵落地效果；命中火花沿用 `ENEMY_HIT`。

**門排生成器 v1（`GateRowSim`，用 `GATE` 亂數串流）**

依 `GAME_BALANCE.md` 第 5 節。P2 還沒有關卡進度，所以預算依「第幾排」從 `base` 線性降到 `end`。每排：

1. 決定 2～3 扇門，各自抽不同的效果。已到上限的加成不再抽。
   門數不超過還能抽的效果數，也不超過軍團選得到的門數：每扇門寬「跑道寬 ÷ 門數」，
   隊形半寬達到這個寬度時最外側的門贏不了相鄰的門，所以改少一扇（隊形以「場上人數 × 一般倍率上限」估算，
   因為門排生成後約 20 秒才抵達）。只剩一扇門時不產生負面門。
2. 一扇是「最好的門」，價值落在預算 × `best_band`；其他落在預算 × `other_band`。
3. 依 `GAME_BALANCE.md` 5.1 把價值換回數值（例如人數門 `N = v × 全隊基礎 DPS ÷ 30`），依該效果的取整單位取整。
4. 有 `negative_chance` 的機率把其中一扇換成負面門，並把相鄰的門提高到預算 × `negative_neighbor`。
5. 有 `growth.chance` 的機率把其中一扇做成成長門：階梯從預算 × `start_ratio`（可為負）到預算 × `full_ratio`；
   `×2` 以上的倍率只會出現在成長門的階梯上。

Debug Menu 的「生成門排」走 `SimInput.spawn_gate_row`，讓手機驗收不必等門自然出現。

**U2 實作與上述設計的差異**（`GateStore`、`GateRowSim`、`GateSim`、成長門吃子彈）：

- 階梯的存放：D20 起改為等差數列（`base`、`step`、`levels`），不再有扁平的 `ladder` 陣列與固定長度的分段。
- 放不下的門排：生成前檢查「現有門數 + `max_gates` ≤ 容量」，否則該排留在 `pending_gate_rows`，之後每步重試；
  期間不消耗亂數。這比「依實際門數判斷」保守，但亂數抽樣數不會取決於容量。
- 穿門平手：先看誰包含軍團中心，再取 `x_min` 較小者。不用「索引較小」，因為 swap-remove 會打亂同排門的索引，x 不會。
- `state_hash()` 在所有模式都雜湊門區塊（門、階梯、排計時器、已生成排數、等待中的排數）。
- 成長門的判定：子彈的 x（中心點，不含半徑）落在 `[x_min, x_max]`，且本步線段與 `z ± depth / 2` 區間相交。
  「先碰到誰」比較兩者的進入點：門是 `min(z_子彈, 門頂)`，敵人是 `min(z_子彈, z_敵人 + 子彈半徑 + 敵人半徑)`，
  門的進入點大於或等於敵人的就是門先（平手給門）。比較在敵人重新查找之後才做。
- 成長門的限制：`RANGE` 不能是成長門（數值固定，階梯無法嚴格遞增）；負面門不長成成長門；
  有上限的加成若連兩格都放不下，該扇改成一般門（頂端壓到剩餘空間）。到頂時 `damage` 歸零。
- 格數超過 `growth.max_levels` 時（`GateValues.build_ladder`）：每格跨度為 `(頂端 − 起始) ÷ (max_levels − 1)` 向上取到取整單位，
  格數是跨度放得進去的最大整數，所以最高一格可能比算出的頂端低不到一個步長；頂端因此不會超過加成上限。
- `level_hp` 由 `GateRowSim.level_hp` 在生成時算出：`hp_per_level × max(1, ArmyOps.power ÷ reference_power)`，
  用與 HUD 相同的戰力（場上士兵含 ATK、SPD 加成）。一次 `feed` 可升多格，只推一個 `GATE_GREW`（值為升完後的值）。
- 表現層：成長門說明改為「SHOOT UP」（門上文字是 Label3D，不得用中日韓字元，CI 沒有對應字型）（不再顯示 `Lv x/y`，最多 100 格只是雜訊），進度條顯示整扇門的比例；
  `GATE_GREW` 的滴答聲每 0.07 秒最多一聲，避免連發時變成嗡嗡聲。
- 負面門的「鄰門」指同排左右相鄰的門（索引差 1），三扇門時最遠的一扇不提高。
- 人數門的 `N` 用生成當下（門在 `spawn_z`，離軍團約 40 m）的場上基礎 DPS 計算，不是穿門當下。
- `GATE_PASSED`、`GATE_GREW` 的 `x` 是門的中心。事件種類接在 `SOLDIERS_ADDED` 之後。
- `SimWorld.gate_progress` 是整扇門打滿的比例 `level ÷ (levels − 1)`（D20 前是單一階內的進度）；一般門回傳 1.0。

**U3 實作與上述設計的差異**（彈幕合併、命中判定改用敵人線段）：

- `SHOT_FIRED` 的 `value` 固定為 1，不是 `visual_count`：每個開火的士兵一個事件，view 才能為每個射手畫槍口閃光；
  合併後的密度由 `SimWorld.projectile_visual_count` 讀。多發兵種（`shots` > 1）一次齊射仍只一個事件。
- 暫存表是三個 `SimState` 陣列（戳記、發數、最後一發索引），用 `volley_epoch` 戳記判斷「本步是否已用過」，不必每步清空。
- 合併進去的射擊沿用「載體子彈」的位置：同一欄（0.5 m）內的射擊，命中判定用最後一發的 x，
  所以合併可能讓一發原本會偏出命中範圍的射擊命中（反之亦然）。總傷害守恆指「同一目標承受的總傷害」，
  前提是這些射擊本來就會命中。
- 合併的子彈一次命中，護甲（每次命中扣一次）只扣一次，所以對高護甲敵人的有效傷害略高於不合併。
- 命中判定：碰撞條件是 `e.prev_z ≤ z_from + rr` 且 `e.pos_z ≥ z_to − rr`（敵人與子彈在同一步內同時移動，
  相對距離線性變化）。「先碰到誰」用子彈碰到敵人當下的 z（`_contact_z`），z 較大的先碰到；
  靜止的敵人是 `ez + rr`，和 U2 的公式相同。成長門與敵人的比較改用這個 z（`projectile_entry`），門的進入點不變。
  寬相的下界不變，上界多加「單步最大敵人位移」`SimState.max_enemy_step = (最大敵人速度 + 捲動速度) × DT`。

### 4.10 P3：關卡、Boss、跑道物件與兵種

P3 把 P1、P2 的暫代品換成真正的關卡流程。本節是 P3 的資料結構與子系統設計；實作偏離時在本節末尾補「實作差異」。

**子系統順序（取代 4.2 的 P1、P2 表）**

| 順序 | 子系統 | P3 的職責 |
| --- | --- | --- |
| 1 | `LevelDirector`（新，取代 `SpawnerSim` 的固定節奏與 `GateRowSim` 的計時器） | 推進關卡時間；依 `levels.json` 的時間表生成波次、門排、補給箱；時間到觸發 Boss |
| 2 | `SquadSim` | 不變 |
| 3 | `EnemySim` | 不變；敵人每步位移改讀 `SimState.enemy_step`，Boss 戰停止捲動時重算 |
| 4 | `BossSim`（新） | Boss 進場、階段、預警與衝撞、衝撞命中 |
| 5 | `WeaponSim` | 多發兵種（霰彈兵）的扇形子彈；合併表的格子多一個「第幾發」維度 |
| 6 | `ProjectileSim` | 擋子彈的物件從「成長門」推廣為「吃子彈的物件」（成長門、封印門、補給箱、Boss） |
| 7 | `GateSim` | 封印門未打破時穿過不給效果；兵種門、除法門的套用 |
| 7′ | `CrateSim`（新） | 補給箱隨捲動前進、越過底線移除；打破時立刻給獎勵；短時加成倒數 |
| 8 | `CleanupSim` | 加上 Combo 計數、最高人數；Boss 血量歸零判定 `WON` |
| 8′ | `StressSim` | 不變（只在 `STRESS`） |

`SimWorld.Phase` 改為 `RUNNING`、`LOST`、`BOSS`、`WON`（數值依序 0～3，`LOST` 維持 1）。
`LOST`、`WON` 是結束狀態，之後 `step()` 不再改變任何東西。`BOSS` 期間仍可能 `LOST`。

**關卡（`data/levels.json` → `LevelDef`，`LevelDirector`）**

- `RunConfig` 加 `level_id`（字串，預設 `levels.json` 的第一關）；`SimState.level` 是對應的 `LevelDef`。`STRESS` 模式不跑 `LevelDirector`。
- 關卡進度：`SimState.level_time` 每步加 `DT`，Boss 登場後停止。`p = clamp(level_time ÷ duration, 0, 1)`。
- `expected_power(p) = start_power × (end_power ÷ start_power)^p`；`hp_scale(p) = expected_power(p) ÷ reference_power`
  （`reference_power` 是 `levels.json` 頂層欄位，90）。兩者是 `LevelDef` 的純函式。
- 時間表沒有計時器：波次、門排、補給箱各自是「第 k 個在 `first_at + k × interval` 秒生成」，`SimState` 只記已生成的個數，
  每步把到期的都生成。波次的 `interval = (duration − first_at) ÷ count`（波次鋪滿到 Boss 前），門排與補給箱的 `interval` 寫在資料裡。
- 波次：一波 `round(reference_power × ttk ÷ 敵人基礎血量)` 隻（= `expected_power(p) × ttk` 的總血量，見 `GAME_BALANCE.md` 第 6 節），
  全部進 `pending_spawns`。生成時 x = 軍團中心 ± `spread`（限制在跑道內），z = `spawn_z − U(0, arena.spawn_depth)`，
  血量 = 基礎血量 × 生成當下的 `hp_scale(p)`。延後生成的敵人在真正生成時才決定位置與血量（與 P1 的規則相同）。
  Debug 的 `spawn_enemies` 走同一條路。
- 門排：`GateRowSim.spawn_row` 不變，但預算改成 `lerp(budget.base, budget.end, p)`（`GAME_BALANCE.md` 5.2 的 `budget_curve`），
  成長門的 `level_hp` 再乘 `hp_scale(p)`。`gates.json` 的 `rows.first_delay`、`rows.interval`、`budget.rows_to_end` 移除。
- Boss：`level_time ≥ duration` 時（或 Debug 的 `skip_to_boss`）進入 `BOSS`：世界停止捲動（`SimState.scroll_speed = 0`，
  重算 `enemy_step`），清除跑道上的門排、補給箱與等待中的門排，生成 Boss。之後不再生成波次、門、補給箱。

**Boss（`data/bosses.json` → `BossDef`，`BossSim`；P3 只有簡化版 `brute`）**

Boss 只有一隻，不放進 `EnemyStore`：它的半徑遠大於一般敵人，放進欄位分桶會讓每發子彈的查詢範圍變寬（4.4）。
狀態在 `SimState`（`boss_active`、`boss_hp`、`boss_max_hp`、`boss_phase`、`boss_state`、`boss_x`、`boss_z`、上一步位置、
`boss_timer`、`boss_target_x`）。

| `boss_state` | 行為 |
| --- | --- |
| `ENTER` | 從 `spawn_z` 以 `enter_speed` 走到 `home_z`，抵達後進 `IDLE` |
| `IDLE` | 等 `cooldown` 秒後進 `TELEGRAPH` |
| `TELEGRAPH` | 記下當下的軍團中心為 `boss_target_x`（限制在跑道內）；預警 `telegraph` 秒（資料限制 ≥ 0.8），期間 Boss 橫移到目標 x |
| `CHARGE` | 以 `charge_speed` 往 +z 衝；Boss 前緣越過 `z = 0`（軍團前緣）的那一步結算命中，衝到 `charge_end_z` 後進 `RETURN` |
| `RETURN` | 以 `return_speed` 退回 `home_z`，回到 `IDLE` |

- 衝撞命中：場上 `|士兵 x − boss_target_x| ≤ strip_width ÷ 2 + 士兵半徑` 的士兵，由前排往後最多 `floor(場上人數 × hit_ratio)` 名
  血量歸零（`hit_ratio` 資料上限 0.25，`GAME_BALANCE.md` 第 7 節），由 `CleanupSim` 照常補位。無敵時不命中。
  命中只看橫向，所以在預警時間內把軍團移出預警帶就完全不受傷。
- 階段：`boss_hp ≤ boss_max_hp × phase_thresholds[k]` 時 `boss_phase` 變成 `k + 1`；每個階段有自己的 `telegraph`、`cooldown`、
  `charge_speed`、`strip_width`、`hit_ratio`。正在進行的攻擊照舊做完，下一次攻擊用新階段的數值：
  預警開始時把當下的階段記在 `boss_attack_phase`，這次的衝撞速度、預警帶寬與命中比例都讀它。
- 狂暴（Boss 戰的時限）：`boss_time` 記錄開戰秒數；超過 `enrage.after` 後，休息與預警在 `enrage.ramp` 秒內線性縮到
  `enrage.cooldown`、`enrage.telegraph`（資料限制 ≥ 0.8 秒）。數值在每次休息與預警開始時讀取，進行中的不變。
  `BossReadout.enraged` 讓 HUD 在血條名稱後標示「狂暴」。
- 血量 = `end_power × boss.ttk`（`levels.json` 的關卡欄位）。血量歸零時 `CleanupSim` 把 `phase` 設成 `WON`
  （同一步軍團也全滅時算勝利），產生 `RUN_ENDED`（x, z = Boss 位置）。
- Boss 從 `min(spawn_z, home_z − depth)` 進場；預警期間以「剩餘時間內剛好抵達」的比例橫移到 `boss_target_x`。
- Boss 是吃子彈的物件之一（見下），範圍為 `boss_x ± width ÷ 2`、`boss_z ± depth ÷ 2`。

**吃子彈的物件（`ProjectileSim`）**

P2 只有成長門擋子彈。P3 把它推廣：每步開頭收集「吃子彈的物件」清單（`SimState.eater_*` 緊湊陣列，容量
`GateStore.CAPACITY + CrateStore.CAPACITY + 1`）：每筆是種類（成長門、封印門、補給箱、Boss）、來源索引、`x_min`、`x_max`、
前緣 `z_front` 與後緣 `z_back`。判定與 P2 的成長門完全相同（子彈的 x 在範圍內、本步線段與 z 範圍相交、與敵人比較誰先碰到），
命中後依種類交給 `GateSim.feed`（成長門）、`GateSim.damage_seal`（封印門）、`CrateSim.damage`（補給箱）、`BossSim.damage`（Boss）。
非敵人目標被命中時產生 `OBJECT_HIT` 事件（x、z = 子彈位置，value = 傷害），view 用它做火花與傷害數字。

**跑道物件**

- 封印門（P3-8）：`GateStore` 加 `seal_hp`、`seal_max`（一般門為 0）。`seal_hp > 0` 的門吃子彈，歸零時產生 `SEAL_BROKEN`
  並變回一般門（不再擋子彈）。門排抵達時若選到的是未打破的封印門，不套用任何效果，產生 `GATE_SEALED_PASSED`。
  封印門只會是一般門（不會同時是成長門），效果只有人數與倍率，價值為預算 × `seal.value_ratio`（倍率可超過 `plain_max`）。
  血量 = `seal.hp_seconds × expected_power(p)`。每排門先抽成長門；沒有成長門時才以 `seal.chance` 抽封印門。
- 補給箱（P3-9）：新的 `CrateStore`（容量 8，到達容量時該箱延後到下一步，與門排相同）。欄位：`x`、`z`、`prev_z`、`hp`、`max_hp`、
  `reward`（`CrateReward.Kind`：`COUNT`、`SPD`、`ATK`）、`amount`。隨捲動前進，越過 `despawn_z` 移除。
  打破時立刻給獎勵並產生 `CRATE_BROKEN`：`COUNT` 走 `ArmyOps.add_soldiers`；`SPD`、`ATK` 是短時加成
  （`SimState.buff_spd`、`buff_atk` 與各自的剩餘秒數；再拿到同種取較大的數值並重設時間，不疊加）。
  武器與戰力把短時加成加進同類加成：`(1 + atk_bonus + buff_atk)`，不受門的加成上限限制。
  位置與獎勵用 `GATE` 亂數串流；血量 = `crate.hp_seconds × expected_power(p)`；人數獎勵的價值 = 預算 × `crate.count_ratio`。
- 除法門（P3-10）：`GateEffect.Kind.DIVIDE`。數值與人數門共用整數階梯：值 `v ≤ −1` 代表 `÷(1 − v)`（−1 是 ÷2），
  `v ≥ 0` 代表 `+v` 人，所以成長門可以從 `÷2` 被打成 `+0`、`+N`。套用 `÷d`：總人數變成 `ceil(總人數 ÷ d)`、至少 1 人，
  差額走 `ArmyOps.remove_soldiers`。除法門不參與權重抽選，只在「負面門」與「從負值起跳的人數成長門」以 `divide.chance` 取代 `−N`。
- 兵種門（P3-1）：`GateEffect.Kind.UNIT`，`GateStore` 加 `unit`（兵種索引，其他門為 −1）。可抽的兵種列在 `gates.json` 的
  `effects.unit.units`，抽到兵種門時再用 `GATE` 串流抽一個兵種。人數 `N = round(v × 場上基礎 DPS ÷ 該兵種 DPS)`，至少 1，可做成成長門。

**霰彈兵與扇形子彈（P3-1）**

- `units.json` 加 `spread_deg`（扇形總角度，單發兵種為 0）與 `label`（門上的英文兵種名，Label3D 不能用中文）。
- `ProjectileStore` 加 `drift`：子彈每往前（−z）飛 1 m 的橫向位移，`tan(角度)`。第 k 發的角度是 `−spread ÷ 2 + k × spread ÷ (shots − 1)`。
  子彈的 z 速度維持 `projectile_speed`，射程仍以 z 計算。每步命中判定用該步開始時的 x，移動後才更新 x（每步誤差 ≤ `drift × 單步距離`，
  霰彈 15° 時約 0.13 m）。
- 彈幕合併的格子改為「兵種 × 第幾發 × 欄」（第幾發上限 16，對應 `shots` 的資料上限），同一格的子彈方向相同，合併後仍保持扇形。

**P3-8～P3-10 實作與上述設計的差異**

- 封印門、除法門、補給箱的抽樣只有在機率大於 0 時才抽（`GateRowSim._roll`），所以關掉這些功能的資料不會改變原本的亂數序列。
- 封印的選擇在 `src/sim/gate_seal.gd`；門排的抽樣拆成 `_plan_row`（全部抽樣，順序固定）與 `_place_row`（放進 `GateStore`）。
- 補給箱被打破時 `hp` 設為 0，當步不移除（`ProjectileSim` 的吃子彈清單存的是索引），`CrateSim.run` 在步驟 7′ 移除。
  封印門打破後 `seal_hp` 為 0，門本身留在原地變成一般門。
- 除法套用在總人數（場上加預備隊）上，差額走 `ArmyOps.remove_soldiers`，所以先扣預備隊。

**其他狀態**

- Combo（P3-6）：`combo`、`combo_timer`、`best_combo`。每擊殺一隻敵人，`combo_timer > 0` 時 `combo + 1`，否則 `combo = 1`，
  並把計時設回 `battle.json` 的 `combo.window`；計時歸零時 `combo = 0`。只供顯示，不影響玩法。
- `peak_soldiers`：每步結束時的總人數（場上加預備隊）的最大值，結算畫面用。
- 新的唯讀介面：`SimWorld.level`（`LevelReadout`：進度、`hp_scale`、Boss 是否登場）、`SimWorld.boss`（`BossReadout`）、
  `SimWorld.crates`（`CrateReadout`），以及門的 `gate_unit`、`gate_seal_hp`、`gate_seal_max`。readout 只有 getter，陣列回傳複本，
  與 `SimWorld` 相同。
- 新事件：`OBJECT_HIT`、`SEAL_BROKEN`（x, z, value = 數值, ival = 效果）、`GATE_SEALED_PASSED`、`CRATE_BROKEN`（value = 數量, ival = 獎勵種類）、
  `BOSS_SPAWNED`、`BOSS_TELEGRAPH`（x = 目標, value = 預警秒數, ival = 階段）、`BOSS_CHARGE_HIT`（x, value = 擊倒人數）、
  `BOSS_PHASE_CHANGED`（ival = 新階段）。Combo 不另發事件，view 讀 `SimWorld.combo`。
- `SimInput` 加 Debug 指令 `skip_to_boss`。
- `state_hash()` 加入所有新狀態（關卡時間與各時間表的已生成數、Boss、補給箱、短時加成、Combo、最高人數）。

### 4.11 P3 手感重構（D23）

使用者在 P3 驗收時要求「前期精算 → 中期養門雪球 → 後期彈幕清場」的節奏。本節取代 4.9 的門排生成器 v1 與 4.10 的補給箱；
其餘（LevelDirector、Boss、吃子彈的物件、封印門、除法門、兵種門）不變。

**門生成器 v2（`GateRowSim`，資料在 `gates.json`）**

- 一排門由**排模板**產生：`templates` 是加權清單，每個模板列出 1～3 扇門，每扇門寫明效果與數值規則。
  抽模板與模板內的隨機都走 `GATE` 串流。帶加成上限的效果若已到上限，含它的模板不抽。
- 數值以**有效人數** `N = max(總人數, scale.floor)` 為基準：人數門、兵種門、除法門的「頂端」寫成 `N` 的倍數並四捨五入；
  倍率門與加成門寫絕對值。例：`{"effect": "count", "start": -1.5, "top": 2.5}` 在 20 人時是從 `−30` 打到 `+50` 的成長門；
  沒有 `top` 的是一般門。
- 成長門每格血量 `level_hp = growth.fill_seconds × 戰力 ÷ (格數 − 1)`：不論門有多少格，全軍火力打滿都約 `fill_seconds` 秒
  （戰力用不含短時加成的 `lasting_power`，最低以 `scale.floor` 名基本兵種計）。取代 D20 的「隨戰力增加 × hp_scale(p)」。
  格數上限仍是 `growth.max_levels`，數值範圍大時每格跨更多。
- 封印門：模板裡的門加 `"seal_seconds"`，血量 = 秒數 × 戰力。
- 一排的門數仍不超過軍團選得到的門數（`reachable_gates`），多出的門從模板尾端捨去。
- 價值預算（`budget.*`）、`GateValues` 的 v 換算與 `negative_chance`、`divide.chance`、`seal.chance` 移除。

**木桶排（`CrateStore` 改為木桶，資料在新的 `data/obstacles.json`）**

- `levels.json` 的 `barrel_rows` 時間表（取代 `crates`）每次放一排：`row_min`～`row_max` 個木桶平均鋪滿跑道，
  木桶之間的縫小於一名士兵，所以一排一定要打破至少一個才能無傷通過。
- 血量 = `hp_base × hp_scale(p) × U(1 − hp_spread, 1 + hp_spread)`；前期約 3～15，後期隨 `hp_scale` 到數百。
- 獎勵：每個木桶依 `reward_chance` 帶獎勵（前 `early_rows` 排必帶），種類依權重：`count`（增援 `ratio × N` 人）、`weapon`（武器升一級）、
  `spd`、`atk`（沿用 P3-9 的短時加成）。打破立刻生效（`CRATE_BROKEN`）。
  武器剩餘可升的級數扣掉場上還沒打破的武器桶後若為 0，就不再抽 `weapon`（權重視為 0），所以每個武器桶打破時都升得了級。
- **武器取得節奏（P4-A4.5，D31）**：`SimState.weapons_offered`（整局已生成的武器木桶數，含開局排）與
  `SimState.early_weapons`（其中屬於前 `early_rows` 排的數量）在生成木桶時逐槽累加，兩者都納入 `state_hash()`，
  隨 `SimState` 在新局與重開時歸零。
  - **開局上限**：前 `early_rows` 排合計已有 `early_weapon_max` 個武器木桶後，後面的槽位不再抽 `weapon`
    （權重視為 0，改抽其餘種類）。上限在同一排內逐槽生效。開局排一定帶獎勵，所以被換掉的槽位仍然有獎勵；
    資料驗證要求開局排除了 `weapon` 以外至少有一種權重大於 0 的獎勵，不會出現空獎勵。
  - **出現保底**：非開局排生成時，若 `weapons_offered == 0`、這一排抵達軍團的關卡時間
    `level_time + (−z ÷ scroll_speed)` ≤ `weapon_offer_by`（z 已含 `barrel_lead` 的修正），而且武器還升得了級，
    這一排正中央的槽位（`n / 2`，整數除法）改為武器木桶，並取消它的炸藥。保底只放一個要玩家自己打破的木桶：
    不直接升級、不移動已在場上的木桶、玩家沒打破也不補發（`weapons_offered` 已不為 0）。
    `weapon_offer_by` 為 0 時關閉。
  - **亂數**：兩條規則都不改變 `GATE` 串流的抽樣次數。被排除 `weapon` 的槽位仍抽一次獎勵；保底的槽位先照常抽完
    自己的炸藥、獎勵機率與獎勵種類，再覆寫成武器，覆寫在該槽位當下生效，所以同一排後面的槽位已把它算進場上的武器木桶。
    `SCHEDULE` 串流（排程）不受影響。
- `explosive_chance` 的木桶是炸藥桶（P3-17）：打破時以 `explosion.radius` 範圍、`explosion.damage_seconds × 戰力` 的傷害
  打附近的木桶與敵人，被炸破的炸藥桶在同一步連鎖爆炸（佇列處理，每個木桶最多爆一次）。事件 `EXPLOSION`（x, z, value = 半徑）。
- **碰撞**：未打破的木桶與士兵重疊（x 方向與 z 方向都重疊）時，該士兵血量歸零（`CleanupSim` 照常補位）。木桶不消失，
  所以一排木桶會從正面削掉撞上的那幾縱列。無敵時不扣人。
- **一個站位一次接觸只倒一人**（木桶與尖刺共用）：`SoldierStore.trap_step` 記錄站位最後一次碰到障礙物的步數。
  上一步還碰著的站位不再扣人，所以預備隊補進來的士兵站在同一個木桶或同一片尖刺上不會跟著陣亡；
  接觸中斷（障礙物通過、尖刺縮回再伸出）之後再碰到才會再倒一人。補位沿用原站位的陣列位置，所以不需另外傳遞。
- 容量 `CrateStore.CAPACITY` 由 8 提高到 32（一排最多 6 個，同時最多約 4 排在畫面上）。

**武器等級（P3-14，資料在 `battle.json` 的 `weapon_tiers`）**

- `SimState.weapon_tier`（0 起）。每級有 `damage_mult`、`rate_mult` 與 `look`（子彈外觀編號，view 用來換色與粗細）。
  套用到所有兵種：單發傷害 × `damage_mult`、冷卻 ÷ `rate_mult`，與門的加成相乘。戰力同步計入。
- `ProjectileStore` 加 `look`（發射當下的武器外觀），合併的子彈沿用載體子彈的外觀。

**密集圓陣與貼牆內縮（P3-15）**

- `Formation.relayout` 改成圓陣：在六角格（間距 `formation_spacing`）上取離中心最近的 n 個點，前緣對齊 z = 0（圓心在 z = 半徑）。
  依 `row_priority` 由前往後分配：先把 n 個格位依 z 排序，再依優先度與目前位置對應。人數變動時格位改變，士兵照舊走過去。
- 貼牆內縮：軍團中心可以移到 `半寬 − formation_extent × (1 − squeeze_ratio)`；士兵的實際 x 被限制在跑道內，
  靠牆的外圍士兵因此往內擠成一團，離開牆邊時再隨走位散開。`squeeze_ratio` 在 `battle.json` 的 `squad`。
- 門的選擇（`GateSim.pick`）改看士兵限制後的實際橫向範圍。

- 陣型形狀是資料：`squad.shape` 為 `"circle"`（正式資料）或 `"rows"`（P2 的前後排，測試資料用它來排出單一縱列等固定幾何）。
  六角格點在開局時算好一次（`Formation.hex_points`，依距離、z、x 排序）。正式資料的間距改為 0.42 m，300 人約 7.6 m 寬。

**尖刺陷阱（P3-16，`HazardStore`，資料在 `obstacles.json` 的 `spikes`）**

- `levels.json` 的 `spikes` 時間表放置尖刺：x 範圍隨機、寬 `width_min`～`width_max`、深 `depth`，隨捲動前進，越過底線移除。
- 以 `static_chance` 決定是常駐或週期伸縮（`period` 秒一循環，前 `on_fraction` 伸出，起始相位隨機）。伸出時重疊的士兵陣亡。
- 尖刺不擋子彈。事件 `SPIKE_HIT`（x, z, value = 倒下人數）。
- 門排、木桶排、尖刺都從 `spawn_z` 進場，所以資料驗證（`LevelRules`）要求任兩者的進場時間至少相隔
  `max(barrels.depth, spikes.depth) ÷ scroll_speed` 秒，否則會疊在同一個 z。

**子系統順序**：LevelDirector（多放木桶排與尖刺）→ Squad → Enemy → Boss → Weapon → Projectile → Gate → Crate（移動、碰撞、移除）
→ Hazard（移動、碰撞、移除）→ Cleanup。

### 4.12 P3 第二輪回饋：隨機遭遇排程與 Boss 戰（D24）

**遭遇排程（`EncounterSchedule`，資料在 `levels.json` 的 `encounters`）**

- 門排、木桶排、尖刺不再各自依固定間隔出現，而是開局時用 seed 產生一份排程：`SimState.schedule_time`（`PackedFloat32Array`，
  進場時間，已排序）與 `schedule_kind`（`PackedInt32Array`：`GATE`、`BARREL`、`SPIKE`），`schedule_next` 是下一筆的索引。
  `LevelDirector` 每步只把到期的項目交給 `GateRowSim`、`CrateSim`、`HazardSim`，三者的生成方式不變。
- 排程用自己的亂數串流 `SimRng.Stream.SCHEDULE`，開局一次抽完。其他系統的抽樣次數與順序不受影響；
  串流編號接在既有四個之後，既有串流的種子不變。
- 產生規則（全部是資料）：
  1. 門排數、木桶排數、尖刺數各在 `[min, max]` 內抽；第一排木桶固定在 `opening_barrel_at`（前 5 秒點破的開局）。
  2. 其餘門排與木桶排依剩餘數量加權隨機排序，同種最多連續 `max_run` 排，所以有連續兩三排門、連續兩三排木桶，也不會固定「木桶接門」。
  3. 間隔：每個間隔先抽 `gap` 範圍內的值乘上隨進度變化的 `density`（後期較密），再依前後種類加上最小間隔
     （木桶排之後至少 `barrel_gap` 秒，讓玩家有時間點破並橫移；其餘至少 `min_gap`），最後等比例縮放，讓最後一排剛好在
     `duration − 行進時間 − 最大物件深度 ÷ 捲動速度` 進場，也就是 Boss 登場前已穿過軍團。
  4. 尖刺放在 `spike_after` 秒之後、長度至少 `2 × hazard_gap` 的間隔正中央，不與門排、木桶排同時進場，前後都留橫移時間。
- 舊的固定間隔欄位（`gate_rows`、`barrel_rows`、`spikes`）保留，作為另一種排程來源（測試資料用它排出精確的時間），
  兩者擇一，由 `LevelRules` 檢查。合併成同一份排程時，同時到期的項目依「門、木桶、尖刺」的順序，與原本三個迴圈的順序相同。
- `GateStore.CAPACITY` 12 → 24：排程變密後，同時在跑道上的門排可達 6～7 排；容量不足時排程會被悄悄延後。

**Boss 戰（`bosses.json`、`levels.json` 的 `boss`）**

- 進場：`enter_speed` 提高，約 1.5～2 秒走到定位；第一次攻擊前只休息 `first_cooldown` 秒（之後照各階段的 `cooldown`）。
- 血量：`hp = end_power × clamp(ttk × (P ÷ end_power)^power_exponent, min_ttk, max_ttk)`，P 是登場時的全隊戰力。
  指數小於 1，所以戰力越高 Boss 越硬，但不是同比增加：強隊仍打得比較快，弱隊不會面對過硬的 Boss。
- 狂暴：`enrage.after` 秒後休息與預警逐步縮短，另外預警帶寬度在 `enrage.ramp` 秒內從各階段的 `strip_width` 加寬到 `enrage.strip_width`。
  加寬到整條跑道時無法閃避，小軍團不會靠一直閃避磨上好幾分鐘；勝敗定義不變（全滅才算輸）。

### 4.13 P4-A：Boss 行為（移動與攻擊兩條狀態機，D25）

P3 的 Boss 只會站在 `home_z` 往前衝撞。P4-A 把 `BossSim` 拆成三個無狀態的模組，狀態仍全部在 `SimState`：

| 模組 | 職責 |
| --- | --- |
| `BossSim` | 入口：生成、每步呼叫移動與攻擊、受傷、換階段、死亡時取消攻擊 |
| `BossMotion` | 移動狀態機：進場、逼近、橫移、停留；只在攻擊層休息（`REST`）時移動 Boss |
| `BossAttack` | 攻擊狀態機：選擇、預警、執行（衝撞或跳躍）、恢復 |
| `BossStrike` | 落地那一步的命中結算（衝撞的帶、跳躍的圓），兩種攻擊共用上限與「至少 1 人」的規則 |

**移動（`boss_move`：`ENTER`、`WALK`、`HOLD`）**

- `ENTER`：與 P3 相同，以 `enter_speed` 走到 `home_z`；到達後攻擊層開始第一次休息（`first_cooldown`）。
- `WALK`：朝一個目標點 `(boss_goal_x, boss_goal_z)` 移動。
  - z：往前以該階段的 `approach_speed`，往後以 `return_speed`。目標 z 由「與軍團前緣的距離」`boss_gap` 決定：
    `goal_z = 軍團前緣 − boss_gap − depth ÷ 2`，軍團前緣是場上存活士兵的最小 z（不大於 0）。`boss_gap` 不小於 `motion.near_gap`，
    所以移動本身永遠碰不到軍團，也沒有接觸傷害。
  - x：速度 `boss_vx` 以 `motion.strafe_accel` 加減速、最大為該階段的 `strafe_speed`，在剩餘距離內剛好停下（`v² ≤ 2ad`），不瞬移。
    目標 x 限制在 `±(半跑道 − width ÷ 2)`，身體不出跑道。
- `HOLD`：到達目標後停 `[hold_min, hold_max]` 秒，之後選下一段：x 抽一個與目前位置相距至少 `strafe_min_move` 的新位置；
  若 `boss_gap > near_gap`，`boss_gap` 再縮短 `[step_min, step_max]`（逐步逼近，不小於 `near_gap`）。
- 攻擊結束（`RECOVER` 結束）後，`boss_gap` 抽一個 `[retreat_min, retreat_max]` 的「中距離」，Boss 往後退到那裡而不是退回 `home_z`，
  再從那裡繼續逼近；所以不是固定的前進後退循環。
- 沒有 `motion` 區塊的 Boss 不橫移也不逼近，攻擊後走回 `home_z`（測試資料用它驗證攻擊本身）。

**攻擊（`boss_state`：`ENTER`、`REST`、`TELEGRAPH`、`CHARGE`、`JUMP`、`RECOVER`）**

| 狀態 | 行為 |
| --- | --- |
| `REST` | 計時 `boss_timer`（第一次 `first_cooldown`，之後 `rest_seconds`）；移動層照常運作。計時到就選攻擊並進 `TELEGRAPH` |
| `TELEGRAPH` | 預警開始時**一次鎖定**：種類 `boss_attack_kind`、階段 `boss_attack_phase`、目標 `boss_target_x`／`boss_target_z`、範圍 `boss_strip`（衝撞帶寬或跳躍半徑）、命中上限 `boss_hit_ratio`、預警長度 `boss_warn_total`。之後換階段、進狂暴都不改這些值。衝撞的預警期間 Boss 橫移到目標 x（P3 行為）；跳躍的預警期間 Boss 原地下蹲 |
| `CHARGE` | P3 行為：往 +z 衝，前緣越過軍團前緣（z = 0）的那一步結算一次，衝到 `charge_end_z` 後進 `RECOVER`。起跑線鎖在 `boss_target_z`（離軍團前緣至少 `near_gap`；沒有 `motion` 的 Boss 是 `home_z`），預警期間 Boss 一併退到起跑線：休息可能在 Boss 還沒從軍團退出時就結束（Debug 的「不移動」時一定如此），否則衝撞不會越過前緣 |
| `JUMP` | 從起跳點沿直線（地面投影）在 `jump.airtime` 秒內移到 `(boss_target_x, boss_target_z)`；`boss_jump_t` 是已飛行秒數，高度只在畫面計算。到達的那一步結算一次並進 `RECOVER` |
| `RECOVER` | 停 `recover` 秒（衝撞讀 `phases[k].recover`，跳躍讀 `jump.phases[k].recover`），之後回到 `REST`，移動層選中距離 |

- **選擇**（`BossAttack.choose`，`BOSS` 串流）：
  - 第一次攻擊的種類由 `BOSS` 串流抽。
  - 之後不連續兩次同種（只有兩種攻擊，所以是交替），前兩次一定有衝撞與跳躍。
  - 完全狂暴（`enrage_level = 1`，即 `enrage.after + enrage.ramp` 秒後）只用衝撞（全跑道寬的預警帶，P3 的終局壓力）。
    狂暴漸進期間仍交替：衝撞照 P3 漸進加寬，跳躍半徑不變、預警照衝撞的規則縮短但不小於 0.8 秒。
  - 沒有 `jump` 區塊的 Boss 只衝撞。Debug 的 `SimInput.boss_attack`（`AUTO`、`CHARGE`、`JUMP`）可強制種類，`SimInput.boss_hold` 讓移動層不動；
    兩者都經過輸入，所以不破壞確定性。強制跳躍在完全狂暴時仍跳躍。
- **跳躍落點**：預警開始時的軍團中心 `squad_x`，限制在 `±(半跑道 − width ÷ 2)`；`boss_target_z = 軍團前緣 + jump.reach`。
- **跳躍結算**：場上與落點距離 `≤ radius + 士兵半徑` 的士兵，由近到遠（同距離依索引）最多 `floor(場上人數 × hit_ratio)` 名，
  但圈內有人時至少 1 名（與衝撞相同的終局保護）。圈外的士兵不受影響。只在落地那一步判定一次。
- **受擊**：Boss 在任何狀態都可被命中，命中範圍是 `boss_x`、`boss_z`（跳躍時是地面投影）加上寬深，沒有無敵時間。
- **死亡**：`BossSim.damage` 把血量打到 0 的那一步，若有預警或執行中的攻擊，狀態改回 `REST` 並送出 `BOSS_ATTACK_CANCELLED`；
  `CleanupSim` 照舊判 `WON`。因為 Boss 在 `ProjectileSim` 之前執行，死亡那一步之後不會再結算任何攻擊。

**新增狀態（`SimState`，全部納入 `state_hash()`）**：`boss_move`、`boss_move_timer`、`boss_goal_x`、`boss_goal_z`、`boss_gap`、`boss_vx`、
`boss_attack_kind`（也是下一次選擇時的「上一次」）、`boss_target_z`、`boss_hit_ratio`、`boss_warn_total`、`boss_from_x`、`boss_from_z`、`boss_jump_t`、
`boss_debug_attack`、`boss_debug_hold`。`SimRng.Stream.BOSS` 的狀態也納入。

**新事件**：`BOSS_JUMP_TELEGRAPH`（x, z = 落點；value = 預警秒數；ival = 階段）、`BOSS_JUMP_LANDED`（x, z = 落點；value = 倒下人數；ival = 階段）、
`BOSS_ATTACK_CANCELLED`（x, z = Boss 位置）。衝撞沿用 `BOSS_TELEGRAPH`、`BOSS_CHARGE_HIT`。

**`BossReadout` 新增**：`attack_kind`、`attacking`、`move_state`、`target_z`、`jump_radius`、`attack_hit_ratio`、`telegraph_total`、
`jump_progress`（0～1）、`recover_left`、`vx`、`gap`（攻擊之間與軍團前緣的距離）。

**資料（`bosses.json`，`BossDef`）**：`phases[k].recover`（衝撞後的恢復秒數）、`motion`（`near_gap`、`step_min`／`step_max`、
`retreat_min`／`retreat_max`、`strafe_min_move`、`strafe_accel`、`hold_min`／`hold_max`、`phases[k]` 的 `approach_speed`、`strafe_speed`）、
`jump`（`reach`、`phases[k]` 的 `telegraph`、`radius`、`hit_ratio`、`airtime`、`recover`）。`motion`、`jump` 可省略；
`LevelRules` 檢查兩者的 `phases` 數量等於 Boss 的階段數、各範圍的最小值不大於最大值、`near_gap ≤ retreat_min`。

### 4.14 P4-A1.5：成長門的耐久、收益與倍率門上限（D26）

P3 的成長門有三個問題（`GAME_BALANCE.md` 14）：耐久鎖在「生成那一刻的玩家火力 × 4 秒」，門抵達前火力已翻 2～5 倍，所以太容易填滿；
最高值是 `n_eff` 的 1.2～2.4 倍，與同排的安全門無關（實測中位 4.8 倍）；倍率門乘上沒有上限的預備隊，後期不斷複利。

**耐久（B1）**：`GateRowSim.level_hp` 不再讀玩家火力。

- 完整耐久 = `預期火力(抵達時間) × 射擊窗口 × growth.hit_rate × growth.fill_share × growth.durability_scale`，每級 = 完整耐久 ÷ (級數 − 1)。
- 預期火力：`levels.json` 每關的 `growth_power`，`[秒, 火力]` 的點，點之間以對數線性內插，超出兩端取端點。推導見 `GAME_BALANCE.md` 14。
  不用 `LevelDef.expected_power`：那條曲線是敵人血量用的，後期比實際火力低一個數量級。
  P4-A4.5（D31）只改資料：5／10／15／20 秒四個點降為 269／739／1512／5400，0 秒與 25 秒以後不變；程式與公式沒有改，
  耐久仍依門的預計通過時間查這條曲線，不看玩家即時火力（`GAME_BALANCE.md` 18.3）。
- 抵達時間 = 生成時的 `level_time` + 從生成線走到軍團前緣的時間（`−spawn_z ÷ scroll_speed`）。
- 射擊窗口 = `min(基本兵射程, −spawn_z) ÷ scroll_speed`；不含玩家的射程加成。
- 玩家火力高於曲線就填得較快，火力成長仍有價值；低於曲線的軍團靠 B2 的負數上限仍有機會轉正。

**起始值與最高收益（B2）**：成長人數門（`COUNT`）與成長除法門（`DIVIDE`）改用風險模板。

- 模板的成長門寫 `risk`（`low`、`normal`、`high`）而不是 `top`；`growth.risks` 給每種風險的最高倍率 `top`（1.8／2.0／2.5）與轉正點 `positive_at`。
- 可比較的安全收益 B（生成時計算並存進 `GateStore.compare_gain`，之後不變）：
  | 同排的安全門 | B |
  | --- | --- |
  | 人數門（未封印） | 它的人數 |
  | 倍率門 | `ArmyOps.multiply_gain(生成時總兵力, 倍率)` |
  | 兵種門 | 人數 × 該兵種的 `power_cost`（基本兵等值） |
  | 有多扇時 | 取最大的一扇 |
  | 封印人數門 | 計入 B（成長門必須能超過同排拿得到的獎勵），但不計入 `compare_gain`：封印打破前它不給任何東西，所以不顯示金色比較 |
  | 加成門、沒有安全門（單門、雙成長門、負數門） | 無法比較：`compare_gain` 記為 NAN，B 改用 `round(growth.reference_safe × n_eff)` |
- 最高值 = `round(risk.top × B)`；起始值 = `−round(最高值 × p ÷ (1 − p))`，p 是 `positive_at`；
  負數不超過 `max(1, floor(growth.max_loss × 生成時的實際總兵力))`（不用 `n_eff` 的下限）；單門的起始值不低於 0。
- 除法門的起始仍是 ÷2（它的損失本來就隨兵力縮放），只有最高值改依 B。
- 成長倍率門（×1.0 → 頂端）沒有負值，保留模板的 `top`；它的人數收益受 B3 上限。
- 加成門與兵種門不是成長門，不受影響。

**倍率門上限（B3）**：`ArmyOps.multiply_gain(total, m) = floor(min(total, SoldierStore.CAPACITY) × (m − 1))`（m ≤ 1 時為 0）。
`ArmyOps.multiply` 把這個人數依各兵種（場上加預備隊）的比例分配：先取整數部分，剩下的依小數部分由大到小補，同分依兵種編號，
總數剛好等於 `multiply_gain`。場上上限只讀 `SoldierStore.CAPACITY`。除法門與負向效果不變。`GateValues.min_multiply` 改成「`multiply_gain` 至少 1」。

**介面（B4）**：`SimWorld` 新增唯讀陣列 `gate_gain`（現在通過會得到的人數，加成門為 NAN）、`gate_max_gain`（頂端的人數收益）、
`gate_compare_gain`（同排可比較的安全收益，NAN 表示不可比較）。`GateSlot` 只讀這些值：主數字、`MAX +N`、進度條、
金色外框；成長門原本的金色外框改成中性色。金色外框原本是「目前人數收益 > `compare_gain`」，P4-A4 起改為即時比較（4.17，D30）；
`compare_gain` 只保留生成用途（風險門頂端與起始的基準）。

**Bot**：`BotLane.reachable_value` 不再用公式反推耐久，改用看得到的東西：這扇門的進度條在最近 0.5 秒的填充速度；還沒被射擊時，
用 bot 自己在先前的門上觀察到的平均填充速度（初始 0.3／秒）。

### 4.15 P4-A2：Boss 追擊、地面重拳、閃避回饋與狂暴（D27）

P4-A 的兩條狀態機不變，新增三個無狀態模組；狀態仍全部在 `SimState`：

| 模組 | 職責 |
| --- | --- |
| `BossChoice` | 選下一次攻擊：候選、排除上一種、依階段權重從 `BOSS` 串流抽、退回衝撞 |
| `BossSmash` | 重拳：能否出招的幾何條件、預警時鎖定矩形、矩形中心 |
| `BossDodge` | 預警時鎖定「站著不動」的預估損失；落地時判定完美閃避／成功迴避並送出 `BOSS_DODGED` |
| `BossStrike`（改） | `land()` 是唯一的結算；`targets()`（帶、圓、矩形）與 `cap()` 也給 `BossDodge` 用，預估與實際損失同一套規則 |

**追擊（`motion.track`，可省略）**：有 `track` 時每段移動的目標 x 是 `squad_x + boss_track_off`（每段從 `[-offset, offset]` 抽一次），
限制在身體不出跑道的範圍。走動（`WALK`）中每 `retarget_min` 秒最多換一次目標，而且只有軍團偏離目前目標超過 `deadband` 才換：
小幅晃動不會讓 Boss 抖動，真的移開時 Boss 跟上（加減速沿用 P4-A，換方向時先減速，不瞬移）。停留（`HOLD`）時不換目標。
橫移速度上限是各階段的 `strafe_speed`（≤ 3.4 m/s），低於軍團可移動的速度，所以玩家甩得掉。沒有 `track` 時沿用 P4-A 的隨機位置。

**攻擊後**：衝撞與跳躍後 Boss 壓在軍團上，退到 `[retreat_min, retreat_max]`；重拳後 Boss 本來就在軍團前方，原地停留
`[hold_min, hold_max]` 秒（`boss_gap` 不變），不後退。

**攻擊種類**：`BossAttack.Kind` = `CHARGE`、`JUMP`、`SMASH`；`Force` 加 `SMASH`（Debug「只重拳」）。

**選擇（`BossChoice.choose`，休息時間到時呼叫）**：

1. Debug 指定：只衝撞、只跳躍照舊；只重拳在條件不成立時回傳 `WAIT`，Boss 繼續休息並照常移動，直到條件成立（「攻擊之間不移動」時永遠不成立）。
2. 完全狂暴（`enrage_level = 1`）：只用全跑道衝撞（D25）。
3. 候選：衝撞（永遠可出）、跳躍（有 `jump` 時）、重拳（有 `smash` 且 `BossSmash.possible`）；權重為該階段的 `choice[k]`（無 `choice` 時都是 1）。
4. 排除上一次的種類（一般階段不連續兩次同種）。剩一種時直接採用，不抽亂數；剩兩種以上時用 `BOSS` 串流抽一個 `[0, 總權重)` 的數；
   沒有候選（不會發生，保險）時退回衝撞。`boss_smash_ready` 記下這次選招時重拳是否符合條件（統計用）。

不固定出招順序，不靠無敵或鎖血保證出招，也不為了重拳移動 Boss。

**重拳（`BossSmash`）**：

- 條件 `possible`：Boss 前緣到軍團前緣的距離 `gap = 軍團前緣 − (boss_z + depth ÷ 2)` 在 `[0, smash.max_gap]` 之內
  （負值表示 Boss 還壓在軍團上，例如衝撞後正在退出），而且以目前位置鎖定的矩形內至少有 1 名存活士兵。
- 預警開始時鎖定：中心 `boss_target_x = clamp(boss_x, ±(半跑道 − 寬 ÷ 2))`（整個矩形在跑道內，貼牆時另一側永遠留有閃避空間）、
  近緣 `boss_target_z = boss_z + depth ÷ 2`（Boss 前緣）、寬 `boss_strip`、深度 `smash.phases[k].depth`（讀鎖定的 `boss_attack_phase`）、
  上限 `boss_hit_ratio`、預警長度（與跳躍相同的狂暴縮短規則，不低於 `enrage.telegraph`）。預警期間 Boss 不移動，矩形不跟隨玩家。
- 預警結束那一步結算一次（`TELEGRAPH` → 結算 → `RECOVER`，沒有新狀態）：`|x − 中心| ≤ 寬 ÷ 2 + 半徑` 且 `近緣 − 半徑 ≤ z ≤ 遠緣 + 半徑`
  的存活士兵，由前排往後最多 `max(1, floor(場上人數 × hit_ratio))` 名。送出 `BOSS_SMASH_LANDED`。
- Boss 死亡時與其他攻擊一樣由 `BossAttack.cancel` 取消，不結算、不判定閃避。一次只有一個攻擊，所以預警不會重疊。

**閃避回饋（`BossDodge`）**：

- 預警開始時：`boss_expected_loss = min(targets().size(), cap())`（以當下的士兵位置）、`boss_warn_squad_x`、
  `boss_dodgeable`（衝撞帶寬 ≥ 跑道寬時為 false，即完全狂暴的全跑道衝撞）。
- 落地時（`BossStrike.land` 之後）判定，只有以下都成立才送出 `BOSS_DODGED`（ival = `PERFECT` 或 `PARTIAL`，value = 預估損失）：
  不是 Debug 無敵、`boss_dodgeable`、預估損失 > 0、軍團在預警後移動了至少 `dodge.min_move`（玩家沒動時，隊形自然變化不算閃避）。
  實際 0 人為完美閃避；實際 ≤ 預估 × `dodge.partial_share` 為部分閃避（`PARTIAL`；P4-A5 前畫面文字是「成功迴避！」）。取消的攻擊不會落地，所以不判定。每次攻擊最多一次。
- 預估值的限制：預估在預警開始時用當時的場上人數與站位鎖定。P4-A5 起 Boss 戰的補兵是延遲進場，預警期間場上人數可能增加，
  `BossStrike.cap` 跟著變大，所以實際損失偶爾會比預估多幾人（量測 996 次攻擊中 5 次，多 4～7 人）。這只影響提示的判定，不影響傷亡；公式不改。
- 呈現（`BossNotices`）：`PERFECT` 顯示「完美閃避！」，`PARTIAL` 顯示黃色的「部分閃避」，都不含人數（實際損失由 `BossFeedback` 的「-N」顯示一次）；
  沒有 `BOSS_DODGED` 就不顯示任何閃避文字。收到下一次攻擊的預警事件（三種 `*_TELEGRAPH`）時立刻收起閃避文字，避免被看成新攻擊的結果。
- 只是回饋：模擬不讀回它，也沒有任何獎勵。

**生命值階段與時間壓力**：

- `phase_thresholds` 改為 `[0.5, 0.25]`，三個階段；各階段陣列（`phases`、`motion.phases`、`jump.phases`、`smash.phases`、`choice`）都要三筆（`LevelRules` 檢查）。
- `BossSim.damage` 一次跨過多個門檻時只送一個 `BOSS_PHASE_CHANGED`（ival = 最後到達的階段），畫面只顯示最高階段的提示與一次停頓。
- 時間壓力沿用 `enrage`（`after` 20、`ramp` 6）。`BossSim` 在開始（`enrage_level > 0`）與完全狂暴（`= 1`）各送一次 `BOSS_ENRAGED`
  （ival = `BossSim.Alert.PRESSURE`／`FULL`），`boss_alerts` 記住已送出的位元。預警開始時鎖定的內容不因換階段或狂暴改變（P4-A 規則，重拳同樣適用）。

**Debug（經 `SimInput`，不破壞確定性）**：`boss_phase_to`（把血量經一般的 `damage` 路徑降到該階段的門檻）、`boss_time_to`（把 Boss 戰時鐘往後撥，不倒退），
都只作用一步。Debug Menu：「只重拳」、「→ 激怒」「→ 狂暴」、「→ 時間壓力」「→ 極限狂暴」。

**新增狀態（全部納入 `state_hash()`）**：`boss_track_off`、`boss_retarget`、`boss_expected_loss`、`boss_dodgeable`、`boss_warn_squad_x`、`boss_smash_ready`、`boss_alerts`。

**新事件**：`BOSS_SMASH_TELEGRAPH`（x = 矩形中心，z = 近緣；value = 預警秒數；ival = 階段）、`BOSS_SMASH_LANDED`（同位置；value = 倒下人數）、
`BOSS_DODGED`（x = squad_x；value = 預估損失；ival = `BossDodge.Result`）、`BOSS_ENRAGED`（ival = `BossSim.Alert`）。
`SOLDIER_KILLED` 的 value 原本沒有使用，改為「預備隊原地補上時新士兵的 `SoldierStore.ident`，否則 0」，供畫面讓補上的士兵從小、暗恢復；只有呈現層讀它。`SoldierStore.ident` 是每名進場士兵（含原地補上的）的編號，跟著 swap-remove 移動，`SimWorld.soldier_ident` 唯讀公開；不能用索引，因為同一次清理或之後的移除會把士兵換到別的索引（PR #7 審查）。它不影響任何玩法，所以不納入 `state_hash()`。

**`BossReadout` 新增**：`smash_width`、`smash_depth`、`expected_loss`、`dodgeable`、`smash_ready`、`fully_enraged`、`enrage_after`、`enrage_full_at`。
`target_z` 在重拳時是矩形近緣。

**資料（`bosses.json`）**：`motion.track`（`offset`、`deadband`、`retarget_min`）、`smash`（`max_gap`、`phases[k]` 的 `telegraph`、`width`、`depth`、`hit_ratio`、`recover`）、
`choice[k]`（`charge`、`jump`、`smash` 權重；衝撞權重必須 > 0）、`dodge`（`min_move`、`partial_share`），都可省略。

### 4.16 P4-A3：Boss 戰士兵瞄準（D28）

只在 Boss 可被命中時（`BossSim.is_target`）啟用；一般跑道、普通敵人、木桶、各種門的射擊與判定不變。

**規則（`BossAim`，無狀態）**：

- `limit(s)`：本步的上限 `tan(max_deg)`。`max_deg` 是 `boss_debug_aim`（Debug，≥ 0 時）或 `battle.json` 的 `boss_aim.max_deg`；
  Boss 不可命中時為 0（直射）。
- `drift(x, z, boss_x, boss_z, limit)`：士兵在開火瞬間朝 Boss 的地面投影位置（`boss_x`、`boss_z`，Boss 跳在空中時也用這個）轉向，
  `clamp((boss_x − x) ÷ (z − boss_z), ±limit)`。Boss 中心在士兵前方不到 `MIN_AHEAD`（0.05 m，結構性常數）時，也就是正側方、後方
  或與士兵重疊，回傳 0：維持原本方向，不會向後射擊，也不會在接近零距離時除以極小的數。
- 子彈只在發射瞬間決定方向，之後沿用既有的 `drift` 直線飛行：不追蹤、不預判、不移動軍團、不抽任何亂數。
- 霰彈：`turn(aim, pellet)` 把扇形的角度加上瞄準角（`atan` 相加，總角度限制在 ±`MAX_TOTAL_DEG` 80°），扇形 30° 不變、以瞄準方向為中心。
- 射程仍是 z 方向的距離（`travel_left`），斜射的實際飛行距離略長（20° 約 +6%、30° 約 +15%），第一版保留。

**不新增持久狀態**：瞄準方向由位置直接計算，不存進 `SimState`；呈現層用同一個 `BossAim.drift` 算士兵身體的朝向。
唯一新增的持久狀態是 Debug 的 `boss_debug_aim`（每步由 `SimInput.boss_aim_deg` 複製，-1 為資料值），納入 `state_hash()`。

**彈幕合併（4.9）**：合併格是（半邊、兵種、彈丸、欄），分格方式由「本步是否在瞄準」決定（`WeaponSim.Key`），不看單發的 aim 是否為 0：

| Key | 何時 | 欄 | 半邊 |
| --- | --- | --- | --- |
| `SHOOTER` | 本步沒有瞄準（`BossAim.limit` = 0，包含一般跑道） | 士兵所在的欄（與 P4-A3 以前相同） | 0 |
| `BOSS_LINE` | 瞄準中，Boss 在士兵前方（`z − boss_z > MIN_AHEAD`） | 該彈丸以自己的 drift 到達 Boss 線（`boss_z`）時的欄：`column_of(x + drift × (z − boss_z))`；aim 剛好為 0 時也一樣 | 0 |
| `AWAY` | 瞄準中，Boss 在士兵正側方或身後（直射、飛離 Boss） | 士兵所在的欄 | 1 |

只有到達 Boss 時落在同一欄的子彈才合併；飛離 Boss 的子彈在另一半，永遠不會與飛向 Boss 的子彈共用；總傷害守恆。
容量不足時的檢查（`_volley_fits`）用同一套格子。合併表（`volley_*`）因此是 2 × 兵種 × `MAX_SHOTS` × 欄。
PR #8 審查的兩次修正：第一版霰彈所有彈丸共用扇形中心的欄；第二版用「aim 是否為 0」選分格，使中心線上的霰彈兵與飛離 Boss 的士兵仍會錯誤合併
（`test_boss_aim.gd` 以「合併與不合併時 Boss 受到的傷害相同」驗證）。

**命中判定（4.4、4.10）**：對 Boss 的斜射子彈（`drift ≠ 0`）改用整段移動線段（`pos_z` → `projectile_to_z`，x 隨 drift 變化）與 Boss 矩形的相交：
`_slanted_entry` 解出線段在矩形內的 z 範圍，取最大的 z 為進入點。原本用步驟開始時的 x，會在 Boss 邊緣產生「斜穿」（開頭在矩形外、
步驟中間才進入，晚一步才命中）與「誤中」（開頭在寬度內但線段已經離開）。直射子彈、霰彈打門與木桶、所有子彈打敵人的判定不變，
所以 Boss 登場前的模擬逐步相同。新增 ProjectileSim 暫存 `projectile_eater_entry`（每發子彈碰到吃子彈物件的 z），
`_eater_first` 與 `_feed` 都用它；直射時它等於原本的 `minf(z, front)`。Boss 的 `OBJECT_HIT` 位置是線段進入矩形的那一點。

**事件**：`SHOT_FIRED` 的 value 從固定的 1 改為該次齊射的瞄準 drift（直射 0），供槍口火光轉向。

**資料（`battle.json` 的 `boss_aim`，必填）**：`max_deg`（0～45）、`boss_hp_mult`（Boss 血量倍率，0.5～3；`BossSim.spawn` 在
`level.boss_hp()` 之後乘上）。

**呈現（第 6 節）**：

- `SoldierMesh`：原本的方塊士兵加一支短槍管（單一 mesh，明暗存在 UV.x，`unit_flash.gdshader` 的 `vertex_shade`）。
- `SquadAim`：士兵身體的朝向。用 `BossAim.drift`，但瞄準的是平滑跟隨 Boss 的點（`FOLLOW` 10/s），開始與結束以 `BLEND` 5/s 漸變；
  `BattleView.bind()` 時重置。純呈現，不影響模擬。
- `EntityRenderer.drifts`：繪製前設定，依 drift 繞垂直軸旋轉實例（士兵、子彈），寬與長不變；沒有 drift 時與原本相同。
- 槍口火光在槍管前端、依 `SHOT_FIRED` 的 drift 旋轉（`PopPool.spawn` 的 drift 參數）。
- `SimWorld` 新增唯讀 `projectile_drift`、`boss_aim_limit`、`boss_aim_data_deg`。

**Debug**：Debug Menu「Boss 瞄準角度」：正式、關閉 0°、15°、20°、30°，經 `SimInput.boss_aim_deg`，重開一局仍保留；只改角度，不改 Boss 血量倍率。

### 4.17 P4-A4：人數門收益上限與即時金色外框（D29、D30）

**有效人數**：`GateRowSim.effective_head_count` = `clamp(總兵力, scale.floor, scale.cap)`，`gates.json` 的 `scale.cap` 為 70（v0.1.5）。
只有門排生成與木桶人數獎勵讀它（`GAME_BALANCE.md` 17.1）。

**即時金色外框（D30，取代 4.14 B4 的生成時比較）**：

- `GateGold.beats_safe(s)`（`src/sim/gate_gold.gd`，純函式，不改狀態）：每扇成長門「現在的可比較收益」嚴格大於同排「現在最佳的可比較安全門收益」時為 1。
  沒有可比較安全門（單門、旁邊只有加成門、負數門、封印門）時為 0。相同不亮。
- 兩邊都用 `GateRowSim.comparable_gain(s, kind, unit, value, total)`，也就是生成時 `row_safe_gain` 用的同一個函式：
  人數門是固定人數（`ArmyOps.soldier_gain`）、倍率門是 `ArmyOps.multiply_gain(目前總兵力, 倍率)`（場上 ≤ 300 計）、
  兵種門是人數 × `power_cost`（基本兵等值）、加成門為 NAN。數值先經 `GateSim.applied_value`，與門上顯示的數字相同。
- 安全門 = 同一排（`GateStore.row`）、不是成長門、`seal_max = 0`（曾經封印的門即使已打破也不計，維持原本的排除規則）、收益 > 0。
- 總兵力（場上＋預備隊）每一步重讀，所以軍團增加或減少後重新比較；`MAX +N` 只表示打滿後的收益，不參與判斷。
- `SimWorld.gate_beats_safe`（`PackedByteArray`，長度 `gate_count`）供 `GateView` 讀取；view 不自己計算門的收益。
- 不改生成、`compare_gain`、成長門最高值、耐久、獎勵與亂數順序；bot 不讀金色外框，所以模擬結果逐步相同（`GAME_BALANCE.md` 17）。

**Debug**：`SimWorld.lasting_power`（`ArmyOps.lasting_power`，不含木桶短時加成）供 bot 統計記錄 Boss 登場時的持久火力；
`GrowthStats` 對每扇成長門記錄兩種規則的金框幀數與通過前一步的狀態（`gold_frames`、`gold_live`、`gold_spawn`）。

### 4.18 P4-A5：Boss 戰延遲補兵與一次緊急增援（D32；完全狂暴後停止正常補兵，D33）

Boss 戰（`boss_active`）以前的陣亡補位完全不變（4.9：就地替換）。Boss 戰中改為下列規則，數值在 `battle.json` 的 `boss_refill`
（`wait` 秒、`rate` 人／秒、`rescue_max` 人），由 `BattleDef` 讀成 `boss_refill_wait`、`boss_refill_rate`、`boss_rescue_max`。

**新狀態（`SimState`，全部納入 `StateHasher`；每局一個新的 `SimState`，所以重新開始、回主選單、新開一局都從初值開始）**：

| 欄位 | 內容 |
| --- | --- |
| `boss_refill_wait` | 還要等幾步才開始補兵（整數步數；`wait` 秒換成 `roundi(wait ÷ DT)` 步） |
| `boss_refill_credit` | 補兵累積量（人），每步加 `rate × DT`，滿 1 補 1 人 |
| `boss_rescue_used` | 本場緊急增援是否已使用 |
| `boss_rescue_size` | 緊急增援實際投入的人數（未使用時為 0） |
| `front_wiped` | 這一局是因為「場上歸零、緊急增援已用盡、預備隊仍有人」而戰敗 |
| `boss_refill_stopped` | D33：本場 Boss 戰的正常補兵已停止（緊急增援不受影響）；一旦為 true，本場不再恢復 |
| `boss_attack_full` | D33：進行中的攻擊是否為「完全狂暴時預警、寬度不小於跑道的衝撞」。和攻擊的其他屬性一樣在預警開始時鎖定（`BossAttack._warn`），Boss 登場時清為 false |

**`CleanupSim` 在 Boss 戰的順序**（`src/sim/boss_refill.gd` 的 `BossRefill`，只有靜態函式）：

1. 移除血量歸零的敵人。
2. 移除血量歸零的士兵：Boss 戰中不就地補位，只移除並標 `formation_dirty`，計算本步傷亡數。`SOLDIER_KILLED` 的 `value` 為 0。
3. 更新最高人數；Boss 血量歸零則判 `WON` 並結束（Boss 與軍團同一步倒下仍判勝，也不觸發增援）。
4. `BossRefill.run(s, 本步傷亡數)`：
   - 本步有傷亡：`boss_refill_wait` 設為等待步數，`boss_refill_credit` 清為 0（`boss_refill_stopped` 時不設等待）。
   - 場上人數為 0：
     - 預備隊為 0：不處理，交給第 5 步原有的判負。
     - 緊急增援已使用（或 `rescue_max` 為 0）：`front_wiped = true`，回傳「戰敗」。
     - 否則緊急增援：從預備隊取 `min(rescue_max, 預備隊)` 人（兵種規則同下），以 `ArmyOps.add_soldiers` 上場；
       `boss_rescue_used = true`、記下 `boss_rescue_size`、重新等待、清除累積量，發出 `BOSS_RESCUE(value = 人數)`。本步不再正常補兵。
   - 場上有人且本步沒有傷亡，而且 `boss_refill_stopped` 為 false：正常補兵。等待步數大於 0 就減 1；否則若場上已滿（300）或預備隊為 0，累積量清為 0；
     否則累積量加 `rate × DT`，每滿 1 就從預備隊取 1 人上場，直到場上滿或預備隊空（此時把剩餘累積量清為 0）。
5. 第 4 步回傳戰敗，或場上與預備隊都為 0：判 `LOST`。

**完全狂暴後停止正常補兵（D33）**：衝撞結算的那一步（步驟 4 的 `BossAttack._charge`，在 `BossStrike.land` 之後）呼叫
`BossRefill.on_charge_landed(s, 擊倒人數)`。條件是「擊倒人數大於 0」且 `boss_attack_full` 為 true（預警時已完全狂暴，而且預警的寬度不小於跑道寬度）；成立時
`boss_refill_stopped = true`，並把 `boss_refill_wait` 與 `boss_refill_credit` 清為 0。預備隊人數不變。

- 判定用的是預警時鎖定的 `boss_attack_full`，不是結算當下的時間或階段：預警在完全狂暴之前開始、結算時已進入完全狂暴的衝撞不算；
  Boss 血量低於 25%（狂暴階段）或時間狂暴還在累積（第 20～26 秒）都不會觸發。
- 擊倒人數為 0 不觸發：沒打到人、Debug 無敵（`BossStrike.land` 回傳 0）。被取消的攻擊不會結算，所以也不觸發。跳躍與重拳不觸發。
- 停止後的緊急增援照舊：場上歸零且預備隊有人時投入 `min(rescue_max, 預備隊)`，只有一次；增援不會讓正常補兵恢復，也不再開始等待。
  再次歸零判負、Boss 同步死亡判勝的順序不變。
- 這條規則取代了原本靠步數差維持的行為（完全狂暴的衝撞間隔 117～119 步短於補第一人所需的 124 步），並消除 Boss 血量高於 50% 時
  間隔 125～127 步造成的「打掉 1 人、補進 1 人」僵持（`GAME_BALANCE.md` 19.10）。
- 重置：每局一個新的 `SimState`；`ArmyOps.debug_set`（Debug 軍團指令）把 `boss_refill_stopped` 清回 false，之後下一次命中的完全狂暴衝撞會再停止。

- 兵種：延遲補兵與緊急增援不知道是補誰的位置，所以用 `ArmyOps.take_refill(s, squad_unit)`：先取基本兵，沒有再取預備隊裡任何一種。
  每補一人都從 `reserve_by_type` 扣一人，總兵力（場上＋預備隊）不因補兵改變；預備隊為 0 時不會生成士兵。
- 傷亡的定義是「本步有士兵被移除」，所以成功閃避或零傷亡的攻擊不重置等待。等待期間、場上滿、預備隊空都不累積額度。
- Boss 的攻擊在步驟 4（`BossSim`）一次結算，增援在同一步的 `CleanupSim` 才上場，所以同一次攻擊不會傷到增援的士兵；
  增援不給無敵時間、不改 Boss 的狀態、冷卻與目標。
- 時間點：傷亡發生在第 N 步，第 N+1 步起倒數；`wait = 2`、`rate = 15` 時，第 N+120 步倒數歸零，第 N+124 步補進第一人，之後每 4 步一人。
- 事件：`BOSS_RESCUE`（x = `squad_x`，`value` = 投入人數）。增援與補兵上場的士兵照常有 `SOLDIERS_ADDED`、`SOLDIER_LANDED`。
- `BossReadout` 新增唯讀：`refill_wait_left`（秒）、`refilling`、`refill_rate`、`rescue_used`、`rescue_size`、`rescue_max`、`front_wiped`、`refill_stopped`（D33；為 true 時 `refilling` 一律是 false）。
  HUD 與戰敗畫面只讀這些與事件，不修改模擬狀態。
- 呈現：`BattleHud` 在 Boss 戰時顯示補兵狀態與緊急增援兩行（`reserve_text`、`rescue_text` 是純函式；`refill_stopped` 時第一行是
  「正常補兵已停止」，不再顯示等待倒數、補兵速度或「預備隊待命」）；`BossNotices` 收到 `BOSS_RESCUE`
  顯示「緊急增援！ +N」；`BossFeedback` 收到 `BOSS_RESCUE` 送出 `Haptics.RESCUE`（遵循震動設定），並用 `SOLDIER_LANDED` 的 `value`
  （識別碼）追蹤 Boss 戰中新到的士兵，讓它們從小長大（取代 v0.1.6 依就地補位的追蹤）；`ResultPanel` 依 `front_wiped` 顯示戰敗原因。
- 量測：`src/debug/bot/threat_stats.gd`（`ThreatStats`）只讀 readout 與事件，替無頭試玩記錄 Boss 戰的場上最低人數、首次歸零、
  增援時間與人數、再次歸零、低兵力秒數與 `front_wiped`（`tools/playtest.sh --raw` 的 `t_*` 欄位）。

**Debug**：`SimInput.army_field`、`army_reserve`（預設 −1，不作用）：該步把軍團設成指定的場上與預備隊人數（基本兵，`ArmyOps.debug_set`，
由 `LevelDirector.run` 處理；同時把補兵等待、累積量、緊急增援與「正常補兵已停止」清回初值，一場 Boss 戰可以連續測幾種情境），供 Debug Menu 的 Boss 戰測試情境使用。正常遊玩不會送出這兩個值，所以不影響亂數、確定性與 release 行為。

### 4.19 規劃中：固定關卡（P4-C，D36～D43）

還沒有實作。資料格式、木桶角色、勝利判定順序、容量檢查與回放規格在 [`CAMPAIGN_SPEC.md`](CAMPAIGN_SPEC.md)；
P4-C1 開工時，先把實際的資料結構寫進本節，再寫程式。不可改變的前提：隨機模式的每一步與狀態雜湊都不變（`tests/debug/test_random_mode_golden.gd`）。

## 5. 資料層

- 所有數值在 `data/*.json`。啟動時由 `DataRegistry` 一次載入，解析成具型別的定義物件
  （`UnitDef`、`EnemyDef`、`GateDef`、`BossDef`、`LevelDef`、`TechDef`）。
- **在邊界驗證，內部信任。** 解析時對照 `data/schema/` 檢查必要欄位、型別、數值範圍、
  跨檔引用（例如關卡引用的敵人 id 必須存在）。任何錯誤都在啟動時以明確訊息失敗，
  不在戰鬥中才出現。
- 字串 id 只在載入時使用，載入後轉成整數索引，熱迴圈不比對字串。
- `tools/validate_data.sh` 無頭執行同一套驗證，納入 CI。

P1 的實作：

| 資料檔 | 結構定義 | 載入後 |
| --- | --- | --- |
| `data/units.json` | `data/schema/units.schema.json` | `Array[UnitDef]`，索引即 `type_id` |
| `data/enemies.json` | `data/schema/enemies.schema.json` | `Array[EnemyDef]` |
| `data/battle.json` | `data/schema/battle.schema.json` | `BattleDef`：跑道（`arena`）、開局軍團（`squad`）、彈幕合併門檻（`volley`，P2）、壓力情境（`stress`）、Combo 時限（`combo`，P3） |
| `data/gates.json`（P2） | `data/schema/gates.schema.json` | `GatesDef`：每排門數、價值預算、成長門、各效果的取整單位與加成上限 |
| `data/levels.json`（P3） | `data/schema/levels.schema.json` | `Array[LevelDef]`：關卡長度、戰力曲線、波次、門排與補給箱的時間表、Boss |
| `data/bosses.json`（P3） | `data/schema/bosses.schema.json` | `Array[BossDef]`：Boss 尺寸、移動速度、各階段的預警與衝撞數值 |

`battle.json` 在 P3 移除 `spawner`（由 `levels.json` 的波次取代），加入 `arena.spawn_depth`、`stress.enemy`、`combo.window`。
關卡與 Boss 的跨檔規則（id 唯一、引用存在、最後一排門與最後一個補給箱都在 Boss 前抵達、一波大小不落在四捨五入的邊界、Boss 的階段數 = 門檻數 + 1 且門檻遞減）在 `src/data/level_rules.gd`。

- 結構定義是本專案自訂的小型格式（不是完整的 JSON Schema），由 `src/data/schema_validator.gd` 解讀：
  `object`（列出全部欄位，缺欄位或多出未知欄位都是錯誤；欄位定義加 `"optional": true` 的可以省略，P3 起）、`array`（`min_items`、`max_items`、`items`）、
  `number`／`int`（`min`、`max`）、`string`、`id`（小寫英數與底線）、`bool`。
- 結構檢查之後，`DataRegistry` 再檢查 id 不重複、跨檔引用存在（例如 `squad.unit` 必須是 `units.json` 的 id），
  以及跨欄位的條件（例如整排方陣不得比跑道寬、`arena.despawn_z` 必須在最深一排士兵之後）。
- 錯誤訊息格式：`<檔名>: <欄位路徑>: <問題>`，一次列出全部錯誤。
- 數值上限若對應到模擬層的容量（例如開局人數 ≤ 300），寫在結構定義裡，因為 `src/data/` 不得引用 `sim/`。

## 6. 呈現層

- `BattleView` 持有 `SimWorld` 的參考，內含各 renderer。
- 士兵由 `ArmyView` 繪製（6.1）；敵人與子彈各由一個 `EntityRenderer`（一個 `MultiMeshInstance3D`）繪製，
  每幀把對應的 sim 陣列寫入 instance transform。命中閃白、顏色等用 per-instance custom data 加 shader 完成。
- 動畫：不為每個單位建立節點或 `Skeleton3D`。士兵的骨架動畫預先烘焙成骨骼矩陣貼圖，由頂點 shader 播放（6.1，P4-A6.1）。
  敵人仍是方塊。只有 Boss 使用一般的場景節點與動畫。
- 特效、傷害數字、音效播放器全部使用物件池，戰鬥中不 `instantiate`、不 `queue_free`。
- 渲染器：`gl_compatibility`（OpenGL ES 3），理由見 `DECISIONS.md`。

P1 的實作：

| 元件 | 檔案 | 說明 |
| --- | --- | --- |
| 組裝與步進 | `src/app/battle_app.gd`、`scenes/battle.tscn` | 載入資料、建立 `SimWorld`、固定步長驅動（4.1）、把 Debug 指令放進 `SimInput`、失敗與重來、切換壓力情境 |
| 繪製 | `src/view/battle_view.gd`、`src/view/entity_renderer.gd` | 每類實體一個 `MultiMeshInstance3D`，每幀把位置在上一步與本步之間插值，直接寫進 instance buffer（12 個 transform 值加 4 個 custom data） |
| 閃白 | `assets/shaders/unit_flash.gdshader` | `INSTANCE_CUSTOM.r` 為 1 時畫成白色；view 依 `enemy_last_hit_step` 在命中後 0.05 秒內寫 1 |
| 擊殺粒子 | `src/view/vfx/kill_particles.gd` | 24 個 `CPUParticles3D` 的物件池，輪流使用；每幀最多 8 次爆散 |
| 音效 | `src/view/audio/sfx_bank.gd`、`sfx_player.gd` | 佔位音效在啟動時用程式合成；播放器是物件池。槍聲最多每 0.07 秒一聲；同一幀的擊殺合併成一聲，音高隨數量上升 |
| HUD 與面板 | `src/ui/hud/`、`src/ui/result/`（P1 為 `fail_panel.gd`，P3 改為 `result_panel.gd`） | 人數與擊殺、壓力測試按鈕、效能面板（`PerfMonitor` 計時與 60 秒量測）、結算畫面 |
| Debug Menu | `src/debug/debug_menu.gd` | 只在 debug 建置；三指點擊（桌面 F3）開關。P4-A 加「Boss：自動／只衝撞／只跳躍」與「Boss 攻擊之間不移動」，經 `SimInput.boss_attack`、`boss_hold` 傳入；P4-A2 加「只重拳」、「→ 激怒／狂暴」、「→ 時間壓力／極限狂暴」（`boss_phase_to`、`boss_time_to`） |

P2 新增的呈現元件（只讀 `SimWorld` 的唯讀屬性與事件，不改模擬狀態）：

| 元件 | 檔案 | 說明 |
| --- | --- | --- |
| 門 | `src/view/gates/gate_view.gd`、`gate_slot.gd`、`gate_text.gd`、`assets/shaders/gate_panel.gdshader` | 固定 12 個 `GateSlot` 節點（`GateStore.CAPACITY`），每幀依 `gate_*` 唯讀屬性定位，z 在 `prev_z`、`z` 之間插值。一扇門是一個半透明 quad：shader 畫邊框與成長門的進度條，兩個 `Label3D` 顯示數值（`+12`、`−8`、`×1.5`、`+20%`）與說明（`ATK`、成長門的 `SHOOT UP`）。藍色為有利、紅色為代價（只有負的人數門）；成長門有金色粗框與進度條。文字與顏色只在內容改變時更新。`GATE_GREW` 讓該門彈跳一下（縮放與提亮） |
| 短效特效 | `src/view/vfx/pop_pool.gd`、`battle_vfx.gd` | `PopPool` 是一個 `MultiMeshInstance3D`，用環狀池放槍口閃光、命中火花、門碎片、新兵光柱與落地光環，池滿時蓋掉最舊的；每個特效自己位移、縮放、淡出。槍口閃光每幀最多 48 個、命中火花每幀最多 12 次命中，300 人齊射不會塞滿池。`GATE_PASSED` 時門已不在世界裡，所以 `GateView.remember()` 在每幀事件處理完後記下當時各門的左右邊界，碎片依此鋪滿門寬 |
| 全隊閃光 | `src/view/battle_view.gd`、`assets/shaders/unit_flash.gdshader` | `GATE_PASSED` 後 0.22 秒內，士兵的 custom data `r` 由 1 線性降到 0；shader 的 `flash_color` 在有利門為白、代價門為紅 |
| 加重子彈 | `src/view/entity_renderer.gd` | `projectile_visual_count` 大於 1 的子彈依 `sqrt(count)` 變粗、變長（上限 3 倍） |
| 音效與震動 | `src/view/audio/`、`src/view/haptics.gd` | 穿門音（有利：上行三音；代價：低沉下行；倍率門升調）、成長刻度聲、新兵落地聲，皆由程式合成。`Haptics` 是唯一呼叫 `Input.vibrate_handheld` 的地方（有利 28 ms、代價 45 ms、倍率 90 ms 且全強度）；需要 `VIBRATE` 權限（D18），設定開關在 P3-5 |
| 相機 | `src/view/battle_camera.gd` | 隊形很深時（300 人約 22 排、深 10.5 m）沿視線方向平滑後拉，剛好讓最後一排與最寬處留在畫面內（最後一排不低於畫面高度 90%，最寬處不超過半寬 92%）。沿視線後拉不改變俯角，且能看到更遠的敵人與門。小隊伍不後拉，原本的取景不變 |
| 數字格式 | `src/ui/text_format.gd` | HUD 與門標示共用：最多一位小數、`−` 用減號字元 |

P3 新增的呈現元件（同樣只讀唯讀屬性與事件；所有節點在 `_ready` 建立，戰鬥中不新增、不釋放）：

| 元件 | 檔案 | 說明 |
| --- | --- | --- |
| Boss | `src/view/boss/boss_view.gd` | 只有一隻，所以是一個本體 `MeshInstance3D`、一個英文名稱 `Label3D`、一條地面預警帶，顯示或隱藏。本體在 `prev_x/z` 與 `x/z` 之間插值。預警帶只在 `BossSim.State.TELEGRAPH` 顯示，寬 `strip_width`、置中於 `target_x`，從 Boss 前緣延伸到軍團後方（z = 12），剩餘預警時間越少閃得越快越亮。`OBJECT_HIT` 落在 Boss 範圍內時閃白 0.05 秒 |
| 補給箱 | `src/view/crates/crate_view.gd`、`crate_slot.gd` | 固定 8 個 `CrateSlot`（`CrateStore.CAPACITY`）：方塊、血條（兩個方塊，血量比例改變時才更新）、獎勵文字（`+5`、`SPD +50%`、`ATK +50%`，英文與符號）。z 插值 |
| 封印門 | `src/view/gates/gate_slot.gd`、`gate_text.gd` | `gate_seal_hp > 0` 時門是深色鋼板，shader 的進度條改顯示封印剩餘血量（橘色），說明加 `BREAK`，數值變暗但仍顯示。`seal_hp` 歸零後外觀回到一般門 |
| 傷害數字 | `src/view/vfx/damage_numbers.gd` | 固定 24 個 `Label3D`（只有數字）。`ENEMY_HIT`、`OBJECT_HIT` 先在每幀依 1.5 × 3 m 的格子加總（每次命中 O(1)），每格再併入 0.3 秒內、位置相近的數字，否則取空的標籤；每幀最多新增 6 個，其餘丟棄，每個標籤每幀最多改一次文字。高於近期一般數值 3 倍的為金色放大。可由設定關閉 |
| 新事件的回饋 | `src/view/battle_view.gd`、`vfx/battle_vfx.gd`、`audio/`、`haptics.gd`、`battle_camera.gd` | 封印打破：鋼色碎片與音效；未打破就穿過：灰色碎屑與悶響，全隊不閃光；補給箱打破：獎勵顏色爆開；預警：警報音；衝撞命中：重音效、畫面震動、較重的震動；Boss 階段轉換：0.1 秒停頓、閃白、大震動；勝利：大爆炸與音效。新音效每種 0.1 秒內只播一次 |
| 停頓（hitstop） | `src/view/battle_view.gd`、`src/app/battle_app.gd` | `BOSS_PHASE_CHANGED` 後 0.1 秒內 `BattleView.in_hitstop()` 為真，`BattleApp` 這段時間不累積模擬時間。模擬的步數與輸入序列不變，所以不影響確定性 |
| Boss 的姿勢與地面標記（P4-A） | `src/view/boss/boss_pose.gd`、`boss_marks.gd` | `BossPose.of(readout)` 只由 readout 算出抬升、壓扁與傾斜（踏步、橫移傾斜、衝撞下壓前傾、跳躍下蹲、拋物線高度 4.5 m、恢復下沉），`BossView` 套在 `rig` 節點上。`BossMarks` 畫陰影（隨高度縮小變淡）與跳躍的圓形預警（半透明圓、亮邊、隨預警填滿的內圈；邊框與淡紅色另以 `no_depth_test` 疊在士兵之上，大型軍團站滿圓時仍看得到），只在跳躍的預警與飛行期間顯示；長條預警只在衝撞的預警期間顯示。預警的材質 `render_priority` 高於子彈。落地：`BattleVfx.shockwave` 地面環與塵土、鏡頭震動 0.55、依設定震動 |
| Boss 戰回饋（P4-A2） | `src/view/boss/boss_feedback.gd`、`smash_mark.gd`、`src/ui/hud/boss_notices.gd` | `BossFeedback`：Boss 事件的特效、音效、震動（從 `BattleView` 移出）；落地時倒下的士兵在原地噴出少量往後飛的碎片（每幀上限 40）、受擊區域浮出實際損失「-32」、預備隊抵達時有一道從軍團後方的短光痕（每幀上限 24）；倒地與補上的士兵從 v0.1.8 起由 `ArmyView` 顯示（6.1）。不整隊閃白。換階段的停頓 2 秒內最多一次。`SmashMark`：重拳的橘紅矩形（位置、大小直接讀鎖定值）、亮邊、隨預警填滿的內區，邊與淡色另以 `no_depth_test` 疊在士兵之上。`BossView` 依生命值階段與時間壓力把本體轉為暗紅、胸口核心發光脈動；子彈命中的閃白只混 30%（換階段的大閃光仍是全白），否則持續受擊時本體一直是白色，看不出狂暴顏色。`BossNotices`：「激怒！」「狂暴！」「極限狂暴！」每局各一次、「完美閃避！」「成功迴避！」、「緊急增援！ +N」（P4-A5；P4-A2 的「預備 -N」由 HUD 的補兵狀態行取代，因為延遲補兵下它會整場跳動），在畫面上方三分之一，不擋預警與軍團 |
| HUD | `src/ui/hud/battle_hud.gd`、`boss_bar.gd` | 頂端關卡進度條（`level.progress`）；Boss 戰時換成 Boss 血條（中文名稱、`phase_thresholds` 刻度）；補給箱短時加成（`射速 +50% 4s`）；`combo ≥ 2` 時顯示 `Combo N`。壓力情境不顯示兩種條 |
| 結算畫面 | `src/ui/result/result_panel.gd` | 勝利與全軍覆沒共用：擊殺、最高人數、最高 Combo、時間、seed（`TEST_PLAN.md` 第 7 節用它重現），「重新開始」（新 seed、同一關）與「主選單」 |
| 主選單與設定 | `src/ui/menu/main_menu.gd`、`src/ui/settings/settings_panel.gd`、`src/meta/game_settings.gd` | 選單：開始、設定、左下角版本號。設定：靈敏度（0.5～2 倍）、音量、震動、傷害數字。`GameSettings` 是 `RefCounted`，只在記憶體（P6 的 `SaveStore` 才存檔），變更時發出 `changed` |

P3 手感重構（D23）新增的呈現元件（只讀唯讀屬性與事件；節點都在 `_ready` 建立，戰鬥中不新增、不釋放）：

| 元件 | 檔案 | 說明 |
| --- | --- | --- |
| 子彈外觀 | `src/view/entity_renderer.gd`、`assets/shaders/unit_flash.gdshader` | 子彈 renderer 依 `projectile_look` 把顏色寫進 custom data 的 `gba`，並依外觀乘上粗細與長度：0 小橘彈、1 較亮較長的橘黃彈、2 青色光條、3 又長又寬的藍色光束（大量重疊成光束瀑布）。仍是一個 MultiMesh；shader 的 `custom_tint` 開啟時以 custom data 為顏色，士兵與敵人不受影響 |
| 木桶 | `src/view/crates/crate_view.gd`、`crate_slot.gd` | 固定 32 個 `CrateSlot`（`CrateStore.CAPACITY`）：暖棕色桶身寬度 = `2 × half_width − 0.08`（相鄰木桶留細縫）、兩道鐵箍、血條。炸藥桶是紅色桶身、黃色危險箍、微發光。有獎勵的顯示獎勵（`+12`、`GUN UP`、`SPD +50%`），一般木桶顯示剩餘血量（無條件進位），只在數字改變時改字 |
| 尖刺陷阱 | `src/view/hazards/hazard_view.gd`、`hazard_slot.gd`、`assets/shaders/spike.gdshader` | 固定 8 個 `HazardSlot`（`HazardStore.CAPACITY`）：深色金屬底板（`x_min..x_max` × `depth`）加一個 MultiMesh 的尖刺床（間距 0.3 m，最多 32 × 4 根），排列只在寬度改變時重算。`active` 時尖刺立起、紅色尖端發光、底板偏紅；收起時只把尖刺節點的 y 縮成 12% |
| 爆炸 | `src/view/vfx/battle_vfx.gd`、`src/view/audio/` | `EXPLOSION`：火球、擴散到 `value`（爆炸半徑）的衝擊波光圈、四散的燃燒碎片，每幀最多 3 次；爆炸聲、輕微鏡頭震動（0.4）、短震動 |
| 尖刺命中 | 同上 | `SPIKE_HIT`：紅色噴濺與小光圈（每幀最多 4 處）、金屬音效 |
| 金色光圈 | `src/view/vfx/battle_vfx.gd`、`src/view/battle_view.gd` | `GATE_PASSED` 帶來增益（`BattleView.is_gain`：倍率大於 1、其他大於 0）時，在軍團中心放金色擴散光圈（獨立物件池），音效沿用有利門音；`is_big_gain`（倍率門，或至少讓人數翻倍、或達 20 人的人數門）再加一圈大光圈與金色光柱。成長門跨過 0 的同一幀就由紅轉藍（`GateSlot` 比較正負號，不等其他變化） |
| 相機（v0.1.7 以前；v0.1.8 起見 6.1，這個構圖是最後的備援） | `src/view/battle_camera.gd` | 俯角 32 度。靜止位置依螢幕長寬比由 `rest_for()` 計算：軍團前緣在畫面高度 81%、該排畫面半寬 5.8 m（小隊伍貼牆不觸發後拉）。大陣型照舊沿視線後拉，最後一排下限 93%。地面與跑道加長到 200 m |

**App 與場景流程（P3）**

```
scenes/main.tscn（MainApp，run/main_scene）
├─ MainMenu ──「開始」──> MainApp.start_battle()：instantiate scenes/battle.tscn，
│                          把 MainApp 的 GameSettings 交給 BattleApp.settings 後 add_child
├─ SettingsPanel ←「設定」：直接改 GameSettings
└─ Battle（BattleApp）── ResultPanel「主選單」──> BattleApp.menu_requested
                                                   ──> MainApp.back_to_menu()：queue_free 戰鬥場景
```

- `scenes/battle.tscn` 仍可單獨執行（測試直接 instantiate 它）：此時用預設設定，結算畫面沒有「主選單」按鈕。
- 設定由 `BattleApp._apply_settings()` 套用，連到 `GameSettings.changed`，戰鬥中變更也立即生效：
  靈敏度乘上相機換算的拖曳比例（`BattleView.drag_scale()`），音量設 `Master` bus（0 時靜音），
  震動設 `Haptics.enabled`，傷害數字呼叫 `BattleView.set_damage_numbers()`。
- Boss 戰（`Phase.BOSS`）與 `RUNNING` 一樣在兩步之間插值；`LOST`、`WON` 不再步進，畫面停在最後一步並顯示結算畫面。

### 6.1 P4-A6.1：R5 士兵與軍團顯示（D35）

```
SimWorld（唯讀屬性、事件）
   │  BattleView.render(alpha, events)
   ▼
ArmyView ── take(events)：射擊位置、Boss 攻擊落點、緊急增援
   │
   ├─ ArmyMapper.update()          誰代表誰、站哪裡、誰倒下
   │    ArmyRoster   以 soldier_ident 逐幀比對，找出離開與加入的真人
   │    ArmyFigures  畫面士兵（穩定 id、兵種、所站的格位）
   │    ArmyLinks    真人 → 代表（同兵種、最多 3 人、就近）
   │    ArmyBodies   倒地與退場的人；ArmyBlow 決定被重擊者飛到哪裡
   │    ArmyFrame    走位與本幀要畫的陣列
   ├─ SquadAim                     Boss 戰的朝向
   ├─ SoldierRenderer              一個 MultiMesh、一次 draw call
   ├─ SoldierShadows               腳底陰影，一次 draw call
   └─ GunLine ──> EntityRenderer（子彈從前排槍口線出現）
```

全部只讀 `SimWorld`。為此 `SimWorld` 多一個唯讀屬性 `soldier_type`；沒有新的模擬狀態、事件或亂數，雜湊與基準不變。

**資產。** `assets/infantry/r5/`：`models/soldier_<standard|lite>.res`（`SoldierModel`：網格、動畫表、槍口位置）、
`animations/…_bones.res`（骨骼矩陣貼圖，一列一格，30 FPS）、`textures/`（Base Color、Normal、AO／Roughness／Metallic）、`shaders/`。
由 `tools/art/bake_soldiers.sh` 從已驗收的來源 `prototypes/infantry/r5/models/` 產生（來源本身由 `tools/art/r5/game/build_game.py` 重建）。
`test_soldier_assets.gd` 比對來源雜湊並重烘 Lite，兩邊不一致就失敗；同一支測試確認遊戲載入的資源與 `src/` 都不引用 `prototypes/`。

**人數與站位（`ArmyGrid`、`ArmyRules`）。** 場上 n ≤ 30 全畫；以上畫 `round(30 + (n − 30) × 4／9)`，300 人畫 150。
畫面士兵站在與模擬相同的六角圓陣格點上，間距 `0.42 × sqrt(n ÷ 顯示人數) × 倍率`，倍率 30 人以內 1.10、到 100 人線性回到 1.00。
格點依離中心遠近編號，所以小軍團永遠是大軍團的前段：增員從外緣長出，減員由鄰近的人一格一格遞補，其他人不動。

**兵種。** `ArmyRules.apportion()` 用最大餘數法分配，場上有的兵種至少一個；小數相差 0.15 以內視為平手，保留目前的分配。
`bands()` 把格點由前往後分給各兵種（順序同 `row_priority`，霰彈兵在前），遞補與配對都只在同兵種內進行。
新的兵種模型完成前，霰彈兵用同一個模型把藍色布料換成綠色（shader 的 `coat_color`）。

**連結。** 真人屬於格位，不屬於站在上面的人。每幀輪流檢查約六分之一的真人：離開自己代表的範圍就換到較近的代表，或與那裡的人互換。
12 人以上同時失去代表時（過門、重擊）整軍重新分配一次。連結只決定誰倒下、誰顯示受擊。

**傷亡。** 每次變動先單獨結算損失：顯示人數減少幾人，就有幾個代表倒下（同兵種，優先選失去真人的代表；Boss 攻擊時優先選離落點最近的）；
顯示人數不變時，代表播放局部受擊。Boss 戰以前的原地補兵按比例顯示倒下與替補。Boss 攻擊的倒地者飛到 Boss 兩側的空地，其餘人停 0.4 秒再收攏。
緊急增援從後方 3.5 m 跑進場。

**動作。** 六種狀態：Idle、Run、Shoot（`AIM`＋`AIM_KICK`）、RunShoot（`RUN_AIM`＋`RUN_AIM_KICK`）是全軍共用的循環，切換時 0.14 秒淡接；
後座是每個士兵自己的混合值，所以射擊不會重置腳步。Hit、Defeat 是每個士兵各自的一次性動畫，Hit 不影響腿。相位與步速由 id 決定，不用亂數。
`ArmyView` 的時鐘是模擬時間（`step_index + alpha`）：停頓、暫停、變速時動畫一起停或變速，恢復時從同一格繼續。

**射擊。** 每個 `SHOT_FIRED` 由同兵種、最近的代表播放後座與槍口火焰，同一幀多次只播一次。模擬的子彈從真人腳邊出發；
`GunLine` 沿最前面的槍口逐欄拉一條線，線後的子彈不畫，過線後在 0.4 m 內出現、1.5 m 內由最近的槍口併回真實彈道、5 m 內降到飛行高度。
偏移最多 0.35 m，超過就不移。命中、傷害與合併都沒有改。

**相機（`CameraFraming`、`CameraPolicy`、`BattleCamera`）。** 每個螢幕只選一次構圖，依序嘗試：
C4 38° → 同構圖 32° → 32° 再沿視線後拉（只有需要的人數才拉）→ 原本的相機，取第一個在 1～300 人全部符合限制的：
門排至少 25 m 前可讀、比原相機最多少 0.3 秒、原相機本來就不到 25 m 時不得更差；Boss 頭部不比原相機多被 HUD 遮住（站立時含鏡頭震動，以及從原位起跳的最高點）；
預警範圍（含跳躍圈後緣）入鏡；貼牆軍團與最後一排不被切掉。輸入是 viewport、安全區與 `BattleHud.covered_height()`，
只在這些改變時重選。人數只影響距離，平滑移動；俯角不變。震動時，會把軍團或車道推出畫面的部分被擋下。
各螢幕的選擇用 `src/debug/camera_report_cli.gd` 列表。普通敵人的可見距離不是選擇條件，由 `tests/view/test_enemy_visibility.gd` 保證比原相機最多少 0.3 秒。

**畫質（`GameSettings.quality`）。** 高畫質：Standard 模型、MSAA 2×（預設）；效能模式：Lite 模型、MSAA 關。只由玩家在設定頁切換。
與其他設定一樣目前只存在記憶體（P6 才有存檔）。

## 7. 永久成長與存檔

- `Progression`：金幣、科技等級、已解鎖兵種、各關最佳紀錄、設定。
- `SaveStore`：存成 `user://save.json`。
  - 含 `save_version` 欄位。讀檔時依版本逐級遷移，每個遷移函式有測試。
  - 寫入流程：寫到暫存檔 → 成功後改名覆蓋 → 保留上一份為 `save.bak`。寫到一半被殺掉也不會壞檔。
  - 讀檔失敗時改讀備份；兩者皆失敗時以新存檔開始，並把壞檔另存留查，不靜默覆蓋。
- 存檔時機：結算完成、科技樹變更、設定變更、App 進入背景。

## 8. 輸入

`view/input_adapter.gd` 把觸控拖曳（相對位移）、滑鼠、鍵盤統一轉成每步的 `SimInput`。
bot 與重播也產生同樣的 `SimInput`，所以模擬不知道也不在乎輸入來源。

## 9. 效能預算

目標裝置的規格在 P1 手機實測後填入 `TEST_PLAN.md`。以下是設計預算，不是實測結果：

| 項目 | 預算 |
| --- | --- |
| 幀時間（60 FPS） | 16.6 ms |
| 模擬一步，壓力情境（300 士兵／500 敵人／1000 投射物） | ≤ 4 ms（目標手機） |
| Draw call | ≤ 150 |
| 戰鬥中的每幀記憶體配置 | 趨近於零 |

**P1 實測（`TEST_PLAN.md` 5.3）：** release 建置在手機上模擬每步中位數 4.55 ms、P95 5.89 ms，
超出上表的 4 ms；但畫面平均與最低都是 120 FPS，遠高於 `DECISIONS.md` D16 的標準（平均 60、最低 50）。
原因是模擬固定 60 Hz，120 Hz 螢幕每幀平均只跑 0.5 步：每幀約 2.3 ms 模擬加 0.7 ms 繪製，
最差的一幀（跑滿一步）約 6.6 ms，仍低於 120 Hz 每幀的 8.3 ms。
因此**驗收以 D16 的 FPS 為準**，4 ms 只當成追蹤餘裕的參考值，P1 不採取下面的降級手段。
之後每個階段都在手機上重跑壓力測試；最低 FPS 接近 50 時，再依下段順序處理。

**P1 就要做壓力測試**，不留到最後。如果 GDScript 的模擬層在目標手機上達不到預算，
依序採取：降低模擬頻率到 30 Hz 並插值 → 提高彈幕合併程度 → 把熱迴圈改寫成 GDExtension。
越早知道，改動成本越低。

## 10. 建置與 CI

- `.godot-version` 是 Godot 版本的唯一來源。
- `ci.yml`（每次 push 與 PR，也可手動觸發）：格式與 lint → 分層檢查 → 資料驗證 → 單元測試 → 確定性測試。
- `build-android.yml`（push 到 `main`、手動觸發）：匯出 arm64 的 debug 與 release 兩個 APK，
  分別上傳為 `…-debug`、`…-release` 兩個 artifact。release 用來量測效能（`DECISIONS.md` D16）。
- **簽章金鑰固定**：debug keystore 以 base64 存在 GitHub Secrets。
  每次建置使用同一把金鑰，手機才能直接覆蓋安裝而不必先解除安裝（解除安裝會清掉存檔）。
- 雲端開發環境：`tools/install_godot.sh` 依 `.godot-version` 從 GitHub Releases 下載無頭版 Godot，
  讓 Claude 的雲端工作階段也能執行測試。
- Android 匯出不使用 Gradle（見 `DECISIONS.md` D13）。Godot 4.8 仍要求 Android SDK 內有
  `build-tools/36.1.0`、`platforms/android-36`、`cmdline-tools/latest`、`platform-tools`，
  版本寫在 `tools/lib/common.sh`。CI 用 `sdkmanager` 安裝；無法連到 `dl.google.com` 的環境，
  `tools/export_android.sh` 改用系統的 `apksigner` 與 `adb`（見該腳本開頭說明）。
- 匯出後 `tools/export_android.sh` 會讀 APK 的 manifest，套件名稱不符或要求 `VIBRATE` 以外的權限即失敗（D18）。

## P2.5 固定路線與救援桶

> **未實作。** P2.5 的主體已併入 P3：救援桶是 4.11 節的木桶排（帶增援的木桶），排程沿用 `LevelDirector` 的時間表，
> 沒有路線游標與物件 ID。固定路線資料已提前到 P4-C1（D42），以 [`CAMPAIGN_SPEC.md`](CAMPAIGN_SPEC.md) 為準；本節只保留為歷史參考。

- 由 app 建立短關設定。資料層解析路線長度、速度、初始人數、物件 ID、縱向距離、橫向位置、尺寸、耐久、獎勵或損失。驗證唯一 ID、合法範圍、兵種引用及同時在場容量。開場可見物件直接預置。
- 模擬層以固定步推進距離，按距離及穩定 ID 排程。短關替代 P2 的定時生怪與隨機門排來源，重用既有生成與結算函式。保留舊場景測試入口。P3 LevelDirector 接手同一份資料。
- 在 SimState 保存路線游標與物件陣列。ProjectileSim 沿本步飛行線段比較桶、敵人及可攔截門的最近交點，等距採固定順序並測試。普通彈只消耗一次。耐久首次歸零即標記失效，透過 ArmyOps.add_soldiers 入隊，後續彈略過失效桶。越過前緣未破即移除。無桶時維持 P2 規則。
- 同步驟先處理命中，再結算越線與地刺，清理後判定全滅優先於到達終點。將新增的可變玩法狀態納入 StateHasher，重開清空事件與游標。
- SimEventBuffer 通知破裂及增援。view 批次繪製，重用數字與特效，限制同時播放數量。即使視覺事件被捨棄，模擬獎勵也必須完整。
