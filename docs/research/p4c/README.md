# P4-C 前置研究

固定關卡（Campaign）開工前的研究資料。決策在 `docs/DECISIONS.md` D36～D53，規格在 `docs/CAMPAIGN_SPEC.md`。
這個資料夾有 `.gdignore`，Godot 不會匯入，也不會進 APK。

## 文件

| 檔案 | 內容 |
| --- | --- |
| [`experiments.md`](experiments.md) | **先看這份。** A／B／C 對照實驗、重新設計的五關、容錯、滿階武器桶，以及被推翻的舊結論 |
| [`threshold_baseline.md`](threshold_baseline.md) | 定案的容錯門檻（D47）對照目前的研究原型，新量測 |
| [`p4c0_plan.md`](p4c0_plan.md) | P4-C0 B+ 牌子的正式技術實作計畫（已核准，尚未開工） |
| [`p4c0_proposal.md`](p4c0_proposal.md) | P4-C0 獎勵桶資訊顯示：視覺提案與可行性 |
| [`view_distance.md`](view_distance.md) | 物件提前顯示的距離：容量、效能與可讀性 |
| [`report_p4a6_1_5.md`](report_p4a6_1_5.md) | P4-A6.1.5 完整研究報告（保留原文，修正見 `experiments.md` 第 6 節） |
| [`bots.md`](bots.md) | 所有 bot 的定義與資訊限制 |

| 資料 | 內容 |
| --- | --- |
| `appendix/a_to_h_original.md` | 原始五關的 A～H 逐關紀錄 |
| `appendix/abc_full.md` | A／B／C 每關每種策略的結果 |
| `appendix/` 其餘 | 隨機模式的基準統計、候選方案、消融與 seed 168410597 |
| `levels/original/` | c1～c5 的配置、路線、回放（A、B 使用） |
| `levels/redesign/` | n1～n5 的配置，與 100%、75% 手速的回放（C 使用） |
| `data/parameters.json` | 每個條件的規則、seed、版本（擾動的大小見 `bots.md` 第四節） |
| `data/abc_runs.json`、`ablation_runs.json` | 每一局的結果 |
| `data/quality_output.txt`、`ablation_output.txt` | 容錯與單項測試的原始輸出 |
| `data/tuning_output.txt` | 調整關卡時的掃描結果 |
| `data/threshold_baseline.json`、`scripts/thresholds.py` | 定案門檻的新量測與腳本 |
| `data/opening_outcomes.json`、`data/missing_one_outcomes.json` | 同一批對局的逐桶整理，欄位說明見 `threshold_baseline.md` 第 4 節 |
| `data/raw_manifest.csv` | 沒有放進 repo 的大型資料清單 |
| `charts/` | 統計圖與兩版五關的俯視圖 |
| `p4c0/`、`p4c0_bplus/`、`view_distance/` | 對應研究的圖、量測表與腳本 |
| `patches/` | 五個可套用的原型：隨機模式、固定關卡第 1 與第 2 版、P4-C0 最初的 B、B+（接在 B 之後） |

## 版本

- 模擬與數值的基準：commit `a4780ea`。之後到 `26c176e` 的提交沒有改動 `src/sim`、`data/`。Godot 4.8-stable，Linux x86_64。
- 關卡版本：c1～c5 是最初草案；n1、n3、n4 第 2 版，n2、n5 第 3 版。怎麼調出來的見 `experiments.md` 第 4.0 節。
  `view_distance.md` 對 n1～n5 的實測用的是較早的版本。擺放位置與敵人總數沒有變，所以容量結論不受影響；桶的耐久與 bot 結果則不同。
- 重新設計的 10 份回放記錄關卡 id、版本、關卡檔 SHA-256、規則、每步位移與最終狀態雜湊，內容不同就拒絕比對。
- 原始五關的 5 份回放是最初的格式，沒有版本與 SHA。它們對應 `levels/original/` 的配置，規則是 A0，
  要用 `campaign_lab_v1.patch` 的原型才能比對雜湊（已確認 5 份相同）；用第 2 版原型回放，勝負與人數相同，但雜湊不同，因為多納入兩個欄位。
  配置的 SHA-256 前 16 碼：c1 `1f9abc0f30b288e5`、c2 `ac1eed7ea698cd09`、c3 `7501f1381678a3de`、c4 `6d802a7f5258a73e`、c5 `897372d77550c992`。

## 重跑

```bash
git archive a4780ea | tar -x -C <新資料夾> && cd <新資料夾> && git init -q
git apply <repo>/docs/research/p4c/patches/campaign_lab_v2.patch
export GODOT_BIN=<Godot 4.8-stable 執行檔>
"$GODOT_BIN" --headless --path . --import
```

| 目的 | 指令 | 桌面 4 核約需 |
| --- | --- | --- |
| 確認重構沒有改變舊結果（40 局） | `python3 lab/t0.py` | 1 分鐘 |
| 規則測試（20 項，含隨機模式不變） | `"$GODOT_BIN" --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests/lab -gexit` | 20 秒 |
| 驗證 10 份攻略回放 | `python3 lab/replays.py <repo>/docs/research/p4c/levels/redesign/replays --verify` | 10 秒 |
| A／B／C 的公平策略與一般玩家 | `python3 lab/matrix.py play` | 10 分鐘 |
| 路線搜尋（各手速） | `python3 lab/matrix.py search` | 20 分鐘 |
| 產生完整結果表 | `python3 lab/matrix.py table 輸出.md` | 有快取時數秒 |
| 一關的容錯報告 | `python3 lab/quality.py lab/levels/n2.json` | 3 分鐘 |
| 牆、滿階武器桶的單項測試 | `python3 lab/ablate.py` | 4 分鐘 |
| 牆造成的損失 | `"$GODOT_BIN" --headless --path . --script res://lab/ram_cli.gd -- lab/levels/n2.json` | 30 秒 |
| 調整關卡時的掃描 | `python3 lab/scale.py n3 1,1.5,2,3`、`python3 lab/tune6.py 2`（或 `4`、`5`） | 每關 1～2 分鐘 |
| 俯視圖 | `python3 lab/level_maps.py lab/levels 圖.png n` | 數秒 |

掃描當時第 2～4 關是還沒放大耐久的版本。要重現 `tuning_output.txt`，先把 `lab/make_c.py` 的 `HARDER` 清空並執行一次，否則會再乘一次倍率。

隨機模式（在另一個 `a4780ea` 副本套用 `patches/random_mode_lab.patch`，另需 pandas、tabulate）：

| 目的 | 指令 |
| --- | --- |
| 跑一批（方案 × bot × seed） | `python3 lab/batch.py --out res --seeds 101-600 --variants base,F1 --bots greedy,mediocre,skilled` |
| 基準統計表 | `python3 lab/stats.py --res res --variant base --seeds 101-600 --out out/base` |
| 方案比較 | `python3 lab/compare.py --res res --variants base,F1 --seeds 101-300 --out cmp.md` |
| 固定軍團控制實驗 | `"$GODOT_BIN" --headless --path . --script res://src/lab/control_cli.gd -- --out=c.csv --seeds=32` |
| 指定 seed 的時間線 | `"$GODOT_BIN" --headless --path . --script res://src/lab/timeline_cli.gd -- --seed=168410597 --bot=skilled` |

- 每一局的結果依「程式＋關卡＋規則＋bot＋seed」快取在 `lab/cache.jsonl`；改了程式，相關結果會自動重算。
- `patches/random_mode_lab.patch` 是隨機模式的探針、候選方案與消融；`campaign_lab_v1.patch` 是最初的固定關卡原型。兩者都套在 `a4780ea`。
- 俯視圖與統計圖需要 matplotlib、numpy 與一套中文字型。

## 統計方法

- 隨機模式：基準是 500 個 seed（101～600）× 3 種 bot；候選方案用 101～300 初篩，F1 再用另一批 601～800 驗證。方案之間用相同的 seed 比較。
  表中是勝率、平均與百分位數，**沒有計算信賴區間或做檢定**。200 局的勝率本身約有 ±5～7 個百分點的抽樣誤差（二項分布粗估），小於這個幅度的差距不要當成差異。
- 固定關卡：關卡固定、bot 固定，結果就固定，所以每種策略只有一局，不做統計檢定。只有一般玩家（20 seed）、隨機路線（40 條）與擾動（10 seed）有重複，樣本小，只看方向。

## 沒有放進 repo 的資料

隨機模式的逐局原始紀錄約 53 MB，已打包成 `P4-A6.1.5_分析資料.zip` 交給使用者保存。
52,105,200 bytes，SHA-256 `ad9f6f211bf8010d0ae4325054c3cf7aa7323ca9f0322b55f2b8395923131b52`，內容清單在 `data/raw_manifest.csv`。
用 `random_mode_lab.patch` 與上面的指令可以重新產生。

使用者提供的參考影片沒有放進 repo，也沒有使用其中任何素材或關卡配置；只參考一般的設計原則。
