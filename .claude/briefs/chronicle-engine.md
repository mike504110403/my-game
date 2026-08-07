# Brief: chronicle-engine — 編年史引擎（chapters 資料層 + 解鎖追蹤 + 閱讀場景）

## 目標

ADR 0007（docs/adr/0007-prewritten-chronicle.md）的引擎面。玩家完成故事線後，可在輪迴（meta）畫面進入「手記」閱讀小說式章節。本任務只做引擎與資料結構，章節正文之後由文案工人填——你要交付的是**結構 + 佔位內容 + 全部機制**：

1. **data/chapters.json（新）**：資料驅動，schema 自訂但必須含：章 id、標題 key、章首插圖（沿用 assets/art/events/ 的檔名字串，可空）、解鎖條件（二型：`events_any`=到過清單中任一事件；`ending`=達成過指定結局）、段落列表（每段 = {event_id, text_key}——event_id 是 ADR 指定的「段落綁事件 id」升級預留欄，本波僅落資料不做拼裝邏輯）。放 2 章佔位內容（每章 2~3 段、佔位 text key 走 strings.csv，標記 placeholder 讓文案輪好找）。
2. **載入與驗證**：照 src/data/ 現有 EventDB/json 載入慣例建 ChapterDB（或等價物）；validate() 检查：id 唯一、text_key 全存在於翻譯表、art 檔案存在或為空、解鎖條件引用的 event id/ending id 真實存在。掛進 main_menu 既有啟動閘門的驗證鏈（照 validate_data 現行拆分模式）。
3. **解鎖追蹤（SaveStore）**：meta 存檔加兩個欄位：已訪事件 id 集合、已達成結局 id 集合。**寫入點在 RunSettlement 結算路徑**（含死亡/發狂/平靜三種收束都要記；run 中途每進一個事件由 EventState 既有機制累積，結算時併入 meta 並 save）。**舊存檔相容**：缺欄位視為空集合，載入不得炸、不得覆寫其他欄位；沿用 SaveStore 既有失敗路徑處理慣例（P2b 修過的那套，看 src/ 現行寫法）。
4. **閱讀場景 scenes/chronicle.tscn（新）**：套 assets/theme/game_theme.tres。左（或上）章節清單：解鎖的顯示標題、未解鎖的顯示鎖定樣式（標題遮蔽，如「？？？」key）；選章後右（或下）捲動閱讀：章首插圖 + 段落文字（置中欄、寬度上限與事件卡一致的閱讀寬）。返回鈕回 meta。meta.tscn 加「手記」入口鈕（沿用 meta 現有按鈕慣例，別的不動——meta 大改版是後面的波）。
5. **i18n**：所有新 UI 字串（手記、返回、鎖定佔位等）走 ui.chronicle.* key 進 strings.csv 並登記 UI_TRANSLATION_KEYS；佔位章節 key 用 chronicle.ch_XX.* 命名。

## 範圍

data/chapters.json（新）、src/data/（新 ChapterDB + validate 掛鉤）、src/meta/ 或 SaveStore 所在模組（兩欄位 + 結算寫入）、scenes/chronicle.tscn+gd（新）、scenes/meta.tscn+gd（僅入口鈕）、scenes/main_menu.gd（僅驗證鏈掛鉤）、translations/strings.csv（ui.chronicle.* + 佔位章節 key）、translations/*.translation、tests/（新測試檔 + run_tests.gd 登記）。

## 工作環境

- 工作目錄：/Users/mike/Documents/self/my-game-wt-chronicle-engine
- 分支：wt/chronicle/engine，commit 全留在此分支；git 一律 `git -C` 顯式路徑
- 不 merge、不 push、不切分支、不動 worktree 之外的目錄
- **開工第一步 `godot --headless --path . --import`**；Godot 4.7 CLI：godot

## Seam（測試邊界）

- ChapterDB 驗證與解鎖判定：純資料層，直接以字典/JSON 驅動測試（壞資料逐型測：dup id、死 key、假 event id、假 ending id）。
- 訪問記錄與結算寫入：EventState + RunSettlement + SaveStore 真實 seam 驅動（不 mock），含三種收束路徑與舊檔（手工構造缺欄位 JSON）載入。
- 場景層：沿用 scene_smoke / peek_ui 測試的驅動方式（instantiate + propagate_call）。

## 驗收標準（可執行）

1. 全套測試 ALL TESTS PASSED。
2. 新測試至少涵蓋：驗證器四種壞資料各紅；解鎖判定 events_any 與 ending 二型的正反例；三種 run 收束後 meta 存檔含正確的已訪集合與結局集合；舊檔（無新欄位）載入成功且讀出空集合；chronicle 場景 smoke（解鎖章可開、未解鎖顯示鎖定、返回鈕通 meta）。
3. **變異必紅**（cp 備份、先證套上、逐發回報紅在哪）：
   - a. 結算寫入拿掉「已訪集合併入」→ 對應測試必紅。
   - b. 解鎖判定恆 true（全部解鎖）→ 未解鎖測試必紅。
   - c. validate() 跳過 text_key 存在性檢查 → 對應壞資料測試必紅。
4. 佔位章節在遊戲內實際可見：起一輪 → 結算 → meta → 手記 → 開章（用測試驅動證明整條鏈，不用截圖）。
5. commit（可多個，訊息對應上述項次）。

## 紀律

- 變異先證套上再看紅綠；cp 還原；FAIL 走 stderr 用 2>&1。
- SaveStore 欄位命名與序列化格式先看現行慣例再定，不要發明新風格。
- schema 設計拿不準的（如解鎖是否要複合條件）：選最簡單的、在回報記錄取捨，不要擴充。
- 規則互斥停下 SendMessage 回報 main。

## 禁止事項

- 不動 ev_*/ending_* 既有 CSV 列、data/events.json、data/endings.json、docs/story/
- 不動事件卡場景（event.tscn/gd）除非結算掛鉤必要——必要時回報說明
- 不 push；不用 git add .、不用 --force 類參數

## 回報格式

done 時必附，缺一視同未完成：1. commit hash 列表 + diff --stat（基準 b66a36f）；2. 測試/變異實際輸出；3. 驗收逐條對照；4. chapters.json schema 全文 + SaveStore 新欄位格式（文案輪與後續波要接）；5. 張力/偏離與順路發現（無則明寫「無」）；6. SendMessage 送 main（帶 summary），idle 不算回報，未獲回應重送並標明。
