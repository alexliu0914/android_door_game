# Battle Evolution 戰力進化

個人自用的 Android 直式離線遊戲。左右拖曳一支自動射擊的軍團，穿過強化門成長，
消滅敵人波次並擊敗 Boss。沒有廣告、內購、帳號與網路連線。

- 引擎：Godot 4.x（GDScript）
- 平台：Android（桌面版僅供開發測試）
- 開發方式：以 Claude Code 分階段開發，每個階段都有可安裝的 APK 與驗收清單

## 目前狀態

專案啟動包已建立，尚未開始寫程式。下一步是 P0，見 [`docs/prompts/P0_KICKOFF.md`](docs/prompts/P0_KICKOFF.md)。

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

## 開發流程

1. 對 Claude Code 下指令：`開始 P<n>。照 CLAUDE.md 與 docs/ROADMAP.md 進行。`
2. Claude 完成後回報，並產出該階段的手機驗收清單。
3. 從 GitHub Actions 下載 APK，安裝到手機，照清單驗收。
4. 通過後把 `docs/ROADMAP.md` 的階段狀態改成 `DONE`，進入下一階段。
