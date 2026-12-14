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
- 依賴方向：下層不得以 `res://src/<上層>/` 路徑或上層的 `class_name` 引用上層
  （`sim/` 不得引用 `app/ ui/ view/ meta/ debug/`；`src/data/` 不得引用任何其他層；
  `meta/` 不得引用 `app/ ui/ view/ debug/`；`view/`、`ui/` 不得引用 `app/`）。
- 「`view/`、`ui/` 不得修改 sim 狀態」無法用字串掃描判斷，改由 P1 的 `SimWorld` 只對外提供唯讀存取來保證。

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
│   ├── view/                   battle_view.gd、*_renderer.gd、vfx/、audio/
│   ├── ui/                     menu/、hud/、result/、settings/
│   ├── meta/                   progression.gd、save_store.gd
│   └── debug/                  debug_menu.gd、bot/
├── scenes/                     .tscn（只放組裝，邏輯在 src/）
├── assets/                     models/、textures/、audio/、shaders/
├── tests/
│   ├── sim/                    模擬層單元測試
│   ├── data/                   資料驗證測試
│   ├── meta/                   存檔與成長測試
│   └── golden/                 確定性測試的基準雜湊
├── tools/                      check.sh、test.sh、playtest.sh、bench.sh…
├── addons/gut/                 測試框架（vendored，版本固定）
└── .github/workflows/          ci.yml、build-android.yml
```

與原始企劃的差異：不再有 `scenes/soldiers/`、`scenes/enemies/` 這類「每種實體一個場景」的目錄，
因為實體不是節點。

## 4. 模擬層

### 4.1 進入點

```gdscript
class_name SimWorld
extends RefCounted

func _init(config: RunConfig, registry: DataRegistry) -> void
func step(input: SimInput) -> void      # 前進一個固定時間步
func state_hash() -> int                # 確定性測試用
var events: SimEventBuffer              # 本步產生的事件，view 讀完後清空
var phase: Phase                        # RUNNING / BOSS / WON / LOST
```

- `RunConfig`：關卡 id、seed、模式、永久成長帶來的開局加成。由 `meta/` 產生，建立後不可變。
- `SimInput`：本步的軍團目標橫向位移（一個 float）。這是玩家對模擬的**唯一**輸入。
- 時間步固定為 1/60 秒，由 `_physics_process` 驅動。view 在 `_process` 中以插值繪製。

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

### 4.4 命中判定

不使用 Godot 物理引擎。跑道是窄長形，所以用一維欄位分桶：

- 把跑道寬度切成固定數量的欄（例如 18 欄，每欄 0.5 公尺）。
- 每步重建「每欄的敵人索引清單」。
- 投射物只檢查自己所在欄與相鄰欄的敵人，以 z 軸距離與半徑判定命中。
- 爆炸以半徑覆蓋的欄範圍查詢。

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

### 4.7 亂數

`sim/rng.gd` 包裝一個由 seed 初始化的 `RandomNumberGenerator`，並依用途拆成獨立串流
（關卡生成、敵人行為、門生成、暴擊）。拆串流的原因是：改動其中一個系統的抽樣次數時，
不會連帶改變其他系統的結果。

### 4.8 確定性的邊界

- 保證範圍：同一個建置版本、同一平台上，相同 `RunConfig` 加相同輸入序列得到相同 `state_hash()`。
- 不保證跨平台逐位元相同（浮點實作可能不同）。確定性測試的基準雜湊以 CI 的 Linux 環境為準。

## 5. 資料層

- 所有數值在 `data/*.json`。啟動時由 `DataRegistry` 一次載入，解析成具型別的定義物件
  （`UnitDef`、`EnemyDef`、`GateDef`、`BossDef`、`LevelDef`、`TechDef`）。
- **在邊界驗證，內部信任。** 解析時對照 `data/schema/` 檢查必要欄位、型別、數值範圍、
  跨檔引用（例如關卡引用的敵人 id 必須存在）。任何錯誤都在啟動時以明確訊息失敗，
  不在戰鬥中才出現。
- 字串 id 只在載入時使用，載入後轉成整數索引，熱迴圈不比對字串。
- `tools/validate_data.sh` 無頭執行同一套驗證，納入 CI。

## 6. 呈現層

- `BattleView` 持有 `SimWorld` 的參考，內含各 renderer。
- `SoldierRenderer`、`EnemyRenderer`、`ProjectileRenderer`：每個兵種／敵人種類一個
  `MultiMeshInstance3D`，每幀把對應的 sim 陣列寫入 instance transform。
  命中閃白、隊伍顏色等用 per-instance custom data 加 shader 完成。
- 動畫：大量單位不使用骨架動畫。P7 以前用程序式位移（上下彈跳、後座力），
  P7 評估頂點動畫貼圖（VAT）。只有 Boss 使用一般的場景節點與動畫。
- 特效、傷害數字、音效播放器全部使用物件池，戰鬥中不 `instantiate`、不 `queue_free`。
- 渲染器：`gl_compatibility`（OpenGL ES 3），理由見 `DECISIONS.md`。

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

**P1 就要做壓力測試**，不留到最後。如果 GDScript 的模擬層在目標手機上達不到預算，
依序採取：降低模擬頻率到 30 Hz 並插值 → 提高彈幕合併程度 → 把熱迴圈改寫成 GDExtension。
越早知道，改動成本越低。

## 10. 建置與 CI

- `.godot-version` 是 Godot 版本的唯一來源。
- `ci.yml`（每次 push 與 PR）：格式與 lint → 分層檢查 → 資料驗證 → 單元測試 → 確定性測試。
- `build-android.yml`（push 到 `main`、手動觸發）：匯出 arm64 debug APK，上傳為 artifact。
- **簽章金鑰固定**：debug keystore 以 base64 存在 GitHub Secrets。
  每次建置使用同一把金鑰，手機才能直接覆蓋安裝而不必先解除安裝（解除安裝會清掉存檔）。
- 雲端開發環境：`tools/install_godot.sh` 依 `.godot-version` 從 GitHub Releases 下載無頭版 Godot，
  讓 Claude 的雲端工作階段也能執行測試。
- Android 匯出不使用 Gradle（見 `DECISIONS.md` D13）。Godot 4.8 仍要求 Android SDK 內有
  `build-tools/36.1.0`、`platforms/android-36`、`cmdline-tools/latest`、`platform-tools`，
  版本寫在 `tools/lib/common.sh`。CI 用 `sdkmanager` 安裝；無法連到 `dl.google.com` 的環境，
  `tools/export_android.sh` 改用系統的 `apksigner` 與 `adb`（見該腳本開頭說明）。
- 匯出後 `tools/export_android.sh` 會讀 APK 的 manifest，套件名稱不符或要求任何權限即失敗。
