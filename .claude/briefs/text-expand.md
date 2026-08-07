# Brief: text-expand — C 線 25 事件敘事文本擴寫（雙語）

## 目標

Mike 玩 demo 後的手感回饋：每段事件文本太短，要更長、多環境周遭細節、更克蘇魯。把 translations/strings.csv 裡全部 25 個 `ev_*.text` 事件主文與 3 個 `ending_*.text` 結局文擴寫：

- **長度**：zh_TW 每段 3~5 句、約 100~180 字（現況多為 1~2 句）；en 為同內容的道地英文寫作（同資訊量、非逐字翻譯）。
- **風格**：二人稱、現在式，沿用現有文風；克制的克蘇魯恐怖——用感官環境細節堆疊（霧、鹽味、潮聲、光影、溫度、氣味），暗示不明說，避免直接寫怪物形容詞堆砌。
- **事實約束**：擴寫**不得**與劇本 docs/story/c-line-script.md 的事件事實、機制動機矛盾（每個選項的 SAN/HP 代價要仍然說得通）；不新增劇情事實（新 NPC、新地點、新物件一律不行），只加厚環境與感官描寫。
- **不動**：`ev_*.choice_*` 選項文字、`ui.*` 列（另一工人平行在加 ui.event.feedback.* 列，動了必衝突）、key 名、CSV 欄位結構。

## 範圍

translations/strings.csv（僅 `ev_*.text` 28 列 = 25 事件 + 3 結局…實際以 grep 為準）、translations/*.translation（--import 重生後 commit）。其他檔案一律不碰。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-text-expand
- 分支：wt/event-card-ui/text-expand，commit 全留在此分支
- 不 merge、不 push、不切分支、不動 worktree 之外的目錄
- **開工第一步先跑 godot --headless --path . --import 建快取（約 1-2 分鐘）**
- Godot 4.7 CLI：godot

## Seam（測試邊界）

內容任務，seam 即 CSV 檔本身 + 既有 validate_translations 相關測試（key 完整性、格式符）。不新增測試。

## 驗收標準（可執行）

1. 動工前先 `grep -c '^ev_.*\.text\|^ending_.*\.text'` 確立擴寫清單總數 N，回報時逐一列出。
2. 長度稽核（實際執行並附輸出）：python3 讀 CSV，斷言每個 `.text` 列 zh_TW ≥ 80 字、en ≥ 200 字元，全數通過；同時印出每列長度表。
3. CSV 完整性：擴寫後 key 集合與擴寫前完全一致（python3 set 比對，附輸出）；含逗號/引號的欄位正確加引號跳脫。
4. `godot --headless --path . --import` 重生 .translation 後，全套 `godot --headless --path . -s res://tests/run_tests.gd` → ALL TESTS PASSED。
5. 對照檢查：逐事件一行說明「加了什麼環境細節」（回報用表格），任何與劇本可能有張力的地方單獨列出。
6. commit（.csv 與 .translation 同 commit）。

## 紀律

- 逐事件對照劇本檔該事件段落後才動筆；拿不準的事實寧可不寫。
- zh 先寫、en 重寫（不是機翻腔）；兩邊都要能獨立成立。
- 規則互斥或無法同時滿足時，停下 SendMessage 回報 main。

## 禁止事項

- 不動 choice 文字、ui.* 列、key 名、data/*.json、scenes/、src/、tests/、docs/
- 不 push；不用 git add .、不用 --force 類參數

## 回報格式

done 時必附，缺一視同未完成：
1. commit hash + git diff --stat（基準：動工前 HEAD 1c64a66）
2. 長度稽核與 key 集合比對的**實際執行輸出**、全套測試輸出尾行
3. 驗收標準逐條對照
4. 逐事件擴寫摘要表（事件 id｜加了什麼細節｜與劇本張力註記）
5. 規則張力與偏離清單（無則明寫「無」）；順路發現清單（無則明寫「無」）
6. **SendMessage 主動送完整報告給 main（帶 summary）**，idle 不算回報；未獲回應就重送並標明重送
