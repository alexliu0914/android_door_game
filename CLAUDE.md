# CLAUDE.md — Battle Evolution 開發規範

本檔是 Claude Code 在這個 repo 工作時必須遵守的規則，每個工作階段都會自動載入。
與其他文件衝突時，優先順序為：使用者當下的指示 > 本檔 > `docs/` 其他文件。

## 1. 專案是什麼

Battle Evolution（戰力進化）是一款個人自用的 Android 直式離線遊戲：
玩家左右拖曳一支自動射擊的軍團，擊破救援桶擴編、穿過強化門選擇加成，消滅敵人波次並擊敗 Boss。

- 引擎：Godot 4.x 穩定版，版本釘選在 `.godot-version`。語言：靜態型別 GDScript。
- 不上架、不商業化。唯一的目標是「在使用者自己的手機上好玩」。

開工前必讀（依序）：

1. `docs/ROADMAP.md`：目前在哪個階段、該階段的範圍與驗收條件。
2. `docs/ARCHITECTURE.md`：分層規則與資料流。
3. `docs/GAME_DESIGN.md`：玩法規格。
4. `docs/GAME_BALANCE.md`：數值模型（改數值前必讀）。
5. `docs/TEST_PLAN.md`：測試與驗收方式。
6. `docs/DECISIONS.md`：已定案的決策，不要重新爭論。

P4-C（固定關卡）另讀 `docs/CAMPAIGN_SPEC.md`（D36～D48；研究資料在 `docs/research/p4c/`）。
P2.5 起另讀 `docs/REFERENCE_GAMEPLAY.md`（四支參考影片的分析）。D22（救援桶）與 D23（P3 手感重構）更新成長主軸；P2.5 的主體已併入 P3，
`docs/prompts/P2_5_KICKOFF.md` 只在決定另做救援短關時才當開工指令（對照見 `ROADMAP.md` 的 P2.5 節）。P1、P2 驗收紀錄仍描述當時版本。

## 2. 不可違反的規則

1. **不加入任何** 廣告 SDK、內購、帳號登入、分析追蹤、遠端設定、非必要的網路連線。
   Android 匯出設定不得申請 `INTERNET` 權限。
2. **模擬與呈現分離。** `sim/` 內的程式碼不得繼承 `Node`、不得存取場景樹、不得讀取輸入、
   不得呼叫引擎的全域亂數。`view/` 與 `ui/` 不得修改模擬狀態。詳見 `ARCHITECTURE.md`。
3. **數值不寫死在程式裡。** 兵種、敵人、強化門、關卡、科技樹的數值一律放在 `data/*.json`。
   程式裡只允許出現結構性常數（例如陣列容量上限）。
4. **所有玩法亂數走 `sim/rng.gd`，並由關卡 seed 決定。** 相同 seed 加相同輸入序列必須得到相同結果。
5. **不用一個節點代表一個士兵、敵人或子彈。** 大量實體一律是模擬層的陣列資料，
   由 `MultiMeshInstance3D` 批次繪製。
6. **一律使用靜態型別。** 變數、參數、回傳值都要有型別標註。
7. **不破壞既有功能。** 每次提交前，`tools/check.sh` 必須全部通過。
8. **不得為了讓檢查通過而跳過、停用或刪除測試。** 測試錯了就修測試，並在提交訊息說明原因。
9. **不自行擴大範圍。** 只做當前階段 `ROADMAP.md` 列出的項目。
   發現值得做但不在範圍內的事，寫進 `docs/BACKLOG.md`，不要順手實作。
10. **階段狀態只有使用者能標成 `DONE`。** Claude 完成後最多標成 `READY_FOR_ACCEPTANCE`，
    因為最終驗收必須在實體手機上進行。

## 3. 工作流程

每一項工作依下列順序進行：

1. 讀 `ROADMAP.md`，確認這項工作屬於當前階段。
2. 若會新增或更改模擬層的資料結構，先在 `ARCHITECTURE.md` 更新對應段落，再寫程式。
3. 模擬層的行為先寫測試（`tests/sim/`），再實作。
4. 執行 `tools/check.sh`（格式、lint、資料驗證、單元測試、確定性測試）。
5. 提交。一個提交只做一件事，訊息格式見第 5 節。
6. 階段內所有項目完成後，照 `TEST_PLAN.md` 產出該階段的「手機驗收清單」，
   把 `ROADMAP.md` 的狀態改成 `READY_FOR_ACCEPTANCE`，並回報。

### 無法在手機上驗證時

Claude 的雲端或本機工作階段沒有實體手機。因此：

- 玩法正確性用無頭模擬測試與 bot 試玩證明（`TEST_PLAN.md` 第 3、4 節）。
- 畫面與手感只能由使用者驗收。回報時明確區分「已自動驗證」與「需要手機驗收」，
  不得把後者寫成已完成。

## 4. 程式風格

- 檔名 `snake_case.gd`，類別 `PascalCase`，常數 `UPPER_SNAKE`，訊號用過去式（`gate_passed`）。
- 單一檔案超過 400 行就拆分。單一函式超過 50 行就拆分。
- 模擬層的熱迴圈使用 `PackedFloat32Array`、`PackedInt32Array` 等緊湊陣列，
  迴圈內不配置物件、不建立 `Dictionary`、不用字串比較。
- 註解只寫「為什麼」，不寫「做了什麼」。
- 格式化與 lint 使用 gdtoolkit（`gdformat`、`gdlint`），設定檔在 repo 根目錄。

## 5. Git 規範

- 分支：`main` 永遠可建置、可遊玩。開發在 `feat/p<階段>-<主題>` 分支，以 PR 合併。
- 提交訊息：`<type>(<scope>): <摘要>`，type 為 `feat`、`fix`、`refactor`、`test`、`data`、`docs`、`ci`、`chore`。
  純數值調整用 `data`，例如 `data(balance): 降低重機槍兵單發傷害 8 → 7`。
- 不提交：`.godot/`、匯出產物、keystore、任何密鑰。
- 版本號：`project.godot` 的 `config/version` 是唯一來源，遵循 `ROADMAP.md` 的里程碑版本。

## 6. 回報格式

每次工作結束時，用下列結構回報：

```
階段：P<n> <名稱>
完成項目：<對應 ROADMAP 的項目編號>
已自動驗證：<執行了哪些檢查、結果>
需要手機驗收：<清單，或「無」>
未完成／已知問題：<清單，或「無」>
寫入 BACKLOG 的項目：<清單，或「無」>
```

檢查失敗就如實貼出失敗輸出，不要描述成「大致通過」。

## 7. 常用指令

各指令在標示的階段建立，之後維持可用。標示「尚未建立」的指令不存在，不要假設它可以執行。

| 目的 | 指令 | 建立於 | 狀態 |
| --- | --- | --- | --- |
| 安裝釘選版本的 Godot 與匯出範本（`--no-templates` 只裝編輯器） | `tools/install_godot.sh` | P0 | 可用 |
| 全部檢查（格式、lint、檔案與函式長度、版本一致、分層、資料、測試） | `tools/check.sh` | P0 | 可用 |
| 只跑單元測試（額外參數傳給 GUT，例如 `-gselect=test_input_adapter`） | `tools/test.sh` | P0 | 可用 |
| 驗證資料檔（結構定義、id、跨檔引用；可指定資料夾，例如 `res://tests/data/fixtures/bad_negative_hp`） | `tools/validate_data.sh [資料夾]` | P0（P1 升級為完整驗證） | 可用 |
| 分層規則檢查 | `tools/check_layers.sh` | P0 | 可用 |
| 分層規則檢查的自我測試 | `tools/tests/test_check_layers.sh` | P0 | 可用 |
| 檔案 ≤ 400 行、函式 ≤ 50 行（第 4 節；可指定資料夾，預設 `src tests`） | `tools/check_sizes.sh [資料夾 ...]` | P2 | 可用 |
| 長度檢查的自我測試 | `tools/tests/test_check_sizes.sh` | P2 | 可用 |
| 版本號一致性（`project.godot` 與 `export_presets.cfg`） | `tools/check_version.sh` | P0 | 可用 |
| 匯出 APK（預設 debug；`--release` 匯出量測效能用的 release） | `tools/export_android.sh [--release] [輸出路徑]` | P0（P1 加 `--release`） | 可用 |
| 模擬層效能基準（壓力情境，輸出每步耗時中位數與 P95；桌面數字只比較前後） | `tools/bench.sh [--steps N] [--warmup N]` | P1 | 可用 |
| 更新確定性基準（先弄懂雜湊為何改變，見 `TEST_PLAN.md` 3.3；隨機模式的指紋要另加 `--random-mode`，只有決定改隨機模式時才用） | `tools/update_golden.sh [--random-mode]` | P1 | 可用 |
| 確定性測試連跑 N 個獨立行程並比對基準 | `tools/check_determinism.sh [N]`（預設 20） | P1 | 可用 |
| 無頭 bot 試玩（greedy 與 mediocre，輸出勝率、通關時間、Boss 前戰力與人數、死亡時間；`--data <資料夾>` 可在 data/ 的副本上試數值） | `tools/playtest.sh --level <id> --seeds <n> [--first-seed N] [--bots a,b] [--jobs N] [--data 資料夾] [--raw]` | P3 | 可用 |
| 重建普通步兵 GLB（R1 與 R2；開發期美術工具，需 `pip install -r tools/art/requirements.txt`，含 bpy；`--no-export` 只檢查幾何） | `python tools/art/build_infantry.py [--no-export] [--only r1\|r2]` | P4-A6.0 | 可用 |
| 產出步兵原型的審查圖與影片（Godot 實際渲染；無顯示器時用 Xvfb，另需 ffmpeg） | `tools/art/capture_previews.sh [--no-blender] [--no-video] [輸出資料夾]` | P4-A6.0 | 可用 |
| 檢查正式 APK 不含原型檔案（`--prototype` 另外確認原型 APK 裡找得到） | `tools/art/check_apk_isolation.sh <game.apk> [...] [--prototype <proto.apk>]` | P4-A6.0 | 可用 |
| 匯出獨立的美術原型 APK（package `com.personal.battleevolution.artproto`，不影響正式遊戲與存檔；R5-3 起開啟的是 R5 軍團原型，R1／R2 從選單進入） | `tools/art/export_prototype_apk.sh [--release] [輸出路徑]` | P4-A6.0 | 可用 |
| 建立 R3 步兵母模型（`.blend`、`.glb`、臉部貼圖、統計，並檢查幾何；輸出在 `build/art_r3/model/`，不是遊戲資產） | `python tools/art/build_r3.py [--out 資料夾] [--poses a_pose,hold,run,shoot]` | P4-A6.0-R3 | 可用 |
| R3 母模型的全部審查圖與影片（Blender Cycles 離線算圖，4 核 CPU 約 130 分鐘，其中影片約 70 分鐘；`--quick` 約 40 分鐘） | `tools/art/render_r3.sh [--quick] [--no-video] [輸出資料夾]` | P4-A6.0-R3 | 可用 |
| R5 士兵一鍵重建：骨架、十個動畫、Lite／Standard 低模、貼圖烘焙、GLB 與統計（需 `tools/art/requirements.txt`；約 6 分鐘、記憶體約 10 GB；`--install` 寫入 `prototypes/infantry/r5/models/`，`--godot <執行檔>` 接著匯入，`--blend` 另存 `.blend`） | `python tools/art/r5/game/build_game.py --out <資料夾> [--extra 512] [--blend] [--install] [--godot <執行檔>]` | P4-A6.0-R5-3 | 可用 |
| 檢查 R5 動畫（循環接縫、腳底、握把、手腕、槍是否穿過身體） | `python tools/art/r5/game/clip_checks.py [--glb <檔案>] [--json <輸出>]` | P4-A6.0-R5-3 | 可用 |
| 從 R5 來源重新烘焙正式遊戲的士兵資產（`assets/infantry/r5/`；來源改變後執行，否則 `test_soldier_assets` 失敗） | `tools/art/bake_soldiers.sh` | P4-A6.1 | 可用 |
| 與 v0.1.7（或指定的 commit）逐步比對模擬結果（同 seed、同 bot，比對每步雜湊與事件；有差異即失敗） | `tools/compare_sim.sh [--ref <commit>] [--seeds a,b] [--bots a,b] [--jobs N]` | P4-A6.1 | 可用 |
| 平行跑全部單元測試（開發中快速檢查，提交前仍以 `tools/check.sh` 為準） | `tools/test_shards.sh` | P4-A6.1 | 可用 |
| 正式遊戲的截圖與影片（Xvfb、ffmpeg、Pillow；`--old <v0.1.7 的 checkout>` 才有新舊比較，`--only stills` 約 2 分鐘） | `python tools/capture/capture.py --out <資料夾> [--old <資料夾>] [--only 名稱,...] [--jobs N]` | P4-A6.1 | 可用 |
| 各螢幕選到的相機構圖與可讀距離（Markdown 表） | `godot --headless --path . --script res://src/debug/camera_report_cli.gd [-- --hud=330]` | P4-A6.1 | 可用 |
| 畫面士兵與真人的距離、映射耗時（Markdown 表） | `godot --headless --path . --script res://src/debug/army_report_cli.gd [-- --seeds=a,b --bots=a,b]` | P4-A6.1 | 可用 |
| 重建 R5 原型的海島環境（低模與烘焙光影） | `python tools/art/r5/game/island.py` | P4-A6.0-R5-3 | 可用 |
| 錄製 R5 原型的影片、比較圖與相對成本表（Godot 實際算圖，無顯示器時用 Xvfb，另需 ffmpeg；全部約 2 小時，`--only list` 列出項目） | `python tools/art/r5/game/films.py [--out 資料夾] [--only 名稱,...] [--redraw]` | P4-A6.0-R5-3 | 可用 |

格式與 lint 需要 `pip install -r requirements-dev.txt`（gdtoolkit）。
