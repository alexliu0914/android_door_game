# tools/art/r5：普通步兵 R5 高模與遊戲用資產（P4-A6.0-R5）

R5 是美術驗收通過的普通步兵。這裡是可重建的原始碼；高模、`.blend`、影片等大檔只放在 artifact，不進 repo。

| 檔案 | 內容 |
| --- | --- |
| `bust/`、`parts5/` | 高模各部位、材質、姿勢（bpy 程序化建模，2.65 頭身、0.874 m） |
| `r5_main.py` | 組裝一個姿勢並算圖；`render5.py`、`compose5.py` 產出 R5-1 的審查圖 |
| `army*.py` | R5-2 的軍團構圖實驗（離線算圖與可見度量測） |
| `game/` | 遊戲用資產的產線：骨架、權重、動畫、低模、烘焙、GLB（見下節） |
| `checks/` | 高模的幾何檢查（姿勢、褲口、披肩），從本資料夾執行，例如 `python checks/check_poses.py --rebuild --posed` |

需要 Python 3.13 與 `pip install -r ../requirements.txt`（bpy 5.3.1）。遊戲建置、`tools/check.sh`、日常 CI 都不需要這裡的任何東西。

```bash
cd tools/art/r5
python r5_main.py --pose hold --views q45r,back45 --mode preview --strict --out out/test --sheet out/test.jpg
```

造型依據 `docs/art/reference/r3/`。全部幾何與材質由腳本產生，沒有使用第三方素材或 AI 生成圖。
`compose5.py` 的 R4A、R4B 比較圖需要前幾輪的 `.blend`（只在交付的壓縮檔裡）。

## 遊戲用的模型：一個指令全部重建

```bash
python tools/art/r5/game/build_game.py --out tools/art/r5/out/game --install --godot <Godot 執行檔>
```

從原始碼建出高模、骨架與十段動畫、Lite 與 Standard 低模、三張貼圖、兩個 GLB 和 `infantry_r5_stats.json`，再安裝到
`prototypes/infantry/r5/models/` 並匯入 Godot。4 核 CPU 約 5 分鐘，記憶體最高約 9.5 GB；匯入另需約半分鐘。GLB 違反規格
（骨骼、片段、每頂點兩個權重、貼圖名稱）時會停下來並列出原因，不會安裝。

| 檔案（`game/`） | 內容 |
| --- | --- |
| `skeleton.py`、`weights.py`、`motion.py`、`clips.py`、`rig_build.py` | 骨架、權重、動畫 |
| `lowpoly*.py` | 兩個低模；`lowpoly_check.py` 檢查破面、UV、權重與穿模 |
| `bake.py`、`bake_maps.py` | 用 Cycles 把高模的真實材質逐部位烘到低模（4096 取樣，縮成 1024） |
| `export.py` | 材質、GLB、統計，以及讀回檢查 |
| `fix_import.py` | 寫入 Godot 的匯入設定（保留全部動畫關鍵影格、VRAM 壓縮）；`.import` 檔重新產生後要再執行一次，然後再匯入 |
| `bake_sheets.py` | 高模與低模的比較圖，需要 `build_game.py` 加上 `--blend --extra 512` 的輸出資料夾 |

每張貼圖都是烘焙的結果，沒有用單一顏色代替材質。光澤層、絨毛與次表面散射在遊戲的材質裡沒有對應欄位，不在貼圖中。
