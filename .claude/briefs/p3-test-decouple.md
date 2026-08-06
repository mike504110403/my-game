# Brief: p3-test-decouple — 引擎測試與內容解耦（合成 fixture 化）

## 目標

把五個「拿 P1 佔位事件當測試素材」的引擎規則測試檔，全部改成**注入合成 fixture**（仿既有 `db._events["ev_fixture_..."] = {...}` 手法），使引擎行為測試與 `data/events.json` 的真實內容徹底解耦。動機：P3 正在全數替換佔位事件（另一工人平行進行，別的 worktree），P4 還要擴到 60~80 事件——引擎測試掛在真實內容 id 上，每次改內容就整批斷根。

**這是等價重構不是重寫規格**：每個既有測試案例守的引擎規則（gating/effects/強制轉場優先序/peek/結算/開局套用）必須原樣保留，只換測試素材。

## 範圍

僅以下五檔（另一工人擁有 data/、translations/、reachability_tests.gd——**你一律不碰**，兩邊檔案集互斥）：

- `tests/event_state_tests.gd`（64 案例）
- `tests/event_peek_ui_tests.gd`（9 案例）
- `tests/ending_settlement_tests.gd`（4 案例，共用 helper `_state_at_ending_calm()` 硬編 ev_finale/accept）
- `tests/scene_smoke_tests.gd`（5 案例）
- `tests/main_menu_open_apply_tests.gd`（10 案例）

案例數僅供參考，以你逐檔盤點為準；若發現第六個檔案同樣掛在佔位 id 上，停下回報，不得自行擴範圍。

## 工作環境

- 工作目錄：`/Users/mike/Documents/self/my-game-wt-decouple`（worktree，基底 `7a6c6c9`，佔位內容仍在——這正是你要的：改完在舊內容仍存在的基底上全綠，證明解耦後測試不依賴「哪一套」內容）
- **第一步先跑 `godot --headless --path . --import`**（新 worktree 無快取，不跑會假性 Parse Error）
- 分支：`wt/c-line-content/test-decouple`；commit 全留在此分支；不 merge、不 push、不切分支、不動 worktree 之外的目錄
- Godot 4.7 CLI：`godot`

## Seam（測試邊界）

- 測試素材一律走注入 seam（`db._events[...]` / `EventDB` 的既有測試注入點、`Meta/MainMenu/Ending` 場景既有的 `_test_*_path` 注入），**不新增生產碼注入點**；若某案例現有注入點不足以復刻，停下回報。
- 合成 fixture 的 text_key 不進真實 strings.csv（既有 fixture 測試已示範 tr() fallback 行為），**不碰 translations/**。
- 引擎規則本身（`src/`、`scenes/`）一行不改。

## 驗收標準（可執行）

1. **案例對照表**：逐檔列出「舊案例 → 新案例」映射（92±，以盤點為準）。每條標注：等價保留 / 合併（附理由）/ 刪除（附理由）。**未經回報核准不得刪除任何案例**；合併僅限「同一規則同一斷言、僅素材不同」的重複。
2. `godot --headless --path . -s res://tests/run_tests.gd` → `ALL TESTS PASSED`（在佔位內容仍在的基底上）。
3. **解耦證明**：把 `data/events.json` 臨時換成只含一筆最小合法事件的檔案（cp 備份還原）→ 五個檔案的測試**仍全綠**（它們不再讀真實內容）；只允許紅在明確依賴真實資料的測試（如 run_tests.gd 內建的 `_event_db.validate()` 真資料檢查、reachability——列出紅的清單證明全部屬於「內容測試」而非你的五檔）。
4. **防弱化變異，逐規則列全**（每發先印片段證明套上、cp 備份還原；這些變異在改寫前的舊測試下會紅，改寫後必須同樣紅——同一發變異前後等價殺死）：
   - EventState 強制轉場優先序反轉（宣告結局先於 SAN 歸零檢查）→ 必紅
   - peek() 不扣 foresight charge → 必紅
   - choose() 的 requires{item} 消耗拿掉（remove_item 不執行）→ 必紅
   - san_min/san_max gating 反向（低 SAN 開理性選項）→ 必紅
   - 結算掛鉤不寫存檔（RunSettlement 後跳過 save）→ 必紅
   - 開局 aggregate 效果不套用（max_hp/道具槽加成丟失）→ 必紅
   （六發各附改寫前紅的輸出 + 改寫後紅的輸出，證明防護力沒有在重構中蒸發）
5. 完成後 commit（可分檔分 commit）。

## 紀律

- 測試紀律遵循 /tdd 精神；「抽成函式/搬移邏輯類重構要證明不變式防護沒蒸發」是本任務的核心紀律（驗收 4 就是它）。
- 範圍外既有問題一律不處理（M2/N6 harness backlog 照舊不碰 run_tests.gd），記入順路發現。
- 規則互斥或無法同時滿足時，停下用 SendMessage 回報，不得自行取捨。

## 禁止事項

- 不碰 `src/`、`scenes/`、`data/`、`translations/`、`tests/reachability_tests.gd`、`tests/run_tests.gd` harness 邏輯（run_tests.gd 若需登記新測試檔名可改註冊列表，僅此而已）
- 不刪除、不合併任何測試案例除非依驗收 1 回報核准
- 不 merge、不 push、不切分支；不用 `git add .`、不用 `--force` 類參數

## 回報格式

done 時必附，缺一視同未完成：
1. commit hash（們）+ `git diff --stat 7a6c6c9..HEAD`
2. 案例對照表 + 測試/解耦證明/六發變異**實際執行輸出**（含「已套上」片段證據）
3. 驗收標準逐條對照：達成 / 未達成 / 部分達成＋原因
4. 規則張力與偏離清單（無則明寫「無」）；發現當下即回報
5. 順路發現清單（無則明寫「無」）
6. **SendMessage 主動送完整報告給 main（帶 summary）**，idle 通知不算回報；未獲回應就重送並標明重送
