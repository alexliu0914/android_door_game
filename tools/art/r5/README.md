# tools/art/r5：普通步兵 R5 高模與遊戲用資產（P4-A6.0-R5）

R5 是美術驗收通過的普通步兵。這裡是可重建的原始碼；高模、`.blend`、影片等大檔只放在 artifact，不進 repo。

| 檔案 | 內容 |
| --- | --- |
| `bust/`、`parts5/` | 高模各部位、材質、姿勢（bpy 程序化建模，2.65 頭身、0.874 m） |
| `r5_main.py` | 組裝一個姿勢並算圖；`render5.py`、`compose5.py` 產出 R5-1 的審查圖 |
| `army*.py` | R5-2 的軍團構圖實驗（離線算圖與可見度量測） |
| `checks/` | 高模的幾何檢查（姿勢、褲口、披肩），從本資料夾執行，例如 `python checks/check_poses.py --rebuild --posed` |

需要 Python 3.13 與 `pip install -r ../requirements.txt`（bpy 5.3.1）。遊戲建置、`tools/check.sh`、日常 CI 都不需要這裡的任何東西。

```bash
cd tools/art/r5
python r5_main.py --pose hold --views q45r,back45 --mode preview --strict --out out/test --sheet out/test.jpg
```

造型依據 `docs/art/reference/r3/`。全部幾何與材質由腳本產生，沒有使用第三方素材或 AI 生成圖。
`compose5.py` 的 R4A、R4B 比較圖需要前幾輪的 `.blend`（只在交付的壓縮檔裡）。
