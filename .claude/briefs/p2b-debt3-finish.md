# Brief: p2b-debt3-finish — P2b 整合債 #3 紅 WIP 收尾

## 目標

完成 P2b 整合債 #3 的方案 A 收尾：把 `src/meta/memory_tree.gd` 的 `validate()` 比照 `src/meta/heirloom_vault.gd`（185-240 行）與 `src/events/event_db.gd` 的既有模式，拆成 `validate_data()`（schema/結構檢查，匯出安全）與 `validate_translations()`（翻譯交叉檢查，dev-time only），`validate()` 保留為兩者聯集，讓 HEAD `c013d42` 預先寫好的 5 條紅測試轉綠。

背景：這是被中斷的 mid-TDD 工程。閘門（`scenes/main_menu.gd` 三重閘門）、gate 測試（`tests/main_menu_gate_tests.gd`）、export_smoke 三模組斷言（`tools/export_smoke.gd`）都已先寫好並 commit，**它們是本任務的規格，不是待改對象**。heirloom_vault 已拆完，只剩 memory_tree 沒拆。細節見 `git log -1 c013d42` 的 commit message。

## 範圍

- 主要改動：`src/meta/memory_tree.gd`
- 僅在「既有測試規格與實作介面確實對不上」時允許微調：`tests/meta_memory_tree_tests.gd`、`tests/main_menu_gate_tests.gd`、`tests/run_tests.gd`——動之前必先 SendMessage 回報張力並說明理由
- 其他檔案一律不碰

## 工作環境

- 工作目錄（worktree 絕對路徑）：`/Users/mike/Documents/self/my-game-wt-debt3`
- 分支：`wt/meta-wiring/debt3`（base：`c013d42`）
- 所有指令在該路徑下執行；commit 全留在該分支；不 merge、不 push、不切分支、不動 worktree 之外的目錄
- Godot 4.7 CLI：`godot`（`/opt/homebrew/bin/godot`）

## Seam（測試邊界）

- `MemoryTree.validate_data() -> Array` 與 `MemoryTree.validate_translations() -> Array`（新公開介面；錯誤訊息格式比照 heirloom_vault）
- main_menu 啟動閘門行為：只由既有 `tests/main_menu_gate_tests.gd` 驗證（真實組裝路徑——它實例化真場景與真資料，不得把注入點釘成常數繞過閘門）
- 統一測試指令：`godot --headless --path . -s res://tests/run_tests.gd`，綠 = 輸出 `ALL TESTS PASSED`

## 驗收標準（可執行）

1. `cd /Users/mike/Documents/self/my-game-wt-debt3 && godot --headless --path . -s res://tests/run_tests.gd` → `ALL TESTS PASSED`。目前 5 紅（動工前先跑一次確認同樣 5 紅）：
   - main_menu starts a run despite translations-only errors
   - located validate_data()'s function body within memory_tree.gd's source
   - a fresh/default save still starts a run
   - insight_always setup: run started
   - three-way gate: Start succeeds when real data all pass validate_data()
2. **變異必紅**（逐條執行、附實際輸出、做完還原。消費者枚舉：memory_tree.validate_data 的消費者 = main_menu 三重閘門 + export_smoke 斷言 + meta_memory_tree_tests，三處都要有殺死變異的證據）：
   - a. 把翻譯檢查併回 `validate_data()`（讓它同時檢查 translations）→ gate 測試「translations-only errors」必紅
   - b. 清空/廢掉 `validate_data()` 的檢查本體（恆回空陣列）→ `meta_memory_tree_tests` 的壞資料測試必紅；若既有測試殺不死此變異，補測試再證明
3. **export_smoke 中立目錄流程**在最終程式碼上 PASS：照 `tools/export_smoke.gd` 檔頭用法——`--export-pack` 後把 pck 放到 repo 外中立目錄跑，環境自證哨兵必須 PASS（repo 內跑會被哨兵攔，那不算數）。另在變異 2a 在場時重打 pck 重跑一次，斷言必紅（附輸出）。
4. 全綠後正式 commit（訊息說明拆分內容與債 #3 收尾），不得再以 WIP 為題。

## 紀律

- 測試紀律遵循 /tdd 精神：紅測已由前人寫好——先跑確認紅、最小實作轉綠、再做變異證明。
- 範圍外既有問題一律不處理：任務途中發現的既有 bug、壞味道、lint 錯誤、過期依賴…只要不在本 brief 範圍內，一律不修、不順手重構，記下來放進回報的「順路發現」清單即可。唯一例外：該問題直接擋住驗收標準達成——此時停下用 SendMessage 回報，等指示，不得自行擴大範圍。
- 非同步失敗路徑一律要處理：任何 await 使用者操作失敗時，UI 必須解除 loading 並浮出錯誤，不得 fire-and-forget、不得讓例外流成 uncaught async error。（本任務預期不觸及 UI 非同步路徑；若觸及，照辦。）
- 狀態快取生命週期要交代：本任務不涉狀態框架；若實作中發現涉及，寫明快取失效時機。
- 規則互斥或無法同時滿足時，停下用 SendMessage 回報，不得自行取捨。

## 禁止事項

- 不動 `scenes/main_menu.gd`、`src/meta/heirloom_vault.gd`、`tools/export_smoke.gd` 的既有閘門/斷言邏輯（它們是規格）
- 不 merge、不 push、不切分支、不刪分支
- 不用 `git add .`、不用任何 `--force` 類參數
- 不順手重構範圍外程式碼、不升級依賴

## 回報格式

done 時必附，缺一視同未完成：
1. commit hash + `git diff --stat c013d42..HEAD`
2. 測試 / export_smoke / 變異的**實際執行輸出**（不是「已通過」三個字）
3. 驗收標準逐條對照：達成 / 未達成 / 部分達成＋原因
4. **規則張力與偏離清單**：brief 規定與實際需求衝突、或你偏離 brief 字面的每一處，寫明張力是什麼、你怎麼解、為什麼（**無則明寫「無」**）。發現張力當下就該 SendMessage 回報，不准自行解掉再事後補記。
5. **順路發現清單**：範圍外既有問題逐條列出，只列不修（**無則明寫「無」**）。
6. 完成時**必須用 SendMessage 主動送出完整報告給 main（訊息必帶 summary 欄位）**，idle 通知不算回報；送出後未獲回應就重送並標明重送。
