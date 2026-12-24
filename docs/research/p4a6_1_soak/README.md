# P4-A6.1 長時間資源測試

用電腦檢查：遊戲放著很久、連續重開、反覆進出選單，記憶體與物件會不會越來越多。
結論與數字在 `docs/acceptance/P4A6_1_inventory.md` 第 2.1 節。這裡放的是腳本與統計結果。

**桌面記憶體不是手機記憶體。** 這個測試只能看「有沒有一直增加」。

| 檔案 | 內容 |
| --- | --- |
| `soak.patch` | 腳本。套用後會新增 `tools/soak/`，不改任何既有檔案 |
| `soak_summary.log` | 2026-12-24 在 commit `26c176e` 上執行的統計結果。原始 CSV 與執行紀錄沒有收進 repo |

腳本還沒有正式放進 `tools/`。是否收進去由使用者決定。

## 套用

```
git apply docs/research/p4a6_1_soak/soak.patch
```

要移除時，刪掉 `tools/soak/` 就可以。輸出在 `build/soak/`（git 會忽略）。

需要的東西：釘選版本的 Godot（`tools/install_godot.sh`）、Python 3。有畫面的測試另外需要 Xvfb。

## 執行

```
# 不畫畫面，每個約 1～5 分鐘
tools/soak/run.sh stress 900 part=stress seconds=900 every=10
tools/soak/run.sh stress_perf 600 part=stress seconds=320 every=10 quality=performance
tools/soak/run.sh runs 1500 part=runs cycles=16 every=10
tools/soak/run.sh menu 1500 part=menu cycles=24
tools/soak/run.sh control 300 part=stress seconds=120 every=10 leak=1

# 有畫面（軟體 OpenGL），量顯示記憶體，每個約 1～15 分鐘
tools/soak/run_draw.sh draw_stress 1800 part=stress seconds=320 every=10 draw=300
tools/soak/run_draw.sh draw_runs 2400 part=runs cycles=6 every=10 draw=120
tools/soak/run_draw.sh draw_menu 1500 part=menu cycles=8 draw=300
tools/soak/run_draw.sh draw_runs_long 1500 part=runs cycles=16 every=20 draw=240
tools/soak/run_draw.sh draw_menu_long 1500 part=menu cycles=24 draw=300

# 統計
python3 tools/soak/summary.py stress stress_perf runs menu control
python3 tools/soak/summary.py --skip 5 draw_runs_long
```

`run.sh` 的第一個參數是輸出名稱，第二個是逾時秒數，其餘交給 `soak.gd`（說明在檔案開頭）。
遊戲時間固定每幀 1/60 秒，與電腦快慢無關。

## 各腳本

| 腳本 | 用途 |
| --- | --- |
| `soak.gd` | 主程式。`part=stress` 壓力測試；`part=runs` 連續對局；`part=menu` 進出選單；`leak=1` 是故意洩漏的對照組 |
| `run.sh`、`run_draw.sh` | 不畫畫面與有畫面的執行方式 |
| `summary.py` | 每個計數的首尾、範圍與每分鐘斜率。`--skip N` 略過開頭 N 個取樣（預設 2） |
| `resume_check.gd` | 模擬離開 1 秒、30 秒、1 小時後回來的那一幀，會補幾步 |
| `shotgun_gates.gd` | 20 個 seed 中，Boss 前出現 SHOTGUN 門的次數與時間 |
| `phone_steps.gd` | 照手機驗收步驟 F、H、I、J 按真正的按鈕，印出會看到什麼 |

後三個直接用 Godot 執行（第一次請先跑過 `run.sh` 或 `tools/check.sh`，讓 Godot 匯入專案）：

```
G=~/.cache/battle-evolution/godot/$(cat .godot-version)/godot
$G --headless --fixed-fps 60 --path . --script res://tools/soak/resume_check.gd
$G --headless --path . --script res://tools/soak/shotgun_gates.gd
$G --headless --fixed-fps 60 --path . --script res://tools/soak/phone_steps.gd -- boss
```

`phone_steps.gd` 的最後一個參數可以是 `quality`、`boss`、`forced`、`rescue`、`forced_rescue`、`wrong_order`、`gates`。

## 限制

- 開始、壓力測試、5 分鐘耐久、結束壓測、重新開始是按遊戲的按鈕。拖曳由 bot 代替。
- `soak.gd` 的畫質切換與回主選單由腳本直接觸發，沒有經過設定畫面與「主選單」按鈕。畫質也在戰鬥中切換，玩家做不到。
  經過設定畫面的路徑由 `phone_steps.gd -- quality` 走一次。
- 只有「重新開始」之後的局 seed 固定。每個戰鬥場景的第一局 seed 是隨機的，所以重跑時數字會有小差異。
- `soak_summary.log` 是用整理前的腳本產生的。整理時只改了路徑、說明與參數，量測方式沒有改；
  用整理後的 `summary.py` 重算同一批資料，結果完全相同。
