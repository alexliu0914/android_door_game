# Battle Evolution 戰力進化

個人自用的 Android 直式離線遊戲。左右拖曳一支自動射擊的軍團，擊破救援桶擴編（P2.5 規劃中）、穿過強化門成長，
消滅敵人波次並擊敗 Boss。沒有廣告、內購、帳號與網路連線。

- 引擎：Godot 4.x（GDScript）
- 平台：Android（桌面版僅供開發測試）
- 開發方式：以 Claude Code 分階段開發，每個階段都有可安裝的 APK 與驗收清單

## 目前狀態

P1（核心戰鬥與效能驗證，v0.0.2）已驗收通過；P2（強化門與軍團，v0.0.3）已驗收通過。P3（最小可玩版本，v0.1.0，含 D23 手感重構與 D24 第二輪回饋）已驗收通過。
P4 分批進行：P4-A～P4-A5（v0.1.1～v0.1.7）已驗收通過；最新一批是 P4-A6.1，把 R5 士兵、動畫、軍團顯示與新相機接進遊戲（v0.1.8，D34、D35），等待手機驗收。下一步是固定關卡 P4-C（規劃中，等 P4-A6.1 驗收後才開始，`docs/CAMPAIGN_SPEC.md`）。各階段的範圍與狀態見 `docs/ROADMAP.md`。
[P2.5 救援短關](docs/prompts/P2_5_KICKOFF.md) 的主體（1 人開局、救援木桶、地刺）已併入 P3，對照見 `docs/ROADMAP.md` 的 P2.5 節。
目前可以玩：左右拖曳自動射擊的軍團，消滅從前方湧來的敵人，全滅後重來。強化門會成排從前方出現
（人數、倍率、ATK／SPD／RANGE，以及可以用子彈打高數值的成長門），穿過它軍團就會變多、變強；
超過 300 人的部分進預備隊。士兵是有跑步、射擊、受擊與倒地動畫的 3D 角色，300 人的軍團以 150 個角色呈現；敵人、Boss 與場景仍是 placeholder（P7）。
設定頁可以切換高畫質與效能模式。
另有壓力測試場景（300 士兵、500 敵人、1000 發子彈）用來量測手機效能。

## 下載 APK 並安裝到手機

APK 由 GitHub Actions 的 **Build Android APK** workflow 產生：push 到 `main` 時自動執行，
也可以在 Actions 頁面選這個 workflow，按 **Run workflow** 手動執行。

1. 打開 repo 的 **Actions** 頁籤，點左側的 **Build Android APK**，再點最新一次綠勾的執行。
2. 在頁面下方 **Artifacts** 區下載 APK。下載到的是 zip，裡面是 APK。
   （下載 artifact 需要登入 GitHub。用手機瀏覽器登入即可直接在手機上下載。）
   - `battle-evolution-v<版本>-<commit>-debug`：平常玩與驗收用，有 Debug Menu（三指點擊開啟）。
   - `battle-evolution-v<版本>-<commit>-release`：量測效能用（`docs/DECISIONS.md` D16），沒有 Debug Menu。
   兩者套件名稱相同，同一時間手機上只能裝其中一個。
3. 解壓縮後點 APK 安裝。第一次安裝時，Android 會要求允許瀏覽器或檔案管理員「安裝未知應用程式」。
4. 確認執行頁面的 **Summary** 沒有「簽章警告」。有警告代表 secret `ANDROID_DEBUG_KEYSTORE_B64`
   沒有設定，那次的 APK 用臨時金鑰簽章，**無法覆蓋安裝既有版本**，必須先解除安裝（存檔會消失）。
   金鑰的建立與設定方式見 [`docs/prompts/P0_KICKOFF.md`](docs/prompts/P0_KICKOFF.md) 的「建立固定的簽章金鑰」。

之後的版本只要用同一把金鑰簽章，就能直接安裝覆蓋，存檔會保留。

## 執行檢查

在本機（Linux、x86_64）或 Claude Code 的雲端工作階段都用同樣的指令：

```bash
pip install -r requirements-dev.txt
```

```bash
tools/install_godot.sh
```

```bash
tools/check.sh
```

- `tools/install_godot.sh` 依 `.godot-version` 下載 Godot 與 Android 匯出範本（約 1 GB）到
  `~/.cache/battle-evolution/godot/`。重複執行會跳過已安裝的部分。只跑檢查時可加 `--no-templates`。
- `tools/check.sh` 依序執行格式、lint、版本一致性、分層規則、資料驗證、單元測試，任一步失敗即停止並回傳非零。
- 匯出 APK：`tools/export_android.sh`（debug）或 `tools/export_android.sh --release`，輸出到 `build/android/`。需要 JDK 17 以上，以及
  `ANDROID_HOME` 指向的 Android SDK；沒有 SDK 時，可改裝系統的 `apksigner` 與 `adb`
  （Ubuntu：`apt-get install apksigner adb`）。本機匯出預設用 Godot 自動產生的金鑰，
  這樣的 APK 不能覆蓋 CI 建置的版本；要用同一把金鑰，設定 `DEBUG_KEYSTORE=<keystore 路徑>`。

所有指令的清單見 [`CLAUDE.md`](CLAUDE.md) 第 7 節。

## 文件

| 文件 | 內容 |
| --- | --- |
| [`CLAUDE.md`](CLAUDE.md) | Claude Code 的開發規範，每個工作階段自動載入 |
| [`docs/GAME_DESIGN.md`](docs/GAME_DESIGN.md) | 遊戲設計規格：操作、軍團、強化門、敵人、Boss、模式、成長 |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | 程式架構：模擬與呈現分離、資料流、效能預算、CI |
| [`docs/GAME_BALANCE.md`](docs/GAME_BALANCE.md) | 數值模型與初始值 |
| [`docs/ROADMAP.md`](docs/ROADMAP.md) | P0～P7 的範圍、驗收條件與狀態 |
| [`docs/TEST_PLAN.md`](docs/TEST_PLAN.md) | 測試分層、bot 試玩、手機驗收流程 |
| [`docs/DECISIONS.md`](docs/DECISIONS.md) | 已定案的決策，以及相對於原始企劃的調整 |
| [`docs/BACKLOG.md`](docs/BACKLOG.md) | 不在當前階段範圍內的想法 |
| [`docs/acceptance/`](docs/acceptance/) | 各階段的手機驗收清單 |

## 開發流程

1. 對 Claude Code 下指令：`開始 P<n>。照 CLAUDE.md 與 docs/ROADMAP.md 進行。`
2. Claude 完成後回報，並產出該階段的手機驗收清單。
3. 從 GitHub Actions 下載 APK，安裝到手機，照清單驗收。
4. 通過後把 `docs/ROADMAP.md` 的階段狀態改成 `DONE`，進入下一階段。
