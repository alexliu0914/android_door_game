# P0 開工指令

## 使用方式

1. 先完成下方「你要先做的事」。
2. 開一個新的 Claude Code 工作階段（雲端或本機皆可），把「貼給 Claude 的指令」整段貼上。
3. Claude 回報後，照它產出的手機驗收清單在手機上確認。
4. 全部通過後，把 `docs/ROADMAP.md` 的 P0 狀態改成 `DONE`，再開始 P1。

之後每個階段的開工指令都一樣短：`開始 P<n>。照 CLAUDE.md 與 docs/ROADMAP.md 進行。`
規則都在 repo 裡，不需要每次重貼。

## 你要先做的事

### 1. 確認名稱（可略過，使用預設值）

預設遊戲名稱為 Battle Evolution，Android 套件名稱為 `com.personal.battleevolution`。
套件名稱一旦安裝到手機後再改，會被視為另一個 App，存檔不會帶過去。要改請在 P0 開始前改。

### 2. 建立固定的簽章金鑰

在任何一台裝有 JDK 的電腦上執行一次：

```bash
keytool -genkeypair -v -keystore debug.keystore -storepass android -keypass android -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
```

把它轉成 base64：

```bash
base64 -w 0 debug.keystore > debug.keystore.b64
```

macOS 的 `base64` 沒有 `-w` 參數，改用：

```bash
base64 -i debug.keystore -o debug.keystore.b64
```

到 GitHub repo 的 Settings → Secrets and variables → Actions，新增一個 secret：

- 名稱：`ANDROID_DEBUG_KEYSTORE_B64`
- 內容：`debug.keystore.b64` 的全部文字

把 `debug.keystore` 檔案自己留一份備份。**不要提交進 repo。**
弄丟這把金鑰的後果是：下次必須先解除安裝才能裝新版，存檔會消失。

### 3. 手機準備

在手機上允許瀏覽器或檔案管理員「安裝未知來源的應用程式」。

## 貼給 Claude 的指令

```text
開始 P0（專案與建置流程）。

先讀 CLAUDE.md，再讀 docs/ROADMAP.md 的 P0 段落、docs/ARCHITECTURE.md 的第 3、10 節、
docs/TEST_PLAN.md 的第 2、6 節。只做 P0-1 到 P0-6，不要實作任何玩法。

具體要求：

1. Godot 版本
   - 查出目前最新的 Godot 4.x 穩定版，寫入 .godot-version，並在 docs/DECISIONS.md 的 D1 補上版本號。
   - 寫 tools/install_godot.sh：依 .godot-version 從 GitHub Releases
     （godotengine/godot）下載 Linux 無頭可用的執行檔與對應的 export templates。
     腳本要可重複執行，已安裝就跳過。

2. 專案設定（project.godot）
   - 直式、基準解析度 1080×1920、stretch mode 適合各種長寬比的手機。
   - 渲染器 gl_compatibility。
   - config/version 設為 0.0.1，這是版本號的唯一來源。
   - 建立 docs/ARCHITECTURE.md 第 3 節的目錄結構（空目錄放 .gitkeep）。
   - .gitignore 排除 .godot/、匯出產物、*.keystore、*.b64。

3. 啟動場景
   - 一個 3D 場景：固定斜俯視攝影機、一條跑道平面、一個方塊。
   - 手指相對拖曳（桌面用滑鼠拖曳與 A/D 鍵）讓方塊左右移動，限制在跑道寬度內。
   - 畫面上顯示版本號與 FPS。
   - 輸入轉換寫在 src/view/input_adapter.gd，為 P1 的 SimInput 預留介面。

4. 檢查工具
   - 把 GUT vendored 到 addons/gut/，記錄版本。加一個會通過的範例測試。
   - gdtoolkit 的設定檔。
   - tools/check_layers.sh：實作 ARCHITECTURE.md 第 2 節的分層掃描規則。
     為這支腳本本身加一個自我測試：放一個違規的範例檔，確認它會被抓到。
   - tools/validate_data.sh：先做成可執行的骨架（data/ 目前是空的，應回報通過）。
   - tools/test.sh、tools/check.sh（依序執行格式、lint、分層、資料驗證、測試；任一失敗即非零結束）。
   - 更新 CLAUDE.md 第 7 節的指令表，標明哪些指令已可用、哪些在後續階段才建立。

5. Android 匯出
   - export_presets.cfg：arm64-v8a、debug、套件名稱 com.personal.battleevolution、
     最低 Android 版本選一個合理的值並說明理由、不申請任何權限（特別是 INTERNET）。
   - tools/export_android.sh：無頭匯出 debug APK。

6. CI
   - .github/workflows/ci.yml：每次 push 與 PR 執行 tools/check.sh。
   - .github/workflows/build-android.yml：push 到 main 與手動觸發時匯出 APK 並上傳 artifact，
     檔名包含版本號與 commit 短雜湊。
   - 簽章金鑰從 secret ANDROID_DEBUG_KEYSTORE_B64 還原。
     secret 不存在時不要失敗：改用臨時產生的金鑰，並在 workflow 的摘要中明確警告
     「此 APK 無法覆蓋安裝既有版本」。

7. 文件
   - README.md 補上：如何從 GitHub Actions 下載 APK 並安裝到手機、如何在本機或雲端執行檢查。
   - 依 docs/TEST_PLAN.md 第 6 節的格式，產出 docs/acceptance/P0.md 手機驗收清單。

完成後：
- 在本機實際執行 tools/check.sh 與 tools/export_android.sh，把真實輸出貼給我。
  如果環境限制導致某一步無法執行，直接說明是哪一步、卡在哪裡，不要假設它會通過。
- 推送後確認兩個 GitHub Actions workflow 的實際結果。
- 把 docs/ROADMAP.md 的 P0 狀態改成 READY_FOR_ACCEPTANCE。
- 用 CLAUDE.md 第 6 節的格式回報。
```

## P0 驗收時請你回填的資訊

驗收時順便把手機型號、SoC、RAM、Android 版本、螢幕更新率填進 `docs/TEST_PLAN.md` 第 5.1 節。
P1 的效能目標會以這支手機為準。
